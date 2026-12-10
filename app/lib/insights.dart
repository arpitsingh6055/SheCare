// Cycle insights built on the cycle engine: a cycle health check against
// published reference ranges, the user's usual period length, how accurate
// past estimates were, and calm guidance when a period is later than
// estimated. Pure Dart with no I/O so every rule can be unit-tested.
//
// Informational only. Nothing here is a diagnosis. The written specification
// is docs/PREDICTION_METHOD.md, section 11.

import 'dart:math' as math;

import 'cycle_engine.dart';
import 'domain.dart';

/// Optional age ranges the user can choose in Settings. They match the age
/// bands of the FIGO normal limits for cycle regularity.
const ageRanges = ['Under 18', '18–25', '26–41', '42–45', 'Over 45'];

/// Reference limits for one age range.
///
/// Adults: FIGO 2018 normal limits of menstruation (Munro et al., Int J
/// Gynaecol Obstet 2018): cycles every 24–38 days, bleeding up to 8 days, and
/// a difference between the shortest and longest cycle of up to 9 days at
/// 18–25 and 42–45, or up to 7 days at 26–41.
/// Under 18: ACOG Committee Opinion 651 ("Menstruation in girls and
/// adolescents: using the menstrual cycle as a vital sign"): cycles every
/// 21–45 days and bleeding up to 7 days. Regularity isn't checked, because
/// cycles often vary a lot in the first years after periods start.
/// Over 45: regularity isn't checked, because cycles often become less regular
/// approaching menopause.
class CycleLimits {
  final int shortestCycle, longestCycle, longestPeriod;

  /// Largest normal difference between the shortest and longest cycle. Null
  /// when regularity isn't checked for this age range.
  final int? maxVariation;
  const CycleLimits(this.shortestCycle, this.longestCycle, this.longestPeriod, this.maxVariation);
}

/// With no age range the most lenient adult limit (9 days) is used, so nobody
/// is flagged because of an age they didn't give.
CycleLimits limitsFor(String? ageRange) => switch (ageRange) {
  'Under 18' => const CycleLimits(21, 45, 7, null),
  '18–25' => const CycleLimits(24, 38, 8, 9),
  '26–41' => const CycleLimits(24, 38, 8, 7),
  '42–45' => const CycleLimits(24, 38, 8, 9),
  'Over 45' => const CycleLimits(24, 38, 8, null),
  _ => const CycleLimits(24, 38, 8, 9),
};

/// A finding has to repeat before it is flagged: one unusual cycle or period
/// on its own is common.
const repeatsToFlag = 2;

/// Only cycles and periods that started in the last year are checked.
const checkLookbackDays = 365;

/// How many recent cycles or periods each check looks at.
const checkWindow = 6;

/// No period start for this many days is flagged.
const absentDays = 90;

/// Fewer than this many checked predictions and no track record is shown.
const minTrackRecord = 3;

enum CheckStatus { ok, flag, needsData, notChecked }

class CheckItem {
  final String id, title, detail;
  final CheckStatus status;
  const CheckItem(this.id, this.title, this.status, this.detail);
}

class CycleCheck {
  final List<CheckItem> items;

  /// Set when the whole check is skipped, with the reason.
  final String? skipped;
  const CycleCheck(this.items, {this.skipped});
  List<CheckItem> get flags => items.where((i) => i.status == CheckStatus.flag).toList();
}

