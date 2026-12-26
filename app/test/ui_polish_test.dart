// Regressions fixed while finishing the 2026 redesign.

import 'package:avela/advanced.dart';
import 'package:avela/backup_page.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/ui/recall.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/sheets.dart';
import 'package:avela/ui/tokens.dart';
import 'package:avela/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Vault extends Vault {
  final List<DailyLog> store;
  final Map<String, dynamic> prefs;
  _Vault(this.store, [this.prefs = const {}]);
  @override
  bool get isOpen => true;
  @override
  Future<bool> hasPin() async => false;
  @override
  Future<bool> hasBiometric() async => false;
  @override
  Future<List<DailyLog>> logs() async => store;
  @override
  Future<Map<String, dynamic>> settings() async => {...prefs};
}

DateTime ago(int n) => day(DateTime.now()).subtract(Duration(days: n));

List<DailyLog> history() => [
  for (final n in [12, 41, 70]) ...[
    DailyLog(date: dateKey(ago(n)), flow: 'Medium', periodStart: true),
    DailyLog(date: dateKey(ago(n - 4)), flow: 'Light', periodEnd: true),
  ],
];

Widget app(Widget home) => MaterialApp(theme: buildTheme(Brightness.light), home: home);

Widget shell(List<DailyLog> logs, {DateTime? today}) => app(
  AppScope(
    logs: logs,
    settings: const {},
    vault: _Vault(logs),
    refresh: () async {},
    lock: () {},
    child: Shell(hasPin: false, onBiometric: (_) async {}, today: today),
  ),
);

void phone(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  // The real font: test glyphs are square, so every line would wrap early.
  setUpAll(() async {
    final loader = FontLoader(sans);
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  for (final size in const [Size(360, 640), Size(412, 915)]) {
    testWidgets('the main action is fully above the menu at ${size.width.round()}x${size.height.round()}', (t) async {
      phone(t, size);
      await t.pumpWidget(shell(history()));
      await t.pumpAndSettle();
      final action = t.getRect(find.widgetWithText(FilledButton, 'Period started today'));
      expect(action.bottom, lessThan(t.getRect(find.byType(FloatingNav)).top));
    });
  }

  testWidgets('returning on a later day rebuilds for that day, the same day does not', (t) async {
    var now = DateTime(2026, 3, 1, 23, 50);
    var refreshed = 0;
    await t.pumpWidget(app(DayRefresher(now: () => now, onNewDay: () => refreshed++, builder: (_, today) => Text(dateKey(today)))));
    void resume() {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
    }

    now = DateTime(2026, 3, 1, 23, 58);
    resume();
    await t.pump();
    expect(refreshed, 0);
    now = DateTime(2026, 3, 2, 7);
    resume();
    await t.pump();
    expect(find.text('2026-03-02'), findsOneWidget);
    expect(refreshed, 1);
  });

  testWidgets('Calendar and Add past periods start the week on the same day', (t) async {
    phone(t, const Size(412, 915));
    List<String> header() => t
        .widgetList<Text>(find.descendant(of: find.byType(WeekdayRow).first, matching: find.byType(Text)))
        .map((x) => x.data!)
        .toList();
    await t.pumpWidget(shell(history()));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Calendar'));
    await t.pumpAndSettle();
    final calendar = header();
    expect(calendar.first, 'S'); // en_US
    // The date sits under its own weekday letter.
    final now = DateTime.now();
    await t.pumpWidget(app(Scaffold(body: SingleChildScrollView(child: Column(children: [const WeekdayRow(), Builder(builder: (c) => Text('${blanksBefore(c, DateTime(now.year, now.month))}'))])))));
    expect(header(), calendar);
    expect(find.text('${DateTime(now.year, now.month).weekday % 7}'), findsOneWidget);
    expect(find.byType(RecallDay), findsNothing);
  });

  testWidgets('clearing a pain region leaves the day empty', (t) async {
    phone(t, const Size(412, 915));
    final log = DailyLog(date: dateKey(ago(3)));
    await t.pumpWidget(app(AdvancedLog(log: log, vault: _Vault([]))));
    await t.pumpAndSettle();
    expect(find.text('More about today'), findsNothing);
    final head = find.widgetWithText(FilterChip, 'Head');
    await t.scrollUntilVisible(head, 300, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(head), alignment: .3);
    await t.pumpAndSettle();
    await t.tap(head);
    await t.pumpAndSettle();
    expect(log.measures['pain:Head'], 5);
    await t.tap(head);
    await t.pumpAndSettle();
    expect(isEmptyDailyLog(log), isTrue);
  });

  testWidgets('choosing a unit without a reading stores nothing; a reading stores its unit', (t) async {
    phone(t, const Size(412, 2600));
    final log = DailyLog(date: dateKey(ago(0)));
    await t.pumpWidget(app(AdvancedLog(log: log, vault: _Vault([]))));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, '°F'));
    await t.pumpAndSettle();
    expect(isEmptyDailyLog(log), isTrue);
    await t.enterText(find.widgetWithText(TextFormField, 'Reading'), '97.7');
    await t.pumpAndSettle();
    expect(log.measures, {'temperature': 97.7, 'temperatureUnit': '°F'});
    await t.tap(find.widgetWithText(ChoiceChip, '°C'));
    await t.pumpAndSettle();
    expect(log.measures, {'temperature': 36.5, 'temperatureUnit': '°C'});
  });

  testWidgets('the flow picker reports the level tapped and nothing moves', (t) async {
    phone(t, const Size(360, 640));
    String? picked;
    await t.pumpWidget(app(Scaffold(body: StatefulBuilder(builder: (_, set) => FlowPicker(selected: picked, onSelected: (v) => set(() => picked = v))))));
    final before = t.getRect(find.text('Light'));
    await t.tap(find.text('Heavy'));
    await t.pumpAndSettle();
    expect(picked, 'Heavy');
    expect(t.getRect(find.text('Light')), before);
  });

  for (final saved in [true, false]) {
    testWidgets('backup says whether the file was ${saved ? 'saved' : 'not saved'}', (t) async {
      phone(t, const Size(412, 1400));
      const channel = MethodChannel('app.avela/privacy');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async => c.method == 'saveFile' ? saved : null);
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final key = '${'A' * 42}E=';
      await t.pumpWidget(app(BackupPage(vault: _SnapshotVault({'backupKey': key}))));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, key.substring(key.length - 6));
      await t.runAsync(() async {
        await t.tap(find.text('Save encrypted backup'));
        for (var i = 0; i < 100 && find.byType(Notice).evaluate().length < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await t.pump();
        }
      });
      expect(find.textContaining(saved ? 'Backup saved' : 'No file was saved'), findsOneWidget);
    });
  }
}

class _SnapshotVault extends _Vault {
  _SnapshotVault(Map<String, dynamic> prefs) : super(const [], prefs);
  @override
  Future<Map<String, dynamic>> snapshot() async => {'schema': 1, 'created': '2026-01-01T00:00:00.000Z', 'logs': <dynamic>[], 'settings': <String, dynamic>{}};
}
