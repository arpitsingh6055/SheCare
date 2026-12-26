// Baseline ("Before") captures against the code as found on the branch base.
// Kept so the Before PNGs can be reproduced from commit b5149af.
@Tags(['golden'])
library;

import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/lock_page.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/sheets.dart';
import 'package:avela/advanced.dart';
import 'package:avela/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Widget host(Widget child, {List<DailyLog>? logs, Map<String, dynamic> settings = const {}}) {
  final l = logs ?? [];
  final vault = FakeVault(logs: l, settings: settings);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: withDeviceFonts(buildTheme(Brightness.light)),
    darkTheme: withDeviceFonts(buildTheme(Brightness.dark)),
    home: AppScope(logs: l, settings: settings, vault: vault, refresh: () async {}, lock: () {}, child: child),
  );
}

Widget shell(List<DailyLog> logs, {Map<String, dynamic> settings = const {}}) =>
    host(Shell(hasPin: true, onBiometric: (_) async {}), logs: logs, settings: settings);

Widget lock({int? length = 4, String? error, bool busy = false}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: withDeviceFonts(buildTheme(Brightness.light)),
      darkTheme: withDeviceFonts(buildTheme(Brightness.dark)),
      home: LockPage(busy: busy, biometric: true, error: error, pinLength: length, onUnlock: (_, {bool biometric = false}) async {}, onRecover: () {}),
    );

Widget onboarding() => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: withDeviceFonts(buildTheme(Brightness.light)),
      darkTheme: withDeviceFonts(buildTheme(Brightness.dark)),
      home: Onboarding(onDone: (_) async {}, onRecover: () {}),
    );

Finder nav(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> openSheetIn(WidgetTester tester, Widget sheet) async {
  final ctx = tester.element(find.byType(Shell));
  openSheet<void>(ctx, sheet);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);
  setUp(mockChannels);

  for (final v in matrix) {
    group('$v', () {
      testWidgets('onboarding', (tester) async {
        await setViewport(tester, v);
        await tester.pumpWidget(onboarding());
        await shoot(tester, 'onboarding_1_welcome', v);
        await tester.tap(find.byType(FilledButton));
        await shoot(tester, 'onboarding_2_history_empty', v);
        await tester.dragUntilVisible(find.text('Yesterday'), find.byType(Scrollable).first, const Offset(0, -150));
        await tester.tap(find.text('Yesterday'));
        await shoot(tester, 'onboarding_3_history_one', v);
        await tester.tap(find.byType(FilledButton).last);
        await shoot(tester, 'onboarding_4_fertility', v);
        await tester.tap(find.byType(FilledButton).last);
        await shoot(tester, 'onboarding_5_pin_setup', v);
        await tester.enterText(find.byType(TextField).first, '1234');
        await tester.enterText(find.byType(TextField).last, '1243');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.ensureVisible(find.byType(FilledButton).last);
        await tester.tap(find.byType(FilledButton).last);
        await shoot(tester, 'onboarding_6_pin_mismatch', v);
      });

      testWidgets('lock', (tester) async {
        await setViewport(tester, v);
        await tester.pumpWidget(lock());
        await shoot(tester, 'lock_1_unlock', v);
        await tester.pumpWidget(lock(error: 'Wrong PIN. Try again.'));
        await shoot(tester, 'lock_2_wrong_pin', v);
        await tester.pumpWidget(lock(error: 'Too many tries. Wait 20 seconds, then try again.'));
        await shoot(tester, 'lock_3_lockout', v);
        await tester.pumpWidget(lock(length: null));
        await shoot(tester, 'lock_4_unknown_length', v);
      });

      testWidgets('today', (tester) async {
        await setViewport(tester, v);
        for (final (name, logs) in [
          ('today_0_empty', Fixtures.none()),
          ('today_1_one_period', Fixtures.one()),
          ('today_2_two_periods', Fixtures.two()),
          ('today_3_many', Fixtures.many()),
          ('today_4_on_period', Fixtures.onPeriod()),
          ('today_5_late', Fixtures.late()),
        ]) {
          await tester.pumpWidget(shell(logs));
          await shoot(tester, name, v);
        }
      });

      testWidgets('calendar & insights', (tester) async {
        await setViewport(tester, v);
        await tester.pumpWidget(shell(Fixtures.many()));
        await tester.tap(nav('Calendar'));
        await shoot(tester, 'calendar_1_view', v);
        final s = AppScope.of(tester.element(find.byType(Shell)));
        await openSheetIn(tester, EditPeriodSheet(period: s.state.periods.last));
        await shoot(tester, 'calendar_2_edit_period', v);
        Navigator.of(tester.element(find.byType(EditPeriodSheet))).pop();
        await tester.pumpAndSettle();
        await tester.tap(nav('Insights'));
        await shoot(tester, 'insights_2_many', v);
        await tester.pumpWidget(shell(Fixtures.none()));
        await tester.tap(nav('Insights'));
        await shoot(tester, 'insights_1_empty', v);
      });

      testWidgets('sheets', (tester) async {
        await setViewport(tester, v);
        await tester.pumpWidget(shell(Fixtures.many()));
        await openSheetIn(tester, CheckInSheet(date: today));
        await shoot(tester, 'log_1_quick_checkin', v);
        Navigator.of(tester.element(find.byType(CheckInSheet))).pop();
        await tester.pumpAndSettle();
        await openSheetIn(tester, const StartPeriodSheet());
        await shoot(tester, 'log_3_period_started', v);
        Navigator.of(tester.element(find.byType(StartPeriodSheet))).pop();
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(Shell))).push(MaterialPageRoute<void>(
          builder: (_) => AdvancedLog(log: DailyLog(date: dateKey(today)), vault: FakeVault()),
        ));
        await shoot(tester, 'log_2_advanced', v);
      });

      testWidgets('settings', (tester) async {
        await setViewport(tester, v);
        await tester.pumpWidget(shell(Fixtures.many()));
        await tester.tap(find.byTooltip('Settings'));
        await shoot(tester, 'settings_1', v);
      });
    });
  }
}
