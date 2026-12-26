// Today: the date and a one-week strip, then one card that answers the
// question people open the app with: which day it is (inside the ring), when
// the next period is likely, and the one thing to do now. One-tap logging
// follows. Recorded bleeding is a solid arc; everything estimated is drawn as
// separate, lighter day blocks. Every quick tap saves with Undo.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../cycle_engine.dart';
import '../domain.dart';
import '../health.dart';
import '../insights.dart';
import '../modes.dart';
import '../period_actions.dart';
import 'art.dart';
import 'recall.dart';
import 'scope.dart';
import 'sheets.dart';
import 'tokens.dart';

class TodayView extends StatelessWidget {
  final VoidCallback? onOpenCalendar;
  const TodayView({super.key, this.onOpenCalendar});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.state;
    final today = day(DateTime.now());
    final e = s.estimate;
    final fertileToday = scope.showFertility &&
        e != null &&
        !e.fertilitySuppressed &&
        s.current == null &&
        s.status != Status.late &&
        !today.isBefore(e.fertileStart) &&
        !today.isAfter(e.fertileEnd);
    final prompts = healthPrompts(scope.logs, scope.settings, DateTime.now());
    final header = <Widget>[
      const _Header(),
      const SizedBox(height: Space.md),
    ];
    if (isPregnant(scope.settings)) return _PregnancyToday(prompts: prompts, header: header);

    final children = <Widget>[...header, _WeekStrip(onOpenCalendar: onOpenCalendar), const SizedBox(height: Space.md)];
    if (s.status == Status.empty) {
      children.add(const _EmptyHero());
    } else {
      children.add(_Staggered(index: 0, child: CycleDial(state: s, showFertility: scope.showFertility)));
      if (fertileToday) children.addAll([const SizedBox(height: Space.md), _FertileNote(fromTest: e.lhPositive != null)]);
      if (s.status == Status.late) children.addAll([const SizedBox(height: Space.md), _LateCard(state: s)]);
    }
    children.addAll([const SizedBox(height: Space.md), const _Staggered(index: 1, child: QuickLog())]);
    if (prompts.isNotEmpty) children.addAll([const SizedBox(height: Space.md), _PromptLink(prompt: prompts.first)]);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.md, Space.lg + 4, navClearance),
      children: children,
    );
  }
}

/// Cards fade up one after another on first show (not under reduced motion).
class _Staggered extends StatelessWidget {
  final int index;
  final Widget child;
  const _Staggered({required this.index, required this.child});
  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + index * 110),
      curve: Interval(index * .18, 1, curve: Curves.easeOutCubic),
      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: c)),
      child: child,
    );
  }
}

/// A greeting with no name (nothing personal is stored), the date and the
/// brand mark, on one line.
class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final part = now.hour < 12 ? 'morning' : now.hour < 17 ? 'afternoon' : 'evening';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Good $part', style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft, height: 1.3)),
              Semantics(
                header: true,
                child: Text(DateFormat('EEEE, MMMM d').format(now), style: context.type.headlineSmall),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.md),
        const BrandMark(size: 36),
      ],
    );
  }
}

enum _DayKind { plain, period, predicted, fertile }

/// Three days back, today, three days ahead. Recorded period days are solid
/// magenta; the estimated window is hatched; estimated fertile days are a
/// lilac tint; today is solid black. The whole strip opens Calendar, where
/// each day can be read and edited.
class _WeekStrip extends StatelessWidget {
  final VoidCallback? onOpenCalendar;
  const _WeekStrip({required this.onOpenCalendar});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.state;
    final e = s.estimate;
    final today = day(DateTime.now());
    final days = [for (var i = -3; i <= 3; i++) DateTime.utc(today.year, today.month, today.day + i)];
    final fertility = scope.showFertility && e != null && !e.fertilitySuppressed && s.status != Status.late && s.current == null;
    _DayKind kind(DateTime d) {
      if (!d.isAfter(today) && s.periods.any((p) => p.contains(d))) return _DayKind.period;
      if (e != null && s.current == null && d.isAfter(today) && !d.isBefore(e.earliest) && !d.isAfter(e.latest)) return _DayKind.predicted;
      if (fertility && d.isAfter(today.subtract(const Duration(days: 1))) && !d.isBefore(e.fertileStart) && !d.isAfter(e.fertileEnd)) {
        return _DayKind.fertile;
      }
      return _DayKind.plain;
    }

