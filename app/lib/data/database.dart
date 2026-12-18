import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

@DataClassName('ItemRow')
class Items extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get name => text()();
  IntColumn get weekdays => integer().withDefault(const Constant(127))();
  TextColumn get remindTime => text().nullable()();
  IntColumn get points => integer()();
  TextColumn get dueDate => text().nullable()();
  IntColumn get sort => integer().withDefault(const Constant(0))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// `YYYY-MM-DD` local creation date, immutable once recorded. Null means the item predates
  /// TRACK-65 (no lower bound for perfect-day scheduling) or came from an old server.
  TextColumn get createdOn => text().nullable()();

  /// Server-set creator provenance (TRACK-60): who created this item. Equal to the owner for
  /// the user's own items; a different id means a parent assigned it. Null from old servers.
  IntColumn get createdBy => integer().nullable()();

  /// The permission this user effectively has for the item, as the server computed it
  /// (TRACK-60). Null for own items and when no parent link is active.
  TextColumn get effectivePermission => text().nullable()();
  IntColumn get seq => integer().withDefault(const Constant(0))();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CompletionRow')
class Completions extends Table {
  TextColumn get itemId => text()();
  TextColumn get date => text()();
  IntColumn get completedAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get seq => integer().withDefault(const Constant(0))();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {itemId, date};
}

/// Items a parent assigned to a child, cached separately from the parent's own items
/// (TRACK-59). `pendingOp` is null when the row matches the server, or 'create' / 'update' /
/// 'delete' / 'error' while a parent write waits to be sent (or was refused by the server).
@DataClassName('AssignedItemRow')
class AssignedItems extends Table {
  TextColumn get id => text()();
  IntColumn get childId => integer()();
  TextColumn get kind => text()();
  TextColumn get name => text()();
  IntColumn get weekdays => integer().withDefault(const Constant(127))();
  TextColumn get remindTime => text().nullable()();
  IntColumn get points => integer()();
  TextColumn get dueDate => text().nullable()();
  IntColumn get sort => integer().withDefault(const Constant(0))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get permissionOverride => text().nullable()();
  TextColumn get effectivePermission => text().nullable()();
  IntColumn get seq => integer().withDefault(const Constant(0))();
  TextColumn get pendingOp => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {childId, id};
}

/// Completions for assigned items only, as the parent progress route returns them.
@DataClassName('AssignedCompletionRow')
class AssignedCompletions extends Table {
  IntColumn get childId => integer()();
  TextColumn get itemId => text()();
  TextColumn get date => text()();

  @override
  Set<Column> get primaryKey => {childId, itemId, date};
}

