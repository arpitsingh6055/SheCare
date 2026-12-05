import 'package:flutter/material.dart';

import 'cycle_engine.dart';
import 'domain.dart';
import 'vault.dart';

const contexts = [
  'Unspecified',
  'Natural cycles',
  'Hormonal contraception',
  'Postpartum / breastfeeding',
  'Perimenopause',
  'Pregnancy / pause',
];
const templates = <String, List<String>>{
  'PCOS': ['Acne', 'Facial hair change', 'Hair shedding', 'Tired'],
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
bool regularForecastAllowed(Map<String, dynamic> s) => ![
  'Hormonal contraception',
  'Postpartum / breastfeeding',
  'Pregnancy / pause',
].contains(s['context']);
/// Whether calendar fertile-window estimates are shown. On by default, the
/// user can turn it off, and it follows the forecast pause.
bool fertilityAllowed(Map<String, dynamic> s) =>
    s['fertility'] != false && regularForecastAllowed(s);

/// A short, neutral description of where today falls. Used by the snapshot.
String phaseLabel(List<DailyLog> logs, Map<String, dynamic> s, DateTime now) {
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
  if (fertilityAllowed(s) && !t.isBefore(e.fertileStart) && !t.isAfter(e.fertileEnd)) {
    return 'Cycle day ${state.cycleDay}, estimated fertile window';
  }
  if (state.status == Status.late) return 'Cycle day ${state.cycleDay}, period later than estimated';
  return 'Cycle day ${state.cycleDay}, next period estimated ${dateKey(e.earliest)} to ${dateKey(e.latest)}';
}

/// Configurable engineering defaults. Clinician review is required; these are
/// prompts for discussion, not diagnostic criteria or exhaustive triage.
class SafetyConfig {
  final int severePain, absentDays, minCycle, maxCycle, repeatedCount;
  const SafetyConfig({
    this.severePain = 8,
    this.absentDays = 90,
    this.minCycle = 21,
    this.maxCycle = 35,
    this.repeatedCount = 2,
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
  final starts = logs.where((l) => l.periodStart).toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  if (starts.isNotEmpty &&
      regularForecastAllowed(settings) &&
      day(now).difference(civilDate(starts.first.date)).inDays >=
          config.absentDays) {
    result.add(
      HealthPrompt(
        'absent:${starts.first.date}',
        'No period start has been recorded for ${config.absentDays} days or more. Check whether a record is missing. If you have actually had no period, consider seeing a doctor; life stage and contraception can change bleeding.',
      ),
    );
  }
  final cycles = cyclesFrom(
    logs,
    contextSince: settings['contextSince'] as String?,
  )..sort((a, b) => b.start.compareTo(a.start));
  if (regularForecastAllowed(settings) &&
      cycles
              .take(3)
              .where(
                (c) => c.length < config.minCycle || c.length > config.maxCycle,
              )
              .length >=
          config.repeatedCount) {
    result.add(
      HealthPrompt(
        'variation:${starts.isEmpty ? today : starts.first.date}',
        'Several recorded cycles fall outside ${config.minCycle}–${config.maxCycle} days. Consider discussing the pattern with a clinician. This is an adult reference range, not a diagnosis; adolescent cycles can commonly be 21–45 days.',
      ),
    );
  }
  final dismissed = List<String>.from(
    settings['dismissedAlerts'] as List? ?? [],
  );
  final seen = <String>{};
  return result
      .where((p) => seen.add(p.id.split(':').first))
      .where((p) => !dismissed.contains(p.id))
      .toList();
}

String conditionSummary(String condition, List<DailyLog> logs) {
  final related = templates[condition] ?? [];
  final rows = <String>[];
  for (final tag in related) {
    final count = logs.where((l) => l.tags.contains(tag)).length;
    if (count > 0) rows.add('$tag: $count logged days');
  }
  if (rows.isEmpty) {
    return 'No template-related symptoms logged yet. You can track these observations without having a diagnosis.';
  }
  return '${rows.join('\n')}\nBased on ${logs.length} logged days. Bring the dates, severity and impact to your doctor. These observations do not diagnose $condition.';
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
    if (mounted) setState(() => s[key] = value);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Life situation & templates')),
    body: !ready
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Optional and private. You can change these choices at any time.',
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                key: UniqueKey(),
                initialValue: s['context'] as String? ?? 'Unspecified',
                decoration: const InputDecoration(labelText: 'Life situation'),
                items: [
                  for (final v in contexts)
                    DropdownMenuItem(value: v, child: Text(v)),
                ],
                onChanged: (v) async {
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
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'Changing this starts a separate estimate history from the date you choose. Hormonal contraception, postpartum/breastfeeding and pregnancy pause period and fertility estimates, because bleeding in these situations often doesn\'t follow a cycle.',
              ),
              const Divider(),
              Text(
                'Optional tracking templates',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const Text(
                'Select a template to make related symptoms easier to find. Selecting one does not mean you have the condition.',
              ),
              for (final mode in templates.keys)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(mode),
                  value: (s['modes'] as List? ?? []).contains(mode),
                  onChanged: (v) async {
                    final selected = List<String>.from(
                      s['modes'] as List? ?? [],
                    );
                    v ? selected.add(mode) : selected.remove(mode);
                    await set('modes', selected);
                  },
                ),
              for (final mode in List<String>.from(s['modes'] as List? ?? []))
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$mode · patterns to discuss',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(conditionSummary(mode, logs)),
                      ],
                    ),
                  ),
                ),
              const Divider(),
              Text(
                'Understand your observations',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const Text(
                'Ovulation is the release of an egg. Its timing varies. A calendar cannot confirm it. A sustained temperature rise can be consistent with possible ovulation after the event, but illness, sleep and measurement timing can change readings. Mucus observations and ovulation tests are clues, not proof.\n\nThere are no “safe days” in SheCare. Do not use estimates to prevent pregnancy. You can hide fertility estimates in Settings.',
              ),
              const SizedBox(height: 16),
              const Text(
                'Clinical reference: ACOG, Heavy and Abnormal Periods; NHS, Period Pain and Missed or Late Periods. Safety rules remain configurable engineering defaults pending clinician review.',
              ),
            ],
          ),
  );
}
