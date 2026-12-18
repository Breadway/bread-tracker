import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import 'api.dart';
import 'database.dart';
import 'store.dart';

/// Parent-side family sync (TRACK-59): refreshes the link roster and each active child's
/// assigned items from the parent routes, and flushes queued assigned writes.
///
/// This is deliberately separate from the child's `/sync`: a parent's own sync must never
/// carry a child's rows, and assigned items live in their own local tables. Writes made
/// offline are queued on the assigned row (`pendingOp`) and sent by the next refresh; a
/// 404 from a flushed write or a progress read means the link has ended, so that child's
/// cache and queue are dropped and the user is told. Network failures keep the cache and
/// the queue untouched.
class FamilyService {
  FamilyService({
    required this.db,
    required this.store,
    required this.apiFactory,
    required this.onMessage,
  });

  final AppDb db;
  final Store store;
  final Api Function(String base, String? token) apiFactory;

  /// One-shot user-facing message (errors, ended links). Mirrors the sync engine's
  /// refusal message pattern.
  final void Function(String? message) onMessage;

  bool _running = false;
  bool _again = false;

  bool _current(int generation) => store.authGeneration == generation;

  Future<Api?> _api(int generation) async {
    final token = await store.readTokenForGeneration(generation);
    if (token == null || !_current(generation)) return null;
    return apiFactory(store.serverUrl, token);
  }

