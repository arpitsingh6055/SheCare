// History and trends: plain-language summaries of what has been recorded.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../cycle_engine.dart';
import '../domain.dart';
import '../health.dart';
import '../insights.dart';
import '../period_actions.dart';
import 'art.dart';
import 'scope.dart';
import 'today.dart' show EstimateExplainer, openRecall;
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
      padding: const EdgeInsets.only(bottom: navClearance),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.lg),
          child: Semantics(header: true, child: Text('Insights', style: context.type.headlineLarge)),
        ),
        if (s.periods.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Hint(
              icon: Icons.insights_outlined,
              art: const EmojiDisc(Emoji.seedling, size: 150),
              title: 'Patterns grow with time',
              body: 'Once you\'ve logged two period starts you\'ll see your cycle length here, then how regular your cycles are and how accurate estimates have been.',
              action: 'Add past periods',
              onAction: () => openRecall(context),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg + 4),
            child: _TileGrid(
              tiles: [
                _Tile(
                  color: context.tone.tiles[2],
                  label: 'Average cycle',
                  value: avgCycle == null ? '—' : _days(avgCycle.round()),
                  note: used.isEmpty ? 'Needs 2 period starts' : 'From ${used.length} cycle${used.length == 1 ? '' : 's'}',
                ),
                usual != null
                    ? _Tile(
                        color: context.tone.tiles[0],
                        label: 'Usual period',
                        value: _days(usual.typical),
                        note: usual.shortest == usual.longest ? 'Last ${usual.count} periods' : '${usual.shortest}–${usual.longest} days, last ${usual.count}',
                      )
                    : _Tile(
                        color: context.tone.tiles[0],
                        label: 'Average period',
                        value: avgPeriod == null ? '—' : _days(avgPeriod.round()),
                        note: avgPeriod == null
                            ? 'Log when a period ends'
                            : 'From ${s.periods.where((p) => p.lengthKnown).length} period${s.periods.where((p) => p.lengthKnown).length == 1 ? '' : 's'}',
                      ),
                _Tile(
                  color: context.tone.tiles[1],
                  label: 'Cycle length range',
                  value: spread == null ? '—' : _days(spread),
                  note: spread == null ? 'Needs 3 period starts' : spread <= 7 ? 'Fairly consistent' : 'Varies quite a bit',
                ),
                _Tile(
                  color: context.tone.tiles[3],
                  label: 'Estimate accuracy',
                  value: record == null ? '—' : '${record.insideRange} of ${record.checked}',
                  note: record == null ? 'Shown after a few cycles' : 'Started inside the range',
                  onTap: record == null ? null : () => openSheet<void>(context, const EstimateExplainer()),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg + 4),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Cycle to cycle', style: context.type.titleMedium),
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
                    _CycleChart(
                      cycles: ([...used]..sort((a, b) => b.start.compareTo(a.start))).take(8).toList(),
                      periods: s.periods,
                      average: avgCycle!,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SectionLabel('Cycle health check'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg + 4),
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
                  if (scope.settings['ageRange'] == null && check.skipped == null) ...[
                    const SizedBox(height: Space.xs),
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => pickAgeRange(context, scope),
                      child: const Text('Set age range for a closer check'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (observations.isNotEmpty) ...[
            const SectionLabel('What you\'ve logged, last 3 months'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg + 4),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg + 4),
            child: PanelGroup(
              children: [
                for (final p in s.periods.reversed) _PeriodRow(period: p, cycle: cycleRows.where((c) => c.start == p.start).firstOrNull),
              ],
            ),
          ),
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

/// Two columns of pastel tiles. A long caption makes its neighbour as tall.
class _TileGrid extends StatelessWidget {
  final List<_Tile> tiles;
  const _TileGrid({required this.tiles});
  @override
  Widget build(BuildContext context) {
    // Large text needs the full width, or words break in the middle.
    if (MediaQuery.textScalerOf(context).scale(10) > 14) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.md,
        children: tiles,
      );
    }
    return Column(
    children: [
      for (var i = 0; i < tiles.length; i += 2) ...[
        if (i > 0) const SizedBox(height: Space.md),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: Space.md),
              Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
            ],
          ),
        ),
      ],
    ],
  );
  }
}

