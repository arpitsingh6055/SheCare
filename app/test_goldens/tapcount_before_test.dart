// Before interaction cost: drives the baseline widgets (commit b5149af) the way
// a person would and counts every tap, keyboard key and modal hop. Results go
// to test_goldens/out/before/_tapcount.json.
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/calendar_view.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/sheets.dart';
import 'package:avela/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'support.dart';

class Counter {
  int taps = 0, keys = 0, modals = 0;
  Map<String, int> toJson() => {'taps': taps, 'keys': keys, 'modalHops': modals, 'total': taps + keys};
}

final results = <String, Map<String, int>>{};

void main() {
  setUp(mockChannels);
  tearDownAll(() {
    final f = File('test_goldens/out/before/_tapcount.json')..createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });

  Future<void> tap(WidgetTester t, Counter c, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
    c.taps++;
  }

  /// Picks [d] in an open Material date picker: month arrows, the day, OK.
  Future<void> pick(WidgetTester t, Counter c, DateTime d) async {
    c.modals++;
    // Read the month header the picker shows, then step back to d's month.
    for (var i = 0; i < 24; i++) {
      final shown = find.text(DateFormat.yMMMM().format(d));
      if (shown.evaluate().isNotEmpty) break;
      await tap(t, c, find.byTooltip('Previous month'));
    }
    await tap(t, c, find.descendant(of: find.byType(CalendarDatePicker), matching: find.text('${d.day}')));
    await tap(t, c, find.text('OK'));
  }

  Widget app(Widget home) => MaterialApp(theme: withDeviceFonts(buildTheme(Brightness.light)), home: home);

  Future<void> onboarding(WidgetTester t, String name, List<int> startsAgo, {bool pin = false}) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    OnboardingResult? done;
    await t.pumpWidget(app(Onboarding(onDone: (r) async => done = r, onRecover: () {})));
    final c = Counter();
    await tap(t, c, find.text('I understand, let\'s start'));
    for (var i = 0; i < startsAgo.length; i++) {
      await tap(t, c, find.text(i == 0 ? 'Pick a date' : 'Add an earlier period'));
      await pick(t, c, ago(startsAgo[i]));
    }
    // End dates: the baseline only offers one "usually lasts" chip for every
    // period (5 days preselected), so exact ends can't be entered here.
    await tap(t, c, find.text(startsAgo.isEmpty ? 'Skip for now' : 'Continue'));
    await tap(t, c, find.text('Continue'));
    if (pin) {
      await tap(t, c, find.byType(TextField).first);
      await t.enterText(find.byType(TextField).first, '2580');
      c.keys += 4;
      await tap(t, c, find.byType(TextField).last);
      await t.enterText(find.byType(TextField).last, '2580');
      c.keys += 4;
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await tap(t, c, find.text('Use this PIN'));
    } else {
      await tap(t, c, find.text('Not now'));
    }
    expect(done, isNotNull);
    expect(done!.starts.length, startsAgo.length);
    results[name] = c.toJson();
  }

  testWidgets('onboarding 0 periods', (t) => onboarding(t, 'onboarding_0_periods', []));
  testWidgets('onboarding 1 period', (t) => onboarding(t, 'onboarding_1_period', [20]));
  testWidgets('onboarding 3 periods', (t) => onboarding(t, 'onboarding_3_periods', [20, 48, 77]));
  testWidgets('onboarding 6 periods', (t) => onboarding(t, 'onboarding_6_periods', [20, 48, 77, 105, 133, 162]));
  testWidgets('onboarding with PIN setup+confirm', (t) => onboarding(t, 'pin_setup_confirm_in_onboarding', [], pin: true));

  Widget shell(List<DailyLog> logs, FakeVault v) => app(AppScope(
        logs: logs,
        settings: const {},
        vault: v,
        refresh: () async {},
        lock: () {},
        child: Shell(hasPin: false, onBiometric: (_) async {}),
      ));

  testWidgets('log today: period start + flow + 2 symptoms', (t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final v = FakeVault(logs: Fixtures.many());
    await t.pumpWidget(shell(v.store, v));
    final c = Counter();
    await tap(t, c, find.text('Log period'));
    c.modals++;
    await tap(t, c, find.text('Heavy'));
    await tap(t, c, find.text('Save'));
    // Symptoms are a separate sheet.
    await t.pumpWidget(shell([...v.store], v));
    await t.pumpAndSettle();
    await tap(t, c, find.textContaining('heck'));
    c.modals++;
    await tap(t, c, find.text('Cramps'));
    await tap(t, c, find.text('Fatigue'));
    await tap(t, c, find.text('Save'));
    expect(v.store.any((l) => l.date == dateKey(today) && l.periodStart && l.tags.contains('Fatigue')), isTrue);
    results['log_today_period_flow_2_symptoms'] = c.toJson();
  });

  testWidgets('log today: period end', (t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final v = FakeVault(logs: Fixtures.onPeriod());
    await t.pumpWidget(shell(v.store, v));
    final c = Counter();
    await tap(t, c, find.text('End period'));
    c.modals++;
    await tap(t, c, find.text('Save'));
    expect(v.store.any((l) => l.date == dateKey(today) && l.periodEnd), isTrue);
    results['log_today_period_end'] = c.toJson();
  });

  testWidgets('backfill a forgotten period last month (start + end)', (t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // History with a gap: periods 70 and 12 days ago, the one ~41 days ago missing.
    final v = FakeVault(logs: [start(70), end(65), start(12), end(8)]);
    await t.pumpWidget(shell(v.store, v));
    final c = Counter();
    final target = ago(41), targetEnd = ago(37);
    await tap(t, c, find.descendant(of: find.byType(NavigationBar), matching: find.text('Calendar')));
    final now = DateTime.now();
    final months = (now.year - target.year) * 12 + now.month - target.month;
    for (var i = 0; i < months; i++) {
      await tap(t, c, find.byTooltip('Previous month'));
    }
    final cell = find.descendant(of: find.byType(CalendarView), matching: find.text('${target.day}'));
    await tap(t, c, cell);
    await tap(t, c, find.text('Period started here'));
    c.modals++;
    await tap(t, c, find.text('Save'));
    final s1 = [...v.store];
    // Baseline AppScope here doesn't refresh, so rebuild with saved records.
    await t.pumpWidget(app(AppScope(logs: s1, settings: const {}, vault: v, refresh: () async {}, lock: () {}, child: const Scaffold(body: SizedBox()))));
    final ctx = t.element(find.byType(Scaffold));
    final p = AppScope.of(ctx).state.periods.firstWhere((p) => p.start == target);
    openSheet<void>(ctx, EditPeriodSheet(period: p));
    await t.pumpAndSettle();
    // Reaching Edit period again costs: tap the day (1) + Edit period (1).
    c.taps += 2;
    c.modals++;
    await tap(t, c, find.text('Last day'));
    await pick(t, c, targetEnd);
    await tap(t, c, find.text('Save changes'));
    expect(v.store.any((l) => l.date == dateKey(targetEnd) && l.periodEnd), isTrue);
    results['backfill_forgotten_period_start_end'] = c.toJson();
  });
}
