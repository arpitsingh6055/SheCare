// Period recall: a direct-manipulation, multi-month picker used in onboarding
// and any time later ("Add past periods"). Tap a first day, tap a last day.
// Forgot the last day? A "usually lasts" chip fills it in, flagged as
// estimated. Each period added re-runs the real cycle engine and shows how
// much the estimate window narrows.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../cycle_engine.dart';
import '../domain.dart';
import '../insights.dart';
import '../period_actions.dart';
import 'art.dart';
import 'scope.dart';
import 'tokens.dart';

const maxRecallMonths = 12;

/// What the engine says the estimate would be with these periods.
class RecallPreview {
  final int? windowDays;
  final DateTime? expected;
  final int cycles;
  const RecallPreview(this.windowDays, this.expected, this.cycles);

  static RecallPreview of(List<RecalledPeriod> periods, int? usualDays, DateTime today, {List<DailyLog> existing = const []}) {
    final logs = [...existing, ...recallLogs(periods, usualDays, today, existing: existing)];
    final byDate = <String, DailyLog>{for (final l in logs) l.date: l};
    final s = cycleState(byDate.values.toList(), today);
    final e = s.estimate;
    if (e == null) return RecallPreview(null, null, s.used.length);
    return RecallPreview(e.latest.difference(e.earliest).inDays + 1, e.expected, e.usedCycles);
  }
}

/// The recall grid plus live payoff. Controlled: the parent keeps [periods].
class PeriodRecall extends StatefulWidget {
  final List<RecalledPeriod> periods;
  final int? usualDays;
  final ValueChanged<List<RecalledPeriod>> onChanged;
  final ValueChanged<int?> onUsualDays;
  final List<DailyLog> existing;
  const PeriodRecall({
    super.key,
    required this.periods,
    required this.usualDays,
    required this.onChanged,
    required this.onUsualDays,
    this.existing = const [],
  });
  @override
  State<PeriodRecall> createState() => _PeriodRecallState();
}

class _PeriodRecallState extends State<PeriodRecall> {
  int months = 2;
  String? message;

  DateTime get today => day(DateTime.now());

