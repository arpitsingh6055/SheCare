# SheCare UI/UX redesign: "warm editorial"

Branch: `redesign/warm-editorial`, cut from `dev`. Not pushed.
Every claim below is tagged **[OBSERVED — VERIFIED]** (I ran it and read the output or looked at the image) or **[BLOCKED — reason]**.

---

## 1. Before baseline and root-cause audit

### 1.1 Starting state
- `git status` showed 17 modified lib files plus 2 untracked test files. This was uncommitted "Flo-inspired" work on top of `dev`. I committed it unchanged as `b5149af` so the redesign has a clean base. [OBSERVED — VERIFIED]
- These verbatim records are in `docs/redesign/baseline/`:
  - `git_status.txt`, `git_log.txt`, `git_diff_uncommitted.patch` (1,834 lines)
  - `flutter_version.txt`: Flutter 3.47.9, Dart 3.13.7
- `flutter analyze`: `No issues found!`. `dart analyze`: `No issues found!`. [OBSERVED — VERIFIED]
- `flutter test`: `+134: All tests passed!` [OBSERVED — VERIFIED]

### 1.2 Before PNGs
- 192 PNGs: 24 states × 8 viewports (360×640 and 412×915, light and dark, text scale 1.0 and 2.0). They are in `docs/redesign/before/`.
- Rendered with real Roboto, Material Icons and Noto Serif. Noto Serif stands in for Android's `serif` and was pulled from the emulator image.
- Harness: `app/test_goldens/before_scenes_test.dart`. It reproduces against `b5149af`.
- No layout exceptions in the Before matrix. [OBSERVED — VERIFIED]

### 1.3 Data and state problems found in the code as found (`b5149af`, including the Flo diff)

| # | Severity | Finding | Root cause | Fixed in |
|---|---|---|---|---|
| 1 | P0 | Overall pain could never be set anywhere. The severe-pain prompt could never fire, and exports always showed pain 0. | `DailyLog.pain` had no UI writer | `ui/sheets.dart` (Pain row), `advanced.dart` (Overall pain slider) |
| 2 | P0 | Clots could never be set. | No UI writer for `DailyLog.clots` | `advanced.dart` (Clots dropdown) |
| 3 | P0 | The CSV export dropped the period end date. | Cycles sheet only wrote the start | `reports.dart`: `period_start, period_end, period_end_estimated, excluded_cycle` |
| 4 | P1 | Ends inferred from the onboarding "usually lasts" chip were saved as if recorded. That fed made-up lengths into "usual period" and the health check. | `onboardingLogs` wrote `periodEnd` with no provenance | `periodEndEstimated` flag (`domain.dart`); `Period.endFromUsual`; `lengthKnown` excludes these ends |
| 5 | P1 | Split-brain tags: Skin breakout vs Acne, Low vs Sad. Quick check-in and Advanced counted them separately. | Two vocabularies | One key set; `tagAliases` maps the legacy names |
| 6 | P1 | Recall was bottlenecked. Each period needed its own modal date picker, and exact end dates were impossible (one global "usually lasts" chip). | Single-date picker flow | Multi-month tap recall (`ui/recall.dart`) |
| 7 | P1 | No lockout countdown, only a static "wait" message. PIN entry used text fields and the system keyboard. | — | `ui/pin_pad.dart`, `ui/lock_page.dart` |
| 8 | P1 | Calendar edits were one period at a time through sheets and pickers, and a multi-record change was not atomic. | Per-record `save` | `applyPeriodDays` plus `vault.saveAll` (one transaction) with one Undo |
| 9 | P2 | Flat, blank screens: one big number on Today, no hierarchy, dated Material defaults, Settings PIN in a dialog. | — | New design system (section 2) |

### 1.4 Before tap counts
Measured by `app/test_goldens/tapcount_before_test.dart`, which drives the real baseline widgets. Raw counts are in `docs/redesign/before/_tapcount.json`. [OBSERVED — VERIFIED] The table in section 5 compares them with After.

### 1.5 Fact-check items from the brief
- **FIGO regularity:** `insights.dart` already uses ≤9 days (ages 18–25 and 42–45) and ≤7 days (26–41); frequency 24–38 days; duration ≤8 days. [OBSERVED — VERIFIED]
- **FIGO citation:** already "FIGO 2018 (Munro et al.)". "2023" appears nowhere. [OBSERVED — VERIFIED]
- **Wearable copy:** there is no bpm or HRV copy anywhere in code or docs, so there was nothing to correct. [OBSERVED — VERIFIED]
- **Contraception:** now method-aware. "Safe days" is never shown. Details are in section 3.

