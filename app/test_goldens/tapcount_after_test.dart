// After interaction cost: the same tasks as tapcount_before_test.dart, driven
// through the redesigned widgets, counting every tap, key and modal hop.
// Recall now records each period's exact start AND end, which Before could
// not do at all. Results go to test_goldens/out/after/_tapcount.json.
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/recall.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class Counter {
  int taps = 0, keys = 0, modals = 0;
  Map<String, int> toJson() => {'taps': taps, 'keys': keys, 'modalHops': modals, 'total': taps + keys};
}

final results = <String, Map<String, int>>{};

void main() {
  setUp(mockChannels);
  tearDownAll(() {
    final f = File('test_goldens/out/after/_tapcount.json')..createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });

  Future<void> tap(WidgetTester t, Counter c, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    c.taps++;
  }

  Finder cell(DateTime d) => find.byWidgetPredicate((w) => w is RecallDay && w.date == d);

  /// Taps a recall day, first revealing earlier months if it isn't shown yet.
  Future<void> tapDay(WidgetTester t, Counter c, DateTime d) async {
    while (cell(d).evaluate().isEmpty) {
      final more = find.textContaining(RegExp('Show earlier months|Add more if you remember'));
      await tap(t, c, more);
    }
    await tap(t, c, cell(d));
  }

  Widget app(Widget home) => MaterialApp(theme: buildTheme(Brightness.light), home: home);

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> onboarding(WidgetTester t, String name, List<int> startsAgo, {bool pin = false}) async {
    phone(t);
    OnboardingResult? done;
    await t.pumpWidget(app(Onboarding(onDone: (r) async => done = r, onRecover: () {})));
    final c = Counter();
    await tap(t, c, find.text('I understand, let\'s start'));
    await tap(t, c, find.text('Continue')); // situation: "Track my cycle" preselected
    for (final s in startsAgo) {
      await tapDay(t, c, ago(s));
      await tapDay(t, c, ago(s - 4)); // the exact last day
    }
    await tap(t, c, find.textContaining(RegExp('Skip for now|Continue with')));
    await tap(t, c, find.text('Continue')); // fertility
    if (pin) {
      for (final k in '25802580'.split('')) {
        await t.tap(find.bySemanticsLabel(k).last);
        await t.pump(const Duration(milliseconds: 250));
        c.keys++;
      }
      await t.pumpAndSettle();
    } else {
      await tap(t, c, find.text('Not now'));
    }
    expect(done, isNotNull);
    expect(done!.periods.length, startsAgo.length);
    for (final p in done!.periods) {
      expect(p.end, isNotNull, reason: 'every period has its exact end');
    }
    if (pin) expect(done!.pin, '2580');
    results[name] = c.toJson();
  }

  testWidgets('onboarding 0 periods', (t) => onboarding(t, 'onboarding_0_periods', []));
  testWidgets('onboarding 1 period', (t) => onboarding(t, 'onboarding_1_period', [20]));
  testWidgets('onboarding 3 periods', (t) => onboarding(t, 'onboarding_3_periods', [20, 48, 77]));
  testWidgets('onboarding 6 periods', (t) => onboarding(t, 'onboarding_6_periods', [20, 48, 77, 105, 133, 162]));
  testWidgets('onboarding with PIN setup+confirm', (t) => onboarding(t, 'pin_setup_confirm_in_onboarding', [], pin: true));

  Widget shell(FakeVault v) => StatefulBuilder(
        builder: (context, setState) => app(AppScope(
          logs: [...v.store],
          settings: const {},
          vault: v,
          refresh: () async => setState(() {}),
          lock: () {},
          child: Shell(hasPin: false, onBiometric: (_) async {}),
        )),
      );

  testWidgets('log today: period start + flow + 2 symptoms', (t) async {
    phone(t);
    final v = FakeVault(logs: Fixtures.many());
    await t.pumpWidget(shell(v));
    await t.pumpAndSettle();
    final c = Counter();
    await tap(t, c, find.text('Period started today'));
    await tap(t, c, find.text('Heavy'));
    await tap(t, c, find.text('Cramps'));
    await tap(t, c, find.text('Fatigue'));
    final l = v.store.firstWhere((l) => l.date == dateKey(today));
    expect(l.periodStart && l.flow == 'Heavy' && l.tags.contains('Fatigue'), isTrue);
    results['log_today_period_flow_2_symptoms'] = c.toJson();
  });

  testWidgets('log today: period end', (t) async {
    phone(t);
    final v = FakeVault(logs: Fixtures.onPeriod());
    await t.pumpWidget(shell(v));
    await t.pumpAndSettle();
    final c = Counter();
    await tap(t, c, find.text('Period ended today'));
    expect(v.store.any((l) => l.date == dateKey(today) && l.periodEnd), isTrue);
    results['log_today_period_end'] = c.toJson();
  });

  testWidgets('backfill a forgotten period last month (start + end)', (t) async {
    phone(t);
    final v = FakeVault(logs: [start(70), end(65), start(12), end(8)]);
    await t.pumpWidget(shell(v));
    await t.pumpAndSettle();
    final c = Counter();
    final target = ago(41), targetEnd = ago(37);
    await tap(t, c, find.byTooltip('Calendar'));
    final now = DateTime.now();
    final months = (now.year - target.year) * 12 + now.month - target.month;
    for (var i = 0; i < months; i++) {
      await tap(t, c, find.byTooltip('Previous month'));
    }
    await tap(t, c, find.text('Edit period days'));
    for (var d = target; !d.isAfter(targetEnd); d = d.add(const Duration(days: 1))) {
      // Days of a month view: tap each day of the period (5 days).
      final f = cell(d);
      if (f.evaluate().isEmpty) {
        await tap(t, c, find.byTooltip('Next month'));
      }
      await tap(t, c, cell(d));
    }
    await tap(t, c, find.text('Save'));
    final ps = cycleState(v.store, DateTime.now()).periods;
    expect(ps.any((p) => p.start == target && p.end == targetEnd), isTrue);
    results['backfill_forgotten_period_start_end'] = c.toJson();
  });

  testWidgets('backfill the same period from Add past periods (first + last day)', (t) async {
    phone(t);
    final v = FakeVault(logs: [start(70), end(65), start(12), end(8)]);
    await t.pumpWidget(shell(v));
    await t.pumpAndSettle();
    final c = Counter();
    final target = ago(41), targetEnd = ago(37);
    await tap(t, c, find.text('Add past periods'));
    await tapDay(t, c, target);
    await tapDay(t, c, targetEnd);
    await tap(t, c, find.textContaining(RegExp('^Save')));
    final ps = cycleState(v.store, DateTime.now()).periods;
    expect(ps.any((p) => p.start == target && p.end == targetEnd), isTrue);
    results['backfill_via_add_past_periods'] = c.toJson();
  });
}
