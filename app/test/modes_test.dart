import 'package:flutter_test/flutter_test.dart';
import 'package:avela/domain.dart';
import 'package:avela/modes.dart';

void main() {
  test(
    'fertility defaults off and incompatible contexts suppress forecasts',
    () {
      expect(fertilityAllowed({}), isFalse);
      expect(fertilityAllowed({'adult': true}), isFalse);
      expect(
        fertilityAllowed({'adult': true, 'context': 'Natural cycles'}),
        isTrue,
      );
      expect(
        regularForecastAllowed({'context': 'Hormonal contraception'}),
        isFalse,
      );
      expect(
        fertilityRange([], {'adult': true, 'context': 'Natural cycles'}, null),
        isNull,
      );
    },
  );
  test('safety boundary, missing-record wording and context suppression', () {
    final logs = [DailyLog(date: '2026-01-01', periodStart: true)];
    expect(healthPrompts(logs, {}, DateTime.utc(2026, 3, 31)), isEmpty);
    expect(
      healthPrompts(logs, {}, DateTime.utc(2026, 4, 1)).single.message,
      contains('missing'),
    );
    expect(
      healthPrompts(logs, {
        'context': 'Pregnancy / pause',
      }, DateTime.utc(2026, 4, 1)),
      isEmpty,
    );
    expect(
      healthPrompts(
        [DailyLog(date: '2026-04-01', pain: 8)],
        {},
        DateTime.utc(2026, 4, 1),
      ).single.id,
      startsWith('pain'),
    );
  });
  test('dismissal does not erase data or suppress worsening evidence', () {
    final log = DailyLog(date: '2026-04-01', pain: 8);
    final id = healthPrompts([log], {}, DateTime.utc(2026, 4, 1)).single.id;
    expect(
      healthPrompts(
        [log],
        {
          'dismissedAlerts': [id],
        },
        DateTime.utc(2026, 4, 1),
      ),
      isEmpty,
    );
    log.pain = 9;
    expect(
      healthPrompts(
        [log],
        {
          'dismissedAlerts': [id],
        },
        DateTime.utc(2026, 4, 1),
      ),
      isNotEmpty,
    );
  });
  test('condition summaries use observations, not diagnoses', () {
    expect(
      conditionSummary('PMDD', [
        DailyLog(date: '2026-01-01', tags: ['Sad']),
      ]),
      contains('do not diagnose'),
    );
  });
}
