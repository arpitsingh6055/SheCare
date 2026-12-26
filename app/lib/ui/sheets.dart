// Bottom sheets: start/end/edit a period and the daily check-in. Sheets keep
// the user in context instead of sending them to another screen.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../advanced.dart';
import '../cycle_engine.dart';
import '../domain.dart';
import '../health.dart';
import '../insights.dart';
import '../modes.dart';
import '../period_actions.dart';
import 'scope.dart';
import 'tokens.dart';

String longDate(DateTime d) => DateFormat('EEEE, MMMM d').format(d);
String shortDate(DateTime d) => DateFormat('MMM d').format(d);

/// Relative label for a day near today.
String relDay(DateTime d, [DateTime? now]) {
  final diff = day(now ?? DateTime.now()).difference(day(d)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat('EEE, MMM d').format(d);
}

Future<T?> openSheet<T>(BuildContext context, Widget child) {
  final scope = AppScope.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AppScope(
      logs: scope.logs,
      settings: scope.settings,
      vault: scope.vault,
      refresh: scope.refresh,
      lock: scope.lock,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: child,
      ),
    ),
  );
}

class SheetFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> content;
  final Widget? action;
  const SheetFrame({super.key, required this.title, this.subtitle, required this.content, this.action});
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(title, style: context.type.headlineMedium)),
              if (subtitle != null) ...[
                const SizedBox(height: Space.xs),
                Text(subtitle!, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
              ],
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: content),
          ),
        ),
        if (action != null)
          Padding(padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.lg), child: action),
      ],
    ),
  );
}

/// Single-choice chips laid out in a wrap.
class ChoiceRow<T> extends StatelessWidget {
  final List<T> values;
  final T? selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  const ChoiceRow({super.key, required this.values, required this.selected, required this.label, required this.onSelected});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: 0,
    children: [
      for (final v in values)
        ChoiceChip(label: Text(label(v)), selected: v == selected, onSelected: (_) => onSelected(v)),
    ],
  );
}

/// Bleeding as one scale: five equal steps with a drop that fills up, so all
/// the options are on one line and nothing moves when one is picked. Falls
/// back to wrapping chips when large text wouldn't fit.
class FlowPicker extends StatelessWidget {
  final String? selected;
  final ValueChanged<String> onSelected;
  const FlowPicker({super.key, required this.selected, required this.onSelected});

