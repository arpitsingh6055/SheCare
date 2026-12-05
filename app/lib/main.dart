import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'backup_page.dart';
import 'domain.dart';
import 'modes.dart';
import 'period_actions.dart';
import 'reminders.dart';
import 'reports.dart';
import 'ui/calendar_view.dart';
import 'ui/insights_view.dart';
import 'ui/scope.dart';
import 'ui/sheets.dart';
import 'ui/today.dart';
import 'ui/tokens.dart';
import 'vault.dart';

const platform = MethodChannel('app.avela/privacy');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Avela());
}

class Avela extends StatefulWidget {
  const Avela({super.key});
  @override
  State<Avela> createState() => _AvelaState();
}

enum Phase { loading, onboarding, locked, open }

class _AvelaState extends State<Avela> with WidgetsBindingObserver {
  final vault = Vault();
  final nav = GlobalKey<NavigatorState>();
  Phase phase = Phase.loading;
  bool busy = false, bio = false, authPrompt = false, foreground = true, hasPin = false;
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
      final exists = await vault.exists();
      hasPin = exists && await vault.hasPin();
      bio = hasPin && await vault.hasBiometric();
      if (!exists) {
        phase = Phase.onboarding;
      } else if (!hasPin) {
        await vault.openWithoutPin();
        await refresh();
        await applyScreenPrivacy();
        phase = Phase.open;
      } else {
        phase = Phase.locked;
      }
    } catch (_) {
      error = 'Secure storage is unavailable. Your data has not been reset.';
      phase = Phase.locked;
    }
    if (mounted) setState(() {});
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
        phase == Phase.open &&
        hasPin &&
        (!authPrompt ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached)) {
      lock();
    }
  }

  /// Closes the database and returns to the lock screen (or reopens straight
  /// away when no PIN is set, for example after a restore).
  void lock() {
    nav.currentState?.popUntil((r) => r.isFirst);
    setState(() {
      phase = Phase.loading;
      logs = [];
      settings = {};
    });
    unawaited(vault.lock().then((_) => init()));
  }

  Future<void> refresh() async {
    if (!vault.isOpen) return;
    final l = await vault.logs();
    final s = await vault.settings();
    hasPin = await vault.hasPin();
    bio = hasPin && await vault.hasBiometric();
    if (mounted && vault.isOpen) {
      setState(() {
        logs = l;
        settings = s;
      });
    }
    unawaited(resync(l, s));
  }

  Future<void> applyScreenPrivacy() async {
    try {
      await platform.invokeMethod<void>('secure', settings['screenshots'] != false);
    } on MissingPluginException {
      // tests
    }
  }

  Future<void> unlock(String pin, {bool biometric = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      authPrompt = biometric;
      if (biometric) {
        await vault.unlockBiometric();
      } else {
        await vault.unlock(pin);
      }
      authPrompt = false;
      if (!foreground) {
        await vault.lock();
        return;
      }
      await refresh();
      await applyScreenPrivacy();
      if (mounted) setState(() => phase = Phase.open);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is StateError ? e.message : 'Couldn\'t unlock. Check your PIN.');
      }
    } finally {
      authPrompt = false;
      if (mounted) setState(() => busy = false);
    }
  }

  /// Finishes onboarding: creates the encrypted space, then saves the
  /// periods and choices the user entered.
  Future<void> finishOnboarding(OnboardingResult r) async {
    if (r.pin == null) {
      await vault.createWithoutPin();
    } else {
      await vault.create(r.pin!);
    }
    await vault.set('fertility', r.fertility);
    await vault.set('screenshots', true);
    var current = <DailyLog>[];
    final today = day(DateTime.now());
    for (final start in r.starts..sort()) {
      final change = startPeriod(current, start, 'Medium', DateTime.now());
      for (final l in change.save) {
        await vault.save(l);
      }
      current = await vault.logs();
      // With a typical length, record the end so the calendar and averages
      // show whole periods. The latest one stays open if it may still be going.
      if (r.periodDays != null) {
        final end = start.add(Duration(days: r.periodDays! - 1));
        if (end.isBefore(today)) {
          for (final l in endPeriod(current, end, DateTime.now()).save) {
            await vault.save(l);
          }
          current = await vault.logs();
        }
      }
    }
    await refresh();
    await applyScreenPrivacy();
    if (mounted) setState(() => phase = Phase.open);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      title: 'Avela',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (settings['theme']) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      },
      home: switch (phase) {
        Phase.loading => const Scaffold(body: SizedBox.shrink()),
        Phase.onboarding => Onboarding(
          onDone: finishOnboarding,
          onRecover: () => nav.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => BackupPage(vault: vault, recovery: true, onRecovered: lock)),
          ),
        ),
        Phase.locked => LockPage(
          busy: busy,
          error: error,
          biometric: bio,
          onUnlock: unlock,
          onRecover: () => nav.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => BackupPage(vault: vault, recovery: true, onRecovered: lock)),
          ),
        ),
        Phase.open => AppScope(
          logs: logs,
          settings: settings,
          vault: vault,
          refresh: refresh,
          lock: lock,
          child: Shell(
            hasPin: hasPin,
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
        ),
      },
    );
  }
}

