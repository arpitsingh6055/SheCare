import 'dart:math' as math;

DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
DateTime civilDate(String value) => day(DateTime.parse(value));
String dateKey(DateTime d) => day(d).toIso8601String().substring(0, 10);

class Cycle {
  final DateTime start;
  final int length;
  final bool excluded;
  const Cycle(this.start, this.length, {this.excluded = false});
}

class Forecast {
  final DateTime earliest, latest;
  final double mean, deviation;
  final int count;
  final String confidence;
  const Forecast(
    this.earliest,
    this.latest,
    this.mean,
    this.deviation,
    this.count,
    this.confidence,
  );
  bool stale(DateTime today) => day(today).isAfter(latest);
}

/// Engineering heuristic, not a probability interval or medical conclusion.
Forecast? predict(List<Cycle> history, DateTime lastStart) {
  final cycles = history.where((c) => !c.excluded && c.length > 0).toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  final selected = cycles.take(12).toList();
  if (selected.isEmpty) return null;
  double weights = 0, sum = 0;
  for (var i = 0; i < selected.length; i++) {
    final w = math.pow(.85, i).toDouble();
    weights += w;
    sum += selected[i].length * w;
  }
  final mean = sum / weights;
  double variance = 0;
  for (var i = 0; i < selected.length; i++) {
    variance += math.pow(.85, i) * math.pow(selected[i].length - mean, 2);
  }
  final sd = math.sqrt(variance / weights);
  final width = math.max(selected.length < 3 ? 7.0 : 3.0, 1.5 * sd);
  if (width * 2 > 35) return null;
  final confidence = selected.length < 3 || sd > 7
      ? 'Low'
      : selected.length >= 6 && sd <= 3
      ? 'Higher'
      : 'Moderate';
  return Forecast(
    day(lastStart)
        .add(Duration(days: math.max(1, (mean - width + 1e-9).floor()))),
    day(lastStart).add(Duration(days: (mean + width - 1e-9).ceil())),
    mean,
    sd,
    selected.length,
    confidence,
  );
}

class DailyLog {
  final String date;
  String flow, clots, notes;
  int pain;
  bool periodStart, periodEnd, excluded;
  List<String> tags;
  Map<String, dynamic> measures;
  DailyLog({
    required this.date,
    this.flow = 'None',
    this.clots = 'None',
    this.notes = '',
    this.pain = 0,
    this.periodStart = false,
    this.periodEnd = false,
    this.excluded = false,
    List<String>? tags,
    Map<String, dynamic>? measures,
  }) : tags = tags ?? [],
       measures = measures ?? {};
  Map<String, dynamic> toJson() => {
    'date': date,
    'flow': flow,
    'clots': clots,
    'notes': notes,
    'pain': pain,
    'periodStart': periodStart,
    'periodEnd': periodEnd,
    'excluded': excluded,
    'tags': tags,
    'measures': measures,
  };
  factory DailyLog.fromJson(Map<String, dynamic> j) => DailyLog(
    date: j['date'] as String,
    flow: j['flow'] as String? ?? 'None',
    clots: j['clots'] as String? ?? 'None',
    notes: j['notes'] as String? ?? '',
    pain: (j['pain'] as num?)?.toInt() ?? 0,
    periodStart: j['periodStart'] == true,
    periodEnd: j['periodEnd'] == true,
    excluded: j['excluded'] == true,
    tags: List<String>.from(j['tags'] as List? ?? []),
    measures: Map<String, dynamic>.from(j['measures'] as Map? ?? {}),
  );
}

List<Cycle> cyclesFrom(List<DailyLog> logs, {String? contextSince}) {
  final starts =
      logs
          .where(
            (l) =>
                l.periodStart &&
                (contextSince == null || l.date.compareTo(contextSince) >= 0),
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  return [
    for (var i = 0; i + 1 < starts.length; i++)
      Cycle(
        DateTime.parse(starts[i].date),
        day(DateTime.parse(starts[i + 1].date))
            .difference(day(DateTime.parse(starts[i].date)))
            .inDays,
        excluded: starts[i].excluded,
      ),
  ];
}
