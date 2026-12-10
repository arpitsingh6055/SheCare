# Prediction method (Deliverable D)

Status: implemented in `app/lib/cycle_engine.dart` and tested in
`app/test/cycle_engine_test.dart` with 32 tests (cycle insights: section 11, 23 tests). The constants were fitted and checked on real
cycle data (section 4.1), reproducible with `tools/prediction_research/evaluate.py`.
**Clinician review of the assumptions and wording has not happened yet.** It should happen
before release.

SheCare gives calendar-method estimates to help people plan. They are informational only.
They cannot detect or confirm ovulation, are not contraception, and are not a diagnosis.
The app says this wherever an estimate appears: the estimate tag, the "How estimates work"
sheet, the fertile-window note and the onboarding notice.

## 1. Inputs

The only inputs are the user's own day records (`DailyLog`).

- `periodStart`: this day is the first day of a period.
- `periodEnd`: this day is the last day of bleeding.
- `flow`: one of None, Spotting, Light, Medium or Heavy. Light, Medium and Heavy count as bleeding. Spotting never does.
- `excluded`: set on a period start when the user chooses to leave that cycle out.
- The life-situation setting. Hormonal contraception, pregnancy, postpartum and perimenopause pause estimates. A context start date excludes older cycles.

No other signal is used on the phone: no temperature and no LH tests. Two population numbers
are built in as constants, the 29-day default and the 29.3-day prior for one or two cycles. Both
come from the research data in section 4.1, and no user data ever leaves the phone.

## 2. Periods

| Rule | Value |
|---|---|
| A period begins | on a day marked `periodStart`. Spotting alone never starts one. Starts dated after today are ignored until that day. |
| Recorded end | the first `periodEnd` at or after the start and before the next start |
| No recorded end, latest period, started under 10 days ago | **ongoing** |
| No recorded end otherwise | end is **inferred** as the last bleeding day in a run that allows 1-day gaps, capped at 15 days. With no bleeding logged, the end is the start day. Inferred ends are labelled "(end estimated)". |
| Average period length | only periods with a known length are counted. Ongoing periods and single-day starts with no bleeding data are excluded. |

How actions edit the data (`app/lib/period_actions.dart`):

- A new start can't be in the future, can't duplicate an existing start, and can't fall inside an existing period.
- A start up to 7 days before an existing period **moves that period's start** instead of adding a second period. The sheet says so before saving ("This moves the start of your current period from Dec 5 to Dec 3"). A start 8–14 days before the next period is refused with a reason, because it would make a cycle shorter than 15 days, which is almost always a wrong date.
- Starting a period while another is ongoing closes the old one the day before.
- Editing a period so that it fully covers another one (3 weeks at most in total) folds the other one in: its markers go, its daily records stay. This also repairs data saved by builds before 2026-12-05, where moving a start earlier added a separate 1-day period.
- Editing checks for overlap and a 20-day maximum length. Only the latest period may stay open.
- Deleting a period removes its markers but keeps the notes and symptoms on those days.
- Every change can be undone.

## 3. Cycles

- **Cycle length** is the number of days from one period start to the next.
- A cycle is **used** for estimates only if it is 15–60 days long, the user hasn't excluded it, and it doesn't start before the current life-situation context.
- Cycles that aren't used stay visible in Insights, with the reason ("Not used: unusually short", "Excluded by you", and so on).
- The reasoning: lengths outside 15–60 days most often mean a missed or doubled start log. Leaving them out keeps one mistake from distorting every later estimate, and the user can still see them.

## 4. Next-period estimate

| Step | Rule |
|---|---|
| Window | the last **6** used cycles. n = how many there are. |
| Cycle length L, n = 0 | **29** days |
| Cycle length L, n = 1–2 | round((n × median + 0.5 × 29.3) / (n + 0.5)). The personal median, pulled toward the population mean as if that were half a cycle. |
| Cycle length L, n ≥ 3 | the **median** of the window |
| Expected start | latest start + L |
| Half-width h, n = 0 | **±5** |
| Half-width h, n = 1 | **±4** |
| Half-width h, n ≥ 2 | round(base + **0.2** × spread), kept between **2 and 10**. Base is **2.5** for 2 cycles, **2.0** for 3–5, **1.5** for 6. Spread = longest − shortest cycle in the window. |
| Range | expected − h to expected + h |
| Withheld | 3+ cycles whose spread is over **20 days**: no date is shown. The app explains why. |
| Basis label | "Based on a typical 29-day cycle" / "Based on N cycles" / "Based on your last N cycles" |
| Variability label | spread ≤7: consistent. 8–14: varied. >14: very varied. Shown only with 3+ cycles. |