class OnboardingResult {
  final List<DateTime> starts;
  final bool fertility;
  final String? pin;

  /// Typical period length the user chose, or null for "not sure".
  final int? periodDays;
  OnboardingResult(this.starts, this.fertility, this.pin, this.periodDays);
}

/// Four short steps. Only the first (understanding what the app is) is
/// required; every other step can be skipped.
class Onboarding extends StatefulWidget {
  final Future<void> Function(OnboardingResult) onDone;
  final VoidCallback onRecover;
  const Onboarding({super.key, required this.onDone, required this.onRecover});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  final starts = <DateTime>[];
  bool fertility = true, busy = false;
  int? periodDays = 5;
  final pin = TextEditingController(), confirm = TextEditingController();
  String? error;

  @override
  void dispose() {
    pin.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> finish(String? chosenPin) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onDone(OnboardingResult(starts, fertility, chosenPin, periodDays));
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn\'t set up secure storage on this phone. Nothing was saved.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [welcome, lastPeriod, fertilityStep, lockStep];
    return Scaffold(
      appBar: step == 0
          ? null
          : AppBar(
              leading: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: busy ? null : () => setState(() => step--)),
              title: Text('Step $step of 3', style: context.type.bodySmall),
            ),
      body: SafeArea(child: pages[step](context)),
    );
  }

  Widget frame(BuildContext context, {required String title, String? body, required List<Widget> children, required List<Widget> actions}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.lg),
              children: [
                Semantics(header: true, child: Text(title, style: context.type.headlineLarge)),
                if (body != null) ...[
                  const SizedBox(height: Space.md),
                  Text(body, style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft)),
                ],
                const SizedBox(height: Space.xl),
                ...children,
                if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.lg),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: actions),
          ),
        ],
      );

  Widget welcome(BuildContext context) {
    Widget point(IconData icon, String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: context.tone.period),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(title, style: context.type.titleMedium), Text(body, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft))],
            ),
          ),
        ],
      ),
    );
    return frame(
      context,
      title: 'Avela',
      body: 'A calm, private place to keep track of your cycle.',
      children: [
        point(Icons.phone_android, 'Stays on this phone', 'Your records are encrypted on this device. No account, no cloud, no ads or tracking.'),
        point(Icons.event_note_outlined, 'Estimates, not certainty', 'Period and fertile-day dates are calendar estimates. They improve as you log.'),
        point(Icons.health_and_safety_outlined, 'Not for contraception', 'Avela can\'t confirm ovulation, prevent pregnancy or diagnose anything.'),
      ],
      actions: [
        FilledButton(onPressed: () => setState(() => step = 1), child: const Text('I understand, let\'s start')),
        TextButton(onPressed: widget.onRecover, child: const Text('Restore from an encrypted backup')),
      ],
    );
  }

  Widget lastPeriod(BuildContext context) {
    final today = day(DateTime.now());
    final sorted = [...starts]..sort((a, b) => b.compareTo(a));
    return frame(
      context,
      title: 'When did your last period start?',
      body: 'A rough date is fine. Adding one or two earlier periods makes the first estimate more personal.',
      children: [
        if (starts.isEmpty)
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final d in [today, today.subtract(const Duration(days: 1))])
                ActionChip(label: Text(relDay(d)), onPressed: () => setState(() => starts.add(d))),
              ActionChip(
                avatar: const Icon(Icons.event_outlined, size: 18),
                label: const Text('Pick a date'),
                onPressed: () async {
                  final d = await pickDay(context, help: 'First day of your last period');
                  if (d != null) setState(() => starts.add(day(d)));
                },
              ),
            ],
          )
        else ...[
          for (final d in sorted)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.water_drop, color: context.tone.period),
              title: Text(longDate(d)),
              subtitle: Text(d == sorted.first ? 'Last period' : 'Earlier period'),
              trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.close), onPressed: () => setState(() => starts.remove(d))),
            ),
          if (starts.length < 6)
            TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              icon: const Icon(Icons.add),
              label: const Text('Add an earlier period'),
              onPressed: () async {
                final earliest = sorted.last;
                final d = await pickDay(
                  context,
                  initial: earliest.subtract(const Duration(days: 28)),
                  help: 'First day of an earlier period',
                );
                if (d == null) return;
                final x = day(d);
                if (starts.any((s) => (s.difference(x).inDays).abs() < 15)) {
                  if (context.mounted) toast(context, 'That\'s too close to another period start.');
                  return;
                }
                setState(() => starts.add(x));
              },
            ),
          fieldLabel(context, 'How long does a period usually last?'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final n in [3, 4, 5, 6, 7])
                ChoiceChip(label: Text('$n days'), selected: periodDays == n, onSelected: (_) => setState(() => periodDays = n)),
              ChoiceChip(label: const Text('Not sure'), selected: periodDays == null, onSelected: (_) => setState(() => periodDays = null)),
            ],
          ),
        ],
      ],
      actions: [
        FilledButton(onPressed: () => setState(() => step = 2), child: Text(starts.isEmpty ? 'Skip for now' : 'Continue')),
      ],
    );
  }

  Widget fertilityStep(BuildContext context) => frame(
    context,
    title: 'Show estimated fertile days?',
    body: 'Some people use these to plan for pregnancy or to understand their body. They are calendar estimates, shown in green on the calendar.',
    children: [
      RadioGroup<bool>(
        groupValue: fertility,
        onChanged: (v) => setState(() => fertility = v!),
        child: const Column(
          children: [
            RadioListTile<bool>(
              contentPadding: EdgeInsets.zero,
              value: true,
              title: Text('Yes, show them'),
              subtitle: Text('Estimated ovulation and fertile window'),
            ),
            RadioListTile<bool>(contentPadding: EdgeInsets.zero, value: false, title: Text('No, just periods')),
          ],
        ),
      ),
      const SizedBox(height: Space.md),
      Text('They can\'t confirm ovulation and must not be used as contraception. You can change this in Settings.', style: context.type.bodySmall),
    ],
    actions: [FilledButton(onPressed: () => setState(() => step = 3), child: const Text('Continue'))],
  );

  Widget lockStep(BuildContext context) => frame(
    context,
    title: 'Lock with a PIN?',
    body: 'Your records are encrypted either way. A PIN also stops someone using your unlocked phone from opening Avela.',
    children: [
      _PinField(controller: pin, label: 'Choose a 6–12 digit PIN'),
      const SizedBox(height: Space.md),
      _PinField(controller: confirm, label: 'Enter it again'),
      const SizedBox(height: Space.md),
      Text('There\'s no email reset. If you forget your PIN you\'ll need an encrypted backup to recover your records.', style: context.type.bodySmall),
    ],
    actions: [
      FilledButton(
        onPressed: busy
            ? null
            : () {
                if (pin.text.length < 6 || pin.text != confirm.text) {
                  setState(() => error = 'Enter the same PIN twice, at least 6 digits.');
                  return;
                }
                finish(pin.text);
              },
        child: Text(busy ? 'Setting up…' : 'Use this PIN'),
      ),
      TextButton(onPressed: busy ? null : () => finish(null), child: const Text('Not now')),
    ],
  );
}

