// Period start/end/edit/delete rules (docs/PREDICTION_METHOD.md §2).

import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/period_actions.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

List<DailyLog> apply(List<DailyLog> logs, Change c) {
  final byDate = {for (final l in logs) l.date: l};
  for (final k in c.delete) {
    byDate.remove(k);
  }
  for (final l in c.save) {
    byDate[l.date] = l;
  }
  return byDate.values.toList();
}

/// A finished period recorded with explicit start and end markers.
List<DailyLog> rec(DateTime start, DateTime end) => [
  DailyLog(date: dateKey(start), flow: 'Medium', periodStart: true),
  DailyLog(date: dateKey(end), flow: 'Light', periodEnd: true),
];

void main() {
  final today = d(2026, 3, 20);

  test('start, then end, gives a recorded period', () {
    var logs = apply([], startPeriod([], d(2026, 3, 15), 'Heavy', today));
    expect(periodsFrom(logs, today).single.ongoing, isTrue);
    logs = apply(logs, endPeriod(logs, d(2026, 3, 19), today));
    final p = periodsFrom(logs, today).single;
    expect(p.end, d(2026, 3, 19));
    expect(p.endInferred, isFalse);
  });

  test('future starts and spotting-only starts are refused', () {
    expect(() => startPeriod([], d(2026, 3, 21), 'Light', today), throwsA(isA<PeriodError>()));
    expect(() => startPeriod([], d(2026, 3, 10), 'Spotting', today), throwsA(isA<PeriodError>()));
  });

  test('duplicate start and a start inside a period are refused', () {
    final logs = rec(d(2026, 3, 1), d(2026, 3, 5));
    expect(() => startPeriod(logs, d(2026, 3, 1), 'Light', today), throwsA(isA<PeriodError>()));
    expect(() => startPeriod(logs, d(2026, 3, 3), 'Light', today), throwsA(isA<PeriodError>()));
  });

  test('backdated start is allowed between periods', () {
    var logs = rec(d(2026, 3, 1), d(2026, 3, 5));
    logs = apply(logs, startPeriod(logs, d(2026, 2, 2), 'Light', today));
    final starts = periodsFrom(logs, today).map((p) => p.start).toList();
    expect(starts, [d(2026, 2, 2), d(2026, 3, 1)]);
  });

  test('ending is refused with nothing ongoing, before the start or in the future', () {
    expect(() => endPeriod([], d(2026, 3, 1), today), throwsA(isA<PeriodError>()));
    final logs = apply([], startPeriod([], d(2026, 3, 15), 'Heavy', today));
    expect(() => endPeriod(logs, d(2026, 3, 14), today), throwsA(isA<PeriodError>()));
    expect(() => endPeriod(logs, d(2026, 3, 21), today), throwsA(isA<PeriodError>()));
  });

  test('editing moves the start and end and keeps notes', () {
    var logs = rec(d(2026, 3, 1), d(2026, 3, 5));
    logs = [...logs, DailyLog(date: '2026-03-02', flow: 'Heavy', notes: 'keep me')];
    final p = periodsFrom(logs, today).single;
    logs = apply(logs, editPeriod(logs, p, d(2026, 2, 28), d(2026, 3, 4), today));
    final q = periodsFrom(logs, today).single;
    expect([q.start, q.end], [d(2026, 2, 28), d(2026, 3, 4)]);
    expect(logs.firstWhere((l) => l.date == '2026-03-02').notes, 'keep me');
  });

  test('edits that overlap, run over 20 days or leave an old period open are refused', () {
    final logs = [...rec(d(2026, 2, 1), d(2026, 2, 5)), ...rec(d(2026, 3, 1), d(2026, 3, 5))];
    final first = periodsFrom(logs, today).first;
    expect(() => editPeriod(logs, first, d(2026, 2, 1), d(2026, 3, 2), today), throwsA(isA<PeriodError>()));
    expect(() => editPeriod(logs, first, d(2026, 2, 1), d(2026, 2, 25), today), throwsA(isA<PeriodError>()));
    expect(() => editPeriod(logs, first, d(2026, 2, 1), null, today), throwsA(isA<PeriodError>()));
  });

  test('deleting a period clears markers but keeps flow and symptoms', () {
    var logs = rec(d(2026, 3, 1), d(2026, 3, 5));
    logs = logs.map((l) => l.date == '2026-03-01' ? (DailyLog.fromJson(l.toJson())..tags = ['Cramps']) : l).toList();
    logs = apply(logs, deletePeriod(logs, periodsFrom(logs, today).single, today));
    expect(periodsFrom(logs, today), isEmpty);
    expect(logs.firstWhere((l) => l.date == '2026-03-01').tags, ['Cramps']);
    expect(logs.where((l) => l.periodStart || l.periodEnd), isEmpty);
  });

  test('onboarding answers become whole periods, latest may stay open', () {
    final logs = onboardingLogs([d(2026, 3, 16), d(2026, 1, 19), d(2026, 2, 16)], 5, today);
    final periods = periodsFrom(logs, today);
    expect(periods.map((p) => p.start), [d(2026, 1, 19), d(2026, 2, 16), d(2026, 3, 16)]);
    expect(periods[0].end, d(2026, 1, 23));
    // The end came from "usually lasts 5 days", not a remembered date: it is
    // drawn but flagged, and not counted as a known length.
    expect(periods[0].endInferred, isTrue);
    expect(periods[0].endFromUsual, isTrue);
    expect(periods[0].lengthKnown, isFalse);
    expect(periods[1].end, d(2026, 2, 20));
    // Mar 16 + 4 = Mar 20 is today, so the latest period is left open.
    expect(periods[2].ongoing, isTrue);
  });

  test('onboarding without a typical length records starts only', () {
    final logs = onboardingLogs([d(2026, 1, 19), d(2026, 2, 16)], null, today);
    expect(logs.where((l) => l.periodEnd), isEmpty);
    expect(periodsFrom(logs, today).length, 2);
  });

  test('onboarding skips duplicate starts instead of failing', () {
    final logs = onboardingLogs([d(2026, 2, 16), d(2026, 2, 16), d(2026, 2, 18)], 5, today);
    expect(periodsFrom(logs, today).length, 1);
  });

  group('a start just before a logged period corrects it (reported bug)', () {
    test('logged today, then "it started 2 days ago": one period from 2 days ago', () {
      var logs = apply([], startPeriod([], today, 'Medium', today));
      final c = startPeriod(logs, d(2026, 3, 18), 'Heavy', today);
      expect(c.summary, 'Period start moved from Mar 20 to Mar 18');
      logs = apply(logs, c);
      final periods = periodsFrom(logs, today);
      expect(periods, hasLength(1));
      expect(periods.single.start, d(2026, 3, 18));
      expect(periods.single.ongoing, isTrue);
      final s = cycleState(logs, today);
      expect(s.status, Status.onPeriod);
      expect(s.current!.start, d(2026, 3, 18));
      // The chosen flow lands on the new first day, and the old first day
      // keeps its bleeding record.
      final byDate = {for (final l in logs) l.date: l};
      expect(byDate[dateKey(d(2026, 3, 18))]!.flow, 'Heavy');
      expect(byDate[dateKey(today)]!.flow, 'Medium');
      expect(byDate[dateKey(today)]!.periodStart, isFalse);
    });

    test('a finished period keeps its recorded end when its start moves earlier', () {
      var logs = rec(d(2026, 3, 5), d(2026, 3, 9));
      logs = apply(logs, startPeriod(logs, d(2026, 3, 3), 'Light', today));
      final p = periodsFrom(logs, today).single;
      expect(p.start, d(2026, 3, 3));
      expect(p.end, d(2026, 3, 9));
    });

    test('undo data: nothing is deleted that held a record', () {
      final logs = apply([], startPeriod([], today, 'Medium', today));
      expect(startPeriod(logs, d(2026, 3, 18), 'Medium', today).delete, isEmpty);
    });

    test('8 to 14 days before the next period is refused with a reason, not saved as a tiny cycle', () {
      final logs = apply([], startPeriod([], today, 'Medium', today));
      expect(
        () => startPeriod(logs, d(2026, 3, 10), 'Medium', today),
        throwsA(isA<PeriodError>().having((e) => e.message, 'message', contains('only 10 days before'))),
      );
    });

    test('a real earlier period (a normal cycle before) is still added', () {
      final logs = apply([], startPeriod([], today, 'Medium', today));
      final c = startPeriod(logs, d(2026, 2, 20), 'Medium', today);
      expect(c.summary, isNull);
      expect(periodsFrom(apply(logs, c), today), hasLength(2));
    });

    test('moving the start into the previous period is refused', () {
      var logs = [...rec(d(2026, 3, 1), d(2026, 3, 6)), ...apply([], startPeriod([], d(2026, 3, 12), 'Medium', today))];
      expect(() => startPeriod(logs, d(2026, 3, 6), 'Medium', today), throwsA(isA<PeriodError>()));
      logs = apply(logs, startPeriod(logs, d(2026, 3, 8), 'Medium', today));
      expect(periodsFrom(logs, today).map((p) => p.start), [d(2026, 3, 1), d(2026, 3, 8)]);
    });
  });

  test('data saved by the old build (a stray 1-day period 2 days before) is folded in by Change date', () {
    // What the old build wrote: a start today, then a separate start 2 days earlier.
    final logs = [
      DailyLog(date: dateKey(today), flow: 'Medium', periodStart: true),
      DailyLog(date: dateKey(d(2026, 3, 18)), flow: 'Medium', periodStart: true),
    ];
    final current = periodsFrom(logs, today).last;
    final c = editPeriod(logs, current, d(2026, 3, 18), null, today);
    expect(c.summary, contains('Mar 18'));
    final after = periodsFrom(apply(logs, c), today);
    expect(after, hasLength(1));
    expect(after.single.start, d(2026, 3, 18));
    expect(after.single.ongoing, isTrue);
  });

  test('a partial overlap is still refused', () {
    final logs = [...rec(d(2026, 3, 1), d(2026, 3, 6)), DailyLog(date: dateKey(d(2026, 3, 15)), flow: 'Medium', periodStart: true)];
    final current = periodsFrom(logs, today).last;
    expect(() => editPeriod(logs, current, d(2026, 3, 4), null, today), throwsA(isA<PeriodError>()));
  });
}
