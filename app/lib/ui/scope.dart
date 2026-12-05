import 'package:flutter/material.dart';

import '../cycle_engine.dart';
import '../domain.dart';
import '../modes.dart';
import '../period_actions.dart';
import '../reminders.dart';
import '../vault.dart';
import 'tokens.dart';

/// Everything a screen needs: records, settings, the derived cycle state and
/// the one way to change records (with undo).
class AppScope extends InheritedWidget {
  final List<DailyLog> logs;
  final Map<String, dynamic> settings;
  final Vault vault;
  final Future<void> Function() refresh;
  final VoidCallback lock;
  final CycleState state;
  AppScope({
    super.key,
    required this.logs,
    required this.settings,
    required this.vault,
    required this.refresh,
    required this.lock,
    required super.child,
  }) : state = cycleState(
         logs,
         DateTime.now(),
         contextSince: settings['contextSince'] as String?,
         paused: !regularForecastAllowed(settings),
       );

  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  bool get showFertility => settings['fertility'] != false;
  DailyLog? logFor(DateTime d) {
    final k = dateKey(d);
    for (final l in logs) {
      if (l.date == k) return l;
    }
    return null;
  }

  /// Writes a change, refreshes, reschedules reminders and offers undo.
  Future<bool> apply(BuildContext context, Change change, {String? message}) async {
    final before = <String, DailyLog?>{
      for (final l in change.save) l.date: logFor(civilDate(l.date)),
      for (final d in change.delete) d: logFor(civilDate(d)),
    };
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final l in change.save) {
        await vault.save(l);
      }
      for (final d in change.delete) {
        await vault.delete(d);
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Couldn\'t save. Nothing was changed.')));
      return false;
    }
    await refresh();
    if (message != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            // Undo stays available for a few seconds, then gets out of the way.
            persist: false,
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                for (final e in before.entries) {
                  if (e.value == null) {
                    await vault.delete(e.key);
                  } else {
                    await vault.save(e.value!);
                  }
                }
                await refresh();
              },
            ),
          ),
        );
    }
    return true;
  }

  Future<void> setSetting(String name, dynamic value) async {
    await vault.set(name, value);
    await refresh();
  }

  @override
  bool updateShouldNotify(AppScope old) => old.logs != logs || old.settings != settings;
}

/// Re-plans reminders whenever records or settings change.
Future<void> resync(List<DailyLog> logs, Map<String, dynamic> settings) => syncReminders(
  cycleState(logs, DateTime.now(), contextSince: settings['contextSince'] as String?, paused: !regularForecastAllowed(settings)),
  settings,
);

/// Shows a one-line error from period rules in the current sheet/screen.
void showPeriodError(BuildContext context, Object e) =>
    toast(context, e is PeriodError ? e.message : 'Something went wrong. Nothing was changed.');
