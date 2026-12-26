// Onboarding: welcome → what fits → remember past periods → fertile days →
// PIN. Only the welcome is required; every other step can be skipped. A
// segmented progress track replaces "Step 2 of 3".

import 'package:flutter/material.dart';

import '../domain.dart';
import '../modes.dart';
import '../period_actions.dart';
import 'art.dart';
import 'pin_pad.dart';
import 'recall.dart';
import 'sheets.dart';
import 'tokens.dart';

class OnboardingResult {
  final List<RecalledPeriod> periods;
  final bool fertility;
  final String? pin;

  /// Usual period length the user chose, or null for "not sure".
  final int? periodDays;
  final String? context;
  final String? contraceptionMethod;
  final DateTime? dueDate;
  OnboardingResult(this.periods, this.fertility, this.pin, this.periodDays, {this.context, this.dueDate, this.contraceptionMethod});

  /// Start dates only, oldest first.
  List<DateTime> get starts => [for (final p in periods) p.start]..sort();
}

enum _Step { welcome, situation, history, fertility, lock }

class Onboarding extends StatefulWidget {
  final Future<void> Function(OnboardingResult) onDone;
  final VoidCallback onRecover;
  const Onboarding({super.key, required this.onDone, required this.onRecover});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  _Step step = _Step.welcome;
  List<RecalledPeriod> periods = [];
  bool fertility = true, busy = false;
  int? periodDays = 5;
  String? selectedContext, method;
  DateTime? dueDate;
  String? error;

  String get intent => selectedContext ?? naturalContext;
  bool get paused => !regularForecastAllowed({'context': selectedContext});
  List<_Step> get route => [
    _Step.welcome,
    _Step.situation,
    _Step.history,
    if (!paused) _Step.fertility,
    _Step.lock,
  ];

  void go(int delta) => setState(() {
    error = null;
    final r = route;
    step = r[(r.indexOf(step) + delta).clamp(0, r.length - 1)];
  });

