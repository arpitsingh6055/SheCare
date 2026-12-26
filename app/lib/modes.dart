import 'package:flutter/material.dart';

import 'cycle_engine.dart';
import 'domain.dart';
import 'health.dart';
import 'insights.dart';
import 'ui/sheets.dart' show ChoiceRow, longDate;
import 'ui/tokens.dart';
import 'vault.dart';

const naturalContext = 'Natural cycles';
const contraceptionContext = 'Hormonal contraception';
const postpartumContext = 'Postpartum / breastfeeding';
const perimenopauseContext = 'Perimenopause';
const pregnancyContext = 'Pregnancy / pause';
const pregnancyGestationDays = 280;

/// Contraception methods, asked only when the life situation is hormonal
/// contraception. The method changes the wording, never into "safe days":
///
/// * Combined pill, patch, ring and implant usually stop ovulation, so fertile
///   window estimates are hidden and the reason says so.
/// * A hormonal IUD or progestin-only pill (and the injection, where the
///   evidence for every user is less clear-cut) are not treated as
///   guaranteed to stop ovulation: estimates are hidden because bleeding
///   doesn't follow a cycle, and the copy says ovulation can still happen.
/// * A copper IUD is not hormonal: it is its own life situation and cycles
///   are estimated as usual.
const contraceptionMethodKey = 'contraceptionMethod';
const usuallyAnovulatoryMethods = ['Combined pill', 'Patch', 'Vaginal ring', 'Implant'];
const notReliablyAnovulatoryMethods = ['Hormonal IUD', 'Progestin-only pill', 'Injection'];
const contraceptionMethods = [...usuallyAnovulatoryMethods, ...notReliablyAnovulatoryMethods];
const copperIudContext = 'Copper IUD (non-hormonal)';

/// Why estimates are hidden under hormonal contraception, worded for the
/// chosen method. Never says the user can't get pregnant.
String contraceptionPauseReason(Map<String, dynamic> s) {
  final m = s[contraceptionMethodKey];
  if (usuallyAnovulatoryMethods.contains(m)) {
    return '$m usually stops ovulation, and bleeding on it is a withdrawal or breakthrough bleed rather than a cycle. So period and fertile-day dates aren\'t estimated. This is not a guarantee against pregnancy; follow the method\'s own instructions.';
  }
  if (notReliablyAnovulatoryMethods.contains(m)) {
    return 'With a ${m.toString().toLowerCase()}, ovulation can still happen in some cycles, and bleeding is often irregular. So SheCare doesn\'t estimate period or fertile-day dates. Hidden estimates don\'t mean you can\'t get pregnant.';
  }
  return 'Hormonal contraception changes bleeding patterns and, depending on the method, may or may not stop ovulation. So period and fertile-day dates aren\'t estimated. Hidden estimates don\'t mean you can\'t get pregnant.';
}

const contexts = [
  'Unspecified',
  naturalContext,
  contraceptionContext,
  copperIudContext,
  postpartumContext,
  perimenopauseContext,
  pregnancyContext,
];
const templates = <String, List<String>>{
  'PCOS': ['Acne', 'Facial hair change', 'Hair shedding', 'Fatigue'],
  'Endometriosis': [
    'Pelvic pressure',
    'Pain passing stool',
    'Pain urinating',
    'Pain with intimacy',
    'Daily activities affected',
  ],
  'PMDD': [
    'Irritable',
    'Anxious',
    'Sad',
    'Mood swings',
    'Daily activities affected',
  ],
  'Perimenopause': [
    'Hot flashes',
    'Night sweats',
    'Poor sleep',
    'Vaginal dryness',
  ],
};
bool isPregnant(Map<String, dynamic> s) => s['context'] == pregnancyContext;

class PregnancyInfo {
  final DateTime lmp, dueDate;
  final int gestationalDays, weeks, daysIntoWeek;
  const PregnancyInfo({
    required this.lmp,
    required this.dueDate,
    required this.gestationalDays,
    required this.weeks,
    required this.daysIntoWeek,
  });
  bool get overTerm => gestationalDays > 294;
  bool get pastMaxTracked => gestationalDays > 301;
}

