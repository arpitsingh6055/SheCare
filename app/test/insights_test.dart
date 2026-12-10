// Cycle health check, usual period length, track record, late guidance and
// ovulation (LH) tests. Expected values are worked out by hand from
// docs/PREDICTION_METHOD.md, section 11.

import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/insights.dart';
import 'package:avela/modes.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

/// Period starts separated by [lengths], each [bleed] days long with an
/// explicit end on its last day.
List<DailyLog> history(DateTime first, List<int> lengths, {int bleed = 5}) {
  final logs = <DailyLog>[];
  var start = first;
  for (var i = 0; i <= lengths.length; i++) {
    for (var k = 0; k < bleed; k++) {
      logs.add(DailyLog(
        date: dateKey(start.add(Duration(days: k))),
        flow: k < 2 ? 'Heavy' : 'Light',
        periodStart: k == 0,
        periodEnd: k == bleed - 1,
      ));
    }
    if (i < lengths.length) start = start.add(Duration(days: lengths[i]));
  }
  return logs;
}

/// One period of [length] days from [start], with an explicit end.
List<DailyLog> period(DateTime start, int length) => [
  for (var k = 0; k < length; k++)
    DailyLog(
      date: dateKey(start.add(Duration(days: k))),
      flow: 'Medium',
      periodStart: k == 0,
      periodEnd: k == length - 1,
    ),
];

DailyLog lh(DateTime date, [String result = 'positive']) => DailyLog(date: dateKey(date), measures: {lhTestKey: result});

CycleCheck check(List<DailyLog> logs, DateTime today, [Map<String, dynamic> settings = const {}]) =>
    cycleCheck(cycleState(logs, today, contextSince: settings['contextSince'] as String?, paused: !regularForecastAllowed(settings)), settings, today);

CheckStatus statusOf(CycleCheck c, String id) => c.items.firstWhere((i) => i.id == id).status;