  static const levels = ['None', 'Spotting', 'Light', 'Medium', 'Heavy'];

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    if (MediaQuery.textScalerOf(context).scale(12) > 14) {
      return ChoiceRow<String>(values: levels, selected: selected, label: (v) => v, onSelected: onSelected);
    }
    return Row(
      children: [
        for (final (i, v) in levels.indexed)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 3, right: i == levels.length - 1 ? 0 : 3),
              child: Semantics(
                button: true,
                selected: v == selected,
                inMutuallyExclusiveGroup: true,
                child: Material(
                  color: v == selected ? t.action : t.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Radii.sm + 4),
                    side: BorderSide(color: v == selected ? t.action : t.line, width: 1.2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelected(v),
                    child: SizedBox(
                      height: 68,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 24,
                            child: CustomPaint(
                              painter: _DropPainter(
                                fill: const [0.0, .22, .45, .7, 1.0][i],
                                none: i == 0,
                                color: v == selected ? (t.dark ? Palette.period : Palette.periodNight) : t.period,
                                line: v == selected ? t.onAction : t.inkSoft,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              v,
                              style: context.type.labelSmall?.copyWith(color: v == selected ? t.onAction : t.ink, letterSpacing: 0),
                            ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DropPainter extends CustomPainter {
  final double fill;
  final bool none;
  final Color color, line;
  _DropPainter({required this.fill, required this.none, required this.color, required this.line});
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final drop = Path()
      ..moveTo(w / 2, 1)
      ..cubicTo(w * .62, h * .24, w - 1, h * .44, w - 1, h * .64)
      ..arcToPoint(Offset(1, h * .64), radius: Radius.circular(w / 2 - 1))
      ..cubicTo(1, h * .44, w * .38, h * .24, w / 2, 1)
      ..close();
    if (fill > 0) {
      canvas.save();
      canvas.clipPath(drop);
      canvas.drawRect(Rect.fromLTRB(0, h * (1 - fill * .97), w, h), Paint()..color = color);
      canvas.restore();
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = none ? line : color;
    canvas.drawPath(drop, stroke);
    if (none) canvas.drawLine(Offset(1, h - 3), Offset(w - 1, 5), stroke);
  }

  @override
  bool shouldRepaint(_DropPainter o) => o.fill != fill || o.color != color || o.line != line;
}

Widget fieldLabel(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: Space.lg, bottom: Space.sm),
  child: Text(text, style: context.type.titleMedium),
);

Future<DateTime?> pickDay(BuildContext context, {DateTime? initial, DateTime? first, String? help}) => showDatePicker(
  context: context,
  initialDate: initial ?? DateTime.now(),
  firstDate: first ?? DateTime(2000),
  lastDate: DateTime.now(),
  helpText: help,
);

/// Shared age-range dialog used by Settings and Insights.
Future<void> pickAgeRange(BuildContext context, AppScope scope) async {
  final picked = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Age range'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Optional. It stays encrypted on this phone and only changes which reference ranges the cycle health check uses.'),
        ),
        for (final a in ageRanges)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, a), child: Text(a)),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Prefer not to say')),
      ],
    ),
  );
  if (picked == null) return;
  await scope.setSetting('ageRange', picked.isEmpty ? null : picked);
}

/// "My period started" — date and flow, two taps for the common case.
class StartPeriodSheet extends StatefulWidget {
  final DateTime? initialDate;
  const StartPeriodSheet({super.key, this.initialDate});
  @override
  State<StartPeriodSheet> createState() => _StartPeriodSheetState();
}

class _StartPeriodSheetState extends State<StartPeriodSheet> {
  late DateTime date = day(widget.initialDate ?? DateTime.now());
  String flow = 'Medium';
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final today = day(DateTime.now());
    final quick = [today, today.subtract(const Duration(days: 1)), today.subtract(const Duration(days: 2))];
    final custom = !quick.contains(date);
    final scope = AppScope.of(context);
    // Picking a day just before a logged period corrects that period's start.
    final moves = periodStartingSoonAfter(scope.logs, date, today);
    return SheetFrame(
      title: 'Period started',
      subtitle: 'You can change these later.',
      content: [
        fieldLabel(context, 'When did it start?'),
        Wrap(
          spacing: Space.sm,
          runSpacing: 0,
          children: [
            for (final d in quick)
              ChoiceChip(label: Text(relDay(d)), selected: date == d, onSelected: (_) => setState(() => date = d)),
            ChoiceChip(
              avatar: const Icon(Icons.event_outlined, size: 18),
              label: Text(custom ? shortDate(date) : 'Earlier…'),
              selected: custom,
              onSelected: (_) async {
                final d = await pickDay(context, initial: date, help: 'First day of your period');
                if (d != null) setState(() => date = day(d));
              },
            ),
          ],
        ),
        if (moves != null) ...[
          const SizedBox(height: Space.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.swap_horiz, size: 20, color: context.tone.period),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'This moves the start of your ${moves.ongoing ? 'current ' : ''}period from '
                  "${shortDate(moves.start)} to ${shortDate(date)}. It doesn't add a second period.",
                  style: context.type.bodyMedium,
                ),
              ),
            ],
          ),
        ],
        fieldLabel(context, 'Flow that day'),
        ChoiceRow<String>(values: const ['Light', 'Medium', 'Heavy'], selected: flow, label: (v) => v, onSelected: (v) => setState(() => flow = v)),
        const SizedBox(height: Space.sm),
        Text('Only spotting? Use the daily check-in instead. Spotting doesn\'t start a new cycle.',
            style: context.type.bodySmall),
      ],
      action: FilledButton(
        onPressed: busy
            ? null
            : () async {
                try {
                  final change = startPeriod(scope.logs, date, flow, DateTime.now());
                  setState(() => busy = true);
                  final nav = Navigator.of(context);
                  final message = change.summary ?? 'Period start saved for ${shortDate(date)}';
                  if (await scope.apply(context, change, message: message)) nav.pop(true);
                } catch (e) {
                  if (context.mounted) showPeriodError(context, e);
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
        child: Text(moves != null ? 'Change start to ${shortDate(date)}' : 'Save'),
      ),
    );
  }
}

