import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:avela/vault.dart';
import 'package:avela/domain.dart';
import 'package:avela/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:avela/backup.dart';
import 'package:avela/reports.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('encrypted persistence, wrong PIN, relock and deletion', (
    tester,
  ) async {
    final vault = Vault();
    // Only run on a disposable emulator: fixture resets its app sandbox.
    await vault.storage.deleteAll();
    await deleteDatabase('${await getDatabasesPath()}/avela.db');
    await vault.create('815629');
    await vault.save(
      DailyLog(
        date: '2026-01-01',
        flow: 'Heavy',
        pain: 7,
        periodStart: true,
        notes: 'secret fixture 🪷',
        tags: ['Tired', 'Personal 🌷'],
        measures: {
          'temperature': 36.5,
          'pain:Pelvis': 7,
          'medications': 'Example 5 mg',
        },
      ),
    );
    await vault.lock();
    expect(vault.isOpen, isFalse);
    final bytes = await File('${await getDatabasesPath()}/avela.db')
        .readAsBytes();
    final raw = latin1.decode(bytes);
    expect(raw.contains('SQLite format 3'), isFalse);
    expect(raw.contains('secret fixture'), isFalse);
    await expectLater(vault.unlock('999999'), throwsStateError);
    expect(vault.isOpen, isFalse);
    await vault.unlock('815629');
    expect((await vault.logs()).single.pain, 7);
    expect((await vault.logs()).single.tags, ['Tired', 'Personal 🌷']);
    expect((await vault.logs()).single.measures['temperature'], 36.5);
    final recoveryKey = base64UrlEncode(List<int>.generate(32, (i) => i + 1));
    final encrypted = await BackupCodec.encode(
      await vault.snapshot(),
      recoveryKey,
    );
    final payload = await BackupCodec.decode(encrypted, recoveryKey);
    await vault.delete('2026-01-01');
    await vault.restore(payload);
    expect((await vault.logs()).single.notes, 'secret fixture 🪷');
    final invalid = Map<String, dynamic>.from(payload)..['schema'] = 88;
    await expectLater(vault.restore(invalid), throwsFormatException);
    expect((await vault.logs()).single.pain, 7);
    await vault.recover(payload, '628195');
    await vault.lock();
    await expectLater(vault.unlock('815629'), throwsStateError);
    await vault.unlock('628195');
    expect((await vault.logs()).single.tags, ['Tired', 'Personal 🌷']);
    final report = await makePdf(
      'SheCare · doctor summary',
      reportText(
        [
          for (var i = 1; i <= 20; i++)
            DailyLog(
              date: '2026-01-${i.toString().padLeft(2, '0')}',
              flow: i < 5 ? 'Medium' : 'None',
              pain: i % 4,
              tags: ['Tired'],
              notes:
                  'Synthetic sample for layout verification. No personal data.',
              measures: {'medications': 'Example medication as entered'},
            ),
        ],
        reportFields.toSet(),
        '2026-01-01 to 2026-01-20',
      ),
    );
    final rendered = await files.invokeMethod<List<dynamic>>('renderPdf', {
      'bytes': report,
    });
    expect(rendered, isNotEmpty);
    final output = (await getExternalStorageDirectory())!;
    await File('${output.path}/report-fixture.pdf').writeAsBytes(report);
    await File('${output.path}/report-fixture.png')
        .writeAsBytes(rendered!.first as List<int>);
    if (const bool.fromEnvironment('CAPTURE_QA')) {
      for (var i = 0; i < rendered.length; i++) {
        await File('${output.path}/report-page-${i + 1}.png')
            .writeAsBytes(rendered[i] as List<int>);
      }
      debugPrint('QA_FILES_READY');
      await Future<void>.delayed(const Duration(seconds: 30));
    }
    await vault.delete('2026-01-01');
    expect(await vault.logs(), isEmpty);
    await vault.lock();
    app.main();
    await tester.pumpAndSettle();
    // The PIN length is known, so the app opens on the last digit.
    for (final d in '628195'.split('')) {
      await tester.tap(find.bySemanticsLabel(d));
      await tester.pump();
    }
    // Allow the real platform storage and Argon2 isolate to complete.
    for (var i = 0; i < 60 && find.text('Log your last period').evaluate().isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump();
    }
    expect(find.text('Log your last period'), findsOneWidget);
    await tester.tap(find.text('Log your last period'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heavy'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('End period'), findsOneWidget);
    expect(find.text('PERIOD · DAY'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('SheCare is locked'), findsOneWidget);
    expect(find.text('End period'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // The period start the UI saved is persisted in the encrypted store.
    await vault.unlock('628195');
    expect((await vault.logs()).single.periodStart, isTrue);
    await vault.lock();
  });

  testWidgets('app lock can be turned off and on without losing data', (tester) async {
    final vault = Vault();
    await vault.storage.deleteAll();
    await deleteDatabase('${await getDatabasesPath()}/avela.db');
    await vault.createWithoutPin();
    expect(await vault.hasPin(), isFalse);
    await vault.save(DailyLog(date: '2026-02-01', flow: 'Light', periodStart: true));
    await vault.lock();
    final raw = latin1.decode(await File('${await getDatabasesPath()}/avela.db').readAsBytes());
    expect(raw.contains('SQLite format 3'), isFalse);
    await vault.openWithoutPin();
    await vault.setPin('424242');
    await vault.lock();
    expect(await vault.hasPin(), isTrue);
    await expectLater(vault.openWithoutPin(), throwsStateError);
    await vault.unlock('424242');
    expect(await vault.pinLength(), 6);
    // A 4-digit PIN is accepted and its length is recorded for auto-open.
    await vault.setPin('2580');
    await vault.lock();
    expect(await vault.pinLength(), 4);
    await expectLater(vault.unlock('258'), throwsStateError);
    await vault.storage.delete(key: 'retryAfter');
    await vault.unlock('2580');
    expect((await vault.logs()).single.flow, 'Light');
    await vault.removePin();
    expect(await vault.pinLength(), isNull);
    await vault.lock();
    await vault.openWithoutPin();
    expect((await vault.logs()).single.periodStart, isTrue);
    await vault.erase();
    expect(await vault.exists(), isFalse);
  });
}
