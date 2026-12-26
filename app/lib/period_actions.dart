// Period editing rules, as pure functions over day records. Each returns the
// records to write (and the dates to delete when a record becomes empty), so
// the UI can save them in one go and offer undo with the previous copies.

import 'cycle_engine.dart';
import 'domain.dart';

class Change {
  final List<DailyLog> save;
  final List<String> delete;

  /// What happened, in words, when it isn't what the user's action implies
  /// (for example a start that moved an existing period instead of adding one).
  final String? summary;
  const Change(this.save, [this.delete = const [], this.summary]);
}

/// How far a start may sit before an existing period and still be read as
/// "that period really started earlier". Periods rarely last longer than a
/// week, so a start within a week of the next one is the same bleed.
const sameBleedDays = 7;

/// The period a new start on [date] would really belong to: the next
/// period, when it begins within [sameBleedDays] days after [date]. Adding a
/// separate period there would make a cycle only a few days long, which is
/// almost always a misremembered start date, not a new cycle.
Period? periodStartingSoonAfter(List<DailyLog> logs, DateTime date, DateTime today) {
  final d = day(date);
  for (final p in periodsFrom(logs, today)) {
    if (!p.start.isAfter(d)) continue;
    return p.start.difference(d).inDays <= sameBleedDays ? p : null;
  }
  return null;
}

class PeriodError implements Exception {
  final String message;
  const PeriodError(this.message);
  @override
  String toString() => message;
}

DailyLog _copy(Map<String, DailyLog> byDate, DateTime d) {
  final found = byDate[dateKey(d)];
  return found == null ? DailyLog(date: dateKey(d)) : DailyLog.fromJson(found.toJson());
}

bool _empty(DailyLog l) => isEmptyDailyLog(l);

String _fmt(DateTime d) =>
    '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.day}';

/// Records a period starting on [date] with [flow] (Light, Medium or Heavy).
Change startPeriod(List<DailyLog> logs, DateTime date, String flow, DateTime today) {
  final d = day(date);
  if (d.isAfter(day(today))) throw const PeriodError('A period can\'t start in the future.');
  if (!bleedingFlows.contains(flow)) throw const PeriodError('Choose light, medium or heavy flow.');
  final periods = periodsFrom(logs, today);
  for (final p in periods) {
    if (p.start == d) throw PeriodError('A period already starts on ${_fmt(d)}.');
    if (p.contains(d)) {
      throw PeriodError(p.ongoing
          ? 'Your current period started ${_fmt(p.start)}. End it first, or change its start date.'
          : '${_fmt(d)} is already part of the period from ${_fmt(p.start)} to ${_fmt(p.end!)}.');
    }
  }
  // The user is correcting when the next period started, not adding a cycle.
  final later = periodStartingSoonAfter(logs, d, today);
  if (later != null) {
    final moved = editPeriod(logs, later, d, later.end, today);
    final save = [
      for (final l in moved.save)
        l.date == dateKey(d) ? (DailyLog.fromJson(l.toJson())..flow = flow) : l,
    ];
    return Change(save, moved.delete, 'Period start moved from ${_fmt(later.start)} to ${_fmt(d)}');
  }
  final next = periods.where((p) => p.start.isAfter(d)).firstOrNull;
  if (next != null && next.start.difference(d).inDays < minUsableCycle) {
    final gap = next.start.difference(d).inDays;
    throw PeriodError("That's only $gap days before the period that started ${_fmt(next.start)}. "
        "If that period's date is wrong, edit it from the calendar instead.");
  }
  // An ongoing period that started before d: the user probably forgot to
  // end it. Close it the day before so the new one can begin.
  final byDate = {for (final l in logs) l.date: l};
  final save = <DailyLog>[];
  final ongoing = periods.where((p) => p.ongoing && p.start.isBefore(d)).toList();
  if (ongoing.isNotEmpty) {
    final endDay = d.subtract(const Duration(days: 1));
    final end = _copy(byDate, endDay);
    setPeriodEnd(end, true);
    save.add(end);
  }
  final log = _copy(byDate, d)
    ..periodStart = true
    ..flow = flow;
  save.add(log);
  return Change(save);
}

