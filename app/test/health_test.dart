import 'package:flutter_test/flutter_test.dart';
import 'package:avela/domain.dart';
import 'package:avela/health.dart';

void main() {
  List<DailyLog> series() => List.generate(
    9,
    (i) => DailyLog(
      date: dateKey(DateTime.utc(2026, 1, i + 1)),
      measures: {'temperature': i < 6 ? 36.4 : 36.7},
    ),
  );
  test('catalog has over 100 distinct tags', () {
    final tags = tagGroups.values.expand((x) => x).toList();
    expect(tags.length, greaterThanOrEqualTo(100));
    expect(tags.toSet().length, tags.length);
  });
  test('sustained rise is retrospective and gaps/confounders prevent it', () {
    expect(temperatureShifts(series()), [DateTime.utc(2026, 1, 7)]);
    final missing = series()..removeAt(3);
    expect(temperatureShifts(missing), isEmpty);
    final disturbed = series();
    disturbed[7].measures['temperatureDisturbed'] = true;
    expect(temperatureShifts(disturbed), isEmpty);
    final spike = series();
    spike[8].measures['temperature'] = 36.3;
    expect(temperatureShifts(spike), isEmpty);
  });
  test('Fahrenheit normalization gives same shift', () {
    final logs = series();
    for (final l in logs) {
      l.measures['temperature'] =
          (l.measures['temperature'] as double) * 9 / 5 + 32;
      l.measures['temperatureUnit'] = '°F';
    }
    expect(temperatureShifts(logs), [DateTime.utc(2026, 1, 7)]);
  });
  test('insights do not turn missing data into zero', () {
    expect(dayPatterns(series()), isEmpty);
    expect(symptomPatterns(series()), isEmpty);
    expect(lutealEstimate(series()), isNull);
  });
  test('advanced logs preserve Unicode custom tags and measurements', () {
    final l = DailyLog(
      date: '2026-01-01',
      tags: ['My tag 🌷'],
      measures: {'pain:Pelvis': 8, 'medications': 'Test · 5 mg'},
    );
    final restored = DailyLog.fromJson(l.toJson());
    expect(restored.tags, l.tags);
    expect(restored.measures, l.measures);
  });
}
