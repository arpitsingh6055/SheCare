// Tests for the redesign: period recall (0, 1, 2, 3, 6+ periods), estimated
// ends, direct calendar editing with undo, one-tap logging, the 4-digit
// optional PIN, method-aware contraception wording, exports, and
// accessibility guidelines on the new screens.

import 'package:avela/backup.dart';
import 'package:avela/cycle_engine.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart';
import 'package:avela/modes.dart';
import 'package:avela/period_actions.dart';
import 'package:avela/reports.dart';
import 'package:avela/ui/calendar_view.dart';
import 'package:avela/ui/lock_page.dart';
import 'package:avela/ui/pin_pad.dart';
import 'package:avela/ui/recall.dart';
import 'package:avela/ui/scope.dart';
import 'package:avela/ui/tokens.dart';
import 'package:avela/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_goldens/support.dart' show FakeVault, mockChannels;

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);
final today = day(DateTime.now());
DateTime ago(int n) => today.subtract(Duration(days: n));

/// Applies a change to an in-memory list the way the vault would.
List<DailyLog> applied(List<DailyLog> logs, Change c) {
  final by = {for (final l in logs) l.date: l};
  for (final x in c.delete) {
    by.remove(x);
  }
  for (final l in c.save) {
    by[l.date] = l;
  }
  return by.values.toList();
}