/// Ends the ongoing period on [date].
Change endPeriod(List<DailyLog> logs, DateTime date, DateTime today) {
  final d = day(date);
  final current = periodsFrom(logs, today).where((p) => p.ongoing).toList();
  if (current.isEmpty) throw const PeriodError('There is no period in progress.');
  final p = current.single;
  if (d.isBefore(p.start)) throw PeriodError('The end can\'t be before the start (${_fmt(p.start)}).');
  if (d.isAfter(day(today))) throw const PeriodError('The end can\'t be in the future.');
  final byDate = {for (final l in logs) l.date: l};
  return Change([_copy(byDate, d)..let((l) => setPeriodEnd(l, true))]);
}

/// Moves a period's start and/or end. [newEnd] null keeps it ongoing (only
/// allowed for the latest period).
Change editPeriod(List<DailyLog> logs, Period period, DateTime newStart, DateTime? newEnd, DateTime today) {
  final s = day(newStart);
  final e = newEnd == null ? null : day(newEnd);
  if (s.isAfter(day(today)) || (e != null && e.isAfter(day(today)))) {
    throw const PeriodError('Dates can\'t be in the future.');
  }
  if (e != null && e.isBefore(s)) throw const PeriodError('The end can\'t be before the start.');
  if (e != null && e.difference(s).inDays > 20) {
    throw const PeriodError('That would make a period longer than 3 weeks. Check the dates.');
  }
  final last = e ?? day(today);
  final all = periodsFrom(logs, today).where((p) => p.start != period.start).toList();
  // A period lying wholly inside the new dates is the same bleed recorded
  // twice (for example a start logged again a few days earlier): fold it in.
  // Its daily records stay; only its start and end markers go.
  // Only when the result is still a plausible single period (3 weeks at most).
  final absorbed = last.difference(s).inDays > 20
      ? <Period>[]
      : all.where((o) => !o.start.isBefore(s) && !(o.end ?? day(today)).isAfter(last)).toList();
  final others = all.where((o) => !absorbed.contains(o)).toList();
  for (final o in others) {
    final oEnd = o.end ?? day(today);
    final overlaps = !last.isBefore(o.start) && !s.isAfter(oEnd);
    if (overlaps) throw PeriodError('Those dates overlap the period starting ${_fmt(o.start)}.');
  }
  final isLatest = others.every((o) => o.start.isBefore(period.start));
  if (e == null && (!isLatest || others.any((o) => o.start.isAfter(s)))) {
    throw const PeriodError('Only the most recent period can be left without an end.');
  }
  final byDate = {for (final l in logs) l.date: DailyLog.fromJson(l.toJson())};
  final touched = <String, DailyLog>{};
  DailyLog at(DateTime d) => touched.putIfAbsent(dateKey(d), () => byDate[dateKey(d)] ?? DailyLog(date: dateKey(d)));
  for (final o in absorbed) {
    at(o.start)
      ..periodStart = false
      ..excluded = false;
    for (var d = o.start; !d.isAfter(o.end ?? day(today)); d = d.add(const Duration(days: 1))) {
      if (byDate[dateKey(d)]?.periodEnd == true) setPeriodEnd(at(d), false);
    }
  }
  // Clear the old markers.
  at(period.start).periodStart = false;
  final oldLast = period.end ?? day(today);
  for (var d = period.start; !d.isAfter(oldLast); d = d.add(const Duration(days: 1))) {
    final l = byDate[dateKey(d)];
    if (l != null && l.periodEnd) setPeriodEnd(at(d), false);
  }
  final startLog = at(s)..periodStart = true;
  if (!bleedingFlows.contains(startLog.flow)) startLog.flow = byDate[dateKey(period.start)]?.flow ?? 'Medium';
  if (!bleedingFlows.contains(startLog.flow)) startLog.flow = 'Medium';
  if (period.excluded(byDate)) startLog.excluded = true;
  // An end filled in from a usual length stays marked as estimated until the
  // user actually changes it.
  if (e != null) setPeriodEnd(at(e), true, estimated: period.endFromUsual && e == period.end);
  final save = <DailyLog>[], delete = <String>[];
  for (final l in touched.values) {
    if (_empty(l)) {
      if (byDate.containsKey(l.date)) delete.add(l.date);
    } else {
      save.add(l);
    }
  }
  return Change(save, delete, absorbed.isEmpty ? null : 'Period updated. It now includes the period you logged from ${_fmt(absorbed.first.start)}.');
}

