"""Evaluate SheCare's next-period estimate on real menstrual cycle data.

Standard library only, so it runs anywhere Python 3.9+ is installed:

    python tools/prediction_research/evaluate.py DATA/

The data files are not part of the repository (see README.md next to this file).
The script expects in the given folder:

  FedCycleData071012 (2).csv                  Fehring, Marquette University (required)
  PCOS_data_without_infertility(Full_new).csv Kottarathil, Kaggle (optional)

It writes RESULTS.md next to this file and prints the same text.

What it does
  1. Loads and cleans the Marquette cycle data (removes duplicated women).
  2. Backtests the old rule and the new rule the way the app uses them: for every
     woman and every cycle, predict that cycle's length from her earlier cycles only.
  3. Fits the new range widths with 5-fold cross-validation grouped by woman, so
     every reported number comes from women the fit never saw.
  4. Stress-tests robustness to missed period logs.
  5. Checks ovulation and fertile-window estimates against the study's measured
     (LH-monitor based) ovulation day.
"""

from __future__ import annotations

import collections
import csv
import itertools
import math
import os
import random
import statistics as st
import sys

# --------------------------------------------------------------------------
# The rule the app ships (must match app/lib/cycle_engine.dart).
# --------------------------------------------------------------------------
WINDOW = 6                 # recent usable cycles considered
DEFAULT_LENGTH = 29        # no completed cycle yet
DEFAULT_HALF = 5           # ±days with no completed cycle
POPULATION_MEAN = 29.3     # prior for 1-2 cycles
PRIOR_WEIGHT = 0.5         # prior counts as half a cycle
ONE_CYCLE_HALF = 4         # ±days with one cycle
SPREAD_SLOPE = 0.2         # extra half-width per day of spread
BASE_BY_COUNT = {2: 2.5, 3: 2.0, 4: 2.0, 5: 2.0}   # 6+ cycles: 1.5
BASE_6PLUS = 1.5
MIN_HALF, MAX_HALF = 2, 10
WITHHOLD_SPREAD = 20       # 3+ cycles spreading more than this: no date
LUTEAL_DAYS = 14           # ovulation = expected start - 14 days
TARGET_COVERAGE = 0.80
SEED = 20261206


def rnd(x: float) -> int:
    """Dart's int.round() for non-negative numbers (half away from zero)."""
    return int(math.floor(x + 0.5))


def median(v):
    s = sorted(v)
    m = len(s) // 2
    return s[m] if len(s) % 2 else rnd((s[m - 1] + s[m]) / 2)


# Old rule, as shipped in v0.1.0 ------------------------------------------------
def old_point(h):
    w = h[-WINDOW:]
    return 28 if not w else median(w)