/// Cached family link roster (both directions), refreshed from the server.
@DataClassName('FamilyLinkRow')
class FamilyLinks extends Table {
  IntColumn get id => integer()();
  TextColumn get direction => text()();
  TextColumn get status => text()();
  TextColumn get permission => text()();
  BoolColumn get notifyOnComplete =>
      boolean().withDefault(const Constant(false))();
  IntColumn get otherId => integer()();
  TextColumn get otherName => text()();
  IntColumn get pendingExpiresAt => integer().nullable()();
  BoolColumn get pendingExpired =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [Items, Completions, AssignedItems, AssignedCompletions, FamilyLinks],
)
class AppDb extends _$AppDb {
  AppDb([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'tracker'));

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // 1 -> 2: TRACK-65 adds the item creation date. Existing rows stay NULL on purpose: they
      // have no lower bound, so an upgrade changes no XP, level or perfect day.
      if (from < 2) {
        await m.addColumn(items, items.createdOn);
      }
      // 2 -> 3: TRACK-59 adds the family cache. It starts empty and fills from the server,
      // so single users see no change.
      if (from < 3) {
        await m.createTable(assignedItems);
        await m.createTable(assignedCompletions);
        await m.createTable(familyLinks);
      }
      // 3 -> 4: TRACK-60 stores item provenance from the server so assigned items can be
      // labelled and their editors restricted. Existing rows stay null (own items).
      if (from < 4) {
        await m.addColumn(items, items.createdBy);
        await m.addColumn(items, items.effectivePermission);
      }
    },
  );

  Stream<List<ItemRow>> watchItems() =>
      (select(items)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([
              (t) => OrderingTerm.asc(t.sort),
              (t) => OrderingTerm.asc(t.remindTime),
              (t) => OrderingTerm.asc(t.name),
            ]))
          .watch();

  Stream<List<CompletionRow>> watchCompletions() =>
      (select(completions)..where((t) => t.deletedAt.isNull())).watch();

  Stream<List<AssignedItemRow>> watchAssignedItems() =>
      (select(assignedItems)..orderBy([
            (t) => OrderingTerm.asc(t.childId),
            (t) => OrderingTerm.asc(t.sort),
            (t) => OrderingTerm.asc(t.remindTime),
            (t) => OrderingTerm.asc(t.name),
          ]))
          .watch();

  Stream<List<AssignedCompletionRow>> watchAssignedCompletions() =>
      select(assignedCompletions).watch();

  Stream<List<FamilyLinkRow>> watchFamilyLinks() => (select(
    familyLinks,
  )..orderBy([(t) => OrderingTerm.asc(t.otherName)])).watch();

  Future<void> replaceFamilyLinks(List<FamilyLinksCompanion> rows) =>
      transaction(() async {
        await delete(familyLinks).go();
        for (final row in rows) {
          await into(familyLinks).insert(row);
        }
      });

  /// Replace one child's assigned cache from the server progress response. Rows with a
  /// pending local write survive the replacement untouched: the server copy does not know
  /// about them yet, and dropping them would lose the queued write.
  Future<void> replaceAssignedForChild(
    int childId,
    List<AssignedItemsCompanion> serverItems,
    List<AssignedCompletionsCompanion> serverCompletions,
  ) => transaction(() async {
    final pending = await (select(
      assignedItems,
    )..where((t) => t.childId.equals(childId) & t.pendingOp.isNotNull())).get();
    final pendingIds = {for (final r in pending) r.id};
    await (delete(assignedItems)..where((t) => t.childId.equals(childId))).go();
    for (final row in pending) {
      await into(assignedItems).insert(_assignedCompanionFromRow(row));
    }
    for (final item in serverItems) {
      if (!pendingIds.contains(item.id.value)) {
        await into(assignedItems).insertOnConflictUpdate(item);
      }
    }
    await (delete(
      assignedCompletions,
    )..where((t) => t.childId.equals(childId))).go();
    for (final row in serverCompletions) {
      await into(assignedCompletions).insertOnConflictUpdate(row);
    }
  });

  Future<void> clearAssignedForChild(int childId) => transaction(() async {
    await (delete(assignedItems)..where((t) => t.childId.equals(childId))).go();
    await (delete(
      assignedCompletions,
    )..where((t) => t.childId.equals(childId))).go();
  });

  Future<List<AssignedItemRow>> pendingAssignedItems(int childId) =>
      (select(assignedItems)
            ..where(
              (t) =>
                  t.childId.equals(childId) &
                  t.pendingOp.isNotNull() &
                  t.pendingOp.isNotValue('error'),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.updatedAt)]))
          .get();

  Future<AssignedItemRow?> assignedItemRow(int childId, String id) =>
      (select(assignedItems)
            ..where((t) => t.childId.equals(childId) & t.id.equals(id)))
          .getSingleOrNull();

  Future<void> upsertAssignedItem(AssignedItemsCompanion c) =>
      into(assignedItems).insertOnConflictUpdate(c);

  Future<void> deleteAssignedItemRow(int childId, String id) => (delete(
    assignedItems,
  )..where((t) => t.childId.equals(childId) & t.id.equals(id))).go();

  /// A refused queued write (for example an id collision) stops retrying as pending and
  /// stays visible in the affected child's list until the parent edits or removes it.
  Future<void> markAssignedError(int childId, String id) =>
      (update(
        assignedItems,
      )..where((t) => t.childId.equals(childId) & t.id.equals(id))).write(
        const AssignedItemsCompanion(
          pendingOp: Value('error'),
          dirty: Value(false),
        ),
      );

  AssignedItemsCompanion _assignedCompanionFromRow(AssignedItemRow r) =>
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

  Future<void> upsertItem(ItemsCompanion c) =>
      into(items).insertOnConflictUpdate(c);

  /// Insert a brand-new item and return whether it was inserted. A row that already exists is
  /// left completely untouched, including its immutable `created_on`. Callers that pass a
  /// precomputed id (starter chores) rely on this so a sync landing the same row cannot have its
  /// creation date rewritten.
  Future<bool> createItem(ItemsCompanion c) => transaction(() async {
    final id = c.id.value;
    final existing = await (select(
      items,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing != null) return false;
    await into(items).insert(c);
    return true;
  });

  Future<void> setCompletion(
    String itemId,
    String date,
    bool done,
    int now,
  ) async {
    final existing =
        await (select(completions)
              ..where((t) => t.itemId.equals(itemId) & t.date.equals(date)))
            .getSingleOrNull();
    if (existing == null && !done) return;
    await into(completions).insertOnConflictUpdate(
      CompletionsCompanion(
        itemId: Value(itemId),
        date: Value(date),
        completedAt: Value(done ? now : (existing?.completedAt ?? now)),
        updatedAt: Value(now),
        deletedAt: Value(done ? null : now),
        seq: Value(existing?.seq ?? 0),
        dirty: const Value(true),
      ),
    );
  }

  /// Mark every local row as unsynced so the next sync pushes all of them. Safe because the
  /// server keeps whichever copy has the newer `updated_at`.
  Future<void> markAllDirty() async {
    await (update(items)).write(const ItemsCompanion(dirty: Value(true)));
    await (update(completions))
        .write(const CompletionsCompanion(dirty: Value(true)));
  }

  /// Apply a remote snapshot row only when it is newer than the local row. Dirty status
  /// is not a freshness indicator: already-synced phone data can be newer than a backup.
  Future<void> upsertItemIfNewer(ItemsCompanion incoming) async {
    final id = incoming.id.value;
    final local = await (select(
      items,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (local != null && local.updatedAt > incoming.updatedAt.value) {
      return;
    }
    await upsertItem(incoming);
  }

  Future<void> upsertCompletionIfNewer(CompletionsCompanion incoming) async {
    final itemId = incoming.itemId.value;
    final date = incoming.date.value;
    final local =
        await (select(completions)..where(
              (row) => row.itemId.equals(itemId) & row.date.equals(date),
            ))
            .getSingleOrNull();
    if (local != null && local.updatedAt > incoming.updatedAt.value) {
      return;
    }
    await into(completions).insertOnConflictUpdate(incoming);
  }

  /// Whether there is anything on the phone to lose (a tombstone counts: it is unsynced state).
  Future<bool> hasLocalData() async {
    final i = await (select(items)..limit(1)).get();
    if (i.isNotEmpty) return true;
    return (await (select(completions)..limit(1)).get()).isNotEmpty;
  }

  /// Delete every local item and completion (used when signing out and wiping the phone).
  /// The family cache goes too: it belongs to the signed-in account and must never surface
  /// under a different one.
  Future<void> clearAll() => transaction(() async {
    await delete(completions).go();
    await delete(items).go();
    await delete(assignedCompletions).go();
    await delete(assignedItems).go();
    await delete(familyLinks).go();
  });

  Future<void> softDeleteItem(String id, int now) =>
      (update(items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          dirty: const Value(true),
        ),
      );
}