/// Removes a period: clears its start and end markers. Daily notes, flow and
/// symptoms stay, so nothing else the user wrote is lost.
Change deletePeriod(List<DailyLog> logs, Period period, DateTime today) {
  final byDate = {for (final l in logs) l.date: DailyLog.fromJson(l.toJson())};
  final save = <DailyLog>[], delete = <String>[];
  final last = period.end ?? day(today);
  for (var d = period.start; !d.isAfter(last); d = d.add(const Duration(days: 1))) {
    final l = byDate[dateKey(d)];
    if (l == null || !(l.periodStart || l.periodEnd)) continue;
    l
      ..periodStart = false
      ..excluded = false;
    setPeriodEnd(l, false);
    if (_empty(l)) {
      delete.add(l.date);
    } else {
      save.add(l);
    }
  }
  return Change(save, delete);
}

extension on Period {
  bool excluded(Map<String, DailyLog> byDate) => byDate[dateKey(start)]?.excluded == true;
}

/// One period the user remembered during onboarding or backfill. [end] is
/// null when only the start was remembered.
class RecalledPeriod {
  final DateTime start;
  final DateTime? end;
  const RecalledPeriod(this.start, [this.end]);
}

/// Records from remembered periods. A remembered end is saved as a recorded
/// end. Without one, and when a usual length is known, an end that many days
/// later is saved and flagged as estimated ([periodEndEstimatedKey]), unless
/// that day hasn't happened yet (the latest period may still be going).
/// Starts that clash with an earlier answer are skipped rather than failing
/// the whole setup.
List<DailyLog> recallLogs(List<RecalledPeriod> periods, int? usualDays, DateTime today, {List<DailyLog> existing = const []}) {
  var logs = [for (final l in existing) DailyLog.fromJson(l.toJson())];
  final touched = <String>{};
  List<DailyLog> merge(Change c) {
    final byDate = {for (final l in logs) l.date: l};
    for (final l in c.save) {
      byDate[l.date] = l;
      touched.add(l.date);
    }
    return byDate.values.toList();
  }

  final sorted = <RecalledPeriod>[];
  for (final p in [...periods]..sort((a, b) => a.start.compareTo(b.start))) {
    final s = day(p.start);
    // A second start inside the previous period is a duplicate answer.
    if (sorted.isNotEmpty) {
      final prev = sorted.last;
      final prevEnd = prev.end ?? prev.start.add(Duration(days: (usualDays ?? 1) - 1));
      if (!s.isAfter(prevEnd)) continue;
    }
    sorted.add(RecalledPeriod(s, p.end == null ? null : day(p.end!)));
  }
  for (var i = 0; i < sorted.length; i++) {
    final p = sorted[i];
    try {
      logs = merge(startPeriod(logs, p.start, 'Medium', today));
    } on PeriodError {
      continue;
    }
    final next = i + 1 < sorted.length ? sorted[i + 1].start : null;
    final estimated = p.end == null;
    if (estimated && usualDays == null) continue;
    var end = p.end ?? p.start.add(Duration(days: usualDays! - 1));
    if (end.isBefore(p.start)) end = p.start;
    if (next != null && !end.isBefore(next)) end = next.subtract(const Duration(days: 1));
    // An estimated end that hasn't happened yet: leave the period open.
    if (estimated && !end.isBefore(day(today))) continue;
    if (end.isAfter(day(today))) continue;
    final byDate = {for (final l in logs) l.date: l};
    final e = _copy(byDate, end);
    setPeriodEnd(e, true, estimated: estimated);
    logs = merge(Change([e]));
  }
  return logs.where((l) => touched.contains(l.date)).toList();
}

/// Records from the onboarding answers: starts only, with [periodDays] as the
/// usual length. Kept for callers that only know start dates.
List<DailyLog> onboardingLogs(List<DateTime> starts, int? periodDays, DateTime today) =>
    recallLogs([for (final s in starts) RecalledPeriod(s)], periodDays, today);

