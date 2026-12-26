import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/lock_page.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/today.dart' show CycleDial;
import 'package:avela/ui/tokens.dart';
import 'package:avela/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(List<DailyLog> logs, {Map<String, dynamic> settings = const {}, double scale = 1, Brightness b = Brightness.light}) =>
    MaterialApp(
      theme: buildTheme(b),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale), size: const Size(432, 960)),
        child: AppScope(
          logs: logs,
          settings: settings,
          vault: Vault(),
          refresh: () async {},
          lock: () {},
          child: Shell(hasPin: false, onBiometric: (_) async {}),
        ),
      ),
    );

String k(DateTime d) => dateKey(d);

void main() {
  setUp(() {});

  testWidgets('empty state asks for the last period, one primary action', (tester) async {
    await tester.pumpWidget(app([]));
    expect(find.text('Your cycle starts here'), findsOneWidget);
    expect(find.text('Add past periods'), findsOneWidget);
    expect(find.text('My period started today'), findsOneWidget);
  });

  testWidgets('today shows cycle day and next period with typical-cycle basis', (tester) async {
    final start = day(DateTime.now()).subtract(const Duration(days: 12));
    await tester.pumpWidget(app([
      DailyLog(date: k(start), flow: 'Medium', periodStart: true),
      DailyLog(date: k(start.add(const Duration(days: 4))), flow: 'Light', periodEnd: true),
    ]));
    expect(find.text('CYCLE DAY'), findsOneWidget);
    // The day number lives in the hero; the week strip also shows dates.
    expect(find.descendant(of: find.byType(CycleDial), matching: find.text('13')), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Next period in about 17 days'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Next period in about 17 days'), findsOneWidget);
    expect(find.textContaining('Typical 29-day cycle'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Period started today'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Period started today'), findsOneWidget);
  });

  testWidgets('ongoing period switches the action to End period', (tester) async {
    final start = day(DateTime.now()).subtract(const Duration(days: 1));
    await tester.pumpWidget(app([DailyLog(date: k(start), flow: 'Heavy', periodStart: true)]));
    expect(find.text('PERIOD DAY'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Period ended today'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Period ended today'), findsOneWidget);
  });

  testWidgets('during a period, Today shows how long periods usually last', (tester) async {
    final now = day(DateTime.now());
    DailyLog p(DateTime s, {bool end = false}) => DailyLog(date: k(s), flow: 'Medium', periodStart: !end, periodEnd: end);
    final first = now.subtract(const Duration(days: 57)), second = now.subtract(const Duration(days: 29));
    await tester.pumpWidget(app([
      p(first),
      p(first.add(const Duration(days: 4)), end: true),
      p(second),
      p(second.add(const Duration(days: 5)), end: true),
      p(now.subtract(const Duration(days: 1))),
    ]));
    // Periods of 5 and 6 days: the median of two is 5.5, rounded to 6.
    await tester.scrollUntilVisible(find.textContaining('Periods usually last 6 days for you'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Periods usually last 6 days for you'), findsOneWidget);
  });

  testWidgets('large text, dark theme and every tab render without layout errors', (tester) async {
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final start = day(DateTime.now()).subtract(const Duration(days: 40));
    await tester.pumpWidget(app([
      DailyLog(date: k(start), flow: 'Medium', periodStart: true, periodEnd: false),
      DailyLog(date: k(start.add(const Duration(days: 29))), flow: 'Medium', periodStart: true, tags: ['Cramps']),
    ], scale: 2, b: Brightness.dark));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Calendar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Insights'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  Future<void> tapDigits(WidgetTester tester, String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(find.bySemanticsLabel(d));
      await tester.pump();
    }
  }

  Widget lock({int? length, String? error, bool busy = false, required void Function(String) onPin}) => MaterialApp(
    theme: buildTheme(Brightness.light),
    home: LockPage(
      busy: busy,
      biometric: false,
      error: error,
      pinLength: length,
      onUnlock: (pin, {bool biometric = false}) async => onPin(pin),
    ),
  );

  testWidgets('lock page opens as soon as a 4-digit PIN is typed', (tester) async {
    final got = <String>[];
    await tester.pumpWidget(lock(length: 4, onPin: got.add));
    expect(find.text('Enter your 4-digit PIN'), findsOneWidget);
    await tapDigits(tester, '258');
    expect(got, isEmpty);
    await tapDigits(tester, '0');
    expect(got, ['2580']);
  });

  testWidgets('delete removes the last digit before the PIN completes', (tester) async {
    final got = <String>[];
    await tester.pumpWidget(lock(length: 4, onPin: got.add));
    await tapDigits(tester, '123');
    await tester.tap(find.bySemanticsLabel('Delete'));
    await tester.pump();
    await tapDigits(tester, '45');
    expect(got, ['1245']);
  });

  testWidgets('PIN of unknown length uses an Enter key', (tester) async {
    final got = <String>[];
    await tester.pumpWidget(lock(onPin: got.add));
    await tapDigits(tester, '135792');
    expect(got, isEmpty);
    await tester.tap(find.bySemanticsLabel('Enter'));
    await tester.pump();
    expect(got, ['135792']);
  });

  testWidgets('a wrong PIN clears the dots and shows the message', (tester) async {
    final got = <String>[];
    await tester.pumpWidget(lock(length: 4, onPin: got.add));
    await tapDigits(tester, '1111');
    await tester.pumpWidget(lock(length: 4, busy: true, onPin: got.add));
    await tester.pumpWidget(lock(length: 4, error: 'Incorrect PIN.', onPin: got.add));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect PIN.'), findsOneWidget);
    expect(find.bySemanticsLabel('0 of 4 digits entered'), findsOneWidget);
    await tapDigits(tester, '2222');
    expect(got, ['1111', '2222']);
  });

  testWidgets('lock page fits at 2x text', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: lock(length: 6, onPin: (_) {}),
    ));
    expect(tester.takeException(), isNull);
  });
}
