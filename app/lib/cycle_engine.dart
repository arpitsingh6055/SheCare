// Cycle engine: turns daily records into periods, cycles and calendar-method
// estimates. Pure Dart with no I/O so every rule can be unit-tested.
//
// The written specification is docs/PREDICTION_METHOD.md. Keep the two in step.
//
// These are informational calendar estimates. They cannot confirm ovulation,
// are not contraception and are not a diagnosis.

import 'dart:math' as math;

import 'domain.dart';
export 'domain.dart' show lhTestKey, lhResult, setLhResult, normalizeLhValue, periodEndEstimatedKey, isEndEstimated, setPeriodEnd;

/// Flow values that count as menstrual bleeding. Spotting does not.
const bleedingFlows = {'Light', 'Medium', 'Heavy'};

/// Default assumptions used until personal history exists.
///
/// The constants below were fitted and checked on real cycle data: 1,649
/// cycles from 159 women in the Marquette University study (Fehring, 2012).
/// The analysis, and every number quoted in these comments, is reproduced by
/// tools/prediction_research/evaluate.py. See docs/PREDICTION_METHOD.md.
///
/// Typical length of a first cycle. In the data the median is 29 days (mean
/// 29.3, the same as 612,613 app-recorded cycles in Bull et al. 2019); only
/// 14% of cycles are exactly 28 days.
const defaultCycleLength = 29;

/// Days from estimated ovulation to the next period. The median measured
/// value in the data (LH monitor) is 14.
const defaultLutealDays = 14;

/// With one or two cycles, the personal median is pulled toward this
/// population mean, which counts as [priorWeight] of a cycle. This cut the
/// error of those early estimates from 2.55 to 2.37 days without hurting
/// people with consistently short cycles. From three cycles on it isn't used.
const populationMeanCycle = 29.3;
const priorWeight = 0.5;

/// Range half-widths, in days, calibrated so that about 80% of next periods
/// start inside the range shown (81% in cross-validation by woman):
/// no cycles yet: ±5. One cycle: ±4. Two or more:
/// round(base + [spreadSlope] × spread), kept between 2 and 10, where spread
/// is the longest minus the shortest recent cycle.
const noHistoryHalfWidth = 5;
const oneCycleHalfWidth = 4;
const spreadSlope = 0.2;
const minHalfWidth = 2;
const maxHalfWidth = 10;

/// The base of the half-width shrinks as history grows, because a spread
/// measured on few cycles underestimates how much cycles really vary.
double halfWidthBase(int cycles) => cycles == 2
    ? 2.5
    : cycles < 6
    ? 2.0
    : 1.5;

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

  /// True when the end came from the user's "usually lasts N days" answer
  /// rather than a remembered date (see [periodEndEstimatedKey]).
  final bool endFromUsual;
  const Period(this.start, this.end, {this.endInferred = false, this.endFromUsual = false});
  bool get ongoing => end == null;

  /// False when the end was inferred but no bleeding after the first day was
  /// logged, or when it was filled in from a usual length, so the real length
  /// is unknown.
  bool get lengthKnown => end != null && !endFromUsual && !(endInferred && end == start);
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
  /// No completed cycle yet: estimate uses the [defaultCycleLength] default.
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

  /// Cycle length the estimate uses. From 3 cycles on it is the median of
  /// recent usable cycles; with 1–2 it is pulled toward [populationMeanCycle].
  final int cycleLength;

  /// Median of the recent usable cycles, null with no history.
  final int? recentMedian;
  final Basis basis;
  final Spread spread;
  final int usedCycles;

  /// Shortest and longest recent usable cycle, null with no history.
  final int? shortest, longest;

  /// Days from ovulation to the next period. [defaultLutealDays] unless the
  /// user's own ovulation tests give a personal value (see [personalLuteal]).
  final int lutealDays;

  /// How many cycles with a positive ovulation test [lutealDays] comes from.
  /// 0 means the 14-day default.
  final int lutealCycles;

  /// First positive ovulation (LH) test logged in the current cycle, if any.
  final DateTime? lhPositive;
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
    this.recentMedian,
    this.lutealDays = defaultLutealDays,
    this.lutealCycles = 0,
    this.lhPositive,
  });

  /// Estimated ovulation. After a positive LH test this cycle: the day after
  /// it, because ovulation usually follows the LH surge within about a day
  /// and a half. Otherwise [lutealDays] before the expected start.
  DateTime get ovulation => lhPositive != null
      ? lhPositive!.add(const Duration(days: 1))
      : expected.subtract(Duration(days: lutealDays));

  /// Fertile window: the five days before estimated ovulation and the day
  /// itself. Without a positive test this cycle it is widened by the
  /// uncertainty of the start estimate.
  DateTime get fertileStart => lhPositive != null
      ? ovulation.subtract(const Duration(days: 5))
      : earliest.subtract(Duration(days: lutealDays + 5));
  DateTime get fertileEnd => lhPositive != null ? ovulation : latest.subtract(Duration(days: lutealDays));

  /// Extreme predicted cycle lengths (<20d or >60d) suppress calendar
  /// ovulation and fertile-window estimates because follicular/luteal math
  /// breaks down (Gate 2). Next-period dates remain unaffected.
  bool get fertilitySuppressed => cycleLength < 20 || cycleLength > maxUsableCycle;

  /// The same estimate shifted forward by [cycles] whole cycles. A positive
  /// test belongs to this cycle only, so later cycles don't carry it.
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
      recentMedian: recentMedian,
      lutealDays: lutealDays,
      lutealCycles: lutealCycles,
      lhPositive: cycles == 0 ? lhPositive : null,
    );
  }

  Estimate _withOvulation(int luteal, int cycles, DateTime? lh) => Estimate(
    expected: expected,
    earliest: earliest,
    latest: latest,
    cycleLength: cycleLength,
    basis: basis,
    spread: spread,
    usedCycles: usedCycles,
    shortest: shortest,
    longest: longest,
    recentMedian: recentMedian,
    lutealDays: luteal,
    lutealCycles: cycles,
    lhPositive: lh,
  );
}

