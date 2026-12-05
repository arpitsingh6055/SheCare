// Reminder planning from the cycle estimate (docs/PREDICTION_METHOD.md §8).

import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

List<DailyLog> starts(List<DateTime> days) => [
  for (final s in days) ...[
    DailyLog(date: dateKey(s), flow: 'Heavy', periodStart: true),
    DailyLog(date: dateKey(s.add(const Duration(days: 4))), flow: 'Light', periodEnd: true),
  ],
];

void main() {
  // Two 28-day cycles: last start Mar 1, expected Mar 29 ((56 + 14.65) / 2.5
  // rounds to 28), range Mar 26–Apr 1 (±3 for two cycles with no spread),
  // fertile window from Mar 7.
  final logs = starts([d(2026, 1, 4), d(2026, 2, 1), d(2026, 3, 1)]);
  const all = ReminderPrefs(period: true, fertile: true, late: true);

  test('period, fertile and late reminders land on the documented days', () {
    final today = d(2026, 3, 5);
    final s = cycleState(logs, today);
    final byDate = {for (final e in plan(s, all, today)) e.kind: e.date};
    expect(byDate['period'], dateKey(s.estimate!.earliest.subtract(const Duration(days: 2))));
    expect(byDate['fertile'], dateKey(s.estimate!.fertileStart));
    expect(byDate['late'], dateKey(s.estimate!.latest.add(const Duration(days: 3))));
  });

  test('wording is neutral unless detail is chosen, and kind is never stored', () {
    final today = d(2026, 3, 8);
    final events = plan(cycleState(logs, today), all, today);
    for (final e in events) {
      expect(e.title, neutralTitle);
      expect(e.text, neutralText);
      expect(e.toJson().keys, unorderedEquals(['date', 'title', 'text']));
    }
    final detailed = plan(cycleState(logs, today), all.copyWith(detailed: true), today);
    expect(detailed.first.title, isNot(neutralTitle));
  });

  test('past dates are dropped and nothing is planned during a period', () {
    final late = d(2026, 3, 26);
    expect(plan(cycleState(logs, late), all, late).map((e) => e.kind), isNot(contains('fertile')));
    final onPeriod = [...logs, DailyLog(date: '2026-03-28', flow: 'Heavy', periodStart: true)];
    final t = d(2026, 3, 29);
    expect(plan(cycleState(onPeriod, t), all, t), isEmpty);
  });

  test('fertile reminder respects the fertility setting', () {
    final today = d(2026, 3, 8);
    final kinds = plan(cycleState(logs, today), all, today, fertility: false).map((e) => e.kind);
    expect(kinds, isNot(contains('fertile')));
  });

  test('legacy daily reminder setting migrates', () {
    final p = ReminderPrefs.from({'reminder': true, 'reminderTime': '20:30'});
    expect([p.daily, p.hour, p.minute], [true, 20, 30]);
  });
}