class _Tile extends StatelessWidget {
  final Color color;
  final String label, value, note;
  final VoidCallback? onTap;
  const _Tile({required this.color, required this.label, required this.value, required this.note, this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$label: $value. $note',
    button: onTap != null,
    onTap: onTap,
    onTapHint: onTap == null ? null : 'how this is worked out',
    excludeSemantics: true,
    child: Panel(
      color: color,
      radius: Radii.md + 4,
      padding: const EdgeInsets.all(Space.lg),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label, style: context.type.labelMedium?.copyWith(color: context.tone.ink))),
              if (onTap != null) Icon(Icons.info_outline, size: 16, color: context.tone.ink),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(value, style: context.type.headlineLarge),
          const SizedBox(height: 2),
          Text(note, style: context.type.bodySmall?.copyWith(color: context.tone.ink)),
        ],
      ),
    ),
  );
}

/// One row per cycle, newest first: the recorded period days solid, the rest
/// of the cycle neutral, the length in days at the end. The dashed line is the
/// average, so a longer or shorter cycle shows at a glance.
class _CycleChart extends StatelessWidget {
  final List<CycleRecord> cycles;
  final List<Period> periods;
  final double average;
  const _CycleChart({required this.cycles, required this.periods, required this.average});

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final longest = math.max(average, cycles.map((c) => c.length).reduce(math.max).toDouble());
    final scale = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in cycles)
          Builder(
            builder: (context) {
              final p = periods.where((p) => p.start == c.start && p.lengthKnown).firstOrNull;
              final bleed = p == null ? null : p.end!.difference(p.start).inDays + 1;
              return Semantics(
                label: 'Cycle from ${shortDate(c.start)}: ${_days(c.length)}${bleed == null ? '' : ', period ${_days(bleed)}'}',
                excludeSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 30),
                  child: IntrinsicHeight(
                    child: Row(
                      children: [
                        SizedBox(width: scale.scale(50), child: Text(shortDate(c.start), maxLines: 1, style: context.type.bodySmall)),
                        Expanded(
                          child: SizedBox.expand(
                            child: CustomPaint(
                              painter: _CycleBarPainter(tone: t, length: c.length, bleed: bleed ?? 0, average: average, longest: longest),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: scale.scale(30),
                          child: Text(
                            '${c.length}',
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            style: context.type.bodySmall?.copyWith(color: t.ink, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.md,
          runSpacing: Space.xs,
          children: [
            LegendDot(color: t.periodVivid, label: 'Period'),
            LegendDot(color: t.rest, label: 'Rest of cycle'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 8, height: 14, child: CustomPaint(painter: _DashPainter(t.inkSoft))),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Average, ${_days(average.round())}',
                    style: context.type.bodySmall?.copyWith(color: t.ink, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

void _dash(Canvas canvas, double x, double height, Color color) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1.5;
  for (var y = 0.0; y < height; y += 6) {
    canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 3, height)), paint);
  }
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) => _dash(canvas, size.width / 2, size.height, color);
  @override
  bool shouldRepaint(_DashPainter o) => o.color != color;
}

class _CycleBarPainter extends CustomPainter {
  final Tone tone;
  final int length, bleed;
  final double average, longest;
  _CycleBarPainter({required this.tone, required this.length, required this.bleed, required this.average, required this.longest});

  @override
  void paint(Canvas canvas, Size size) {
    const h = 14.0;
    final per = (size.width - 2) / longest;
    final top = (size.height - h) / 2;
    final split = bleed * per;
    const end = Radius.circular(4);
    if (bleed > 0) canvas.drawRect(Rect.fromLTWH(0, top, split, h), Paint()..color = tone.periodVivid);
    canvas.drawRRect(
      RRect.fromRectAndCorners(Rect.fromLTRB(bleed > 0 ? split + 2 : 0, top, length * per, top + h), topRight: end, bottomRight: end),
      Paint()..color = tone.rest,
    );
    _dash(canvas, average * per, size.height, tone.inkSoft);
  }

  @override
  bool shouldRepaint(_CycleBarPainter o) =>
      o.tone.brightness != tone.brightness || o.length != length || o.bleed != bleed || o.average != average || o.longest != longest;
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
      trailing: Icon(Icons.more_horiz, color: context.tone.inkSoft),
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
      counts.putIfAbsent(canonicalTag(t), () => []).add(cycleDay);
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
