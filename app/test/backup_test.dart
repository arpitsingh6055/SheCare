import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:avela/backup.dart';
import 'package:avela/domain.dart';
import 'package:avela/reports.dart';

void main() {
  final key = base64UrlEncode(List<int>.generate(32, (i) => i));
  Map<String, dynamic> payload() => {
    'schema': 1,
    'logs': [
      DailyLog(
        date: '2026-01-01',
        notes: 'Private 🌷',
        tags: ['Custom'],
      ).toJson(),
    ],
    'settings': {
      'adult': true,
      'customTags': ['Custom'],
      'bio': true,
    },
  };
  test('encrypted backup roundtrip and wrong-key/tamper rejection', () async {
    final file = await BackupCodec.encode(payload(), key);
    expect(utf8.decode(file).contains('Private'), isFalse);
    final restored = await BackupCodec.decode(file, key);
    expect((restored['logs'] as List).single['notes'], 'Private 🌷');
    await expectLater(
      BackupCodec.decode(file, base64UrlEncode(List.filled(32, 7))),
      throwsA(anything),
    );
    final envelope = jsonDecode(utf8.decode(file)) as Map<String, dynamic>;
    final cipher = base64Decode(envelope['data'] as String);
    cipher[14] ^= 1;
    envelope['data'] = base64Encode(cipher);
    await expectLater(
      BackupCodec.decode(
        Uint8List.fromList(utf8.encode(jsonEncode(envelope))),
        key,
      ),
      throwsA(anything),
    );
    await expectLater(
      BackupCodec.decode(file.sublist(0, 30), key),
      throwsA(anything),
    );
  });
  test('unknown schema and invalid dates reject before replacement', () {
    final p = payload();
    p['schema'] = 2;
    expect(() => BackupCodec.validate(p), throwsFormatException);
    final invalid = payload();
    invalid['logs'][0]['date'] = '2026-02-30';
    expect(() => BackupCodec.validate(invalid), throwsFormatException);
  });
  test('restoring does not re-enable adult features or biometrics', () {
    final s = BackupCodec.restoredSettings(payload()['settings'] as Map);
    expect(s['adult'], false);
    expect(s['bio'], false);
    expect(s['customTags'], ['Custom']);
  });
  test('CSV honors selection and neutralizes formulas', () {
    final l = DailyLog(
      date: '2026-01-01',
      notes: '=HYPERLINK("bad")',
      measures: {'medications': 'private medicine'},
    );
    final text = csvReport([l], {'Notes'});
    expect(text, contains("'=HYPERLINK"));
    expect(text, contains('""bad""'));
    expect(text, isNot(contains('private medicine')));
  });
}