/// Added to every flag. Calm, never a diagnosis.
const worthMentioning =
    'This is worth mentioning to a doctor. It isn\'t a diagnosis: stress, illness, travel, weight changes or a missed log can all affect cycles.';

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// Checks recent cycles and periods against reference ranges for the user's
/// age range ([settings]['ageRange']).
CycleCheck cycleCheck(CycleState s, Map<String, dynamic> settings, DateTime today) {
  if (s.paused) {
    return const CycleCheck([], skipped: 'The check is off while estimates are paused by your life situation setting.');
  }
  if (s.periods.isEmpty) {
    return const CycleCheck([], skipped: 'Log your periods and this check will look at how often they come and how long they last.');
  }
  final t = day(today);
  final ageRange = settings['ageRange'] as String?;
  final limits = limitsFor(ageRange);
  final since = t.subtract(const Duration(days: checkLookbackDays));
  final items = <CheckItem>[];

  // 1. How often periods come. Very long cycles count too, because a long gap
  // is exactly what this looks for; very short ones (under 15 days) are left
  // out because they nearly always mean an extra start was logged.
  final counted = s.cycles
      .where((c) => !c.start.isBefore(since))
      .where((c) => c.use == CycleUse.used || (c.use == CycleUse.outOfRange && c.length > maxUsableCycle))
      .toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  final recent = counted.take(checkWindow).toList();
  if (recent.isEmpty) {
    items.add(const CheckItem('frequency', 'How often periods come', CheckStatus.needsData, 'Needs two logged period starts.'));
  } else {
    final short = recent.where((c) => c.length < limits.shortestCycle).length;
    final long = recent.where((c) => c.length > limits.longestCycle).length;
    final m = recent.length;
    final range = '${limits.shortestCycle}–${limits.longestCycle} days';
    if (short >= repeatsToFlag) {
      items.add(CheckItem('frequency', 'How often periods come', CheckStatus.flag,
          '$short of your last $m cycles were shorter than ${limits.shortestCycle} days. The usual range is $range. $worthMentioning'));
    } else if (long >= repeatsToFlag) {
      items.add(CheckItem('frequency', 'How often periods come', CheckStatus.flag,
          '$long of your last $m cycles were longer than ${limits.longestCycle} days. The usual range is $range. If you missed logging a period, add it and this will update. $worthMentioning'));
    } else if (short + long == 1) {
      items.add(CheckItem('frequency', 'How often periods come', CheckStatus.ok,
          'One of your last $m cycles was outside the usual $range. One unusual cycle on its own is common.'));
    } else {
      items.add(CheckItem('frequency', 'How often periods come', CheckStatus.ok,
          m == 1 ? 'Your cycle was within the usual $range.' : 'Your last $m cycles were all within the usual $range.'));
    }
  }

  // 2. How regular cycles are: shortest to longest of the cycles used for
  // estimates in the last year.
  final usedRecent = s.cycles.where((c) => c.used && !c.start.isBefore(since)).toList();
  if (limits.maxVariation == null) {
    items.add(CheckItem('regularity', 'How regular cycles are', CheckStatus.notChecked, ageRange == 'Under 18'
        ? 'Not checked under 18: cycles often vary a lot in the first years after periods start.'
        : 'Not checked over 45: cycles often become less regular approaching menopause.'));
  } else if (settings['context'] == 'Perimenopause') {
    items.add(const CheckItem('regularity', 'How regular cycles are', CheckStatus.notChecked,
        'Not checked while your life situation is set to perimenopause, when cycles often become less regular.'));
  } else if (usedRecent.length < 3) {
    items.add(const CheckItem('regularity', 'How regular cycles are', CheckStatus.needsData, 'Needs three cycles from the last year.'));
  } else {
    final lo = usedRecent.map((c) => c.length).reduce(math.min);
    final hi = usedRecent.map((c) => c.length).reduce(math.max);
    final spread = hi - lo;
    final limit = limits.maxVariation!;
    final ageNote = ageRange == null
        ? ' Add your age range in Settings for a more precise check: the limit is 7 or 9 days depending on age.'
        : '';
    if (spread > limit) {
      items.add(CheckItem('regularity', 'How regular cycles are', CheckStatus.flag,
          'Your cycles in the last year ranged from $lo to $hi days, a difference of ${_days(spread)}. Medical guidelines call more than $limit days irregular${ageRange == null ? '' : ' at $ageRange'}.$ageNote $worthMentioning'));
    } else {
      items.add(CheckItem('regularity', 'How regular cycles are', CheckStatus.ok,
          'Your cycles in the last year ranged from $lo to $hi days, within the usual difference of up to $limit days.$ageNote'));
    }
  }

  // 3. How long periods last.
  final periods = s.periods.where((p) => p.lengthKnown && !p.start.isBefore(since)).toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  final recentPeriods = periods.take(checkWindow).toList();
  int len(Period p) => p.end!.difference(p.start).inDays + 1;
  if (recentPeriods.isEmpty) {
    items.add(const CheckItem('duration', 'How long periods last', CheckStatus.needsData, 'Needs a period with an end date.'));
  } else {
    final long = recentPeriods.where((p) => len(p) > limits.longestPeriod).length;
    final m = recentPeriods.length;
    if (long >= repeatsToFlag) {
      items.add(CheckItem('duration', 'How long periods last', CheckStatus.flag,
          '$long of your last $m periods lasted more than ${limits.longestPeriod} days. $worthMentioning'));
    } else {
      items.add(CheckItem('duration', 'How long periods last', CheckStatus.ok, long == 1
          ? 'One of your last $m periods lasted more than ${limits.longestPeriod} days. One long period on its own is common.'
          : m == 1
          ? 'Your period lasted ${_days(len(recentPeriods.first))}, within the usual ${limits.longestPeriod} days or less.'
          : 'Your last $m periods all lasted ${limits.longestPeriod} days or less.'));
    }
  }

  // 4. Time since the last period.
  final last = s.periods.last;
  final since0 = t.difference(last.start).inDays;
  if (last.ongoing) {
    items.add(const CheckItem('absent', 'Time since your last period', CheckStatus.ok, 'Your period is on now.'));
  } else if (since0 >= absentDays) {
    items.add(CheckItem('absent', 'Time since your last period', CheckStatus.flag,
        'Your last period started $since0 days ago. If you\'ve had one since, log it. If you haven\'t, and you aren\'t pregnant, breastfeeding or using hormonal contraception, $worthMentioning'));
  } else {
    items.add(CheckItem('absent', 'Time since your last period', CheckStatus.ok, 'Your last period started ${_days(since0)} ago.'));
  }
  return CycleCheck(items);
}

