<div align="center">

# SheCare

**A period tracker that keeps your cycle on your phone and nowhere else.**

No account. No cloud. No ads or tracking. The app doesn't even ask Android for internet access.

![Android 10+](https://img.shields.io/badge/Android-10%2B-3DDC84?logo=android&logoColor=white)
![Flutter 3.47](https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white)
![Internet permission: none](https://img.shields.io/badge/internet%20permission-none-A14E3B)
![Database: SQLCipher AES-256](https://img.shields.io/badge/database-SQLCipher%20AES--256-5B6E58)
![Tests: 186 passing](https://img.shields.io/badge/tests-186%20passing-2E7D32)
![Status: MVP](https://img.shields.io/badge/status-MVP%2C%20not%20released-8A6D3B)

<img src="docs/images/hero.webp" alt="SheCare screens: Today with cycle day 13 and the next-period estimate, the calendar with recorded and estimated days, Insights with a cycle chart, and Today in the dark theme" width="100%">

<sub>Screens are rendered from the app's own code with synthetic data. The "Before and after" pictures further down come from an Android 10 emulator.</sub>

</div>

---

## Why this exists

Cycle data says a lot about someone: when they might be pregnant, when they stopped
bleeding, what medication they take. Most period apps keep it on a server, behind an
account, next to an analytics SDK.

SheCare starts from the opposite rule: **the data never needs to leave the phone, so the app
is built so that it can't.** On top of that it tries to be honest. Every date it shows is
labelled as an estimate, says what it's based on, and is left out entirely when your history
is too irregular to give a fair guess.

| | Typical cloud tracker | SheCare |
|---|---|---|
| Account | Usually required | None |
| Where records live | Company servers | An encrypted database on your phone |
| Internet permission | Yes | **Not requested.** Checked with `aapt dump permissions` on the release APK |
| Analytics and ads SDKs | Common | None. The app has 6 runtime dependencies, listed [below](#built-with) |
| Phone backup and transfer | Often included | Turned off (`allowBackup=false` plus data-extraction rules) |
| Irregular cycles | A confident date anyway | Shows a range, or no date with the reason |
| Fertile days | Sometimes sold as "safe days" | Always "estimated", never contraception |

## What it does

<img src="docs/images/flows.webp" alt="The daily check-in, the Period started sheet, the doctor report page, and Settings" width="100%">

- **Today** answers three questions at a glance: what cycle day it is, when the next period is
  likely to start, and what to do now. There's one main button, and it changes with the
  situation: *Add past periods*, *Period started today* or *Period ended today*. It stays on the first
  screen, even on a small phone.
- **Two-tap logging.** Choose the start day (Today, Yesterday, two days ago or Earlier…), pick
  the flow, and save. Every change can be undone. If you pick a day just before a period
  you've already logged, the app moves that period's start instead of adding a second one,
  and it tells you so before you save.
- **Daily check-in** is one sheet of chips for bleeding, body, mood, energy and a note. Every
  field is optional. You can also log an ovulation (LH) test: a positive one anchors this cycle's
  fertile window, and over a few cycles SheCare learns your own ovulation timing.
- **Calendar** shows recorded periods, possible start days, the fertile window and estimated
  ovulation. Each uses a different pattern (filled, dashed ring, tint, ring), so the meaning
  doesn't depend on colour. Every day has a full screen-reader label.
- **Insights** shows your usual cycle and period length, how much your cycles vary, how accurate
  past estimates were for you, symptom patterns over 90 days, and a history where you can edit a
  cycle or leave it out of estimates.
- **Cycle health check** compares your logs with medical reference ranges (FIGO, with an optional
  age range): how often periods come, how regular they are, how long they last, and time since the
  last one. A repeated finding is shown as worth mentioning to a doctor, never as a diagnosis.
- **Reminders** before your period, when the fertile window begins, if a period is late, and a
  daily check-in. By default the notification reads only *"A gentle reminder / Tap to open."*
- **Optional app lock** with a 4-digit PIN on a number pad. Longer PINs from older versions still work. The app opens as soon as the
  last digit is typed, so there's no Unlock button to tap. Strong biometrics are optional.
- **Discretion.** Screens are hidden from the app switcher and screenshots. An optional launcher
  icon shows as "Notes".
- **Your data, your exit.** An encrypted backup with a separate recovery key. A PDF or CSV export
  for a doctor, with an explanation before anything is written unencrypted. *Delete all* wipes
  the database, keys, settings and reminders.
- **Life situations.** Hormonal contraception, pregnancy, postpartum and perimenopause pause the
  estimates, because bleeding then often doesn't follow a cycle.

## How it works

### Architecture

Everything runs in one process on the phone. The cycle engine is pure Dart with no I/O, so all
186 unit and widget tests run without a device.

```mermaid
flowchart LR
    subgraph Phone["Your phone: everything stays here"]
        direction TB
        subgraph UI["Flutter UI"]
            direction LR
            T["Today"] ~~~ C["Calendar"] ~~~ I["Insights"] ~~~ S["Sheets"]
        end
        subgraph Core["Pure Dart logic, no I/O"]
            direction LR
            E["cycle_engine<br/>periods, cycles, estimates"] ~~~ P["period_actions<br/>start, end, edit rules"] ~~~ M["modes, health<br/>life situations, prompts"]
        end
        subgraph Store["vault.dart"]
            direction LR
            DB[("SQLCipher database<br/>AES-256")] ~~~ KS["Keystore-backed<br/>secure storage"]
        end
        subgraph Native["Kotlin, via MethodChannel"]
            direction LR
            AL["AlarmManager<br/>reminders"] ~~~ FS["FLAG_SECURE,<br/>launcher alias"] ~~~ SAF["System file picker<br/>backup, export"]
        end
        UI --> Core
        Core --> Store
        UI --> Native
    end
    NET(("Internet"))
    Phone -. "no permission requested" .-x NET
    classDef blocked fill:#f4e4e1,stroke:#A14E3B,stroke-dasharray: 5 5,color:#A14E3B
    class NET blocked
```

The release manifest requests only `USE_BIOMETRIC`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED` and the receiver
permission Android adds for dynamic broadcast receivers.

### How the database key is protected

The database is always encrypted. What changes with the app lock is where its key is kept.

```mermaid
flowchart LR
    K["Random 32-byte<br/>database key"] --> Q{"App lock on?"}
    Q -- "No (default)" --> A["Stored in Android Keystore-backed<br/>secure storage"]
    Q -- "Yes" --> B["Argon2id of the PIN<br/>memory 19 MiB, 2 passes"]
    B --> G["AES-256-GCM<br/>wraps the key"]
    G --> W["Wrapped key in secure storage<br/>retry wait after 3 wrong PINs"]
    Q -. "plus biometrics (optional)" .-> BIO["Extra copy that needs<br/>strong biometric authentication"]
    A & W & BIO --> D[("Opens the<br/>SQLCipher database")]
```

Backups use their own key. A backup file is AES-256-GCM encrypted with a 32-byte recovery key
that the user keeps. There is no email or server reset: if the PIN is forgotten, the way back is
restoring a backup with its recovery key.

### How the next period is estimated

This is a calendar method. On the phone it uses only the user's own records: no temperature or
LH readings, and nothing is sent anywhere. Its constants were fitted and checked on real cycle
data: 1,649 cycles from 159 women in a Marquette University study, each cycle predicted only from
that woman's earlier cycles. The analysis is reproducible with
[`tools/prediction_research/evaluate.py`](tools/prediction_research/evaluate.py), and its output
is in [`RESULTS.md`](tools/prediction_research/RESULTS.md). The full specification is in
[`docs/PREDICTION_METHOD.md`](docs/PREDICTION_METHOD.md).

```mermaid
flowchart TD
    L["Period starts you logged"] --> F["Ignore future-dated starts"]
    F --> CY["Cycle = days from one start to the next.<br/>Usable if 15–60 days, not excluded by you,<br/>and after any life-situation change."]
    CY --> U{"Usable?"}
    U -- "No" --> KEEP["Kept in history<br/>with the reason it wasn't used"]
    U -- "Yes" --> WIN["Window = your last 6 usable cycles"]
    WIN --> N{"How many?"}
    N -- "0" --> D0["29 days, range ±5<br/>'Based on a typical 29-day cycle'"]
    N -- "1 or 2" --> D1["Median pulled slightly toward 29.3 days.<br/>1 cycle: ±4. 2 cycles: round(2.5 + 0.2 × spread)"]
    N -- "3 or more" --> SP{"Spread over 20 days?"}
    SP -- "Yes" --> NO["No date is shown,<br/>and the app says why"]
    SP -- "No" --> D3["Median length. Range round(base + 0.2 × spread),<br/>base 2.0 for 3–5 cycles, 1.5 for 6, kept to 2–10 days"]
    D0 & D1 & D3 --> OUT["Expected start = latest start + length<br/>Fertile window = earliest − 19 to latest − 14"]
```

On the real data about 80% of next periods start inside the range shown (81% when the widths
are fitted on some women and tested on others), and the typical miss is 2.3 days. A calendar
method can't do much better: about 70% of the remaining squared error is plain
month-to-month variation within each woman (within-woman variance 7.5 days², against a squared
error of 10.7 days²).

**Worked example.** Reproduced with the real engine.

| Input | Value |
|---|---|
| Period starts | Aug 26, Sep 24, Oct 23, Nov 20 (5-day periods) |
| Cycles | 29, 29, 28 days, so 3 usable cycles |
| Median | 29 days. The spread is 1 day, so the range is round(2.0 + 0.2 × 1) = ±2. |
| Expected start | Nov 20 + 29 = **Dec 19**, shown as **Dec 17 – Dec 21** |
| On Dec 5 | Cycle day 16, "Next period in about 14 days", "Based on your last 3 cycles" |
| Fertile window | Dec 17 − 19 = **Nov 28** to Dec 21 − 14 = **Dec 7**. Ovulation estimated **Dec 5**. |

With cycles of 22, 43, 26 and 50 days, the spread is 28 days, which is over 20. The app then
shows *"No estimate right now"* and explains that a single date wouldn't be honest.

**Why a median of the last 6 cycles?** On clean research data the mean and the median are
equally accurate. But real users sometimes miss logging a period, which merges two cycles into
one. When 10% of logs were dropped at random, the mean's typical error rose from 2.28 to 3.39
days and the median's only from 2.30 to 2.63. A rolling window follows slow change, such as
adolescence or perimenopause, and using more than 6 cycles didn't help.

### What Today shows

```mermaid
stateDiagram-v2
    [*] --> Empty: first run
    Empty --> OnPeriod: log a period
    OnPeriod --> Between: end period
    Between --> DueNow: estimated window opens
    Between --> OnPeriod: log a period
    DueNow --> OnPeriod: log a period
    DueNow --> Late: window passes
    Late --> OnPeriod: log a period
    Between --> NoEstimate: cycles too irregular,<br/>or a life situation pauses estimates
    NoEstimate --> OnPeriod: log a period

    Empty: Your cycle starts here
    OnPeriod: Period day N · Period ended today
    Between: Cycle day N · Next period in about X days
    DueNow: Your period could start any day
    Late: No new period logged yet · cycles vary
    NoEstimate: No estimate right now, with the reason
```

The *Late* state uses no alarm language and hides the fertile window. Health prompts are rare
on purpose. For example, a doctor prompt about heavy bleeding needs a flooding tag, or heavy
flow on 3 or more days in a week. One heavy first day isn't enough.

## Before and after

SheCare began as a working but rough prototype called Avela. It was redesigned after a
diagnosis of the original app ([`docs/PRODUCT_REVIEW.md`](docs/PRODUCT_REVIEW.md)).

| | Before | After |
|---|---|---|
| First screen | <img src="docs/screenshots/before/b06_home_oneperiod.png" width="220" alt="Old home: no estimate after one period"> | <img src="docs/screenshots/after/c05_today.png" width="220" alt="New Today: cycle day, range and basis"> |
| | No estimate until several periods were logged | Cycle day, a range, what it's based on, one action |
| Logging | <img src="docs/screenshots/before/b04_checkin.png" width="220" alt="Old long check-in form"> | <img src="docs/screenshots/after/c06_checkin.png" width="220" alt="New check-in chips"> |
| | A long form. A period was a toggle with no end. | Tap chips, plus separate start and end actions |
| Calendar | <img src="docs/screenshots/before/b07_calendar.png" width="220" alt="Old calendar with colour-only meaning"> | <img src="docs/screenshots/after/c08_calendar.png" width="220" alt="New calendar with patterns and legend"> |
| | Colour only, no fertile window | Patterns, a legend and a day panel |

What changed, measured:

| | Before | After |
|---|---|---|
| Release APK for a typical phone | 72.3 MB universal APK | **11.2 MB** arm64 APK |
| Tabs | 4 (Home, Log, Calendar, Insights) | 4 (Today, Calendar, Insights, Settings) |
| PIN | Mandatory, 6–12 digits, then tap Unlock | Optional, 4 digits, opens on the last digit |
| Automated tests | 23 unit and widget tests, 1 on-device | 186 unit and widget tests, 2 on-device |

## Project status

**SheCare is an MVP. It is not a released product and it is not clinically validated.**
The engineering is tested. These release blockers are open:

- [ ] Clinician review of the estimate rules, the fertile-window wording and the health-prompt thresholds
- [ ] A privacy policy, plus Google Play's Health apps declaration and Data safety form
- [ ] Testing on physical phones running Android 13–15 (notification permission, exact alarms, biometrics)
- [ ] An age policy decided with legal advice
- [ ] An independent security review
- [ ] Release signing with your own keystore, shipped as an App Bundle
- [ ] Choosing an open-source licence. Until there is one, the code is "all rights reserved" by default.

The rest, with evidence for what has been checked, is in
[`docs/VERIFICATION.md`](docs/VERIFICATION.md) and
[`docs/PRIVACY_SECURITY.md`](docs/PRIVACY_SECURITY.md). That includes the known risks, such as
4-digit PINs, which are allowed by design.

## Build and run

You need Flutter stable (made with 3.47.5 / Dart 3.13.5), JDK 17 and the Android SDK
(platform 36, build tools 36.0.0, NDK 28.2.13676358). The app runs on Android 10 (API 29) and
newer.

```powershell
cd app
flutter pub get
flutter analyze
flutter test                 # 186 unit and widget tests, no device needed
flutter run                  # debug build on a connected phone or emulator
```

On Windows the repository has scripts that use a project-local toolchain in `.tooling/` if one
is there:

```powershell
./tools/check.ps1            # analyze and test
./tools/build.ps1            # release: one APK per CPU type
./tools/build.ps1 -Bundle    # also the Play App Bundle (.aab)
```

Release APKs are written to `app/build/app/outputs/flutter-apk/`:

| File | For | Size |
|---|---|---|
| `app-arm64-v8a-release.apk` | Nearly every phone from about 2017 on | 11.2 MB |
| `app-armeabi-v7a-release.apk` | Older 32-bit phones | 10.4 MB |
| `app-x86_64-release.apk` | Emulators | 11.6 MB |

Dart code in release builds is obfuscated. Keep `app/build/symbols/` from each release you
share, because it's needed to read crash stack traces. Release builds are currently signed
with a development key, so create your own keystore and `key.properties` (both are
gitignored) before publishing.

The on-device integration test **erases the app's data**. Run it only on an emulator or a test
install:

```powershell
flutter test integration_test/vault_test.dart -d emulator-5554
```

<details>
<summary>Why the APK went from 72 MB to 11 MB</summary>

| Step | arm64 APK |
|---|---|
| Universal APK: native code for 3 CPU types, stored uncompressed | 72.3 MB |
| One APK per CPU type | 24.3 MB |
| Obfuscation with Dart symbols split out (app code 8.26 → 7.01 MB) | 24.3 MB |
| Native libraries compressed in sideload APKs | **11.2 MB** |

Most of what's left is fixed cost: the Flutter engine (11.75 MB), SQLCipher (5.2 MB) and the
app code (7.0 MB). These sizes are before compression. The compressed APK installs at about
37 MB, because Android unpacks the libraries. The App Bundle keeps them uncompressed, so Play
can serve a smaller download per device.

</details>

## Project layout

```
app/
  lib/
    cycle_engine.dart      periods, cycles, estimate, calendar model (pure)
    period_actions.dart    start / end / edit / delete rules (pure)
    vault.dart             SQLCipher database, key wrapping, PIN and biometrics
    backup.dart            encrypted backup format
    reminders.dart         reminder schedule from the estimate
    modes.dart, health.dart  life situations, symptom patterns, health prompts
    reports.dart           PDF and CSV export
    main.dart              app shell, onboarding, settings
    ui/                    Today, Calendar, Insights, sheets, lock pad, design tokens
  android/app/src/main/kotlin/   alarms, FLAG_SECURE, launcher alias, file picker
  test/                    186 unit and widget tests
  integration_test/        on-device vault and UI tests
docs/                      product review, prediction method, privacy, verification, screenshots
design/mockups/, AVELA_PRD.md   original design direction and requirements
tools/                     Windows build and check scripts
```

## Tests

| Suite | Tests | Covers |
|---|---:|---|
| `cycle_engine_test.dart` | 32 | Regular, short, long, outlier, drifting and irregular histories; ranges; withholding; fertile window |
| `period_actions_test.dart` | 19 | Start, end, edit and delete rules, overlap checks, moving a start earlier, repairing old data |
| `widget_test.dart` | 10 | Empty state, between periods, on period, 2× text with dark theme, the lock pad |
| `redesign_test.dart`, `audit_p2_baseline_test.dart` | 43 + 9 | Every screen at 360×640 and 412×915, 1× and 2× text, light and dark: no overflow, 48 dp tap targets, WCAG text contrast |
| `insights_test.dart`, `p0_p1_red_green_test.dart` | 23 + 15 | Cycle health check, track record, LH tests, pregnancy mode, backup of clinical settings |
| `ui_polish_test.dart` | 9 | Main action above the menu, a new day after midnight, one week start, clearing a pain region, units, backup feedback |
| `prediction_test.dart` | 6 | The older forecast in `domain.dart`: ranges, sparse and irregular histories, leap days, exclusions |
| `health_test.dart`, `modes_test.dart`, `reminders_test.dart` | 5 + 5 + 5 | Tag catalogue and measurements, life situations and health prompts, neutral reminder text and storage |
| `backup_test.dart`, `forecast_invariants_test.dart` | 4 + 1 | Backup round trip, wrong key and tampering rejected, CSV formula neutralising, forecast invariants |
| `integration_test/vault_test.dart` | 2 | On a device: encrypted persistence, wrong PIN, unlocking from the pad, relock, delete, turning the lock off and on |

## Built with

[Flutter](https://flutter.dev) and six runtime packages:
[`sqflite_sqlcipher`](https://pub.dev/packages/sqflite_sqlcipher) (encrypted database),
[`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage) (Keystore-backed keys),
[`cryptography`](https://pub.dev/packages/cryptography) (Argon2id, AES-GCM),
[`path_provider`](https://pub.dev/packages/path_provider),
[`intl`](https://pub.dev/packages/intl) and
[`pdf`](https://pub.dev/packages/pdf). There are no network, analytics, ads or crash-reporting
libraries.

## Documentation

| Document | What's in it |
|---|---|
| [`docs/PRODUCT_REVIEW.md`](docs/PRODUCT_REVIEW.md) | Diagnosis of the original app, the redesign, privacy-preserving metric definitions |
| [`docs/PREDICTION_METHOD.md`](docs/PREDICTION_METHOD.md) | Every estimate rule, why it was chosen, and its limits |
| [`docs/PRIVACY_SECURITY.md`](docs/PRIVACY_SECURITY.md) | Data-flow map, controls with evidence, risks, compliance readiness (not a compliance claim) |
| [`docs/VERIFICATION.md`](docs/VERIFICATION.md) | What was tested and how, bugs found and fixed, remaining work |

## A note on names

The app was built under the working name **Avela**. The Android package id
`app.avela.avela`, the storage names and the backup format keep that name on purpose, so
existing installs and backups keep working after the rename to SheCare.

## Disclaimer

SheCare gives calendar estimates to help with planning. It can't confirm ovulation, it is
**not contraception**, and it doesn't diagnose anything. If something about your cycle worries
you, talk to a doctor.
