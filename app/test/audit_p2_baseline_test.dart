import 'package:avela/advanced.dart';
import 'package:avela/backup_page.dart';
import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/modes.dart';
import 'package:avela/reports.dart';
import 'package:avela/ui/lock_page.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/sheets.dart';
import 'package:avela/ui/today.dart';
import 'package:avela/ui/tokens.dart';
import 'package:avela/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeVault extends Vault {
  final List<DailyLog> _logs;
  final Map<String, dynamic> _settings;
  final bool _pin;
  final bool _bio;
  _FakeVault({
    List<DailyLog>? logs,
    Map<String, dynamic>? settings,
    bool hasPin = false,
    bool hasBio = false,
  }) : _logs = logs ?? [],
       _settings = Map<String, dynamic>.from(settings ?? {}),
       _pin = hasPin,
       _bio = hasBio;

  @override
  bool get isOpen => true;
  @override
  Future<bool> exists() async => true;
  @override
  Future<bool> hasPin() async => _pin;
  @override
  Future<bool> hasBiometric() async => _bio;
  @override
  Future<List<DailyLog>> logs() async => _logs;
  @override
  Future<Map<String, dynamic>> settings() async => Map<String, dynamic>.from(_settings);
  @override
  Future<void> set(String name, dynamic value) async => _settings[name] = value;
  @override
  Future<void> save(DailyLog log) async {
    _logs.removeWhere((l) => l.date == log.date);
    _logs.add(log);
  }

  @override
  Future<void> delete(String date) async {
    _logs.removeWhere((l) => l.date == date);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.avela/privacy');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  final now = day(DateTime.now());
  List<DailyLog> sampleLogs() => [
    DailyLog(
      date: dateKey(now.subtract(const Duration(days: 60))),
      flow: 'Heavy',
      periodStart: true,
    ),
    DailyLog(
      date: dateKey(now.subtract(const Duration(days: 56))),
      flow: 'Light',
      periodEnd: true,
    ),
    DailyLog(
      date: dateKey(now.subtract(const Duration(days: 31))),
      flow: 'Medium',
      periodStart: true,
      tags: ['Cramps', 'Fatigue'],
    ),
    DailyLog(
      date: dateKey(now.subtract(const Duration(days: 27))),
      flow: 'Light',
      periodEnd: true,
    ),
    DailyLog(
      date: dateKey(now.subtract(const Duration(days: 2))),
      flow: 'Medium',
      periodStart: true,
      tags: ['Cramps'],
    ),
    DailyLog(
      date: dateKey(now),
      flow: 'Light',
      tags: ['Headache'],
      measures: {'energy': 3},
    ),
  ];

  Widget wrap(
    Widget child, {
    required Size size,
    required double scale,
    required Brightness brightness,
    List<DailyLog>? logs,
    Map<String, dynamic> settings = const {},
  }) {
    final l = logs ?? sampleLogs();
    return MaterialApp(
      theme: buildTheme(brightness),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: AppScope(
          logs: l,
          settings: settings,
          vault: _FakeVault(logs: l, settings: settings),
          refresh: () async {},
          lock: () {},
          child: child,
        ),
      ),
    );
  }

  Future<void> checkGuidelines(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  for (final size in [const Size(360, 640), const Size(412, 915)]) {
    for (final scale in [1.0, 2.0]) {
      for (final b in [Brightness.light, Brightness.dark]) {
        testWidgets(
          'Shell tabs layout & a11y @ ${size.width.toInt()}x${size.height.toInt()} scale=$scale ${b.name}',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final handle = tester.ensureSemantics();
            try {
              await tester.pumpWidget(
                wrap(
                  Shell(hasPin: false, onBiometric: (_) async {}),
                  size: size,
                  scale: scale,
                  brightness: b,
                ),
              );
              await tester.pumpAndSettle();
              await checkGuidelines(tester);

              await tester.tap(find.byTooltip('Calendar'));
              await tester.pumpAndSettle();
              await checkGuidelines(tester);

              await tester.tap(find.byTooltip('Insights'));
              await tester.pumpAndSettle();
              await checkGuidelines(tester);
            } finally {
              handle.dispose();
            }
          },
        );
      }
    }
  }

  testWidgets('Sheets & secondary screens @ 360x640 scale=2.0 light/dark', (tester) async {
    const size = Size(360, 640);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final l = sampleLogs();
    final fakeVault = _FakeVault(logs: l, settings: {'modes': ['PCOS']});

    for (final b in [Brightness.light, Brightness.dark]) {
      final handle = tester.ensureSemantics();
      try {
        // CheckInSheet
        await tester.pumpWidget(
          wrap(Scaffold(body: CheckInSheet(date: now)), size: size, scale: 2.0, brightness: b),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // StartPeriodSheet
        await tester.pumpWidget(
          wrap(const Scaffold(body: StartPeriodSheet()), size: size, scale: 2.0, brightness: b),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // EndPeriodSheet
        await tester.pumpWidget(
          wrap(const Scaffold(body: EndPeriodSheet()), size: size, scale: 2.0, brightness: b),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // EstimateExplainer
        await tester.pumpWidget(
          wrap(const Scaffold(body: EstimateExplainer()), size: size, scale: 2.0, brightness: b),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // LockPage
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(b),
            home: MediaQuery(
              data: const MediaQueryData(size: size, textScaler: TextScaler.linear(2.0)),
              child: LockPage(
                busy: false,
                biometric: true,
                error: null,
                pinLength: 4,
                onUnlock: (_, {bool biometric = false}) async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // Onboarding step 0
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(b),
            home: MediaQuery(
              data: const MediaQueryData(size: size, textScaler: TextScaler.linear(2.0)),
              child: Onboarding(onDone: (_) async {}, onRecover: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // AdvancedLog
        await tester.pumpWidget(
          wrap(
            AdvancedLog(log: DailyLog(date: dateKey(now)), vault: fakeVault),
            size: size,
            scale: 2.0,
            brightness: b,
          ),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // ModesPage, BackupPage, ReportsPage, SettingsPage
        for (final page in [
          ModesPage(vault: fakeVault),
          BackupPage(vault: fakeVault, recovery: true),
          BackupPage(vault: _FakeVault(logs: l, settings: {'backupKey': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='}), recovery: false),
          ReportsPage(vault: fakeVault),
          ReportsPage(vault: fakeVault, snapshot: true),
          SettingsPage(
            scope: AppScope(
              logs: l,
              settings: const {},
              vault: _FakeVault(logs: l, hasPin: true),
              refresh: () async {},
              lock: () {},
              child: const SizedBox.shrink(),
            ),
            onBiometric: (_) async {},
          ),
        ]) {
          await tester.pumpWidget(wrap(page, size: size, scale: 2.0, brightness: b));
          await tester.pumpAndSettle();
          await checkGuidelines(tester);
        }

        // EditPeriodSheet & PromptSheet
        await tester.pumpWidget(
          wrap(
            Scaffold(body: EditPeriodSheet(period: Period(now.subtract(const Duration(days: 2)), null))),
            size: size,
            scale: 2.0,
            brightness: b,
          ),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        await tester.pumpWidget(
          wrap(
            const Scaffold(body: PromptSheet(prompt: HealthPrompt('pain:2026-01-01:8', 'Pain note'))),
            size: size,
            scale: 2.0,
            brightness: b,
          ),
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // Onboarding steps 1, 2, 3 @ 360x640 2.0x
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(b),
            home: MediaQuery(
              data: const MediaQueryData(size: size, textScaler: TextScaler.linear(2.0)),
              child: Onboarding(onDone: (_) async {}, onRecover: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('I understand, let\'s start'));
        await tester.pumpAndSettle();
        await checkGuidelines(tester);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await checkGuidelines(tester);
        await tester.tap(find.text('Skip for now'));
        await tester.pumpAndSettle();
        await checkGuidelines(tester);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await checkGuidelines(tester);

        // AdvancedLog scrolled down to BodyPainter & Dropdowns @ 360x640 2.0x
        await tester.pumpWidget(
          wrap(
            AdvancedLog(log: DailyLog(date: dateKey(now)), vault: fakeVault),
            size: size,
            scale: 2.0,
            brightness: b,
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Where does it hurt?'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await checkGuidelines(tester);
      } finally {
        handle.dispose();
      }
    }
  });
}