/// A positive test in the first days of a cycle is ignored: it is almost
/// always a test misread during the period, or one logged on the wrong day.
const lhEarliestCycleDay = 6;

/// Personal luteal phases outside this range are ignored as implausible
/// (most often a missed period log or a misread test).
const minLuteal = 7;
const maxLuteal = 19;

/// Cycles with a positive test needed before the personal luteal phase
/// replaces the 14-day default.
const minLutealCycles = 2;

class PersonalLuteal {
  final int days, cycles;
  const PersonalLuteal(this.days, this.cycles);
}

DateTime? _firstPositive(Map<String, DailyLog> byDate, DateTime from, DateTime untilExclusive) {
  for (var d = from; d.isBefore(untilExclusive); d = d.add(const Duration(days: 1))) {
    final log = byDate[dateKey(d)];
    if (log != null && lhResult(log) == 'positive') return d;
  }
  return null;
}

/// Median days from estimated ovulation (the day after the first positive LH
/// test) to the next period, over the last [rollingWindow] used cycles that
/// have a positive test. Needs [minLutealCycles] such cycles.
PersonalLuteal? personalLuteal(List<Period> periods, List<CycleRecord> cycles, List<DailyLog> logs) {
  final byDate = {for (final l in logs) l.date: l};
  final values = <int>[];
  for (var i = cycles.length - 1; i >= 0 && values.length < rollingWindow; i--) {
    if (!cycles[i].used || i + 1 >= periods.length) continue;
    final start = periods[i].start, next = periods[i + 1].start;
    final lh = _firstPositive(byDate, start.add(const Duration(days: lhEarliestCycleDay - 1)), next);
    if (lh == null) continue;
    final luteal = next.difference(lh).inDays - 1;
    if (luteal < minLuteal || luteal > maxLuteal) continue;
    values.add(luteal);
  }
  if (values.length < minLutealCycles) return null;
  return PersonalLuteal(_median(values), values.length);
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
      final usual = isEndEstimated(byDate[dateKey(end)]!);
      result.add(Period(start, end, endInferred: usual, endFromUsual: usual));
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
/// * Length: [defaultCycleLength] with no history. With 1–2 cycles, the median
///   pulled toward [populationMeanCycle]. From 3 cycles, the median of the
///   last [rollingWindow] usable cycles. The median is kept over the mean
///   because a missed period log (two cycles merged into one) moves it far
///   less: with 10% missed logs the mean's error rose to 3.39 days and the
///   median's to 2.63.
/// * Range half-width: see [noHistoryHalfWidth] and [halfWidthBase].
/// * Returns null when 3+ cycles spread more than [withholdSpread] days.
Estimate? estimateNext(DateTime lastStart, List<CycleRecord> cycles) {
  final recent = cycles.where((c) => c.used).toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  final window = recent.take(rollingWindow).map((c) => c.length).toList();
  final n = window.length;
  final median = n == 0 ? null : _median(window);
  final int length;
  if (median == null) {
    length = defaultCycleLength;
  } else if (n < 3) {
    length = ((n * median + priorWeight * populationMeanCycle) / (n + priorWeight)).round();
  } else {
    length = median;
  }
  final shortest = n == 0 ? null : window.reduce(math.min);
  final longest = n == 0 ? null : window.reduce(math.max);
  final spreadDays = n == 0 ? 0 : longest! - shortest!;
  if (n >= 3 && spreadDays > withholdSpread) return null;
  final int half;
  if (n == 0) {
    half = noHistoryHalfWidth;
  } else if (n == 1) {
    half = oneCycleHalfWidth;
  } else {
    half = (halfWidthBase(n) + spreadSlope * spreadDays).round().clamp(minHalfWidth, maxHalfWidth);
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
    recentMedian: median,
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
  var estimate = paused ? null : estimateNext(latest.start, cycles);
  if (estimate != null) {
    // Ovulation tests refine ovulation and the fertile window only. The
    // next-period date stays the calendar estimate validated in section 4.1.
    final luteal = personalLuteal(periods, cycles, logs);
    final lh = latest.ongoing
        ? null
        : _firstPositive(
            {for (final l in logs) l.date: l},
            latest.start.add(const Duration(days: lhEarliestCycleDay - 1)),
            t.add(const Duration(days: 1)),
          );
    if (luteal != null || lh != null) {
      estimate = estimate._withOvulation(luteal?.days ?? defaultLutealDays, luteal?.cycles ?? 0, lh);
    }
  }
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
      if (showFertility && !e.fertilitySuppressed) {
        if (d == e.ovulation) return DayInfo(DayKind.ovulation, logged: logged);
        if (!d.isBefore(e.fertileStart) && !d.isAfter(e.fertileEnd)) {
          return DayInfo(DayKind.fertile, logged: logged);
        }
      }
    }
    return DayInfo(DayKind.none, logged: logged);
  }
}