PregnancyInfo? pregnancyInfo(Map<String, dynamic> s, DateTime today) {
  if (!isPregnant(s)) return null;
  DateTime? parse(String key) {
    final raw = s[key];
    if (raw is! String || raw.isEmpty) return null;
    try {
      return civilDate(raw);
    } catch (_) {
      return null;
    }
  }

  final rawLmp = parse('pregnancyLmp');
  final rawDue = parse('pregnancyDue');
  if (rawLmp == null && rawDue == null) return null;
  final lmp = rawLmp ?? rawDue!.subtract(const Duration(days: pregnancyGestationDays));
  final dueDate = rawDue ?? rawLmp!.add(const Duration(days: pregnancyGestationDays));
  final days = day(today).difference(lmp).inDays.clamp(0, 320);
  return PregnancyInfo(
    lmp: lmp,
    dueDate: dueDate,
    gestationalDays: days,
    weeks: days ~/ 7,
    daysIntoWeek: days % 7,
  );
}

enum PregnancyExit { birth, loss, mistake }

const pregnancySettingKeys = [
  'context',
  'contextSince',
  'pregnancyLmp',
  'pregnancyDue',
  'pregnancyPrevContext',
  'pregnancyPrevSince',
];

Future<void> saveSettingsKeys(
  Vault vault,
  Map<String, dynamic> next, [
  Iterable<String> keys = pregnancySettingKeys,
]) async {
  for (final k in keys) {
    await vault.set(k, next[k]);
  }
}

Map<String, dynamic> enterPregnancySettings(
  Map<String, dynamic> current, {
  DateTime? lmp,
  DateTime? dueDate,
  required DateTime today,
}) {
  final next = Map<String, dynamic>.from(current);
  if (current['context'] != pregnancyContext) {
    next['pregnancyPrevContext'] = current['context'] as String? ?? naturalContext;
    if (current['contextSince'] != null) {
      next['pregnancyPrevSince'] = current['contextSince'];
    } else {
      next.remove('pregnancyPrevSince');
    }
  }
  final resolvedLmp = lmp != null
      ? day(lmp)
      : dueDate != null
      ? day(dueDate).subtract(const Duration(days: pregnancyGestationDays))
      : day(today);
  final resolvedDue = dueDate != null
      ? day(dueDate)
      : resolvedLmp.add(const Duration(days: pregnancyGestationDays));
  next['context'] = pregnancyContext;
  next['contextSince'] = dateKey(resolvedLmp);
  next['pregnancyLmp'] = dateKey(resolvedLmp);
  next['pregnancyDue'] = dateKey(resolvedDue);
  return next;
}

Map<String, dynamic> exitPregnancySettings(
  Map<String, dynamic> current,
  PregnancyExit branch,
  DateTime eventDate,
) {
  final next = Map<String, dynamic>.from(current);
  next.remove('pregnancyLmp');
  next.remove('pregnancyDue');
  final prevContext = next.remove('pregnancyPrevContext') as String?;
  final prevSince = next.remove('pregnancyPrevSince') as String?;
  switch (branch) {
    case PregnancyExit.birth:
      next['context'] = postpartumContext;
      next['contextSince'] = dateKey(day(eventDate));
    case PregnancyExit.loss:
      next['context'] = naturalContext;
      next['contextSince'] = dateKey(day(eventDate));
    case PregnancyExit.mistake:
      next['context'] = prevContext ?? naturalContext;
      if (prevSince != null) {
        next['contextSince'] = prevSince;
      } else {
        next.remove('contextSince');
      }
  }
  return next;
}