    final logged = scope.logFor(today) != null;
    return Semantics(
      button: true,
      label: 'This week. Open calendar',
      onTap: onOpenCalendar,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onOpenCalendar,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.25,
          child: Row(
            children: [
              for (final d in days)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        DateFormat('E').format(d),
                        style: context.type.labelSmall?.copyWith(
                          color: d == today ? context.tone.ink : context.tone.inkSoft,
                          fontWeight: d == today ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _DayPill(date: d, kind: kind(d), today: d == today, logged: d == today && logged),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  final DateTime date;
  final _DayKind kind;
  final bool today, logged;
  const _DayPill({required this.date, required this.kind, required this.today, required this.logged});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final (Color fill, Color fg) = today
        ? (t.action, t.onAction)
        : switch (kind) {
            _DayKind.period => (t.period, t.onPeriod),
            _DayKind.predicted => (t.periodSoft, t.ink),
            _DayKind.fertile => (t.fertileSoft, t.ink),
            _DayKind.plain => (t.dark ? Colors.white.withValues(alpha: .07) : Colors.white.withValues(alpha: .62), t.ink),
          };
    return SizedBox.square(
      dimension: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PillPainter(fill, kind == _DayKind.predicted && !today ? t.predicted : null, t.dark ? null : t.line),
              child: Center(
                child: Text(
                  '${date.day}',
                  style: TextStyle(fontFamily: sans, fontSize: 14, fontWeight: today ? FontWeight.w700 : FontWeight.w500, color: fg),
                ),
              ),
            ),
          ),
          if (logged)
            Positioned(
              right: -3,
              top: -3,
              child: Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(color: t.card, shape: BoxShape.circle, border: Border.all(color: t.action, width: 1.4)),
                child: Icon(Icons.check, size: 11, color: t.ink),
              ),
            ),
        ],
      ),
    );
  }
}

/// A day circle; [hatch] draws the diagonal stripes used for estimates.
class _PillPainter extends CustomPainter {
  final Color fill;
  final Color? hatch, edge;
  _PillPainter(this.fill, this.hatch, this.edge);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = fill);
    if (hatch != null) {
      canvas.save();
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
      final p = Paint()
        ..color = hatch!.withValues(alpha: .35)
        ..strokeWidth = 1.4;
      for (var x = -size.width; x < size.width * 2; x += 6) {
        canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
      }
      canvas.restore();
      canvas.drawCircle(
        c,
        r - .8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = hatch!,
      );
    } else if (edge != null && fill.a < 1) {
      canvas.drawCircle(
        c,
        r - .5,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge!.withValues(alpha: .7),
      );
    }
  }

  @override
  bool shouldRepaint(_PillPainter o) => o.fill != fill || o.hatch != hatch || o.edge != edge;
}

