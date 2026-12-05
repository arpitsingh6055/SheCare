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

bool _empty(DailyLog l) =>
    !l.periodStart && !l.periodEnd && l.flow == 'None' && l.clots == 'None' && l.pain == 0 &&
    l.notes.trim().isEmpty && l.tags.isEmpty && l.measures.isEmpty;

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
    final end = _copy(byDate, endDay)..periodEnd = true;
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
  return Change([_copy(byDate, d)..periodEnd = true]);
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
      if (byDate[dateKey(d)]?.periodEnd == true) at(d).periodEnd = false;
    }
  }
  // Clear the old markers.
  at(period.start).periodStart = false;
  final oldLast = period.end ?? day(today);
  for (var d = period.start; !d.isAfter(oldLast); d = d.add(const Duration(days: 1))) {
    final l = byDate[dateKey(d)];
    if (l != null && l.periodEnd) at(d).periodEnd = false;
  }
  final startLog = at(s)..periodStart = true;
  if (!bleedingFlows.contains(startLog.flow)) startLog.flow = byDate[dateKey(period.start)]?.flow ?? 'Medium';
  if (!bleedingFlows.contains(startLog.flow)) startLog.flow = 'Medium';
  if (period.excluded(byDate)) startLog.excluded = true;
  if (e != null) at(e).periodEnd = true;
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
      ..periodEnd = false
      ..excluded = false;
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

/// Records from the onboarding answers: each start, and when a typical length
/// is known, an end that many days later unless that day hasn't happened yet
/// (the latest period may still be going). Starts that clash with an earlier
/// answer are skipped rather than failing the whole setup.
List<DailyLog> onboardingLogs(List<DateTime> starts, int? periodDays, DateTime today) {
  var logs = <DailyLog>[];
  List<DailyLog> merge(Change c) {
    final byDate = {for (final l in logs) l.date: l};
    for (final l in c.save) {
      byDate[l.date] = l;
    }
    return byDate.values.toList();
  }

  final sorted = <DateTime>[];
  for (final s in starts.map(day).toSet().toList()..sort()) {
    // A second start inside the typical length of the previous one is a
    // duplicate answer, not a new period.
    if (sorted.isNotEmpty && s.difference(sorted.last).inDays < (periodDays ?? 1)) continue;
    sorted.add(s);
  }
  for (var i = 0; i < sorted.length; i++) {
    final start = sorted[i];
    try {
      logs = merge(startPeriod(logs, start, 'Medium', today));
    } on PeriodError {
      continue;
    }
    if (periodDays == null) continue;
    var end = start.add(Duration(days: periodDays - 1));
    final next = i + 1 < sorted.length ? sorted[i + 1] : null;
    if (next != null && !end.isBefore(next)) end = next.subtract(const Duration(days: 1));
    if (!end.isBefore(day(today))) continue;
    final byDate = {for (final l in logs) l.date: l};
    logs = merge(Change([_copy(byDate, end)..periodEnd = true]));
  }
  return logs;
}
