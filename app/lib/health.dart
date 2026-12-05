import 'dart:math' as math;

import 'domain.dart';

const tagGroups = <String, List<String>>{
  'Mood': [
    'Calm',
    'Happy',
    'Hopeful',
    'Confident',
    'Sociable',
    'Focused',
    'Sensitive',
    'Irritable',
    'Anxious',
    'Sad',
    'Tearful',
    'Overwhelmed',
    'Restless',
    'Mood swings',
    'Lonely',
    'Emotionally steady',
  ],
  'Energy': [
    'Energetic',
    'Steady energy',
    'Tired',
    'Exhausted',
    'Sleepy',
    'Motivated',
    'Unmotivated',
    'Brain fog',
    'Lightheaded',
    'Weak',
    'Productive',
    'Low stamina',
    'Wired',
    'Need a break',
    'Exercise felt easy',
    'Exercise felt hard',
  ],
  'Sleep': [
    'Restful sleep',
    'Poor sleep',
    'Trouble falling asleep',
    'Woke often',
    'Early waking',
    'Overslept',
    'Short sleep',
    'Long sleep',
    'Vivid dreams',
    'Night sweats',
    'Hot at night',
    'Snoring',
    'Nap',
    'Consistent bedtime',
    'Unrefreshed',
    'Restless legs',
  ],
  'Appetite': [
    'Usual appetite',
    'More hungry',
    'Less hungry',
    'Sweet cravings',
    'Salty cravings',
    'Carb cravings',
    'Thirsty',
    'Food aversion',
    'Early fullness',
    'Nausea after food',
    'Comfort eating',
    'Skipped meal',
    'Regular meals',
    'Caffeine',
    'Alcohol',
    'Food sensitivity',
  ],
  'Skin': [
    'Clear skin',
    'Acne',
    'Oily skin',
    'Dry skin',
    'Sensitive skin',
    'Itchy skin',
    'Rash',
    'Flushing',
    'Puffy face',
    'Hair shedding',
    'Scalp changes',
    'Body acne',
    'Facial hair change',
    'Brittle nails',
    'Chapped lips',
    'Sweating',
  ],
  'Digestion': [
    'Bloated',
    'Constipation',
    'Loose stool',
    'Diarrhea',
    'Gas',
    'Nausea',
    'Vomiting',
    'Heartburn',
    'Abdominal cramps',
    'Bowel pain',
    'Pain passing stool',
    'Urgency',
    'Appetite discomfort',
    'Stomach settled',
    'Pelvic pressure',
    'Rectal discomfort',
  ],
  'Libido & comfort': [
    'Usual desire',
    'Higher desire',
    'Lower desire',
    'No desire',
    'Vaginal dryness',
    'Comfortable intimacy',
    'Pain with intimacy',
    'Pelvic soreness',
    'Breast tenderness',
    'Nipple tenderness',
    'Discharge change',
    'Vulval irritation',
    'Urinary urgency',
    'Pain urinating',
    'Comfortable body',
    'Need personal space',
  ],
  'Other': [
    'Headache',
    'Migraine',
    'Backache',
    'Joint pain',
    'Muscle aches',
    'Hot flashes',
    'Chills',
    'Cramps',
    'Flooding',
    'Daily activities affected',
    'Bleeding between periods',
    'Faintness',
    'Breathlessness',
    'Palpitations',
    'Illness',
    'Disturbed temperature reading',
  ],
};
const favorites = [
  'Calm',
  'Tired',
  'Cramps',
  'Bloated',
  'Headache',
  'Breast tenderness',
];

double? temperatureC(DailyLog log) {
  final value = log.measures['temperature'];
  if (value is! num) return null;
  return log.measures['temperatureUnit'] == '°F'
      ? (value.toDouble() - 32) * 5 / 9
      : value.toDouble();
}

/// Retrospective engineering heuristic. Not confirmed ovulation or contraception.
List<DateTime> temperatureShifts(List<DailyLog> input, {double margin = .2}) {
  final logs = [...input]..sort((a, b) => a.date.compareTo(b.date));
  final result = <DateTime>[];
  for (var i = 8; i < logs.length; i++) {
    final window = logs.sublist(i - 8, i + 1);
    if (window.any(
      (l) =>
          temperatureC(l) == null || l.measures['temperatureDisturbed'] == true,
    )) {
      continue;
    }
    if (civilDate(window.last.date)
            .difference(civilDate(window.first.date))
            .inDays !=
        8) {
      continue;
    }
    final baseline = window
        .take(6)
        .map((l) => temperatureC(l)!)
        .reduce(math.max);
    if (window
        .skip(6)
        .every((l) => temperatureC(l)! >= baseline + margin - 1e-9)) {
      final date = civilDate(window[6].date);
      if (result.isEmpty || date.difference(result.last).inDays > 5) {
        result.add(date);
      }
    }
  }
  return result;
}

class LutealEstimate {
  final int low, high, count;
  const LutealEstimate(this.low, this.high, this.count);
}