/// The hero card: the cycle ring with the day in its centre, the next-period
/// answer directly below it, and the action for right now.
class CycleDial extends StatelessWidget {
  final CycleState state;
  final bool showFertility;
  const CycleDial({super.key, required this.state, required this.showFertility});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final e = s.estimate;
    final t = context.tone;
    final latest = s.latest!;
    final cycleDay = s.cycleDay!;
    final onPeriod = s.status == Status.onPeriod;
    final fertility = showFertility && e != null && !e.fertilitySuppressed && s.status != Status.late;
    final sem = [
      '${onPeriod ? 'Period' : 'Cycle'} day $cycleDay',
      if (e != null) 'next period estimated between ${shortDate(e.earliest)} and ${shortDate(e.latest)}',
      if (fertility) 'fertile window estimated between ${shortDate(e.fertileStart)} and ${shortDate(e.fertileEnd)}',
    ].join(', ');
    int idx(DateTime d) => d.difference(latest.start).inDays + 1;
    final total = math.max(cycleDay, e == null ? defaultCycleLength : idx(e.latest));
    // Short phones get a smaller ring so the action stays on the first screen.
    final short = MediaQuery.sizeOf(context).height < 720;
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.lg + 4, Space.lg + 4, Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: sem,
            excludeSemantics: true,
            // The day number sits inside the ring: past 1.3x it would run into it.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: LayoutBuilder(
                builder: (context, box) {
                  final ring = math.min(box.maxWidth - Space.lg, short ? 184.0 : 236.0);
                  return Column(
                    children: [
                      // The ring is open at the bottom; crop the empty part.
                      ClipRect(
                        child: Align(
                          alignment: Alignment.topCenter,
                          heightFactor: .88,
                          child: SizedBox.square(
                            dimension: ring,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Positioned.fill(
                                  child: _RingSweep(
                                    builder: (p) => CustomPaint(
                                      painter: _RingPainter(
                                        tone: t,
                                        total: total,
                                        cycleDay: cycleDay,
                                        lastBleed: latest.end == null ? cycleDay : idx(latest.end!),
                                        window: e == null ? null : (idx(e.earliest), idx(e.latest)),
                                        fertile: fertility ? (idx(e.fertileStart), idx(e.fertileEnd)) : null,
                                        progress: p,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: ring * .62,
                                  height: ring * .62,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        onPeriod ? 'PERIOD DAY' : 'CYCLE DAY',
                                        style: context.type.labelSmall?.copyWith(letterSpacing: 1),
                                      ),
                                      Text(
                                        '$cycleDay',
                                        style: context.type.displayLarge?.copyWith(
                                          fontSize: short ? 52 : 68,
                                          height: 1.08,
                                          color: onPeriod ? t.period : t.ink,
                                        ),
                                      ),
                                      Text(
                                        onPeriod
                                            ? 'started ${relDay(latest.start) == 'Today' ? 'today' : shortDate(latest.start)}'
                                            : e == null
                                            ? 'since ${shortDate(latest.start)}'
                                            : s.status == Status.late
                                            ? 'usually ${e.cycleLength}'
                                            : 'of about ${e.cycleLength}',
                                        style: context.type.bodySmall,
                                      ),
                                    ],
                                  ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: Space.md,
                        runSpacing: Space.xs,
                        children: [
                          LegendDot(color: t.periodVivid, label: 'Period'),
                          if (fertility) LegendDot(color: t.fertileVivid, label: 'Fertile (est.)', hollow: true),
                          if (e != null) LegendDot(color: t.periodVivid, label: 'Next (est.)', hollow: true),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          SizedBox(height: short ? Space.xs : Space.md),
          _NextPeriod(state: s),
          SizedBox(height: short ? Space.sm : Space.md),
          _PrimaryAction(state: s),
        ],
      ),
    );
  }
}

/// Runs the ring sweep once on first build (instant under reduced motion).
class _RingSweep extends StatelessWidget {
  final Widget Function(double progress) builder;
  const _RingSweep({required this.builder});
  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return builder(1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.long,
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => builder(v),
    );
  }
}

/// One block per day around 270°. Recorded bleeding is a single unbroken arc;
/// every other day is its own block, so an estimate never looks as certain as
/// a record, with or without colour.
class _RingPainter extends CustomPainter {
  final Tone tone;
  final int total, cycleDay, lastBleed;
  final (int, int)? window, fertile;
  final double progress;
  _RingPainter({
    required this.tone,
    required this.total,
    required this.cycleDay,
    required this.lastBleed,
    required this.window,
    required this.fertile,
    required this.progress,
  });

  static const start = math.pi * .75; // 7:30, the gap sits at the bottom
  static const sweep = math.pi * 1.5; // 270°

  @override
  void paint(Canvas canvas, Size size) {
    final t = tone;
    final c = size.center(Offset.zero);
    final w = size.width * .082;
    final r = size.width / 2 - w / 2 - 6;
    final per = sweep / total;
    final visible = sweep * progress;
    final slot = per * r;
    final gap = math.min(3.0, slot * .28);
    bool within((int, int)? x, int d) => x != null && d >= x.$1 && d <= x.$2;

    for (var d = math.min(lastBleed, total) + 1; d <= total; d++) {
      final mid = (d - .5) * per;
      if (mid > visible) break;
      final color = within(window, d)
          ? t.periodVivid.withValues(alpha: t.dark ? .62 : .5)
          : within(fertile, d)
          ? t.fertileVivid.withValues(alpha: t.dark ? .7 : .55)
          : t.rest;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(start + mid);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(r, 0), width: w, height: slot - gap),
          Radius.circular(math.min(4, (slot - gap) / 2)),
        ),
        Paint()..color = color,
      );
      canvas.restore();
    }

    // Recorded bleeding.
    final cap = (w / 2) / r;
    final bleed = math.min(math.min(lastBleed, total) * per, visible) - cap * 2;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      start + cap,
      math.max(.001, bleed),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = w
        ..color = t.periodVivid,
    );

    // Today.
    final a = math.min((cycleDay - .5) * per, visible);
    final k = c + Offset(math.cos(start + a), math.sin(start + a)) * r;
    canvas.drawCircle(k, w * .5 + 5, Paint()..color = t.card);
    canvas.drawCircle(k, w * .5 + 3, Paint()..color = t.ink);
    canvas.drawCircle(k, w * .5 - 2, Paint()..color = t.card);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.tone.brightness != tone.brightness ||
      o.total != total ||
      o.cycleDay != cycleDay ||
      o.lastBleed != lastBleed ||
      o.window != window ||
      o.fertile != fertile ||
      o.progress != progress;
}

class _EmptyHero extends StatelessWidget {
  const _EmptyHero();
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: EmojiDisc(Emoji.calendar, size: 150)),
          const SizedBox(height: Space.lg),
          Text('Your cycle starts here', style: context.type.headlineLarge),
          const SizedBox(height: Space.sm),
          Text(
            'Add the periods you remember and SheCare will show your cycle day and an estimate of the next one. Even one helps.',
            style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft),
          ),
          const SizedBox(height: Space.xl),
          FilledButton(onPressed: () => openRecall(context), child: const Text('Add past periods')),
          const SizedBox(height: Space.sm),
          OutlinedButton(onPressed: () => startToday(context, scope), child: const Text('My period started today')),
        ],
      ),
    );
  }
}

