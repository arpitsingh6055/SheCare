# SheCare

SheCare was developed under the working name Avela. The Android package id `app.avela.avela`, the internal storage names and the backup format are unchanged on purpose, so existing installs and backups keep working.

Private, local-first Android period tracker built with Flutter. Target: Android 10 or later.

## Current status (December 2026)

The app has been redesigned around three tabs: **Today, Calendar and Insights**.
It now has one-tap period start and end, a documented calendar-method estimate engine,
cycle-aware reminders with neutral wording, and an optional app lock. It is an MVP, **not a clinically
validated product and not release-ready.** See `docs/VERIFICATION.md` §H for what remains.

| Document | Contents |
|---|---|
| `docs/PRODUCT_REVIEW.md` | Diagnosis of the old app, the redesigned experience, metric definitions |
| `docs/PREDICTION_METHOD.md` | Estimate rules, assumptions, limitations, test list |
| `docs/PRIVACY_SECURITY.md` | Data-flow map, controls, risks, compliance readiness checklist |
| `docs/VERIFICATION.md` | What was tested, before and after screenshots, remaining work |
| `AVELA_PRD.md`, `design/` | Original product requirements and design direction |

## Build tools

The project-local `.tooling` directory contains Flutter, Java 17 and Android SDK tools installed for this build. They are ignored by version control. On another computer install:

1. Git for Windows.
2. Flutter stable (this project was created with Flutter 3.47.5 and Dart 3.13.5): https://docs.flutter.dev/install/manual
3. Android Studio, including its JDK and Android SDK command-line tools: https://docs.flutter.dev/platform-integration/android/setup
4. SDK Platform 36, Build Tools 36.0.0, platform-tools and NDK 28.2.13676358. The project supports Android 10/API 29 devices despite compiling against SDK 36.
5. Run `flutter doctor --android-licenses`, review/accept the SDK terms, then `flutter doctor -v` and resolve Android toolchain warnings.

From the repository directory in PowerShell:

```powershell
./tools/check.ps1
./tools/build.ps1 -DebugBuild
```

Or with tools on PATH:

```powershell
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Enable USB debugging on the test phone and authorize the computer. Never run the destructive integration fixture against an installation with personal records. It clears the disposable test installation's data.

```powershell
flutter test integration_test/vault_test.dart -d emulator-5554
```

Release signing is not set up. The release build is signed with the development key, so it must not be represented as final release signing. Create your own keystore and `key.properties`, keep both out of git, and ship an App Bundle.

## Privacy

SQLCipher encrypts the database with a random key. With the optional app lock off, the key is held in Android Keystore-backed secure storage. With it on, the key is wrapped with a PIN-derived Argon2id key. Optional strong biometric access uses a separate authentication-bound namespace and requires fresh authentication for each operation. No release internet permission, backend, analytics or wearable integration. Automatic Android backup and device-transfer extraction are disabled. Reminders use neutral wording by default ("A gentle reminder"). Full details are in `docs/PRIVACY_SECURITY.md`.

PIN retry delays are an application-level defense, not a guarantee against a compromised/rooted OS. Screenshot blocking cannot prevent an external camera. Losing access to a development installation without a backup can lose its data.

## Clinical limitations

Estimate ranges are documented engineering heuristics (`docs/PREDICTION_METHOD.md`), not calibrated probabilities. They are not contraception or diagnosis. Sparse data stays low-confidence and highly variable histories can suppress estimates. Medical thresholds and educational content require clinician review before clinical claims can be made. Real-device acceptance is pending.