class EndPeriodSheet extends StatefulWidget {
  const EndPeriodSheet({super.key});
  @override
  State<EndPeriodSheet> createState() => _EndPeriodSheetState();
}

class _EndPeriodSheetState extends State<EndPeriodSheet> {
  DateTime? date;
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final current = scope.state.current!;
    final today = day(DateTime.now());
    final quick = [today, today.subtract(const Duration(days: 1))].where((d) => !d.isBefore(current.start)).toList();
    date ??= quick.first;
    final custom = !quick.contains(date);
    return SheetFrame(
      title: 'Period ended',
      subtitle: 'Started ${relDay(current.start).toLowerCase() == 'today' ? 'today' : shortDate(current.start)}. Pick the last day you bled.',
      content: [
        fieldLabel(context, 'Last day'),
        Wrap(
          spacing: Space.sm,
          runSpacing: 0,
          children: [
            for (final d in quick)
              ChoiceChip(label: Text(relDay(d)), selected: date == d, onSelected: (_) => setState(() => date = d)),
            if (current.start.isBefore(today.subtract(const Duration(days: 1))))
              ChoiceChip(
                avatar: const Icon(Icons.event_outlined, size: 18),
                label: Text(custom ? shortDate(date!) : 'Earlier…'),
                selected: custom,
                onSelected: (_) async {
                  final d = await pickDay(context, initial: date, first: current.start, help: 'Last day of your period');
                  if (d != null) setState(() => date = day(d));
                },
              ),
          ],
        ),
      ],
      action: FilledButton(
        onPressed: () async {
          try {
            final change = endPeriod(scope.logs, date!, DateTime.now());
            final nav = Navigator.of(context);
            if (await scope.apply(context, change, message: 'Period end saved')) nav.pop(true);
          } catch (e) {
            if (context.mounted) showPeriodError(context, e);
          }
        },
        child: const Text('Save'),
      ),
    );
  }
}

/// Change a period's dates or remove it.
class EditPeriodSheet extends StatefulWidget {
  final Period period;
  const EditPeriodSheet({super.key, required this.period});
  @override
  State<EditPeriodSheet> createState() => _EditPeriodSheetState();
}