class _PinField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool autofocus;
  const _PinField({required this.controller, required this.label, this.autofocus = false});
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    obscureText: true,
    enableSuggestions: false,
    autocorrect: false,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
    decoration: InputDecoration(labelText: label),
  );
}

/// Asks for a new PIN twice. Owns its controllers so they outlive the
/// dialog's closing animation.
class _PinDialog extends StatefulWidget {
  final String title;
  const _PinDialog({required this.title});
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final a = TextEditingController(), b = TextEditingController();
  String? error;
  @override
  void dispose() {
    a.dispose();
    b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PinField(controller: a, label: '6–12 digits', autofocus: true),
        const SizedBox(height: Space.md),
        _PinField(controller: b, label: 'Enter it again'),
        if (error != null) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          if (a.text.length < 6 || a.text != b.text) {
            setState(() => error = 'Enter the same PIN twice, at least 6 digits.');
            return;
          }
          Navigator.pop(context, a.text);
        },
        child: const Text('Save'),
      ),
    ],
  );
}

class LockPage extends StatefulWidget {
  final VoidCallback? onRecover;
  final bool busy, biometric;
  final String? error;
  final Future<void> Function(String, {bool biometric}) onUnlock;
  const LockPage({super.key, this.onRecover, required this.busy, required this.biometric, required this.error, required this.onUnlock});
  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  final pin = TextEditingController();
  final focus = FocusNode();
  @override
  void dispose() {
    pin.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LockPage old) {
    super.didUpdateWidget(old);
    // After a wrong PIN, put the cursor back so the next try is one step.
    if (widget.error != null && !widget.busy && old.busy) focus.requestFocus();
  }

