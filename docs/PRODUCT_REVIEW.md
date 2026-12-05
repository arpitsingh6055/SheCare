# Product review and redesign (Deliverables A and B, plus metrics)

All observations come from running the app on an Android 10 emulator with synthetic data.
Baseline screenshots are in `screenshots/before/`, and the redesigned app is in `screenshots/after/`.

## A. Diagnosis of the app as found (commit 2a6862b)

| # | Area | What we saw | Impact | Priority |
|---|---|---|---|---|
| 1 | Build | `tools/build.ps1` stopped on the first line Gradle wrote to stderr under Windows PowerShell 5.1. | Nobody could build with the project's own script. | Critical, fixed |
| 2 | Onboarding | A 6–12 digit PIN, a confirmation and a disclaimer checkbox were all required before anything else (b01). The app asked for no cycle information. | High drop-off risk. The first screen after setup was empty. | High |
| 3 | Core value | No estimate at all until several periods had been logged ("No assumed 28-day cycle", b02/b06). With one period logged, Home said "Log past periods to begin". | The main question, "when is my next period?", went unanswered for new users. | High |
| 4 | Period model | There was no period end. A period was one check-in toggle ("First day of a new period", b04). There was no "my period ended" action and no period length. | Couldn't show the period on the calendar or calculate average period length. Backdating meant working through check-ins day by day. | High |
| 5 | Navigation | Four tabs (Home, Log, Calendar, Insights). The Log tab was a hub of buttons (b09) that copied Home. | Two ways to do the same thing and no obvious primary action. | Medium |
| 6 | Home | A large decorative ring with "Welcome / Your personal rhythm" and no number (b02). The check-in card was below the fold. | No glanceable status. | Medium |
| 7 | Check-in | Long form: flow, first-day toggle, a 0–10 pain slider, clots, mood chips, notes, then more below (b04/b05). | Took well over 15 seconds. Mood and symptoms were mixed in one list ("Tired", "Cramps"). | Medium |
| 8 | Calendar | Logged days were shown only by coloured numerals (b07). A predicted range used an outline that is only explained in prose. No fertile window. | Colour-only meaning. Little planning value. | Medium |
| 9 | Health prompts | One "Heavy" day immediately showed a doctor prompt in a banner at the top of Home. | Alarming and over-sensitive, because a heavy first day is common. | Medium |
| 10 | Reminders | Only one daily reminder. Nothing tied to the cycle. | Missed the main reminder use cases. | Medium |
| 11 | Lock | A PIN was mandatory for everyone. | Encryption is good, but forcing a PIN adds friction for people who don't need one. | Medium |
| 12 | Strengths kept | SQLCipher encryption with an Argon2id-wrapped key, no network permission, OS backup turned off, FLAG_SECURE, an encrypted backup with a recovery key, a PDF/CSV export with an explanation, a neutral launcher alias, life-situation modes, health-prompt logic. (The 13+ age statement on the old onboarding was not carried over. See PRIVACY_SECURITY §4.) | These were kept, and the redesign builds on them. | n/a |

## B. Redesigned experience

### Principles

1. Today answers three questions at a glance: what day of my cycle it is, when the next period is, and what I should do now.
2. Every estimate says it is an estimate and what it is based on.
3. Recorded data always wins over estimates, and every change can be undone.
4. Privacy is the default. Optional protection is explained in plain words.

### Information architecture

- **Today** (`ui/today.dart`): a cycle-day or period-day number, the next-period sentence with a range and a basis tag, a fertile note (optional), **one adaptive main button** (Log your last period / Log period / End period), Daily check-in, and an occasional note about recent logs.
- **Calendar** (`ui/calendar_view.dart`): a month grid with patterns that don't rely on colour alone, a legend, and a day panel for checking in or editing a period from any past day.
- **Insights** (`ui/insights_view.dart`): average cycle, average period, a cycle-to-cycle description with bars, symptom patterns over 90 days, and history with "used / not used" reasons plus edit and exclude.
- **Settings**: privacy and lock, reminders, estimates, your data, appearance.
- The Log tab has been removed.

### Key journeys

| Journey | Before | After |
|---|---|---|
| First run to first estimate | PIN form, then an empty home | Welcome with 3 promises, then last period (optional earlier ones and typical length), then the fertile choice, then an optional PIN. You land on a cycle day and an estimated range. |
| Period starts | Open check-in, pick flow, flip the first-day toggle, save | Log period, then Today / Yesterday / pick, then flow, then Save. Undo is offered. |
| Period ends | Not possible | End period, then the last day, then Save |
| Fix a wrong date | Edit individual days | Calendar or History, then Edit period (start and end are checked for overlap) |
| Daily check-in | Long form | One sheet of tap chips: bleeding, body, mood, energy, note. The advanced form is still available. |
| Leave a cycle out of estimates | Not possible | History menu, then Exclude. It stays visible with its reason. |
| Unlock | Type a 6–12 digit PIN in a text field, then tap Unlock | Optional 4–12 digit PIN on a number pad. Opens the moment the last digit is typed. |

### Accessibility

- Every calendar day has a full screen-reader label (date, today, what kind of day, estimated or recorded).
- Patterns are filled, dashed, ring and dot, so meaning doesn't depend on colour.
- Checked at 2× text scale with no overflow (widget test).
- Dark theme.
- Touch targets are at least 48 dp.

### Design system

`ui/tokens.dart` holds the palette (warm ivory and ink, terracotta for recorded periods, sage for fertile estimates, plus dark variants), spacing, radii, type and the shared components: Panel, EstimateTag, Hint and toast.

## Metrics (definitions and how to measure them privately)

The app has **no analytics, and none were added.** These metrics are defined for a future
opt-in study or a usability test. They are not collected today.

| Metric | Definition | Privacy-preserving way to measure |
|---|---|---|
| Activation | The share of new installs that reach Today with at least 1 period start within 10 minutes | Moderated usability sessions, or an opt-in on-device counter that the user chooses to share as a single yes/no |
| Time to first estimate | The median seconds from first launch to the first estimate shown | Usability sessions with a stopwatch, or on-device timing shown to the tester |
| Check-in duration | The median seconds from opening the check-in sheet to saving. Target under 15 seconds. | Usability sessions. An optional local-only debug readout. |
| Estimate accuracy | The share of period starts that fall inside the shown range, and the absolute error in days from the expected date | Calculated **on the device** from the user's own history and shown to them in Insights. Shared only as an aggregate number if the user opts in. |
| Correction rate | Edits per 10 period starts | On-device only |
| Retention (week 4) | Users with at least 1 log in week 4 | No server-side tracking. If it's needed, use Play Console's aggregate retention, which is install-level only. |
| Reminder usefulness | The share of reminders that lead to an app open within 1 hour | On-device count, opt-in sharing only |

Rules for any future measurement: opt-in, no identifiers, no dates or health values leave the device,
only aggregated counts, and it is documented in the privacy policy and the Data safety form.