/// Direct calendar editing: [marked] is every day the user now has marked as
/// a period day (the existing period days, with their taps applied). Returns
/// the records to write so the stored periods match it. Only the stretch the
/// user changed is rewritten, widened to whole periods and runs it touches;
/// every other period is left exactly as it was. Each run of marked days
/// (a gap of up to [mergeGapDays] unmarked day is the same bleed) becomes one
/// period with a recorded start and end; a run that reaches today and
/// belonged to an ongoing period stays ongoing. Days that were unmarked lose
/// their bleeding flow, so nothing silently re-creates the period.
const mergeGapDays = 1;

Set<DateTime> periodDays(List<DailyLog> logs, DateTime today) {
  final t = day(today);
  return {
    for (final p in periodsFrom(logs, t))
      for (var d = p.start; !d.isAfter(p.end ?? t); d = d.add(const Duration(days: 1))) d,
  };
}

/// The day the user tapped in a recall or edit grid, given the period days
/// marked so far: toggles that one day.
Set<DateTime> toggleDay(Set<DateTime> marked, DateTime d) {
  final x = day(d);
  return marked.contains(x) ? ({...marked}..remove(x)) : {...marked, x};
}

/// One tap in the onboarding/backfill recall grid. Returns the new list and,
/// when the tap couldn't be applied, a short reason.
///
/// * A day inside a remembered period: its first day removes the period, any
///   later day becomes its (remembered) last day.
/// * A day up to two weeks after a start whose end isn't set: that end.
/// * Any other past day: a new period starting there.
(List<RecalledPeriod>, String?) recallTap(List<RecalledPeriod> periods, DateTime tapped, int? usualDays, DateTime today) {
  final d = day(tapped), t = day(today);
  if (d.isAfter(t)) return (periods, 'That day hasn\'t happened yet.');
  final list = [...periods]..sort((a, b) => a.start.compareTo(b.start));
  DateTime effEnd(RecalledPeriod p) => p.end ?? p.start.add(Duration(days: (usualDays ?? 1) - 1));
  for (var i = 0; i < list.length; i++) {
    final p = list[i];
    if (!d.isBefore(p.start) && !d.isAfter(effEnd(p))) {
      if (d == p.start) return ([...list]..removeAt(i), null);
      return ([...list]..[i] = RecalledPeriod(p.start, d), null);
    }
  }
  for (var i = list.length - 1; i >= 0; i--) {
    final p = list[i];
    if (p.end == null && d.isAfter(p.start) && d.difference(p.start).inDays <= 14) {
      final nextStart = i + 1 < list.length ? list[i + 1].start : null;
      if (nextStart == null || d.isBefore(nextStart)) return ([...list]..[i] = RecalledPeriod(p.start, d), null);
    }
  }
  for (final p in list) {
    final gap = (p.start.difference(d).inDays).abs();
    if (gap < minUsableCycle) {
      return (periods, 'That\'s only $gap days from the period starting ${_fmt(p.start)}. Tap that period\'s first day to remove it, or its last day to change it.');
    }
  }
  return ([...list, RecalledPeriod(d)]..sort((a, b) => a.start.compareTo(b.start)), null);
}

