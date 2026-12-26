import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backup_page.dart';
import 'domain.dart';
import 'modes.dart';
import 'period_actions.dart';
import 'reminders.dart';
import 'reports.dart';
import 'ui/art.dart';
import 'ui/calendar_view.dart';
import 'ui/insights_view.dart';
import 'ui/lock_page.dart';
import 'ui/onboarding.dart';
import 'ui/pin_pad.dart';
import 'ui/scope.dart';
import 'ui/sheets.dart';
import 'ui/today.dart';
import 'ui/tokens.dart';
import 'vault.dart';

export 'ui/onboarding.dart' show Onboarding, OnboardingResult;

const platform = MethodChannel('app.avela/privacy');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  runApp(const Avela());
}

/// Adds the bundled font and illustration licences to the in-app licence page.
void registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Fluent Emoji (Microsoft)'],
      await rootBundle.loadString('assets/licenses/fluentui-emoji-LICENSE.txt'),
    );
    yield LicenseEntryWithLineBreaks(['Plus Jakarta Sans'], await rootBundle.loadString('assets/fonts/PlusJakartaSans-OFL.txt'));
    yield LicenseEntryWithLineBreaks(['Noto Sans'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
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
  int? pinLength;
  DateTime? lockedUntil;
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
      pinLength = hasPin ? await vault.pinLength() : null;
      lockedUntil = hasPin ? await vault.lockedUntil() : null;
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
      DateTime? until;
      try {
        until = await vault.lockedUntil();
      } catch (_) {}
      if (mounted) {
        setState(() {
          lockedUntil = until;
          error = until != null ? null : e is StateError ? e.message : 'Couldn\'t unlock. Check your PIN.';
        });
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
    if (r.contraceptionMethod != null) await vault.set(contraceptionMethodKey, r.contraceptionMethod);
    if (r.context != null) {
      if (r.context == pregnancyContext) {
        final preg = enterPregnancySettings(
          const {},
          lmp: r.starts.isEmpty ? null : r.starts.last,
          dueDate: r.dueDate,
          today: DateTime.now(),
        );
        for (final k in ['context', 'contextSince', 'pregnancyLmp', 'pregnancyDue', 'pregnancyPrevContext']) {
          if (preg[k] != null) await vault.set(k, preg[k]);
        }
      } else {
        await vault.set('context', r.context);
        if (r.context != naturalContext) {
          await vault.set('contextSince', dateKey(DateTime.now()));
        }
      }
    }
    if (r.context != pregnancyContext) {
      await vault.saveAll(recallLogs(r.periods, r.periodDays, DateTime.now()), const []);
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
      title: 'SheCare',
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
          pinLength: pinLength,
          error: error,
          biometric: bio,
          lockedUntil: lockedUntil,
          onUnlock: unlock,
          onRecover: () => nav.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => BackupPage(vault: vault, recovery: true, onRecovered: lock)),
          ),
        ),
        Phase.open => DayRefresher(
          // Reminders are planned from the estimate, so re-plan them too.
          onNewDay: () => unawaited(refresh()),
          builder: (context, today) => AppScope(
            logs: logs,
            settings: settings,
            vault: vault,
            refresh: refresh,
            lock: lock,
            child: Shell(
              today: today,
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
        ),
      },
    );
  }
}

/// Four destinations behind a floating group of round buttons: Today,
/// Calendar, Insights and Settings. No app bar: each tab draws its own header
/// on the gradient canvas.
class Shell extends StatefulWidget {
  final bool hasPin;
  final Future<void> Function(bool) onBiometric;

  /// A new value (the next day) resets Calendar to the current month and day.
  final DateTime? today;
  const Shell({super.key, required this.hasPin, required this.onBiometric, this.today});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;

