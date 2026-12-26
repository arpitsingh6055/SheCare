import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'domain.dart';
import 'insights.dart' show ageRanges;
import 'modes.dart' show contexts, contraceptionMethods;

class BackupCodec {
  static const maxBytes = 20 * 1024 * 1024;
  // Keeps the original name on purpose: changing it would make existing
  // backups unreadable.
  static const aad = 'Avela encrypted backup v1';
  static Future<Uint8List> encode(
    Map<String, dynamic> payload,
    String key,
  ) async {
    validate(payload);
    final bytes = base64Url.decode(key.trim());
    if (bytes.length != 32) {
      throw const FormatException('Recovery key must contain 32 bytes');
    }
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: SecretKey(bytes),
      aad: utf8.encode(aad),
    );
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': 'avela',
          'version': 1,
          'data': base64Encode(box.concatenation()),
        }),
      ),
    );
  }

  static Future<Map<String, dynamic>> decode(Uint8List file, String key) async {
    if (file.length > maxBytes) throw const FormatException('Backup too large');
    final envelope = jsonDecode(utf8.decode(file));
    if (envelope is! Map ||
        envelope['format'] != 'avela' ||
        envelope['version'] != 1) {
      throw const FormatException('Unsupported backup format');
    }
    final bytes = base64Url.decode(key.trim());
    if (bytes.length != 32) throw const FormatException('Invalid recovery key');
    final raw = await AesGcm.with256bits().decrypt(
      SecretBox.fromConcatenation(
        base64Decode(envelope['data'] as String),
        nonceLength: 12,
        macLength: 16,
      ),
      secretKey: SecretKey(bytes),
      aad: utf8.encode(aad),
    );
    final payload = jsonDecode(utf8.decode(raw));
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup');
    }
    validate(payload);
    return payload;
  }

  static void validate(Map<String, dynamic> payload) {
    if (payload['schema'] != 1 ||
        payload['logs'] is! List ||
        payload['settings'] is! Map) {
      throw const FormatException('Invalid backup schema');
    }
    final logs = payload['logs'] as List;
    if (logs.length > 50000) throw const FormatException('Too many records');
    final dates = <String>{};
    for (final row in logs) {
      if (row is! Map<String, dynamic> || row['date'] is! String) {
        throw const FormatException('Invalid record');
      }
      final date = row['date'] as String;
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
          dateKey(civilDate(date)) != date ||
          !dates.add(date) ||
          date.compareTo(dateKey(DateTime.now())) > 0) {
        throw const FormatException('Invalid or duplicate date');
      }
      if (row['pain'] is! int ||
          (row['pain'] as int) < 0 ||
          (row['pain'] as int) > 10 ||
          row['notes'] is! String ||
          (row['notes'] as String).length > 4000) {
        throw const FormatException('Invalid symptom record');
      }
      if (![
            'None',
            'Spotting',
            'Light',
            'Medium',
            'Heavy',
          ].contains(row['flow']) ||
          !['None', 'Small', 'Large'].contains(row['clots'])) {
        throw const FormatException('Invalid bleeding record');
      }
      if (row['periodStart'] is! bool ||
          (row['periodEnd'] != null && row['periodEnd'] is! bool) ||
          row['excluded'] is! bool ||
          row['tags'] is! List ||
          row['measures'] is! Map) {
        throw const FormatException('Invalid record types');
      }
      final tags = row['tags'] as List;
      if (tags.length > 1000 ||
          tags.any((v) => v is! String || v.length > 100)) {
        throw const FormatException('Invalid tags');
      }
      final measures = row['measures'] as Map;
      if (measures.length > 100) {
        throw const FormatException('Too many measurements');
      }
      for (final e in measures.entries) {
        if (e.key is! String || e.key.length > 100) {
          throw const FormatException('Invalid measurement key');
        }
        final value = e.value;
        if ([
              'temperature',
              'weight',
              'energy',
              'mood',
              'sleepHours',
            ].contains(e.key) &&
            value != null &&
            value is! num) {
          throw const FormatException('Invalid numeric measurement');
        }
        if ([
              'temperatureUnit',
              'weightUnit',
              'temperatureTime',
              'mucus',
              'ovulationTest',
              'medications',
              'supplements',
            ].contains(e.key) &&
            value != null &&
            value is! String) {
          throw const FormatException('Invalid text measurement');
        }
        if (e.key == 'temperatureUnit' &&
            value != null &&
            !['°C', '°F'].contains(value)) {
          throw const FormatException('Invalid unit');
        }
        if (e.key == 'weightUnit' &&
            value != null &&
            !['kg', 'lb'].contains(value)) {
          throw const FormatException('Invalid unit');
        }
        if (e.key == 'mucus' &&
            value != null &&
            ![
              'Dry',
              'Sticky',
              'Creamy',
              'Watery',
              'Slippery / stretchy',
              'Unsure',
            ].contains(value)) {
          throw const FormatException('Invalid mucus observation');
        }
        if (e.key == 'ovulationTest' &&
            value != null &&
            !['Negative', 'Positive', 'Unclear'].contains(value)) {
          throw const FormatException('Invalid test observation');
        }
        if (e.key == lhTestKey &&
            value != null &&
            normalizeLhValue(value) == null) {
          throw const FormatException('Invalid LH test observation');
        }
        if (['energy', 'mood'].contains(e.key) &&
            value is num &&
            (value < 1 || value > 5)) {
          throw const FormatException('Invalid rating');
        }
        if (value != null &&
            value is! String &&
            value is! num &&
            value is! bool) {
          throw const FormatException('Invalid measurement');
        }
        if (value is String && value.length > 4000 ||
            value is num && !value.isFinite) {
          throw const FormatException('Invalid measurement value');
        }
        if (e.key.toString().startsWith('pain:') &&
            value != null &&
            (value is! num || value < 0 || value > 10)) {
          throw const FormatException('Invalid pain location');
        }
      }
    }
    final s = payload['settings'] as Map;
    for (final key in ['customTags', 'modes', 'dismissedAlerts']) {
      final v = s[key];
      if (v != null &&
          (v is! List ||
              v.length > 50000 ||
              v.any((x) => x is! String || x.length > 200))) {
        throw const FormatException('Invalid preferences');
      }
    }
    for (final key in [
      'theme',
      'goal',
      'context',
      'contextSince',
      'ageRange',
      'pregnancyLmp',
      'pregnancyDue',
      'pregnancyPrevContext',
      'pregnancyPrevSince',
      'backupKey',
      'contraceptionMethod',
    ]) {
      if (s[key] != null && s[key] is! String) {
        throw const FormatException('Invalid preference type');
      }
    }
    if (s['fertility'] != null && s['fertility'] is! bool) {
      throw const FormatException('Invalid fertility preference');
    }
    if (s['ageRange'] != null && !ageRanges.contains(s['ageRange'])) {
      throw const FormatException('Invalid age range');
    }
    if (s['pregnancyPrevContext'] != null && !contexts.contains(s['pregnancyPrevContext'])) {
      throw const FormatException('Invalid context');
    }
    for (final dateField in ['contextSince', 'pregnancyLmp', 'pregnancyDue', 'pregnancyPrevSince']) {
      if (s[dateField] != null &&
          (dateKey(civilDate(s[dateField] as String)) != s[dateField])) {
        throw const FormatException('Invalid date preference');
      }
    }
  }

  static Map<String, dynamic> restoredSettings(Map settings) => {
    if (['system', 'light', 'dark'].contains(settings['theme']))
      'theme': settings['theme'],
    if (['Understand my patterns', 'Track symptoms'].contains(settings['goal']))
      'goal': settings['goal'],
    if (contexts.contains(settings['context']))
      'context': settings['context'],
    if (settings['contextSince'] != null)
      'contextSince': settings['contextSince'],
    if (settings['ageRange'] != null && ageRanges.contains(settings['ageRange']))
      'ageRange': settings['ageRange'],
    if (settings['fertility'] is bool) 'fertility': settings['fertility'],
    if (contraceptionMethods.contains(settings['contraceptionMethod']))
      'contraceptionMethod': settings['contraceptionMethod'],
    if (settings['pregnancyLmp'] != null) 'pregnancyLmp': settings['pregnancyLmp'],
    if (settings['pregnancyDue'] != null) 'pregnancyDue': settings['pregnancyDue'],
    if (settings['pregnancyPrevContext'] != null && contexts.contains(settings['pregnancyPrevContext']))
      'pregnancyPrevContext': settings['pregnancyPrevContext'],
    if (settings['pregnancyPrevSince'] != null)
      'pregnancyPrevSince': settings['pregnancyPrevSince'],
    if (settings['dismissedAlerts'] != null)
      'dismissedAlerts': List<String>.from(settings['dismissedAlerts'] as List),
    if (settings['customTags'] != null) 'customTags': settings['customTags'],
    if (settings['modes'] != null)
      'modes': (settings['modes'] as List)
          .where(
            (m) =>
                ['PCOS', 'Endometriosis', 'PMDD', 'Perimenopause'].contains(m),
          )
          .toList(),
    'adult': false,
    'screenshots': true,
    'bio': false,
    'reminder': false,
  };
}
