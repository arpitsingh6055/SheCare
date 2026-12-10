// History and trends: plain-language summaries of what has been recorded.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../cycle_engine.dart';
import '../domain.dart';
import '../insights.dart';
import '../period_actions.dart';
import 'scope.dart';
import 'sheets.dart';
import 'tokens.dart';

class InsightsView extends StatelessWidget {
  const InsightsView({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.state;
    final used = s.used;
    final avgCycle = s.averageCycle;
    final avgPeriod = s.averagePeriod;
    final spread = used.length < 2 ? null : used.map((c) => c.length).reduce(math.max) - used.map((c) => c.length).reduce(math.min);
    final cycleRows = [...s.cycles]..sort((a, b) => b.start.compareTo(a.start));
    final observations = symptomObservations(scope.logs, s.periods, DateTime.now());
    final usual = periodLength(s);
    final record = trackRecord(s);
    final check = cycleCheck(s, scope.settings, DateTime.now());

    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xl),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.md),
          child: Text('Your cycles', style: context.type.headlineLarge),
        ),
        if (s.periods.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.xl),
            child: Hint(
              icon: Icons.insights_outlined,
              title: 'Nothing to summarise yet',
              body: 'Once you\'ve logged two period starts you\'ll see your cycle length here, and more as you go.',
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _Stat(label: 'Average cycle', value: avgCycle == null ? '—' : _days(avgCycle.round()),
                    note: used.isEmpty ? 'Needs 2 period starts' : 'From ${used.length} cycle${used.length == 1 ? '' : 's'}')),
                const SizedBox(width: Space.md),
                Expanded(
                  child: usual != null
                      ? _Stat(
                          label: 'Usual period',
                          value: _days(usual.typical),
                          note: usual.shortest == usual.longest
                              ? 'Last ${usual.count} periods'
                              : '${usual.shortest}–${usual.longest} days, last ${usual.count}',
                        )
                      : _Stat(label: 'Average period', value: avgPeriod == null ? '—' : _days(avgPeriod.round()),
                          note: avgPeriod == null ? 'Log when a period ends' : 'From ${s.periods.where((p) => p.lengthKnown).length} period${s.periods.where((p) => p.lengthKnown).length == 1 ? '' : 's'}'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Cycle to cycle', style: context.type.labelMedium),
                  const SizedBox(height: Space.xs),
                  Text(
                    spread == null
                        ? 'Log a few more cycles to see how much they vary.'
                        : spread <= 7
                        ? 'Your recorded cycles have been fairly consistent, within $spread day${spread == 1 ? '' : 's'} of each other.'
                        : 'Your recorded cycle lengths have varied by $spread days, from ${used.map((c) => c.length).reduce(math.min)} to ${used.map((c) => c.length).reduce(math.max)}.',
                    style: context.type.bodyLarge,
                  ),
                  if (used.length >= 2) ...[
                    const SizedBox(height: Space.lg),
                    _LengthBars(cycles: ([...used]..sort((a, b) => a.start.compareTo(b.start))).reversed.take(8).toList().reversed.toList()),
                  ],
                ],
              ),
            ),
          ),
          if (record != null) ...[
            const SectionLabel('How accurate estimates have been'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${record.insideRange} of your last ${record.checked} periods started inside the range shown.',
                      style: context.type.bodyLarge,
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      '${record.withinTwoDays} were within 2 days of the middle date. Typical miss: ${_days(record.typicalMiss)}.',
                      style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft),
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      'Worked out with today\'s method, using only the cycles you had logged before each period. Use it to judge how much to rely on the next estimate.',
                      style: context.type.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SectionLabel('Cycle health check'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (check.skipped != null) Text(check.skipped!, style: context.type.bodyLarge),
                  for (final item in check.items) ...[
                    _CheckRow(item: item),
                    const SizedBox(height: Space.md),
                  ],
                  Text(
                    'Compared with medical reference ranges${scope.settings['ageRange'] == null ? '' : ' for age ${scope.settings['ageRange']}'}. It looks for patterns worth discussing with a doctor and is not a diagnosis.',
                    style: context.type.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          if (observations.isNotEmpty) ...[
            const SectionLabel('What you\'ve logged, last 3 months'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final o in observations) ...[
                      Text(o.tag, style: context.type.titleMedium),
                      Text(o.text, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
                      const SizedBox(height: Space.md),
                    ],
                    Text('These are counts of what you logged, not causes. Days you didn\'t log aren\'t counted as symptom-free.', style: context.type.bodySmall),
                  ],
                ),
              ),
            ),
          ],
          const SectionLabel('History'),
          for (final p in s.periods.reversed)
            _PeriodRow(period: p, cycle: cycleRows.where((c) => c.start == p.start).firstOrNull),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, 0),
            child: Text(
              'Cycle length is counted from the first day of one period to the first day of the next. Cycles marked "not used" stay in your history; tap a row to change it.',
              style: context.type.bodySmall,
            ),
          ),
        ],
      ],
    );
  }
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

