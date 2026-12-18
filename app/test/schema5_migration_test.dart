// Schema 5 integration (TRACK-59/60/112): schemaVersion 3 was claimed by two interim
// builds (family tables, and scored-day tables) that never shipped together, so
// user_version alone cannot identify a v3 device. The migration guards every step by
// table/column existence. These tests build real old-version files by hand, the same
// way item_created_on_migration_test.dart does for v1, and prove each path converges
// on the full schema with existing rows intact.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:tracker/data/database.dart';

String itemsDdl({required bool provenance}) =>
    '''
  CREATE TABLE items (
    id TEXT NOT NULL PRIMARY KEY,
    kind TEXT NOT NULL,
    name TEXT NOT NULL,
    weekdays INTEGER NOT NULL DEFAULT 127,
    remind_time TEXT NULL,
    points INTEGER NOT NULL,
    due_date TEXT NULL,
    sort INTEGER NOT NULL DEFAULT 0,
    active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER NULL,
    created_on TEXT NULL,
    ${provenance ? 'created_by INTEGER NULL, effective_permission TEXT NULL,' : ''}
    seq INTEGER NOT NULL DEFAULT 0,
    dirty INTEGER NOT NULL DEFAULT 0 CHECK (dirty IN (0, 1))
  );
''';

const completionsDdl = '''
  CREATE TABLE completions (
    item_id TEXT NOT NULL,
    date TEXT NOT NULL,
    completed_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER NULL,
    seq INTEGER NOT NULL DEFAULT 0,
    dirty INTEGER NOT NULL DEFAULT 0 CHECK (dirty IN (0, 1)),
    PRIMARY KEY (item_id, date)
  );
''';

const familyDdl = '''
  CREATE TABLE assigned_items (
    id TEXT NOT NULL, child_id INTEGER NOT NULL, kind TEXT NOT NULL,
    name TEXT NOT NULL,
    weekdays INTEGER NOT NULL DEFAULT 127, remind_time TEXT NULL,
    points INTEGER NOT NULL, due_date TEXT NULL,
    sort INTEGER NOT NULL DEFAULT 0,
    active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
    updated_at INTEGER NOT NULL, deleted_at INTEGER NULL,
    permission_override TEXT NULL, effective_permission TEXT NULL,
    seq INTEGER NOT NULL DEFAULT 0, pending_op TEXT NULL,
    dirty INTEGER NOT NULL DEFAULT 0 CHECK (dirty IN (0, 1)),
    PRIMARY KEY (child_id, id)
  );
  CREATE TABLE assigned_completions (
    child_id INTEGER NOT NULL, item_id TEXT NOT NULL, date TEXT NOT NULL,
    PRIMARY KEY (child_id, item_id, date)
  );
  CREATE TABLE family_links (
    id INTEGER NOT NULL PRIMARY KEY, direction TEXT NOT NULL,
    status TEXT NOT NULL, permission TEXT NOT NULL,
    notify_on_complete INTEGER NOT NULL DEFAULT 0 CHECK (notify_on_complete IN (0, 1)),
    other_id INTEGER NOT NULL, other_name TEXT NOT NULL,
    pending_expires_at INTEGER NULL,
    pending_expired INTEGER NOT NULL DEFAULT 0 CHECK (pending_expired IN (0, 1))
  );
''';

const scoredDdl = '''
  CREATE TABLE scored_perfect_days (
    date TEXT NOT NULL PRIMARY KEY
  );
  CREATE TABLE scored_state (
    id INTEGER NOT NULL PRIMARY KEY, scored_through TEXT NULL
  );
''';

Future<Directory> seedFile(
  String name, {
  required int userVersion,
  required bool provenance,
  bool family = false,
  bool scored = false,
}) async {
  final dir = await Directory.systemTemp.createTemp('schema5-$name-');
  final file = File('${dir.path}/tracker.sqlite');
  final raw = sqlite3.open(file.path);
  raw.execute(itemsDdl(provenance: provenance));
  raw.execute(completionsDdl);
  if (family) raw.execute(familyDdl);
  if (scored) {
    raw.execute(scoredDdl);
    raw.execute("INSERT INTO scored_perfect_days (date) VALUES ('2026-01-01')");
  }
  raw.execute('''
    INSERT INTO items (id, kind, name, weekdays, remind_time, points, due_date,
                        sort, active, updated_at, deleted_at, created_on, seq, dirty)
    VALUES ('keep-me', 'chore', 'Dishes', 127, NULL, 10, NULL,
            0, 1, 1000, NULL, '2026-01-01', 4, 0);
  ''');
  raw.userVersion = userVersion;
  raw.close();
  return dir;
}

Future<Set<String>> tableNames(AppDb db) async {
  final rows = await db
      .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
      .get();
  return {for (final r in rows) r.read<String>('name')};
}

Future<void> expectFullSchema(AppDb db) async {
  final tables = await tableNames(db);
  for (final t in [
    'items',
    'completions',
    'assigned_items',
    'assigned_completions',
    'family_links',
    'scored_perfect_days',
    'scored_state',
  ]) {
    expect(tables, contains(t), reason: 'table $t exists after upgrade');
  }
  final cols = await db.customSelect("PRAGMA table_info(items)").get();
  final names = {for (final r in cols) r.read<String>('name')};
  expect(
    names,
    containsAll(['created_on', 'created_by', 'effective_permission']),
  );
  final row = (await db.select(db.items).get()).single;
  expect(row.name, 'Dishes', reason: 'the existing row survived');
}

void main() {
  test('v2 upgrades directly to 5', () async {
    final dir = await seedFile('v2', userVersion: 2, provenance: false);
    addTearDown(() => dir.delete(recursive: true));
    final db = AppDb(NativeDatabase(File('${dir.path}/tracker.sqlite')));
    await expectFullSchema(db);
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('v3-family upgrades to 5', () async {
    final dir = await seedFile(
      'v3family',
      userVersion: 3,
      provenance: false,
      family: true,
    );
    addTearDown(() => dir.delete(recursive: true));
    final db = AppDb(NativeDatabase(File('${dir.path}/tracker.sqlite')));
    await expectFullSchema(db);
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('v3-scored upgrades to 5 keeping its scored row', () async {
    final dir = await seedFile(
      'v3scored',
      userVersion: 3,
      provenance: false,
      scored: true,
    );
    addTearDown(() => dir.delete(recursive: true));
    final db = AppDb(NativeDatabase(File('${dir.path}/tracker.sqlite')));
    await expectFullSchema(db);
    final scored = await db.select(db.scoredPerfectDays).get();
    expect(scored.map((r) => r.date), [
      '2026-01-01',
    ], reason: 'the scored row from the interim build survived');
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('v4 upgrades to 5', () async {
    final dir = await seedFile(
      'v4',
      userVersion: 4,
      provenance: true,
      family: true,
    );
    addTearDown(() => dir.delete(recursive: true));
    final db = AppDb(NativeDatabase(File('${dir.path}/tracker.sqlite')));
    await expectFullSchema(db);
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
