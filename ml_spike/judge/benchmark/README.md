# Judge model benchmark

Compares alternative models for the FORGE Judge on **real rated floors**, with players never split
between training and testing. Same 18 Judge features (`common.FEATURES`) and same target as the Judge
with `--target rating`: `(rating - 1) / 4` on floors where the player gave a 1-5 rating.

## Run it (one command each, from the repo root)

| What | Command |
|---|---|
| Check the plumbing on synthetic data (no real data needed, ~1 min) | `python -m ml_spike.judge.benchmark --smoke` |
| Full benchmark + SHAP on your real telemetry | `python -m ml_spike.judge.benchmark` |
| Benchmark only | `python -m ml_spike.judge.benchmark.run_benchmark` |
| SHAP only | `python -m ml_spike.judge.benchmark.shap_step` |
| Unit test (fast subset) | `python -m pytest -q ml_spike/tests/test_judge_benchmark.py` |

Extra packages on top of `ml_spike/requirements.txt`: `pip install scikit-learn catboost`
(CatBoost is optional; if missing it is listed as skipped and everything else runs).

## The one line to edit

`config.json` -> `data.sources`: the telemetry DBs (game `forge_telemetry.db` or synced DBs, `v_corpus`
view) and/or exported CSVs. Globs work, relative paths start at the repo root, `"auto"` is the game's
own `user://` DB. Or skip editing and pass `--data "path/to/*.db"` on the command line.

Reserved subset (optional): put your reserved install IDs (or unique prefixes) in
`data.reserved_players`, or one per line in a file named by `data.reserved_file`. Then:
- the `reserved` split trains on everyone else and tests only on them (like your 89 % / 88.8 % run),
- LOPO and group k-fold leave the reserved players out completely (`exclude_reserved_from_cv`),
  so the reserved set stays untouched,
- the SHAP step trains on the non-reserved players and explains the reserved ones.

Other knobs: `exclude_phases: ["calibration"]` drops the fixed calibration floors;
`pretrained_judge_model` points at your current Judge file (see below); `models`, `splits`,
`group_kfold_k`, `group_kfold_repeats`, `bootstrap`, `out_dir`.

## Models

| name | what it is |
|---|---|
| `mean` | predict the training players' mean rating |
| `old_formula` / `old_formula_cal` | the old hand Judge `difficulty_score()/100`; `_cal` = linearly rescaled to the rating scale on the training players (the fair version) |
| `formula_v2_cal` | the SHAP-reweighted formula from 2026-11-28 (`difficulty_score_v2`), rescaled the same way |
| `judge_pretrained` / `_cal` | your current Judge file scored **without retraining** |
| `lightgbm` | current baseline: LightGBM with the shipped Judge's parameters (`train_judge.LGB_PARAMS`), retrained on ratings |
| `lightgbm_small` | LightGBM tuned for small data (7 leaves, min 5 rows per leaf, stronger L2) |
| `ridge`, `elastic_net` | linear regression with L2 / L1+L2 (penalty picked by inner CV, inner folds grouped by player) |
| `logistic` | multinomial logistic regression on the 1-5 rating, prediction = expected rating |
| `ordinal` | proportional-odds (cumulative logit) ordinal regression with L2, prediction = expected rating |
| `random_forest`, `extra_trees` | bagged trees (500 trees, min 3 rows per leaf) |
| `catboost` | CatBoost, depth 4, 500 iterations |
| `mlp` | one hidden layer of 16, strong L2, average of 5 seeds |
| `gaussian_process` | GP with RBF + noise kernel |

Missing previous-floor context (first floor of a session) stays NaN for LightGBM/CatBoost (as in the
Judge), is -1 for RF/ExtraTrees, and is median-imputed with missing indicators for the rest.

## Splits and metrics

All models are fitted and scored on the **same folds**:
- `lopo`: leave one player out (one fold per player), as in `ml/runs/tel1127_lopo`.
- `group_kfold`: k folds by player, repeated with different shuffles (metrics averaged over repeats).
- `reserved`: train on non-reserved players, test on the reserved subset.

Per model, on the pooled held-out predictions: MAE, RMSE and R2 on the 0-1 scale, MAE in stars,
Spearman vs rating (pooled) and **within-player Spearman** (ranking floors for the same player, which
is how the Judge is used), exact rating match (prediction rounded to 1-5), within 1 star,
per-player MAE (each player counts equally), 95 % intervals from a **player-level bootstrap**, and the
paired MAE difference vs `lightgbm` with the share of bootstrap draws where the model is better.
Within 0.5 star is the same thing as an exact match after rounding, so it is only in `results.csv`
(`within_half`).

## Outputs (`ml/runs/judge_benchmark/`, keep out of git: it holds player data)

- `<split>/results.md|csv|tex`: the table (LaTeX one is ready for the report), `benchmark.png`: MAE and
  Spearman with 95 % intervals, `predictions.csv`: every held-out prediction, `per_player_mae.csv`.
- `summary.md`: all splits together; `run.json`: config, data counts, sources, git commit.
- `shap/<model>/`: beeswarm and mean |SHAP| bar (same style as `explain.py`), `mean_abs_shap.csv`.
  `shap/agreement.md`: each tree model's feature ranking side by side and how much they agree.
  LightGBM models are also saved as `judge_model.txt/.json` in `explain.py`'s format, so the per-floor
  Design Insight Report works on them:
  `python -m ml_spike.judge.explain --model ml/runs/judge_benchmark/shap/lightgbm/judge_model.txt --meta ml/runs/judge_benchmark/shap/lightgbm/judge_model.json --db <db> --session <id>`

## Caveats (put these in the report next to any number)

1. **Few players.** With ~5 players, LOPO has ~5 folds and every number moves a lot with one player.
   Look at the bootstrap intervals and `P(better)`: overlapping intervals mean "no detectable
   difference", not "tie broken by the point estimate". Treat the result as a pilot.
2. **Dev-build ratings saw the score.** Most floors so far came from dev builds that showed the
   difficulty score before the rating prompt, which can pull ratings toward the formula and inflate
   `old_formula_cal`. Rerun with only playtest-build floors when there are enough of them.
3. **Small data favours simple models.** Expect mean / ridge / ordinal / calibrated formula to be hard
   to beat; a deep LightGBM with the shipped parameters (min 40 rows per leaf) barely splits on ~140
   rows. That is a property of the data size, not proof that boosting is wrong for FYP-2.
4. **Pretrained Judge leakage.** `judge_pretrained` is only a fair comparison if that Judge was not
   trained on these real players (e.g. a synthetic or `mlp1_synth` Judge). A `mixed` Judge has seen
   them, so drop it from `models` or label it as in-sample.
5. **Repeated floors per player** are not independent; that is why all splits and the bootstrap work
   at the player level.
6. Calibration floors are fixed and identical for everyone; check `exclude_phases: ["calibration"]`
   to see whether results hold on adaptive/static/BSP floors alone.
7. The smoke test runs on **synthetic** players with fake ratings; its numbers mean nothing.