  void submit() {
    final v = pin.text;
    pin.clear();
    widget.onUnlock(v, biometric: false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(Space.xl),
            children: [
              Icon(Icons.lock_outline, size: 32, color: context.tone.period),
              const SizedBox(height: Space.lg),
              Text('Avela is locked', style: context.type.headlineLarge, textAlign: TextAlign.center),
              const SizedBox(height: Space.xl),
              TextField(
                controller: pin,
                focusNode: focus,
                autofocus: !widget.biometric,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => submit(),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
                decoration: const InputDecoration(labelText: 'PIN'),
              ),
              if (widget.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: Space.md),
                  child: Text(widget.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: Space.lg),
              FilledButton(onPressed: widget.busy ? null : submit, child: Text(widget.busy ? 'Unlocking…' : 'Unlock')),
              if (widget.biometric)
                TextButton.icon(
                  onPressed: widget.busy ? null : () => widget.onUnlock('', biometric: true),
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Use fingerprint or face'),
                ),
              TextButton(onPressed: widget.onRecover, child: const Text('Forgot PIN? Restore from a backup')),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Three destinations: Today (answers + action), Calendar (plan and edit),
/// Insights (history and trends). Settings sits behind one icon.
class Shell extends StatefulWidget {
  final bool hasPin;
  final Future<void> Function(bool) onBiometric;
  const Shell({super.key, required this.hasPin, required this.onBiometric});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;

  void openSettings() {
    final scope = AppScope.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListenableScope(
          parent: scope,
          builder: (s) => SettingsPage(scope: s, onBiometric: widget.onBiometric),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [DateFormat('EEEE, MMM d').format(DateTime.now()), 'Calendar', 'Insights'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[tab], style: tab == 0 ? context.type.titleMedium?.copyWith(color: context.tone.inkSoft) : context.type.titleLarge),
        actions: [
          IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: openSettings),
          const SizedBox(width: Space.sm),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(
          index: tab,
          children: [TodayView(onOpenSettings: openSettings), const CalendarView(), const InsightsView()],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.wb_sunny_outlined), selectedIcon: Icon(Icons.wb_sunny), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Calendar'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Insights'),
        ],
      ),
    );
  }
}

/// Pushed routes sit outside the AppScope in the tree. This keeps them in sync
/// by re-reading records and settings after each change.
class ListenableScope extends StatefulWidget {
  final AppScope parent;
  final Widget Function(AppScope) builder;
  const ListenableScope({super.key, required this.parent, required this.builder});
  @override
  State<ListenableScope> createState() => _ListenableScopeState();
}

class _ListenableScopeState extends State<ListenableScope> {
  late List<DailyLog> logs = widget.parent.logs;
  late Map<String, dynamic> settings = widget.parent.settings;