bool regularForecastAllowed(Map<String, dynamic> s) => ![
  contraceptionContext,
  postpartumContext,
  pregnancyContext,
].contains(s['context']);
/// Whether calendar fertile-window estimates are shown. On by default, the
/// user can turn it off, and it follows the forecast pause.
bool fertilityAllowed(Map<String, dynamic> s) =>
    s['fertility'] != false && regularForecastAllowed(s);

/// A short, neutral description of where today falls. Used by the snapshot.
String phaseLabel(List<DailyLog> logs, Map<String, dynamic> s, DateTime now) {
  if (isPregnant(s)) {
    final p = pregnancyInfo(s, now);
    return p == null
        ? 'Pregnancy mode (estimates paused)'
        : 'Pregnancy · week ${p.weeks}, day ${p.daysIntoWeek}';
  }
  final state = cycleState(
    logs,
    now,
    contextSince: s['contextSince'] as String?,
    paused: !regularForecastAllowed(s),
  );
  final e = state.estimate;
  final t = day(now);
  if (state.current != null) return 'On my period (day ${state.cycleDay})';
  if (e == null) return 'Cycle day ${state.cycleDay ?? '—'}, no estimate';
  if (fertilityAllowed(s) && !e.fertilitySuppressed && !t.isBefore(e.fertileStart) && !t.isAfter(e.fertileEnd)) {
    return 'Cycle day ${state.cycleDay}, estimated fertile window';
  }
  if (state.status == Status.late) return 'Cycle day ${state.cycleDay}, period later than estimated';
  return 'Cycle day ${state.cycleDay}, next period estimated ${dateKey(e.earliest)} to ${dateKey(e.latest)}';
}

/// Configurable engineering defaults. Clinician review is required; these are
/// prompts for discussion, not diagnostic criteria or exhaustive triage.
/// Cycle-length and period-length limits live in insights.dart (cycleCheck).
class SafetyConfig {
  final int severePain, absentDays;
  const SafetyConfig({
    this.severePain = 8,
    this.absentDays = 90,
  });
}

class HealthPrompt {
  final String id, message;
  const HealthPrompt(this.id, this.message);
}

List<HealthPrompt> healthPrompts(
  List<DailyLog> logs,
  Map<String, dynamic> settings,
  DateTime now, {
  SafetyConfig config = const SafetyConfig(),
}) {
  final result = <HealthPrompt>[];
  final today = dateKey(now);
  final recent =
      logs
          .where(
            (l) =>
                civilDate(l.date).difference(day(now)).inDays >= -7 &&
                l.date.compareTo(today) <= 0,
          )
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
  // A heavy first day or two is common. Prompt only for flooding, or for
  // heavy flow logged on several days in the past week.
  final heavyDays = recent.where((l) => l.flow == 'Heavy').length;
  for (final l in recent) {
    if (l.pain >= config.severePain ||
        l.tags.contains('Daily activities affected')) {
      result.add(
        HealthPrompt(
          'pain:${l.date}:${l.pain}',
          'Pain or symptoms are affecting your day. Consider seeing a doctor. If pain is severe, worsening or unusual, seek urgent medical advice.',
        ),
      );
    }
    if (l.tags.contains('Flooding') || (l.flow == 'Heavy' && heavyDays >= 3 && l == recent.firstWhere((r) => r.flow == 'Heavy'))) {
      result.add(
        HealthPrompt(
          'heavy:${l.date}:${l.flow}',
          'You logged heavy bleeding. Consider discussing it with a doctor, especially if you are flooding or repeatedly soaking products quickly. Very heavy bleeding with faintness or breathlessness needs urgent care.',
        ),
      );
    }
    if (l.tags.contains('Bleeding between periods')) {
      result.add(
        HealthPrompt(
          'between:${l.date}',
          'Bleeding between periods is worth discussing with a doctor. This log does not identify its cause.',
        ),
      );
    }
  }
  final state = cycleState(
    logs,
    now,
    contextSince: settings['contextSince'] as String?,
    paused: !regularForecastAllowed(settings),
  );
  final lastPeriod = state.periods.lastOrNull;
  if (lastPeriod != null &&
      !lastPeriod.ongoing &&
      regularForecastAllowed(settings) &&
      day(now).difference(lastPeriod.start).inDays >= config.absentDays) {
    result.add(
      HealthPrompt(
        'absent:${dateKey(lastPeriod.start)}',
        'No period start has been recorded for ${config.absentDays} days or more. Check whether a record is missing. If you have actually had no period, consider seeing a doctor; life stage and contraception can change bleeding.',
      ),
    );
  }
  // Cycle frequency, regularity and period length: the cycle health check,
  // with limits for the user's age range (insights.dart). Time without a
  // period is already prompted above.
  for (final f in cycleCheck(state, settings, now).flags) {
    if (f.id == 'absent') continue;
    result.add(HealthPrompt('check-${f.id}:${lastPeriod == null ? today : dateKey(lastPeriod.start)}', f.detail));
  }
  final dismissed = List<String>.from(
    settings['dismissedAlerts'] as List? ?? [],
  );
  final seen = <String>{};
  return result
      .where((p) => !dismissed.contains(p.id))
      .where((p) => seen.add(p.id.split(':').first))
      .toList();
}

