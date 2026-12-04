"""Benchmark alternative Judge models on real rated floors, players never split across train/test.

    python -m ml_spike.judge.benchmark.run_benchmark                       # config.json
    python -m ml_spike.judge.benchmark.run_benchmark --data "path/to/*.db" # override the data
    python -m ml_spike.judge.benchmark.run_benchmark --splits lopo --models mean lightgbm ridge

Every model is trained and scored on the SAME folds:
  * lopo         leave-one-player-out (one fold per player)
  * group_kfold  grouped k-fold by player, repeated with different shuffles
  * reserved     train on all non-reserved players, test on data.reserved_players
Metrics are computed on the pooled out-of-fold predictions of each split. Player-level bootstrap
gives 95 % intervals and a paired comparison with config.baseline_for_comparison.

Outputs (out_dir/<split>/): results.csv/.md/.tex, per_player.csv, predictions.csv, benchmark.png
and out_dir/summary.md + run.json.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import sys
import time
import warnings
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
import pandas as pd
from ml_spike.judge import common as C
from ml_spike.judge.benchmark import models as M
from ml_spike.judge.benchmark.data import BenchData, load_bench_data, load_config, repo_path

INK, INK_2, SURFACE, GRID = "#0b0b0b", "#52514e", "#fcfcfb", "#e4e3df"
BLUE, ORANGE, GREY = "#2a78d6", "#eb6834", "#9a9893"


# ---- folds ----------------------------------------------------------------------------------
def make_folds(data: BenchData, split: str, cfg: Dict) -> List[List[Tuple[np.ndarray, np.ndarray]]]:
    """List of repeats; each repeat is a list of (train_idx, test_idx). Players never on both sides."""
    all_idx = np.arange(len(data.y))
    if split == "reserved":
        if not data.reserved.any():
            return []
        return [[(np.flatnonzero(~data.reserved), np.flatnonzero(data.reserved))]]
    pool = all_idx
    if cfg["data"].get("exclude_reserved_from_cv", True) and data.reserved.any():
        pool = np.flatnonzero(~data.reserved)
    g = data.groups[pool]
    players = np.unique(g)
    if len(players) < 3:
        print(f"[{split}] only {len(players)} player(s) -> skipped (need >= 3)")
        return []
    if split == "lopo":
        return [[(pool[g != p], pool[g == p]) for p in players]]
    if split == "group_kfold":
        k = min(int(cfg.get("group_kfold_k", 5)), len(players))
        reps = []
        for r in range(int(cfg.get("group_kfold_repeats", 1))):
            seed = int(cfg.get("seed", 0)) + r
            reps.append([(pool[tr], pool[te]) for tr, te in C.grouped_kfold(g, k, seed)])
        return reps
    raise SystemExit(f"unknown split {split!r}")


# ---- metrics --------------------------------------------------------------------------------
def metrics(y: np.ndarray, pred: np.ndarray, rating: np.ndarray, groups: np.ndarray) -> Dict:
    ok = ~np.isnan(pred)
    y, pred, rating, groups = y[ok], pred[ok], rating[ok], groups[ok]
    if len(y) == 0:
        return {"n": 0}
    m = C.regression_metrics(y, pred)
    stars = 1 + 4 * pred
    err_stars = np.abs(stars - rating)
    per_player = pd.Series(np.abs(pred - y)).groupby(groups).mean()
    # ranking WITHIN each player (what the Judge is used for: comparing floors for one player);
    # pooled Spearman also rewards getting the between-player offset right
    sp_in = [C.spearman(pred[groups == g], y[groups == g]) for g in np.unique(groups)]
    sp_in = [v for v in sp_in if np.isfinite(v)]
    m.update(
        mae_stars=float(np.mean(err_stars)),
        spearman=C.spearman(pred, y),
        exact=float(np.mean(np.clip(np.rint(stars), 1, 5) == rating)),
        within_half=float(np.mean(err_stars <= 0.5)),
        within_1=float(np.mean(err_stars <= 1.0)),
        player_mae=float(per_player.mean()),  # each player weighted equally
        within_player_spearman=float(np.mean(sp_in)) if sp_in else float("nan"),
        coverage=float(ok.mean()) if len(ok) else 0.0,
    )
    return m


def bootstrap(y, preds: Dict[str, np.ndarray], groups, baseline: Optional[str], n: int, seed: int):
    """Player-level bootstrap: 95 % CI of MAE and Spearman, and paired MAE delta vs baseline."""
    rng = np.random.default_rng(seed)
    players = np.unique(groups)
    rows_of = {p: np.flatnonzero(groups == p) for p in players}
    draws = {k: {"mae": [], "spearman": [], "delta": []} for k in preds}
    for _ in range(n):
        idx = np.concatenate([rows_of[p] for p in rng.choice(players, len(players), replace=True)])
        base_mae = None
        if baseline in preds:
            bp = preds[baseline][idx]
            base_mae = np.nanmean(np.abs(bp - y[idx]))
        for k, p in preds.items():
            e = np.nanmean(np.abs(p[idx] - y[idx]))
            draws[k]["mae"].append(e)
            draws[k]["spearman"].append(C.spearman(p[idx], y[idx]))
            if base_mae is not None:
                draws[k]["delta"].append(e - base_mae)
    out = {}
    warnings.simplefilter("ignore", RuntimeWarning)
    for k, d in draws.items():
        mae = np.asarray(d["mae"])
        sp = np.asarray(d["spearman"], dtype=float)
        o = {
            "mae_lo": float(np.nanpercentile(mae, 2.5)),
            "mae_hi": float(np.nanpercentile(mae, 97.5)),
            "spearman_lo": float(np.nanpercentile(sp, 2.5)) if np.isfinite(sp).any() else np.nan,
            "spearman_hi": float(np.nanpercentile(sp, 97.5)) if np.isfinite(sp).any() else np.nan,
        }
        if d["delta"]:
            dl = np.asarray(d["delta"])
            o.update(
                delta_mae_vs_base=float(np.nanmean(dl)),
                delta_lo=float(np.nanpercentile(dl, 2.5)),
                delta_hi=float(np.nanpercentile(dl, 97.5)),
                p_better_than_base=float(np.nanmean(dl < 0)),
            )
        out[k] = o
    return out


# ---- running --------------------------------------------------------------------------------
def run_split(
    data: BenchData, split: str, names: List[str], cfg: Dict, out: Path
) -> Optional[pd.DataFrame]:
    reps = make_folds(data, split, cfg)
    if not reps:
        print(f"[{split}] no folds (nothing to do)")
        return None
    n = len(data.y)
    per_rep_preds: List[Dict[str, np.ndarray]] = []
    fit_seconds = {k: 0.0 for k in names}
    failures: Dict[str, int] = {k: 0 for k in names}
    available = [k for k in names if M.try_build(k, cfg) is not None]
    for r, folds in enumerate(reps):
        preds = {k: np.full(n, np.nan) for k in available}
        for f, (tr, te) in enumerate(folds):
            assert not set(data.groups[tr]) & set(data.groups[te]), "player leakage"
            df_tr, df_te = data.df.iloc[tr], data.df.iloc[te]
            for k in available:
                t0 = time.perf_counter()
                try:
                    with warnings.catch_warnings():
                        warnings.simplefilter("ignore")
                        model = M.build(k, cfg).fit(data.X[tr], data.y[tr], df_tr, data.groups[tr])
                        preds[k][te] = model.predict(data.X[te], df_te)
                except Exception as e:  # noqa: BLE001  one model failing must not stop the run
                    failures[k] += 1
                    print(f"[{split}] {k} failed on fold {f}: {type(e).__name__}: {e}")
                fit_seconds[k] += time.perf_counter() - t0
        per_rep_preds.append(preds)
        print(f"[{split}] repeat {r + 1}/{len(reps)}: {len(folds)} folds done")

    if not available:
        print(f"[{split}] no model could be built")
        return None
    test_mask = np.zeros(n, dtype=bool)
    for _, te in reps[0]:
        test_mask[te] = True
    rows = []
    for k in available:
        reps_m = [metrics(data.y[test_mask], p[k][test_mask], data.rating[test_mask],
                          data.groups[test_mask]) for p in per_rep_preds]  # fmt: skip
        keys = [m for m in reps_m[0] if m != "n"]
        row = {"model": k, "family": M.build(k, cfg).family, "n": reps_m[0]["n"]}
        for m in keys:
            vals = np.array([rm.get(m, np.nan) for rm in reps_m], dtype=float)
            row[m] = float(np.nanmean(vals))
            if len(reps_m) > 1:
                row[f"{m}_sd_repeats"] = float(np.nanstd(vals))
        row["fit_seconds"] = round(fit_seconds[k], 2)
        row["failed_folds"] = failures[k]
        rows.append(row)
    res = pd.DataFrame(rows)

    base = cfg.get("baseline_for_comparison")
    boot = bootstrap(
        data.y[test_mask],
        {k: per_rep_preds[0][k][test_mask] for k in available},
        data.groups[test_mask],
        base,
        int(cfg.get("bootstrap", 2000)),
        int(cfg.get("seed", 0)),
    )
    res = res.merge(pd.DataFrame.from_dict(boot, orient="index").rename_axis("model").reset_index(),
                    on="model", how="left")  # fmt: skip
    res = res.sort_values("mae").reset_index(drop=True)

    out.mkdir(parents=True, exist_ok=True)
    res.to_csv(out / "results.csv", index=False)
    (out / "results.md").write_text(markdown_table(res, split, data, base), encoding="utf-8")
    (out / "results.tex").write_text(latex_table(res, split), encoding="utf-8")
    pred_df = data.df.loc[test_mask, ["player", "session_id", "floor_num"]].copy()
    if "phase" in data.df:
        pred_df["phase"] = data.df.loc[test_mask, "phase"].to_numpy()
    pred_df["rating"] = data.rating[test_mask]
    pred_df["target"] = data.y[test_mask]
    for k in available:
        pred_df[k] = per_rep_preds[0][k][test_mask]
    pred_df.to_csv(out / "predictions.csv", index=False)
    per_player = pd.DataFrame(
        [
            {
                "player": p,
                "floors": len(g),
                **{k: float(np.mean(np.abs(g[k] - g["target"]))) for k in available},
            }  # fmt: skip
            for p, g in pred_df.groupby("player")
        ]
    )
    per_player.to_csv(out / "per_player_mae.csv", index=False)
    plot(res, split, out / "benchmark.png", base, data)
    print(f"[{split}] wrote {out}")
    return res


def _fmt(v, d=3):
    return "" if v is None or (isinstance(v, float) and np.isnan(v)) else f"{v:.{d}f}"


def markdown_table(res: pd.DataFrame, split: str, data: BenchData, base: Optional[str]) -> str:
    lines = [
        f"# Judge benchmark: {split}",
        "",
        f"{res['n'].iloc[0]} rated floors from {len(set(data.groups))} players "
        f"(players are never in train and test at once). Error columns: lower is better. "
        "MAE/RMSE on the 0-1 scale ((rating-1)/4); MAE* in stars. 95 % CI = player bootstrap.",
        "",
        f"| model | MAE | 95% CI | MAE* | RMSE | R2 | Spearman | 95% CI | in-player Spearman | exact | within 1 | player MAE | dMAE vs {base} | P(better) |",
        "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for _, r in res.iterrows():
        lines.append(
            f"| {r['model']} | {_fmt(r['mae'])} | {_fmt(r['mae_lo'])}-{_fmt(r['mae_hi'])} | "
            f"{_fmt(r['mae_stars'], 2)} | {_fmt(r['rmse'])} | {_fmt(r['r2'], 2)} | "
            f"{_fmt(r['spearman'], 2)} | {_fmt(r.get('spearman_lo'), 2)}-{_fmt(r.get('spearman_hi'), 2)} | "
            f"{_fmt(r['within_player_spearman'], 2)} | {_fmt(100 * r['exact'], 0)}% | {_fmt(100 * r['within_1'], 0)}% | {_fmt(r['player_mae'])} | "
            f"{_fmt(r.get('delta_mae_vs_base'))} | {_fmt(r.get('p_better_than_base'), 2)} |"
        )
    lines += [
        "",
        "within 0.5 star equals exact match after rounding, so only exact and within 1 are shown "
        "(within_half is in results.csv).",
    ]
    return "\n".join(lines) + "\n"


def latex_table(res: pd.DataFrame, split: str) -> str:
    body = "\n".join(
        f"{r['model'].replace('_', chr(92) + '_')} & {_fmt(r['mae'])} & {_fmt(r['rmse'])} & "
        f"{_fmt(r['r2'], 2)} & {_fmt(r['spearman'], 2)} & {_fmt(100 * r['exact'], 0)}\\% & "
        f"{_fmt(100 * r['within_1'], 0)}\\% \\\\"
        for _, r in res.iterrows()
    )
    return (
        "\\begin{tabular}{lrrrrrr}\n\\toprule\n"
        "Model & MAE & RMSE & $R^2$ & Spearman & Exact & $\\pm$1 \\\\\n\\midrule\n"
        f"{body}\n\\bottomrule\n\\end{{tabular}}\n% split: {split}\n"
    )


def plot(res: pd.DataFrame, split: str, path: Path, base: Optional[str], data: BenchData):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    r = res.iloc[::-1].reset_index(drop=True)  # best at the top
    ys = np.arange(len(r))
    colors = [ORANGE if m == base else GREY if f == "baseline" else BLUE
              for m, f in zip(r["model"], r["family"])]  # fmt: skip
    fig, axes = plt.subplots(
        1, 2, figsize=(11, 0.42 * len(r) + 1.8), sharey=True, facecolor=SURFACE
    )
    for ax, col, lo, hi, label in [
        (axes[0], "mae", "mae_lo", "mae_hi", "MAE on (rating-1)/4 (lower is better)"),
        (
            axes[1],
            "spearman",
            "spearman_lo",
            "spearman_hi",
            "Spearman vs rating (higher is better)",
        ),
    ]:
        ax.set_facecolor(SURFACE)
        v = r[col].to_numpy(float)
        err = np.vstack([v - r[lo].to_numpy(float), r[hi].to_numpy(float) - v])
        err = np.where(np.isfinite(err), np.abs(err), 0)
        ax.errorbar(v, ys, xerr=err, fmt="none", ecolor=GRID, elinewidth=3, capsize=0)
        ax.scatter(v, ys, c=colors, s=36, zorder=3)
        for y_, v_ in zip(ys, v):
            if np.isfinite(v_):
                ax.text(v_, y_ + 0.28, f"{v_:.3f}" if col == "mae" else f"{v_:.2f}",
                        ha="center", fontsize=7, color=INK_2)  # fmt: skip
        ax.set_xlabel(label, color=INK)
        ax.grid(axis="x", color=GRID, linewidth=0.6)
        ax.set_axisbelow(True)
        for s in ("top", "right"):
            ax.spines[s].set_visible(False)
        for s in ("left", "bottom"):
            ax.spines[s].set_color(INK_2)
        ax.tick_params(colors=INK_2, labelcolor=INK)
    axes[0].set_yticks(ys, r["model"])
    fig.suptitle(
        f"Judge benchmark, {split}: {int(r['n'].iloc[0])} rated floors, "
        f"{len(set(data.groups))} players (bars = 95% player bootstrap)",
        x=0.01, ha="left", color=INK, fontsize=10,
    )  # fmt: skip
    fig.tight_layout()
    fig.savefig(path, dpi=160, facecolor=SURFACE)
    plt.close(fig)


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Benchmark Judge models on real rated floors.")
    ap.add_argument("--config", default=None, help="default: ml_spike/judge/benchmark/config.json")
    ap.add_argument("--data", nargs="+", default=None, help="override data.sources (paths/globs)")
    ap.add_argument("--splits", nargs="+", default=None)
    ap.add_argument("--models", nargs="+", default=None)
    ap.add_argument("--out-dir", default=None)
    ap.add_argument("--bootstrap", type=int, default=None)
    args = ap.parse_args(argv)
    cfg = load_config(args.config, {"out_dir": args.out_dir, "bootstrap": args.bootstrap})
    names = args.models or cfg["models"]
    splits = args.splits or cfg["splits"]
    data = load_bench_data(cfg, args.data)
    print(f"[data] {data.counts}")
    print(f"[data] sources: {data.sources}")
    out = repo_path(cfg["out_dir"])
    results = {}
    for s in splits:
        res = run_split(data, s, names, cfg, out / s)
        if res is not None:
            results[s] = res
    summary = ["# Judge benchmark summary", ""]
    for s, res in results.items():
        summary.append((out / s / "results.md").read_text(encoding="utf-8"))
    (out / "summary.md").write_text("\n".join(summary), encoding="utf-8")
    run_meta = {
        "config": {k: v for k, v in cfg.items() if not k.startswith("_")},
        "config_path": cfg["_config_path"],
        "sources": data.sources,
        "counts": data.counts,
        "splits_run": list(results),
        "git_commit": C.git_commit(),
        "ran_at": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    (out / "run.json").write_text(json.dumps(run_meta, indent=2, default=str), encoding="utf-8")
    for s, res in results.items():
        print(f"\n== {s} ==")
        cols = [
            "model",
            "mae",
            "rmse",
            "r2",
            "spearman",
            "within_player_spearman",
            "exact",
            "within_1",
            "player_mae",
        ]
        print(res[cols].to_string(index=False, float_format=lambda v: f"{v:.3f}"))
    print(f"\nsummary: {out / 'summary.md'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
