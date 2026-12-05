// Calendar: recorded vs estimated at a glance, and the selected day's details
// right underneath so planning and editing happen in one place.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../cycle_engine.dart';
import '../domain.dart';
import 'scope.dart';
import 'sheets.dart';
import 'tokens.dart';

class CalendarView extends StatefulWidget {
  const CalendarView({super.key});
  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  DateTime month = DateTime.utc(DateTime.now().year, DateTime.now().month);
  DateTime selected = day(DateTime.now());

  void shift(int months) => setState(() => month = DateTime.utc(month.year, month.month + months));

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final model = CalendarModel(scope.state, scope.logs, DateTime.now(), showFertility: scope.showFertility);
    final first = DateTime.utc(month.year, month.month);
    final days = DateTime.utc(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first
    final isThisMonth = month.year == DateTime.now().year && month.month == DateTime.now().month;
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
      children: [
        Row(
          children: [
            IconButton(tooltip: 'Previous month', onPressed: () => shift(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Semantics(
                header: true,
                liveRegion: true,
                child: Text(DateFormat.yMMMM().format(month), textAlign: TextAlign.center, style: context.type.titleLarge),
              ),
            ),
            IconButton(tooltip: 'Next month', onPressed: () => shift(1), icon: const Icon(Icons.chevron_right)),
          ],
        ),
        if (!isThisMonth)
          Center(
            child: TextButton(
              onPressed: () => setState(() {
                month = DateTime.utc(DateTime.now().year, DateTime.now().month);
                selected = day(DateTime.now());
              }),
              child: const Text('Back to today'),
            ),
          ),
        const SizedBox(height: Space.sm),
        ExcludeSemantics(
          child: Row(
            children: [
              for (final d in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(child: Center(child: Text(d, style: context.type.labelMedium))),
            ],
          ),
        ),
        const SizedBox(height: Space.sm),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisSpacing: 2, crossAxisSpacing: 2),
          itemCount: lead + days,
          itemBuilder: (context, i) {
            if (i < lead) return const SizedBox.shrink();
            final date = DateTime.utc(month.year, month.month, i - lead + 1);
            return _DayCell(
              date: date,
              info: model.info(date),
              selected: date == selected,
              today: date == day(DateTime.now()),
              onTap: () => setState(() => selected = date),
            );
          },
        ),
        const SizedBox(height: Space.md),
        _Legend(fertility: scope.showFertility),
        const SizedBox(height: Space.lg),
        _DayDetail(date: selected, info: model.info(selected)),
      ],
    );
  }
}

String kindLabel(DayKind k) => switch (k) {
  DayKind.period => 'Period, recorded',
  DayKind.spotting => 'Spotting, recorded',
  DayKind.predicted => 'Period could start, estimated',
  DayKind.fertile => 'Fertile window, estimated',
  DayKind.ovulation => 'Ovulation, estimated',
  DayKind.none => '',
};

class _DayCell extends StatelessWidget {
  final DateTime date;
  final DayInfo info;
  final bool selected, today;
  final VoidCallback onTap;
  const _DayCell({required this.date, required this.info, required this.selected, required this.today, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    Color? fill;
    Color text = t.ink;
    BoxBorder? border;
    switch (info.kind) {
      case DayKind.period:
        fill = t.period;
        text = t.dark ? Palette.night : Colors.white;
      case DayKind.predicted:
        border = _DashedBorder(color: t.predicted);
      case DayKind.fertile:
        fill = t.fertileSoft;
      case DayKind.ovulation:
        fill = t.fertileSoft;
        border = Border.all(color: t.fertile, width: 2);
      case DayKind.spotting:
      case DayKind.none:
        break;
    }
    final label = [
      DateFormat.MMMMEEEEd().format(date),
      if (today) 'today',
      if (kindLabel(info.kind).isNotEmpty) kindLabel(info.kind),
      if (info.logged && info.kind != DayKind.spotting) 'check-in logged',
    ].join(', ');
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: selected ? Border.all(color: t.ink, width: 2) : null,
          ),
          padding: const EdgeInsets.all(2),
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, color: fill, border: border),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 16,
                    color: text,
                    fontWeight: today ? FontWeight.w800 : FontWeight.w500,
                    decoration: today ? TextDecoration.underline : null,
                    decorationColor: text,
                    decorationThickness: 2,
                  ),
                ),
                if (info.kind == DayKind.spotting)
                  Positioned(bottom: 5, child: _Dot(color: t.period, hollow: true))
                else if (info.logged)
                  Positioned(bottom: 5, child: _Dot(color: info.kind == DayKind.period ? text : t.inkSoft)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  final bool hollow;
  const _Dot({required this.color, this.hollow = false});
  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: hollow ? null : color,
      border: hollow ? Border.all(color: color, width: 1.5) : null,
    ),
  );
}