String conditionSummary(String condition, List<DailyLog> logs) {
  final related = templates[condition] ?? [];
  final rows = <String>[];
  for (final tag in related) {
    final target = canonicalTag(tag);
    final count = logs.where((l) => l.tags.any((t) => canonicalTag(t) == target)).length;
    if (count > 0) rows.add('$tag: $count logged days');
  }
  if (rows.isEmpty) {
    return 'No template-related symptoms logged yet. You can track these observations without having a diagnosis.';
  }
  return '${rows.join('\n')}\nBased on ${logs.length} logged days. Bring the dates, severity and impact to your doctor. These observations do not diagnose $condition.';
}

Future<Map<String, dynamic>?> runPregnancySetup(
  BuildContext context,
  Map<String, dynamic> s,
  List<DailyLog> logs,
) async {
  final periods = periodsFrom(logs, DateTime.now());
  final lastStart = periods.isEmpty ? null : periods.last.start;
  final choice = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Pregnancy mode'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(
            'Period and fertility predictions pause, and temperature and ovulation-test loggers are hidden.',
          ),
        ),
        if (lastStart != null)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'last'),
            child: Text('Use last logged period (${dateKey(lastStart)})'),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, 'lmp'),
          child: const Text('Choose first day of last period'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, 'due'),
          child: const Text('Choose estimated due date'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, 'skip'),
          child: const Text('Pause estimates without dates'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  DateTime? lmp = choice == 'last' ? lastStart : null;
  DateTime? due;
  if (choice == 'lmp') {
    lmp = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 300)),
      lastDate: DateTime.now(),
      initialDate: lastStart ?? DateTime.now().subtract(const Duration(days: 42)),
      helpText: 'First day of your last period',
    );
    if (lmp == null) return null;
  } else if (choice == 'due') {
    due = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 285)),
      initialDate: DateTime.now().add(const Duration(days: 220)),
      helpText: 'Estimated due date',
    );
    if (due == null) return null;
  }
  if (choice == 'skip') {
    final next = Map<String, dynamic>.from(s);
    if (!isPregnant(s)) {
      next['pregnancyPrevContext'] = s['context'] as String? ?? naturalContext;
      if (s['contextSince'] != null) next['pregnancyPrevSince'] = s['contextSince'];
    }
    next['context'] = pregnancyContext;
    next['contextSince'] = dateKey(DateTime.now());
    next.remove('pregnancyLmp');
    next.remove('pregnancyDue');
    return next;
  }
  return enterPregnancySettings(s, lmp: lmp, dueDate: due, today: DateTime.now());
}

