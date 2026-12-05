// Cycle engine: turns daily records into periods, cycles and calendar-method
// estimates. Pure Dart with no I/O so every rule can be unit-tested.
//
// The written specification is docs/PREDICTION_METHOD.md. Keep the two in step.
//
// These are informational calendar estimates. They cannot confirm ovulation,
// are not contraception and are not a diagnosis.

import 'dart:math' as math;

import 'domain.dart';

/// Flow values that count as menstrual bleeding. Spotting does not.
const bleedingFlows = {'Light', 'Medium', 'Heavy'};

/// Default assumptions used until personal history exists.
const defaultCycleLength = 28;
const defaultLutealDays = 14;

/// Cycle lengths outside this range are kept in history but not used for
/// estimates, because they most often mean a missing or extra start record.
const minUsableCycle = 15;
const maxUsableCycle = 60;

/// How many recent usable cycles the estimate looks at.
const rollingWindow = 6;

/// A period with no recorded end is treated as ongoing for this many days
/// after it started. After that its end is inferred from logged bleeding.
const openPeriodDays = 10;

/// If recorded cycle lengths spread more than this, no date estimate is shown.
const withholdSpread = 20;

class Period {
  final DateTime start;

  /// Last day of bleeding. Null while the period is ongoing.
  final DateTime? end;

  /// True when the end was inferred rather than recorded by the user.
  final bool endInferred;
  const Period(this.start, this.end, {this.endInferred = false});
  bool get ongoing => end == null;

  /// False when the end was inferred but no bleeding after the first day was
  /// logged, so the real length is unknown.
  bool get lengthKnown => end != null && !(endInferred && end == start);
  int lengthOn(DateTime today) =>
      (end ?? day(today)).difference(start).inDays + 1;
  bool contains(DateTime d) {
    final x = day(d);
    return !x.isBefore(start) && (end == null || !x.isAfter(end!));
  }
}

enum CycleUse { used, excludedByUser, outOfRange, beforeContext }

class CycleRecord {
  final DateTime start;
  final int length;
  final CycleUse use;
  const CycleRecord(this.start, this.length, this.use);
  bool get used => use == CycleUse.used;
}

enum Basis {
  /// No completed cycle yet: estimate uses the 28-day default.
  typical,

  /// One or two usable cycles: personal but wide.
  early,

  /// Three or more usable cycles.
  personal,
}

enum Spread { consistent, varied, veryVaried, unknown }

class Estimate {
  /// Middle estimate for the next period start.
  final DateTime expected;
  final DateTime earliest, latest;

  /// Cycle length the estimate is based on (median of recent usable cycles).
  final int cycleLength;
  final Basis basis;
  final Spread spread;
  final int usedCycles;

  /// Shortest and longest recent usable cycle, null with no history.
  final int? shortest, longest;
  const Estimate({
    required this.expected,
    required this.earliest,
    required this.latest,
    required this.cycleLength,
    required this.basis,
    required this.spread,
    required this.usedCycles,
    this.shortest,
    this.longest,
  });

  /// Estimated ovulation: 14 days before the expected start (calendar
  /// assumption, not a measured luteal phase).
  DateTime get ovulation => expected.subtract(const Duration(days: defaultLutealDays));

  /// Fertile window: the five days before estimated ovulation and the day
  /// itself, widened by the uncertainty of the start estimate.
  DateTime get fertileStart =>
      earliest.subtract(const Duration(days: defaultLutealDays + 5));
  DateTime get fertileEnd =>
      latest.subtract(const Duration(days: defaultLutealDays));

  /// The same estimate shifted forward by [cycles] whole cycles.
  Estimate shifted(int cycles) {
    final d = Duration(days: cycleLength * cycles);
    return Estimate(
      expected: expected.add(d),
      earliest: earliest.add(d),
      latest: latest.add(d),
      cycleLength: cycleLength,
      basis: basis,
      spread: spread,
      usedCycles: usedCycles,
      shortest: shortest,
      longest: longest,
    );
  }
}

enum Status {
  /// Nothing logged yet.
  empty,

  /// A period is ongoing.
  onPeriod,

  /// Between periods, estimate available.
  between,

  /// Today is inside the estimated start range.
  dueNow,

  /// Past the latest estimated start with no new period recorded.
  late,

  /// History too varied, or predictions paused by the user's life situation.
  noEstimate,
}

class CycleState {
  final List<Period> periods;
  final List<CycleRecord> cycles;
  final Estimate? estimate;
  final Status status;

  /// Day of the current cycle (day 1 = first day of the latest period).
  final int? cycleDay;

