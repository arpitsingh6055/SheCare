# Avela — product requirements document

Version 1 · 15 October 2026 · Status: awaiting approval

## 1. Purpose and agreed scope

A private, offline Android companion for understanding menstrual cycles, symptoms and personal patterns. One user owns the installation, all records and every export. The intended first user is the requester’s girlfriend; the requester has no privileged access.

Flutter/Dart; Android 10 (API 29) minimum. Deliver a signed, installable release APK and source with build instructions. Exact phone model remains unknown. Physical-device acceptance requires installation and testing on her phone; an emulator alone cannot satisfy that requirement.

Support ages 13–17 and adults. Do not collect birthday, age band or time since first period. General education and conservative tracking are default. Personalized fertility estimates and trying-to-conceive features require an explicit, locally stored “I am 18 or older” confirmation; this is self-attestation, not age verification. Unknown eligibility means those features remain disabled. Revoking confirmation hides estimates without silently deleting observations.

No accounts, backend, ads, analytics, tracking SDKs, wearable integration or Health Connect permissions. The user explicitly removed wearable support. Partner functionality is replaced with manually previewed snapshots, available to everyone, with no standing access.

Quality target: coherent, fast, accessible and transparent about uncertainty. “Better than Flo or Clue” is a design aspiration, not a claim validated by this project.

## 2. Experience and navigation

Four main destinations: Home, Log, Calendar and Insights. Settings, education, condition templates, reports and backup are secondary destinations. A persistent thumb-accessible log action opens recent/favorite selections.

Visual direction: warm ivory surfaces, muted terracotta and plum, generous spacing and restrained motion. Distinct phase colors: menstrual terracotta, follicular sage, estimated ovulatory amber and luteal plum. Labels, icons and patterns carry meaning independently of color. Light and dark themes; respect reduced motion, screen-reader navigation and system text scaling. Minimum 48 dp touch targets; normal text contrast at least 4.5:1. Large text must not clip controls.

After PRD approval, produce one cohesive direction with four screen mockups: Home, Daily Log, Calendar and Insights. Wait for explicit selection/approval before implementation.

### Onboarding

Target under 60 seconds for the basic path: privacy and non-diagnostic/non-contraceptive notice; choose tracking goal/life context or skip; optionally enter last period start; create and confirm an app PIN. Optional biometrics, fertility activation, historical import and backup setup happen afterward. Do not force sensitive entries. Backup setup is a visible, dismissible follow-up, not silently considered complete.

Life contexts: natural cycles, hormonal contraception, postpartum/breastfeeding, perimenopause, pregnancy/pause tracking, and unspecified. Condition templates are independent of these contexts. Context changes have an effective date so incompatible histories are not blended.

### Screens

| Screen | Required behavior |
|---|---|
| Lock | PIN keypad, optional supported biometric unlock, retry delay, recovery explanation; no health details visible |
| Home | Cycle-day ring when known, prediction range and evidence label, quick log, recent notes, dismissible useful first-week prompts |
| Daily Log | Favorites first; flow, spotting, clots and pain; searchable categories and advanced measurements; obvious saved state and undo |
| Calendar | Actual bleeding visually distinct from predictions; edit historical days; uncertainty bands and accessible day descriptions |
| Insights | Observed symptom patterns, data coverage, cycle variation and monthly summary; useful sample explanations when data is insufficient |
| History | Period episodes, corrections, cycle inclusion/exclusion and reasons; no automatic deletion of unusual cycles |
| Condition templates | Optional PCOS, endometriosis, PMDD and perimenopause templates; multiple may be active; no diagnostic scoring |
| Reports | Date-range and field selection, exact preview, PDF and CSV export |
| Share a snapshot | Nothing preselected; select phase if available and/or a short note or other supported fields; preview exact output and share once |
| Settings | Privacy, PIN/biometrics, screenshot blocking, identity, reminders, units, life context, adult confirmation, backups, delete-all and safety information |

Common daily log target: open Log, select flow/pain/favorite tags, save in under 10 seconds. This target covers frequent entries, not completing all advanced fields. Verify with a timed task on the target device.

## 3. Tracking and data model

All health records, free text and health-related settings reside in the encrypted database. Use stable IDs, schema versions, creation/update times and local civil dates. Preserve date interpretation across time-zone travel. Missing data never means symptom-free.