void main() {
  group('reference limits', () {
    test('adult limits follow FIGO, with regularity depending on age', () {
      expect(limitsFor('18–25').maxVariation, 9);
      expect(limitsFor('26–41').maxVariation, 7);
      expect(limitsFor('42–45').maxVariation, 9);
      expect(limitsFor('26–41').shortestCycle, 24);
      expect(limitsFor('26–41').longestCycle, 38);
      expect(limitsFor('26–41').longestPeriod, 8);
    });
    test('under 18 uses adolescent limits and skips regularity; no age is lenient', () {
      final teen = limitsFor('Under 18');
      expect([teen.shortestCycle, teen.longestCycle, teen.longestPeriod, teen.maxVariation], [21, 45, 7, null]);
      expect(limitsFor('Over 45').maxVariation, isNull);
      expect(limitsFor(null).maxVariation, 9);
    });
  });

  group('cycle health check', () {
    test('regular cycles pass every check', () {
      // Starts Jan 1, Jan 29, Feb 27, Mar 27, Apr 26. Today is 14 days later.
      final c = check(history(d(2026, 1, 1), [28, 29, 28, 30]), d(2026, 5, 10));
      expect(c.items.map((i) => i.id), ['frequency', 'regularity', 'duration', 'absent']);
      expect(c.items.every((i) => i.status == CheckStatus.ok), isTrue);
      expect(c.flags, isEmpty);
    });

    test('two short cycles are flagged, with doctor wording and no diagnosis', () {
      final c = check(history(d(2026, 1, 1), [22, 22, 28]), d(2026, 3, 20));
      expect(c.flags.map((f) => f.id), ['frequency']);
      expect(c.flags.single.detail, contains('shorter than 24 days'));
      expect(c.flags.single.detail, contains('worth mentioning to a doctor'));
      expect(c.flags.single.detail, contains('isn\'t a diagnosis'));
    });

    test('one unusual cycle on its own is not flagged', () {
      final c = check(history(d(2026, 1, 1), [22, 28, 28]), d(2026, 3, 30));
      expect(statusOf(c, 'frequency'), CheckStatus.ok);
      expect(c.items.firstWhere((i) => i.id == 'frequency').detail, contains('common'));
    });

    test('regularity limit depends on the age range', () {
      // Cycles 26, 34, 28: a difference of 8 days.
      final logs = history(d(2026, 1, 1), [26, 34, 28]);
      final today = d(2026, 4, 9);
      expect(statusOf(check(logs, today, {'ageRange': '26–41'}), 'regularity'), CheckStatus.flag);
      expect(statusOf(check(logs, today, {'ageRange': '18–25'}), 'regularity'), CheckStatus.ok);
      final noAge = check(logs, today).items.firstWhere((i) => i.id == 'regularity');
      expect(noAge.status, CheckStatus.ok);
      expect(noAge.detail, contains('Add your age range'));
    });

    test('long cycles are normal under 18 but flagged for adults', () {
      final logs = history(d(2026, 1, 1), [42, 44, 40]);
      final today = d(2026, 5, 17);
      final teen = check(logs, today, {'ageRange': 'Under 18'});
      expect(statusOf(teen, 'frequency'), CheckStatus.ok);
      expect(statusOf(teen, 'regularity'), CheckStatus.notChecked);
      expect(statusOf(check(logs, today, {'ageRange': '26–41'}), 'frequency'), CheckStatus.flag);
    });

    test('very long gaps count, with a hint about missed logs', () {
      final logs = history(d(2026, 1, 1), [65, 70, 28]);
      final c = check(logs, d(2026, 1, 1).add(const Duration(days: 65 + 70 + 28 + 10)));
      expect(statusOf(c, 'frequency'), CheckStatus.flag);
      expect(c.items.firstWhere((i) => i.id == 'frequency').detail, contains('missed logging'));
    });

    test('periods longer than 8 days twice are flagged', () {
      final c = check(history(d(2026, 1, 1), [28, 28], bleed: 10), d(2026, 3, 10));
      expect(statusOf(c, 'duration'), CheckStatus.flag);
      expect(c.items.firstWhere((i) => i.id == 'duration').detail, contains('more than 8 days'));
    });

    test('no period for 90 days is flagged', () {
      final logs = history(d(2026, 1, 1), [28]);
      final c = check(logs, d(2026, 1, 29).add(const Duration(days: 95)));
      expect(statusOf(c, 'absent'), CheckStatus.flag);
      expect(statusOf(check(logs, d(2026, 1, 29).add(const Duration(days: 60))), 'absent'), CheckStatus.ok);
    });

    test('not enough data is said plainly', () {
      final c = check(history(d(2026, 1, 1), []), d(2026, 1, 20));
      expect(statusOf(c, 'frequency'), CheckStatus.needsData);
      expect(statusOf(c, 'regularity'), CheckStatus.needsData);
    });

    test('skipped while estimates are paused, and regularity skipped in perimenopause', () {
      final logs = history(d(2026, 1, 1), [22, 22, 28]);
      final paused = check(logs, d(2026, 3, 20), {'context': 'Pregnancy / pause'});
      expect(paused.items, isEmpty);
      expect(paused.skipped, isNotNull);
      final peri = check(history(d(2026, 1, 1), [26, 40, 28]), d(2026, 4, 15), {'context': 'Perimenopause'});
      expect(statusOf(peri, 'regularity'), CheckStatus.notChecked);
    });

    test('flags reach the Today prompts once, and replace the old 21–35 rule', () {
      final prompts = healthPrompts(history(d(2026, 1, 1), [22, 22, 28]), {}, d(2026, 3, 20));
      expect(prompts.where((p) => p.id.startsWith('check-frequency')).length, 1);
      // Cycles of 36 days were flagged by the old adult 21–35 rule but are
      // within the FIGO range of 24–38.
      expect(healthPrompts(history(d(2026, 1, 1), [36, 36, 36]), {}, d(2026, 5, 20)), isEmpty);
    });
  });

  group('usual period length', () {
    test('median and range of recent periods with a known length', () {
      final logs = [...period(d(2026, 1, 1), 4), ...period(d(2026, 1, 29), 6), ...period(d(2026, 2, 26), 5), ...period(d(2026, 3, 26), 5)];
      final p = periodLength(cycleState(logs, d(2026, 4, 10)))!;
      expect([p.typical, p.shortest, p.longest, p.count], [5, 4, 6, 4]);
    });
    test('needs two periods', () {
      expect(periodLength(cycleState(period(d(2026, 1, 1), 5), d(2026, 1, 20))), isNull);
    });
  });

  group('track record', () {
    test('each past period is estimated from earlier cycles only', () {
      // Six starts 28 days apart. The first estimate (no history) uses 29 days
      // and is 1 day off; the next four are exact.
      final r = trackRecord(cycleState(history(d(2026, 1, 1), [28, 28, 28, 28, 28]), d(2026, 6, 1)))!;
      expect([r.checked, r.insideRange, r.withinTwoDays, r.typicalMiss, r.largestMiss], [5, 5, 5, 0, 1]);
    });
    test('needs three checked periods, and skips excluded cycles', () {
      expect(trackRecord(cycleState(history(d(2026, 1, 1), [28, 28]), d(2026, 3, 10))), isNull);
      final logs = history(d(2026, 1, 1), [28, 28, 28, 28, 28]);
      logs.firstWhere((l) => l.date == '2026-01-01').excluded = true;
      expect(trackRecord(cycleState(logs, d(2026, 6, 1)))!.checked, 4);
    });
  });

  group('late guidance', () {
    test('compares with the user\'s own cycles and stays calm', () {
      // Starts Jan 1, Jan 29, Feb 26, Mar 26. Range ends Apr 25. Apr 28 is cycle day 34.
      final s = cycleState(history(d(2026, 1, 1), [28, 28, 28]), d(2026, 4, 28));
      expect(s.status, Status.late);
      final g = lateGuidance(s);
      expect(g, contains('All of your last 3 cycles had started by cycle day 34'));
      expect(g, contains('pregnancy test'));
      expect(g, contains('90 days'));
    });
    test('with few cycles it gives general guidance only', () {
      final s = cycleState(history(d(2026, 1, 1), [28]), d(2026, 3, 6));
      expect(s.status, Status.late);
      expect(lateGuidance(s), isNot(contains('of your last')));
    });
  });

  group('ovulation tests', () {
    // Starts Jan 1, Jan 29, Feb 26, Mar 26; expected next start Apr 23 (Apr 21–25).
    final base = history(d(2026, 1, 1), [28, 28, 28]);

    test('two cycles with a positive test give a personal luteal phase', () {
      // Jan 14 positive: ovulation Jan 15, next start Jan 29: 14 days.
      // Feb 13 positive: ovulation Feb 14, next start Feb 26: 12 days. Median 13.
      final e = cycleState([...base, lh(d(2026, 1, 14)), lh(d(2026, 2, 13))], d(2026, 4, 5)).estimate!;
      expect([e.lutealDays, e.lutealCycles], [13, 2]);
      expect(e.expected, d(2026, 4, 23));
      expect(e.ovulation, d(2026, 4, 10));
      expect(e.fertileStart, d(2026, 4, 3));
      expect(e.fertileEnd, d(2026, 4, 12));
    });

    test('one cycle, negative, early or implausible tests keep the 14-day default', () {
      final today = d(2026, 4, 5);
      expect(cycleState([...base, lh(d(2026, 1, 14))], today).estimate!.lutealCycles, 0);
      expect(cycleState([...base, lh(d(2026, 1, 14)), lh(d(2026, 2, 13), 'negative')], today).estimate!.lutealCycles, 0);
      // Cycle day 3 is ignored; Jan 6 gives 22 days, which is implausible.
      final e = cycleState([...base, lh(d(2026, 1, 3)), lh(d(2026, 1, 6)), lh(d(2026, 2, 13))], today).estimate!;
      expect([e.lutealDays, e.lutealCycles], [defaultLutealDays, 0]);
      expect(e.ovulation, d(2026, 4, 9));
    });

    test('a positive test this cycle anchors ovulation and the fertile window, not the period date', () {
      final s = cycleState([...base, lh(d(2026, 4, 8))], d(2026, 4, 9));
      final e = s.estimate!;
      expect(e.lhPositive, d(2026, 4, 8));
      expect(e.ovulation, d(2026, 4, 9));
      expect(e.fertileStart, d(2026, 4, 4));
      expect(e.fertileEnd, d(2026, 4, 9));
      expect(e.expected, d(2026, 4, 23));
      expect(e.earliest, d(2026, 4, 21));
      // Later cycles go back to the calendar rule.
      expect(e.shifted(1).lhPositive, isNull);
      expect(e.shifted(1).ovulation, d(2026, 5, 7));
      expect(CalendarModel(s, [...base, lh(d(2026, 4, 8))], d(2026, 4, 9)).info(d(2026, 4, 9)).kind, DayKind.ovulation);
    });

    test('a test dated after today is ignored until that day', () {
      expect(cycleState([...base, lh(d(2026, 4, 12))], d(2026, 4, 9)).estimate!.lhPositive, isNull);
    });
  });
}