class _EditPeriodSheetState extends State<EditPeriodSheet> {
  late DateTime start = widget.period.start;
  late DateTime? end = widget.period.end;
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final isLatest = scope.state.latest?.start == widget.period.start;
    Widget row(String label, String value, VoidCallback onTap) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: context.type.bodySmall),
      subtitle: Text(value, style: context.type.titleMedium),
      trailing: const Icon(Icons.edit_calendar_outlined),
      onTap: onTap,
    );
    return SheetFrame(
      title: 'Edit period',
      subtitle: widget.period.endInferred ? 'The end date was estimated from the days you logged bleeding.' : null,
      content: [
        row('First day', longDate(start), () async {
          final d = await pickDay(context, initial: start, help: 'First day of this period');
          if (d != null) setState(() => start = day(d));
        }),
        row('Last day', end == null ? 'Still going' : longDate(end!), () async {
          final d = await pickDay(context, initial: end ?? start, first: start, help: 'Last day of this period');
          if (d != null) setState(() => end = day(d));
        }),
        if (isLatest && end != null)
          TextButton(onPressed: () => setState(() => end = null), child: const Text('It\'s still going')),
        const SizedBox(height: Space.sm),
        TextButton.icon(
          icon: const Icon(Icons.delete_outline),
          style: TextButton.styleFrom(foregroundColor: context.tone.inkSoft),
          onPressed: () async {
            final nav = Navigator.of(context);
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Remove this period?'),
                content: const Text('Its start and end markers are removed. Any symptoms and notes you logged on those days stay.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
                  TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
                ],
              ),
            );
            if (ok != true || !context.mounted) return;
            if (await scope.apply(context, deletePeriod(scope.logs, widget.period, DateTime.now()), message: 'Period removed')) nav.pop();
          },
          label: const Text('Remove this period'),
        ),
      ],
      action: FilledButton(
        onPressed: () async {
          try {
            final change = editPeriod(scope.logs, widget.period, start, end, DateTime.now());
            final nav = Navigator.of(context);
            if (await scope.apply(context, change, message: change.summary ?? 'Period updated')) nav.pop();
          } catch (e) {
            if (context.mounted) showPeriodError(context, e);
          }
        },
        child: const Text('Save changes'),
      ),
    );
  }
}

/// Quick keys. Every one is also a tag in the full list (health.dart
/// tagGroups), so quick and detailed logging share one set of keys.
const symptomTags = ['Cramps', 'Fatigue', 'Bloating', 'Headache', 'Breast tenderness', 'Acne', 'Back pain', 'Nausea'];
const moodTags = ['Calm', 'Happy', 'Sad', 'Irritable', 'Anxious', 'Mood swings'];

/// Overall pain, stored in DailyLog.pain (0–10), which the severe-pain
/// prompt and exports read.
const painLevels = {0: 'None', 3: 'Mild', 6: 'Moderate', 9: 'Severe'};
const energyLevels = {1: 'Low', 3: 'Okay', 5: 'High'};

/// The daily check-in. Everything optional; most check-ins are a few taps.
class CheckInSheet extends StatefulWidget {
  final DateTime date;
  const CheckInSheet({super.key, required this.date});
  @override
  State<CheckInSheet> createState() => _CheckInSheetState();
}

int _rank(List<DailyLog> logs, String tag) => logs.where((l) => l.tags.any((t) => canonicalTag(t) == tag)).length;