  /// Days from today to the expected start (negative when late).
  final int? daysUntil;
  final int? daysLate;
  final bool paused;
  const CycleState({
    required this.periods,
    required this.cycles,
    required this.estimate,
    required this.status,
    this.cycleDay,
    this.daysUntil,
    this.daysLate,
    this.paused = false,
  });
  Period? get latest => periods.isEmpty ? null : periods.last;
  Period? get current => latest != null && latest!.ongoing ? latest : null;

  List<CycleRecord> get used => cycles.where((c) => c.used).toList();
  double? get averageCycle => used.isEmpty
      ? null
      : used.map((c) => c.length).reduce((a, b) => a + b) / used.length;

  /// Average length of periods whose end is known, excluding the ongoing one.
  double? get averagePeriod {
    final done = periods.where((p) => p.lengthKnown).toList();
    if (done.isEmpty) return null;
    return done.map((p) => p.end!.difference(p.start).inDays + 1).reduce((a, b) => a + b) /
        done.length;
  }
}

/// Builds periods from day records.
///
/// Rules (see docs/PREDICTION_METHOD.md §2):
/// * A period begins on a day marked `periodStart` (spotting never starts one).
/// * It ends on the first day marked `periodEnd` at or after the start and
///   before the next start.
/// * Without a recorded end: if it is the latest period and started fewer than
///   [openPeriodDays] days ago, it is ongoing. Otherwise the end is inferred as
///   the last bleeding day in a run with gaps of at most one day, or the start
///   day itself.
List<Period> periodsFrom(List<DailyLog> logs, DateTime today) {
  final byDate = {for (final l in logs) l.date: l};
  // Starts dated after today (a clock that was wrong, or travel across the
  // date line) are kept in storage but not treated as having happened yet.
  final starts = logs
      .where((l) => l.periodStart)
      .map((l) => civilDate(l.date))
      .where((d) => !d.isAfter(day(today)))
      .toList()
    ..sort();
  final result = <Period>[];
  for (var i = 0; i < starts.length; i++) {
    final start = starts[i];
    final next = i + 1 < starts.length ? starts[i + 1] : null;
    DateTime? end;
    // A recorded end before the next start.
    for (var d = start; next == null || d.isBefore(next); d = d.add(const Duration(days: 1))) {
      if (d.isAfter(day(today))) break;
      final l = byDate[dateKey(d)];
      if (l != null && l.periodEnd) {
        end = d;
        break;
      }
      if (d.difference(start).inDays > 45) break;
    }
    if (end != null) {
      result.add(Period(start, end));
      continue;
    }
    final age = day(today).difference(start).inDays;
    if (next == null && age < openPeriodDays) {
      result.add(Period(start, null));
      continue;
    }
    // Infer the end from consecutive bleeding.
    var last = start;
    var gap = 0;
    for (var d = start.add(const Duration(days: 1));
        (next == null || d.isBefore(next)) && !d.isAfter(day(today)) && d.difference(start).inDays <= 14;
        d = d.add(const Duration(days: 1))) {
      final l = byDate[dateKey(d)];
      if (l != null && bleedingFlows.contains(l.flow)) {
        last = d;
        gap = 0;
      } else if (++gap > 1) {
        break;
      }
    }
    result.add(Period(start, last, endInferred: true));
  }
  return result;
}

/// Cycle length = days from one period start to the next.
List<CycleRecord> cyclesOf(
  List<Period> periods,
  List<DailyLog> logs, {
  String? contextSince,
}) {
  final excluded = {for (final l in logs) if (l.excluded && l.periodStart) l.date};
  return [
    for (var i = 0; i + 1 < periods.length; i++)
      () {
        final start = periods[i].start;
        final length = periods[i + 1].start.difference(start).inDays;
        final key = dateKey(start);
        final use = contextSince != null && key.compareTo(contextSince) < 0
            ? CycleUse.beforeContext
            : excluded.contains(key)
            ? CycleUse.excludedByUser
            : length < minUsableCycle || length > maxUsableCycle
            ? CycleUse.outOfRange
            : CycleUse.used;
        return CycleRecord(start, length, use);
      }(),
  ];
}

int _median(List<int> values) {
  final s = [...values]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : ((s[m - 1] + s[m]) / 2).round();
}

