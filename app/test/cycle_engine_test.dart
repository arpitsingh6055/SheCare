// Synthetic-history tests for the cycle engine. Every expected value here is
// worked out by hand from docs/PREDICTION_METHOD.md.

import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

/// Period starts separated by [lengths], each with [bleed] logged bleeding
/// days and an explicit end on the last of them.
List<DailyLog> history(
  DateTime first,
  List<int> lengths, {
  int bleed = 5,
  bool withEnd = true,
}) {
  final logs = <DailyLog>[];
  var start = first;
  for (var i = 0; i <= lengths.length; i++) {
    for (var k = 0; k < bleed; k++) {
      logs.add(
        DailyLog(
          date: dateKey(start.add(Duration(days: k))),
          flow: k < 2 ? 'Heavy' : 'Light',
          periodStart: k == 0,
          periodEnd: withEnd && k == bleed - 1,
        ),
      );
    }
    if (i < lengths.length) start = start.add(Duration(days: lengths[i]));
  }
  return logs;
}

void main() {
  group('periods', () {
    test('recorded end wins', () {
      final p = periodsFrom(history(d(2026, 1, 1), [28]), d(2026, 3, 1));
      expect(p.length, 2);
      expect(p.first.end, d(2026, 1, 5));
      expect(p.first.endInferred, isFalse);
    });

    test('missing end is inferred from bleeding with one-day gaps', () {
      final logs = [
        DailyLog(date: '2026-01-01', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-01-02', flow: 'Medium'),
        // 01-03 not logged: a one-day gap is tolerated
        DailyLog(date: '2026-01-04', flow: 'Light'),
        DailyLog(date: '2026-01-07', flow: 'Light'), // two-day gap ends it
      ];
      final p = periodsFrom(logs, d(2026, 2, 1)).single;
      expect(p.end, d(2026, 1, 4));
      expect(p.endInferred, isTrue);
    });

    test('latest period with no end is ongoing for up to 10 days', () {
      final logs = [DailyLog(date: '2026-01-01', flow: 'Medium', periodStart: true)];
      expect(periodsFrom(logs, d(2026, 1, 10)).single.ongoing, isTrue);
      final later = periodsFrom(logs, d(2026, 1, 11)).single;
      expect(later.ongoing, isFalse);
      expect(later.end, d(2026, 1, 1));
    });

    test('spotting alone never starts a period', () {
      final logs = [DailyLog(date: '2026-01-01', flow: 'Spotting')];
      expect(periodsFrom(logs, d(2026, 1, 5)), isEmpty);
      expect(cycleState(logs, d(2026, 1, 5)).status, Status.empty);
    });

    test('backdated start inserted between existing starts splits a cycle', () {
      final logs = history(d(2026, 1, 1), [56]);
      expect(cyclesOf(periodsFrom(logs, d(2026, 4, 1)), logs).single.length, 56);
      logs.add(DailyLog(date: '2026-01-29', flow: 'Medium', periodStart: true));
      final cycles = cyclesOf(periodsFrom(logs, d(2026, 4, 1)), logs);
      expect(cycles.map((c) => c.length), [28, 28]);
    });
  });

  test('a start inside an earlier period gives an unusable short cycle', () {
    final logs = history(d(2026, 1, 1), [28]);
    logs.add(DailyLog(date: '2026-01-31', flow: 'Medium', periodStart: true));
    final c = cyclesOf(periodsFrom(logs, d(2026, 3, 1)), logs);
    expect(c.last.use, CycleUse.outOfRange);
  });

  group('cycle lengths', () {
    test('length is start-to-start', () {
      final logs = history(d(2026, 1, 1), [27, 31]);
      final c = cyclesOf(periodsFrom(logs, d(2026, 4, 1)), logs);
      expect(c.map((x) => x.length), [27, 31]);
    });

    test('implausible lengths stay in history but are not used', () {
      final logs = history(d(2026, 1, 1), [28, 95, 12, 28]);
      final c = cyclesOf(periodsFrom(logs, d(2026, 8, 1)), logs);
      expect(c.length, 4);
      expect(c.map((x) => x.use), [
        CycleUse.used,
        CycleUse.outOfRange,
        CycleUse.outOfRange,
        CycleUse.used,
      ]);
    });

    test('user exclusion is respected and visible', () {
      final logs = history(d(2026, 1, 1), [28, 40, 28]);
      logs.firstWhere((l) => l.date == '2026-01-29').excluded = true;
      final c = cyclesOf(periodsFrom(logs, d(2026, 6, 1)), logs);
      expect(c[1].use, CycleUse.excludedByUser);
      final e = estimateNext(d(2026, 4, 7), c)!;
      expect(e.cycleLength, 28);
    });

    test('cycles before a life-context change are not used', () {
      final logs = history(d(2026, 1, 1), [40, 28, 28]);
      final c = cyclesOf(periodsFrom(logs, d(2026, 6, 1)), logs, contextSince: '2026-02-01');
      expect(c.first.use, CycleUse.beforeContext);
    });
  });

  group('estimates', () {
    test('no history: 28-day default with a ±5 day range', () {
      final e = estimateNext(d(2026, 1, 1), const [])!;
      expect(e.basis, Basis.typical);
      expect(e.expected, d(2026, 1, 29));
      expect(e.earliest, d(2026, 1, 24));
      expect(e.latest, d(2026, 2, 3));
      expect(e.ovulation, d(2026, 1, 15));
      expect(e.fertileStart, d(2026, 1, 5)); // earliest - 19
      expect(e.fertileEnd, d(2026, 1, 20)); // latest - 14
    });

    test('regular 28-day cycles', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28, 28, 28, 28]);
      final s = cycleState(logs, d(2026, 7, 1));
      final e = s.estimate!;
      expect(e.basis, Basis.personal);
      expect(e.spread, Spread.consistent);
      expect(e.cycleLength, 28);
      // last start = Jan 1 + 168 days = Jun 18
      expect(s.latest!.start, d(2026, 6, 18));
      expect(e.expected, d(2026, 7, 16));
      expect(e.earliest, d(2026, 7, 14)); // minimum half-width 2
      expect(e.latest, d(2026, 7, 18));
      expect(s.cycleDay, 14);
      expect(s.daysUntil, 15);
      expect(s.status, Status.between);
    });

    test('consistent short (24) and long (35) cycles', () {
      expect(estimateNext(d(2026, 1, 1), _used([24, 24, 24, 24]))!.cycleLength, 24);
      final long = estimateNext(d(2026, 1, 1), _used([35, 35, 35]))!;
      expect(long.cycleLength, 35);
      expect(long.ovulation, d(2026, 1, 22)); // 35 - 14 = day 22
    });

    test('median resists a single outlier better than the mean', () {
      final e = estimateNext(d(2026, 1, 1), _used([28, 28, 28, 28, 45]))!;
      expect(e.cycleLength, 28);
      // Spread is still shown honestly: 45-28 = 17 → half-width 9.
      expect(e.latest.difference(e.expected).inDays, 9);
      expect(e.spread, Spread.veryVaried);
    });

    test('gradually lengthening cycles follow the recent window', () {
      // Only the 6 most recent count: 30,31,32,33,34,35 → median 32.5 → 33
      final e = estimateNext(
        d(2026, 1, 1),
        _used([24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35]),
      )!;
      expect(e.cycleLength, 33);
      expect(e.usedCycles, 6);
    });

    test('one or two cycles: personal length, at least ±4 days', () {
      final e = estimateNext(d(2026, 1, 1), _used([30]))!;
      expect(e.basis, Basis.early);
      expect(e.cycleLength, 30);
      expect(e.expected.difference(e.earliest).inDays, 4);
    });

    test('highly variable history withholds the estimate', () {
      expect(estimateNext(d(2026, 1, 1), _used([22, 30, 45])), isNull);
      final logs = history(d(2026, 1, 1), [22, 45, 30]);
      final s = cycleState(logs, d(2026, 5, 1));
      expect(s.estimate, isNull);
      expect(s.status, Status.noEstimate);
    });

    test('late: past the latest estimated start', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28]);
      // last start Mar 26, expected Apr 23, latest Apr 25
      final s = cycleState(logs, d(2026, 4, 28));
      expect(s.status, Status.late);
      expect(s.daysLate, 3);
      expect(CalendarModel(s, logs, d(2026, 4, 28)).projections, isEmpty);
    });

    test('due now inside the range', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28]);
      expect(cycleState(logs, d(2026, 4, 22)).status, Status.dueNow);
    });

    test('ongoing period', () {
      final logs = history(d(2026, 1, 1), [28, 28]);
      logs.add(DailyLog(date: '2026-03-26', flow: 'Medium', periodStart: true));
      final s = cycleState(logs, d(2026, 3, 28));
      expect(s.status, Status.onPeriod);
      expect(s.cycleDay, 3);
      expect(s.current!.start, d(2026, 3, 26));
    });

    test('paused predictions show no estimate', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28]);
      final s = cycleState(logs, d(2026, 4, 1), paused: true);
      expect(s.estimate, isNull);
      expect(s.status, Status.noEstimate);
    });

    test('correcting a start date recalculates everything', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28]);
      final before = cycleState(logs, d(2026, 4, 1)).estimate!.expected;
      final last = logs.firstWhere((l) => l.date == '2026-03-26');
      last.periodStart = false;
      logs.add(DailyLog(date: '2026-03-30', flow: 'Medium', periodStart: true));
      final after = cycleState(logs, d(2026, 4, 1)).estimate!.expected;
      expect(after.difference(before).inDays, 4); // start moved 4 days; median stays 28
    });

    test('averages: cycle and period length', () {
      final s = cycleState(history(d(2026, 1, 1), [26, 30], bleed: 4), d(2026, 4, 1));
      expect(s.averageCycle, 28);
      expect(s.averagePeriod, 4);
    });
  });

  group('calendar', () {
    test('recorded days win over estimates, past estimates are not drawn', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28]);
      final today = d(2026, 4, 10);
      final m = CalendarModel(cycleState(logs, today), logs, today);
      expect(m.info(d(2026, 3, 26)).kind, DayKind.period);
      expect(m.info(d(2026, 4, 1)).kind, DayKind.none); // past, no record
      expect(m.info(d(2026, 4, 23)).kind, DayKind.predicted);
      expect(m.info(d(2026, 4, 9)).kind, DayKind.none); // fertile but in the past
      expect(m.info(d(2026, 5, 7)).kind, DayKind.ovulation); // next cycle
    });

    test('fertility can be hidden', () {
      final logs = history(d(2026, 1, 1), [28, 28, 28]);
      final today = d(2026, 3, 30);
      final m = CalendarModel(cycleState(logs, today), logs, today, showFertility: false);
      expect(m.info(d(2026, 4, 9)).kind, DayKind.none);
    });

    test('spotting is distinct from period bleeding', () {
      final logs = [DailyLog(date: '2026-01-15', flow: 'Spotting')];
      final today = d(2026, 1, 20);
      final m = CalendarModel(cycleState(logs, today), logs, today);
      expect(m.info(d(2026, 1, 15)).kind, DayKind.spotting);
    });
  });

  test('leap day and month boundaries', () {
    final e = estimateNext(d(2028, 2, 1), _used([28, 28, 28]))!;
    expect(e.expected, d(2028, 2, 29));
  });

  test('a start dated after today is ignored until that day', () {
    final logs = [
      ...history(d(2026, 3, 1), [28], bleed: 5),
      DailyLog(date: '2026-04-10', flow: 'Heavy', periodStart: true),
    ];
    final s = cycleState(logs, d(2026, 4, 5));
    expect(s.latest!.start, d(2026, 3, 29));
    expect(s.cycleDay, 8);
    expect(cycleState(logs, d(2026, 4, 10)).cycleDay, 1);
  });
}

List<CycleRecord> _used(List<int> lengths) {
  var start = DateTime.utc(2025, 1, 1);
  final out = <CycleRecord>[];
  for (final l in lengths) {
    out.add(CycleRecord(start, l, CycleUse.used));
    start = start.add(Duration(days: l));
  }
  return out;
}