---

## 2. Design system and asset architecture

- **Tokens** (`app/lib/ui/tokens.dart`):
  - Light palette: ivory paper `#FBF6EF`, card `#FFFCF8`, ink `#2A1F24`, soft ink `#5E5157`.
  - Accents: clay/period `#A14E3B`, predicted `#B0634D`, sage/fertile `#4F6C50`, plus plum.
  - Night palette: `#161216` and `#231C22`, with period colour `#E8937D`.
  - There is no pink-washing. Clay and sage carry the meaning, and estimates are always dashed or soft.
  - Spacing scale; radii 8/12/18/28/36/pill; motion tokens honour the system's "remove animations" setting.
- **Type:** Noto Serif / system serif for display and headline styles, Roboto for UI text. Both families are named explicitly in the theme.
- **Components:** `Panel`, `SectionLabel`, `EstimateTag`, `Hint`, `IconBadge` and the `Atmosphere` background (soft radial glows and contour lines; moods calm, bloom and night).
- **Illustrations:** six `CustomPainter` scenes in `app/lib/ui/art.dart` (welcome, emptyCycle, recall, calm, privacy, growth). They add no image or font assets and are excluded from semantics.
- **APK size,** comparing release builds made the same way (`--split-per-abi --obfuscate`, compressed native libraries) [OBSERVED — VERIFIED]:

| ABI | Before (`b5149af`) | After | Delta |
|---|---|---|---|
| arm64-v8a | 11,769,938 B | 11,817,554 B | **+47,616 B (+0.40%)** |
| armeabi-v7a | 10,969,870 B | 11,021,802 B | +51,932 B |
| x86_64 | 12,196,558 B | 12,243,498 B | +46,940 B |

  `--analyze-size` was not run. I measured the exact byte delta of the shipped APKs instead. [BLOCKED — not run; the byte delta above is the measured figure]
- **Dependencies:** `pubspec.yaml` is unchanged. There are no new packages and no network, analytics or crash SDKs. [OBSERVED — VERIFIED]

---

## 3. Key redesign changes

**Recall (onboarding and "Add past periods")** — `ui/recall.dart`, `period_actions.dart` (`recallTap`, `recallLogs`):
- Month grids start at 2 months and expand up to 12+1. You tap a first day, then a last day.
- "Usually lasts 3–8 days / Not sure" chips fill only the ends you didn't tap. Those ends are flagged `periodEndEstimated` and shown as estimated in exports.
- A live payoff card shows the window narrowing (for example 11 → 9 days). It is computed by the real `estimateNext` engine.
- Tests: `period recall (onboarding and backfill)` group.

**Skipping with 0 periods** lands on an inviting empty Today: illustration, "Your cycle starts here", "Add past periods" and "My period started today".
- Tests: `onboarding › 0 periods: skip everything, no PIN`, and `widget_test › empty state…`.

**Today** — `ui/today.dart`:
- `CycleDial` shows recorded bleeding as a solid clay arc, the estimate window as a soft dashed arc, fertile days in sage and a dot for today. Text inside the ring is capped at 1.3× so it never collides with the ring; the cards below follow full text size.
- Next-period card with a Recorded/Estimate key and the basis ("From your last 3 cycles").
- "Late is common" card.
- One primary action: "Period started today" or "Period ended today".
- **QuickLog:** bleeding chips and your top 6 symptoms (ranked by your own history). Each saves instantly with Undo. Bleeding logged outside a period offers "Start period".

**Calendar** — `ui/calendar_view.dart`:
- "Edit period days" mode: tap any days across months, then Save once with one Undo.
- Implemented by `applyPeriodDays`:
  - merges 1-day gaps
  - refuses runs over 3 weeks and cycles under 15 days, including against periods that were not edited
  - refuses future days
  - clears flow on unmarked days but keeps symptoms
  - keeps excluded cycles
- Tests: `direct calendar editing (period days)` group, and `calendar edit mode: mark days, save once, undo`.

