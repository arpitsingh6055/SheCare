# Privacy and security assessment (Deliverable E)

This is an engineering self-assessment. **It is not a legal opinion, a store approval or an
independent security audit.** Get those before release.

## 1. Data-flow map

```
 User input (taps)
      │
      ▼
 Flutter UI ──► cycle engine (pure Dart, in memory)
      │
      ▼
 Vault ──► SQLCipher database  /data/data/app.avela.avela/databases/avela.db   (AES-256, random 32-byte key)
      │          ▲
      │          └── key held by:
      │               • app lock OFF: Android Keystore-backed secure storage ("deviceKey")
      │               • app lock ON: wrapped with Argon2id(PIN, m=19 MiB, t=2) + AES-GCM; envelope in secure storage
      │               • biometrics (optional): extra Keystore copy that needs strong biometrics
      │
      ├──► Reminders: AlarmManager + SharedPreferences "reminder.xml"
      │      (local dates, times and the notification text; neutral by default)
      │
      ├──► Encrypted backup file ──► Android "Save as" picker (user chooses where)   AES-256-GCM, separate recovery key
      │
      └──► Export (PDF/CSV, NOT encrypted) ──► Android "Save as" picker, after an explanation and field selection

 Network: none. The release APK requests no INTERNET permission.
 OS backup / device transfer: excluded (allowBackup=false, data_extraction_rules exclude all).
```

## 2. Controls and evidence

| Control | Implementation | Evidence |
|---|---|---|
| Encryption at rest | SQLCipher with a random key | Integration test checks the DB header isn't `SQLite format 3`. A manual scan of app storage found no plaintext tags. |
| Key management | Keystore-backed `flutter_secure_storage`. The PIN path uses Argon2id and AES-GCM. Failed attempts are rate-limited. | `vault.dart`. Integration tests cover wrong PIN, relock, and turning the lock off and on. |
| Optional app lock | Off by default in onboarding. When on, the app locks whenever it leaves the foreground. A 4–12 digit PIN on a number pad. The app opens as soon as the last digit is typed (the PIN length is kept in Keystore-backed storage). Wrong tries clear the dots, and from the third wrong try there is a growing wait (5 s up to 5 min). | Device walkthrough (d01–d03, c17), widget tests, integration test |
| Upgrade safety | An existing PIN vault from the old version opens unchanged | Installed the baseline APK, created a PIN vault with data, installed the new APK over it, unlocked, and the data was intact (upgrade_1/2 screenshots) |
| No network | No INTERNET permission. No analytics, ads or crash SDKs in dependencies. | `aapt dump permissions` on the release APK lists only USE_BIOMETRIC, POST_NOTIFICATIONS and RECEIVE_BOOT_COMPLETED. pubspec has no network SDKs. |
| OS backup excluded | `allowBackup=false`, `fullBackupContent=false`, extraction rules | Manifest dump of the release APK |
| Screen privacy | FLAG_SECURE (hides app-switcher previews, blocks screenshots), on by default | Settings toggle. The screenshots in this repo were taken from the emulator host, which bypasses the flag. |
| Notifications | VISIBILITY_PRIVATE with a neutral public version. Default text is "A gentle reminder / Tap to open." The reminder type isn't stored. | Notification fired on device (c19). Unit tests on wording and storage keys. |
| Logs | No health data in logcat | Grepped logcat after a full walkthrough for flow/tag words and found none. The onboarding error is printed only in debug builds. |
| Medical disclaimer in context | Welcome screen, estimate tag, How estimates work sheet, fertile note, history | Screenshots and copy in `ui/today.dart` |
| Neutral icon | Optional launcher alias labelled "Notes" | Existing feature, kept. See risk R6. |
| Delete everything | Settings > Delete all: wipes the DB, keys, settings and reminders | Integration test (erase) |

## 3. Risks and limits (honest list)