/// Next-period estimate from the latest start and recent usable cycles.
///
/// * Length = median of the last [rollingWindow] usable cycles (28 if none).
/// * Range half-width: 5 days with no history; at least 4 with one or two
///   cycles; otherwise half the spread between the shortest and longest recent
///   cycle, clamped to 2–10 days.
/// * Returns null when 3+ cycles spread more than [withholdSpread] days.
Estimate? estimateNext(DateTime lastStart, List<CycleRecord> cycles) {
  final recent = cycles.where((c) => c.used).toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  final window = recent.take(rollingWindow).map((c) => c.length).toList();
  final n = window.length;
  final length = n == 0 ? defaultCycleLength : _median(window);
  final shortest = n == 0 ? null : window.reduce(math.min);
  final longest = n == 0 ? null : window.reduce(math.max);
  final spreadDays = n == 0 ? 0 : longest! - shortest!;
  if (n >= 3 && spreadDays > withholdSpread) return null;
  int half;
  if (n == 0) {
    half = 5;
  } else {
    half = ((spreadDays + 1) ~/ 2).clamp(2, 10);
    if (n < 3) half = math.max(half, 4);
  }
  final expected = day(lastStart).add(Duration(days: length));
  return Estimate(
    expected: expected,
    earliest: expected.subtract(Duration(days: half)),
    latest: expected.add(Duration(days: half)),
    cycleLength: length,
    basis: n == 0 ? Basis.typical : n < 3 ? Basis.early : Basis.personal,
    spread: n < 3
        ? Spread.unknown
        : spreadDays <= 7
        ? Spread.consistent
        : spreadDays <= 14
        ? Spread.varied
        : Spread.veryVaried,
    usedCycles: n,
    shortest: shortest,
    longest: longest,
  );
}

/// Whole-app view of the cycle on [today].
CycleState cycleState(
  List<DailyLog> logs,
  DateTime today, {
  String? contextSince,
  bool paused = false,
}) {
  final t = day(today);
  final periods = periodsFrom(logs, t);
  final cycles = cyclesOf(periods, logs, contextSince: contextSince);
  if (periods.isEmpty) {
    return CycleState(periods: periods, cycles: cycles, estimate: null, status: Status.empty, paused: paused);
  }
  final latest = periods.last;
  final cycleDay = t.difference(latest.start).inDays + 1;
  final estimate = paused ? null : estimateNext(latest.start, cycles);
  if (latest.ongoing) {
    return CycleState(
      periods: periods,
      cycles: cycles,
      estimate: estimate,
      status: Status.onPeriod,
      cycleDay: cycleDay,
      paused: paused,
    );
  }
  if (estimate == null) {
    return CycleState(
      periods: periods,
      cycles: cycles,
      estimate: null,
      status: Status.noEstimate,
      cycleDay: cycleDay,
      paused: paused,
    );
  }
  final until = estimate.expected.difference(t).inDays;
  final Status status;
  int? late;
  if (t.isAfter(estimate.latest)) {
    status = Status.late;
    late = t.difference(estimate.latest).inDays;
  } else if (!t.isBefore(estimate.earliest)) {
    status = Status.dueNow;
  } else {
    status = Status.between;
  }
  return CycleState(
    periods: periods,
    cycles: cycles,
    estimate: estimate,
    status: status,
    cycleDay: cycleDay,
    daysUntil: until,
    daysLate: late,
    paused: paused,
  );
}

enum DayKind { period, spotting, predicted, fertile, ovulation, none }

/// What the calendar shows for one date. Recorded data always wins over
/// estimates, and estimates are only drawn from today forward.
class DayInfo {
  final DayKind kind;
  final String? flow;
  final bool logged;
  const DayInfo(this.kind, {this.flow, this.logged = false});
}

class CalendarModel {
  final CycleState state;
  final Map<String, DailyLog> byDate;
  final bool showFertility;
  final DateTime today;

  /// The current estimate plus the following two cycles.
  final List<Estimate> projections;
  CalendarModel(
    this.state,
    List<DailyLog> logs,
    this.today, {
    this.showFertility = true,
  }) : byDate = {for (final l in logs) l.date: l},
       projections = state.estimate == null || state.status == Status.late
           ? const []
           : [for (var i = 0; i < 3; i++) state.estimate!.shifted(i)];

  DayInfo info(DateTime date) {
    final d = day(date);
    final key = dateKey(d);
    final log = byDate[key];
    final logged = log != null;
    for (final p in state.periods) {
      if (p.contains(d) && !d.isAfter(day(today))) {
        return DayInfo(DayKind.period, flow: log?.flow, logged: logged);
      }
    }
    if (log != null && log.flow == 'Spotting') {
      return DayInfo(DayKind.spotting, flow: log.flow, logged: true);
    }
    if (d.isBefore(day(today)) || state.current != null && d == day(today)) {
      return DayInfo(DayKind.none, logged: logged);
    }
    for (final e in projections) {
      // The band is the range in which the next period could start.
      if (!d.isBefore(e.earliest) && !d.isAfter(e.latest)) {
        return DayInfo(DayKind.predicted, logged: logged);
      }
      if (showFertility) {
        if (d == e.ovulation) return DayInfo(DayKind.ovulation, logged: logged);
        if (!d.isBefore(e.fertileStart) && !d.isAfter(e.fertileEnd)) {
          return DayInfo(DayKind.fertile, logged: logged);
        }
      }
    }
    return DayInfo(DayKind.none, logged: logged);
  }
}
