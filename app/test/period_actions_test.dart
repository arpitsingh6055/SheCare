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
    expect(periods[0].endInferred, isFalse);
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
}
