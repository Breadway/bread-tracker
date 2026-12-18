/// XP, level, perfect-day and streak rules. Mirrors server/src/xp.rs; both run the
/// shared vectors in spec/xp_vectors.json so they cannot drift. See DESIGN.md.
library;

const perfectDayBonus = 50;
const xpPerLevel = 120;
const ranks = [
  'Flour',
  'Dough',
  'Proofing',
  'Rising',
  'Baked',
  'Golden Crust',
  'Sourdough Master',
];

String rankFor(int level) => ranks[(level - 1).clamp(0, ranks.length - 1)];

class RItem {
  const RItem({
    required this.id,
    required this.kind,
    required this.weekdays,
    required this.points,
    required this.active,
    this.deleted = false,
    this.createdOn,
    this.createdBy,
  });
  final String id, kind;
  final int weekdays, points;
  final bool active, deleted;

  /// `YYYY-MM-DD`, or null for an item that predates TRACK-65 (no lower bound).
  final String? createdOn;

  /// Who created the item, or null when unknown. This is display provenance for a
  /// parent-assigned item; the scoring rules below must never branch on it. A parent-assigned
  /// item earns the same XP, streak and perfect-day credit as an owned one.
  final int? createdBy;
}

class RCompletion {
  const RCompletion(this.itemId, this.date, {this.deleted = false});
  final String itemId, date;
  final bool deleted;
}

class Stats {
  const Stats({
    required this.xp,
    required this.level,
    required this.rank,
    required this.intoLevel,
    required this.perfectDays,
    required this.streaks,
  });
  final int xp, level, intoLevel;
  final String rank;
  final List<String> perfectDays;
  final Map<String, int> streaks;
}

DateTime parseDay(String s) {
  final p = s.split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String fmtDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Monday = 0 .. Sunday = 6.
int weekdayIndex(DateTime d) => d.weekday - 1;

/// Whether an item exists yet on [date]. A missing creation date (an item from before TRACK-65)
/// has no lower bound, so its history scores exactly as it did before the upgrade.
bool existedOn(RItem i, DateTime date) {
  final created = i.createdOn;
  return created == null || date.isAfter(parseDay(created));
}

/// A chore or habit is scheduled on [date] when it existed by then and its weekday bit is set.
/// It counts only from the day AFTER creation, so adding one today cannot remove a perfect-day
/// bonus already earned today, and adding one later cannot rescore an earlier day.
bool scheduledOn(RItem i, DateTime date) =>
    i.active &&
    (i.kind == 'chore' || i.kind == 'habit') &&
    existedOn(i, date) &&
    (i.weekdays & (1 << weekdayIndex(date))) != 0;

/// Score with the persisted perfect-day record (TRACK-112). Dates at or before
/// [scoredThrough] are settled: perfect exactly when in [scoredPerfectDays], whatever the
/// current item definitions say, so a weekday edit, deactivation or delete after the day
/// ended cannot revoke or create the bonus. Dates after the watermark score live, which
/// covers today. With no watermark this is the plain live scoring.
Stats computeStats(
  List<RItem> items,
  List<RCompletion> completions,
  DateTime today, {
  String? scoredThrough,
  Set<String> scoredPerfectDays = const {},
}) {
  final live = {for (final i in items.where((i) => !i.deleted)) i.id: i};
  final done = <String, Set<String>>{};
  var xp = 0;
  for (final c in completions.where((c) => !c.deleted)) {
    final item = live[c.itemId];
    if (item == null) continue;
    if (done.putIfAbsent(item.id, () => {}).add(c.date)) xp += item.points;
  }

  final dates = <String>{for (final s in done.values) ...s};
  final perfect = <String>[];
  for (final ds in dates.toList()..sort()) {
    final settled = scoredThrough != null && ds.compareTo(scoredThrough) <= 0;
    final scheduled = settled
        ? const <RItem>[]
        : live.values.where((i) => scheduledOn(i, parseDay(ds))).toList();
    final isPerfect = settled
        ? scoredPerfectDays.contains(ds)
        : scheduled.isNotEmpty &&
              scheduled.every((i) => done[i.id]?.contains(ds) ?? false);
    if (isPerfect) {
      xp += perfectDayBonus;
      perfect.add(ds);
    }
  }
  // A scored perfect day can outlive the completions that earned it (its item was deleted),
  // so add any settled scored dates the live candidate set no longer contains.
  if (scoredThrough != null) {
    for (final ds in scoredPerfectDays) {
      if (ds.compareTo(scoredThrough) <= 0 && !perfect.contains(ds)) {
        xp += perfectDayBonus;
        perfect.add(ds);
      }
    }
    perfect.sort();
  }

  final streaks = <String, int>{};
  final todayStr = fmtDay(today);
  for (final item in live.values.where((i) => i.kind == 'habit')) {
    final set = done[item.id];
    var day = (set?.contains(todayStr) ?? false)
        ? today
        : today.subtract(const Duration(days: 1));
    var n = 0;
    while (set?.contains(fmtDay(day)) ?? false) {
      n++;
      day = day.subtract(const Duration(days: 1));
    }
    streaks[item.id] = n;
  }

  final level = xp ~/ xpPerLevel + 1;
  return Stats(
    xp: xp,
    level: level,
    rank: rankFor(level),
    intoLevel: xp % xpPerLevel,
    perfectDays: perfect,
    streaks: streaks,
  );
}