| Entity | Main fields |
|---|---|
| Profile/settings | Units, goal, dated life contexts, theme, adult-feature confirmation, accessibility preferences |
| Period episode | Start/end, ongoing state, user confirmation; corrections and history linkage |
| Daily log | Local date; bleeding/flow, spotting, clot size category, pain 0–10, notes |
| Tag definition/entry | Stable key, category, label, severity scale, user-created flag; date, value and explicit absence where entered |
| Measurement | Type, value, unit, time, manual source, quality/confounder flags |
| Pain location | Body region, front/back, severity and optional note; accessible region-list alternative to diagram |
| Medication/supplement | Name, dose as entered, unit, schedule or taken event; no prescribing advice |
| Cycle analysis | Episode pair, length, exclusion flag/reason, algorithm version, derived estimates and input references |
| Condition preference | Enabled template and pinned fields; no inferred diagnosis |
| Reminder | Generic text, local schedule, enabled state; minimal non-health scheduling metadata outside the vault if needed |
| Safety-rule state | Rule version, evidence references, last shown/dismissed; no diagnostic labels |

Ship at least 100 curated tags across mood, energy, sleep, appetite, skin, digestion and libido, with searchable categories and a small default favorites set. Do not expose a wall of 100 controls. Support custom tags, BBT, cervical mucus, ovulation test results, weight, medication/supplement events and body-map pain. Preserve original measurement units; normalize for calculations. Add disturbed sleep, illness and measurement timing flags for temperature interpretation.

## 4. Prediction specification

Predictions are estimates, not diagnoses, contraception or proof of ovulation. Show ranges rather than a lone predicted date. Predicted phases are labeled estimated; if evidence cannot support a phase, show “phase uncertain.” Before adult confirmation, use a neutral cycle-progress ring and omit fertility-derived phase estimates.

Cycle length is the number of civil days between confirmed period starts. Spotting alone does not start a new cycle. User confirmation resolves episode boundaries; conflicting or overlapping edits require correction. An ongoing interval is not a completed cycle.

Proposed initial algorithm, versioned and testable:

1. Select up to the 12 latest completed, included cycles within the same relevant life context. Weight each by `0.85^k`, with k=0 for the newest. Never automatically remove an unusual cycle; flag it for optional review and explain the effect of excluding it.
2. Estimate central cycle length using the weighted mean. Form an explicitly heuristic range from weighted dispersion around that mean, using a minimum width of ±3 days and widening it for sparse or variable history. Initial multiplier is 1.5 weighted standard deviations; rounding is outward to whole days. This is not a calibrated probability interval.
3. With zero completed cycles, give no personalized date prediction. With one or two, show a provisional low-evidence range, at least ±7 days around the mean. Do not silently assume a 28-day cycle.
4. Initial evidence levels: low with fewer than three cycles or weighted standard deviation above seven days; moderate otherwise; higher with six or more cycles, standard deviation at most three days and adequate recording coverage. Label these “prediction confidence: evidence-based heuristic,” never a percentage accuracy claim. Exact constants are configurable and subject to validation.
5. Irregular history widens the range and explicitly explains variability. If the range is too broad to be useful, show insufficient predictability rather than false precision. Missing starts, excluded cycles and context changes reduce confidence. If the range passes without a logged period, mark the estimate stale and ask whether data is missing; do not slide it forward each day.

Temperature analysis is retrospective and optional. Initial candidate rule: three consecutive valid daily BBT readings above the highest of the preceding six valid daily readings, with a configurable rise margin (initial engineering value 0.2 °C). Require consecutive dates, compatible measurement conditions and no flagged confounders; gaps break the sequence. Present a “temperature shift consistent with possible ovulation,” never confirmation. This simplified rule needs clinical review and is not a fertility-awareness contraceptive method.

For eligible adults only, estimate ovulation timing as an uncertain interval around qualifying temperature shifts. Derive a luteal-length range from that interval to the next confirmed period; summarize only after at least three qualifying completed cycles. Without sufficient personal evidence, do not invent a fixed personal luteal length. Calendar-only fertile/ovulation estimates, if available, use clearly identified educational assumptions, broad ranges and low confidence; suppress them for highly variable or unsuitable contexts. Precise educational assumptions and copy require clinical review before release.

