// The long tail of a check-in: every symptom, measurements, medicines and
// where it hurts. Edits the check-in it was opened from, for any date.

import 'package:flutter/material.dart';

import 'domain.dart';
import 'health.dart';
import 'modes.dart';
import 'ui/sheets.dart' show ChoiceRow, fieldLabel, relDay;
import 'ui/tokens.dart';
import 'vault.dart';

class AdvancedLog extends StatefulWidget {
  final DailyLog log;
  final Vault vault;
  const AdvancedLog({super.key, required this.log, required this.vault});
  @override
  State<AdvancedLog> createState() => _AdvancedLogState();
}

const _front = {
  'Head': Offset(.5, .10),
  'Chest': Offset(.5, .30),
  'Abdomen': Offset(.5, .46),
  'Pelvis': Offset(.5, .61),
  'Legs': Offset(.5, .80),
};
const _back = {
  'Upper back': Offset(.5, .30),
  'Lower back': Offset(.5, .46),
  'Hips': Offset(.5, .61),
  'Legs': Offset(.5, .80),
};

class _AdvancedLogState extends State<AdvancedLog> {
  String query = '';
  List<String> custom = [];
  List<String> suggested = [];
  Map<String, dynamic> settings = {};
  bool back = false;

  /// The unit shown. It is only stored together with a reading, so choosing a
  /// unit alone never turns an empty day into a logged one.
  late String temperatureUnit = widget.log.measures['temperatureUnit'] as String? ?? '°C';
  late String weightUnit = widget.log.measures['weightUnit'] as String? ?? 'kg';
  final controllers = <String, TextEditingController>{};
  final form = GlobalKey<FormState>();

  DailyLog get l => widget.log;
  Map<String, dynamic> get m => widget.log.measures;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final s = widget.vault.isOpen ? await widget.vault.settings() : <String, dynamic>{};
    if (!mounted) return;
    setState(() {
      settings = s;
      suggested = List<String>.from(s['modes'] as List? ?? []).expand((m) => templates[m] ?? <String>[]).toSet().toList();
      custom = List<String>.from(s['customTags'] as List? ?? []);
    });
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void put(String key, Object? value) {
    if (value == null || value == '') {
      m.remove(key);
    } else {
      m[key] = value;
    }
  }

