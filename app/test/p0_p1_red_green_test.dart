import 'dart:convert';

import 'package:avela/advanced.dart';
import 'package:avela/backup.dart';
import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/modes.dart';
import 'package:avela/reminders.dart';
import 'package:avela/reports.dart';
import 'package:avela/ui/insights_view.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/sheets.dart';
import 'package:avela/ui/today.dart';
import 'package:avela/ui/tokens.dart';
import 'package:avela/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryVault extends Vault {
  final List<DailyLog> storedLogs;
  final Map<String, dynamic> storedSettings;
  _MemoryVault({List<DailyLog>? logs, Map<String, dynamic>? settings})
    : storedLogs = List.of(logs ?? []),
      storedSettings = Map.of(settings ?? {});

  @override
  bool get isOpen => true;
  @override
  Future<bool> exists() async => true;
  @override
  Future<bool> hasPin() async => false;
  @override
  Future<bool> hasBiometric() async => false;
  @override
  Future<List<DailyLog>> logs() async => List.of(storedLogs);
  @override
  Future<Map<String, dynamic>> settings() async => Map.of(storedSettings);
  @override
  Future<void> set(String name, dynamic value) async {
    if (value == null) {
      storedSettings.remove(name);
    } else {
      storedSettings[name] = value;
    }
  }

  @override
  Future<void> save(DailyLog log) async {
    storedLogs.removeWhere((l) => l.date == log.date);
    storedLogs.add(log);
  }

  @override
  Future<void> delete(String date) async {
    storedLogs.removeWhere((l) => l.date == date);
  }
}

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

