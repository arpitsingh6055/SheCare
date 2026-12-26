// Calendar: recorded vs estimated at a glance, and the selected day's details
// right underneath so planning and editing happen in one place.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../cycle_engine.dart';
import '../domain.dart';
import '../modes.dart';
import '../period_actions.dart';
import 'recall.dart';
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

  /// Non-null while editing period days: the days currently marked.
  Set<DateTime>? editing;
  bool saving = false;

  void shift(int months) => setState(() => month = DateTime.utc(month.year, month.month + months));

  Future<void> save(AppScope scope) async {
    final marked = editing!;
    setState(() => saving = true);
    try {
      final change = applyPeriodDays(scope.logs, marked, DateTime.now());
      if (change.save.isEmpty && change.delete.isEmpty) {
        setState(() => editing = null);
        return;
      }
      if (await scope.apply(context, change, message: change.summary)) {
        HapticFeedback.mediumImpact();
        if (mounted) setState(() => editing = null);
      }
    } catch (e) {
      if (mounted) showPeriodError(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final model = CalendarModel(scope.state, scope.logs, DateTime.now(), showFertility: scope.showFertility);
    final first = DateTime.utc(month.year, month.month);
    final days = DateTime.utc(month.year, month.month + 1, 0).day;
    final lead = blanksBefore(context, first);
    final isThisMonth = month.year == DateTime.now().year && month.month == DateTime.now().month;
    final today = day(DateTime.now());
    final edit = editing;
    final canEdit = !isPregnant(scope.settings);
    // Seven 48 dp targets need 336 dp; anything wider goes to the margins, up
    // to the 20 dp the other tabs use.
    final side = ((MediaQuery.sizeOf(context).width - 336) / 2).clamp(6.0, Space.lg + 4);
    final inset = Space.lg + 4 - side;
    return ListView(
      padding: EdgeInsets.fromLTRB(side, Space.md, side, navClearance),
      children: [
        Padding(
          padding: EdgeInsets.only(left: inset),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: MediaQuery.withClampedTextScaling(
                    // Already large; beyond this "September" breaks mid-word.
                    maxScaleFactor: 1.3,
                    child: Text(DateFormat.yMMMM().format(month), style: context.type.headlineLarge),
                  ),
                ),
              ),
              IconButton(tooltip: 'Previous month', onPressed: () => shift(-1), icon: const Icon(Icons.chevron_left)),
              IconButton(tooltip: 'Next month', onPressed: () => shift(1), icon: const Icon(Icons.chevron_right)),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              if (!isThisMonth)
                ActionChip(
                  avatar: const Icon(Icons.today, size: 18),
                  label: const Text('Today'),
                  onPressed: () => setState(() {
                    month = DateTime.utc(DateTime.now().year, DateTime.now().month);
                    selected = today;
                  }),
                ),
              if (canEdit && edit == null)
                ActionChip(
                  avatar: const Icon(Icons.edit_calendar_outlined, size: 18),
                  label: const Text('Edit period days'),
                  onPressed: () => setState(() => editing = periodDays(scope.logs, DateTime.now())),
                ),
            ],
          ),
        ),
        if (edit != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Panel(
              color: context.tone.periodSoft,
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tap days to mark or unmark your period', style: context.type.titleMedium),
                  Text('Change as many days and months as you like, then save once. Undo is offered after saving.', style: context.type.bodySmall?.copyWith(color: context.tone.ink)),
                  const SizedBox(height: Space.sm),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                    spacing: Space.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(style: TextButton.styleFrom(foregroundColor: context.tone.ink), onPressed: saving ? null : () => setState(() => editing = null), child: const Text('Cancel')),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
                        onPressed: saving ? null : () => save(scope),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: Space.md),
        GestureDetector(
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() > 250) shift(v < 0 ? 1 : -1);
          },
          child: Panel(
          padding: const EdgeInsets.symmetric(vertical: Space.lg),
          child: Column(
            children: [
        const WeekdayRow(),
        const SizedBox(height: Space.xs),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisExtent: 52),
          itemCount: lead + days,
          itemBuilder: (context, i) {
            if (i < lead) return const SizedBox.shrink();
            final date = DateTime.utc(month.year, month.month, i - lead + 1);
            if (edit != null) {
              final future = date.isAfter(today);
              return RecallDay(
                date: date,
                kind: edit.contains(date) ? RecallKind.confirmed : RecallKind.none,
                today: date == today,
                future: future,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => editing = toggleDay(edit, date));
                },
              );
            }
            return _DayCell(
              date: date,
              info: model.info(date),
              selected: date == selected,
              today: date == today,
              onTap: () => setState(() => selected = date),
            );
          },
        ),
        const SizedBox(height: Space.md),
        _Legend(fertility: scope.showFertility && !(scope.state.estimate?.fertilitySuppressed ?? false)),
            ],
          ),
        ),
        ),
        const SizedBox(height: Space.lg),
        if (edit == null)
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
        text = t.onPeriod;
      case DayKind.predicted:
        fill = t.periodSoft.withValues(alpha: .55);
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
          margin: const EdgeInsets.all(3),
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
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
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
      padding: const EdgeInsets.symmetric(horizontal: Space.md),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: Space.lg,
        runSpacing: Space.sm,
        children: [
          item(circle(fill: t.period), 'Period'),
          item(circle(fill: t.periodSoft.withValues(alpha: .55), border: _DashedBorder(color: t.predicted)), 'Could start (estimate)'),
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

/// Two actions side by side on a 360 dp phone.
final _compact = ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: Space.sm)),
);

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
      if (log != null && log.pain > 0) 'Pain: ${painLevels[log.pain]?.toLowerCase() ?? '${log.pain}/10'}',
      ...?log?.tags,
      if (log?.measures['energy'] != null) 'Energy: ${energyLevels[(log!.measures['energy'] as num).round()]?.toLowerCase() ?? log.measures['energy']}',
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(longDate(date), style: context.type.titleMedium),
          if (kindLabel(info.kind).isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(kindLabel(info.kind), style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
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
                FilledButton(
                  style: _compact,
                  onPressed: () => openSheet<bool>(context, CheckInSheet(date: date)),
                  child: Text(log == null ? 'Add check-in' : 'Edit check-in'),
                ),
                if (period != null)
                  OutlinedButton(
                    style: _compact,
                    onPressed: () => openSheet<void>(context, EditPeriodSheet(period: period!)),
                    child: const Text('Edit period'),
                  )
                else if (!isPregnant(scope.settings))
                  OutlinedButton(
                    style: _compact,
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