  Future<void> refresh() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _refreshOnce();
      } while (_again);
    } finally {
      _running = false;
    }
  }

  Future<void> _refreshOnce() async {
    final generation = store.authGeneration;
    final api = await _api(generation);
    if (api == null || !_current(generation)) return;
    try {
      final List<FamilyLink> links;
      try {
        links = await api.familyLinks();
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          onMessage('This server is too old for family links.');
        }
        return;
      }
      if (!_current(generation)) return;
      await db.replaceFamilyLinks([for (final l in links) _linkCompanion(l)]);
      for (final link in links.where((l) => l.isActiveParentLink)) {
        if (!_current(generation)) return;
        await _flushPending(api, link, generation);
        if (!_current(generation)) return;
        try {
          final progress = await api.familyChildProgress(link.otherId);
          if (!_current(generation)) return;
          await db.replaceAssignedForChild(
            link.otherId,
            [
              for (final j
                  in (progress['items'] as List).cast<Map<String, dynamic>>())
                _assignedCompanion(j, link.otherId),
            ],
            [
              for (final j
                  in (progress['completions'] as List)
                      .cast<Map<String, dynamic>>())
                if (j['deleted_at'] == null)
                  AssignedCompletionsCompanion(
                    childId: Value(link.otherId),
                    itemId: Value(j['item_id'] as String),
                    date: Value(j['date'] as String),
                  ),
            ],
          );
        } on ApiException catch (e) {
          if (e.statusCode == 404) {
            await db.clearAssignedForChild(link.otherId);
            onMessage(
              'Your link to ${link.otherName} has ended. '
              'Items you assigned to them are no longer shown.',
            );
          } else {
            onMessage(e.message);
          }
        }
      }
    } on AuthLost {
      // The sync engine owns token clearing; family data simply stays cached.
      return;
    } catch (_) {
      // Offline or unreachable: cache and queue stay as they are.
      return;
    }
  }

  Future<void> _flushPending(Api api, FamilyLink link, int generation) async {
    final rows = await db.pendingAssignedItems(link.otherId);
    for (final row in rows) {
      if (!_current(generation)) return;
      try {
        switch (row.pendingOp) {
          case 'create':
            final saved = await api.createAssignedItem(
              link.otherId,
              _writeBody(row),
            );
            if (!_current(generation)) return;
            await db.upsertAssignedItem(
              _assignedCompanion(saved, link.otherId),
            );
          case 'delete':
            await api.deleteAssignedItem(link.otherId, row.id);
            if (!_current(generation)) return;
            await db.deleteAssignedItemRow(link.otherId, row.id);
          default:
            final saved = await api.updateAssignedItem(
              link.otherId,
              row.id,
              _writeBody(row),
            );
            if (!_current(generation)) return;
            await db.upsertAssignedItem(
              _assignedCompanion(saved, link.otherId),
            );
        }
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          await db.clearAssignedForChild(link.otherId);
          onMessage(
            'Your link to ${link.otherName} has ended. '
            'Queued changes for them were dropped.',
          );
          return;
        }
        if (e.statusCode == 409) {
          await db.markAssignedError(link.otherId, row.id);
          onMessage(
            'Could not add "${row.name}": that item already exists on '
            '${link.otherName}\'s list.',
          );
          continue;
        }
        onMessage(e.message);
        return;
      }
    }
  }

  /// Queue an assigned create or edit locally, then try to flush it.
  Future<void> saveAssigned({
    required int childId,
    String? id,
    required bool creating,
    required String kind,
    required String name,
    required int weekdays,
    String? remindTime,
    required int points,
    String? dueDate,
    required bool active,
    String? permissionOverride,
    int sort = 0,
  }) async {
    final itemId = id ?? const Uuid().v4();
    final existing = creating
        ? null
        : await db.assignedItemRow(childId, itemId);
    final op = existing?.pendingOp == 'create' || creating
        ? 'create'
        : 'update';
    await db.upsertAssignedItem(
      AssignedItemsCompanion(
        id: Value(itemId),
        childId: Value(childId),
        kind: Value(kind),
        name: Value(name.trim()),
        weekdays: Value(weekdays),
        remindTime: Value(remindTime),
        points: Value(points),
        dueDate: Value(dueDate),
        sort: Value(existing?.sort ?? sort),
        active: Value(active),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        permissionOverride: Value(permissionOverride),
        effectivePermission: Value(existing?.effectivePermission),
        pendingOp: Value(op),
        dirty: const Value(true),
      ),
    );
    unawaited(refresh());
  }

  /// Queue an assigned delete locally, then try to flush it. A row the server has never
  /// seen (still queued as a create, or refused as an error) is simply dropped.
  Future<void> deleteAssigned(int childId, String id) async {
    final existing = await db.assignedItemRow(childId, id);
    if (existing == null) return;
    if (existing.pendingOp == 'create' || existing.pendingOp == 'error') {
      await db.deleteAssignedItemRow(childId, id);
      return;
    }
    await db.upsertAssignedItem(
      _rowCompanion(existing).copyWith(
        deletedAt: Value(DateTime.now().millisecondsSinceEpoch),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        pendingOp: const Value('delete'),
        dirty: const Value(true),
      ),
    );
    unawaited(refresh());
  }

  /// Redeem a child's family code. Returns a user-facing error, or null on success.
  Future<String?> linkChildByCode(String code) async {
    final generation = store.authGeneration;
    final api = await _api(generation);
    if (api == null) return 'Pair this phone with the server first.';
    try {
      await api.createFamilyLink(code.trim());
      await refresh();
      return null;
    } on AuthLost catch (e) {
      return e.toString();
    } on ApiException catch (e) {
      return e.statusCode == 401
          ? 'That code was not accepted. Codes are single use and expire '
                'after 15 minutes. Ask for a new one and try again.'
          : e.message;
    }
  }

  Future<String?> unlink(int linkId, int otherId) async {
    final generation = store.authGeneration;
    final api = await _api(generation);
    if (api == null) return 'Pair this phone with the server first.';
    try {
      await api.deleteFamilyLink(linkId);
      await db.clearAssignedForChild(otherId);
      await refresh();
      return null;
    } on AuthLost catch (e) {
      return e.toString();
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Accept a pending link where this account is the child (TRACK-60).
  Future<String?> acceptLink(int linkId) async {
    final generation = store.authGeneration;
    final api = await _api(generation);
    if (api == null) return 'Pair this phone with the server first.';
    try {
      await api.acceptFamilyLink(linkId);
      await refresh();
      return null;
    } on AuthLost catch (e) {
      return e.toString();
    } on ApiException catch (e) {
      return e.statusCode == 404
          ? 'That link is no longer pending. Ask them to send a new code.'
          : e.message;
    }
  }

  /// A single-use family code for this account as a child (TRACK-60). Null on failure,
  /// with the reason sent to [onMessage].
  Future<PairCode?> createFamilyCode() async {
    final generation = store.authGeneration;
    final api = await _api(generation);
    if (api == null) {
      onMessage('Pair this phone with the server first.');
      return null;
    }
    try {
      return await api.createFamilyCode();
    } on AuthLost catch (e) {
      onMessage(e.toString());
      return null;
    } on ApiException catch (e) {
      onMessage(e.message);
      return null;
    }
  }

  Future<String?> setChildPermission(int linkId, String level) =>
      _updateLink(linkId, {'default_permission': level});

  Future<String?> setChildNotify(int linkId, bool on) =>
      _updateLink(linkId, {'notify_on_complete': on});

  Future<String?> _updateLink(int linkId, Map<String, Object?> patch) async {
    final generation = store.authGeneration;
    final api = await _api(generation);
    if (api == null) return 'Pair this phone with the server first.';
    try {
      await api.updateFamilyLink(linkId, patch);
      await refresh();
      return null;
    } on AuthLost catch (e) {
      return e.toString();
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Map<String, dynamic> _writeBody(AssignedItemRow r) => {
    'id': r.id,
    'kind': r.kind,
    'name': r.name,
    'weekdays': r.weekdays,
    'remind_time': r.remindTime,
    'points': r.points,
    'due_date': r.dueDate,
    'sort': r.sort,
    'active': r.active,
    'permission_override': r.permissionOverride,
  };

  AssignedItemsCompanion _assignedCompanion(
    Map<String, dynamic> j,
    int childId,
  ) => AssignedItemsCompanion(
    id: Value(j['id'] as String),
    childId: Value(childId),
    kind: Value(j['kind'] as String? ?? 'chore'),
    name: Value(j['name'] as String? ?? ''),
    weekdays: Value((j['weekdays'] as num?)?.toInt() ?? 127),
    remindTime: Value(j['remind_time'] as String?),
    points: Value((j['points'] as num?)?.toInt() ?? 0),
    dueDate: Value(j['due_date'] as String?),
    sort: Value((j['sort'] as num?)?.toInt() ?? 0),
    active: Value(j['active'] as bool? ?? true),
    updatedAt: Value((j['updated_at'] as num?)?.toInt() ?? 0),
    deletedAt: Value((j['deleted_at'] as num?)?.toInt()),
    permissionOverride: Value(j['permission_override'] as String?),
    effectivePermission: Value(j['effective_permission'] as String?),
    seq: Value((j['seq'] as num?)?.toInt() ?? 0),
    pendingOp: const Value(null),
    dirty: const Value(false),
  );

  AssignedItemsCompanion _rowCompanion(AssignedItemRow r) =>
      AssignedItemsCompanion(
        id: Value(r.id),
        childId: Value(r.childId),
        kind: Value(r.kind),
        name: Value(r.name),
        weekdays: Value(r.weekdays),
        remindTime: Value(r.remindTime),
        points: Value(r.points),
        dueDate: Value(r.dueDate),
        sort: Value(r.sort),
        active: Value(r.active),
        updatedAt: Value(r.updatedAt),
        deletedAt: Value(r.deletedAt),
        permissionOverride: Value(r.permissionOverride),
        effectivePermission: Value(r.effectivePermission),
        seq: Value(r.seq),
        pendingOp: Value(r.pendingOp),
        dirty: Value(r.dirty),
      );

  FamilyLinksCompanion _linkCompanion(FamilyLink l) => FamilyLinksCompanion(
    id: Value(l.id),
    direction: Value(l.direction),
    status: Value(l.status),
    permission: Value(l.permission),
    notifyOnComplete: Value(l.notifyOnComplete),
    otherId: Value(l.otherId),
    otherName: Value(l.otherName),
    pendingExpiresAt: Value(l.pendingExpiresAt),
    pendingExpired: Value(l.pendingExpired),
  );
}
