# Avela verification record

## M1 — emulator gate passed

- Flutter 3.47.5 / Dart 3.13.5 toolchain installed locally for this project.
- Static analysis: passed, no issues (16 October 2026).
- Unit/widget tests: 9 passed, including 250 synthetic histories and 2x text scaling. Regular, irregular, sparse, excluded-only, recency weighting, stale forecasts, leap dates, context segmentation and onboarding validation covered.
- Fixed floating-point rounding that could extend an otherwise exact range by one day.
- Android debug APK compiled and installed. Android 10 integration passed: encrypted file inspection, wrong PIN, persisted data, deletion, logging through the UI and relock on leaving the app. Log: `.tooling/m1-integration.log`.
- Physical-device testing: pending; target is Android 10, model unspecified.
- Physical biometrics and notification delivery still require device checks.

## M2 — emulator gate passed

- 128 unique built-in tags, custom tags, measurements, pain regions, descriptive insights and retrospective temperature-shift detection implemented.
- 14 unit/widget tests passed; advanced field persistence and daily logging/relock passed on Android 10 (`.tooling/m2-integration.log`).
- Fixed civil-date normalization and temperature unit switching; sparse insights do not substitute zero for missing values.
- M3 completed next; see below.

## M3 — emulator gate passed

- Optional condition templates, life context segmentation, adult confirmation, evidence-limited fertility ranges and configurable safety prompts implemented.
- 18 unit/widget tests passed and static analysis clean. Android 10 storage/logging/relock regression passed (`.tooling/m3-integration.log`).
- No wearable work, per approved scope. Clinical validation and physical biometric checks remain pending.
- M4 in progress.

## Redesign — emulator gate passed (5 December 2026)

- Static analysis clean. **74 unit and widget tests passed.** Cycle engine 28, period actions 11, reminders 5, modes and prompts 5, plus the existing backup, prediction, health and widget suites.
- Android 10 integration passed (2 tests): encrypted persistence, wrong PIN, relock, deletion, logging a period through the new UI, turning the app lock off and on without data loss, and 4-digit PIN unlock from the number pad.
- Upgrade from the previous build verified on the emulator: same PIN, data intact.
- Daily reminder delivery with neutral text verified on the emulator. Release APK has no INTERNET permission.
- Details: `docs/VERIFICATION.md`. Still pending: physical devices (Android 13+ permission, biometrics), clinician review, privacy policy, Play declarations.

No claims of clinical validation, release readiness or real-device acceptance have been made.
