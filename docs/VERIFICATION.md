# Verification report (Deliverables F, G and H)

Date: 2026-12-05. Toolchain: Flutter 3.47.5 / Dart 3.13.5, JDK 17.
Device: Android 10 (API 29) emulator. All data is synthetic.

## F. What was checked

| Check | Result | How |
|---|---|---|
| Static analysis | Pass, no issues | `flutter analyze` |
| Unit and widget tests | **82 passing** | `flutter test`. Covers the cycle engine (28), period actions (19), reminders (5), modes and health prompts (5), backup, prediction invariants, health, and widgets: empty state, between periods, on period, 2× text with dark theme on all tabs, and the lock pad (opens on the 4th digit, delete, Enter key for older PINs, wrong PIN clears, 2× text) |
| On-device integration tests | **2 passing** | `flutter test integration_test/vault_test.dart -d emulator-5554`: encrypted persistence, wrong PIN, unlocking by tapping the pad (no button), relock, delete, the UI flow to log a period, turning the app lock off and on without data loss, and 4-digit PIN set and unlock |
| Upgrade from the old version | Pass | Baseline APK installed, PIN vault created, heavy first day with cramps logged, new APK installed over it. The same PIN unlocks, and Today shows period day 1 with "Heavy flow · Cramps" kept. |
| Onboarding to estimate | Pass | 4 synthetic starts (Aug 26, Sep 24, Oct 23, Nov 20) and a 5-day length give cycle day 16, "Next period in about 14 days, Dec 17 – Dec 21, based on your last 3 cycles", average cycle 29, average period 5 |
| Fertile window | Pass | Nov 28 – Dec 7, with ovulation estimated Dec 5. This matches the spec: earliest − 19 to latest − 14. |
| Due now, on period, end sheet | Pass | Clock set to Dec 18: "could start any day". Logging a period gives "Period day 1", "Based on your last 4 cycles", next around Jan 16. |
| Reminder delivery | Pass | Daily reminder fired at 09:00 with the neutral text "A gentle reminder / Tap to open." and was rescheduled for the next day (`dumpsys alarm`) |
| Release APK permissions | Pass | USE_BIOMETRIC, POST_NOTIFICATIONS and RECEIVE_BOOT_COMPLETED only. **No INTERNET.** allowBackup=false. |
| Health data in logs | None found | logcat grep after the walkthrough |
| New lock screen | Pass | 4-digit PIN set in onboarding. Leaving the app locks it. A wrong PIN (1234) clears the dots and shows "Wrong PIN". Typing 2580 opens Today straight away with no button (d01–d03). |
| Release APK size | Pass | Was one 72.3 MB universal APK (three CPU types, native code stored uncompressed). Now one APK per CPU type: arm64 11.2 MB, armv7 10.4 MB, x86_64 11.6 MB; App Bundle 58.3 MB for Play. The x86_64 release split was installed on the emulator: the database is still encrypted, the 4-digit PIN opens it, a check-in saves, the doctor PDF renders (obfuscation safe), a reminder is scheduled, and reinstalling over it keeps the data. Installed size 37 MB. |
| Moving a period start earlier (tester report) | Pass | Reproduced on the previous build: period logged for today (Dec 5), then Calendar → Dec 3 → "Period started here" → Earlier… → Dec 3 → Save. It saved a separate 1-day period "Dec 3 – Dec 3" and Today still said "Period day 1, Started today" (before/f01–f02). On the fixed build the sheet says it will move the start, the button reads "Change start to Dec 3", and Today shows "Period day 3, Started Thu, Dec 3" (after/f01–f02). Installing the fix over the bad data and using Today → "Change date" folds the stray period in (after/f03). |
| Clock restored | Yes | The emulator clock was moved for testing, then reset to the real time |

### Bugs found by running the app and fixed

1. **The build script** stopped on Gradle's stderr under PowerShell 5.1.
2. **Onboarding failed to save** when earlier periods were given along with a typical period length. Only the oldest period was saved and an error appeared. Fixed with a pure, tested `onboardingLogs()` function.
3. **The Undo bar never went away.** Flutter now keeps snackbars that have an action. Set to 6 seconds, and it also hides when you switch tabs.
4. **A doctor prompt appeared after a single heavy day.** It now needs a flooding tag or heavy flow on 3 or more days in a week.
5. **A future-dated start** (after a clock change) showed "Period day -12". Future starts are now ignored until that day.
6. **Moving a period's start earlier added a second period instead** (reported by a tester). Logging a start 2 days before the current period saved a separate 1-day period, so Today didn't change. Today also had no way to change the start date during a period. Fixed in `startPeriod()` and `editPeriod()`, with a "Change date" link on Today.
7. Earlier in the work, also found and fixed: average period showed "1 days" for periods with unknown length, a red-screen crash after setting a PIN (dialog controllers were disposed too early), and the PIN field lost focus after a wrong PIN.

## G. Before and after screenshots

All screenshots use synthetic data. Most were taken before the app was renamed from Avela to SheCare, so they still show the old name. `after/e01_welcome_shecare.png` shows the renamed welcome screen. Only the name differs.

| Screen | Before (`screenshots/before/`) | After (`screenshots/after/`) |
|---|---|---|
| First run | b01_onboarding: mandatory PIN | c01_welcome, c02_periods, c03_fertility, c04_pin (optional) |
| Home / Today | b02_home_empty, b06_home_oneperiod: no estimate | c05_today: cycle day, range, basis, fertile note, one main action |
| Check-in | b04_checkin, b05_checkin2: long form | c06_checkin: one sheet of chips |
| Calendar | b07_calendar: colour-only | c08_calendar, c08b_daydetail: patterns, legend, day panel |
| Insights | b08_insights | c09_insights: averages, cycle-to-cycle, history |
| Log hub | b09_loghub | removed. Actions live on Today and Calendar. |
| Settings | b10_settings | c15_settings, c16_settings2 |
| Period journey | n/a (no end) | c11_start_sheet, c12_due_now, c13_on_period, c14_end_sheet |
| Lock | b01 (mandatory) | c17_lock_on, d01_lock_pad, d02_typing, d03_wrong (optional, number pad, opens on the last digit) |
| Notification | n/a | c19_notification (neutral) |
| Upgrade | upgrade_1_old_version_checkin | upgrade_2_same_data_new_version |

## H. Remaining work (not done, and not claimed)

Release blockers:

1. **Clinician review** of the estimate thresholds, the fertile-window wording and the health-prompt rules.
2. **Privacy policy** and a grievance contact. Complete Play's **Health apps declaration** and **Data safety** form.
3. **Test on physical devices** across Android 13–15: notification permission prompt, exact and inexact alarm timing, biometrics, the neutral launcher alias, and FLAG_SECURE.
4. **Age policy** decided with legal advice (see PRIVACY_SECURITY §4).
5. **Independent security review.**
6. Release signing: a `key.properties` and keystore you own (not in git). Ship an **AAB**.

Should do:

7. Encrypt or minimise `reminder.xml` (risk R3).
8. Carry the new settings keys through backup restore (R10).
9. Show estimate accuracy to the user on the device (see the metrics section in PRODUCT_REVIEW).
10. TalkBack walkthrough with real screen-reader users.
11. Rename the package id (`app.avela.avela`) only if a fresh Play listing is wanted. It would break upgrades of existing installs.
12. iOS build (none exists). It would need iCloud backup exclusion for 5.1.3.
13. Localisation. All copy is English.

Nice to have: a home-screen widget, pill or contraception logging modes, CSV import from other apps,
and a custom luteal length for users who track ovulation.