  Future<void> finish(String? chosenPin) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onDone(OnboardingResult(
        periods,
        fertility,
        chosenPin,
        periodDays,
        context: selectedContext,
        dueDate: dueDate,
        contraceptionMethod: selectedContext == contraceptionContext ? method : null,
      ));
    } catch (e) {
      assert(() {
        debugPrint('onboarding failed: $e');
        return true;
      }());
      if (mounted) setState(() => error = 'Couldn\'t set up secure storage on this phone. Nothing was saved.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = route;
    final index = r.indexOf(step);
    return PopScope(
      canPop: step == _Step.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) go(-1);
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: step == _Step.welcome
            ? null
            : AppBar(
                leading: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: busy ? null : () => go(-1)),
                title: Semantics(
                  label: 'Step $index of ${r.length - 1}',
                  child: ExcludeSemantics(child: _Progress(index: index, total: r.length - 1)),
                ),
                // The PIN is optional: the way past it stays in view above the keypad.
                actions: [
                  if (step == _Step.lock)
                    TextButton(onPressed: busy ? null : () => finish(null), child: const Text('Not now'))
                  else
                    const SizedBox(width: 48),
                  const SizedBox(width: Space.sm),
                ],
              ),
        body: Atmosphere(
          mood: step == _Step.welcome ? Mood.bloom : Mood.calm,
          child: SafeArea(
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.medium),
              switchInCurve: Motion.enter,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: const Offset(.04, 0), end: Offset.zero).animate(a), child: child),
              ),
              child: KeyedSubtree(
                key: ValueKey(step),
                child: switch (step) {
                  _Step.welcome => welcome(context),
                  _Step.situation => situation(context),
                  _Step.history => intent == pregnancyContext ? pregnancy(context) : history(context),
                  _Step.fertility => fertilityStep(context),
                  _Step.lock => lockStep(context),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget frame(
    BuildContext context, {
    required String title,
    String? body,
    Widget? art,
    required List<Widget> children,
    required List<Widget> actions,
    bool flush = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ListView(
          padding: EdgeInsets.fromLTRB(flush ? 0 : Space.xl, Space.md, flush ? 0 : Space.xl, Space.lg),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: flush ? Space.xl : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (art != null) ...[art, const SizedBox(height: Space.lg)],
                  Semantics(header: true, child: Text(title, style: context.type.headlineLarge)),
                  if (body != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(body, style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft)),
                  ],
                  const SizedBox(height: Space.xl),
                ],
              ),
            ),
            ...children,
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: actions),
      ),
    ],
  );

  Widget welcome(BuildContext context) {
    final t = context.tone;
    Widget point(Emoji emoji, String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: t.card, shape: BoxShape.circle, border: Border.all(color: t.line)),
            child: Center(child: EmojiArt(emoji, size: 26)),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.type.titleMedium),
                const SizedBox(height: 2),
                Text(body, style: context.type.bodyMedium?.copyWith(color: t.inkSoft)),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
            children: [
              const Align(alignment: Alignment.centerLeft, child: Wordmark(size: 22)),
              const SizedBox(height: Space.sm),
              const _WelcomeHero(),
              const SizedBox(height: Space.lg),
              Semantics(
                header: true,
                child: Text('A calm, private place\nfor your cycle', style: context.type.headlineLarge, textAlign: TextAlign.center),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'SheCare learns your rhythm from what you log, and keeps it all on this phone.',
                style: context.type.bodyMedium?.copyWith(color: t.inkSoft),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.xl),
              point(Emoji.locked, 'Stays on this phone', 'Encrypted on this device. No account, no cloud, no ads or tracking.'),
              point(Emoji.sparkles, 'Estimates, not certainty', 'Dates are calendar estimates. They get sharper with every period you add.'),
              point(Emoji.shield, 'Not for contraception', 'SheCare can\'t confirm ovulation, prevent pregnancy or diagnose anything.'),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(onPressed: () => go(1), child: const Text('I understand, let\'s start')),
              TextButton(onPressed: widget.onRecover, child: const Text('Restore from an encrypted backup')),
            ],
          ),
        ),
      ],
    );
  }

  Widget situation(BuildContext context) {
    final options = [
      (naturalContext, 'Track my cycle', Icons.loop),
      (contraceptionContext, 'Hormonal contraception', Icons.medication_outlined),
      (copperIudContext, 'Copper IUD', Icons.radio_button_unchecked),
      (pregnancyContext, 'Pregnant', Icons.child_friendly_outlined),
      (postpartumContext, 'Postpartum', Icons.spa_outlined),
      (perimenopauseContext, 'Perimenopause', Icons.wb_twilight),
    ];
    return frame(
      context,
      art: const EmojiArt(Emoji.lotus, size: 72),
      title: 'What fits best right now?',
      body: 'This shapes what SheCare estimates. You can change it any time in Settings.',
      children: [
        for (final (value, label, icon) in options)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: _Option(
              icon: icon,
              label: label,
              selected: intent == value,
              onTap: () => setState(() {
                selectedContext = value;
                if (value != pregnancyContext) dueDate = null;
              }),
            ),
          ),
        if (intent == contraceptionContext) ...[
          const SizedBox(height: Space.sm),
          Text('Which method? (optional)', style: context.type.titleMedium),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final m in contraceptionMethods)
                ChoiceChip(label: Text(m), selected: method == m, onSelected: (_) => setState(() => method = method == m ? null : m)),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(contraceptionPauseReason({contraceptionMethodKey: method}), style: context.type.bodySmall),
        ],
      ],
      actions: [FilledButton(onPressed: () => go(1), child: const Text('Continue'))],
    );
  }

  Widget history(BuildContext context) => frame(
    context,
    flush: true,
    art: const EmojiArt(Emoji.calendar, size: 72),
    title: 'When were your last periods?',
    body: 'Tap a first day, then a last day. One period is a fine start; each extra one you remember sharpens the estimate.',
    children: [
      PeriodRecall(
        periods: periods,
        usualDays: periodDays,
        onChanged: (p) => setState(() => periods = p),
        onUsualDays: (d) => setState(() => periodDays = d),
      ),
    ],
    actions: [
      FilledButton(
        onPressed: () => go(1),
        child: Text(periods.isEmpty ? 'Skip for now' : 'Continue with ${periods.length} period${periods.length == 1 ? '' : 's'}'),
      ),
    ],
  );

  Widget pregnancy(BuildContext context) => frame(
    context,
    art: const EmojiArt(Emoji.pinkHeart, size: 72),
    title: 'Your pregnancy baseline',
    body: 'Add an estimated due date or the first day of your last period. Both are optional.',
    children: [
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          ActionChip(
            avatar: const Icon(Icons.event_outlined, size: 18),
            label: Text(dueDate == null ? 'Set estimated due date' : 'Due ${shortDate(dueDate!)}'),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: dueDate ?? DateTime.now().add(const Duration(days: 220)),
                firstDate: DateTime.now().subtract(const Duration(days: 30)),
                lastDate: DateTime.now().add(const Duration(days: 285)),
                helpText: 'Estimated due date',
              );
              if (picked != null) setState(() => dueDate = day(picked));
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.water_drop_outlined, size: 18),
            label: Text(periods.isEmpty ? 'Set last period start' : 'LMP ${shortDate(periods.last.start)}'),
            onPressed: () async {
              final picked = await pickDay(
                context,
                initial: periods.isEmpty ? DateTime.now().subtract(const Duration(days: 42)) : periods.last.start,
                help: 'First day of your last period',
              );
              if (picked != null) setState(() => periods = [RecalledPeriod(day(picked))]);
            },
          ),
        ],
      ),
    ],
    actions: [
      FilledButton(onPressed: () => go(1), child: Text(dueDate == null && periods.isEmpty ? 'Skip for now' : 'Continue')),
    ],
  );

  Widget fertilityStep(BuildContext context) => frame(
    context,
    art: const EmojiArt(Emoji.cherryBlossom, size: 72),
    title: 'Show estimated fertile days?',
    body: 'Some people use these to plan for pregnancy or to understand their body. They are calendar estimates, shown in soft purple on the calendar.',
    children: [
      _Option(icon: Icons.spa_outlined, label: 'Yes, show them', detail: 'Estimated ovulation and fertile window', selected: fertility, onTap: () => setState(() => fertility = true)),
      const SizedBox(height: Space.sm),
      _Option(icon: Icons.water_drop_outlined, label: 'No, just periods', selected: !fertility, onTap: () => setState(() => fertility = false)),
      const SizedBox(height: Space.md),
      Text('They can\'t confirm ovulation and must not be used as contraception. You can change this in Settings.', style: context.type.bodySmall),
    ],
    actions: [FilledButton(onPressed: () => go(1), child: const Text('Continue'))],
  );

  Widget lockStep(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight - Space.xl),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EmojiDisc(Emoji.locked, size: 96),
              const SizedBox(height: Space.md),
              PinSetup(
                title: 'Lock with a PIN?',
                subtitle: 'Optional. Your records stay encrypted either way; 4 digits keep others out of SheCare on your unlocked phone. No email reset, so keep a backup.',
                busy: busy,
                error: error,
                onDone: finish,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Progress extends StatelessWidget {
  final int index, total;
  const _Progress({required this.index, required this.total});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 1; i <= total; i++)
        Expanded(
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.medium),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            height: 4,
            decoration: BoxDecoration(
              color: i <= index ? context.tone.action : context.tone.ink.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
          ),
        ),
    ],
  );
}

