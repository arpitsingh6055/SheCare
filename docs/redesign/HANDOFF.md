# Hand-off: "2026 glass" redesign (branch `redesign/2026-glass`)

> **Update, 2026-12-26.** The redesign was finished on `claude/project-thread-3rous4`. Where this
> file and the code differ, the code is current. Main differences: Today is one card (ring with the
> day in its centre, the answer, the action) and the "swoop" timeline is gone; the week strip shows
> three days either side of today; the menu is a solid bar with labels; Insights has a cycle chart;
> Settings is grouped into cards; the check-in details, life situation, backup and report pages use
> `PageFrame` / `PageSection` / `Notice` from `tokens.dart`. `flutter test`: 186 passing. Still not
> done: a run on an emulator or a real phone.

Written 2026-12-21 on the owner's Windows PC, when work moved to cloud
sessions. The branch starts at `9cc89ba` (end of `redesign/warm-editorial`).

## Verified on this machine, after the last code edit

| Gate | Result |
|---|---|
| `flutter analyze` | `No issues found!` |
| `flutter test` (test/) | `+177: All tests passed!`, including the tap-target, labelled-tap-target and textContrast guideline tests for every Shell tab (360×640 and 412×915, text 1.0 and 2.0, light and dark), the sheets, lock page and onboarding |
| Goldens `GOLDEN_PHASE=glass flutter test test_goldens/glass_scenes_test.dart --update-goldens` | `+48: All tests passed!`: 30 scenes × 8 viewports = 240 PNGs in `app/test_goldens/out/glass/` (git-ignored), copied to `docs/redesign/glass/` for review, with no layout exceptions |
| Release APK (`tools/build.ps1`) | **Not produced.** Dart and resources compiled, including the new adaptive icon, vector drawables and v31 splash styles. Packaging then failed with `SigningConfig "release" is missing required property "storeFile"`, because `app/android/key.properties` doesn't exist on this PC. Run `tools/create-signing-key.ps1` or supply the key, then rebuild. The size delta has not been measured. The emoji WebPs total 382,888 bytes across 1x/2x/3x and the 4 font weights about 516 KB, so expect roughly +0.9 MB before compression. |
| Emulator screenshots | Not done. The AVD `shecare_api34` is in `.tooling/avd` on this PC. |
| Side-by-side with the reference, and repair passes | Not done. The reference frames are in `docs/redesign/reference/` on this PC only (git-ignored: they are frames of someone else's published concept and this repo is public). Re-extract them in the cloud from the owner's video `47a66ba1dda77ab3841fcdca238f9ce3.mp4` if it is uploaded there: `ffmpeg -ss <t> -i video.mp4 -frames:v 1 -vf crop=440:900:580:150 ref_<t>.png` at t = 5.5 (onboarding), 9.5, 15.5 (Today), 18.5 (content tiles), 27.5. |

Tool versions: Flutter 3.47.9 (framework c197ca5199), Dart 3.13.7, JDK
17.0.21.1+2, all in the git-ignored `.tooling/` folder on this PC. The
scripts are `tools/check.ps1` and `tools/build.ps1`. There are no new pub
packages, and no network, analytics or font fetching was added.

## What changed

- **Tokens** (`app/lib/ui/tokens.dart`):
  - Canvas `#F7F6F8` (dark: plum-black `#151017`).
  - Ink `#141116` and soft ink `#5A5360`: at least 5.0:1 on every mesh stop.
  - Period magenta `#C2255C`: white on it is 5.66:1, and it is 5.2:1 as text. `#E5457E` is used for graphics only.
  - Fertile purple `#7E43C4` and rest beige `#EFE3D8`.
  - The primary action is a black pill (a white pill in dark mode), 54 dp tall. Chips turn black with white text when selected.
  - One typeface: Plus Jakarta Sans, bundled as 4 static weights.
- **Mesh canvas:** `Atmosphere` / `MeshPainter`. Layered radial gradients (peach left, blush top, lilac right) cover the top ~42% (bloom: 58%) and fade to the canvas. Dark mode uses the same mesh at 22% alpha. No blur and no BackdropFilter.
- **Shell** (`app/lib/main.dart`):
  - No app bar.
  - Floating nav: 4 circular 52 dp buttons with 58 dp targets, tooltips and selected semantics. Settings is now the 4th tab: `SettingsPage(embedded: true)`.
  - New "Open-source licences" row, with entries registered in `registerLicenses()`.
- **Today** (`app/lib/ui/today.dart`):
  - Greeting with no name, and the brand mark.
  - Date and a calendar button that switches to the Calendar tab.
  - Two-week strip of 42 dp pills: today is black (with a check badge if logged), recorded period days are solid magenta, the estimated window is hatched and dashed, and fertile days are a lilac tint.
  - Hero card (`CycleDial`):
    - The cycle-day number and a legend.
    - A 270° ring: beige track, solid magenta recorded days, a lighter dashed magenta estimate window, and a lighter dashed purple fertile estimate (hidden when suppressed or late). A knob marks today, and there is one dot per day.
    - The centre is a phase illustration on a soft disc.
    - Below the ring, a swooping timeline with a magenta "Today" knob.
  - The ring sweeps on load, and the cards stagger and fade up. All motion collapses under reduced motion.
- **Onboarding:**
  - Welcome: `shecare.` wordmark, a huge "she / care." display word that a 3D heart overlaps, and all three honesty points kept.
  - Each step has a 3D illustration and a black-segment progress bar.
- **Lock / PIN:**
  - The lock page now follows the system theme (it used to be always dark), on the bloom mesh with a 3D lock.
  - Keys are white circles with a hairline and shadow, and turn black with a white digit while pressed.
- **Insights:** a 2×2 tile grid (pastel tile, 3D illustration, value and caption below), followed by the existing calm detail panels.
- **Calendar:** month grid inside a white 28 dp card. Cells are still ≥ 48 dp at 360 width.
- **Illustrations** (`app/lib/ui/art.dart`):
  - The code-drawn CustomPainter scenes were removed.
  - They are replaced by `EmojiArt` / `EmojiDisc` using Fluent Emoji 3D WebPs: 26 images at 1x/2x/3x of an 84 dp base, decoded with `ResizeImage` at drawn size (≤ 252 px), and excluded from semantics.
  - `Illustration(Art.x)` still works for older call sites.

## Logo decisions

- I drew three concepts first (crescent-drop, orbit-ring, "s" monogram), rendered to `docs/redesign/logo/concept_*.png`.
- The coordinator then supplied the final mark: **"s."**, a Plus Jakarta Sans 800 "s" and a period dot, white on a `#FFC9B5 → #F47FA8 → #B57BEA` diagonal with a white highlight at 30%,25%. That is what ships, and my concepts are kept only for the record.
- Android:
  - `mipmap-anydpi-v26/shecare_icon.xml`: gradient-vector background and vector foreground with the transform baked into the path data.
  - `<monochrome>` themed icon for Android 13+.
  - Splash: `drawable/launch_background.xml` with `shecare_splash_badge` (Android 10–11), and `values(-night)-v31/styles.xml` `windowSplashScreenAnimatedIcon` (Android 12+).
  - The "Notes" disguise icon is unchanged.
- Safe zone: the farthest point of the mark is 26.3 dp from the centre (limit 33 dp). It was checked under circle, squircle and rounded-square masks: `docs/redesign/logo/chosen_mask_*.png` and `chosen_masks_board.png`. 48 px colour and one-colour renders are `chosen_shecare_s*.png`.
- In the app, `BrandMark` paints the same path. `Wordmark` ("shecare" + gradient dot) is on the welcome screen.
- The font is the static Tokotype TTFs, not the variable Google Fonts TTF the brief named. Flutter maps `FontWeight` to static files reliably, while the variable file needs `fontVariations` on every style. Same family, same OFL.

## Honest gaps and known issues (visible in the goldens)

1. Dark mode: the ring's beige track (`#3A3036`) and the dashed estimate edges are low-key against the dark card. Consider lifting them.
2. At 360×640 with 2.0x text, the floating nav covers a large share of the viewport. The welcome CTA and "Restore" link also take about 40% of the height. They are usable and don't overflow, but they're cramped.
3. The emoji sources are only 256 px. The welcome heart (~0.6 × width) and the ring centre are upscaled about 1.5–2.3x on 3x phones, so they're slightly soft. Higher resolution needs other sources.
4. The week strip is display-only (no tap): 7 × 48 dp won't fit at 360 width with margins. The same facts are on the cards.
5. The reference's community/content feed and partner-pairing screens have no equivalent here, deliberately: offline only, no accounts.
6. Not yet done: emulator screenshots with screen privacy off, the release APK and its size delta, the side-by-side PNGs (reference frame next to the new Onboarding / Today / Insights) and the two repair passes.
7. `test_goldens/after_scenes_test.dart` (the old phase) has been updated for the new nav but not re-run. `glass_scenes_test.dart` is the current harness.

## Not pushed: the backup of the uncommitted Gemini work

- Local branch `backup/uncommitted-2026-12-21`, commit `9499e2a`. It holds the working-tree changes found on 2026-12-21.
- It includes six large PNGs in `app/assets/images/` (`hero_hug.png` and others) whose origin is unknown. Earlier notes said some of the owner's reference images are copyrighted (Freepik Premium, "Asma Original").
- The target repo is **public**, so this branch was kept local until the owner confirms the images may be published.
- None of its code is on `redesign/2026-glass`.

## Invariants to keep checking

- No INTERNET permission: the manifest is unchanged apart from icon references.
- `allowBackup=false`.
- FLAG_SECURE in release (the "Hide content" toggle is on by default).
- SQLCipher encryption and the 4-digit optional PIN.
- Undo snackbars and honest estimates: dashed or lighter = estimate, no safe days.
- The FIGO ranges and the contraception wording in `insights.dart` / `modes.dart`, which weren't touched.