class _CheckRow extends StatelessWidget {
  final CheckItem item;
  const _CheckRow({required this.item});
  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String status) = switch (item.status) {
      CheckStatus.ok => (Icons.check_circle_outline, context.tone.inkSoft, 'Within the usual range'),
      CheckStatus.flag => (Icons.chat_bubble_outline, context.tone.period, 'Worth mentioning to a doctor'),
      CheckStatus.needsData => (Icons.hourglass_empty, context.tone.inkSoft, 'Not enough logs yet'),
      CheckStatus.notChecked => (Icons.remove_circle_outline, context.tone.inkSoft, 'Not checked'),
    };
    return Semantics(
      label: '${item.title}: $status. ${item.detail}',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: context.type.titleMedium),
                Text(status, style: context.type.labelMedium),
                const SizedBox(height: Space.xs),
                Text(item.detail, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label, value, note;
  const _Stat({required this.label, required this.value, required this.note});
  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(Space.lg),
    child: Semantics(
      label: '$label: $value. $note',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.type.labelMedium),
          const SizedBox(height: Space.xs),
          Text(value, style: context.type.headlineMedium),
          Text(note, style: context.type.bodySmall),
        ],
      ),
    ),
  );
}

/// Simple horizontal bars of recent cycle lengths. One bar per cycle, value
/// printed on it, so it reads without colour or a legend.
class _LengthBars extends StatelessWidget {
  final List<CycleRecord> cycles;
  const _LengthBars({required this.cycles});
  @override
  Widget build(BuildContext context) {
    final maxLen = cycles.map((c) => c.length).reduce(math.max).toDouble();
    return Column(
      children: [
        for (final c in cycles)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(width: 56, child: Text(shortDate(c.start), style: context.type.bodySmall)),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: box.maxWidth * (c.length / maxLen),
                        height: 22,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                        decoration: BoxDecoration(color: context.tone.periodSoft, borderRadius: BorderRadius.circular(Radii.sm)),
                        child: Text('${c.length}', style: context.type.bodySmall?.copyWith(color: context.tone.ink, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PeriodRow extends StatelessWidget {
  final Period period;
  final CycleRecord? cycle;
  const _PeriodRow({required this.period, required this.cycle});

  String get useText => switch (cycle?.use) {
    null => period.ongoing ? 'In progress' : 'Current cycle',
    CycleUse.used => 'Used in estimates',
    CycleUse.excludedByUser => 'Not used: you excluded it',
    CycleUse.outOfRange => 'Not used: unusual length, maybe a missed log',
    CycleUse.beforeContext => 'Not used: before your life situation changed',
  };

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final len = period.lengthKnown ? period.end!.difference(period.start).inDays + 1 : null;
    return ListTile(
      title: Text(
        '${shortDate(period.start)}${cycle == null ? '' : ' · ${cycle!.length}-day cycle'}',
        style: context.type.titleMedium,
      ),
      subtitle: Text([
        if (len != null) 'Period $len day${len == 1 ? '' : 's'}${period.endInferred ? ' (end estimated)' : ''}',
        useText,
      ].join(' · ')),
      trailing: const Icon(Icons.more_horiz),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (c) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.edit_calendar_outlined),
                title: const Text('Edit dates'),
                onTap: () {
                  Navigator.pop(c);
                  openSheet<void>(context, EditPeriodSheet(period: period));
                },
              ),
              if (cycle != null && cycle!.use != CycleUse.beforeContext)
                ListTile(
                  leading: Icon(cycle!.use == CycleUse.excludedByUser ? Icons.add_circle_outline : Icons.remove_circle_outline),
                  title: Text(cycle!.use == CycleUse.excludedByUser ? 'Use this cycle in estimates' : 'Don\'t use this cycle in estimates'),
                  subtitle: const Text('For example after illness, travel or a missed log. It stays in your history.'),
                  onTap: () async {
                    Navigator.pop(c);
                    final log = DailyLog.fromJson(scope.logFor(period.start)!.toJson());
                    log.excluded = cycle!.use != CycleUse.excludedByUser;
                    await scope.apply(context, Change([log]), message: log.excluded ? 'Cycle excluded' : 'Cycle included');
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class Observation {
  final String tag, text;
  const Observation(this.tag, this.text);
}

/// Most-logged tags in the last 90 days and where in the cycle they were
/// logged. Descriptive counts only.
List<Observation> symptomObservations(List<DailyLog> logs, List<Period> periods, DateTime now) {
  final since = day(now).subtract(const Duration(days: 90));
  final recent = logs.where((l) => !civilDate(l.date).isBefore(since)).toList();
  final counts = <String, List<int?>>{};
  for (final l in recent) {
    final d = civilDate(l.date);
    int? cycleDay;
    for (final p in periods.reversed) {
      if (!d.isBefore(p.start)) {
        cycleDay = d.difference(p.start).inDays + 1;
        break;
      }
    }
    for (final t in l.tags) {
      counts.putIfAbsent(t == 'Tired' ? 'Fatigue' : t, () => []).add(cycleDay);
    }
  }
  final ranked = counts.entries.where((e) => e.value.length >= 2).toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
  return [
    for (final e in ranked.take(5))
      Observation(e.key, () {
        final days = e.value.whereType<int>().toList()..sort();
        final n = e.value.length;
        var text = 'Logged on $n day${n == 1 ? '' : 's'}';
        if (days.length >= 3) {
          final lo = days[(days.length * .25).floor()];
          final hi = days[(days.length * .75).floor().clamp(0, days.length - 1)];
          text += lo == hi ? ', most often on cycle day $lo' : ', most often around cycle days $lo–$hi';
        }
        return '$text.';
      }()),
  ];
}