LutealEstimate? lutealEstimate(List<DailyLog> logs) {
  final starts =
      logs.where((l) => l.periodStart).map((l) => civilDate(l.date)).toList()
        ..sort((a, b) => a.compareTo(b));
  final shifts = temperatureShifts(logs);
  final lows = <int>[], highs = <int>[];
  for (var i = 0; i + 1 < starts.length; i++) {
    if (logs.any((l) => l.date == dateKey(starts[i]) && l.excluded)) continue;
    final found = shifts
        .where((s) => s.isAfter(starts[i]) && s.isBefore(starts[i + 1]))
        .toList();
    if (found.length != 1) continue;
    final low = starts[i + 1].difference(found.single).inDays;
    if (low < 5 || low > 25) continue;
    lows.add(low);
    highs.add(low + 2);
  }
  if (lows.length < 3) return null;
  return LutealEstimate(
    lows.reduce(math.min),
    highs.reduce(math.max),
    lows.length,
  );
}

class DayPattern {
  final String label;
  final int days;
  final double? energy, mood, sleep;
  const DayPattern(this.label, this.days, this.energy, this.mood, this.sleep);
}

List<DayPattern> phasePatterns(List<DailyLog> logs) {
  final cycles = cyclesFrom(logs).where((c) => !c.excluded).toList();
  final shifts = temperatureShifts(logs);
  final groups = List.generate(4, (_) => <DailyLog>[]);
  var count = 0;
  for (final c in cycles) {
    final end = c.start.add(Duration(days: c.length));
    final matches = shifts
        .where((d) => d.isAfter(c.start) && d.isBefore(end))
        .toList();
    if (matches.length != 1) continue;
    count++;
    for (final l in logs) {
      final d = civilDate(l.date);
      if (d.isBefore(c.start) || !d.isBefore(end)) continue;
      final index = ['Light', 'Medium', 'Heavy'].contains(l.flow)
          ? 0
          : d.isBefore(matches.single.subtract(const Duration(days: 2)))
          ? 1
          : !d.isAfter(matches.single)
          ? 2
          : 3;
      groups[index].add(l);
    }
  }
  if (count < 3) return [];
  double? mean(List<DailyLog> g, String key) {
    final values = g.map((l) => l.measures[key]).whereType<num>().toList();
    if (values.length < 5) return null;
    return values.fold<double>(0, (a, b) => a + b) / values.length;
  }

  return [
    for (var i = 0; i < 4; i++)
      DayPattern(
        [
          'Bleeding logged',
          'Estimated follicular',
          'Estimated ovulatory',
          'Estimated luteal',
        ][i],
        groups[i].length,
        mean(groups[i], 'energy'),
        mean(groups[i], 'mood'),
        mean(groups[i], 'sleepHours'),
      ),
  ];
}

List<DayPattern> dayPatterns(List<DailyLog> logs) {
  final cycles = cyclesFrom(logs).where((c) => !c.excluded).toList();
  if (cycles.length < 3) return [];
  final groups = List.generate(4, (_) => <DailyLog>[]);
  for (final l in logs) {
    final d = civilDate(l.date);
    for (final c in cycles) {
      final offset = d.difference(c.start).inDays;
      if (offset >= 0 && offset < c.length) {
        groups[math.min(3, offset ~/ 7)].add(l);
        break;
      }
    }
  }
  double? average(List<DailyLog> g, String key) {
    final values = g.map((l) => l.measures[key]).whereType<num>().toList();
    return values.length < 5
        ? null
        : values.fold<double>(0, (a, b) => a + b) / values.length;
  }

  return [
    for (var i = 0; i < 4; i++)
      DayPattern(
        ['Days 1–7', 'Days 8–14', 'Days 15–21', 'Days 22+'][i],
        groups[i].length,
        average(groups[i], 'energy'),
        average(groups[i], 'mood'),
        average(groups[i], 'sleepHours'),
      ),
  ];
}

List<String> symptomPatterns(List<DailyLog> logs) {
  final cycles = cyclesFrom(logs).where((c) => !c.excluded).toList();
  if (cycles.length < 3) return [];
  final early = <DailyLog>[], late = <DailyLog>[];
  for (final l in logs) {
    final d = civilDate(l.date);
    for (final c in cycles) {
      final offset = d.difference(c.start).inDays;
      if (offset >= 0 && offset < c.length) {
        if (offset < 7) {
          early.add(l);
        } else if (offset >= c.length - 7) {
          late.add(l);
        }
        break;
      }
    }
  }
  if (early.length < 5 || late.length < 5) return [];
  final tags = logs.expand((l) => l.tags).toSet();
  final results = <String>[];
  for (final tag in tags) {
    final a = early.where((l) => l.tags.contains(tag)).length,
        b = late.where((l) => l.tags.contains(tag)).length;
    // Only describe sufficiently repeated observations. No significance claim.
    if (b >= 3 && b / late.length - a / early.length >= .25) {
      results.add(
        '$tag: logged on $b of ${late.length} late-cycle days, versus $a of ${early.length} early-cycle days.',
      );
    }
  }
  return results.take(4).toList();
}
