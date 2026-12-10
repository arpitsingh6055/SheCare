// Today: three answers and one action. Cycle day, next period, log/end.

import 'package:flutter/material.dart';

import '../cycle_engine.dart';
import '../domain.dart';
import '../insights.dart';
import '../modes.dart';
import 'scope.dart';
import 'sheets.dart';
import 'tokens.dart';

class TodayView extends StatelessWidget {
  final VoidCallback onOpenSettings;
  const TodayView({super.key, required this.onOpenSettings});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.state;
    final today = day(DateTime.now());
    final checkedIn = scope.logFor(today) != null;
    final e = s.estimate;
    final fertileToday = scope.showFertility &&
        e != null &&
        s.current == null &&
        s.status != Status.late &&
        !today.isBefore(e.fertileStart) &&
        !today.isAfter(e.fertileEnd);
    final prompts = healthPrompts(scope.logs, scope.settings, DateTime.now());

    final (String label, String big, String bigSemantics) = switch (s.status) {
      Status.empty => ('WELCOME', '', ''),
      Status.onPeriod => ('PERIOD · DAY', '${s.cycleDay}', 'Period day ${s.cycleDay}'),
      _ => ('CYCLE DAY', '${s.cycleDay}', 'Cycle day ${s.cycleDay}'),
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
      children: [
        const SizedBox(height: Space.xxl),
        if (s.status == Status.empty) ...[
          Text('Let\'s start with\nyour last period', style: context.type.headlineLarge),
          const SizedBox(height: Space.md),
          Text(
            'Tell us when it started and you\'ll see your cycle day and an estimate of your next period. Add earlier periods any time to make estimates more personal.',
            style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft),
          ),
        ] else ...[
          Text(label, style: context.type.labelMedium),
          Semantics(
            label: bigSemantics,
            excludeSemantics: true,
            child: Text(big, style: context.type.displayLarge?.copyWith(
              color: s.status == Status.onPeriod ? context.tone.period : null,
            )),
          ),
          const SizedBox(height: Space.xl),
          _NextPeriod(state: s),
        ],
        if (fertileToday) ...[
          const SizedBox(height: Space.lg),
          _FertileNote(fromTest: e?.lhPositive != null),
        ],
        const SizedBox(height: Space.xxl),
        if (s.current != null) ...[
          FilledButton.icon(
            icon: const Icon(Icons.check),
            onPressed: () => openSheet<bool>(context, const EndPeriodSheet()),
            label: const Text('End period'),
          ),
          // Correcting the start is common right after logging it.
          TextButton.icon(
            icon: const Icon(Icons.edit_calendar_outlined, size: 18),
            onPressed: () => openSheet<void>(context, EditPeriodSheet(period: s.current!)),
            label: const Text('Started on a different day? Change date'),
          ),
        ] else
          FilledButton.icon(
            icon: const Icon(Icons.water_drop_outlined),
            onPressed: () => openSheet<bool>(context, const StartPeriodSheet()),
            label: Text(s.status == Status.empty ? 'Log your last period' : 'Log period'),
          ),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          icon: Icon(checkedIn ? Icons.task_alt : Icons.add),
          onPressed: () => openSheet<bool>(context, CheckInSheet(date: today)),
          label: Text(checkedIn ? 'Checked in today · edit' : 'Daily check-in'),
        ),
        if (prompts.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          _PromptLink(prompt: prompts.first),
        ],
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
    final scope = AppScope.of(context);
    String headline;
    String? detail;
    switch (state.status) {
      case Status.onPeriod:
        headline = 'Started ${relDay(state.current!.start).toLowerCase() == 'today' ? 'today' : relDay(state.current!.start)}';
        final usual = periodLength(state);
        final lines = [
          if (usual != null)
            usual.shortest == usual.longest
                ? 'Your periods usually last ${usual.typical} days'
                : 'Your periods usually last ${usual.typical} days (${usual.shortest}–${usual.longest})',
          if (e != null) 'Next period estimated around ${shortDate(e.expected)}',
        ];
        detail = lines.isEmpty ? null : lines.join('\n');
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
        detail = 'The estimated window ended ${n == 1 ? 'yesterday' : '$n days ago'}. If it has started, log it. Tap for what this can mean.';
      case Status.noEstimate:
        headline = state.paused ? 'Estimates are paused' : 'No estimate right now';
        detail = state.paused
            ? 'Your life situation setting can change bleeding patterns, so dates aren\'t estimated.'
            : 'Your recorded cycle lengths have varied a lot, so a single date wouldn\'t be honest.';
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
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(headline, style: context.type.headlineMedium),
              if (detail != null) ...[
                const SizedBox(height: Space.xs),
                Text(detail, style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft)),
              ],
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (e != null)
                    EstimateTag(label: switch (e.basis) {
                      Basis.typical => 'Based on a typical $defaultCycleLength-day cycle',
                      Basis.early => 'Based on ${e.usedCycles} cycle${e.usedCycles == 1 ? '' : 's'}',
                      Basis.personal => 'Based on your last ${e.usedCycles} cycles',
                    }),
                  Icon(Icons.info_outline, size: 18, color: context.tone.inkSoft),
                  if (scope.state.status == Status.noEstimate && !scope.state.paused) Text('Why?', style: context.type.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FertileNote extends StatelessWidget {
  final bool fromTest;
  const _FertileNote({required this.fromTest});
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => openSheet<void>(context, const EstimateExplainer()),
    borderRadius: BorderRadius.circular(Radii.md),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      decoration: BoxDecoration(color: context.tone.fertileSoft, borderRadius: BorderRadius.circular(Radii.md)),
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
        'Estimates are paused because of the life situation chosen in Settings (for example hormonal contraception, pregnancy or postpartum). Bleeding in these situations often doesn\'t follow a cycle.',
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
        'How accurate this has been for you: with this method, ${record.insideRange} of your last ${record.checked} periods started inside the range shown, and ${record.withinTwoDays} within 2 days of the middle date. The typical miss was ${record.typicalMiss == 1 ? '1 day' : '${record.typicalMiss} days'}${record.largestMiss > record.typicalMiss ? ', the largest ${record.largestMiss} days' : ''}.',
      if (usual != null)
        'Your periods usually last ${usual.typical} days, the middle value of your last ${usual.count}${usual.shortest == usual.longest ? '' : ' (from ${usual.shortest} to ${usual.longest} days)'}.',
      if (scope.showFertility && e != null && e.lhPositive != null)
        'You logged a positive ovulation test on ${shortDate(e.lhPositive!)}. Ovulation usually follows within about a day and a half, so it is estimated for ${shortDate(e.ovulation)}, and the fertile window is the 5 days before that plus the day itself. A test suggests ovulation is near; it can\'t confirm it.',
      if (scope.showFertility && e != null && e.lhPositive == null && e.lutealCycles > 0)
        'Ovulation is estimated as ${e.lutealDays} days before the expected period. That is your own pattern: the middle value from ${e.lutealCycles} cycles where you logged a positive ovulation test. It is still an estimate and can\'t confirm ovulation. The fertile window shown is the 5 days before that estimate plus the day itself, widened by the uncertainty above.',
      if (scope.showFertility && (e == null || e.lhPositive == null && e.lutealCycles == 0))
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