Hormonal contraception, pregnancy/pause and postpartum contexts suppress standard ovulation/fertility forecasts. Unspecified context defaults to conservative behavior. Perimenopause and PCOS templates do not independently diagnose irregularity; observed data determines whether estimates are supportable.

## 5. Insights and condition modes

Use descriptive associations, not causal claims. Compare symptom frequency/severity by observed cycle day; show phase associations only when phase estimates are available and mark them estimated. Require at least three usable cycles and sufficient entries per comparison (initial minimum five logged days per compared group). Show counts, missingness and uncertainty. Avoid significance claims or ranking hundreds of chance correlations as discoveries.

Monthly report card includes cycle lengths and variation, bleeding/pain burden, commonly logged symptoms, medication notes and data coverage. No health score, streak shame or implied symptom-free days.

Templates: PCOS emphasizes cycle variability and relevant skin/hair/metabolic observations; endometriosis emphasizes pelvic pain, bowel/bladder symptoms and impact on daily life; PMDD emphasizes daily mood and functional impact throughout the cycle; perimenopause emphasizes cycle changes, hot flashes, sleep and related symptoms. All are optional tracking aids. Summaries say “patterns worth discussing with your doctor,” reference logged evidence and never output a diagnosis or treatment recommendation.

## 6. Safety behavior

Onboarding, Settings and exported reports state: not a diagnostic tool and not contraception. Safety messages are deterministic, versioned and configurable in code, not generated diagnoses. A clinician has not reviewed this implementation; do not claim otherwise.

Requested triggers: very heavy bleeding, severe pain, 90+ days without a logged period, repeated cycles outside 21–35 days, and bleeding between periods. Proposed engineering definitions include pain ≥8/10 or significant functional impact; explicit flooding/rapid product saturation; and at least two of the last three eligible cycles outside the cycle-length band. Distinguish missing records from actual absence. Dismissal does not erase evidence; deduplicate prompts while allowing new worsening symptoms to prompt again.

Important age constraint: adult 21–35-day expectations cannot be applied universally. For unknown age, a repeated interval outside that band produces a neutral contextual discussion prompt, not “abnormal cycle.” Explain that adolescent patterns differ; do not infer age from fertility activation. Contextualize absent bleeding in pregnancy, hormonal contraception and postpartum settings. Severe symptoms should not be suppressed merely because a condition template is enabled.

Provide appropriately urgent wording for reported severe/worsening symptoms and concerning combinations such as very heavy bleeding with faintness, subject to clinical review. Local emergency guidance must not hard-code a foreign telephone number. Reference links may be opened only by user action in an external browser; core education is bundled offline.

Clinical basis: ACOG describes typical adolescent intervals of 21–45 days and flags intervals over 90 days; NHS guidance advises assessment for disruptive pain, bleeding between periods and missed periods. These support contextual prompts, not diagnostic conclusions. Sources are listed below. Clinical review of thresholds, temperature rules and localized safety copy remains an explicit release limitation if no reviewer is available.

## 7. Privacy and security architecture

Encrypt the SQLite database with SQLCipher or a maintained compatible implementation. Validate the selected Flutter/native binding on Android 10 before committing to it. Generate a random database key; never store it or the PIN in plaintext. Protect key wrapping with Android Keystore plus a vetted memory-hard PIN derivation strategy with per-install salt. Prefer hardware-backed Keystore protection where available, without assuming every device supplies it. Biometrics unlock through an authentication-bound cryptographic operation, not just a UI success flag.

Use a minimum six-digit app PIN, progressive retry delays and no destructive automatic wipe. Lock on leaving the app, obscure the recent-apps preview immediately, close sensitive views and release database access. Handle biometric prompts and system file pickers deliberately so returning from export/restore requires unlock without losing the transaction. Do not claim guaranteed erasure of every managed-memory copy.

Screenshot blocking is optional; recent-apps privacy is default. A neutral launcher alias/name/icon is optional, normal Avela identity default. Explain that disguise does not hide installation from Android settings. Test alias changes without stranding the launcher entry.

Exclude sensitive app data from Android/cloud backup; avoid internet permission and all health content in logs/crash output. Use system document pickers and temporary, narrow file-sharing grants instead of broad storage access. Request notification permission only on Android versions requiring it and only after reminders are enabled. Generic notification example: “A moment for yourself.” No phase or symptom details on the lock screen. Reminders use privacy-preserving local schedules and tolerate Android delivery delays; exact-alarm permission is not required.