/// A large single-choice row with an icon.
class _Option extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;
  const _Option({required this.icon, required this.label, this.detail, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: t.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: selected ? t.ink : t.line, width: selected ? 1.8 : 1.2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
            child: Row(
              children: [
                Icon(icon, color: t.ink),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: context.type.titleMedium),
                      if (detail != null) Text(detail!, style: context.type.bodySmall),
                    ],
                  ),
                ),
                AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: Motion.of(context, Motion.short),
                  child: Icon(Icons.check_circle, color: t.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The welcome hero: a huge display word with the 3D heart rising through it,
/// on the stronger "bloom" mesh. Decorative; the name is read from the
/// wordmark above.
class _WelcomeHero extends StatelessWidget {
  const _WelcomeHero();
  @override
  Widget build(BuildContext context) {
    final ink = context.tone.ink;
    final style = TextStyle(fontFamily: sans, fontWeight: FontWeight.w700, fontSize: 104, height: .92, letterSpacing: -5, color: ink);
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 1.12,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                top: box.maxHeight * .02,
                width: box.maxWidth * .62,
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('she', textScaler: TextScaler.noScaling, style: style)),
              ),
              Positioned(
                right: 0,
                bottom: box.maxHeight * .02,
                width: box.maxWidth * .86,
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text('care.', textScaler: TextScaler.noScaling, style: style)),
              ),
              Positioned(
                left: box.maxWidth * .24,
                top: box.maxHeight * .1,
                width: box.maxWidth * .6,
                height: box.maxWidth * .6,
                child: const _FloatingHeart(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingHeart extends StatelessWidget {
  const _FloatingHeart();
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: EmojiArt(Emoji.sparklingHeart, size: box.maxWidth)),
        Positioned(right: -box.maxWidth * .08, top: box.maxWidth * .02, child: EmojiArt(Emoji.cherryBlossom, size: box.maxWidth * .3)),
        Positioned(left: -box.maxWidth * .06, bottom: box.maxWidth * .04, child: EmojiArt(Emoji.sparkles, size: box.maxWidth * .26)),
      ],
    ),
  );
}