Change applyPeriodDays(List<DailyLog> logs, Set<DateTime> marked, DateTime today) {
  final t = day(today);
  final m = marked.map(day).toSet();
  if (m.any((d) => d.isAfter(t))) throw const PeriodError('Future days can\'t be marked as period.');
  final periods = periodsFrom(logs, t);
  final before = periodDays(logs, t);
  final diff = {...before.difference(m), ...m.difference(before)}.toList()..sort();
  if (diff.isEmpty) return const Change([]);
  var lo = diff.first, hi = diff.last;
  const reach = Duration(days: mergeGapDays + 1);
  // Widen to every period and marked run the change touches or joins.
  for (var changed = true; changed;) {
    changed = false;
    for (final p in periods) {
      final pe = p.end ?? t;
      if (!pe.isBefore(lo.subtract(reach)) && !p.start.isAfter(hi.add(reach))) {
        if (p.start.isBefore(lo)) {
          lo = p.start;
          changed = true;
        }
        if (pe.isAfter(hi)) {
          hi = pe;
          changed = true;
        }
      }
    }
    for (final d in m) {
      final near = !d.isBefore(lo.subtract(reach)) && !d.isAfter(hi.add(reach));
      if (near && d.isBefore(lo)) {
        lo = d;
        changed = true;
      }
      if (near && d.isAfter(hi)) {
        hi = d;
        changed = true;
      }
    }
  }
  final days = m.where((d) => !d.isBefore(lo) && !d.isAfter(hi)).toList()..sort();
  final runs = <(DateTime, DateTime)>[];
  for (final d in days) {
    if (runs.isNotEmpty && d.difference(runs.last.$2).inDays <= mergeGapDays + 1) {
      runs[runs.length - 1] = (runs.last.$1, d);
    } else {
      runs.add((d, d));
    }
  }
  for (final r in runs) {
    if (r.$2.difference(r.$1).inDays > 20) {
      throw PeriodError('${_fmt(r.$1)} to ${_fmt(r.$2)} would be a period longer than 3 weeks. Check the days.');
    }
  }
  // Check spacing against the periods left untouched on either side too.
  // (Older short gaps elsewhere are left alone: only pairs involving an
  // edited run are checked.)
  final starts = <(DateTime, bool)>[
    for (final p in periods)
      if ((p.end ?? t).isBefore(lo) || p.start.isAfter(hi)) (p.start, false),
    for (final r in runs) (r.$1, true),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  for (var i = 0; i + 1 < starts.length; i++) {
    final (a, b) = (starts[i], starts[i + 1]);
    if (!a.$2 && !b.$2) continue;
    final gap = b.$1.difference(a.$1).inDays;
    if (gap < minUsableCycle) {
      throw PeriodError('Periods starting ${_fmt(a.$1)} and ${_fmt(b.$1)} are only $gap days apart. Join them into one, or check the days.');
    }
  }
  final inside = periods.where((p) => !(p.end ?? t).isBefore(lo) && !p.start.isAfter(hi)).toList();
  // A run that reaches today is still going (you are bleeding today), unless
  // you had already recorded today as the last day.
  final endedToday = logs.any((l) => l.date == dateKey(t) && l.periodEnd);
  final byDate = {for (final l in logs) l.date: DailyLog.fromJson(l.toJson())};
  final excludedStarts = {for (final p in inside) if (byDate[dateKey(p.start)]?.excluded == true) p.start};
  final touched = <String, DailyLog>{};
  DailyLog at(DateTime d) => touched.putIfAbsent(dateKey(d), () => byDate[dateKey(d)] ?? DailyLog(date: dateKey(d)));
  final markedSet = days.toSet();
  for (var d = lo; !d.isAfter(hi); d = d.add(const Duration(days: 1))) {
    final l = byDate[dateKey(d)];
    if (l == null) continue;
    if (l.periodStart || l.periodEnd) {
      at(d)
        ..periodStart = false
        ..excluded = false;
      setPeriodEnd(at(d), false);
    }
    if (before.contains(d) && !markedSet.contains(d) && bleedingFlows.contains(l.flow)) at(d).flow = 'None';
  }
  for (final r in runs) {
    final startLog = at(r.$1)..periodStart = true;
    // A cycle the user excluded stays excluded when its start moves.
    if (excludedStarts.any((s) => !s.isBefore(r.$1) && !s.isAfter(r.$2))) startLog.excluded = true;
    if (!bleedingFlows.contains(startLog.flow)) startLog.flow = 'Medium';
    final stillGoing = r.$2 == t && !endedToday;
    if (!stillGoing) setPeriodEnd(at(r.$2), true);
  }
  final save = <DailyLog>[], delete = <String>[];
  for (final l in touched.values) {
    if (isEmptyDailyLog(l)) {
      if (byDate.containsKey(l.date)) delete.add(l.date);
    } else {
      save.add(l);
    }
  }
  final delta = runs.length - inside.length;
  return Change(
    save,
    delete,
    runs.isEmpty
        ? (inside.length == 1 ? 'Period removed' : 'Periods removed')
        : delta > 0
        ? (delta == 1 ? 'Period added' : '$delta periods added')
        : delta < 0
        ? 'Periods joined'
        : 'Period days updated',
  );
}

extension _Let<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