  Widget number(String key, String label, {required double min, required double max, String? unitKey, String Function()? unit}) => TextFormField(
    controller: controllers.putIfAbsent(key, () => TextEditingController(text: m[key]?.toString() ?? '')),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, suffixText: unit?.call()),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: (v) {
      if (v == null || v.isEmpty) return null;
      final n = double.tryParse(v);
      String s(double x) => x == x.roundToDouble() ? '${x.round()}' : '$x';
      return n == null || !n.isFinite || n < min || n > max ? 'Enter a number from ${s(min)} to ${s(max)}' : null;
    },
    onChanged: (v) {
      final n = double.tryParse(v);
      final ok = n != null && n.isFinite && n >= min && n <= max;
      put(key, ok ? n : null);
      if (unitKey != null) put(unitKey, ok ? unit!() : null);
    },
  );

  void setTemperatureUnit(String next) {
    if (next == temperatureUnit) return;
    setState(() {
      temperatureUnit = next;
      final value = m['temperature'];
      if (value is num) {
        final converted = double.parse((next == '°F' ? value * 9 / 5 + 32 : (value - 32) * 5 / 9).toStringAsFixed(2));
        m['temperature'] = converted;
        m['temperatureUnit'] = next;
        controllers['temperature']?.text = '$converted';
      }
    });
  }

  /// Tapping the chosen option again clears it.
  Widget choice(String key, List<String> options) => ChoiceRow<String>(
    values: options,
    selected: m[key] as String?,
    label: (v) => v,
    onSelected: (v) => setState(() => put(key, m[key] == v ? null : v)),
  );

  Widget scale(String key, String low, String high) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ChoiceRow<int>(
        values: const [1, 2, 3, 4, 5],
        selected: (m[key] as num?)?.round(),
        label: (v) => '$v',
        onSelected: (v) => setState(() => put(key, (m[key] as num?)?.round() == v ? null : v)),
      ),
      Text('1 is $low, 5 is $high', style: context.type.bodySmall),
    ],
  );

  bool has(String tag) => l.tags.any((x) => canonicalTag(x) == canonicalTag(tag));

  Widget tags(Iterable<String> values) => Wrap(
    spacing: Space.sm,
    children: [
      for (final t in values)
        FilterChip(
          label: Text(t),
          selected: has(t),
          onSelected: (v) => setState(() {
            if (!v) {
              l.tags.removeWhere((x) => canonicalTag(x) == canonicalTag(t));
            } else if (!has(t)) {
              l.tags.add(t);
            }
          }),
        ),
    ],
  );

  Future<void> addTag() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your tag'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    if (name == null || name.isEmpty || custom.contains(name) || tagGroups.values.expand((e) => e).contains(name)) return;
    custom.add(name);
    await widget.vault.set('customTags', custom);
    if (mounted) setState(() => l.tags.add(name));
  }

  Future<void> pickTime() async {
    final parts = (m['temperatureTime'] as String? ?? '').split(':').map(int.tryParse).toList();
    final valid = parts.length == 2 && parts[0] != null && parts[1] != null && parts[0]! < 24 && parts[1]! < 60;
    final t = await showTimePicker(
      context: context,
      initialTime: valid ? TimeOfDay(hour: parts[0]!, minute: parts[1]!) : const TimeOfDay(hour: 7, minute: 0),
    );
    if (t == null || !mounted) return;
    setState(() => m['temperatureTime'] = '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}');
  }

  void toggleRegion(String region) => setState(() {
    final key = 'pain:$region';
    put(key, m[key] != null ? null : (l.pain == 0 ? 5 : l.pain));
  });

  Widget painSlider(String label, int value, ValueChanged<int> onChanged, {int min = 0}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Row(
          children: [
            Expanded(child: Text(label, style: context.type.titleMedium)),
            Text('$value / 10', style: context.type.titleMedium),
          ],
        ),
      ),
      Slider(
        value: value.toDouble().clamp(min.toDouble(), 10),
        min: min.toDouble(),
        max: 10,
        divisions: 10 - min,
        label: '$value',
        semanticFormatterCallback: (v) => '$label, ${v.round()} out of 10',
        onChanged: (v) => onChanged(v.round()),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: Space.md);
    final groups = {...tagGroups, if (custom.isNotEmpty) 'Your tags': custom};
    final hits = groups.values.expand((g) => g).where((t) => t.toLowerCase().contains(query)).toSet();
    final when = relDay(civilDate(l.date));
    final regions = back ? _back : _front;
    final hurting = {..._front.keys, ..._back.keys}.where((r) => m['pain:$r'] != null);
    return Form(
      key: form,
      child: PageFrame(
        title: when == 'Today' ? 'More about today' : 'More about ${when == 'Yesterday' ? 'yesterday' : when}',
        intro: 'Fill in only what matters. It is saved when you save the check-in.',
        footer: FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(context);
          },
          child: const Text('Done'),
        ),
        children: [
          if (suggested.isNotEmpty) PageSection(title: 'From your templates', children: [tags(suggested)]),
          PageSection(
            title: 'Symptoms',
            children: [
              TextField(
                decoration: const InputDecoration(labelText: 'Search symptoms', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: Space.sm),
              if (query.isNotEmpty)
                hits.isEmpty
                    ? Text('Nothing matches. You can add it as your own tag.', style: context.type.bodyMedium)
                    : tags(hits)
              else
                for (final g in groups.entries)
                  ExpansionTile(
                    key: PageStorageKey(g.key),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: Space.sm),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    shape: const Border(),
                    title: Text(g.key),
                    subtitle: g.value.any(has) ? Text(g.value.where(has).join(', ')) : null,
                    children: [tags(g.value)],
                  ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: const Icon(Icons.add),
                  label: const Text('Create your own tag'),
                  onPressed: addTag,
                ),
              ),
            ],
          ),
          PageSection(
            title: 'Mood, energy and sleep',
            children: [
              Text('Mood', style: context.type.titleMedium),
              scale('mood', 'low', 'good'),
              gap,
              Text('Energy', style: context.type.titleMedium),
              scale('energy', 'low', 'high'),
              gap,
              number('sleepHours', 'Sleep, in hours', min: 0, max: 24),
            ],
          ),
          if (!isPregnant(settings))
            PageSection(
              title: 'Fertility signs',
              children: [
                Text('Basal temperature', style: context.type.titleMedium),
                ChoiceRow<String>(values: const ['°C', '°F'], selected: temperatureUnit, label: (v) => v, onSelected: setTemperatureUnit),
                const SizedBox(height: Space.sm),
                number(
                  'temperature',
                  'Reading',
                  min: temperatureUnit == '°F' ? 86 : 30,
                  max: temperatureUnit == '°F' ? 113 : 45,
                  unitKey: 'temperatureUnit',
                  unit: () => temperatureUnit,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Time measured'),
                  subtitle: Text(m['temperatureTime'] as String? ?? 'Not recorded'),
                  trailing: m['temperatureTime'] == null
                      ? Icon(Icons.schedule, color: context.tone.inkSoft)
                      : IconButton(
                          tooltip: 'Clear time',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => m.remove('temperatureTime')),
                        ),
                  onTap: pickTime,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Temperature may be disturbed'),
                  subtitle: const Text(
                    'Illness, interrupted sleep or unusual timing. Excludes this reading from shift detection.',
                  ),
                  value: m['temperatureDisturbed'] == true,
                  onChanged: (v) => setState(() => put('temperatureDisturbed', v ? true : null)),
                ),
                fieldLabel(context, 'Cervical mucus'),
                choice('mucus', const ['Dry', 'Sticky', 'Creamy', 'Watery', 'Slippery / stretchy', 'Unsure']),
                if (fertilityAllowed(settings)) ...[
                  fieldLabel(context, 'Ovulation test'),
                  ChoiceRow<String>(
                    values: const ['negative', 'positive', 'unclear'],
                    selected: lhResult(l),
                    label: (v) => '${v[0].toUpperCase()}${v.substring(1)}',
                    onSelected: (v) => setState(() => setLhResult(l, lhResult(l) == v ? null : v)),
                  ),
                ],
              ],
            ),
          PageSection(
            title: 'Clots',
            children: [
              ChoiceRow<String>(
                values: const ['None', 'Small', 'Large'],
                selected: l.clots,
                label: (v) => switch (v) {
                  'Small' => 'Small (under a coin)',
                  'Large' => 'Large (coin-sized or bigger)',
                  _ => 'None',
                },
                onSelected: (v) => setState(() => l.clots = v),
              ),
            ],
          ),
          PageSection(
            title: 'Where does it hurt?',
            intro: 'Tap the figure or a name, then set how strong it is.',
            children: [
              painSlider('Overall pain', l.pain, (v) => setState(() => l.pain = v)),
              const SizedBox(height: Space.sm),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Front')),
                  ButtonSegment(value: true, label: Text('Back')),
                ],
                selected: {back},
                onSelectionChanged: (v) => setState(() => back = v.single),
              ),
              gap,
              // The chips below do the same for a screen reader.
              ExcludeSemantics(
                child: Center(
                  child: SizedBox(
                    width: 220,
                    height: 320,
                    child: CustomPaint(
                      painter: BodyPainter(back: back, fill: context.tone.raised, stroke: context.tone.inkSoft),
                      child: Stack(
                        children: [
                          for (final r in regions.entries)
                            Positioned(
                              left: r.value.dx * 220 - 24,
                              top: r.value.dy * 320 - 24,
                              child: InkResponse(
                                radius: 24,
                                onTap: () => toggleRegion(r.key),
                                child: SizedBox.square(
                                  dimension: 48,
                                  child: Center(child: _RegionDot(on: m['pain:${r.key}'] != null)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Wrap(
                spacing: Space.sm,
                children: [
                  for (final r in regions.keys)
                    FilterChip(label: Text(r), selected: m['pain:$r'] != null, onSelected: (_) => toggleRegion(r)),
                ],
              ),
              for (final r in hurting)
                Padding(
                  padding: const EdgeInsets.only(top: Space.md),
                  child: painSlider(r, (m['pain:$r'] as num).round(), min: 1, (v) => setState(() => m['pain:$r'] = v)),
                ),
            ],
          ),
          PageSection(
            title: 'Weight and medicines',
            children: [
              ChoiceRow<String>(
                values: const ['kg', 'lb'],
                selected: weightUnit,
                label: (v) => v,
                onSelected: (v) => setState(() {
                  weightUnit = v;
                  if (m['weight'] != null) m['weightUnit'] = v;
                }),
              ),
              const SizedBox(height: Space.sm),
              number('weight', 'Weight', min: 1, max: 1500, unitKey: 'weightUnit', unit: () => weightUnit),
              for (final (key, label) in const [('medications', 'Medications'), ('supplements', 'Supplements')]) ...[
                gap,
                TextFormField(
                  initialValue: m[key] as String? ?? '',
                  maxLength: 2000,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: label,
                    hintText: 'Name, dose, time',
                    counterText: '',
                  ),
                  onChanged: (v) => put(key, v.trim().isEmpty ? null : v),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RegionDot extends StatelessWidget {
  final bool on;
  const _RegionDot({required this.on});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.medium),
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: on ? t.period : t.card,
        shape: BoxShape.circle,
        border: Border.all(color: on ? t.period : t.inkSoft, width: 1.5),
      ),
      child: Icon(on ? Icons.check : Icons.add, size: 18, color: on ? t.card : t.inkSoft),
    );
  }
}

class BodyPainter extends CustomPainter {
  final bool back;
  final Color fill, stroke;
  BodyPainter({required this.back, required this.fill, required this.stroke});
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = fill;
    final line = Paint()
      ..color = stroke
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
  bool shouldRepaint(BodyPainter old) => old.back != back || old.fill != fill || old.stroke != stroke;
}