Backup: user-initiated, versioned authenticated encryption using a cryptographically random recovery key shown for saving and confirmation. Include all records, custom tags and relevant settings; do not transfer device-bound keys or automatically enable biometrics. Explain that a lost device/uninstall cannot be recovered without both a backup and its recovery key. Avoid misleading users that a key alone recreates data.

Restore: validate format, integrity, schema and key in temporary isolated storage before touching the existing vault. Preview record counts/date coverage; require explicit replacement confirmation. Initial release uses replace-only restore, not ambiguous merging. Replace atomically; interruption or wrong key leaves existing data intact. Reconfigure local PIN/biometrics after recovery and clean up temporary files.

PDF, CSV and shared images are intentionally readable exports. Show selected content and warn before export; never include unselected fields. CSV neutralizes spreadsheet-formula injection. Use temporary private files, scoped sharing access and cleanup after use/next launch. Recipients may retain copies; sharing cannot be revoked. Provide delete-all with confirmation and key destruction; do not promise forensic erasure of flash storage or already exported copies.

## 8. Delivery milestones and acceptance

| Milestone | Deliverables | Required verification before proceeding |
|---|---|---|
| M1 | Flutter shell, onboarding, encrypted vault, lock, core bleeding/pain log, cycle history, prediction, Home/Calendar, generic reminders | Android 10 launch; regular/irregular/sparse synthetic prediction tests; outlier exclusion, date/time-zone changes and edits; persistence; wrong PIN/relock/biometric fallback; inspect database is unreadable without key |
| M2 | 100+ tags, custom tags, advanced measurements, temperature analysis, pain map, insights/monthly report | Temperature gaps/confounders and false-shift cases; missing data handling; insufficient-data insights; Unicode notes, edit/delete; accessible pain list; timed quick log |
| M3 | Condition templates, life contexts, education, adult confirmation and safety prompts | Templates never diagnose; context switches suppress unsupported estimates; adult feature revocation; threshold boundary tests and unknown-age wording. No wearable work |
| M4 | PDF/CSV, snapshot sharing, encrypted backup/restore, disguise, themes, accessibility and polish | Export selection/privacy; wrong/corrupt/truncated/unsupported backup and interrupted restore; successful cross-install recovery; large text/TalkBack/dark theme; launcher aliases; end-to-end regression |

Tests include leap days, consecutive corrections, duplicate starts, empty records, highly irregular sequences, excluded-only histories, prolonged ongoing cycles, temperature unit conversion and deterministic algorithm output. Use unit tests for calculations, widget tests for essential flows and Android integration/manual tests for platform security, file sharing and lifecycle behavior.

At each milestone: run relevant checks, fix failures and record results before continuing. No fabricated pass claims. Clinical validity is not established by synthetic tests.

Final delivery: signed APK, checksum, version information, source, dependency/license inventory, README with exact build/install commands, test results and known limitations. Preserve signing continuity instructions so future updates can install over the app; never publish signing secrets in source. If compilation is unavailable, document the exact blockers and tool installation/build commands as requested. A build alone is not proof of successful real-device operation.

Definition of done: user confirms installation and core flows on the target Android phone; automated and platform tests pass; no known crashes in logging, prediction, export or restore; backups recover correctly; privacy controls and export boundaries work. Any unavailable device or clinical validation is recorded rather than silently treated as complete.

## 9. Reference sources

- ACOG, Heavy and Abnormal Periods: https://www.acog.org/womens-health/faqs/heavy-and-abnormal-periods
- ACOG, Menstruation in Girls and Adolescents: https://www.acog.org/clinical/clinical-guidance/committee-opinion/articles/2015/12/menstruation-in-girls-and-adolescents-using-the-menstrual-cycle-as-a-vital-sign
- NHS, Period Pain: https://www.nhs.uk/symptoms/period-pain/
- NHS, Missed or Late Periods: https://www.nhs.uk/symptoms/missed-or-late-periods/
- Android Developers, Android Keystore: https://developer.android.com/privacy-and-security/keystore

## 10. Approval gate

Approval of this PRD authorizes the next step: four screen mockups in the agreed visual direction. Implementation waits until those mockups are approved. Unreviewed medical parameters remain documented engineering assumptions, not clinically validated rules.
