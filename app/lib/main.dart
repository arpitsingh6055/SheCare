import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'domain.dart';
import 'vault.dart';
import 'health.dart';
import 'advanced.dart';
import 'modes.dart';
import 'reports.dart';
import 'backup_page.dart';

const platform = MethodChannel('app.avela/privacy');
const clay = Color(0xFFAF5947),
    plum = Color(0xFF442C42),
    ivory = Color(0xFFFAF6EF);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Avela());
}

String pretty(DateTime date) => DateFormat('MMM d').format(date);

class Avela extends StatefulWidget {
  const Avela({super.key});
  @override
  State<Avela> createState() => _AvelaState();
}

class _AvelaState extends State<Avela> with WidgetsBindingObserver {
  final vault = Vault();
  final nav = GlobalKey<NavigatorState>();
  bool ready = false,
      created = false,
      unlocked = false,
      busy = false,
      bio = false,
      authPrompt = false,
      foreground = true;
  String? error;
  List<DailyLog> logs = [];
  Map<String, dynamic> settings = {};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    init();
  }

  Future<void> init() async {
    try {
      created = await vault.exists();
      bio = await vault.hasBiometric();
    } catch (_) {
      error = 'Secure storage is unavailable. Your data has not been reset.';
    }
    if (mounted) setState(() => ready = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground &&
        (!authPrompt ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached)) {
      lock();
    }
  }

  void lock() {
    nav.currentState?.popUntil((r) => r.isFirst);
    unawaited(vault.lock().then((_) => init()));
    if (mounted) {
      setState(() {
        unlocked = false;
        logs = [];
        settings = {};
      });
    }
  }

  Future<void> refresh() async {
    final l = await vault.logs();
    final s = await vault.settings();
    bio = await vault.hasBiometric();
    if (mounted && vault.isOpen) {
      setState(() {
        logs = l;
        settings = s;
      });
    }
  }

  Future<void> authenticate(String pin, {bool biometric = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      authPrompt = biometric;
      if (biometric) {
        await vault.unlockBiometric();
      } else if (created) {
        await vault.unlock(pin);
      } else {
        await vault.create(pin);
        created = true;
      }
      authPrompt = false;
      if (!foreground) {
        await vault.lock();
        return;
      }
      await refresh();
      await platform.invokeMethod<void>(
        'secure',
        settings['screenshots'] != false,
      );
      if (mounted) setState(() => unlocked = true);
    } catch (e) {
      created = await vault.exists();
      if (mounted) {
        setState(
          () => error = e is StateError ? e.message : 'Could not unlock. Check your PIN or use PIN instead of biometrics.',
        );
      }
    } finally {
      authPrompt = false;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) {
      final scheme = ColorScheme.fromSeed(
        seedColor: clay,
        brightness: b,
        surface: b == Brightness.light ? ivory : const Color(0xFF211B22),
      );
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface,
          centerTitle: false,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        textTheme: TextTheme(
          headlineLarge: TextStyle(
            fontFamily: 'serif',
            fontSize: 36,
            color: scheme.onSurface,
          ),
          headlineMedium: TextStyle(
            fontFamily: 'serif',
            fontSize: 28,
            color: scheme.onSurface,
          ),
        ),
      );
    }

    return MaterialApp(
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      title: 'Avela',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: settings['theme'] == 'dark'
          ? ThemeMode.dark
          : settings['theme'] == 'light'
          ? ThemeMode.light
          : ThemeMode.system,
      home: !ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : !unlocked
          ? LockPage(
              created: created,
              busy: busy,
              error: error,
              biometric: bio,
              onUnlock: authenticate,
              onRecover: () => nav.currentState?.push(
                MaterialPageRoute<void>(
                  builder: (_) => BackupPage(
                    vault: vault,
                    recovery: true,
                    onRecovered: lock,
                  ),
                ),
              ),
            )
          : Shell(
              logs: logs,
              settings: settings,
              vault: vault,
              onRefresh: refresh,
              onLock: lock,
              onBiometric: (enabled) async {
                authPrompt = true;
                try {
                  await vault.enableBiometric(enabled);
                  bio = enabled;
                } finally {
                  authPrompt = false;
                }
              },
            ),
    );
  }
}

