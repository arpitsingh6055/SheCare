// "After" captures of every screen and state of the redesign, across the
// full matrix (360x640 and 412x915, light and dark, text 1.0x and 2.0x).
// Any layout exception (overflow) fails the capture.
//
//   GOLDEN_PHASE=after flutter test test_goldens/after_scenes_test.dart --update-goldens
@Tags(['golden'])
library;

import 'package:avela/advanced.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/lock_page.dart';
import 'package:avela/ui/pin_pad.dart';
import 'package:avela/ui/recall.dart';
import 'package:avela/ui/today.dart' show openRecall;
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/sheets.dart';
import 'package:avela/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Widget app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: home,
    );

Widget host(Widget child, {List<DailyLog>? logs, Map<String, dynamic> settings = const {}}) {
  final l = logs ?? [];
  final vault = FakeVault(logs: l, settings: settings);
  return app(AppScope(logs: l, settings: settings, vault: vault, refresh: () async {}, lock: () {}, child: child));
}

Widget shell(List<DailyLog> logs, {Map<String, dynamic> settings = const {}}) =>
    host(Shell(hasPin: true, onBiometric: (_) async {}), logs: logs, settings: settings);

Widget lock({int? length = 4, String? error, DateTime? until}) => app(LockPage(
      busy: false,
      biometric: true,
      error: error,
      pinLength: length,
      lockedUntil: until,
      onUnlock: (_, {bool biometric = false}) async {},
      onRecover: () {},
    ));

Finder nav(String label) => find.byTooltip(label);
Finder dayCell(DateTime d) => find.byWidgetPredicate((w) => w is RecallDay && w.date == d);

Future<void> keys(WidgetTester t, String s) async {
  for (final c in s.split('')) {
    await t.tap(find.bySemanticsLabel(c).last);
    await t.pump();
  }
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> toTop(WidgetTester t) async {
  final s = find.byType(Scrollable);
  if (s.evaluate().isEmpty) return;
  await t.fling(s.first, const Offset(0, 4000), 4000, warnIfMissed: false);
  await t.pumpAndSettle();
}

Future<void> tapDay(WidgetTester t, DateTime d) async {
  await t.scrollUntilVisible(dayCell(d), 150, scrollable: find.byType(Scrollable).first);
  await Scrollable.ensureVisible(t.element(dayCell(d)), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(dayCell(d));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);
  setUp(mockChannels);

  for (final v in matrix) {
    group('$v', () {
      testWidgets('onboarding', (t) async {
        await setViewport(t, v);
        await t.pumpWidget(app(Onboarding(onDone: (_) async {}, onRecover: () {})));
        await shoot(t, 'onboarding_1_welcome', v);
        await t.ensureVisible(find.text('I understand, let\'s start'));
        await t.tap(find.text('I understand, let\'s start'));
        await shoot(t, 'onboarding_2_situation', v);
        await t.ensureVisible(find.text('Continue'));
        await t.tap(find.text('Continue'));
        await shoot(t, 'onboarding_3_recall_empty', v);
        await tapDay(t, ago(12));
        await tapDay(t, ago(8));
        await tapDay(t, ago(41));
        await tapDay(t, ago(37));
        await shoot(t, 'onboarding_4_recall_two_grid', v);
        await toTop(t);
        await shoot(t, 'onboarding_5_recall_two_payoff', v);
        final next = find.textContaining('Continue with');
        await t.ensureVisible(next);
        await t.tap(next);
        await shoot(t, 'onboarding_6_fertility', v);
        await t.ensureVisible(find.text('Continue'));
        await t.tap(find.text('Continue'));
        await shoot(t, 'onboarding_7_pin_setup', v);
        await keys(t, '1234');
        await shoot(t, 'onboarding_8_pin_confirm', v);
        await keys(t, '1243');
        await shoot(t, 'onboarding_9_pin_mismatch', v);
      });

      testWidgets('lock', (t) async {
        await setViewport(t, v);
        await t.pumpWidget(lock());
        await shoot(t, 'lock_1_unlock', v);
        await t.pumpWidget(lock(error: 'Wrong PIN. Try again.'));
        await shoot(t, 'lock_2_wrong_pin', v);
        await t.pumpWidget(lock(until: DateTime.now().add(const Duration(seconds: 20))));
        await shoot(t, 'lock_3_lockout', v);
        await t.pumpWidget(lock(length: null));
        await shoot(t, 'lock_4_unknown_length', v);
        await t.pumpWidget(const SizedBox());
      });

      testWidgets('today', (t) async {
        await setViewport(t, v);
        for (final (name, logs) in [
          ('today_0_empty', Fixtures.none()),
          ('today_1_one_period', Fixtures.one()),
          ('today_2_two_periods', Fixtures.two()),
          ('today_3_many', Fixtures.many()),
          ('today_4_on_period', Fixtures.onPeriod()),
          ('today_5_late', Fixtures.late()),
        ]) {
          await t.pumpWidget(shell(logs));
          await shoot(t, name, v);
        }
        // The lower half of Today: primary action and quick log.
        await t.pumpWidget(shell(Fixtures.many()));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(find.text('Today\'s log'), 200, scrollable: find.byType(Scrollable).first);
        await shoot(t, 'today_6_quick_log', v);
      });

      testWidgets('calendar & insights', (t) async {
        await setViewport(t, v);
        await t.pumpWidget(shell(Fixtures.many()));
        await t.pumpAndSettle();
        await t.tap(nav('Calendar'));
        await shoot(t, 'calendar_1_view', v);
        await t.tap(find.text('Edit period days'));
        await shoot(t, 'calendar_2_edit_mode', v);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        await t.tap(nav('Insights'));
        await shoot(t, 'insights_2_many', v);
        await t.pumpWidget(shell(Fixtures.none()));
        await t.pumpAndSettle();
        await t.tap(nav('Insights'));
        await shoot(t, 'insights_1_empty', v);
      });

      testWidgets('sheets and pages', (t) async {
        await setViewport(t, v);
        await t.pumpWidget(shell(Fixtures.many()));
        await t.pumpAndSettle();
        final ctx = t.element(find.byType(Shell));
        openSheet<void>(ctx, CheckInSheet(date: today));
        await shoot(t, 'log_1_checkin', v);
        Navigator.of(t.element(find.byType(CheckInSheet))).pop();
        await t.pumpAndSettle();
        openSheet<void>(ctx, const StartPeriodSheet());
        await shoot(t, 'log_3_period_started_other_day', v);
        Navigator.of(t.element(find.byType(StartPeriodSheet))).pop();
        await t.pumpAndSettle();
        Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => AdvancedLog(log: DailyLog(date: dateKey(today)), vault: FakeVault())));
        await shoot(t, 'log_2_advanced', v);
        Navigator.of(t.element(find.byType(AdvancedLog))).pop();
        await t.pumpAndSettle();
        openRecall(ctx);
        await shoot(t, 'recall_1_backfill', v);
      });

      testWidgets('settings', (t) async {
        await setViewport(t, v);
        await t.pumpWidget(shell(Fixtures.many()));
        await t.pumpAndSettle();
        await t.tap(nav('Settings'));
        await shoot(t, 'settings_1', v);
        Navigator.of(t.element(find.byType(Shell, skipOffstage: false))).push(MaterialPageRoute<String>(builder: (_) => const PinSetupPage()));
        await shoot(t, 'settings_2_pin_setup', v);
      });
    });
  }
}