void main() {
  group('P0-1: LH / ovulation test unified schema', () {
    test('ovulationTest: Positive from AdvancedLog updates Estimate.lhPositive and ovulation', () {
      final logs = [
        DailyLog(date: '2026-01-01', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-01-05', flow: 'Light', periodEnd: true),
        DailyLog(date: '2026-01-29', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-02-02', flow: 'Light', periodEnd: true),
        DailyLog(
          date: '2026-02-11',
          measures: {'ovulationTest': 'Positive'},
        ),
      ];
      final s = cycleState(logs, d(2026, 2, 12));
      expect(s.estimate!.lhPositive, d(2026, 2, 11));
      expect(s.estimate!.ovulation, d(2026, 2, 12));
    });

    testWidgets('AdvancedLog reads canonical LH state logged in CheckInSheet', (tester) async {
      final today = day(DateTime.now());
      final log = DailyLog(date: dateKey(today), measures: {'lh': 'positive'});
      final vault = _MemoryVault(logs: [log]);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AdvancedLog(log: log, vault: vault),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Positive'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Positive'), findsOneWidget);
      await tester.tap(find.text('Positive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Negative').last);
      await tester.pumpAndSettle();
      expect(lhResult(log), 'negative');
    });
  });

  group('P0-2: Symptom tag taxonomy parity', () {
    test('symptomObservations unifies CheckInSheet and AdvancedLog aliases without splitting', () {
      final today = d(2026, 4, 15);
      final logs = [
        DailyLog(date: '2026-04-01', flow: 'Medium', periodStart: true, tags: ['Bloating', 'Back pain']),
        DailyLog(date: '2026-04-02', flow: 'Medium', tags: ['Bloated', 'Backache']),
      ];
      final obs = symptomObservations(logs, periodsFrom(logs, today), today);
      final labels = obs.map((o) => o.tag).toSet();
      expect(labels, contains('Bloating'));
      expect(labels, isNot(contains('Bloated')));
      expect(obs.firstWhere((o) => o.tag == 'Bloating').text, contains('2 days'));
    });
  });

  group('P0-3: reportText parity with cycle_engine', () {
    test('reportText excludes outOfRange (>60d) cycles just like Insights', () {
      final logs = [
        DailyLog(date: '2025-10-01', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-01-10', flow: 'Medium', periodStart: true), // 101-day gap (>60d)
        DailyLog(date: '2026-02-07', flow: 'Medium', periodStart: true), // 28-day cycle
      ];
      final lines = reportText(logs, {'Cycles'}, '2025-10-01 to 2026-02-15');
      final cycleSummary = lines.firstWhere((s) => s.contains('completed cycle') || s.contains('usable cycle'));
      expect(cycleSummary, isNot(contains('101')));
      expect(cycleSummary, contains('28'));
    });
  });

  group('P0-4: BackupCodec preserves fertility, ageRange, dismissedAlerts', () {
    test('restoredSettings retains clinical preferences', () {
      final payload = {
        'schema': 1,
        'logs': <Map<String, dynamic>>[],
        'settings': {
          'theme': 'dark',
          'ageRange': '26–41',
          'fertility': false,
          'context': 'Natural cycles',
          'dismissedAlerts': ['pain:2026-01-01:8'],
          'bio': true,
          'adult': true,
          'reminder': true,
        },
      };
      BackupCodec.validate(payload);
      final restored = BackupCodec.restoredSettings(payload['settings'] as Map);
      expect(restored['ageRange'], '26–41');
      expect(restored['fertility'], isFalse);
      expect(restored['dismissedAlerts'], ['pain:2026-01-01:8']);
      expect(restored['bio'], isFalse);
      expect(restored['adult'], isFalse);
      expect(restored['reminder'], isFalse);
    });
    test('BackupCodec encrypted encode/decode roundtrip preserves pregnancy & clinical settings', () async {
      final key = base64UrlEncode(List<int>.generate(32, (i) => i + 11));
      final payload = {
        'schema': 1,
        'logs': <Map<String, dynamic>>[
          DailyLog(date: '2026-03-01', flow: 'Medium', periodStart: true, measures: {'lh': 'positive'}).toJson(),
        ],
        'settings': {
          'theme': 'dark',
          'ageRange': '18–25',
          'fertility': false,
          'context': pregnancyContext,
          'contextSince': '2026-03-01',
          'pregnancyLmp': '2026-03-01',
          'pregnancyDue': '2026-12-06',
          'pregnancyPrevContext': naturalContext,
          'pregnancyPrevSince': '2025-11-01',
          'dismissedAlerts': ['pain:2026-01-01:8'],
        },
      };
      final encoded = await BackupCodec.encode(payload, key);
      final decoded = await BackupCodec.decode(encoded, key);
      final restored = BackupCodec.restoredSettings(decoded['settings'] as Map);
      expect(restored['context'], pregnancyContext);
      expect(restored['pregnancyLmp'], '2026-03-01');
      expect(restored['pregnancyDue'], '2026-12-06');
      expect(restored['pregnancyPrevContext'], naturalContext);
      expect(restored['pregnancyPrevSince'], '2025-11-01');
      expect(restored['ageRange'], '18–25');
      expect(restored['fertility'], isFalse);
      expect(restored['dismissedAlerts'], ['pain:2026-01-01:8']);
    });
  });

  group('P0-5: AppScope.showFertility & healthPrompts consistency', () {
    testWidgets('AppScope.showFertility is false when Hormonal contraception pauses estimates', (tester) async {
      late bool shown;
      await tester.pumpWidget(
        MaterialApp(
          home: AppScope(
            logs: const [],
            settings: const {'fertility': true, 'context': 'Hormonal contraception'},
            vault: _MemoryVault(),
            refresh: () async {},
            lock: () {},
            child: Builder(
              builder: (context) {
                shown = AppScope.of(context).showFertility;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(shown, isFalse);
    });

    test('healthPrompts checks dismissedAlerts before deduplicating by category', () {
      final today = d(2026, 4, 15);
      final logs = [
        DailyLog(date: '2026-04-14', pain: 9),
        DailyLog(date: '2026-04-15', pain: 8),
      ];
      final dismissedToday = healthPrompts(
        logs,
        {'dismissedAlerts': ['pain:2026-04-15:8']},
        today,
      );
      expect(dismissedToday.any((p) => p.id == 'pain:2026-04-14:9'), isTrue);
    });
  });

  group('P0-6: Gate 2 Ovulation suppression (<20d or >60d)', () {
    test('cycles shorter than 20 days suppress fertile & ovulation indicators', () {
      final logs = [
        DailyLog(date: '2026-01-01', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-01-04', flow: 'Light', periodEnd: true),
        DailyLog(date: '2026-01-19', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-01-22', flow: 'Light', periodEnd: true),
        DailyLog(date: '2026-02-06', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-02-09', flow: 'Light', periodEnd: true),
        DailyLog(date: '2026-02-24', flow: 'Medium', periodStart: true),
        DailyLog(date: '2026-02-27', flow: 'Light', periodEnd: true),
      ];
      final today = d(2026, 3, 1);
      final s = cycleState(logs, today);
      expect(s.estimate!.cycleLength, 18);
      final cal = CalendarModel(s, logs, today);
      for (var i = 0; i < 40; i++) {
        final kind = cal.info(today.add(Duration(days: i))).kind;
        expect(kind, isNot(DayKind.fertile));
        expect(kind, isNot(DayKind.ovulation));
      }
      final events = plan(s, const ReminderPrefs(period: true, fertile: true), today);
      expect(events.map((e) => e.kind), isNot(contains('fertile')));
    });
  });

  group('P1: Pregnancy Mode & CheckInSheet cleanup', () {
    testWidgets('Pregnancy Mode shows gestational age on Today, hides Log period, and strips BBT/LH in AdvancedLog', (tester) async {
      final today = day(DateTime.now());
      final lmp = today.subtract(const Duration(days: 70));
      final settings = {
        'context': 'Pregnancy / pause',
        'pregnancyLmp': dateKey(lmp),
        'fertility': true,
      };
      final vault = _MemoryVault(settings: settings);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppScope(
            logs: [DailyLog(date: dateKey(lmp), flow: 'Medium', periodStart: true)],
            settings: settings,
            vault: vault,
            refresh: () async {},
            lock: () {},
            child: Shell(hasPin: false, onBiometric: (_) async {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('WEEK'), findsOneWidget);
      expect(find.text('Log period'), findsNothing);
      expect(find.text('Daily check-in'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AdvancedLog(log: DailyLog(date: dateKey(today)), vault: vault),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Basal temperature'), findsNothing);
      expect(find.text('Ovulation test'), findsNothing);
      expect(find.text('Cervical mucus'), findsNothing);

      // Calendar & CheckInSheet suppress period-start prompts during Pregnancy Mode
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppScope(
            logs: [DailyLog(date: dateKey(lmp), flow: 'Medium', periodStart: true)],
            settings: settings,
            vault: vault,
            refresh: () async {},
            lock: () {},
            child: Shell(hasPin: false, onBiometric: (_) async {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('Period started here'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: AppScope(
              logs: const [],
              settings: settings,
              vault: vault,
              refresh: () async {},
              lock: () {},
              child: CheckInSheet(date: today),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(find.text('This is the first day of my period'), findsNothing);
    });

    testWidgets('CheckInSheet deletes empty non-period log instead of leaving ghost check-in', (tester) async {
      final today = day(DateTime.now());
      final existing = DailyLog(date: dateKey(today), tags: ['Cramps']);
      final vault = _MemoryVault(logs: [existing]);
      var refreshed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: AppScope(
              logs: vault.storedLogs,
              settings: const {},
              vault: vault,
              refresh: () async {
                refreshed = true;
              },
              lock: () {},
              child: CheckInSheet(date: today),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cramps'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(refreshed, isTrue);
      expect(vault.storedLogs, isEmpty);
    });

    test('Pregnancy 3-way exit transitions & lossless mistake rollback', () {
      final prev = <String, dynamic>{
        'context': naturalContext,
        'contextSince': '2025-11-01',
      };
      final preg = enterPregnancySettings(prev, lmp: d(2026, 3, 1), today: d(2026, 4, 1));
      expect(preg['context'], pregnancyContext);
      expect(preg['pregnancyLmp'], '2026-03-01');
      expect(preg['pregnancyDue'], '2026-12-06');

      // 1. Baby is born -> Postpartum / breastfeeding
      final birth = exitPregnancySettings(preg, PregnancyExit.birth, d(2026, 12, 1));
      expect(birth['context'], postpartumContext);
      expect(birth['contextSince'], '2026-12-01');
      expect(birth.containsKey('pregnancyLmp'), isFalse);

      // 2. No longer pregnant -> Natural cycles from exit date
      final loss = exitPregnancySettings(preg, PregnancyExit.loss, d(2026, 6, 15));
      expect(loss['context'], naturalContext);
      expect(loss['contextSince'], '2026-06-15');
      expect(loss.containsKey('pregnancyDue'), isFalse);

      // 3. Mistake -> lossless rollback to prior context & contextSince
      final mistake = exitPregnancySettings(preg, PregnancyExit.mistake, d(2026, 4, 1));
      expect(mistake['context'], naturalContext);
      expect(mistake['contextSince'], '2025-11-01');
      expect(mistake.containsKey('pregnancyLmp'), isFalse);
      expect(mistake.containsKey('pregnancyPrevContext'), isFalse);
    });

    testWidgets('Onboarding routes Pregnant intent straight past fertility and supports Back cleanly', (tester) async {
      OnboardingResult? got;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Onboarding(
            onDone: (r) async => got = r,
            onRecover: () {},
          ),
        ),
      );
      await tester.tap(find.text('I understand, let\'s start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pregnant'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Your pregnancy baseline'), findsOneWidget);
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      // Should skip fertilityStep and land on Lock step (Step 3 of 3)
      expect(find.text('Lock with a PIN?'), findsOneWidget);
      // Back should return to Step 1 (Pregnant baseline), not Step 2 (fertility)
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Your pregnancy baseline'), findsOneWidget);
      // Forward again and finish without PIN
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Not now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(got?.context, pregnancyContext);
    });

    testWidgets('InsightsView exposes inline age-range picker when ageRange is unset', (tester) async {
      final today = day(DateTime.now());
      final vault = _MemoryVault(logs: [
        DailyLog(date: dateKey(today.subtract(const Duration(days: 30))), flow: 'Medium', periodStart: true),
        DailyLog(date: dateKey(today.subtract(const Duration(days: 2))), flow: 'Medium', periodStart: true),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: AppScope(
              logs: vault.storedLogs,
              settings: vault.storedSettings,
              vault: vault,
              refresh: () async {},
              lock: () {},
              child: const InsightsView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Set age range for a closer check'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Set age range for a closer check'), findsOneWidget);
    });

    testWidgets('EstimateExplainer hides ovulation details when cycleLength < 20 (Gate 2)', (tester) async {
      final today = day(DateTime.now());
      final s1 = today.subtract(const Duration(days: 56));
      final s2 = today.subtract(const Duration(days: 38));
      final s3 = today.subtract(const Duration(days: 20));
      final s4 = today.subtract(const Duration(days: 2));
      final logs = [
        DailyLog(date: dateKey(s1), flow: 'Medium', periodStart: true),
        DailyLog(date: dateKey(s1.add(const Duration(days: 3))), flow: 'Light', periodEnd: true),
        DailyLog(date: dateKey(s2), flow: 'Medium', periodStart: true),
        DailyLog(date: dateKey(s2.add(const Duration(days: 3))), flow: 'Light', periodEnd: true),
        DailyLog(date: dateKey(s3), flow: 'Medium', periodStart: true),
        DailyLog(date: dateKey(s3.add(const Duration(days: 3))), flow: 'Light', periodEnd: true),
        DailyLog(date: dateKey(s4), flow: 'Medium', periodStart: true),
        DailyLog(date: dateKey(s4.add(const Duration(days: 3))), flow: 'Light', periodEnd: true),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: AppScope(
              logs: logs,
              settings: const {'fertility': true},
              vault: _MemoryVault(logs: logs),
              refresh: () async {},
              lock: () {},
              child: const EstimateExplainer(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('under 20 days'), findsOneWidget);
      expect(find.textContaining('14 days before the expected period'), findsNothing);
    });
  });
}