Future<void> openRecall(BuildContext context) {
  final scope = AppScope.of(context);
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => AppScope(
      logs: scope.logs,
      settings: scope.settings,
      vault: scope.vault,
      refresh: scope.refresh,
      lock: scope.lock,
      child: const RecallPage(),
    ),
  ));
}

/// One tap: a period starting today, with today's flow if one was logged.
Future<void> startToday(BuildContext context, AppScope scope) async {
  final today = day(DateTime.now());
  final flow = scope.logFor(today)?.flow;
  try {
    final change = startPeriod(scope.logs, today, bleedingFlows.contains(flow) ? flow! : 'Medium', DateTime.now());
    HapticFeedback.mediumImpact();
    await scope.apply(context, change, message: change.summary ?? 'Period started today');
  } catch (e) {
    if (context.mounted) showPeriodError(context, e);
  }
}

class _PrimaryAction extends StatelessWidget {
  final CycleState state;
  const _PrimaryAction({required this.state});
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final current = state.current;
    if (current != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: () async {
              try {
                final change = endPeriod(scope.logs, DateTime.now(), DateTime.now());
                HapticFeedback.mediumImpact();
                await scope.apply(context, change, message: 'Period ended today');
              } catch (e) {
                if (context.mounted) showPeriodError(context, e);
              }
            },
            child: const Text('Period ended today'),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(onPressed: () => openSheet<bool>(context, const EndPeriodSheet()), child: const Text('Ended earlier?')),
              TextButton(onPressed: () => openSheet<void>(context, EditPeriodSheet(period: current)), child: const Text('Change start date')),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(onPressed: () => startToday(context, scope), child: const Text('Period started today')),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(onPressed: () => openSheet<bool>(context, const StartPeriodSheet()), child: const Text('Started another day?')),
            TextButton(onPressed: () => openRecall(context), child: const Text('Add past periods')),
          ],
        ),
      ],
    );
  }
}

