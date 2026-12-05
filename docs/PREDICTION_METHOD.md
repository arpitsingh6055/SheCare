# Prediction method (Deliverable D)

Status: implemented in `app/lib/cycle_engine.dart` and tested in
`app/test/cycle_engine_test.dart` with 28 synthetic-history tests. **Clinician review of the
assumptions and wording has not happened yet.** It should happen before release.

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

No other signal is used. That means no temperature, no LH tests and no population data.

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
| Window | the last **6** used cycles |
| Cycle length L | the **median** of the window. 28 days if the window is empty. |
| Expected start | latest start + L |
| Half-width h | no cycles: **±5**. 1–2 cycles: ceil(spread/2) clamped to 2–10, **at least 4**. 3+ cycles: ceil(spread/2) clamped to **2–10**. |
| Range | expected − h to expected + h |
| Withheld | 3+ cycles whose spread is over **20 days**: no date is shown. The app explains why. |
| Basis label | "Based on a typical 28-day cycle" / "Based on N cycles" / "Based on your last N cycles" |
| Variability label | spread ≤7: consistent. 8–14: varied. >14: very varied. Shown only with 3+ cycles. |

Why the median over the last 6 cycles: one unusual cycle (illness, travel, a missed log)
moves a mean much more than a median. A rolling window follows gradual change, such as
adolescence or perimenopause, without being pinned to old history. Tests cover regular,
short, long, outlier, drifting and highly variable histories.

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

- Estimated ovulation = expected start − 14 days. A 14-day luteal phase is a population assumption, and individuals vary.
- Fertile window = (earliest − 19 days) to (latest − 14 days). That is the five days before the ovulation estimate plus the day itself, widened by the range.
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
11. No history gives 28 days ±5.
12. Regular 28-day cycles.
13. Consistent 24-day and 35-day cycles.
14. The median resists an outlier.
15. Gradual drift is followed.
16. One or two cycles give at least ±4.
17. Highly variable history is withheld.
18. Late status.
19. Due-now status.
20. Ongoing period.
21. Paused estimates.
22. Correcting a start recalculates everything.
23. Averages.
24. Calendar: recorded data wins and no past estimates are drawn.
25. Fertility can be hidden.
26. Spotting stays distinct.
27. Leap day and month boundaries.
28. A start dated after today is ignored until that day.

Reminder planning (5 tests) and period start, end, edit, delete and onboarding (11 tests) are
covered in `test/reminders_test.dart` and `test/period_actions_test.dart`.

## 10. Known limitations

- This is the calendar method. It is weakest for irregular cycles, PCOS, after stopping hormonal contraception, postpartum, perimenopause and adolescence. The app widens the range or withholds the estimate, but it can't do better without other signals.
- The 14-day luteal assumption isn't personalised.
- The thresholds (15/60, 20-day spread, ±4 minimum) are reasoned defaults, not clinically validated values. **Needs clinician review.**
- No accuracy has been measured on real data. It shouldn't be measured on real data without consent. See the metrics section in PRODUCT_REVIEW.md for a privacy-preserving approach.