/// The user's usual period length from their own completed periods.
class PeriodLength {
  /// Median length in days, and the shortest and longest of the periods used.
  final int typical, shortest, longest, count;
  const PeriodLength(this.typical, this.shortest, this.longest, this.count);
}

int _median(List<int> values) {
  final s = [...values]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : ((s[m - 1] + s[m]) / 2).round();
}

/// Median of the last [checkWindow] periods whose length is known. Needs two.
PeriodLength? periodLength(CycleState s) {
  final done = s.periods.where((p) => p.lengthKnown).toList()..sort((a, b) => b.start.compareTo(a.start));
  final lengths = done.take(checkWindow).map((p) => p.end!.difference(p.start).inDays + 1).toList();
  if (lengths.length < 2) return null;
  return PeriodLength(_median(lengths), lengths.reduce(math.min), lengths.reduce(math.max), lengths.length);
}

/// How accurate the estimate would have been for the user's own recent
/// periods. Each period is estimated with today's method from only the cycles
/// recorded before it, exactly as the app works going forward.
class TrackRecord {
  final int checked, insideRange, withinTwoDays;

  /// Median and largest miss in days, ignoring direction.
  final int typicalMiss, largestMiss;
  const TrackRecord(this.checked, this.insideRange, this.withinTwoDays, this.typicalMiss, this.largestMiss);
}

TrackRecord? trackRecord(CycleState s) {
  final p = s.periods, c = s.cycles;
  final misses = <int>[];
  var inside = 0;
  for (var k = p.length - 1; k >= 1 && misses.length < checkWindow; k--) {
    // Cycle k-1 runs from period k-1 to period k. Skip cycles the estimate
    // wouldn't use (excluded, implausible or before a life-situation change).
    if (k - 1 >= c.length || !c[k - 1].used) continue;
    final e = estimateNext(p[k - 1].start, c.sublist(0, k - 1));
    if (e == null) continue;
    final actual = p[k].start;
    misses.add(actual.difference(e.expected).inDays.abs());
    if (!actual.isBefore(e.earliest) && !actual.isAfter(e.latest)) inside++;
  }
  if (misses.length < minTrackRecord) return null;
  return TrackRecord(
    misses.length,
    inside,
    misses.where((m) => m <= 2).length,
    _median(misses),
    misses.reduce(math.max),
  );
}

/// Calm guidance when today is past the estimated range.
///
/// With 3+ cycles it says how many of the user's own recent cycles had already
/// started by this cycle day, so the reader can see how unusual this is for
/// them. It never uses alarm language.
String lateGuidance(CycleState s) {
  final dayOfCycle = s.cycleDay ?? 0;
  final used = s.used.toList()..sort((a, b) => b.start.compareTo(a.start));
  final recent = used.take(12).toList();
  final parts = <String>[];
  if (recent.length >= 3) {
    final started = recent.where((c) => c.length < dayOfCycle).length;
    final n = recent.length;
    parts.add(started == n
        ? 'All of your last $n cycles had started by cycle day $dayOfCycle, so this one is longer than your recent ones.'
        : '$started of your last $n cycles had started by cycle day $dayOfCycle.');
  }
  parts.add('A period that comes a few days late is common. Stress, illness, travel and changes in sleep, exercise or weight can all delay one.');
  parts.add('If there\'s any chance you could be pregnant, most home pregnancy tests can be used from the first day of a missed period.');
  parts.add('If no period comes for $absentDays days, or you\'re worried, talk to a doctor.');
  return parts.join(' ');
}
