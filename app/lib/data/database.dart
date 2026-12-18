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

@DriftDatabase(tables: [Items, Completions, ScoredPerfectDays, ScoredState])
class AppDb extends _$AppDb {
  AppDb([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'tracker'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // 1 -> 2: TRACK-65 adds the item creation date. Existing rows stay NULL on purpose: they
      // have no lower bound, so an upgrade changes no XP, level or perfect day.
      if (from < 2) {
        await m.addColumn(items, items.createdOn);
      }
      // 2 -> 3: TRACK-112 adds the scored perfect-day record. It starts empty with no
      // watermark, so existing history keeps scoring live until the first freeze (or the
      // server's scored record arriving on sync) settles it under the definitions stored now,
      // which is what the old rules compute today.
      if (from < 3) {
        await m.createTable(scoredPerfectDays);
        await m.createTable(scoredState);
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
  /// The scored record goes too: it belongs to the account whose history produced it, and a
  /// different account signing in must score its own past live until seeded.
  Future<void> clearAll() => transaction(() async {
    await delete(completions).go();
    await delete(items).go();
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