/// Dashed circular border for estimated period days.
class _DashedBorder extends BoxBorder {
  final Color color;
  const _DashedBorder({required this.color});
  @override
  BorderSide get top => BorderSide(color: color);
  @override
  BorderSide get bottom => BorderSide(color: color);
  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.all(2);
  @override
  bool get isUniform => true;
  @override
  ShapeBorder scale(double t) => this;
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection, BoxShape shape = BoxShape.rectangle, BorderRadius? borderRadius}) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final r = rect.deflate(1);
    const dashes = 16;
    const sweep = 2 * 3.14159265 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(r, i * sweep, sweep * .55, false, paint);
    }
  }
}

class _Legend extends StatelessWidget {
  final bool fertility;
  const _Legend({required this.fertility});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    Widget item(Widget swatch, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [swatch, const SizedBox(width: Space.sm), Flexible(child: Text(text, style: context.type.bodySmall?.copyWith(color: t.ink)))],
    );
    Widget circle({Color? fill, BoxBorder? border}) =>
        Container(width: 18, height: 18, decoration: BoxDecoration(shape: BoxShape.circle, color: fill, border: border));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm),
      child: Wrap(
        spacing: Space.lg,
        runSpacing: Space.sm,
        children: [
          item(circle(fill: t.period), 'Period'),
          item(circle(border: _DashedBorder(color: t.predicted)), 'Could start (estimate)'),
          if (fertility) ...[
            item(circle(fill: t.fertileSoft), 'Fertile (estimate)'),
            item(circle(fill: t.fertileSoft, border: Border.all(color: t.fertile, width: 2)), 'Ovulation (estimate)'),
          ],
          item(SizedBox(width: 18, child: Center(child: _Dot(color: t.period, hollow: true))), 'Spotting'),
          item(SizedBox(width: 18, child: Center(child: _Dot(color: t.inkSoft))), 'Check-in'),
        ],
      ),
    );
  }
}

class _DayDetail extends StatelessWidget {
  final DateTime date;
  final DayInfo info;
  const _DayDetail({required this.date, required this.info});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final log = scope.logFor(date);
    final future = date.isAfter(day(DateTime.now()));
    Period? period;
    for (final p in scope.state.periods) {
      if (p.contains(date)) period = p;
    }
    final summary = <String>[
      if (log != null && log.flow != 'None') '${log.flow} ${log.flow == 'Spotting' ? '' : 'flow'}'.trim(),
      ...?log?.tags,
      if (log?.measures['energy'] != null) 'Energy: ${energyLevels[(log!.measures['energy'] as num).round()] ?? log.measures['energy']}',
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(longDate(date), style: context.type.titleMedium),
          if (kindLabel(info.kind).isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Row(
              children: [
                Flexible(child: Text(kindLabel(info.kind), style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft))),
                if (info.kind == DayKind.predicted || info.kind == DayKind.fertile || info.kind == DayKind.ovulation) ...[
                  const SizedBox(width: Space.sm),
                  const EstimateTag(),
                ],
              ],
            ),
          ],
          if (period != null && !future) ...[
            const SizedBox(height: Space.xs),
            Text(
              period.ongoing
                  ? 'Period in progress since ${shortDate(period.start)}'
                  : 'Period ${shortDate(period.start)} – ${shortDate(period.end!)}${period.endInferred ? ' (end estimated)' : ''}',
              style: context.type.bodySmall,
            ),
          ],
          if (summary.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Text(summary.join(' · '), style: context.type.bodyMedium),
          ],
          if (log != null && log.notes.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text('“${log.notes}”', style: context.type.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
          ],
          if (future)
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: Text(
                info.kind == DayKind.none ? 'Nothing estimated for this day.' : 'Future dates are estimates and will update as you log.',
                style: context.type.bodySmall,
              ),
            )
          else ...[
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                FilledButton.tonal(
                  onPressed: () => openSheet<bool>(context, CheckInSheet(date: date)),
                  child: Text(log == null ? 'Add check-in' : 'Edit check-in'),
                ),
                if (period != null)
                  OutlinedButton(
                    onPressed: () => openSheet<void>(context, EditPeriodSheet(period: period!)),
                    child: const Text('Edit period'),
                  )
                else
                  OutlinedButton(
                    onPressed: () => openSheet<bool>(context, StartPeriodSheet(initialDate: date)),
                    child: const Text('Period started here'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