class _NextPeriod extends StatelessWidget {
  final CycleState state;
  const _NextPeriod({required this.state});
  @override
  Widget build(BuildContext context) {
    final e = state.estimate;
    String headline;
    String? detail;
    switch (state.status) {
      case Status.onPeriod:
        final usual = periodLength(state);
        headline = usual == null ? 'Take it gently today' : 'Periods usually last ${usual.typical} days for you';
        detail = e == null ? null : 'Next period estimated around ${shortDate(e.expected)}';
      case Status.between:
        final n = state.daysUntil!;
        headline = n == 1 ? 'Next period in about 1 day' : 'Next period in about $n days';
        detail = 'Could start ${shortDate(e!.earliest)} – ${shortDate(e.latest)}';
      case Status.dueNow:
        headline = 'Your period could start any day';
        detail = 'Estimated ${shortDate(e!.earliest)} – ${shortDate(e.latest)}';
      case Status.late:
        final n = state.daysLate!;
        headline = 'No new period logged yet';
        detail = 'The estimated window ended ${n == 1 ? 'yesterday' : '$n days ago'}.';
      case Status.noEstimate:
        headline = state.paused ? 'Estimates are paused' : 'No single date right now';
        detail = state.paused
            ? 'Your life situation can change bleeding patterns, so dates aren\'t estimated.'
            : 'Your recorded cycle lengths have varied a lot, so one date wouldn\'t be honest.';
      case Status.empty:
        headline = '';
    }
    return Semantics(
      button: true,
      onTapHint: 'how this estimate works',
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: () => openSheet<void>(context, const EstimateExplainer()),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Column(
            children: [
              Text(
                headline,
                textAlign: TextAlign.center,
                // One size down on 360 dp phones keeps the answer on one line.
                style: context.type.headlineMedium?.copyWith(fontSize: MediaQuery.sizeOf(context).width < 380 ? 21 : 23),
              ),
              if (detail != null) ...[
                const SizedBox(height: 2),
                Text(detail, textAlign: TextAlign.center, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
              ],
              const SizedBox(height: Space.sm),
              EstimateTag(
                icon: Icons.info_outline,
                label: e == null
                    ? 'Why?'
                    : switch (e.basis) {
                        Basis.typical => 'Typical $defaultCycleLength-day cycle',
                        Basis.early => 'From ${e.usedCycles} cycle${e.usedCycles == 1 ? '' : 's'}',
                        Basis.personal => 'From your last ${e.usedCycles} cycles',
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Late-period reassurance, with a warm cup rather than an alarm.
class _LateCard extends StatelessWidget {
  final CycleState state;
  const _LateCard({required this.state});
  @override
  Widget build(BuildContext context) => Panel(
    color: context.tone.tiles[2],
    padding: const EdgeInsets.all(Space.lg),
    onTap: () => openSheet<void>(context, const EstimateExplainer()),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const EmojiArt(Emoji.teacup, size: 56),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Late is common', style: context.type.titleMedium),
              const SizedBox(height: 2),
              Text(
                'Stress, illness, travel or sleep changes can all shift a period. Tap for more.',
                style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// One-tap logging for today. Flow and your most-used symptoms save as you
/// tap (with Undo); "More" opens the full check-in with the same keys.
class QuickLog extends StatelessWidget {
  const QuickLog({super.key});

  static List<String> topSymptoms(List<DailyLog> logs, {int n = 6}) {
    final counts = <String, int>{};
    for (final l in logs) {
      for (final t in l.tags) {
        final c = canonicalTag(t);
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    final ranked = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return [...ranked, ...symptomTags.where((t) => !ranked.contains(t))].take(n).toList();
  }

  Future<void> save(BuildContext context, AppScope scope, void Function(DailyLog) edit, String message) async {
    final today = day(DateTime.now());
    final found = scope.logFor(today);
    final l = found == null ? DailyLog(date: dateKey(today)) : DailyLog.fromJson(found.toJson());
    edit(l);
    HapticFeedback.selectionClick();
    final change = isEmptyDailyLog(l) ? Change(const [], found == null ? const [] : [l.date]) : Change([l]);
    await scope.apply(context, change, message: message);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final t = context.tone;
    final today = day(DateTime.now());
    final log = scope.logFor(today);
    final flow = log?.flow ?? 'None';
    final tags = (log?.tags ?? const <String>[]).map(canonicalTag).toSet();
    final inPeriod = scope.state.periods.any((p) => p.contains(today));
    final top = topSymptoms(scope.logs);
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Semantics(header: true, child: Text('Today\'s log', style: context.type.headlineSmall))),
              if (log != null) Icon(Icons.check_circle, size: 20, color: t.fertile),
            ],
          ),
          const SizedBox(height: 2),
          Text('Tap to save. Undo is always one tap away.', style: context.type.bodySmall),
          const SizedBox(height: Space.md),
          Text('Bleeding', style: context.type.titleSmall),
          const SizedBox(height: Space.sm),
          FlowPicker(
            selected: log == null ? null : flow,
            onSelected: (f) async {
              await save(context, scope, (l) => l.flow = f, f == 'None' ? 'No bleeding today' : f == 'Spotting' ? 'Spotting saved' : '$f flow saved');
              if (!context.mounted) return;
              if (bleedingFlows.contains(f) && !inPeriod && !isPregnant(scope.settings)) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(
                    content: Text('$f flow saved. Is this a new period?'),
                    duration: const Duration(seconds: 8),
                    persist: false,
                    action: SnackBarAction(label: 'Start period', onPressed: () => startToday(context, AppScope.of(context))),
                  ));
              }
            },
          ),
          const SizedBox(height: Space.md),
          Text('How you feel', style: context.type.titleSmall),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: 0,
            children: [
              for (final tag in top)
                FilterChip(
                  label: Text(tag),
                  selected: tags.contains(tag),
                  onSelected: (v) => save(
                    context,
                    scope,
                    (l) => v ? (l.tags.any((x) => canonicalTag(x) == tag) ? null : l.tags.add(tag)) : l.tags.removeWhere((x) => canonicalTag(x) == tag),
                    v ? '$tag logged' : '$tag removed',
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: Space.sm)),
              onPressed: () => openSheet<bool>(context, CheckInSheet(date: today)),
              icon: const Icon(Icons.add_circle_outline, size: 20),
              label: const Text('Mood, energy, pain and notes'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PregnancyToday extends StatelessWidget {
  final List<HealthPrompt> prompts;
  final List<Widget> header;
  const _PregnancyToday({required this.prompts, required this.header});
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final preg = pregnancyInfo(scope.settings, DateTime.now());
    final checkedIn = scope.logFor(day(DateTime.now())) != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.md, Space.lg + 4, navClearance),
      children: [
        ...header,
        const Center(child: EmojiDisc(Emoji.pinkHeart, size: 140)),
        const SizedBox(height: Space.lg),
        Text(preg == null ? 'PREGNANCY MODE' : 'PREGNANCY · WEEK', style: context.type.labelMedium),
        if (preg != null) ...[
          Semantics(
            label: 'Pregnancy week ${preg.weeks}, day ${preg.daysIntoWeek}',
            excludeSemantics: true,
            child: Text('${preg.weeks}', style: context.type.displayLarge),
          ),
          const SizedBox(height: Space.lg),
          Text(
            preg.pastMaxTracked
                ? '43+ weeks · Update or end pregnancy mode in Life situation'
                : 'Week ${preg.weeks}, day ${preg.daysIntoWeek} · Estimated due date ${shortDate(preg.dueDate)}',
            style: context.type.headlineMedium,
          ),
          const SizedBox(height: Space.xs),
          Text(
            'Period and fertility predictions are paused. Temperature and ovulation-test loggers are hidden.',
            style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft),
          ),
        ] else ...[
          const SizedBox(height: Space.md),
          Text('Estimates are paused', style: context.type.headlineLarge),
          const SizedBox(height: Space.xs),
          Text(
            'Add your last period or due date to see gestational weeks, or log how you feel today.',
            style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft),
          ),
        ],
        const SizedBox(height: Space.xl),
        FilledButton(
          onPressed: () => openSheet<bool>(context, CheckInSheet(date: day(DateTime.now()))),
          child: Text(checkedIn ? 'Checked in today · edit' : 'Daily check-in'),
        ),
        const SizedBox(height: Space.sm),
        if (preg == null)
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            onPressed: () async {
              final next = await runPregnancySetup(context, scope.settings, scope.logs);
              if (next == null) return;
              await saveSettingsKeys(scope.vault, next);
              await scope.refresh();
            },
            label: const Text('Add due date or last period'),
          ),
        TextButton.icon(
          icon: const Icon(Icons.tune, size: 18),
          onPressed: () async {
            final next = await runPregnancyExit(context, scope.settings);
            if (next == null) return;
            await saveSettingsKeys(scope.vault, next);
            await scope.refresh();
          },
          label: const Text('End or update pregnancy mode'),
        ),
        if (prompts.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          _PromptLink(prompt: prompts.first),
        ],
      ],
    );
  }
}

class _FertileNote extends StatelessWidget {
  final bool fromTest;
  const _FertileNote({required this.fromTest});
  @override
  Widget build(BuildContext context) => Panel(
    color: context.tone.fertileSoft,
    padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
    onTap: () => openSheet<void>(context, const EstimateExplainer()),
    child: Row(
      children: [
        Icon(Icons.spa_outlined, color: context.tone.fertile, size: 20),
        const SizedBox(width: Space.md),
        Expanded(
          child: Text(
            fromTest
                ? 'Today is in your estimated fertile window, based on your positive ovulation test. A test suggests ovulation is near but can\'t confirm it.'
                : 'Today is in your estimated fertile window. Calendar estimate only, not confirmed ovulation.',
            style: context.type.bodyMedium,
          ),
        ),
      ],
    ),
  );
}

class _PromptLink extends StatelessWidget {
  final HealthPrompt prompt;
  const _PromptLink({required this.prompt});
  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(Space.lg),
    onTap: () => openSheet<void>(context, PromptSheet(prompt: prompt)),
    child: Row(
      children: [
        Icon(Icons.chat_bubble_outline, color: context.tone.inkSoft, size: 20),
        const SizedBox(width: Space.md),
        Expanded(child: Text('A note about your recent logs', style: context.type.bodyMedium)),
        Icon(Icons.chevron_right, color: context.tone.inkSoft),
      ],
    ),
  );
}

class PromptSheet extends StatelessWidget {
  final HealthPrompt prompt;
  const PromptSheet({super.key, required this.prompt});
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return SheetFrame(
      title: 'About your recent logs',
      content: [
        Text(prompt.message, style: context.type.bodyLarge),
        const SizedBox(height: Space.md),
        Text('This is a general prompt based on what you logged, not a diagnosis.', style: context.type.bodySmall),
      ],
      action: OutlinedButton(
        onPressed: () async {
          final ids = List<String>.from(scope.settings['dismissedAlerts'] as List? ?? [])..add(prompt.id);
          final nav = Navigator.of(context);
          await scope.setSetting('dismissedAlerts', ids);
          nav.pop();
        },
        child: const Text('Got it, hide this'),
      ),
    );
  }
}

/// In-context explanation of how estimates work and what they are not.
class EstimateExplainer extends StatelessWidget {
  const EstimateExplainer({super.key});
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.state;
    final e = s.estimate;
    final used = s.used;
    final record = trackRecord(s);
    final usual = periodLength(s);
    final para = <String>[
      if (s.status == Status.late) lateGuidance(s),
      if (e == null && s.paused)
        scope.settings['context'] == contraceptionContext
            ? contraceptionPauseReason(scope.settings)
            : 'Estimates are paused because of the life situation chosen in Settings (for example pregnancy or postpartum). Bleeding in these situations often doesn\'t follow a cycle.',
      if (e == null && !s.paused && s.status != Status.empty)
        'Your recent cycle lengths range from ${used.map((c) => c.length).reduce((a, b) => a < b ? a : b)} to ${used.map((c) => c.length).reduce((a, b) => a > b ? a : b)} days. When they spread more than $withholdSpread days apart, no single date is shown.',
      if (e != null && e.basis == Basis.typical)
        'You haven\'t logged two period starts yet, so this uses a typical $defaultCycleLength-day cycle with a wide range (±$noHistoryHalfWidth days). It becomes personal as you log.',
      if (e != null && e.basis == Basis.personal)
        'Your next period is estimated from the middle value (median) of your last ${e.usedCycles} cycle lengths: ${e.cycleLength} days. The range reflects how much those cycles varied.',
      if (e != null && e.basis == Basis.early)
        'With ${e.usedCycles == 1 ? 'one cycle' : 'two cycles'} logged, your ${e.usedCycles == 1 ? 'cycle length' : 'middle cycle length'} (${e.recentMedian} days) is pulled a little toward the typical ${populationMeanCycle.toStringAsFixed(1)} days, giving ${e.cycleLength} days. In real cycle data this made early estimates more accurate. The range is wider until there are 3 cycles.',
      if (e != null && e.spread == Spread.varied || e?.spread == Spread.veryVaried)
        'Your recorded cycle lengths have varied by ${e!.longest! - e.shortest!} days, so the range is wider.',
      if (record != null)
        'How accurate this has been for you: with this method, ${record.insideRange} of your last ${record.checked} periods started inside the range shown, and ${record.withinTwoDays} within 2 days of the middle date. The typical miss was ${record.typicalMiss == 1 ? '1 day' : '${record.typicalMiss} days'}${record.largestMiss > record.typicalMiss ? ', the largest ${record.largestMiss} days' : ''}. This is worked out with today\'s method, using only the cycles you had logged before each period.',
      if (usual != null)
        'Your periods usually last ${usual.typical} days, the middle value of your last ${usual.count}${usual.shortest == usual.longest ? '' : ' (from ${usual.shortest} to ${usual.longest} days)'}.',
      if (scope.showFertility && e != null && e.fertilitySuppressed)
        'Because your estimated cycle length is under 20 days, ovulation and fertile-window estimates are hidden for this cycle.',
      if (scope.showFertility && e != null && !e.fertilitySuppressed && e.lhPositive != null)
        'You logged a positive ovulation test on ${shortDate(e.lhPositive!)}. Ovulation usually follows within about a day and a half, so it is estimated for ${shortDate(e.ovulation)}, and the fertile window is the 5 days before that plus the day itself. A test suggests ovulation is near; it can\'t confirm it.',
      if (scope.showFertility && e != null && !e.fertilitySuppressed && e.lhPositive == null && e.lutealCycles > 0)
        'Ovulation is estimated as ${e.lutealDays} days before the expected period. That is your own pattern: the middle value from ${e.lutealCycles} cycles where you logged a positive ovulation test. It is still an estimate and can\'t confirm ovulation. The fertile window shown is the 5 days before that estimate plus the day itself, widened by the uncertainty above.',
      if (scope.showFertility && (e == null || (!e.fertilitySuppressed && e.lhPositive == null && e.lutealCycles == 0)))
        'Ovulation is estimated as $defaultLutealDays days before the expected period. This is a calendar assumption: it can\'t detect or confirm ovulation, and your own pattern may differ. Logging ovulation (LH) test results in the daily check-in lets SheCare learn yours. The fertile window shown is the 5 days before that estimate plus the day itself, widened by the uncertainty above.',
      'Cycles that look implausible (under $minUsableCycle or over $maxUsableCycle days, often a missed log) and cycles you exclude stay in your history but aren\'t used.',
    ];
    return SheetFrame(
      title: 'How estimates work',
      content: [
        for (final p in para) ...[Text(p, style: context.type.bodyLarge), const SizedBox(height: Space.md)],
        Panel(
          padding: const EdgeInsets.all(Space.lg),
          child: Text(
            'Estimates are for information only. They are not a method of contraception, can\'t confirm ovulation or pregnancy, and aren\'t a medical diagnosis. If something about your cycle worries you, talk to a doctor.',
            style: context.type.bodyMedium,
          ),
        ),
      ],
    );
  }
}