| # | Risk | Severity | Notes and mitigation |
|---|---|---|---|
| R1 | With the app lock off, anyone who can use the unlocked phone can open the app | Medium | This is the user's choice, and onboarding and Settings explain it. Encryption still protects against file extraction. |
| R2 | **4-digit PINs are allowed, at the owner's request.** That is 10,000 combinations. On the phone the retry wait makes guessing slow. If someone extracts the wrapped key (needs a rooted or compromised device), Argon2id at about 0.5–1 s per guess means all 4-digit PINs could be tried in a few hours offline. Storing the PIN length tells an attacker how many digits to try. | Medium | Encourage 6+ digits in the PIN dialog. Add a Keystore-bound, non-exportable pepper so offline guessing needs the device's secure hardware. |
| R3 | `reminder.xml` stores reminder **dates** in plaintext (titles are neutral) | Low–Medium | Upcoming dates could hint at the cycle to someone with file access. Could encrypt the file, or store only the next alarm. |
| R4 | The notification header still shows the app name "SheCare" | Low | Android always shows the app label. The neutral alias changes it to "Notes". |
| R5 | Unencrypted export | By design | Shown only after an explanation. The user picks the fields and the destination. |
| R6 | The "Notes" alias may look like impersonation to store reviewers | Low | The label is generic and not another product's name or icon. Reviewers may still question it, so consider a fully custom neutral name. |
| R7 | Not tested: Android 13+ notification permission prompt, biometrics on real hardware, Android 14/15 exact-alarm behaviour, iOS (no iOS build) | Medium | Test on physical devices before release |
| R8 | APK size (fixed 2026-12-05) | Resolved | The universal APK was 72 MB: three CPU types' native code, stored uncompressed. Release builds now produce one APK per CPU type (arm64: 11.2 MB), with Dart symbols stripped to `build/symbols`, plus an App Bundle for Play. See README → APK size. |
| R9 | No independent security review or penetration test | Medium | Recommended before launch |
| R10 | Restoring an older backup drops newer settings keys (reminders, fertility toggle) | Low | Records restore correctly. Add the new keys to `restoredSettings`. |

## 4. Compliance readiness checklist (not a compliance claim)

The sources were checked on 2026-12-05. Requirements change, so re-check them before submission.

### India: Digital Personal Data Protection Act 2023 and DPDP Rules 2025 (legal obligation)

The Rules were notified on 13 Nov 2025 and come into force in phases. The definitions and Board rules took effect immediately.
Consent-manager registration follows about 12 months later. Most obligations on data fiduciaries
(notice, consent, security safeguards, breach notice, erasure, children's data) apply **18 months after
notification, around 13 May 2027.** Confirm each date against the Gazette.

| Item | Status in this app |
|---|---|
| Itemised notice in plain language before processing | Partly. The welcome screen states what is stored and where. **A full privacy notice or policy has not been written.** |
| Consent that is free, specific and withdrawable | No data reaches the developer, so the developer may not be a fiduciary for on-device data. Get a legal view. Delete all = withdrawal. |
| Reasonable security safeguards | Encryption, no network, backup exclusion (see §2) |
| Erasure | Delete all is in Settings |
| Children (under 18: verifiable parental consent) | **Gap.** The old onboarding said "for ages 13 and older". The new welcome screen has no age statement yet. Decide on the age policy with legal advice. If any data ever leaves the device, the DPDP rules for children's data would apply. |
| Grievance contact | **Gap.** Needed in the store listing and privacy policy |

### Google Play (platform policy)

| Item | Status |
|---|---|
| Health apps declaration (all apps must complete it, including testing tracks). Category: Period tracking. | **To do in Play Console** |
| Data safety form | Prepare: "No data collected or shared". Data is processed only on the device. Encryption at rest. Users can delete data. |
| Privacy policy URL (required for health apps) | **To do** |
| Health claims and disclaimers | In-app disclaimers are in place. No diagnosis or contraception claims. |
| Health Connect | Not used |
| Target API and POST_NOTIFICATIONS | Permission declared and requested at runtime on 13+. **Not tested on 13+.** |

### Apple App Store (platform policy, only if an iOS build is made)

| Item | Status |
|---|---|
| 5.1.1 data collection and storage, account deletion | No account. On-device only. |
| 5.1.3 health data: no third-party use or disclosure, no storing personal health info in iCloud | The design is compatible, as long as the iOS build excludes the data from iCloud backup (`NSURLIsExcludedFromBackupKey`) |
| HealthKit | Not used |
| iOS build | **None exists yet** |

### Recommendations (not obligations)

- Get clinician review of `PREDICTION_METHOD.md` thresholds and copy.
- Commission an independent security review.
- Write a privacy policy that matches §1 exactly.
- Run an accessibility audit with TalkBack users.

Sources:
- [PIB: DPDP Rules 2025 notification (PDF)](https://static.pib.gov.in/WriteReadData/specificdocs/documents/2025/nov/doc20251117695301.pdf)
- [YourStory: DPDP Rules rollout over 18 months](https://yourstory.com/2025/11/digital-personal-data-protection-dpdp-rules-2025-rollout-over-18-months)
- [SCC Online: DPDP Rules 2025 key highlights](https://www.scconline.com/blog/post/2025/12/26/digital-personal-data-protection-rules-2025-key-highlights/)
- [Google Play: Health apps declaration](https://support.google.com/googleplay/android-developer/answer/14738291)
- [Google Play: Health content and services policy](https://support.google.com/googleplay/android-developer/answer/16679511?hl=en)
- [Apple: App Review Guidelines](https://developer.apple.com/support/downloads/terms/app-review-guidelines/App-Review-Guidelines-English-UK.pdf)
- [Apple: HealthKit](https://developer.apple.com/healthkit)
- [Apple developer forum: Guideline 5.1.3(ii) and iCloud](https://developer.apple.com/forums/thread/844150)