class _CheckInSheetState extends State<CheckInSheet> {
  DailyLog? log;
  bool startsPeriod = false, noteOpen = false, busy = false;
  final note = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final d = day(widget.date);
    if (log == null) {
      final found = scope.logFor(d);
      log = found == null ? DailyLog(date: dateKey(d)) : DailyLog.fromJson(found.toJson());
      // Normalize legacy symptom aliases so chips stay in sync.
      final normalizedTags = <String>[];
      for (final t in log!.tags) {
        final canon = canonicalTag(t);
        if (!normalizedTags.contains(canon)) normalizedTags.add(canon);
      }
      log!.tags = normalizedTags;
      note.text = log!.notes;
      noteOpen = log!.notes.isNotEmpty;
    }
    final l = log!;
    final inPeriod = scope.state.periods.any((p) => p.contains(d));
    final bleeding = bleedingFlows.contains(l.flow);
    final extraTags = l.tags.where((t) => !symptomTags.contains(t) && !moodTags.contains(t)).length;
    Widget tags(List<String> values) => Wrap(
      spacing: Space.sm,
      runSpacing: 0,
      children: [
        for (final t in values)
          FilterChip(
            label: Text(t),
            selected: l.tags.contains(t),
            onSelected: (v) => setState(() => v ? l.tags.add(t) : l.tags.remove(t)),
          ),
      ],
    );
    return SheetFrame(
      title: relDay(d) == 'Today' ? 'How\'s today?' : relDay(d),
      subtitle: 'Tap what applies. Everything is optional.',
      content: [
        fieldLabel(context, 'Bleeding'),
        FlowPicker(selected: l.flow, onSelected: (v) => setState(() => l.flow = v)),
        if (bleeding && !inPeriod && !l.periodStart && !isPregnant(scope.settings))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('This is the first day of my period'),
            value: startsPeriod,
            onChanged: (v) => setState(() => startsPeriod = v),
          ),
        fieldLabel(context, 'Pain'),
        ChoiceRow<int>(
          values: painLevels.keys.toList(),
          selected: painLevels.containsKey(l.pain) ? l.pain : null,
          label: (v) => painLevels[v]!,
          onSelected: (v) => setState(() => l.pain = v),
        ),
        fieldLabel(context, 'Body'),
        tags([...symptomTags]..sort((a, b) => _rank(scope.logs, b).compareTo(_rank(scope.logs, a)))),
        fieldLabel(context, 'Mood'),
        tags(moodTags),
        fieldLabel(context, 'Energy'),
        ChoiceRow<int>(
          values: energyLevels.keys.toList(),
          selected: (l.measures['energy'] as num?)?.round(),
          label: (v) => energyLevels[v]!,
          onSelected: (v) => setState(() {
            if (l.measures['energy'] == v) {
              l.measures.remove('energy');
            } else {
              l.measures['energy'] = v;
            }
          }),
        ),
        if (scope.showFertility) ...[
          fieldLabel(context, 'Ovulation test (LH)'),
          ChoiceRow<String>(
            values: const ['negative', 'positive'],
            selected: lhResult(l),
            label: (v) => v == 'positive' ? 'Positive' : 'Negative',
            onSelected: (v) => setState(() {
              setLhResult(l, lhResult(l) == v ? null : v);
            }),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              'Optional. A positive test usually means ovulation within about a day and a half. SheCare uses it for this cycle\'s fertile window and, over a few cycles, to learn your own timing.',
              style: context.type.bodySmall,
            ),
          ),
        ],
        const SizedBox(height: Space.lg),
        if (noteOpen)
          TextField(
            controller: note,
            maxLines: 3,
            maxLength: 4000,
            decoration: const InputDecoration(hintText: 'A note for yourself'),
          )
        else
          TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => noteOpen = true),
            icon: const Icon(Icons.edit_note),
            label: const Text('Add a note'),
          ),
        TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: context.tone.inkSoft),
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdvancedLog(log: l, vault: scope.vault)));
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.tune),
          label: Text('More details${extraTags > 0 ? ' · $extraTags more logged' : ': temperature, sleep, your own tags'}'),
        ),
      ],
      action: FilledButton(
        onPressed: busy
            ? null
            : () async {
                setState(() => busy = true);
                l.notes = note.text.trim();
                final nav = Navigator.of(context);
                Change change = Change([l]);
                if (startsPeriod) {
                  try {
                    final s = startPeriod(scope.logs, d, l.flow, DateTime.now());
                    final start = s.save.firstWhere((x) => x.date == l.date)..periodStart = true;
                    l.periodStart = start.periodStart;
                    change = Change([...s.save.where((x) => x.date != l.date), l], s.delete, s.summary);
                  } catch (e) {
                    if (context.mounted) showPeriodError(context, e);
                    setState(() => busy = false);
                    return;
                  }
                } else if (isEmptyDailyLog(l)) {
                  final existed = scope.logFor(d) != null;
                  change = Change(const [], existed ? [l.date] : const []);
                }
                if (!context.mounted) return;
                final ok = await scope.apply(
                  context,
                  change,
                  message: change.summary ?? (change.save.isEmpty && change.delete.isNotEmpty ? 'Check-in cleared' : 'Check-in saved'),
                );
                if (ok) {
                  nav.pop(true);
                } else if (mounted) {
                  setState(() => busy = false);
                }
              },
        child: const Text('Save'),
      ),
    );
  }
}
