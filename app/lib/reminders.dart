// Local reminders. Nothing leaves the device: the schedule is computed here
// from the cycle estimate and handed to Android's AlarmManager.
//
// Only what a notification needs (local date, time, title, text) is stored in
// the app's private SharedPreferences. With neutral wording (the default) that
// text contains no health information.

import 'package:flutter/services.dart';

import 'cycle_engine.dart';
import 'domain.dart';

const _channel = MethodChannel('app.avela/privacy');

class ReminderPrefs {
  final bool period, fertile, late, daily, detailed;
  final int hour, minute;
  const ReminderPrefs({
    this.period = false,
    this.fertile = false,
    this.late = false,
    this.daily = false,
    this.detailed = false,
    this.hour = 9,
    this.minute = 0,
  });
  bool get any => period || fertile || late || daily;

  factory ReminderPrefs.from(Map<String, dynamic> s) {
    final r = Map<String, dynamic>.from(s['reminders'] as Map? ?? {});
    final legacyDaily = s['reminder'] == true;
    final time = (r['time'] as String? ?? s['reminderTime'] as String? ?? '09:00').split(':');
    return ReminderPrefs(
      period: r['period'] == true,
      fertile: r['fertile'] == true,
      late: r['late'] == true,
      daily: r['daily'] == true || legacyDaily,
      detailed: r['detailed'] == true,
      hour: int.tryParse(time.first) ?? 9,
      minute: int.tryParse(time.length > 1 ? time[1] : '0') ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'period': period,
    'fertile': fertile,
    'late': late,
    'daily': daily,
    'detailed': detailed,
    'time': '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}',
  };

  ReminderPrefs copyWith({bool? period, bool? fertile, bool? late, bool? daily, bool? detailed, int? hour, int? minute}) =>
      ReminderPrefs(
        period: period ?? this.period,
        fertile: fertile ?? this.fertile,
        late: late ?? this.late,
        daily: daily ?? this.daily,
        detailed: detailed ?? this.detailed,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
      );
}

class ReminderEvent {
  final String kind, date, title, text;
  const ReminderEvent(this.kind, this.date, this.title, this.text);
  // Only what the alarm needs. The kind stays out of storage on purpose.
  Map<String, String> toJson() => {'date': date, 'title': title, 'text': text};
}

const neutralTitle = 'A gentle reminder';
const neutralText = 'Tap to open.';

/// One-off events for the current estimate. Dates in the past are dropped.
/// Called again whenever records, settings or the estimate change.
List<ReminderEvent> plan(CycleState state, ReminderPrefs prefs, DateTime today, {bool fertility = true}) {
  final e = state.estimate;
  final t = day(today);
  final events = <ReminderEvent>[];
  void add(String kind, DateTime when, String detailTitle, String detailText) {
    if (when.isBefore(t)) return;
    events.add(
      ReminderEvent(
        kind,
        dateKey(when),
        prefs.detailed ? detailTitle : neutralTitle,
        prefs.detailed ? detailText : neutralText,
      ),
    );
  }

  if (e == null || state.current != null) return events;
  if (prefs.period) {
    add('period', e.earliest.subtract(const Duration(days: 2)), 'Period may start soon',
        'Your next period could start from ${_short(e.earliest)}. This is an estimate.');
  }
  if (prefs.fertile && fertility && !e.fertilitySuppressed && state.status != Status.late) {
    add('fertile', e.fertileStart, 'Estimated fertile days begin',
        'Calendar estimate only. It cannot confirm ovulation and is not contraception.');
  }
  if (prefs.late) {
    add('late', e.latest.add(const Duration(days: 3)), 'No new period logged yet',
        'Your period hasn\'t been logged and the estimated window has passed. If it has started, log it.');
  }
  return events;
}

String _short(DateTime d) => '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.day}';

/// Replaces every scheduled reminder with the current plan.
Future<void> syncReminders(CycleState state, Map<String, dynamic> settings) async {
  final prefs = ReminderPrefs.from(settings);
  final events = plan(state, prefs, DateTime.now(), fertility: settings['fertility'] != false);
  try {
    await _channel.invokeMethod<void>('schedule', {
      'hour': prefs.hour,
      'minute': prefs.minute,
      'daily': prefs.daily,
      'dailyTitle': prefs.detailed ? 'Daily check-in' : neutralTitle,
      'dailyText': prefs.detailed ? 'How are you feeling today?' : neutralText,
      'events': [for (final e in events) e.toJson()],
    });
  } on MissingPluginException {
    // Widget tests have no platform side.
  }
}

/// Asks Android for notification permission where it is needed (13+).
Future<bool> requestNotificationPermission() async {
  try {
    return await _channel.invokeMethod<bool>('notificationPermission') ?? true;
  } on MissingPluginException {
    return true;
  }
}
