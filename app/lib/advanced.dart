import 'package:flutter/material.dart';

import 'domain.dart';
import 'health.dart';
import 'vault.dart';
import 'modes.dart';

class AdvancedLog extends StatefulWidget {
  final DailyLog log;
  final Vault vault;
  const AdvancedLog({super.key, required this.log, required this.vault});
  @override
  State<AdvancedLog> createState() => _AdvancedLogState();
}

class _AdvancedLogState extends State<AdvancedLog> {
  String query = '';
  List<String> custom = [];
  List<String> suggested = [];
  bool back = false;
  final controllers = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final s = await widget.vault.settings();
    suggested = List<String>.from(s['modes'] as List? ?? [])
        .expand((m) => templates[m] ?? <String>[])
        .toSet()
        .toList();
    if (mounted) {
      setState(
        () => custom = List<String>.from(s['customTags'] as List? ?? []),
      );
    }
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget number(String key, String label, {double? min, double? max}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: TextFormField(
          controller: controllers.putIfAbsent(
            key,
            () => TextEditingController(
              text: widget.log.measures[key]?.toString() ?? '',
            ),
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: (v) {
            if (v == null || v.isEmpty) return null;
            final n = double.tryParse(v);
            return n == null ||
                    !n.isFinite ||
                    (min != null && n < min) ||
                    (max != null && n > max)
                ? 'Enter a valid value${min != null ? ' ($min–$max)' : ''}'
                : null;
          },
          onChanged: (v) {
            final n = double.tryParse(v);
            if (n != null &&
                n.isFinite &&
                (min == null || n >= min) &&
                (max == null || n <= max)) {
              widget.log.measures[key] = n;
            } else {
              widget.log.measures.remove(key);
            }
          },
        ),
      );
  Widget choice(String key, String label, List<String> options) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: DropdownButtonFormField<String>(
      initialValue: widget.log.measures[key] as String?,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: '', child: Text('Not recorded')),
        for (final v in options) DropdownMenuItem(value: v, child: Text(v)),
      ],
      onChanged: (v) => setState(() {
        if (key == 'temperatureUnit') {
          final old = widget.log.measures[key] as String? ?? '°C';
          final next = v == null || v.isEmpty ? '°C' : v;
          final value = widget.log.measures['temperature'];
          if (value is num && old != next) {
            final converted = next == '°F'
                ? value * 9 / 5 + 32
                : (value - 32) * 5 / 9;
            widget.log.measures['temperature'] = double.parse(
              converted.toStringAsFixed(2),
            );
            controllers['temperature']?.text = converted.toStringAsFixed(2);
          }
        }
        if (v == null || v.isEmpty) {
          widget.log.measures.remove(key);
        } else {
          widget.log.measures[key] = v;
        }
      }),
    ),
  );
  final form = GlobalKey<FormState>();
  @override
  Widget build(BuildContext context) {
    final l = widget.log;
    return Scaffold(
      appBar: AppBar(title: const Text('More about today')),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Choose only what matters today. Changes are saved with your daily check-in.',
            ),
            const SizedBox(height: 16),
            if (suggested.isNotEmpty) ...[
              const Text('From your templates'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in suggested)
                    FilterChip(
                      label: Text(t),
                      selected: l.tags.contains(t),
                      onSelected: (v) =>
                          setState(() => v ? l.tags.add(t) : l.tags.remove(t)),
                    ),
                ],
              ),
            ],
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search symptoms',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => query = v.toLowerCase()),
            ),
            for (final group in {...tagGroups, 'Your tags': custom}.entries)
              if (group.value.any((t) => t.toLowerCase().contains(query)))
                ExpansionTile(
                  key: ValueKey('${group.key}:$query'),
                  initiallyExpanded: query.isNotEmpty,
                  title: Text(group.key),
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in group.value.where(
                          (t) => t.toLowerCase().contains(query),
                        ))
                          FilterChip(
                            label: Text(t),
                            selected: l.tags.contains(t),
                            onSelected: (v) => setState(
                              () => v ? l.tags.add(t) : l.tags.remove(t),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Create your own tag'),
              onPressed: () async {
                final c = TextEditingController();
                final name = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Your tag'),
                    content: TextField(
                      controller: c,
                      maxLength: 40,
                      decoration: const InputDecoration(labelText: 'Name'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, c.text.trim()),
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                );
                if (name != null &&
                    name.isNotEmpty &&
                    !custom.contains(name) &&
                    !tagGroups.values.expand((e) => e).contains(name)) {
                  custom.add(name);
                  await widget.vault.set('customTags', custom);
                  if (mounted) setState(() => l.tags.add(name));
                }
              },
            ),
            const Divider(),
            Text(
              'Measurements',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            number('energy', 'Energy · 1 low to 5 high', min: 1, max: 5),
            number('mood', 'Mood · 1 low to 5 high', min: 1, max: 5),
            number('sleepHours', 'Sleep · hours', min: 0, max: 24),
            choice('temperatureUnit', 'Temperature unit', ['°C', '°F']),
            number(
              'temperature',
              'Basal temperature',
              min: l.measures['temperatureUnit'] == '°F' ? 86 : 30,
              max: l.measures['temperatureUnit'] == '°F' ? 113 : 45,
            ),
            TextFormField(
              initialValue: l.measures['temperatureTime'] as String? ?? '',
              decoration: const InputDecoration(
                labelText: 'Measurement time · HH:MM',
              ),
              onChanged: (v) => l.measures['temperatureTime'] = v,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Temperature may be disturbed'),
              subtitle: const Text(
                'Illness, interrupted sleep or unusual timing. Excludes this reading from shift detection.',
              ),
              value: l.measures['temperatureDisturbed'] == true,
              onChanged: (v) =>
                  setState(() => l.measures['temperatureDisturbed'] = v),
            ),
            choice('mucus', 'Cervical mucus', [
              'Dry',
              'Sticky',
              'Creamy',
              'Watery',
              'Slippery / stretchy',
              'Unsure',
            ]),
            choice('ovulationTest', 'Ovulation test', [
              'Negative',
              'Positive',
              'Unclear',
            ]),
            choice('weightUnit', 'Weight unit', ['kg', 'lb']),
            number('weight', 'Weight', min: 1, max: 1500),
            TextFormField(
              initialValue: l.measures['medications'] as String? ?? '',
              maxLength: 2000,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Medications · name, dose, time',
              ),
              onChanged: (v) => l.measures['medications'] = v,
            ),
            TextFormField(
              initialValue: l.measures['supplements'] as String? ?? '',
              maxLength: 2000,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Supplements · name, dose, time',
              ),
              onChanged: (v) => l.measures['supplements'] = v,
            ),
            const Divider(),
            Text(
              'Where does it hurt?',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Front')),
                ButtonSegment(value: true, label: Text('Back')),
              ],
              selected: {back},
              onSelectionChanged: (v) => setState(() => back = v.single),
            ),
            Center(
              child: SizedBox(
                width: 220,
                height: 320,
                child: CustomPaint(
                  painter: BodyPainter(back: back),
                  child: Stack(
                    children: [
                      for (final r
                          in (back
                                  ? {
                                      'Upper back': const Offset(.5, .30),
                                      'Lower back': const Offset(.5, .48),
                                      'Hips': const Offset(.5, .60),
                                      'Legs': const Offset(.5, .80),
                                    }
                                  : {
                                      'Head': const Offset(.5, .10),
                                      'Chest': const Offset(.5, .30),
                                      'Abdomen': const Offset(.5, .46),
                                      'Pelvis': const Offset(.5, .59),
                                      'Legs': const Offset(.5, .80),
                                    })
                              .entries)
                        Positioned(
                          left: r.value.dx * 220 - 24,
                          top: r.value.dy * 320 - 24,
                          child: IconButton.filledTonal(
                            tooltip: r.key,
                            onPressed: () => setState(
                              () => l.measures['pain:${r.key}'] =
                                  l.measures['pain:${r.key}'] != null
                                  ? null
                                  : l.pain,
                            ),
                            icon: Icon(
                              l.measures['pain:${r.key}'] != null
                                  ? Icons.check
                                  : Icons.add,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const Text(
              'Accessible region list · choose a severity for each location',
            ),
            for (final region in [
              'Head',
              'Chest',
              'Abdomen',
              'Pelvis',
              'Upper back',
              'Lower back',
              'Hips',
              'Legs',
            ])
              ExpansionTile(
                title: Text(region),
                subtitle: Text(
                  l.measures['pain:$region'] == null
                      ? 'Not recorded'
                      : '${l.measures['pain:$region']} / 10',
                ),
                children: [
                  Slider(
                    value: (l.measures['pain:$region'] as num? ?? 0).toDouble(),
                    min: 0,
                    max: 10,
                    divisions: 10,
                    label: '${l.measures['pain:$region'] ?? 0}',
                    onChanged: (v) =>
                        setState(() => l.measures['pain:$region'] = v.round()),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => l.measures.remove('pain:$region')),
                    child: const Text('Clear location'),
                  ),
                ],
              ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(context);
              },
              child: const Text('Done · return to check-in'),
            ),
          ],
        ),
      ),
    );
  }
}