Future<Map<String, dynamic>?> runPregnancyExit(
  BuildContext context,
  Map<String, dynamic> s,
) async {
  final branch = await showDialog<PregnancyExit>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('End pregnancy mode'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, PregnancyExit.birth),
          child: const Text('A baby is born\nSwitch to postpartum (estimates stay paused)'),
        ),
        const Divider(),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, PregnancyExit.loss),
          child: const Text('I\'m no longer pregnant\nReturn to cycle tracking without using pregnancy dates'),
        ),
        const Divider(),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, PregnancyExit.mistake),
          child: const Text('Logged by mistake\nRestore my previous cycle history as it was'),
        ),
      ],
    ),
  );
  if (branch == null || !context.mounted) return null;
  var eventDate = DateTime.now();
  if (branch != PregnancyExit.mistake) {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime.now(),
      initialDate: DateTime.now(),
      helpText: branch == PregnancyExit.birth ? 'Delivery date' : 'When did pregnancy end?',
    );
    if (picked == null) return null;
    eventDate = picked;
  }
  return exitPregnancySettings(s, branch, eventDate);
}

class ModesPage extends StatefulWidget {
  final Vault vault;
  const ModesPage({super.key, required this.vault});
  @override
  State<ModesPage> createState() => _ModesPageState();
}

