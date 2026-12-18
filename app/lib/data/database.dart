import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../rules.dart';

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

/// TRACK-112: one row per date that has been scored perfect and frozen. Dates at or before
/// the watermark in [ScoredState] that have no row here scored not perfect.
@DataClassName('ScoredPerfectDayRow')
class ScoredPerfectDays extends Table {
  TextColumn get date => text()();

  @override
  Set<Column> get primaryKey => {date};
}

/// TRACK-112: the scored watermark (singleton row id 1). Null means nothing has been scored
/// yet on this device, so every date still scores live.
@DataClassName('ScoredStateRow')
class ScoredState extends Table {
  IntColumn get id => integer()();
  TextColumn get scoredThrough => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Items,
    Completions,
    AssignedItems,
    AssignedCompletions,
    FamilyLinks,
    ScoredPerfectDays,
    ScoredState,
  ],
)
class AppDb extends _$AppDb {
  AppDb([QueryExecutor? e])
    : super(
        e ??
            driftDatabase(
              name: 'tracker',
              // The notification action runs in a second isolate on the same file, so a
              // writer must wait for the other instead of failing with "database is locked".
              native: DriftNativeOptions(
                setup: (db) => db.execute('PRAGMA busy_timeout = 5000'),
              ),
            ),
      );

