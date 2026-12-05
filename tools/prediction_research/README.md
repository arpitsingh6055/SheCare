# Prediction research

This folder holds the analysis behind SheCare's next-period, range and fertile-window rules.
`evaluate.py` backtests the rules on real cycle data and writes [RESULTS.md](RESULTS.md).
[docs/PREDICTION_METHOD.md](../../docs/PREDICTION_METHOD.md) explains the method in plain words.

## Run it

```powershell
python tools/prediction_research/evaluate.py DATA/
```

It needs only the Python standard library (3.9 or newer). It rewrites `RESULTS.md` and refits the
range constants. It exits with code 1 if the fitted constants no longer match the ones shipped in
`app/lib/cycle_engine.dart` (copied at the top of `evaluate.py`), so a data or code change can't
drift silently.

## Data

The raw files are **not** in this repository. Put them in a `DATA/` folder at the repository
root. `DATA/` is in `.gitignore`.

| File | Source | Used for |
|---|---|---|
| `FedCycleData071012 (2).csv` | Fehring, R. J. "Menstrual Cycle Data" (2012), Marquette University College of Nursing, [epublications.marquette.edu/data_nfp/7](https://epublications.marquette.edu/data_nfp/7). Licence CC BY-NC-ND 4.0. | Everything: 1,649 cycles from 159 women, with LH-monitor ovulation days. |
| `PCOS_data_without_infertility(Full_new).csv` | Kottarathil, P. "Polycystic ovary syndrome (PCOS)" dataset, Kaggle. | Context only: how common irregular cycles are with and without PCOS. It has no cycle dates. |

Other files in the folder were looked at and not used. A survey archive had no cycle-by-cycle
dates.

The Marquette licence is non-commercial and no-derivatives. The app ships only a few summary
numbers fitted from it (the 29-day default, the 29.3-day prior and the range constants), never the
data. Check the licence before any commercial release.

## What the data can't tell us

The women in the Marquette study were 21–43 and mostly had regular cycles. The rules have not
been tested on teenagers, perimenopause, PCOS or very irregular cycles, and the 20-day withholding
threshold could not be tuned. See section 10 of the method document.