void main() {
  setUp(mockChannels);

  group('period recall (onboarding and backfill)', () {
    final t = d(2026, 6, 30);
    List<RecalledPeriod> recalled(int n, {bool ends = true}) => [
      for (var i = 0; i < n; i++)
        RecalledPeriod(t.subtract(Duration(days: 20 + 28 * i)), ends ? t.subtract(Duration(days: 16 + 28 * i)) : null),
    ];

    for (final n in [0, 1, 2, 3, 6, 12]) {
      test('$n remembered periods with start and end become $n recorded periods', () {
        final logs = recallLogs(recalled(n), 5, t);
        final ps = periodsFrom(logs, t);
        expect(ps.length, n);
        for (final p in ps) {
          expect(p.end!.difference(p.start).inDays, 4);
          expect(p.endInferred, isFalse, reason: 'remembered ends are recorded, not estimated');
          expect(p.lengthKnown, isTrue);
        }
      });
    }

    test('start-only periods take the "usually lasts" chip, flagged as estimated', () {
      final logs = recallLogs(recalled(3, ends: false), 6, t);
      final ps = periodsFrom(logs, t);
      expect(ps.length, 3);
      for (final p in ps) {
        expect(p.end!.difference(p.start).inDays, 5);
        expect(p.endFromUsual, isTrue);
        expect(p.lengthKnown, isFalse, reason: 'estimated lengths stay out of period-length stats');
      }
      expect(logs.where(isEndEstimated).length, 3);
    });

    test('mixed: remembered end stays recorded, forgotten end is estimated', () {
      final logs = recallLogs([RecalledPeriod(d(2026, 5, 1), d(2026, 5, 6)), RecalledPeriod(d(2026, 5, 29))], 4, t);
      final ps = periodsFrom(logs, t);
      expect(ps[0].endFromUsual, isFalse);
      expect(ps[0].end, d(2026, 5, 6));
      expect(ps[1].endFromUsual, isTrue);
      expect(ps[1].end, d(2026, 6, 1));
    });

    test('"Not sure" leaves start-only periods without an end', () {
      final logs = recallLogs(recalled(2, ends: false), null, t);
      expect(logs.where((l) => l.periodEnd), isEmpty);
    });

    test('live narrowing comes from the engine and never widens as periods are added', () {
      final widths = [
        for (final n in [0, 1, 2, 3, 4, 6]) RecallPreview.of(recalled(n), 5, t).windowDays,
      ];
      // 0 periods: no estimate; 1: typical ±5 (11 days); 2: one cycle ±4 (9).
      expect(widths[0], isNull);
      expect(widths[1], 11);
      expect(widths[2], 9);
      for (var i = 2; i < widths.length; i++) {
        expect(widths[i]! <= widths[i - 1]!, isTrue, reason: 'widths $widths');
      }
      expect(widths.last! < 9, isTrue);
    });

    test('tapping: first day, then last day; tapping the first day again removes it', () {
      var (ps, why) = recallTap(const [], d(2026, 6, 10), 5, t);
      expect(why, isNull);
      expect(ps.single.end, isNull);
      (ps, why) = recallTap(ps, d(2026, 6, 14), 5, t);
      expect(ps.single.end, d(2026, 6, 14));
      // A day inside an existing period moves its end.
      (ps, why) = recallTap(ps, d(2026, 6, 12), 5, t);
      expect(ps.single.end, d(2026, 6, 12));
      // Second period a month earlier.
      (ps, why) = recallTap(ps, d(2026, 5, 13), 5, t);
      expect(ps.length, 2);
      (ps, why) = recallTap(ps, d(2026, 6, 10), 5, t);
      expect(ps.single.start, d(2026, 5, 13));
    });

    test('tapping a future day or a day too close to another start is refused', () {
      expect(recallTap(const [], t.add(const Duration(days: 1)), 5, t).$2, isNotNull);
      final ps = [RecalledPeriod(d(2026, 6, 1), d(2026, 6, 5))];
      final (same, why) = recallTap(ps, d(2026, 6, 12), 5, t);
      expect(why, contains('only 11 days'));
      expect(same, ps);
    });

    test('backfill merges with what is already logged without duplicating', () {
      final existing = recallLogs([RecalledPeriod(d(2026, 6, 2), d(2026, 6, 6))], 5, t);
      final added = recallLogs([RecalledPeriod(d(2026, 5, 4), d(2026, 5, 8)), RecalledPeriod(d(2026, 6, 2))], 5, t, existing: existing);
      final all = applied(existing, Change(added));
      expect(periodsFrom(all, t).map((p) => p.start), [d(2026, 5, 4), d(2026, 6, 2)]);
    });
  });

  group('direct calendar editing (period days)', () {
    final t = d(2026, 6, 30);
    final base = recallLogs([RecalledPeriod(d(2026, 5, 1), d(2026, 5, 5)), RecalledPeriod(d(2026, 6, 1), d(2026, 6, 5))], 5, t);

    test('marking days in an empty past month adds a retroactive period', () {
      final marked = {...periodDays(base, t), for (var i = 2; i <= 6; i++) d(2026, 4, i)};
      final c = applyPeriodDays(base, marked, t);
      expect(c.summary, 'Period added');
      final ps = periodsFrom(applied(base, c), t);
      expect(ps.first.start, d(2026, 4, 2));
      expect(ps.first.end, d(2026, 4, 6));
      expect(ps.length, 3);
    });

    test('extending and shortening an existing period edits it in place', () {
      final marked = periodDays(base, t)..addAll([d(2026, 5, 6), d(2026, 5, 7)])..remove(d(2026, 6, 5));
      final ps = periodsFrom(applied(base, applyPeriodDays(base, marked, t)), t);
      expect(ps[0].end, d(2026, 5, 7));
      expect(ps[1].end, d(2026, 6, 4));
      expect(ps.length, 2);
    });

    test('a one-day gap is the same bleed; unmarking all days removes the period and its flow', () {
      final withFlow = applied(base, Change([DailyLog(date: dateKey(d(2026, 6, 3)), flow: 'Heavy', tags: ['Cramps'])]));
      final marked = periodDays(withFlow, t)..removeAll([for (var i = 1; i <= 5; i++) d(2026, 6, i)]);
      final c = applyPeriodDays(withFlow, marked, t);
      final after = applied(withFlow, c);
      expect(periodsFrom(after, t).length, 1);
      final kept = after.firstWhere((l) => l.date == dateKey(d(2026, 6, 3)));
      expect(kept.flow, 'None', reason: 'unmarked days lose bleeding so the period is not re-inferred');
      expect(kept.tags, ['Cramps'], reason: 'symptoms are never lost');
    });

    test('overlapping runs that would make a too-short cycle are refused', () {
      final marked = periodDays(base, t)..addAll([d(2026, 5, 12), d(2026, 5, 13)]);
      expect(() => applyPeriodDays(base, marked, t), throwsA(isA<PeriodError>()));
    });

    test('future days cannot be marked', () {
      expect(() => applyPeriodDays(base, {t.add(const Duration(days: 1))}, t), throwsA(isA<PeriodError>()));
    });

    test('a run reaching today stays ongoing', () {
      final marked = periodDays(base, t)..addAll([t.subtract(const Duration(days: 1)), t]);
      final ps = periodsFrom(applied(base, applyPeriodDays(base, marked, t)), t);
      expect(ps.last.ongoing, isTrue);
    });

    test('undo restores exactly the previous records', () {
      final marked = {...periodDays(base, t), for (var i = 2; i <= 6; i++) d(2026, 4, i)}..remove(d(2026, 6, 1));
      final c = applyPeriodDays(base, marked, t);
      final byDate = {for (final l in base) l.date: l};
      final before = {for (final l in c.save) l.date: byDate[l.date], for (final x in c.delete) x: byDate[x]};
      var after = applied(base, c);
      // Undo, as AppScope.apply does it.
      after = applied(after, Change([for (final e in before.entries) if (e.value != null) e.value!], [for (final e in before.entries) if (e.value == null) e.key]));
      String dump(List<DailyLog> ls) => (ls.map((l) => l.toJson().toString()).toList()..sort()).join('\n');
      expect(dump(after), dump(base));
    });

    test('editing a period keeps an estimated end flagged only until it changes', () {
      final est = recallLogs([RecalledPeriod(d(2026, 6, 1))], 5, t);
      final p = periodsFrom(est, t).single;
      expect(p.endFromUsual, isTrue);
      final moved = periodsFrom(applied(est, editPeriod(est, p, d(2026, 5, 31), p.end, t)), t).single;
      expect(moved.endFromUsual, isTrue, reason: 'only the start changed');
      final confirmed = periodsFrom(applied(est, editPeriod(est, p, p.start, d(2026, 6, 4), t)), t).single;
      expect(confirmed.endFromUsual, isFalse);
    });
  });

  group('exports keep recorded and estimated ends apart', () {
    test('CSV has period_end and period_end_estimated', () {
      final logs = recallLogs([RecalledPeriod(d(2026, 5, 1), d(2026, 5, 5)), RecalledPeriod(d(2026, 6, 1))], 5, d(2026, 6, 30));
      final csv = csvReport(logs..sort((a, b) => a.date.compareTo(b.date)), {'Cycles'});
      final lines = csv.split('\n');
      expect(lines.first, contains('"period_end","period_end_estimated"'));
      expect(lines.where((l) => l.startsWith('"2026-05-05"')).single, contains('"true","false"'));
      expect(lines.where((l) => l.startsWith('"2026-06-05"')).single, contains('"true","true"'));
    });
  });

  group('hormonal contraception is method-aware, never "safe days"', () {
    test('pill/patch/ring/implant: usually stops ovulation; IUD and mini-pill: can still ovulate', () {
      for (final m in usuallyAnovulatoryMethods) {
        final text = contraceptionPauseReason({contraceptionMethodKey: m});
        expect(text, contains('usually stops ovulation'));
      }
      for (final m in notReliablyAnovulatoryMethods) {
        final text = contraceptionPauseReason({contraceptionMethodKey: m});
        expect(text, contains('ovulation can still happen'));
        expect(text, isNot(contains('stops ovulation')));
      }
      for (final m in [...contraceptionMethods, null]) {
        expect(contraceptionPauseReason({contraceptionMethodKey: m}).toLowerCase(), isNot(contains('safe')));
      }
    });

    test('copper IUD is not hormonal: estimates and fertile days stay available', () {
      expect(regularForecastAllowed({'context': copperIudContext}), isTrue);
      expect(fertilityAllowed({'context': copperIudContext}), isTrue);
      expect(fertilityAllowed({'context': contraceptionContext, contraceptionMethodKey: 'Hormonal IUD'}), isFalse);
    });

    test('backup keeps the method', () {
      final s = BackupCodec.restoredSettings({'context': contraceptionContext, 'contraceptionMethod': 'Ring'.replaceAll('Ring', 'Vaginal ring')});
      expect(s['contraceptionMethod'], 'Vaginal ring');
      expect(BackupCodec.restoredSettings({'contraceptionMethod': 'Safe days'}).containsKey('contraceptionMethod'), isFalse);
    });
  });

  group('PIN: exactly 4 digits, optional; older longer PINs still unlock', () {
    test('patterns', () {
      expect(newPinPattern.hasMatch('1234'), isTrue);
      expect(newPinPattern.hasMatch('12345'), isFalse);
      expect(pinPattern.hasMatch('123456'), isTrue, reason: 'existing 6-digit PINs still unlock');
    });

    Widget setup({required void Function(String) onDone, VoidCallback? onSkip}) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: SingleChildScrollView(child: PinSetup(onDone: (p) async => onDone(p), onSkip: onSkip))),
    );

    Future<void> digits(WidgetTester t, String s) async {
      for (final c in s.split('')) {
        await t.tap(find.bySemanticsLabel(c));
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('setup auto-advances on the 4th digit and confirm saves on the 4th', (t) async {
      final got = <String>[];
      await t.pumpWidget(setup(onDone: got.add));
      expect(find.bySemanticsLabel('Continue'), findsNothing, reason: 'no Continue key');
      await digits(t, '258');
      expect(find.text('Confirm your PIN'), findsNothing);
      await digits(t, '0');
      expect(find.text('Confirm your PIN'), findsOneWidget);
      await digits(t, '2580');
      expect(got, ['2580']);
    });

    testWidgets('a mismatch shakes and asks again; twice starts over', (t) async {
      final got = <String>[];
      await t.pumpWidget(setup(onDone: got.add));
      await digits(t, '1111');
      await digits(t, '2222');
      expect(find.textContaining('didn\'t match'), findsOneWidget);
      expect(find.text('Confirm your PIN'), findsOneWidget);
      await digits(t, '3333');
      expect(find.text('Choose a PIN'), findsOneWidget);
      await digits(t, '4444');
      await digits(t, '4444');
      expect(got, ['4444']);
      await t.pumpAndSettle();
    });

    testWidgets('a fifth digit is ignored', (t) async {
      final got = <String>[];
      await t.pumpWidget(setup(onDone: got.add));
      await digits(t, '12345');
      expect(find.text('Confirm your PIN'), findsOneWidget);
      expect(t.widget<PinDots>(find.byType(PinDots)).filled, 0, reason: 'the 5th tap did not spill into the confirm step');
    });

    testWidgets('PIN is optional: skip', (t) async {
      var skipped = false;
      await t.pumpWidget(setup(onDone: (_) {}, onSkip: () => skipped = true));
      await t.tap(find.text('Not now'));
      expect(skipped, isTrue);
    });

    Widget lock({int? length = 4, DateTime? until, bool bio = false, required void Function(String, bool) onUnlock}) => MaterialApp(
      home: LockPage(
        busy: false,
        biometric: bio,
        error: null,
        pinLength: length,
        lockedUntil: until,
        onUnlock: (p, {bool biometric = false}) async => onUnlock(p, biometric),
      ),
    );

    testWidgets('unlock opens on the 4th digit', (t) async {
      final got = <String>[];
      await t.pumpWidget(lock(onUnlock: (p, _) => got.add(p)));
      await digits(t, '2580');
      expect(got, ['2580']);
    });

    testWidgets('a legacy 6-digit PIN still opens on its 6th digit', (t) async {
      final got = <String>[];
      await t.pumpWidget(lock(length: 6, onUnlock: (p, _) => got.add(p)));
      await digits(t, '1234');
      expect(got, isEmpty);
      await digits(t, '56');
      expect(got, ['123456']);
    });

    testWidgets('lockout shows a live countdown and disables the keys', (t) async {
      final got = <String>[];
      await t.pumpWidget(lock(until: DateTime.now().add(const Duration(seconds: 20)), onUnlock: (p, _) => got.add(p)));
      expect(find.textContaining('Try again in 0:2'), findsOneWidget);
      await digits(t, '1234');
      expect(got, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('biometric key asks for biometrics; the PIN remains the fallback', (t) async {
      final got = <(String, bool)>[];
      await t.pumpWidget(lock(bio: true, onUnlock: (p, b) => got.add((p, b))));
      await t.tap(find.bySemanticsLabel('Use fingerprint or face'));
      await digits(t, '1234');
      expect(got, [('', true), ('1234', false)]);
    });
  });

  group('onboarding', () {
    Future<OnboardingResult?> run(WidgetTester t, Future<void> Function() steps) async {
      t.view.physicalSize = const Size(412, 915);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      OnboardingResult? got;
      await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: Onboarding(onDone: (r) async => got = r, onRecover: () {})));
      await t.tap(find.text('I understand, let\'s start'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await steps();
      return got;
    }

    Future<void> tapDay(WidgetTester t, DateTime date) async {
      final f = find.byWidgetPredicate((w) => w is RecallDay && w.date == date);
      await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(t.element(f), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    testWidgets('0 periods: skip everything, no PIN', (t) async {
      final r = await run(t, () async {
        await t.tap(find.text('Skip for now'));
        await t.pumpAndSettle();
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        await t.tap(find.text('Not now'));
        await t.pumpAndSettle();
      });
      expect(r!.periods, isEmpty);
      expect(r.pin, isNull);
    });

    testWidgets('2 periods with start and end by tapping, then a 4-digit PIN', (t) async {
      final r = await run(t, () async {
        await tapDay(t, ago(3));
        await tapDay(t, ago(1));
        // An earlier period: shown months include the previous one.
        await tapDay(t, ago(31));
        await tapDay(t, ago(27));
        expect(find.textContaining('Continue with 2 periods'), findsOneWidget);
        await t.tap(find.textContaining('Continue with 2 periods'));
        await t.pumpAndSettle();
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        for (final c in '13571357'.split('')) {
          await t.tap(find.bySemanticsLabel(c));
          await t.pump(const Duration(milliseconds: 250));
        }
        await t.pumpAndSettle();
      });
      expect(r!.periods.map((p) => (p.start, p.end)), [(ago(31), ago(27)), (ago(3), ago(1))]);
      expect(r.pin, '1357');
    });
  });

  group('Today and Calendar', () {
    Widget shell(FakeVault v) => StatefulBuilder(
      builder: (context, setState) => MaterialApp(
        theme: buildTheme(Brightness.light),
        home: AppScope(
          logs: [...v.store],
          settings: {...v.prefs},
          vault: v,
          refresh: () async => setState(() {}),
          lock: () {},
          child: Shell(hasPin: false, onBiometric: (_) async {}),
        ),
      ),
    );

    testWidgets('log period start + heavy flow + 2 symptoms in 4 taps, no sheets', (t) async {
      t.view.physicalSize = const Size(412, 915);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final v = FakeVault(logs: [
        DailyLog(date: dateKey(ago(40)), flow: 'Medium', periodStart: true),
        DailyLog(date: dateKey(ago(36)), periodEnd: true),
      ]);
      await t.pumpWidget(shell(v));
      var taps = 0;
      Future<void> tap(Finder f) async {
        // Centre it: the floating navigation covers the bottom edge.
        await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
        await t.pumpAndSettle();
        await Scrollable.ensureVisible(t.element(f), alignment: .5);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
        taps++;
      }

      await tap(find.text('Period started today'));
      await tap(find.text('Heavy'));
      await tap(find.text('Cramps'));
      await tap(find.text('Fatigue'));
      final log = v.store.firstWhere((l) => l.date == dateKey(today));
      expect(log.periodStart, isTrue);
      expect(log.flow, 'Heavy');
      expect(log.tags, containsAll(['Cramps', 'Fatigue']));
      expect(taps, 4);
      expect(find.byType(BottomSheet), findsNothing);
      // Then: ended today, one tap.
      await tap(find.text('Period ended today'));
      expect(v.store.firstWhere((l) => l.date == dateKey(today)).periodEnd, isTrue);
    });

    testWidgets('quick symptom tap can be undone', (t) async {
      final v = FakeVault(logs: [DailyLog(date: dateKey(ago(12)), flow: 'Medium', periodStart: true)]);
      t.view.physicalSize = const Size(412, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(shell(v));
      await t.scrollUntilVisible(find.text('Cramps'), 200, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(t.element(find.text('Cramps')), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(find.text('Cramps'));
      await t.pumpAndSettle();
      expect(v.store.any((l) => l.date == dateKey(today)), isTrue);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(v.store.any((l) => l.date == dateKey(today)), isFalse);
    });

    testWidgets('calendar edit mode: mark days, save once, undo', (t) async {
      t.view.physicalSize = const Size(412, 915);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final v = FakeVault(logs: [DailyLog(date: dateKey(ago(40)), flow: 'Medium', periodStart: true), DailyLog(date: dateKey(ago(36)), periodEnd: true)]);
      await t.pumpWidget(shell(v));
      await t.tap(find.byTooltip('Calendar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Edit period days'));
      await t.pumpAndSettle();
      final first = DateTime.utc(today.year, today.month);
      final days = [for (var i = 0; i < 3; i++) first.add(Duration(days: i))].where((x) => !x.isAfter(today) && today.difference(x).inDays < 30).toList();
      if (days.isEmpty) return; // first of month is too close to the last period
      for (final x in days) {
        await t.tap(find.byWidgetPredicate((w) => w is RecallDay && w.date == x));
        await t.pump();
      }
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      final s = cycleState(v.store, DateTime.now());
      expect(s.periods.any((p) => p.start == days.first), isTrue);
      expect(find.byType(CalendarView), findsOneWidget);
    });
  });

  group('accessibility guidelines on the new screens', () {
    for (final b in Brightness.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${b.name} ${scale}x: lock, PIN setup, onboarding recall, Today', (t) async {
          t.view.physicalSize = const Size(360, 640);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearAllTestValues);
          final h = t.ensureSemantics();
          Future<void> check() async {
            expect(t.takeException(), isNull);
            await expectLater(t, meetsGuideline(androidTapTargetGuideline));
            await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(t, meetsGuideline(textContrastGuideline));
          }

          await t.pumpWidget(MaterialApp(theme: buildTheme(b), home: LockPage(busy: false, biometric: true, error: null, pinLength: 4, onUnlock: (_, {bool biometric = false}) async {})));
          await t.pumpAndSettle();
          await check();
          await t.pumpWidget(MaterialApp(theme: buildTheme(b), home: Scaffold(body: SafeArea(child: SingleChildScrollView(child: PinSetup(onDone: (_) async {}, onSkip: () {}))))));
          await t.pumpAndSettle();
          await check();
          await t.pumpWidget(MaterialApp(theme: buildTheme(b), home: Onboarding(onDone: (_) async {}, onRecover: () {})));
          await t.pumpAndSettle();
          await check();
          await t.tap(find.text('I understand, let\'s start'));
          await t.pumpAndSettle();
          await t.tap(find.text('Continue'));
          await t.pumpAndSettle();
          await check();
          final v = FakeVault(logs: [
            DailyLog(date: dateKey(ago(40)), flow: 'Medium', periodStart: true),
            DailyLog(date: dateKey(ago(36)), periodEnd: true),
            DailyLog(date: dateKey(ago(12)), flow: 'Medium', periodStart: true),
            DailyLog(date: dateKey(ago(8)), periodEnd: true),
          ]);
          await t.pumpWidget(MaterialApp(
            theme: buildTheme(b),
            home: AppScope(logs: v.store, settings: const {}, vault: v, refresh: () async {}, lock: () {}, child: Shell(hasPin: false, onBiometric: (_) async {})),
          ));
          await t.pumpAndSettle();
          await check();
          await t.tap(find.byTooltip('Calendar'));
          await t.pumpAndSettle();
          await check();
          await t.tap(find.text('Edit period days'));
          await t.pumpAndSettle();
          await check();
          h.dispose();
        });
      }
    }
  });
}