class BodyPainter extends CustomPainter {
  final bool back;
  BodyPainter({required this.back});
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFAF5947).withValues(alpha: .15);
    final line = Paint()
      ..color = const Color(0xFFAF5947)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final head = Rect.fromCircle(
      center: Offset(size.width * .5, size.height * .1),
      radius: 22,
    );
    canvas.drawOval(head, paint);
    canvas.drawOval(head, line);
    final body = Path()
      ..moveTo(88, 61)
      ..lineTo(65, 80)
      ..lineTo(35, 160)
      ..lineTo(49, 166)
      ..lineTo(79, 107)
      ..lineTo(77, 193)
      ..lineTo(83, 302)
      ..lineTo(101, 302)
      ..lineTo(110, 215)
      ..lineTo(119, 302)
      ..lineTo(137, 302)
      ..lineTo(143, 193)
      ..lineTo(141, 107)
      ..lineTo(171, 166)
      ..lineTo(185, 160)
      ..lineTo(155, 80)
      ..lineTo(132, 61)
      ..close();
    canvas.drawPath(body, paint);
    canvas.drawPath(body, line);
    if (back) {
      canvas.drawLine(const Offset(110, 75), const Offset(110, 186), line);
    }
  }

  @override
  bool shouldRepaint(BodyPainter old) => old.back != back;
}