class _ModesPageState extends State<ModesPage> {
  Map<String, dynamic> s = {};
  List<DailyLog> logs = [];
  bool ready = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final next = await widget.vault.settings();
    final entries = await widget.vault.logs();
    if (mounted) {
      setState(() {
        s = next;
        logs = entries;
        ready = true;
      });
    }
  }

  Future<void> set(String key, dynamic value) async {
    await widget.vault.set(key, value);
    if (mounted) {
      setState(() {
        if (value == null) {
          s.remove(key);
        } else {
          s[key] = value;
        }
      });
    }
  }

  Future<void> applySettingsMap(Map<String, dynamic> next) async {
    await saveSettingsKeys(widget.vault, next);
    if (mounted) setState(() => s = next);
  }

  Future<void> handleContextChange(String? v) async {
    if (v == null || v == (s['context'] ?? 'Unspecified')) {
      if (mounted) setState(() {});
      return;
    }
    if (isPregnant(s) && v != pregnancyContext) {
      await showPregnancyExitFlow();
      return;
    }
    if (v == pregnancyContext) {
      await showPregnancySetupFlow();
      return;
    }
    if (v == naturalContext || v == 'Unspecified') {
      final keepHistory = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Cycle history'),
          content: const Text(
            'Do you want to include your earlier cycles in estimates, or start fresh from a date?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Start fresh')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Keep earlier cycles')),
          ],
        ),
      );
      if (keepHistory == null) {
        if (mounted) setState(() {});
        return;
      }
      if (keepHistory) {
        await set('context', v);
        await set('contextSince', null);
        return;
      }
    }
    if (!mounted) return;
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime.now(),
      initialDate: DateTime.now(),
      helpText: 'When did this context begin? Earlier history stays recorded.',
    );
    if (date == null) {
      if (mounted) setState(() {});
      return;
    }
    await set('context', v);
    await set('contextSince', dateKey(date));
  }

  Future<void> showPregnancySetupFlow() async {
    final next = await runPregnancySetup(context, s, logs);
    if (next == null) {
      if (mounted) setState(() {});
      return;
    }
    await applySettingsMap(next);
  }

  Future<void> showPregnancyExitFlow() async {
    final next = await runPregnancyExit(context, s);
    if (next == null) {
      if (mounted) setState(() {});
      return;
    }
    await applySettingsMap(next);
  }

  @override
  Widget build(BuildContext context) {
    final preg = pregnancyInfo(s, DateTime.now());
    final current = s['context'] as String? ?? 'Unspecified';
    final modes = List<String>.from(s['modes'] as List? ?? []);
    final soft = context.type.bodyMedium?.copyWith(color: context.tone.inkSoft);
    if (!ready) {
      return const Scaffold(body: Atmosphere(child: Center(child: CircularProgressIndicator())));
    }
    return PageFrame(
      title: 'Life situation & templates',
      intro: 'Optional and private. You can change these choices at any time.',
      children: [
        PageSection(
          title: 'Life situation',
          children: [
            for (final v in contexts)
              Semantics(
                selected: v == current,
                inMutuallyExclusiveGroup: true,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(v == 'Unspecified' ? 'Not set' : v),
                  subtitle: Text(regularForecastAllowed({'context': v}) ? 'Estimates on' : 'Estimates paused'),
                  trailing: Icon(
                    v == current ? Icons.check_circle : Icons.circle_outlined,
                    color: v == current ? context.tone.ink : context.tone.inkSoft,
                  ),
                  onTap: () => handleContextChange(v),
                ),
              ),
            if (current == contraceptionContext) ...[
              const SizedBox(height: Space.md),
              Text('Which method? (optional)', style: context.type.titleMedium),
              const SizedBox(height: Space.sm),
              ChoiceRow<String>(
                values: contraceptionMethods,
                selected: s[contraceptionMethodKey] as String?,
                label: (v) => v,
                onSelected: (v) => set(contraceptionMethodKey, v),
              ),
              const SizedBox(height: Space.sm),
              Notice(contraceptionPauseReason(s)),
            ],
            if (isPregnant(s)) ...[
              const SizedBox(height: Space.md),
              Text(
                preg == null
                    ? 'Pregnancy mode active'
                    : 'Week ${preg.weeks}, day ${preg.daysIntoWeek} · Due ${longDate(preg.dueDate)}',
                style: context.type.titleMedium,
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  OutlinedButton(
                    onPressed: showPregnancySetupFlow,
                    child: Text(preg == null ? 'Set due date or LMP' : 'Update dates'),
                  ),
                  TextButton(onPressed: showPregnancyExitFlow, child: const Text('End pregnancy mode')),
                ],
              ),
            ] else if (s['contextSince'] != null) ...[
              const SizedBox(height: Space.md),
              Text('Using cycles from ${longDate(civilDate(s['contextSince'] as String))} onward.', style: soft),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => set('contextSince', null),
                  child: const Text('Include earlier cycles'),
                ),
              ),
            ],
            const SizedBox(height: Space.md),
            Text(
              'Hormonal contraception, postpartum/breastfeeding and pregnancy pause period and fertility estimates, because bleeding in these situations often doesn\'t follow a cycle. A copper IUD is not hormonal, so cycles are estimated as usual. Hidden estimates don\'t mean you can\'t get pregnant.',
              style: context.type.bodySmall,
            ),
          ],
        ),
        PageSection(
          title: 'Tracking templates',
          intro: 'Select a template to make related symptoms easier to find. Selecting one does not mean you have the condition.',
          children: [
            for (final mode in templates.keys) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(mode),
                subtitle: Text(templates[mode]!.join(', ')),
                value: modes.contains(mode),
                onChanged: (v) => set('modes', [...modes.where((m) => m != mode), if (v) mode]),
              ),
              if (modes.contains(mode))
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: Notice('Patterns to discuss\n${conditionSummary(mode, logs)}'),
                ),
            ],
          ],
        ),
        PageSection(
          title: 'Understand your observations',
          children: [
            Text(
              'Ovulation is the release of an egg. Its timing varies. A calendar cannot confirm it. A sustained temperature rise can be consistent with possible ovulation after the event, but illness, sleep and measurement timing can change readings. Mucus observations and ovulation tests are clues, not proof.\n\nThere are no “safe days” in SheCare. Do not use estimates to prevent pregnancy. You can hide fertility estimates in Settings.',
              style: soft,
            ),
            const SizedBox(height: Space.md),
            Text(
              'Clinical reference: ACOG, Heavy and Abnormal Periods; NHS, Period Pain and Missed or Late Periods. Safety rules remain configurable engineering defaults pending clinician review.',
              style: context.type.bodySmall,
            ),
          ],
        ),
      ],
    );
  }
}