Rounding is half away from zero (Dart `round()`), so 2.5 becomes 3.

### 4.1 Evidence from real cycle data

**Data.** "Menstrual Cycle Data" from Richard J. Fehring's Marquette University study of
internet-supported natural family planning (2012,
[epublications.marquette.edu/data_nfp/7](https://epublications.marquette.edu/data_nfp/7),
licence CC BY-NC-ND 4.0). After removing 16 duplicated rows (4 women appear twice) there are
1,649 cycles from 159 women aged 21–43, with each cycle's length and, for 1,500 cycles, an
ovulation day estimated with an LH-detecting fertility monitor. Mean cycle length is 29.3 days
and only 14% of cycles are exactly 28 days. That matches 612,613 cycles recorded in the Natural
Cycles app (Bull et al., *npj Digital Medicine* 2019: mean 29.3 days, about 13% at 28 days), so
the data looks representative of regularly cycling women. The raw data isn't stored in this
repository.

**Method.** Every cycle is predicted only from the same woman's earlier cycles, exactly as the
app would have done at the time. Error is predicted start − actual start. The range widths were
chosen as the narrowest that put at least 80% of next periods inside the range in every
history group. To check the fit generalises, it was repeated with 5-fold cross-validation split
by woman: widths fitted on 4/5 of the women, scored on the rest.

**Results** (full tables in `tools/prediction_research/RESULTS.md`):

| | Old rule (v0.1.0) | New rule |
|---|---:|---:|
| Typical miss (mean absolute error), all predictions | 2.31 days | 2.27 days |
| With no cycles yet | 3.21 days, 2 days early on average | 3.05 days, 1 day early on average |
| With 1 cycle | 2.79 days | 2.54 days |
| With 2 cycles | 2.28 days | 2.17 days |
| Range covers the actual start | 82% overall, but 77–89% depending on history | 80–86% in every group, the same when cross-validated |
| Average range width | 8.1 days | 7.3 days |

What the evidence changed:

- **Default 28 → 29 days.** First cycles in the data have a median of 29 days. 28 made first
  estimates 2 days early on average.
- **A light prior for one or two cycles.** One cycle is a noisy guess at someone's usual
  length. Pulling it toward 29.3 days cut the early error from 2.55 to 2.37 days. A heavier pull
  (weight 1 or 2) was no better overall and made consistently short cyclers' estimates late, so
  the weight is 0.5 and it stops at 3 cycles. People with consistent 24-day or 35-day cycles get
  their own median from the third cycle on.
- **Calibrated ranges.** The old rule covered too little with 1 or 3–5 cycles and too much with
  2. A spread measured on few cycles underestimates true variability, so the base width now
  shrinks as history grows, and the range grows by 0.2 days per day of spread (the old rule grew
  by 0.5, too fast for high spreads).

What the evidence kept:

- **The median.** On this clean data the mean is equally accurate (2.28 vs 2.30 days). But when
  10% of period logs were dropped at random, merging two cycles, the mean's error rose to 3.39
  days and the median's only to 2.63. Real users miss logs, so the median stays.
- **Withholding over 20 days of spread.** It triggered on only 5 of 1,649 predictions here,
  because the study enrolled women with mostly regular cycles. It could not be tuned on this
  data (see limitations).

The irreducible part: within one woman, cycle length varies with a variance of 7.5 days², which
is about 70% of the new rule's squared error (10.7 days²). No calendar rule can remove that.

## 5. Status on a given day

| Status | When | Today screen |
|---|---|---|
| empty | no period logged | "Let's start with your last period" |
| onPeriod | an ongoing period contains today | Period day N, End period button |
| between | before the earliest date | Cycle day N, "Next period in about X days", range |
| dueNow | inside the range | "Your period could start any day" |
| late | after the latest date | "No new period logged yet… Cycles vary." No alarm language. Fertile window hidden. |
| noEstimate | withheld or paused | the reason is explained |

## 6. Fertile window and ovulation (optional, can be turned off)

- Estimated ovulation = expected start − 14 days. In the research data the median time from
  the monitor-detected ovulation day to the next period is 14 days (mean 14.3), so the offset is
  centred. Individuals vary around it.
- With logged ovulation (LH) tests, a positive test this cycle and a personal luteal phase can replace
  the 14-day assumption. See section 11.4.
- Fertile window = (earliest − 19 days) to (latest − 14 days). That is the five days before the
  ovulation estimate plus the day itself, widened by the range.
- Checked against measured ovulation in 1,500 cycles (new rule): the estimated ovulation day is
  off by 2.3 days on average and within ±2 days in 63% of cycles. The window contains 92% of the
  truly fertile days and the whole 6-day fertile window in 79% of cycles. It is 12.3 days long on
  average, and only 46% of its days are actually fertile. This is why the app never presents it
  as safe or unsafe days, and why it is not contraception.
- Hidden when the user turns fertility off, when estimates are paused or withheld, and when the period is late.
- Wording always reads "estimated" and "calendar estimate only, not confirmed ovulation". It is never presented as safe or unsafe days.

## 7. Calendar projection

- Up to 3 future cycles are drawn, shifted by L each time.
- Nothing is projected when the period is late.
- Recorded days always win over estimates.
- No estimate is drawn before today.
- Estimated days use a dashed outline (period) or a light fill and ring (fertile and ovulation), so they can be told apart without colour. The legend and the screen-reader labels say "estimated".

## 8. Reminders built from the estimate

Users opt in to each reminder.

| Reminder | When |
|---|---|
| Period | earliest − 2 days |
| Fertile | fertile start. Not sent when late. |
| Late | latest + 3 days |
| Daily check-in | every day at the chosen time |

- The schedule is recomputed after every change to records or settings.
- Reminders are resolved in local time, so they stay at the same local hour across time zones and DST. They are rescheduled after reboot, a time change and a time zone change.
- The default wording is neutral ("A gentle reminder / Tap to open.").

## 9. Tests (app/test/cycle_engine_test.dart)

1. A recorded end wins.
2. A missing end is inferred from bleeding, allowing 1-day gaps.
3. The latest open period is ongoing for up to 10 days.
4. Spotting never starts a period.
5. A backdated start splits a cycle.
6. A start inside an earlier period gives an unusable short cycle.
7. Length is start to start.
8. Implausible lengths are kept in history but not used.
9. User exclusion is respected.
10. Cycles before a context change are not used.
11. No history gives 29 days ±5.
12. The README worked example (29, 29, 28-day cycles) gives Dec 17 – Dec 21.
13. Regular 28-day cycles.
14. Consistent 24-day and 35-day cycles.
15. The median resists an outlier.
16. The half-width grows with spread and shrinks with more history.
17. Gradual drift is followed.
18. One cycle: ±4, pulled a little toward 29.3 days.
19. Two cycles: a lighter pull and a range from their spread.
20. From three cycles the median is used as is.
21. Highly variable history is withheld.
22. Late status.
23. Due-now status.
24. Ongoing period.
25. Paused estimates.
26. Correcting a start recalculates everything.
27. Averages.
28. Calendar: recorded data wins and no past estimates are drawn.
29. Fertility can be hidden.
30. Spotting stays distinct.
31. Leap day and month boundaries.
32. A start dated after today is ignored until that day.

Reminder planning (5 tests) and period start, end, edit, delete and onboarding (11 tests) are
covered in `test/reminders_test.dart` and `test/period_actions_test.dart`.

## 10. Known limitations

- This is the calendar method. It is weakest for irregular cycles, PCOS, after stopping hormonal contraception, postpartum, perimenopause and adolescence. The app widens the range or withholds the estimate, but it can't do better without other signals.
- **The research data under-represents irregular cycles.** The Marquette women were 21–43,
  charting for natural family planning, and mostly regular (cycles 18–54 days, 93% within
  21–35). The rules were fitted on them. The 15–60 day usable range and the 20-day withholding
  threshold could not be tested, because almost nothing in the data reaches them. A second
  dataset in the analysis (541 women from a PCOS study in Kerala hospitals, Kottarathil, Kaggle) shows why
  this matters: 53% of women with PCOS reported irregular cycles against 15% without. It has no
  cycle-by-cycle dates, so it can't be used to test predictions.
- The data has no teenagers and no one over 43. Accuracy for those groups is unmeasured.
- Ovulation days in the data come from a home fertility monitor plus charting, not ultrasound,
  so the ovulation check in section 6 measures agreement with a good estimate, not with ground
  truth.
- The 14-day luteal assumption is personalised only for people who log ovulation tests (section 11.4).
- The cycle health check uses published clinical reference ranges. It was not tested on the research data,
  and it needs clinician review like the rest.
- The data licence is CC BY-NC-ND 4.0 (non-commercial, no derivatives). The app ships only a few
  numbers derived from it, not the data. Check the licence terms before any commercial release.
- The thresholds are fitted defaults, not clinically validated values. **Needs clinician review.**
- Accuracy on SheCare's own users hasn't been measured and shouldn't be without consent. See the metrics section in PRODUCT_REVIEW.md for a privacy-preserving approach.

## 11. Cycle insights (app/lib/insights.dart)

Tested in `app/test/insights_test.dart` (23 tests). None of these change the next-period date.

### 11.1 Cycle health check

Compares recent logs with published reference ranges. It only looks at cycles and periods that
started in the last year, at most the last 6. It is off while estimates are paused.

| Check | Flagged when | Limits |
|---|---|---|
| How often periods come | 2 or more of the last 6 cycles are outside the range. Cycles over 60 days count (a long gap is what this looks for); cycles under 15 days don't (nearly always an extra start). | 24–38 days. Under 18: 21–45. |
| How regular cycles are | Shortest to longest used cycle in the last year differs by more than the limit. Needs 3 cycles. | 18–25: 9 days. 26–41: 7. 42–45: 9. No age given: 9. Not checked under 18, over 45 or in perimenopause. |
| How long periods last | 2 or more of the last 6 periods with a known length last longer than the limit. | 8 days. Under 18: 7. |
| Time since the last period | No new start for 90 days or more. | 90 days |

Sources: FIGO 2018 normal limits of menstruation (Munro et al., *Int J Gynaecol Obstet* 2018),
as summarised in AAFP, "Abnormal Uterine Bleeding in Premenopausal Women" (2019). For under 18:
ACOG Committee Opinion 651, "Menstruation in Girls and Adolescents: Using the Menstrual Cycle as
a Vital Sign".

- A finding must repeat, because one unusual cycle or period on its own is common.
- Every flag says it is worth mentioning to a doctor and is not a diagnosis, and names common
  harmless causes. Flags appear on Today as "A note about your recent logs", and the user can hide them.
- The age range is optional, stored encrypted with the other settings, and only changes which
  limits apply. With no age given the most lenient adult limit is used, so nobody is flagged
  because of an age they didn't give.
- This replaces the earlier prompt for 2 of the last 3 cycles outside 21–35 days. Cycles of
  36–38 days are within the FIGO range and are no longer flagged.

### 11.2 Usual period length

The median length of the last 6 periods with a known end (recorded or inferred from bleeding),
with the shortest and longest of them. It needs 2 periods. Today shows it during a period:
"Your periods usually last 5 days (4–6)".

### 11.3 Track record

For each of the user's last 6 periods, the next-period estimate is recomputed with today's
method from only the cycles recorded before it, exactly as the app works going forward. Cycles
that wouldn't be used (excluded, implausible or before a life-situation change) and withheld
estimates are skipped. The app reports how many periods started inside the range, how many
within 2 days of the middle date, and the typical (median) and largest miss. It needs 3 checked
periods.

### 11.4 Ovulation (LH) tests

The daily check-in has an optional "Ovulation test (LH)" row, shown when fertility estimates
are on. Results are stored as `measures['lh']` = `positive` or `negative`.

- **This cycle.** The first positive test from cycle day 6 to today moves the estimated
  ovulation to the next day, because ovulation usually follows the LH surge within about a day
  and a half. The fertile window becomes the 5 days before that plus the day itself. Later
  cycles go back to the calendar rule.
- **Personal luteal phase.** For each used cycle with a positive test from cycle day 6:
  luteal days = next start − (test day + 1). Values outside 7–19 days are ignored. With 2 or more
  such cycles (of the last 6), their median replaces the 14-day default for ovulation and the
  fertile window.
- **Not yet used for period dates.** Predicting the next period from ovulation plus the
  personal luteal phase may be more accurate, but it hasn't been tested on data. The Marquette
  data has monitor-measured ovulation days, so `evaluate.py` can test it before the period date
  uses it.

### 11.5 Late-period guidance

When today is past the estimated range, the explainer says how many of the user's last 12 used
cycles had already started by today's cycle day (with 3 or more cycles). It then gives calm next
steps: late periods are common and have everyday causes, most home pregnancy tests can be used
from the first day of a missed period, and talk to a doctor after 90 days or if worried. It
avoids alarm language.