  void go(int i) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (i != tab) HapticFeedback.selectionClick();
    setState(() => tab = i);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      body: Atmosphere(
        child: Stack(
          children: [
            Positioned.fill(
              child: SafeArea(
                bottom: false,
                child: IndexedStack(
                  index: tab,
                  children: [
                    TodayView(onOpenCalendar: () => go(1)),
                    CalendarView(key: ValueKey(widget.today)),
                    const InsightsView(),
                    SettingsPage(scope: scope, onBiometric: widget.onBiometric, embedded: true),
                  ],
                ),
              ),
            ),
            // Content fades out before it reaches the navigation, so text never
            // shows around or through it.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: navClearance + MediaQuery.paddingOf(context).bottom,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, .45, 1],
                      colors: [context.tone.bg.withValues(alpha: 0), context.tone.bg.withValues(alpha: .92), context.tone.bg],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: Space.lg,
              right: Space.lg,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: FloatingNav(index: tab, onSelect: go),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The floating navigation: one solid bar with an icon and a word for each
/// destination. The current one is a filled black pill.
class FloatingNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const FloatingNav({super.key, required this.index, required this.onSelect});

  static const items = [
    (Icons.water_drop, Icons.water_drop_outlined, 'Today'),
    (Icons.calendar_month, Icons.calendar_month_outlined, 'Calendar'),
    (Icons.auto_graph, Icons.auto_graph_outlined, 'Insights'),
    (Icons.settings, Icons.settings_outlined, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: t.line),
          boxShadow: t.softShadow,
        ),
        // Material keeps navigation labels small so four still fit; the full
        // name is in the tooltip and the screen-reader label.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavButton(
                    icon: i == index ? items[i].$1 : items[i].$2,
                    label: items[i].$3,
                    selected: i == index,
                    onTap: () => onSelect(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavButton({required this.icon, required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final color = selected ? t.onAction : t.ink;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.medium),
          curve: Motion.enter,
          height: 58,
          decoration: BoxDecoration(color: selected ? t.action : t.card, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.pill),
              onTap: onTap,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 22, color: color),
                  const SizedBox(height: 3),
                  Text(label, maxLines: 1, style: context.type.labelSmall?.copyWith(color: color, fontSize: 11.5, height: 1.1, letterSpacing: 0)),
                ],
              ),
            ),
          ),
        ),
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

  /// Shown as a tab inside [Shell] rather than as a pushed page.
  final bool embedded;
  const SettingsPage({super.key, required this.scope, required this.onBiometric, this.embedded = false});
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

  Future<String?> askPin(String title) =>
      Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PinSetupPage(title: title)));

  @override
  Widget build(BuildContext context) {
    final r = ReminderPrefs.from(s);
    final t = TimeOfDay(hour: r.hour, minute: r.minute);
    Widget link(IconData icon, String title, String? sub, VoidCallback onTap) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      trailing: Icon(Icons.chevron_right, color: context.tone.inkSoft),
      onTap: onTap,
    );
    Widget group(List<Widget> rows) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg + 4),
      child: PanelGroup(children: rows),
    );
    Widget toggle(String title, String? sub, bool value, ValueChanged<bool> onChanged, {IconData? icon}) => SwitchListTile(
      secondary: icon == null ? null : Icon(icon),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      value: value,
      onChanged: onChanged,
    );
    final list = ListView(
        padding: EdgeInsets.only(bottom: widget.embedded ? navClearance : Space.xxl),
        children: [
          if (widget.embedded)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, 0),
              child: Semantics(header: true, child: Text('Settings', style: context.type.headlineLarge)),
            ),
          const SectionLabel('Privacy & lock'),
          group([
          toggle(
            'App lock',
            hasPin == true ? 'PIN required to open. Locks when you leave the app.' : 'Optional, off. Records are still encrypted on this phone.',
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
                    content: const Text('Anyone using your unlocked phone could open SheCare. Your records stay encrypted on the device.'),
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
          toggle('Block screenshots', 'Also hides SheCare in the app switcher', s['screenshots'] != false, icon: Icons.visibility_off_outlined, (v) async {
            try {
              await platform.invokeMethod<void>('secure', v);
            } on MissingPluginException {
              // headless tests
            }
            await scope.setSetting('screenshots', v);
          }),
          toggle(
            'Neutral app icon',
            'Shows as "Notes" with a plain icon in your launcher. Android settings still show the real name.',
            s['disguise'] == true,
            icon: Icons.apps_outlined,
            (v) async {
              try {
                await platform.invokeMethod('disguise', v);
              } on MissingPluginException {
                // headless tests
              }
              await scope.setSetting('disguise', v);
            },
          ),
          ]),
          const SectionLabel('Reminders'),
          group([
          toggle('Before your period', 'Two days before the estimated window', r.period, (v) => setReminders(r.copyWith(period: v)), icon: Icons.water_drop_outlined),
          if (scope.showFertility)
            toggle('Fertile window', 'When the estimated window begins', r.fertile, (v) => setReminders(r.copyWith(fertile: v)), icon: Icons.spa_outlined),
          toggle('Late period', 'If nothing is logged 3 days after the window', r.late, (v) => setReminders(r.copyWith(late: v)), icon: Icons.hourglass_empty),
          toggle('Daily check-in', null, r.daily, (v) => setReminders(r.copyWith(daily: v)), icon: Icons.edit_note),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('Reminder time'),
            trailing: Text(t.format(context), style: context.type.titleMedium),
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
            icon: Icons.notifications_none,
          ),
          ]),
          const SectionLabel('Estimates'),
          group([
          toggle('Show estimated fertile days', 'Calendar estimate, not contraception', scope.showFertility, (v) => scope.setSetting('fertility', v), icon: Icons.spa_outlined),
          link(
            Icons.cake_outlined,
            'Age range (optional)',
            s['ageRange'] == null
                ? 'Not given. Used only for the cycle health check, because what counts as regular depends on age.'
                : '${s['ageRange']} · used only for the cycle health check',
            () => pickAgeRange(context, scope),
          ),
          link(Icons.tune, 'Life situation & templates',
              regularForecastAllowed(s) ? null : 'Estimates paused: ${s['context']}', () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ModesPage(vault: scope.vault)));
            await scope.refresh();
          }),
          link(Icons.help_outline, 'How estimates work', null, () => openSheet<void>(context, const EstimateExplainer())),
          ]),
          const SectionLabel('Your data'),
          group([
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
            subtitle: const Text('Removes everything stored by SheCare on this phone'),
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
          ]),
          const SectionLabel('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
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
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.md),
            child: Text(
              'SheCare keeps everything on this phone. It has no account, no internet permission in release builds, no analytics and no ads.\n\n'
              'Period, ovulation and fertile-window dates are calendar estimates for information only. They can\'t confirm ovulation, aren\'t a method of contraception and aren\'t a medical diagnosis or treatment. Talk to a doctor about anything that worries you.',
              style: context.type.bodySmall,
            ),
          ),
          group([link(Icons.article_outlined, 'Open-source licences', 'Fonts, illustrations and libraries SheCare uses',
              () => showLicensePage(context: context, applicationName: 'SheCare', applicationIcon: const Padding(
                    padding: EdgeInsets.all(Space.md),
                    child: BrandMark(size: 56),
                  )))]),
          if (hasPin == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, 0),
              child: OutlinedButton.icon(onPressed: scope.lock, icon: const Icon(Icons.lock_outline), label: const Text('Lock now')),
            ),
        ],
      );
    if (widget.embedded) return list;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text('Settings', style: context.type.headlineMedium)),
      body: Atmosphere(child: SafeArea(child: list)),
    );
  }
}
