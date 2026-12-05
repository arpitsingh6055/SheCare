import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/scope.dart';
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
    expect(find.textContaining('your last period'), findsWidgets);
    expect(find.text('Log your last period'), findsOneWidget);
  });

  testWidgets('today shows cycle day and next period with typical-cycle basis', (tester) async {
    final start = day(DateTime.now()).subtract(const Duration(days: 12));
    await tester.pumpWidget(app([
      DailyLog(date: k(start), flow: 'Medium', periodStart: true),
      DailyLog(date: k(start.add(const Duration(days: 4))), flow: 'Light', periodEnd: true),
    ]));
    expect(find.text('CYCLE DAY'), findsOneWidget);
    expect(find.text('13'), findsOneWidget);
    expect(find.textContaining('Next period in about 16 days'), findsOneWidget);
    expect(find.textContaining('typical 28-day cycle'), findsOneWidget);
    expect(find.text('Log period'), findsOneWidget);
  });

  testWidgets('ongoing period switches the action to End period', (tester) async {
    final start = day(DateTime.now()).subtract(const Duration(days: 1));
    await tester.pumpWidget(app([DailyLog(date: k(start), flow: 'Heavy', periodStart: true)]));
    expect(find.text('PERIOD · DAY'), findsOneWidget);
    expect(find.text('End period'), findsOneWidget);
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
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('lock page submits the PIN', (tester) async {
    String? got;
    await tester.pumpWidget(MaterialApp(
      home: LockPage(busy: false, biometric: false, error: null, onUnlock: (pin, {bool biometric = false}) async => got = pin),
    ));
    await tester.enterText(find.byType(TextField), '135792');
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    expect(got, '135792');
  });
}