class LockPage extends StatefulWidget {
  final VoidCallback? onRecover;
  final bool created, busy, biometric;
  final String? error;
  final Future<void> Function(String, {bool biometric}) onUnlock;
  const LockPage({
    super.key,
    this.onRecover,
    required this.created,
    required this.busy,
    required this.biometric,
    required this.error,
    required this.onUnlock,
  });
  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  final pin = TextEditingController(), confirm = TextEditingController();
  bool accepted = false;
  String? localError;
  @override
  void dispose() {
    pin.dispose();
    confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(28),
            children: [
              const Icon(Icons.spa_outlined, size: 40, color: clay),
              const SizedBox(height: 16),
              Text(
                'Avela',
                style: Theme.of(context).textTheme.headlineLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                widget.created
                    ? 'A little space, just for you.'
                    : 'Your rhythm, gently understood.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              if (!widget.created) ...[
                const Text(
                  'Private by design. Your records stay encrypted on this phone. No accounts or tracking. For ages 13 and older.',
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: accepted,
                  onChanged: (v) => setState(() => accepted = v!),
                  title: const Text(
                    'I understand: Avela is not a diagnostic tool or contraception.',
                  ),
                ),
                const Text(
                  'Create a 6–12 digit PIN. There is no email reset. Keep an encrypted backup once backup setup is available.',
                ),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: pin,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(12),
                ],
                decoration: const InputDecoration(labelText: 'App PIN'),
              ),
              if (!widget.created) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(12),
                  ],
                  decoration: const InputDecoration(labelText: 'Confirm PIN'),
                ),
              ],
              if (widget.error != null || localError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    localError ?? widget.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: widget.busy
                    ? null
                    : () async {
                        if (!widget.created &&
                            (!accepted ||
                                pin.text.length < 6 ||
                                pin.text != confirm.text)) {
                          setState(
                            () => localError = 'Accept the notice and enter matching PINs of at least 6 digits.',
                          );
                          return;
                        }
                        setState(() => localError = null);
                        final value = pin.text;
                        pin.clear();
                        confirm.clear();
                        await widget.onUnlock(value, biometric: false);
                      },
                child: Text(
                  widget.busy
                      ? 'Unlocking securely…'
                      : widget.created
                      ? 'Unlock'
                      : 'Create private space',
                ),
              ),
              if (widget.created && widget.biometric)
                TextButton.icon(
                  onPressed: widget.busy
                      ? null
                      : () => widget.onUnlock('', biometric: true),
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Use biometrics'),
                ),
              TextButton(
                onPressed: widget.onRecover,
                child: const Text('Recover from an encrypted backup'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Shell extends StatefulWidget {
  final List<DailyLog> logs;
  final Map<String, dynamic> settings;
  final Vault vault;
  final Future<void> Function() onRefresh;
  final VoidCallback onLock;
  final Future<void> Function(bool) onBiometric;
  const Shell({
    super.key,
    required this.logs,
    required this.settings,
    required this.vault,
    required this.onRefresh,
    required this.onLock,
    required this.onBiometric,
  });
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  List<DayPattern> get patterns =>
      fertilityAllowed(widget.settings) && phasePatterns(widget.logs).isNotEmpty
      ? phasePatterns(widget.logs)
      : dayPatterns(widget.logs);
  int tab = 0;
  DateTime month = day(DateTime.now());
  List<Cycle> get cycles => cyclesFrom(
    widget.logs,
    contextSince: widget.settings['contextSince'] as String?,
  );
  DailyLog? get lastStart {
    final s = widget.logs.where((l) => l.periodStart).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return s.isEmpty ? null : s.first;
  }

  Forecast? get forecast =>
      lastStart == null || !regularForecastAllowed(widget.settings)
      ? null
      : predict(cycles, civilDate(lastStart!.date));
  Future<void> edit(DateTime date) async {
    final found = widget.logs.where((l) => l.date == dateKey(date));
    final log = found.isEmpty
        ? DailyLog(date: dateKey(date))
        : DailyLog.fromJson(found.first.toJson());
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LogPage(log: log, vault: widget.vault),
      ),
    );
    if (widget.vault.isOpen) await widget.onRefresh();
  }

  Widget card(List<Widget> children) => Card(
    elevation: 0,
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
  Widget title(String value) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Text(value, style: Theme.of(context).textTheme.headlineLarge),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('Avela', style: Theme.of(context).textTheme.headlineMedium),
      actions: [
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.tune),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SettingsPage(
                vault: widget.vault,
                settings: widget.settings,
                onChanged: widget.onRefresh,
                onBiometric: widget.onBiometric,
                onErased: widget.onLock,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Lock Avela',
          onPressed: widget.onLock,
          icon: const Icon(Icons.lock_outline),
        ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: tab == 0
            ? home()
            : tab == 1
            ? logHub()
            : tab == 2
            ? calendar()
            : insights(),
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) => setState(() => tab = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          icon: Icon(Icons.add_circle_outline),
          label: 'Log',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          label: 'Calendar',
        ),
        NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Insights'),
      ],
    ),
  );
  List<Widget> home() {
    final f = forecast;
    final start = lastStart;
    final current = start == null
        ? null
        : day(DateTime.now()).difference(civilDate(start.date)).inDays + 1;
    return [
      for (final prompt in healthPrompts(
        widget.logs,
        widget.settings,
        DateTime.now(),
      ))
        card([
          const Icon(Icons.favorite_outline, color: clay),
          Text(prompt.message),
          TextButton(
            onPressed: () async {
              final ids = List<String>.from(
                widget.settings['dismissedAlerts'] as List? ?? [],
              )..add(prompt.id);
              await widget.vault.set('dismissedAlerts', ids);
              await widget.onRefresh();
            },
            child: const Text('Dismiss this observation'),
          ),
        ]),
      title('Your rhythm,\ngently understood.'),
      card([
        if (MediaQuery.textScalerOf(context).scale(16) > 22)
          Text(
            current == null ? 'Welcome' : 'Cycle day $current',
            style: Theme.of(context).textTheme.headlineMedium,
          )
        else
          Center(
            child: SizedBox(
              width: 240,
              height: 240,
              child: CustomPaint(
                painter: RingPainter(
                  current == null || f == null
                      ? 0
                      : ((current - 1) / f.mean).clamp(0, 1),
                  color:
                      phaseLabel(
                        widget.logs,
                        widget.settings,
                        f,
                        DateTime.now(),
                      ).contains('follicular')
                      ? const Color(0xFF667951)
                      : phaseLabel(
                          widget.logs,
                          widget.settings,
                          f,
                          DateTime.now(),
                        ).contains('ovulatory')
                      ? const Color(0xFFAD772A)
                      : phaseLabel(
                          widget.logs,
                          widget.settings,
                          f,
                          DateTime.now(),
                        ).contains('luteal')
                      ? plum
                      : clay,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(current == null ? 'Welcome' : 'Cycle day'),
                      Text(
                        current == null ? '◦' : '$current',
                        style: Theme.of(context).textTheme.headlineLarge
                            ?.copyWith(fontSize: 64),
                      ),
                      Text(
                        phaseLabel(
                          widget.logs,
                          widget.settings,
                          f,
                          DateTime.now(),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Center(
          child: Text(
            f == null
                ? 'Learning your rhythm'
                : f.stale(DateTime.now())
                ? 'Prediction needs an update'
                : 'Next period may start',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            f == null
                ? 'Log past periods to begin'
                : '${pretty(f.earliest)} – ${pretty(f.latest)}',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            f == null
                ? 'No assumed 28-day cycle.'
                : '${f.confidence} confidence · ${f.count} cycles',
            textAlign: TextAlign.center,
          ),
        ),
        if (f != null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Confidence describes available evidence, not a probability.',
            ),
          ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => edit(DateTime.now()),
            child: const Text('Log today'),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      card([
        Text(
          'A moment to check in',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 10),
        const Text(
          'A few observations today can help you understand patterns over time. Missing days are okay.',
        ),
        TextButton(
          onPressed: () => edit(DateTime.now()),
          child: const Text('How are you feeling?'),
        ),
      ]),
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Estimates, not certainty. Not contraception.',
          textAlign: TextAlign.center,
        ),
      ),
    ];
  }

  List<Widget> logHub() => [
    title('Your daily notes'),
    FilledButton.icon(
      onPressed: () => edit(DateTime.now()),
      icon: const Icon(Icons.add),
      label: const Text('Log today'),
    ),
    TextButton(
      onPressed: () async {
        final d = await showDatePicker(
          context: context,
          firstDate: DateTime(1970),
          lastDate: DateTime.now(),
          initialDate: DateTime.now(),
        );
        if (d != null) await edit(d);
      },
      child: const Text('Add a past day'),
    ),
    if (widget.logs.isEmpty)
      card([
        const Text(
          'Start with today, or add earlier period starts to make predictions more personal.',
        ),
      ]),
    ...widget.logs.map(
      (l) => Card(
        child: ListTile(
          title: Text(DateFormat.yMMMd().format(civilDate(l.date))),
          subtitle: Text(
            '${l.flow} · Pain ${l.pain}/10${l.periodStart ? ' · Period start' : ''}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => edit(civilDate(l.date)),
        ),
      ),
    ),
  ];
  List<Widget> calendar() {
    final first = DateTime.utc(month.year, month.month);
    final days = DateTime.utc(month.year, month.month + 1, 0).day;
    final f = forecast;
    final fertility = fertilityRange(widget.logs, widget.settings, f);
    return [
      title('Your calendar'),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: () => setState(
              () => month = DateTime.utc(month.year, month.month - 1),
            ),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              DateFormat.yMMMM().format(month),
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            onPressed: () => setState(
              () => month = DateTime.utc(month.year, month.month + 1),
            ),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      Row(
        children: [
          for (final d in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
            Expanded(child: Center(child: Text(d))),
        ],
      ),
      const SizedBox(height: 8),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: first.weekday - 1 + days,
        itemBuilder: (context, i) {
          final n = i - first.weekday + 2;
          if (n < 1) return const SizedBox.shrink();
          final date = DateTime.utc(month.year, month.month, n);
          final recorded = widget.logs.any(
            (l) => l.date == dateKey(date) && l.flow != 'None',
          );
          final fertile =
              fertility != null &&
              !date.isBefore(fertility.fertileLow) &&
              !date.isAfter(fertility.fertileHigh);
          final predicted =
              f != null &&
              !date.isBefore(f.earliest) &&
              !date.isAfter(f.latest);
          final today = dateKey(date) == dateKey(DateTime.now());
          return Semantics(
            label:
                '${DateFormat.yMMMMd().format(date)}${recorded ? ', bleeding logged' : ''}${predicted ? ', estimated period start range' : ''}',
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: recorded
                    ? clay.withValues(alpha: .25)
                    : predicted
                    ? clay.withValues(alpha: .08)
                    : fertile
                    ? const Color(0xFF667951).withValues(alpha: .16)
                    : null,
                side: BorderSide(
                  color: today
                      ? plum
                      : predicted
                      ? clay
                      : Colors.transparent,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: date.isAfter(day(DateTime.now()))
                  ? null
                  : () => edit(date),
              child: Text('$n${recorded ? '•' : ''}'),
            ),
          );
        },
      ),
      const SizedBox(height: 20),
      const Text('• Bleeding logged   /   Outline: estimated start range'),
      if (fertility != null)
        const Text(
          'Sage: possible fertile window · low-confidence estimate, not contraception.',
        ),
      card([
        const Text(
          'Ranges can change as you log. A predicted start range is not a forecast of bleeding on every shaded day.',
        ),
      ]),
    ];
  }

  List<Widget> insights() => [
    title('Your patterns'),
    FilledButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ReportsPage(vault: widget.vault),
        ),
      ),
      icon: const Icon(Icons.description_outlined),
      label: const Text('Prepare doctor report'),
    ),
    if (fertilityAllowed(widget.settings))
      card([
        Text(
          'Personal fertility estimates',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        Text(
          lutealEstimate(widget.logs) == null
              ? 'At least three completed cycles with a qualifying temperature shift are needed for a personal luteal-length range.'
              : 'Estimated luteal length: ${lutealEstimate(widget.logs)!.low}–${lutealEstimate(widget.logs)!.high} days · ${lutealEstimate(widget.logs)!.count} cycles',
        ),
        Text(
          fertilityRange(widget.logs, widget.settings, forecast) == null
              ? 'No reliable personal fertile range to show yet.'
              : 'Estimated ovulation: ${pretty(fertilityRange(widget.logs, widget.settings, forecast)!.ovulationLow)} – ${pretty(fertilityRange(widget.logs, widget.settings, forecast)!.ovulationHigh)}\nPossible fertile window: ${pretty(fertilityRange(widget.logs, widget.settings, forecast)!.fertileLow)} – ${pretty(fertilityRange(widget.logs, widget.settings, forecast)!.fertileHigh)}',
        ),
        const Text(
          'Low-confidence heuristic. This does not confirm ovulation and is not contraception.',
        ),
      ]),
    card([
      Text(
        'Your month, in observations',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      Text(
        '${widget.logs.where((l) => l.date.startsWith(dateKey(DateTime.now()).substring(0, 7))).length} days logged this month. Missing days are not symptom-free days.',
      ),
      Text(
        '${widget.logs.where((l) => l.date.startsWith(dateKey(DateTime.now()).substring(0, 7)) && l.pain >= 7).length} logged days with pain 7 or higher.',
      ),
    ]),
    card([
      Text(
        'Mood, energy & sleep',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const Text(
        'Observed cycle-day groups. At least 3 cycles and 5 measurements per group are needed.',
      ),
      if (patterns.isEmpty)
        const Text(
          'Keep logging what matters. Patterns will appear when there is enough history.',
        ),
      for (final p in patterns)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${p.label} · ${p.days} logged days'),
              Text(
                'Energy ${p.energy?.toStringAsFixed(1) ?? '—'}/5 · Mood ${p.mood?.toStringAsFixed(1) ?? '—'}/5 · Sleep ${p.sleep?.toStringAsFixed(1) ?? '—'} h',
              ),
              if (p.energy != null)
                Semantics(
                  label: 'Mean energy ${p.energy!.toStringAsFixed(1)} out of 5',
                  child: LinearProgressIndicator(
                    value: p.energy! / 5,
                    minHeight: 8,
                  ),
                ),
            ],
          ),
        ),
      ...symptomPatterns(widget.logs).map(
        (s) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(s),
        ),
      ),
      const Text(
        'Associations, not causes. Logging habits can affect these observations.',
      ),
    ]),
    card([
      Text(
        'Temperature observations',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      if (temperatureShifts(widget.logs).isEmpty)
        const Text(
          'No qualifying sustained rise yet. Nine consecutive undisturbed daily readings are needed.',
        ),
      for (final d in temperatureShifts(widget.logs).reversed.take(5))
        Text('${pretty(d)} · sustained temperature rise'),
      const Text(
        'A temperature shift may be consistent with possible ovulation; it does not confirm it. Never use this rule for contraception.',
      ),
    ]),
    card([
      Text('Cycle history', style: Theme.of(context).textTheme.headlineMedium),
      Text(
        cycles.isEmpty
            ? 'Add at least two period starts to see a completed cycle.'
            : '${cycles.length} completed cycles',
      ),
      ...cycles.reversed.map(
        (c) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${pretty(c.start)} · ${c.length} days'),
          subtitle: Text(
            c.excluded
                ? 'Excluded from predictions'
                : 'Included in predictions',
          ),
          trailing: Switch(
            value: !c.excluded,
            onChanged: (v) async {
              final log = widget.logs.firstWhere(
                (l) => l.date == dateKey(c.start),
              );
              log.excluded = !v;
              await widget.vault.save(log);
              await widget.onRefresh();
            },
          ),
        ),
      ),
      const Text('Excluded cycles remain in your records.'),
    ]),
  ];
}

class RingPainter extends CustomPainter {
  final double progress;
  final Color color;
  RingPainter(this.progress, {this.color = clay});
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(12, 12, size.width - 24, size.height - 24);
    for (var i = 0; i < 36; i++) {
      final paint = Paint()
        ..color = i / 36 < progress ? color : color.withValues(alpha: .12)
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawArc(
        rect,
        -math.pi / 2 + i * math.pi * 2 / 36,
        .10,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.progress != progress || old.color != color;
}

class LogPage extends StatefulWidget {
  final DailyLog log;
  final Vault vault;
  const LogPage({super.key, required this.log, required this.vault});
  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  late final notes = TextEditingController(text: widget.log.notes);
  bool busy = false;
  String? error;
  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.log;
    return Scaffold(
      appBar: AppBar(title: const Text('Daily check-in')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            DateFormat.yMMMMEEEEd().format(civilDate(l.date)),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 24),
          Text('Flow', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final v in ['None', 'Spotting', 'Light', 'Medium', 'Heavy'])
                ChoiceChip(
                  label: Text(v),
                  selected: l.flow == v,
                  onSelected: (_) => setState(() => l.flow = v),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('First day of a new period'),
            subtitle: const Text('Spotting alone does not start a cycle.'),
            value: l.periodStart,
            onChanged: (v) => setState(() => l.periodStart = v),
          ),
          const SizedBox(height: 16),
          Text(
            'Pain · ${l.pain} / 10',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          Slider(
            value: l.pain.toDouble(),
            min: 0,
            max: 10,
            divisions: 10,
            label: '${l.pain} of 10',
            semanticFormatterCallback: (v) => 'Pain ${v.round()} out of 10',
            onChanged: (v) => setState(() => l.pain = v.round()),
          ),
          const SizedBox(height: 16),
          const Text('Clots'),
          Wrap(
            spacing: 8,
            children: [
              for (final v in ['None', 'Small', 'Large'])
                ChoiceChip(
                  label: Text(v),
                  selected: l.clots == v,
                  onSelected: (_) => setState(() => l.clots = v),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'How are you feeling?',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in favorites)
                FilterChip(
                  label: Text(t),
                  selected: l.tags.contains(t),
                  onSelected: (v) =>
                      setState(() => v ? l.tags.add(t) : l.tags.remove(t)),
                ),
            ],
          ),
          TextButton.icon(
            icon: const Icon(Icons.tune),
            label: Text('More symptoms & measurements · ${l.tags.length} tags'),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AdvancedLog(log: l, vault: widget.vault),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
          TextField(
            controller: notes,
            maxLines: 4,
            maxLength: 4000,
            decoration: const InputDecoration(labelText: 'A note for yourself'),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (l.periodStart &&
                        (l.flow == 'None' || l.flow == 'Spotting')) {
                      setState(
                        () => error = 'Choose period flow before marking a new period start.',
                      );
                      return;
                    }
                    setState(() => busy = true);
                    l.notes = notes.text;
                    try {
                      await widget.vault.save(l);
                      if (context.mounted) Navigator.pop(context);
                    } catch (_) {
                      if (mounted) {
                        setState(() {
                          busy = false;
                          error = 'Could not save. Unlock and try again.';
                        });
                      }
                    }
                  },
            child: Text(busy ? 'Saving…' : 'Save check-in'),
          ),
          TextButton(
            onPressed: () async {
              final yes = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Delete this day?'),
                  content: const Text(
                    'This also removes its period-start marker, if present.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Keep'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (yes == true) {
                await widget.vault.delete(l.date);
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Delete day'),
          ),
        ],
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  final VoidCallback onErased;
  final Vault vault;
  final Map<String, dynamic> settings;
  final Future<void> Function() onChanged;
  final Future<void> Function(bool) onBiometric;
  const SettingsPage({
    super.key,
    required this.onErased,
    required this.vault,
    required this.settings,
    required this.onChanged,
    required this.onBiometric,
  });
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final s = Map<String, dynamic>.from(widget.settings);
  String? error;
  Future<void> set(String k, dynamic v) async {
    await widget.vault.set(k, v);
    if (mounted) setState(() => s[k] = v);
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Your private space')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Only you control this space. Your health records stay encrypted on this device.',
        ),
        const SizedBox(height: 24),
        DropdownButtonFormField<String>(
          initialValue: s['theme'] as String? ?? 'system',
          decoration: const InputDecoration(labelText: 'Appearance'),
          items: [
            for (final v in ['system', 'light', 'dark'])
              DropdownMenuItem(value: v, child: Text(v)),
          ],
          onChanged: (v) => set('theme', v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Goals, life context & condition templates'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ModesPage(vault: widget.vault),
              ),
            );
            if (widget.vault.isOpen) {
              final updated = await widget.vault.settings();
              if (mounted) setState(() => s.addAll(updated));
              await widget.onChanged();
            }
          },
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          title: const Text('Biometric unlock'),
          subtitle: const Text(
            'Optional strong biometrics. Your app PIN remains available.',
          ),
          value: s['bio'] == true,
          onChanged: (v) async {
            try {
              await widget.onBiometric(v);
              await set('bio', v);
            } catch (_) {
              if (mounted) {
                setState(
                  () => error = 'Biometric setup unavailable. Use your PIN; your vault is unchanged.',
                );
              }
            }
          },
        ),
        SwitchListTile(
          title: const Text('Block screenshots'),
          value: s['screenshots'] != false,
          onChanged: (v) async {
            await platform.invokeMethod<void>('secure', v);
            await set('screenshots', v);
          },
        ),
        ListTile(
          title: const Text('Discreet daily reminder'),
          subtitle: Text(
            s['reminder'] == true
                ? 'Around ${s['reminderTime'] ?? '20:00'} · Android may delay delivery'
                : 'Off',
          ),
          trailing: Switch(
            value: s['reminder'] == true,
            onChanged: (v) async {
              final time = v
                  ? await showTimePicker(
                      context: context,
                      initialTime: const TimeOfDay(hour: 20, minute: 0),
                    )
                  : const TimeOfDay(hour: 20, minute: 0);
              if (time == null) return;
              await set('reminder', v);
              await set(
                'reminderTime',
                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
              );
              await platform.invokeMethod<void>('reminder', {
                'enabled': v,
                'hour': time.hour,
                'minute': time.minute,
              });
            },
          ),
        ),
        if (error != null) Text(error!),
        const SizedBox(height: 24),
        const Text(
          'Avela is not a diagnostic tool or contraception. Predictions describe uncertain patterns, not medical conclusions.',
        ),
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Encrypted backup & restore'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BackupPage(vault: widget.vault),
              ),
            );
            if (widget.vault.isOpen) {
              final updated = await widget.vault.settings();
              if (mounted) {
                setState(() {
                  s.clear();
                  s.addAll(updated);
                });
              }
              await widget.onChanged();
            }
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Doctor report & CSV'),
          trailing: const Icon(Icons.description_outlined),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ReportsPage(vault: widget.vault),
            ),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Share a snapshot'),
          subtitle: const Text(
            'Choose and preview every time. No ongoing access.',
          ),
          trailing: const Icon(Icons.share_outlined),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ReportsPage(vault: widget.vault, snapshot: true),
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Neutral name and icon'),
          subtitle: const Text(
            'Appears as Notes in the launcher. Android settings can still reveal Avela.',
          ),
          value: s['disguise'] == true,
          onChanged: (v) async {
            await platform.invokeMethod('disguise', v);
            await set('disguise', v);
          },
        ),
        TextButton(
          onPressed: () async {
            final yes = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Delete all local records?'),
                content: const Text(
                  'This removes the local vault and access keys. Exported copies and backups are not deleted. You cannot undo this without a backup and its recovery key.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Keep records'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Delete all'),
                  ),
                ],
              ),
            );
            if (yes == true) {
              await platform.invokeMethod('reminder', {'enabled': false});
              await platform.invokeMethod('disguise', false);
              await platform.invokeMethod('clearPendingBackup');
              await widget.vault.erase();
              widget.onErased();
            }
          },
          child: const Text('Delete all local data'),
        ),
        const Text(
          'Keep both a current encrypted backup and its recovery key. No online recovery exists. Clinical thresholds are configurable engineering defaults pending clinician review.',
        ),
      ],
    ),
  );
}
