import 'package:flutter_test/flutter_test.dart';
import 'package:avela/domain.dart';
import 'package:avela/modes.dart';

void main() {
  test('fertility estimates default on, can be hidden, follow forecast pause', () {
    expect(fertilityAllowed({}), isTrue);
    expect(fertilityAllowed({'fertility': false}), isFalse);
    expect(fertilityAllowed({'context': 'Hormonal contraception'}), isFalse);
    expect(regularForecastAllowed({'context': 'Hormonal contraception'}), isFalse);
    expect(regularForecastAllowed({'context': 'Natural cycles'}), isTrue);
  });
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
  test('one or two heavy days do not prompt; flooding or three heavy days do', () {
    final now = DateTime.utc(2026, 5, 10);
    DailyLog heavy(int d) => DailyLog(date: '2026-05-${d.toString().padLeft(2, '0')}', flow: 'Heavy');
    bool prompted(List<DailyLog> logs) => healthPrompts(logs, {}, now).any((p) => p.id.startsWith('heavy'));
    expect(prompted([heavy(9), heavy(10)]), isFalse);
    expect(prompted([heavy(8), heavy(9), heavy(10)]), isTrue);
    expect(healthPrompts([heavy(8), heavy(9), heavy(10)], {}, now).where((p) => p.id.startsWith('heavy')).length, 1);
    expect(prompted([DailyLog(date: '2026-05-10', flow: 'Medium', tags: ['Flooding'])]), isTrue);
  });
}
