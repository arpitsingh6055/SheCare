# Avela

Private Android menstrual-health tracker built with Flutter. Target: Android 10 or later. Product and visual direction approved; implementation is progressing through the milestone gates in `TEST_STATUS.md`.

## Current status

M1 is in progress. This is not yet the complete requested app or a clinically validated product. Do not use development builds as your only copy of health records. Advanced logging, condition modes, sharing and backup/restore follow after M1 checks.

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

Release signing and final delivery instructions will be finalized in M4. The current generated Android release configuration still uses the development key; it must not be represented as final release signing.

## Privacy

SQLCipher encrypts the database. A random database key is encrypted with a PIN-derived Argon2id key, with the envelope protected by Android Keystore-backed secure storage. Optional strong biometric access uses a separate authentication-bound namespace and requires fresh authentication for each operation. No release internet permission, backend, analytics or wearable integration. Automatic Android backup and device-transfer extraction are disabled. Generic reminders contain no health details.

PIN retry delays are an application-level defense, not a guarantee against a compromised/rooted OS. Screenshot blocking cannot prevent an external camera. Losing access to a development installation without a backup can lose its data.

## Clinical limitations

Forecast ranges are configurable engineering heuristics, not calibrated probabilities. They are not contraception or diagnosis. Sparse data stays low-confidence and highly variable histories can suppress estimates. Medical thresholds and educational content require clinician review before clinical claims can be made. Real-device acceptance is pending.
