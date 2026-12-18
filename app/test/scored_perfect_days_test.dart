// TRACK-112: ended days freeze locally before a definition edit lands, the server's scored
// record replaces local rows up to its watermark on merge, and wiping the account wipes the
// scored record with it.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracker/data/database.dart';
import 'package:tracker/rules.dart';
import 'package:tracker/state.dart';

Future<AppDb> seededDb() async {
  final db = AppDb(NativeDatabase.memory());
  addTearDown(db.close);
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  await db.upsertItem(
    ItemsCompanion(
      id: const Value('c-daily'),
      kind: const Value('chore'),
      name: const Value('Wash up'),
      weekdays: const Value(127),
      points: const Value(10),
      updatedAt: Value(now.millisecondsSinceEpoch),
      createdOn: Value(fmtDay(today.subtract(const Duration(days: 10)))),
      dirty: const Value(false),
    ),
  );
  for (final back in [2, 1]) {
    final day = today.subtract(Duration(days: back));
    await db.setCompletion(
      'c-daily',
      fmtDay(day),
      true,
      day.millisecondsSinceEpoch,
    );
  }
  return db;
}

Future<Stats> statsWithScored(AppDb db, DateTime today) async {
  return statsFor(
    await db.select(db.items).get(),
    await db.select(db.completions).get(),
    today,
    scoredThrough: await db.scoredThrough(),
    scoredPerfectDays: await db.scoredPerfectDaysSet(),
  );
}

void main() {
  test(
    'freeze settles ended days and later edits cannot rescore them',
    () async {
      final db = await seededDb();
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      final yesterday = fmtDay(today.subtract(const Duration(days: 1)));
      final dayBefore = fmtDay(today.subtract(const Duration(days: 2)));

      await db.freezeEndedPerfectDays(today);
      expect(await db.scoredThrough(), yesterday);
      expect(await db.scoredPerfectDaysSet(), {dayBefore, yesterday});

      // A weekday edit applied directly (as saveItem would after freezing) unschedules both
      // days; the frozen bonuses stay.
      await (db.update(db.items)..where((t) => t.id.equals('c-daily'))).write(
        ItemsCompanion(
          weekdays: const Value(0),
          updatedAt: Value(now.millisecondsSinceEpoch + 1000),
        ),
      );
      var stats = await statsWithScored(db, today);
      expect(stats.perfectDays, containsAll([dayBefore, yesterday]));
      expect(stats.xp, 20 + 2 * perfectDayBonus);

      // Un-ticking yesterday drops its item XP but not the frozen bonus.
      await db.setCompletion(
        'c-daily',
        yesterday,
        false,
        now.millisecondsSinceEpoch + 2000,
      );
      stats = await statsWithScored(db, today);
      expect(stats.perfectDays, containsAll([dayBefore, yesterday]));
      expect(stats.xp, 10 + 2 * perfectDayBonus);
    },
  );

  test(
    'server scored record replaces local rows up to its watermark only',
    () async {
      final db = await seededDb();
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      final yesterday = fmtDay(today.subtract(const Duration(days: 1)));
      final dayBefore = fmtDay(today.subtract(const Duration(days: 2)));

      await db.freezeEndedPerfectDays(today);
      // The server scored up to dayBefore and says it was not perfect; yesterday is beyond
      // its watermark, so the local row survives and the watermark does not move backwards.
      await db.applyScoredPerfectDays(const [], dayBefore);
      expect(await db.scoredPerfectDaysSet(), {yesterday});
      expect(await db.scoredThrough(), yesterday);
    },
  );

  test('clearAll wipes the scored record with the account data', () async {
    final db = await seededDb();
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);

    await db.freezeEndedPerfectDays(today);
    expect(await db.scoredPerfectDaysSet(), isNotEmpty);
    await db.clearAll();
    expect(await db.scoredPerfectDaysSet(), isEmpty);
    expect(await db.scoredThrough(), isNull);
  });

  testWidgets('saving an item edit freezes ended days first', (tester) async {
    final db = await seededDb();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      {},
    );
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        dbProvider.overrideWithValue(db),
        apiFactoryProvider.overrideWithValue((base, token) {
          throw StateError('offline test must not build an API client');
        }),
      ],
    );
    addTearDown(container.dispose);

    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final yesterday = fmtDay(today.subtract(const Duration(days: 1)));

    final ctl = container.read(controllerProvider);
    await ctl.saveItem(
      id: 'c-daily',
      kind: 'chore',
      name: 'Wash up',
      creating: false,
      weekdays: 0,
    );

    expect(await db.scoredThrough(), yesterday);
    final stats = await statsWithScored(db, today);
    expect(stats.perfectDays, contains(yesterday));
    expect(stats.xp, 20 + perfectDayBonus * stats.perfectDays.length);

    await tester.pump(const Duration(seconds: 3));
  });
}