**PIN (owner's change: 4 digits, optional)** — `vault.dart`, `ui/pin_pad.dart`, `ui/lock_page.dart`, `ui/onboarding.dart`, `backup_page.dart`:
- New PINs are exactly 4 digits (`newPinPattern`). Existing 4–12-digit PINs still unlock (`pinPattern`), so nobody is locked out.
- The PIN is optional: "Not now" sits in the onboarding top bar, always in view, and App lock can be switched on or off in Settings.
- Setup moves to the confirm step on the 4th digit with no Continue key.
  - First mismatch: the dots shake and you're asked to type it again.
  - Second mismatch: you start over.
  - A "Start over" button is always offered on the confirm step.
- Unlock submits on the 4th digit, or on the stored length for legacy PINs.
- Lockout shows a live `m:ss` countdown with a progress ring and disables the keys.
- Keys are 72 dp (64 dp on phones under 700 dp tall), with haptics and a press squash.
- Argon2id key derivation stays off the UI thread (`compute(derivePin)`, unchanged).
- Tests: `PIN: exactly 4 digits, optional; older longer PINs still unlock` (8 tests), plus `onboarding › 2 periods … then a 4-digit PIN`.

**Contraception (brief fact-check b)** — `modes.dart`:
- Combined pill, patch, ring and implant: "usually stops ovulation … not a guarantee". These may hide fertile estimates.
- Hormonal IUD, progestin-only pill and injection: "ovulation can still happen … hidden estimates don't mean you can't get pregnant".
- Copper IUD is its own non-hormonal choice and keeps forecasts and fertile days.
- "Safe days" is never shown.
- The method is saved and restored by backup.
- Tests: `hormonal contraception is method-aware, never "safe days"` group.

**Honest exports:** the CSV columns now carry recorded and estimated ends separately, and the PDF labels estimated ends. Tests: `exports keep recorded and estimated ends apart`.

New tests are in `app/test/redesign_test.dart` (43 tests). Four existing test files were updated for the new strings and flows.

---

## 4. Critique → repair → verify loop

**Pass 0 (getting the tests green).** The first post-redesign run was +127 −7. Fixes:
- updated the 7 tests to the new flows
- `applyPeriodDays` did not check spacing against periods outside the edited range (a real bug, caught by `overlapping runs … are refused`); fixed
- the edit-bar Cancel button failed text contrast (4.32:1 on periodSoft); it now uses ink colour.

**Pass 1** (240 After PNGs, reviewed by eye):
- PIN skip was off-screen at 360×640; moved "Not now" into the top bar.
- Off switches were nearly invisible on cream; the thumb and outline are now soft ink (≥3:1).
- The flow chip showed "None ✓" before anything was logged; it is now selected only once a log exists.
- The calendar edit bar had an oversized Save button and was left-aligned; it is now a right-aligned compact pair.
- On the lock screen, "Forgot PIN?" was clipped at 360×640; the keys are now compact on short phones.
- At 2× text, "CYCLE DAY" collided with the dial ring; dial text is now capped at 1.3×.
- The PIN subtitle was too long at 2×; I tightened the copy.

**Pass 2:**
- Re-captured all 240 PNGs and re-reviewed lock, PIN, Today, Settings and Calendar in light/dark and 1×/2×.
- Found a 7.7 px overflow in the onboarding progress bar at 2× once "Not now" sat in the top bar (caught by `audit_p2_baseline_test`). Fixed by moving the 48 px balance spacer into the AppBar actions.

**Final re-run of every oracle after the last edit:** analyze, all tests, 240 After PNGs (0 exceptions), tap counts, release APK, aapt2 and the emulator FLAG_SECURE check. Results are in section 5.

Remaining P2s I chose not to change:
- Settings reminder rows have no leading icons, while privacy rows do.
- The Advanced log app bar uses the sans title rather than serif.
- The late-cycle dial wraps today's dot to 12 o'clock once you are past the usual length.

---

## 5. Final gate scorecard

| Gate | Command | Result |
|---|---|---|
| Dart analyze | `dart analyze lib` | `No issues found!` [OBSERVED — VERIFIED] |
| Flutter analyze | `flutter analyze` | `No issues found!` [OBSERVED — VERIFIED] |
| Tests | `flutter test` | `+177: All tests passed!` (was 134) [OBSERVED — VERIFIED] |
| No overflows across the matrix | `GOLDEN_PHASE=after flutter test test_goldens/after_scenes_test.dart --update-goldens` | `+48: All tests passed!`; 240 PNGs; `_layout_exceptions.txt` not created [OBSERVED — VERIFIED] |
| androidTapTarget / labeledTapTarget / textContrast | `redesign_test.dart › accessibility guidelines…` (lock, PIN setup, onboarding welcome + recall step, Today, Calendar, edit mode × light/dark × 1×/2×), plus the existing `audit_p2_baseline_test` matrix | pass [OBSERVED — VERIFIED] |
| Release APK | `tools\build.ps1` (`--split-per-abi --obfuscate`) | 3 APKs built [OBSERVED — VERIFIED]. Signed with a throwaway test key because no `key.properties` is on this machine (see note 1) |
| INTERNET permission | `aapt2 dump permissions app-arm64-v8a-release.apk` | Only USE_BIOMETRIC, POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED and the dynamic-receiver permission. **No INTERNET** [OBSERVED — VERIFIED] |
| allowBackup | `aapt2 dump xmltree … AndroidManifest.xml` | `allowBackup=false` [OBSERVED — VERIFIED] |
| FLAG_SECURE in release | Installed the x86_64 release APK on the emulator; `dumpsys window` | `fl=… SECURE …` [OBSERVED — VERIFIED]. `MainActivity.kt` is untouched |
| APK size delta | Byte compare against a `b5149af` release build | +47.6 KB arm64 (+0.40%) [OBSERVED — VERIFIED] |
| Frame timing | — | [BLOCKED — `dumpsys gfxinfo` does not see Flutter's raster thread; a profile-mode timeline on a real device is needed] |
| No network/analytics/crash SDKs | `pubspec.yaml` diff | unchanged [OBSERVED — VERIFIED] |

**Note 1 (release build):**
- The first release build failed at compile time. A stale `GeneratedPluginRegistrant.java`, left by a debug build, registered the dev-only `integration_test` plugin. The file is generated and gitignored; I deleted it so it could regenerate.
- After that, only signing was missing. I made a 2-day throwaway keystore in my temp folder, wrote a temporary `key.properties`, built, then deleted `key.properties`.
- **Your real release key was never touched, and those test-signed APKs are not for distribution.**
- To make a real release, put your own `key.properties` back and run `tools\build.ps1`.

**Tap counts, Before → After** (`docs/redesign/{before,after}/_tapcount.json`) [OBSERVED — VERIFIED]:

| Task | Before | After |
|---|---|---|
| Onboarding, 0 periods | 4 taps | 5 taps (the "What fits best" situation screen is now its own step) |
| Onboarding, 1 period | 7 taps, 1 modal, start only | **7 taps, 0 modals, start + exact end** |
| Onboarding, 3 periods | 13 taps, 3 modals, starts only | **12 taps, 0 modals, starts + ends** |
| Onboarding, 6 periods | 22 taps, 6 modals, starts only | **19 taps, 0 modals, starts + ends** |
| PIN setup + confirm in onboarding | 6 taps + 8 keyboard keys = 14 | **4 taps + 8 keypad keys = 12**, no system keyboard |
| Period started today + Heavy + 2 symptoms | 7 taps, 2 sheets | **4 taps, 0 sheets** |
| Period ended today | 2 taps, 1 sheet | **1 tap** |
| Backfill a forgotten period (start + end) | 11 taps, 3 modals | **4 taps** via "Add past periods", or 9 via calendar edit mode; 0 modals |

### Remaining device and usability checklist (needs a person or a real phone)
- [ ] Haptics feel right on a real device (selection click on keys, heavy impact on mismatch).
- [ ] TalkBack pass through onboarding recall: reading the day cells and the "X of 4 digits entered" announcements.
- [ ] System font "serif" on the target phones matches the intended editorial look (the test PNGs use Noto Serif).
- [ ] Biometric unlock end to end with a stored 4-digit PIN, and with a legacy 6-digit PIN.
- [ ] Lockout countdown survives app restart (it reads `retryAfter` from storage).
- [ ] Frame timing in profile mode on a mid-range phone, scrolling Today and Calendar.
- [ ] A 3–5 person hallway test of "add your last 2 periods" with no instructions.

### Where the PNGs are
- Before: `docs/redesign/before/*.png` (192)
- After: `docs/redesign/after/*.png` (240)
- Naming: `<state>__<width>x<height>_<light|dark>_<1x|2x>.png`
