import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:avela/main.dart';
import 'package:avela/vault.dart';
import 'package:avela/domain.dart';

void main() {
  testWidgets('home and calendar support large text without layout errors', (
    tester,
  ) async {
    tester.view.resetPhysicalSize();
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Shell(
            logs: [DailyLog(date: '2026-01-01', periodStart: true)],
            settings: const {},
            vault: Vault(),
            onRefresh: () async {},
            onLock: () {},
            onBiometric: (v) async {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('onboarding requires consent and matching PIN', (tester) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: LockPage(
          created: false,
          busy: false,
          biometric: false,
          error: null,
          onUnlock: (pin, {bool biometric = false}) async {
            called = true;
          },
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Create private space'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Create private space'));
    await tester.pump();
    expect(called, isFalse);
    expect(find.textContaining('Accept the notice'), findsOneWidget);
  });
}