def old_half(h):
    w = h[-WINDOW:]
    n = len(w)
    if n == 0:
        return 5
    sp = max(w) - min(w)
    if n >= 3 and sp > WITHHOLD_SPREAD:
        return None
    half = min(10, max(2, (sp + 1) // 2))
    return max(half, 4) if n < 3 else half


# New rule ---------------------------------------------------------------------
def new_point(h, prior_weight=PRIOR_WEIGHT):
    w = h[-WINDOW:]
    n = len(w)
    if n == 0:
        return DEFAULT_LENGTH
    if n <= 2:
        return rnd((n * median(w) + prior_weight * POPULATION_MEAN) / (n + prior_weight))
    return median(w)


def base_for(n, table=None, base6=None):
    table = BASE_BY_COUNT if table is None else table
    return table.get(n, BASE_6PLUS if base6 is None else base6)


def new_half(h, slope=SPREAD_SLOPE, table=None, base6=None):
    w = h[-WINDOW:]
    n = len(w)
    if n == 0:
        return DEFAULT_HALF
    if n == 1:
        return ONE_CYCLE_HALF
    sp = max(w) - min(w)
    if n >= 3 and sp > WITHHOLD_SPREAD:
        return None
    return min(MAX_HALF, max(MIN_HALF, rnd(base_for(n, table, base6) + slope * sp)))


# --------------------------------------------------------------------------
# Data
# --------------------------------------------------------------------------
def num(x):
    x = (x or "").strip()
    try:
        return float(x)
    except ValueError:
        return None


def load_marquette(path):
    rows = list(csv.DictReader(open(path, encoding="utf-8-sig")))
    seen, women, dup = set(), collections.defaultdict(list), 0
    for r in rows:
        key = (r["ClientID"], int(num(r["CycleNumber"])))
        if key in seen:
            dup += 1
            continue
        seen.add(key)
        women[r["ClientID"]].append(dict(
            n=key[1], L=int(num(r["LengthofCycle"])), ov=num(r["EstimatedDayofOvulation"]),
            peak=int(num(r["CycleWithPeakorNot"])), menses=num(r["LengthofMenses"]),
            repro=int(num(r["ReproductiveCategory"]))))
    for v in women.values():
        v.sort(key=lambda c: c["n"])
    return dict(women), len(rows), dup


def cases(women, ids):
    """(history, actual) for every cycle: history = that woman's earlier cycles."""
    for w in ids:
        lens = [c["L"] for c in women[w]]
        for k in range(len(lens)):
            yield w, lens[:k], lens[k]


def bucket(n):
    return "0" if n == 0 else "1" if n == 1 else "2" if n == 2 else "3-5" if n < 6 else "6+"


BUCKETS = ["0", "1", "2", "3-5", "6+", "all"]


def score(women, ids, point, half):
    agg = collections.defaultdict(list)
    for _, h, y in cases(women, ids):
        e, hh = point(h) - y, half(h)
        agg[bucket(len(h))].append((e, hh))
        agg["all"].append((e, hh))
    out = {}
    for b in BUCKETS:
        r = agg[b]
        shown = [(e, hh) for e, hh in r if hh is not None]
        out[b] = dict(
            n=len(r), mae=st.mean(abs(e) for e, _ in r), bias=st.mean(e for e, _ in r),
            w2=sum(abs(e) <= 2 for e, _ in r) / len(r),
            cov=sum(abs(e) <= hh for e, hh in shown) / len(shown),
            width=st.mean(2 * hh + 1 for _, hh in shown),
            late=sum(-e > hh for e, hh in shown) / len(shown),
            withheld=len(r) - len(shown))
    return out


# --------------------------------------------------------------------------
# Fitting the range widths (used for cross-validation and to confirm the constants)
# --------------------------------------------------------------------------
def fit_widths(women, ids):
    data = collections.defaultdict(list)
    for _, h, y in cases(women, ids):
        n = len(h[-WINDOW:])
        if n < 2:
            continue
        w = h[-WINDOW:]
        sp = max(w) - min(w)
        if n >= 3 and sp > WITHHOLD_SPREAD:
            continue
        g = "2" if n == 2 else "3-5" if n < 6 else "6+"
        data[g].append((abs(new_point(h) - y), sp))
    best = None
    for slope in [x / 20 for x in range(0, 13)]:
        base = {}
        for g in ("2", "3-5", "6+"):
            for a in [x / 2 for x in range(0, 13)]:
                hs = [min(MAX_HALF, max(MIN_HALF, rnd(a + slope * s))) for _, s in data[g]]
                if sum(e <= hh for (e, _), hh in zip(data[g], hs)) / len(hs) >= TARGET_COVERAGE:
                    base[g] = a
                    break
        if len(base) < 3:
            continue
        width = sum(min(MAX_HALF, max(MIN_HALF, rnd(base[g] + slope * s)))
                    for g in data for _, s in data[g])
        if best is None or width < best[0]:
            best = (width, slope, base)
    return best[1], best[2]


def folds(ids, k=5):
    ids = sorted(ids)
    random.Random(SEED).shuffle(ids)
    return [ids[i::k] for i in range(k)]


# --------------------------------------------------------------------------
# Report helpers
# --------------------------------------------------------------------------
lines = []


def out(s=""):
    lines.append(s)


def table(res, label):
    out(f"**{label}**")
    out()
    out("| Cycles of history | Predictions | Mean error (days) | Bias | Within ±2 days | Range covers | Range width | Arrives after range | Withheld |")
    out("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
    for b in BUCKETS:
        r = res[b]
        out(f"| {b} | {r['n']} | {r['mae']:.2f} | {r['bias']:+.2f} | {r['w2']:.0%} | {r['cov']:.0%} | "
            f"{r['width']:.1f} | {r['late']:.0%} | {r['withheld']} |")
    out()


def main(folder):
    women, raw_rows, dup = load_marquette(os.path.join(folder, "FedCycleData071012 (2).csv"))
    ids = sorted(women)
    allL = [c["L"] for v in women.values() for c in v]

    out("# Prediction research results")
    out()
    out("Generated by `tools/prediction_research/evaluate.py`. Do not edit by hand.")
    out()
    out("## Data")
    out()
    out(f"- Marquette cycle data: {raw_rows} rows read, {dup} duplicated rows removed "
        f"(4 women appear twice), leaving **{len(allL)} cycles from {len(ids)} women**.")
    out(f"- Cycle length: mean {st.mean(allL):.2f} days, median {st.median(allL):.0f}, "
        f"SD {st.pstdev(allL):.2f}, range {min(allL)}–{max(allL)}.")
    out(f"- {sum(x == 28 for x in allL) / len(allL):.0%} of cycles are exactly 28 days; "
        f"{sum(25 <= x <= 30 for x in allL) / len(allL):.0%} are 25–30 days.")
    within = [st.pvariance([c["L"] for c in v]) for v in women.values() if len(v) >= 3]
    means = [st.mean([c["L"] for c in v]) for v in women.values() if len(v) >= 3]
    out(f"- Women with 3+ cycles: mean within-woman variance {st.mean(within):.1f} days², "
        f"variance of women's own means {st.pvariance(means):.1f} days².")
    firsts = [v[0]["L"] for v in women.values()]
    out(f"- First recorded cycle: median {st.median(firsts):.0f} days, mean {st.mean(firsts):.1f}.")
    m = [c["menses"] for v in women.values() for c in v if c["menses"]]
    out(f"- Bleeding length: median {st.median(m):.0f} days, mean {st.mean(m):.2f}.")
    out()

    # ---- backtest ---------------------------------------------------------
    old = score(women, ids, old_point, old_half)
    new = score(women, ids, new_point, new_half)
    out("## Next-period estimate, every cycle predicted from earlier cycles only")
    out()
    out("Error = predicted start − actual start. The range is the shown earliest–latest dates.")
    out()
    table(old, "Old rule (v0.1.0: 28-day default, median of last 6, range ±ceil(spread/2))")
    table(new, "New rule (29-day default, light prior for 1–2 cycles, calibrated range)")

    # ---- cross-validation ------------------------------------------------
    out("## Cross-validation (5 folds, split by woman)")
    out()
    out("The range widths are refitted on 4/5 of the women and scored on the other 1/5, five times. "
        "This shows how the fitting procedure does on people it has not seen.")
    out()
    held = collections.defaultdict(list)
    fitted = []
    for test in folds(ids):
        train = [w for w in ids if w not in test]
        slope, base = fit_widths(women, train)
        fitted.append((slope, base))
        tab = {2: base["2"], 3: base["3-5"], 4: base["3-5"], 5: base["3-5"]}
        for _, h, y in cases(women, test):
            hh = new_half(h, slope, tab, base["6+"])
            e = new_point(h) - y
            held[bucket(len(h))].append((e, hh))
            held["all"].append((e, hh))
    out("| Cycles of history | Predictions | Range covers | Range width |")
    out("|---|---:|---:|---:|")
    for b in BUCKETS:
        shown = [(e, hh) for e, hh in held[b] if hh is not None]
        out(f"| {b} | {len(held[b])} | {sum(abs(e) <= hh for e, hh in shown) / len(shown):.0%} | "
            f"{st.mean(2 * hh + 1 for _, hh in shown):.1f} |")
    out()
    out("Fitted per fold (slope, base for 2 / 3–5 / 6+ cycles): " + "; ".join(
        f"{s:.2f}, {b['2']}/{b['3-5']}/{b['6+']}" for s, b in fitted))
    slope, base = fit_widths(women, ids)
    shipped = (SPREAD_SLOPE, BASE_BY_COUNT[2], BASE_BY_COUNT[3], BASE_6PLUS)
    full = (slope, base["2"], base["3-5"], base["6+"])
    out()
    out(f"Fitted on all women: slope {slope}, base {base['2']}/{base['3-5']}/{base['6+']}. "
        f"Shipped constants: slope {SPREAD_SLOPE}, base {BASE_BY_COUNT[2]}/{BASE_BY_COUNT[3]}/{BASE_6PLUS}. "
        + ("They match." if full == shipped else "**They differ: update the app or this script.**"))
    out()

    # ---- prior weight -------------------------------------------------------
    out("## Prior for one or two cycles")
    out()
    out("With 1–2 cycles the estimate is pulled toward the population mean. Weight 0 is the old behaviour.")
    out()
    out("| Prior weight | Mean error, all | Short cyclers (<27 d) mean error / bias | Long cyclers (>32 d) mean error / bias |")
    out("|---:|---:|---:|---:|")
    wm = {w: st.mean(c["L"] for c in women[w]) for w in ids}
    for k in (0, 0.5, 1, 2):
        r = collections.defaultdict(list)
        for w, h, y in cases(women, ids):
            if 1 <= len(h) <= 2:
                e = new_point(h, k) - y
                r["all"].append(e)
                if wm[w] < 27:
                    r["s"].append(e)
                if wm[w] > 32:
                    r["l"].append(e)
        out(f"| {k} | {st.mean(map(abs, r['all'])):.2f} | {st.mean(map(abs, r['s'])):.2f} / {st.mean(r['s']):+.2f} | "
            f"{st.mean(map(abs, r['l'])):.2f} / {st.mean(r['l']):+.2f} |")
    out()

    # ---- robustness ---------------------------------------------------------
    out("## Robustness to missed period logs")
    out()
    out("Real users sometimes miss logging a period, which merges two cycles into one long one. "
        "Here a share of history cycles is merged at random (when the sum stays ≤60 days) and the "
        "same predictions are made. Median versus mean of the last 6 cycles:")
    out()
    out("| Missed logs | Median: mean error | Mean: mean error |")
    out("|---:|---:|---:|")
    for c in (0, 0.05, 0.10):
        res = {}
        for kind in ("median", "mean"):
            rng = random.Random(7)
            errs = []
            for _, h, y in cases(women, ids):
                hh, i = [], 0
                while i < len(h):
                    if c and i + 1 < len(h) and rng.random() < c and h[i] + h[i + 1] <= 60:
                        hh.append(h[i] + h[i + 1])
                        i += 2
                    else:
                        hh.append(h[i])
                        i += 1
                w = hh[-WINDOW:]
                p = DEFAULT_LENGTH if not w else (median(w) if kind == "median" else rnd(st.mean(w)))
                errs.append(abs(p - y))
            res[kind] = st.mean(errs)
        out(f"| {c:.0%} | {res['median']:.2f} | {res['mean']:.2f} |")
    out()

    # ---- ovulation and fertile window ------------------------------------
    out("## Ovulation and fertile window against measured ovulation")
    out()
    fc = []
    for w in ids:
        cyc = women[w]
        for k, c in enumerate(cyc):
            if c["peak"] == 1 and c["ov"] is not None:
                fc.append(([x["L"] for x in cyc[:k]], c))
    lut = [c["L"] - c["ov"] for _, c in fc]
    out(f"- {len(fc)} cycles have a measured ovulation day. Days from ovulation to the next period "
        f"(cycle length − ovulation day + 1): mean {st.mean(lut) + 1:.2f}, median {st.median(lut) + 1:.0f}.")
    out(f"- The app places ovulation {LUTEAL_DAYS} days before the expected start, which matches that median.")
    out()
    out("| Rule | Ovulation mean error | Within ±2 days | True fertile days inside window | Whole 6-day window inside | Window length | Days in window that are fertile |")
    out("|---|---:|---:|---:|---:|---:|---:|")
    for label, point, half in (("Old rule", old_point, old_half), ("New rule", new_point, new_half)):
        oe, sens, full6, wl, prec, cnt = [], 0, 0, 0, 0, 0
        for h, c in fc:
            hh = half(h)
            if hh is None:
                continue
            p, ov = point(h), int(c["ov"])
            # cycle day 1 = period start. Expected start is cycle day p + 1.
            pred_ov = p + 1 - LUTEAL_DAYS
            lo, hi = (p - hh + 1) - (LUTEAL_DAYS + 5), (p + hh + 1) - LUTEAL_DAYS
            true = set(range(ov - 5, ov + 1))
            pred = set(range(lo, hi + 1))
            inter = len(true & pred)
            cnt += 1
            oe.append(pred_ov - ov)
            sens += inter / 6
            full6 += inter == 6
            wl += len(pred)
            prec += inter / len(pred)
        out(f"| {label} | {st.mean(map(abs, oe)):.2f} (bias {st.mean(oe):+.2f}) | "
            f"{sum(abs(e) <= 2 for e in oe) / cnt:.0%} | {sens / cnt:.0%} | {full6 / cnt:.0%} | "
            f"{wl / cnt:.1f} | {prec / cnt:.0%} |")
    out()

    # ---- PCOS ---------------------------------------------------------------
    pcos = os.path.join(folder, "PCOS_data_without_infertility(Full_new).csv")
    if os.path.exists(pcos):
        rows = [{k.strip(): (v or "").strip() for k, v in r.items() if k}
                for r in csv.DictReader(open(pcos, encoding="utf-8-sig"))]
        rows = [r for r in rows if r.get("Sl. No")]
        out("## PCOS data (cross-sectional, used for context only)")
        out()
        for p, name in (("1", "with PCOS"), ("0", "without PCOS")):
            sub = [r for r in rows if r["PCOS (Y/N)"] == p]
            irr = sum(r["Cycle(R/I)"] == "4" for r in sub)
            out(f"- {len(sub)} women {name}: {irr / len(sub):.0%} report irregular cycles.")
        bl = [int(r["Cycle length(days)"]) for r in rows if r["Cycle length(days)"].isdigit()]
        out(f"- The column named 'Cycle length(days)' holds bleeding days (median {st.median(bl):.0f}), "
            "not cycle length, so it can't be used to test predictions.")
        out()

    text = "\n".join(lines)
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "RESULTS.md"), "w",
              encoding="utf-8", newline="\n") as f:
        f.write(text + "\n")
    sys.stdout.reconfigure(encoding="utf-8")
    print(text)
    return 0 if full == shipped else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "DATA"))