  Future<void> refresh() async {
    await widget.parent.refresh();
    if (!widget.parent.vault.isOpen) return;
    final l = await widget.parent.vault.logs();
    final s = await widget.parent.vault.settings();
    if (mounted) {
      setState(() {
        logs = l;
        settings = s;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope(
      logs: logs,
      settings: settings,
      vault: widget.parent.vault,
      refresh: refresh,
      lock: widget.parent.lock,
      child: const SizedBox.shrink(),
    );
    return AppScope(
      logs: logs,
      settings: settings,
      vault: widget.parent.vault,
      refresh: refresh,
      lock: widget.parent.lock,
      child: Builder(builder: (_) => widget.builder(scope)),
    );
  }
}

class SettingsPage extends StatefulWidget {
  final AppScope scope;
  final Future<void> Function(bool) onBiometric;
  const SettingsPage({super.key, required this.scope, required this.onBiometric});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool? hasPin, bio;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final p = await widget.scope.vault.hasPin();
    final b = await widget.scope.vault.hasBiometric();
    if (mounted) {
      setState(() {
        hasPin = p;
        bio = b;
      });
    }
  }

  AppScope get scope => widget.scope;
  Map<String, dynamic> get s => scope.settings;

  Future<void> setReminders(ReminderPrefs p) async {
    if (p.any && !ReminderPrefs.from(s).any) {
      await requestNotificationPermission();
    }
    await scope.setSetting('reminders', p.toJson());
    if (s['reminder'] == true) await scope.setSetting('reminder', false); // migrated
  }

  Future<String?> askPin(String title) => showDialog<String>(context: context, builder: (_) => _PinDialog(title: title));

  @override
  Widget build(BuildContext context) {
    final r = ReminderPrefs.from(s);
    final t = TimeOfDay(hour: r.hour, minute: r.minute);
    Widget link(IconData icon, String title, String? sub, VoidCallback onTap) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
    Widget toggle(String title, String? sub, bool value, ValueChanged<bool> onChanged, {IconData? icon}) => SwitchListTile(
      secondary: icon == null ? null : Icon(icon),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      value: value,
      onChanged: onChanged,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxl),
        children: [
          const SectionLabel('Privacy & lock'),
          toggle(
            'App lock',
            hasPin == true ? 'PIN required to open. Locks when you leave the app.' : 'Off. Records are still encrypted on this phone.',
            hasPin == true,
            icon: Icons.lock_outline,
            (v) async {
              if (v) {
                final pin = await askPin('Choose a PIN');
                if (pin == null) return;
                await scope.vault.setPin(pin);
              } else {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Turn off app lock?'),
                    content: const Text('Anyone using your unlocked phone could open Avela. Your records stay encrypted on the device.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep lock')),
                      TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Turn off')),
                    ],
                  ),
                );
                if (ok != true) return;
                await scope.vault.removePin();
                await scope.setSetting('bio', false);
              }
              await scope.refresh();
              await load();
            },
          ),
          if (hasPin == true) ...[
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Change PIN'),
              onTap: () async {
                final pin = await askPin('New PIN');
                if (pin == null) return;
                await scope.vault.setPin(pin);
                if (context.mounted) toast(context, 'PIN changed');
              },
            ),
            toggle('Fingerprint or face unlock', 'Strong biometrics only. Your PIN still works.', bio == true, icon: Icons.fingerprint, (v) async {
              try {
                await widget.onBiometric(v);
                await scope.setSetting('bio', v);
                await load();
              } catch (_) {
                if (context.mounted) toast(context, 'Biometric unlock isn\'t available on this phone. Your PIN still works.');
              }
            }),
          ],
          toggle('Hide content in app switcher and screenshots', null, s['screenshots'] != false, icon: Icons.visibility_off_outlined, (v) async {
            await platform.invokeMethod<void>('secure', v);
            await scope.setSetting('screenshots', v);
          }),
          toggle(
            'Neutral app icon',
            'Shows as "Notes" with a plain icon in your launcher. Android settings still show the real name.',
            s['disguise'] == true,
            icon: Icons.apps_outlined,
            (v) async {
              await platform.invokeMethod('disguise', v);
              await scope.setSetting('disguise', v);
            },
          ),
          const SectionLabel('Reminders'),
          toggle('Before your period', 'Two days before the estimated window', r.period, (v) => setReminders(r.copyWith(period: v))),
          if (scope.showFertility)
            toggle('Fertile window', 'When the estimated window begins', r.fertile, (v) => setReminders(r.copyWith(fertile: v))),
          toggle('Late period', 'If nothing is logged 3 days after the window', r.late, (v) => setReminders(r.copyWith(late: v))),
          toggle('Daily check-in', null, r.daily, (v) => setReminders(r.copyWith(daily: v))),
          ListTile(
            title: const Text('Reminder time'),
            subtitle: Text(t.format(context)),
            trailing: const Icon(Icons.schedule),
            onTap: () async {
              final picked = await showTimePicker(context: context, initialTime: t);
              if (picked != null) await setReminders(r.copyWith(hour: picked.hour, minute: picked.minute));
            },
          ),
          toggle(
            'Describe reminders',
            r.detailed
                ? 'Reminders say what they are about. The lock screen still shows only "A gentle reminder".'
                : 'Off: every reminder just says "A gentle reminder".',
            r.detailed,
            (v) => setReminders(r.copyWith(detailed: v)),
          ),
          const SectionLabel('Estimates'),
          toggle('Show estimated fertile days', 'Calendar estimate, not contraception', scope.showFertility, (v) => scope.setSetting('fertility', v)),
          link(Icons.tune, 'Life situation & symptom templates',
              regularForecastAllowed(s) ? null : 'Estimates paused: ${s['context']}', () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ModesPage(vault: scope.vault)));
            await scope.refresh();
          }),
          link(Icons.help_outline, 'How estimates work', null, () => openSheet<void>(context, const EstimateExplainer())),
          const SectionLabel('Your data'),
          link(Icons.shield_outlined, 'Encrypted backup & restore', 'A file only you can open, with your recovery key', () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BackupPage(vault: scope.vault)));
            await scope.refresh();
          }),
          link(Icons.description_outlined, 'Export for a doctor (PDF or CSV)', 'Not encrypted. You choose dates and fields first.',
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportsPage(vault: scope.vault)))),
          link(Icons.ios_share, 'Share a snapshot', 'Pick exactly what to share, once',
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportsPage(vault: scope.vault, snapshot: true)))),
          ListTile(
            leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
            title: Text('Delete all data', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            subtitle: const Text('Removes everything stored by Avela on this phone'),
            onTap: () async {
              final yes = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Delete all data?'),
                  content: const Text(
                    'This permanently deletes your records, settings, reminders and keys from this phone. Backup or export files you saved elsewhere are not touched. This can\'t be undone without a backup.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Delete everything'),
                    ),
                  ],
                ),
              );
              if (yes != true) return;
              await platform.invokeMethod('reminder', {'enabled': false});
              await platform.invokeMethod('disguise', false);
              await platform.invokeMethod('clearPendingBackup');
              await scope.vault.erase();
              scope.lock();
            },
          ),
          const SectionLabel('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'system', label: Text('Auto')),
                ButtonSegment(value: 'light', label: Text('Light')),
                ButtonSegment(value: 'dark', label: Text('Dark')),
              ],
              selected: {s['theme'] as String? ?? 'system'},
              onSelectionChanged: (v) => scope.setSetting('theme', v.first),
            ),
          ),
          const SectionLabel('About'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Text(
              'Avela keeps everything on this phone. It has no account, no internet permission in release builds, no analytics and no ads.\n\n'
              'Period, ovulation and fertile-window dates are calendar estimates for information only. They can\'t confirm ovulation, aren\'t a method of contraception and aren\'t a medical diagnosis or treatment. Talk to a doctor about anything that worries you.',
              style: context.type.bodySmall,
            ),
          ),
          if (hasPin == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, 0),
              child: OutlinedButton.icon(onPressed: scope.lock, icon: const Icon(Icons.lock_outline), label: const Text('Lock now')),
            ),
        ],
      ),
    );
  }
}