  void tap(DateTime d) {
    final (next, why) = recallTap(widget.periods, d, widget.usualDays, today);
    HapticFeedback.selectionClick();
    setState(() => message = why);
    if (why == null) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final ps = widget.periods;
    final open = ps.where((p) => p.end == null).toList();
    final n = ps.length;
    final nudge = n == 0
        ? 'Tap the first day of your last period. Then tap its last day, if you remember it.'
        : open.isNotEmpty && open.last == ps.last
        ? 'Now tap the last day of that period, or choose how long periods usually last below.'
        : n == 1
        ? 'Remember the one before? A second period makes your estimate noticeably more personal.'
        : n < 3
        ? 'Great. One or two more, if you remember them, sharpens it further.'
        : 'Lovely. Add more from earlier months only if you\'re sure of them.';
    final first = DateTime.utc(today.year, today.month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: _Payoff(periods: ps, usualDays: widget.usualDays, existing: widget.existing),
        ),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: Semantics(
            liveRegion: true,
            child: Text(
              message ?? nudge,
              style: context.type.bodyMedium?.copyWith(color: message != null ? Theme.of(context).colorScheme.error : t.inkSoft),
            ),
          ),
        ),
        if (ps.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Wrap(
              spacing: Space.sm,
              runSpacing: 0,
              children: [
                for (final p in ps.reversed)
                  InputChip(
                    avatar: Icon(p.end == null ? Icons.water_drop_outlined : Icons.water_drop, size: 18, color: t.period),
                    label: Text(p.end == null
                        ? '${DateFormat.MMMd().format(p.start)}${widget.usualDays == null ? '' : ' · ~${widget.usualDays} days'}'
                        : '${DateFormat.MMMd().format(p.start)} – ${DateFormat.MMMd().format(p.end!)}'),
                    deleteButtonTooltipMessage: 'Remove this period',
                    onDeleted: () => widget.onChanged([...ps]..remove(p)),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.md),
        for (var i = 0; i < months; i++)
          _RecallMonth(
            month: DateTime.utc(first.year, first.month - i),
            periods: ps,
            usualDays: widget.usualDays,
            existing: widget.existing,
            onTap: tap,
          ),
        if (months <= maxRecallMonths)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.history),
              onPressed: () => setState(() => months = (months + 2).clamp(1, maxRecallMonths + 1)),
              label: Text(n >= 2 ? 'Add more if you remember' : 'Show earlier months'),
            ),
          ),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: Text('How long do periods usually last?', style: context.type.titleMedium),
        ),
        const SizedBox(height: Space.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: Wrap(
            spacing: Space.sm,
            runSpacing: 0,
            children: [
              for (final d in [3, 4, 5, 6, 7, 8])
                ChoiceChip(
                  label: Text('$d days'),
                  selected: widget.usualDays == d,
                  onSelected: (_) => widget.onUsualDays(d),
                ),
              ChoiceChip(label: const Text('Not sure'), selected: widget.usualDays == null, onSelected: (_) => widget.onUsualDays(null)),
            ],
          ),
        ),
        const SizedBox(height: Space.xs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: Text(
            'Only fills in periods where you didn\'t tap a last day. Those ends are marked as estimated and aren\'t counted in your period-length stats.',
            style: context.type.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Live payoff from the real engine: the window in days and the next date.
class _Payoff extends StatelessWidget {
  final List<RecalledPeriod> periods;
  final int? usualDays;
  final List<DailyLog> existing;
  const _Payoff({required this.periods, required this.usualDays, required this.existing});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final today = day(DateTime.now());
    final now = RecallPreview.of(periods, usualDays, today, existing: existing);
    final baseline = RecallPreview.of(const [], usualDays, today);
    // "Before" for the newest change: the same list without its earliest period.
    final prev = periods.length < 2
        ? null
        : RecallPreview.of(([...periods]..sort((a, b) => a.start.compareTo(b.start))).sublist(1), usualDays, today, existing: existing);
    final w = now.windowDays;
    final widest = 11.0;
    final label = periods.isEmpty && existing.isEmpty
        ? 'Your first estimate appears here'
        : w == null
        ? 'Your cycles vary a lot, so no single window is shown'
        : 'Next period around ${DateFormat.MMMd().format(now.expected!)}';
    final sub = w == null
        ? (periods.isEmpty ? 'Each period you add makes the window narrower.' : 'That\'s honest, not a failure. Insights will show your range.')
        : prev?.windowDays != null && prev!.windowDays! > w
        ? 'Window narrowed from ${prev.windowDays} to $w days'
        : '$w-day window${now.cycles == 0 ? ', based on a typical cycle' : ' from ${now.cycles} cycle${now.cycles == 1 ? '' : 's'}'}';
    return Panel(
      padding: const EdgeInsets.all(Space.lg),
      semanticLabel: '$label. $sub',
      child: Row(
        children: [
          Illustration(Art.recall, size: 64),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: context.type.titleMedium),
                const SizedBox(height: 2),
                Text(sub, style: context.type.bodySmall),
                const SizedBox(height: Space.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  child: SizedBox(
                    height: 8,
                    child: LayoutBuilder(
                      builder: (_, box) => Stack(
                        children: [
                          Container(color: t.raised),
                          AnimatedContainer(
                            duration: Motion.of(context, Motion.long),
                            curve: Motion.enter,
                            width: box.maxWidth * ((w ?? (baseline.windowDays ?? 11)) / widest).clamp(.15, 1.0),
                            decoration: BoxDecoration(
                              color: w == null ? t.inkSoft.withValues(alpha: .3) : t.period.withValues(alpha: periods.isEmpty ? .35 : .85),
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecallMonth extends StatelessWidget {
  final DateTime month;
  final List<RecalledPeriod> periods;
  final int? usualDays;
  final List<DailyLog> existing;
  final ValueChanged<DateTime> onTap;
  const _RecallMonth({required this.month, required this.periods, required this.usualDays, required this.existing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final today = day(DateTime.now());
    final days = DateTime.utc(month.year, month.month + 1, 0).day;
    final lead = blanksBefore(context, month);
    final logged = periodDays(existing, today);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.sm, Space.md, Space.sm, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Semantics(header: true, child: Text(DateFormat.yMMMM().format(month), style: context.type.headlineSmall)),
          ),
          const SizedBox(height: Space.sm),
          const WeekdayRow(),
          const SizedBox(height: Space.xs),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisExtent: 50),
            itemCount: lead + days,
            itemBuilder: (context, i) {
              if (i < lead) return const SizedBox.shrink();
              final d = DateTime.utc(month.year, month.month, i - lead + 1);
              return RecallDay(
                date: d,
                kind: recallKind(d, periods, usualDays, logged),
                today: d == today,
                future: d.isAfter(today),
                onTap: () => onTap(d),
              );
            },
          ),
        ],
      ),
    );
  }
}

enum RecallKind { none, start, confirmed, end, estimated, logged }

RecallKind recallKind(DateTime d, List<RecalledPeriod> periods, int? usualDays, Set<DateTime> logged) {
  for (final p in periods) {
    if (d == p.start) return RecallKind.start;
    if (p.end != null) {
      if (d == p.end) return RecallKind.end;
      if (d.isAfter(p.start) && d.isBefore(p.end!)) return RecallKind.confirmed;
    } else if (usualDays != null && d.isAfter(p.start) && d.difference(p.start).inDays < usualDays) {
      return RecallKind.estimated;
    }
  }
  if (logged.contains(d)) return RecallKind.logged;
  return RecallKind.none;
}

class RecallDay extends StatelessWidget {
  final DateTime date;
  final RecallKind kind;
  final bool today, future;
  final VoidCallback onTap;
  const RecallDay({super.key, required this.date, required this.kind, required this.today, required this.future, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final solid = kind == RecallKind.start || kind == RecallKind.end || kind == RecallKind.confirmed;
    final label = [
      DateFormat.MMMMEEEEd().format(date),
      if (today) 'today',
      switch (kind) {
        RecallKind.start => 'first day of a period',
        RecallKind.end => 'last day of a period',
        RecallKind.confirmed => 'period day',
        RecallKind.estimated => 'estimated period day',
        RecallKind.logged => 'period already logged',
        RecallKind.none => '',
      },
    ].where((s) => s.isNotEmpty).join(', ');
    final fg = future
        ? t.inkSoft.withValues(alpha: .45)
        : solid
        ? t.onPeriod
        : t.ink;
    return Semantics(
      button: !future,
      enabled: !future,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: future || kind == RecallKind.logged ? null : onTap,
        child: Center(
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.short),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: solid
                  ? t.period
                  : kind == RecallKind.estimated
                  ? t.periodSoft
                  : kind == RecallKind.logged
                  ? t.periodSoft.withValues(alpha: .6)
                  : null,
              border: kind == RecallKind.estimated
                  ? Border.all(color: t.predicted, width: 1.5)
                  : today
                  ? Border.all(color: t.ink, width: 1.5)
                  : null,
            ),
            alignment: Alignment.center,
            child: Text(
              '${date.day}',
              style: TextStyle(
                fontFamily: sans,
                fontSize: 16,
                fontWeight: solid || today ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Add past periods" any time later, from Today or Calendar.
class RecallPage extends StatefulWidget {
  const RecallPage({super.key});
  @override
  State<RecallPage> createState() => _RecallPageState();
}

class _RecallPageState extends State<RecallPage> {
  List<RecalledPeriod> periods = [];
  int? usual;
  bool busy = false, ready = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!ready) {
      usual = periodLength(scope.state)?.typical ?? 5;
      ready = true;
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(leading: const CloseButton()),
      body: Atmosphere(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: Space.xl),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
                      child: Semantics(header: true, child: Text('Add past periods', style: context.type.headlineLarge)),
                    ),
                    PeriodRecall(
                      periods: periods,
                      usualDays: usual,
                      existing: scope.logs,
                      onChanged: (p) => setState(() => periods = p),
                      onUsualDays: (d) => setState(() => usual = d),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: periods.isEmpty || busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            final nav = Navigator.of(context);
                            final logs = recallLogs(periods, usual, DateTime.now(), existing: scope.logs);
                            final ok = await scope.apply(
                              context,
                              Change(logs),
                              message: periods.length == 1 ? 'Period added' : '${periods.length} periods added',
                            );
                            if (ok) nav.pop(true);
                            if (mounted) setState(() => busy = false);
                          },
                    child: Text(periods.isEmpty ? 'Tap days to add a period' : 'Save ${periods.length} period${periods.length == 1 ? '' : 's'}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
