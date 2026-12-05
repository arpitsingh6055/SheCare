import 'package:flutter/material.dart';

import 'domain.dart';
import 'health.dart';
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
bool fertilityAllowed(Map<String, dynamic> s) =>
    s['adult'] == true && s['context'] == 'Natural cycles';
String phaseLabel(
  List<DailyLog> logs,
  Map<String, dynamic> s,
  Forecast? forecast,
  DateTime now,
) {
  if (!fertilityAllowed(s)) return 'Your personal rhythm';
  final current = logs.where((l) => l.date == dateKey(now));
  if (current.any((l) => ['Light', 'Medium', 'Heavy'].contains(l.flow))) {
    return 'Bleeding logged';
  }
  final range = fertilityRange(logs, s, forecast);
  if (range == null || forecast!.stale(now)) return 'Phase uncertain';
  if (day(now).isBefore(range.ovulationLow)) {
    return 'Estimated follicular phase';
  }
  if (day(now).isAfter(range.ovulationHigh)) return 'Estimated luteal phase';
  return 'Estimated ovulatory phase';
}

class FertilityRange {
  final DateTime ovulationLow, ovulationHigh, fertileLow, fertileHigh;
  const FertilityRange(
    this.ovulationLow,
    this.ovulationHigh,
    this.fertileLow,
    this.fertileHigh,
  );
}

FertilityRange? fertilityRange(
  List<DailyLog> logs,
  Map<String, dynamic> settings,
  Forecast? forecast,
) {
  if (!fertilityAllowed(settings) ||
      forecast == null ||
      forecast.count < 3 ||
      forecast.deviation > 7) {
    return null;
  }
  final since = settings['contextSince'] as String?;
  final compatible = logs
      .where((l) => since == null || l.date.compareTo(since) >= 0)
      .toList();
  final luteal = lutealEstimate(compatible);
  if (luteal == null) return null;
  final low = forecast.earliest.subtract(Duration(days: luteal.high));
  final high = forecast.latest.subtract(Duration(days: luteal.low));
  if (high.difference(low).inDays > 14) return null;
  return FertilityRange(
    low,
    high,
    low.subtract(const Duration(days: 5)),
    high.add(const Duration(days: 1)),
  );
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
    if (l.flow == 'Heavy' || l.tags.contains('Flooding')) {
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
    appBar: AppBar(title: const Text('Make Avela yours')),
    body: !ready
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Optional and private. No birthday or age-band questions. You can change these choices at any time.',
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                key: UniqueKey(),
                initialValue: s['goal'] as String? ?? 'Understand my patterns',
                decoration: const InputDecoration(labelText: 'Your goal'),
                items: [
                  for (final v in [
                    'Understand my patterns',
                    'Track symptoms',
                    'Trying to conceive',
                  ])
                    DropdownMenuItem(value: v, child: Text(v)),
                ],
                onChanged: (v) async {
                  if (v == 'Trying to conceive' && s['adult'] != true) {
                    await showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Adult confirmation needed'),
                        content: const Text(
                          'Enable adult features below before choosing this goal.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('Okay'),
                          ),
                        ],
                      ),
                    );
                    return;
                  }
                  await set('goal', v);
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: UniqueKey(),
                initialValue: s['context'] as String? ?? 'Unspecified',
                decoration: const InputDecoration(labelText: 'Life context'),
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
                'Changing context starts a separate prediction history. Hormonal contraception, postpartum/breastfeeding and pregnancy pause standard forecasts.',
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Adult fertility features'),
                subtitle: const Text(
                  'Off by default. Requires “I am 18 or older”. Not age verification and not contraception.',
                ),
                value: s['adult'] == true,
                onChanged: (v) async {
                  if (v) {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Adult features'),
                        content: const Text(
                          'I am 18 or older. I understand these uncertain estimates are not contraception or confirmation of ovulation. Only this setting is saved locally.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('I am 18 or older'),
                          ),
                        ],
                      ),
                    );
                    if (yes != true) return;
                  }
                  await set('adult', v);
                  if (!v && s['goal'] == 'Trying to conceive') {
                    await set('goal', 'Understand my patterns');
                  }
                },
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
                'Ovulation is the release of an egg. Its timing varies. A calendar cannot confirm it. A sustained temperature rise can be consistent with possible ovulation after the event, but illness, sleep and measurement timing can change readings. Mucus observations and ovulation tests are clues, not proof.\n\nThere are no “safe days” in Avela. Do not use predictions to prevent pregnancy. Fertility estimates stay hidden without adult confirmation and sufficient compatible personal history.',
              ),
              const SizedBox(height: 16),
              const Text(
                'Clinical reference: ACOG, Heavy and Abnormal Periods; NHS, Period Pain and Missed or Late Periods. Safety rules remain configurable engineering defaults pending clinician review.',
              ),
            ],
          ),
  );
}