  /// Re-run watch queries. Another isolate (the notification action) writes to the same
  /// file without telling this one, so call this when the app comes back to the foreground.
  void refreshStreams() => markTablesUpdated([items, completions]);

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // 1 -> 2: TRACK-65 adds the item creation date. Existing rows stay NULL on purpose: they
      // have no lower bound, so an upgrade changes no XP, level or perfect day.
      if (from < 2) {
        await m.addColumn(items, items.createdOn);
      }
      // Schema 3 was claimed by two interim builds that never shipped together: the
      // family tables (TRACK-59, landed as schema 3, then provenance columns as
      // schema 4) and the scored-day tables (TRACK-112, this branch). user_version
      // alone cannot tell a v3-family device from a v3-scored device, so every step
      // below is existence-guarded and the final step re-ensures all of them. Paths
      // v2 -> 5, v3-family -> 5, v4 -> 5 and v3-scored -> 5 all converge on the full
      // schema instead of failing on duplicate or missing tables.
      if (from < 3) {
        // 2 -> 3 (family variant): empty until the first family refresh.
        await _ensureFamilyTables(m);
      }
      if (from < 4) {
        // 3 -> 4: provenance columns. Existing rows stay null (own items).
        await _ensureProvenanceColumns(m);
      }
      if (from < 5) {
        // 4 -> 5: the scored perfect-day record (TRACK-112). It starts empty with
        // no watermark, so history keeps scoring live until the first freeze (or
        // the server's scored record arriving on sync) settles it under the
        // definitions stored now, which is what the old rules compute today. The
        // ensures also cover a v3-scored device, which skipped the steps above: it
        // already has these tables and receives the family ones here instead.
        await _ensureFamilyTables(m);
        await _ensureProvenanceColumns(m);
        await _ensureScoredTables(m);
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

  Future<bool> _tableExists(String name) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(name)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<bool> _columnExists(String column) async {
    final rows = await customSelect("PRAGMA table_info(items)").get();
    return rows.any((r) => r.read<String>('name') == column);
  }

  Future<void> _ensureFamilyTables(Migrator m) async {
    if (!await _tableExists('assigned_items')) {
      await m.createTable(assignedItems);
    }
    if (!await _tableExists('assigned_completions')) {
      await m.createTable(assignedCompletions);
    }
    if (!await _tableExists('family_links')) {
      await m.createTable(familyLinks);
    }
  }

  Future<void> _ensureProvenanceColumns(Migrator m) async {
    if (!await _columnExists('created_by')) {
      await m.addColumn(items, items.createdBy);
    }
    if (!await _columnExists('effective_permission')) {
      await m.addColumn(items, items.effectivePermission);
    }
  }

  Future<void> _ensureScoredTables(Migrator m) async {
    if (!await _tableExists('scored_perfect_days')) {
      await m.createTable(scoredPerfectDays);
    }
    if (!await _tableExists('scored_state')) {
      await m.createTable(scoredState);
    }
  }

  Stream<List<ScoredPerfectDayRow>> watchScoredPerfectDays() =>
      select(scoredPerfectDays).watch();

  Stream<String?> watchScoredThrough() =>
      select(scoredState)
          .watch()
          .map((rows) => rows.isEmpty ? null : rows.first.scoredThrough);

  Future<String?> scoredThrough() async {
    final row = await (select(
      scoredState,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    return row?.scoredThrough;
  }

  Future<Set<String>> scoredPerfectDaysSet() async {
    final rows = await select(scoredPerfectDays).get();
    return {for (final r in rows) r.date};
  }

  /// Freeze every ended day after the watermark under the definitions stored right now
  /// (TRACK-112). Callers must run this before applying an item definition edit locally, so
  /// the edit cannot rescore a day that already ended. Late ticks are already stored as
  /// completions, so they still count in the evaluation. Idempotent per day: once the
  /// watermark sits at yesterday there is nothing to do.
  Future<void> freezeEndedPerfectDays(DateTime today) => transaction(() async {
    final through = await scoredThrough();
    final yesterday = fmtDay(today.subtract(const Duration(days: 1)));
    final todayStr = fmtDay(today);
    if (through != null && through.compareTo(yesterday) >= 0) return;
    final itemRows = await select(items).get();
    final compRows = await select(completions).get();
    final live = computeStats(
      [
        for (final i in itemRows)
          RItem(
            id: i.id,
            kind: i.kind,
            weekdays: i.weekdays,
            points: i.points,
            active: i.active,
            deleted: i.deletedAt != null,
            createdOn: i.createdOn,
          ),
      ],
      [
        for (final c in compRows)
          RCompletion(c.itemId, c.date, deleted: c.deletedAt != null),
      ],
      today,
    );
    for (final d in live.perfectDays) {
      if ((through == null || d.compareTo(through) > 0) &&
          d.compareTo(todayStr) < 0) {
        await into(scoredPerfectDays)
            .insertOnConflictUpdate(ScoredPerfectDaysCompanion(date: Value(d)));
      }
    }
    await _setScoredThrough(yesterday);
  });

  /// Merge the server's scored record (TRACK-112). The server is authoritative for dates at
  /// or before its watermark, so local rows there are replaced; dates beyond it that this
  /// device froze offline keep their local rows until the server scores them too. Runs in the
  /// caller's transaction when there is one (sync applies it inside its snapshot transaction),
  /// so it deliberately does not open its own.
  Future<void> applyScoredPerfectDays(
    List<String> perfect,
    String through,
  ) async {
    final existing = await select(scoredPerfectDays).get();
    for (final r in existing) {
      if (r.date.compareTo(through) <= 0) {
        await (delete(
          scoredPerfectDays,
        )..where((t) => t.date.equals(r.date))).go();
      }
    }
    for (final d in perfect) {
      if (d.compareTo(through) <= 0) {
        await into(scoredPerfectDays)
            .insertOnConflictUpdate(ScoredPerfectDaysCompanion(date: Value(d)));
      }
    }
    final current = await scoredThrough();
    if (current == null || through.compareTo(current) > 0) {
      await _setScoredThrough(through);
    }
  }

  Future<void> _setScoredThrough(String through) => into(scoredState)
      .insertOnConflictUpdate(
        ScoredStateCompanion(id: const Value(1), scoredThrough: Value(through)),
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

  /// TRACK-73 forced full resync: delete clean local rows the server snapshot does not
  /// contain. Those are deletions pruned on the server after their tombstones were
  /// acknowledged, so the snapshot legitimately omits them. Dirty rows are kept: they are
  /// unsynced local edits and the push that follows is guarded server-side.
  Future<void> deleteCleanItemsNotIn(Set<String> keepIds) async {
    final rows = await (select(
      items,
    )..where((t) => t.dirty.equals(false))).get();
    for (final row in rows) {
      if (!keepIds.contains(row.id)) {
        await (delete(items)..where((t) => t.id.equals(row.id))).go();
      }
    }
  }

  Future<void> deleteCleanCompletionsNotIn(Set<String> keepKeys) async {
    final rows = await (select(
      completions,
    )..where((t) => t.dirty.equals(false))).get();
    for (final row in rows) {
      if (!keepKeys.contains('${row.itemId}\u001f${row.date}')) {
        await (delete(completions)..where(
              (t) => t.itemId.equals(row.itemId) & t.date.equals(row.date),
            ))
            .go();
      }
    }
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
  /// The family cache and scored record go too: they belong to the signed-in account and
  /// must never surface under a different one.
  Future<void> clearAll() => transaction(() async {
    await delete(completions).go();
    await delete(items).go();
    await delete(assignedCompletions).go();
    await delete(assignedItems).go();
    await delete(familyLinks).go();
    await delete(scoredPerfectDays).go();
    await delete(scoredState).go();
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
