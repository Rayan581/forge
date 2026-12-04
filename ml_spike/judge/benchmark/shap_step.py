"""TreeSHAP for the tree models of the benchmark, using explain.py's SHAP code and chart style.

    python -m ml_spike.judge.benchmark.shap_step                 # config.json, shap_models
    python -m ml_spike.judge.benchmark.shap_step --models lightgbm catboost

For each tree model: fit on the training pool (all rated players, or all NON-reserved players when a
reserved subset is set), explain the rows it is evaluated on (the reserved players if set, else all
rows), and write out_dir/shap/<model>/{shap_beeswarm.png, shap_mean_abs_bar.png, mean_abs_shap.csv}.
Then out_dir/shap/agreement.{csv,md}: each model's mean |SHAP| ranking side by side plus the Spearman
rank agreement between models (do they agree on what makes a floor hard?).

LightGBM models are also saved as judge_model.txt + judge_model.json in explain.py's format, so the
per-floor Design Insight Report works on them unchanged:
    python -m ml_spike.judge.explain --model ml/runs/judge_benchmark/shap/lightgbm/judge_model.txt \
        --meta ml/runs/judge_benchmark/shap/lightgbm/judge_model.json --db <game.db> --session <id>
"""

from __future__ import annotations

import argparse
import json
import sys
import warnings
from pathlib import Path
from typing import Dict, List, Optional

import numpy as np
import pandas as pd
from ml_spike.judge import common as C
from ml_spike.judge import explain as E
from ml_spike.judge.benchmark import models as M
from ml_spike.judge.benchmark.data import load_bench_data, load_config, repo_path


def _names() -> List[str]:
    return [C.FEATURE_LABELS[f].replace("the ", "") for f in C.FEATURES]


def tree_shap(model: M.Base, X: np.ndarray):
    """(values n x 18, expected value) via explain.shap_values (TreeExplainer)."""
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        values, expected = E.shap_values(model.tree_model(), model.shap_input(X))
    values = np.asarray(values, dtype=float)
    if values.ndim == 3:  # some explainers return (n, features, outputs)
        values = values[..., 0]
    return values, expected


def figures(values, X, model_name: str, label: str, out: Path) -> np.ndarray:
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import shap
    from matplotlib.colors import LinearSegmentedColormap

    names = _names()
    out.mkdir(parents=True, exist_ok=True)
    cmap = LinearSegmentedColormap.from_list("forge_seq", [E.SEQ_LO, E.SEQ_HI])
    plt.figure(facecolor=E.SURFACE)
    shap.summary_plot(values, X, feature_names=names, show=False, cmap=cmap, max_display=18,
                      plot_size=(9, 7))  # fmt: skip
    fig = plt.gcf()
    fig.set_facecolor(E.SURFACE)
    E._style(plt.gca())
    plt.title(f"{model_name}: SHAP value per floor ({label})", color=E.INK, loc="left")
    plt.xlabel("SHAP value (effect on predicted difficulty, 0-1 scale)", color=E.INK)
    fig.tight_layout()
    fig.savefig(out / "shap_beeswarm.png", dpi=160, facecolor=E.SURFACE)
    plt.close(fig)

    mean_abs = np.abs(values).mean(axis=0)
    order = np.argsort(mean_abs)
    fig, ax = plt.subplots(figsize=(8, 6.5), facecolor=E.SURFACE)
    E._style(ax)
    ax.barh(np.arange(len(order)), mean_abs[order], height=0.6, color=E.BLUE)
    ax.set_yticks(np.arange(len(order)), [names[i] for i in order])
    for y, i in enumerate(order[-5:], start=len(order) - 5):
        ax.text(mean_abs[i], y, f" {mean_abs[i]:.3f}", va="center", color=E.INK_2, fontsize=8)
    ax.set_xlabel("mean |SHAP| (average effect on predicted difficulty)", color=E.INK)
    ax.set_title(f"{model_name}: global feature importance (TreeSHAP, {label})", color=E.INK,
                 loc="left")  # fmt: skip
    ax.grid(axis="x", color="#e4e3df", linewidth=0.6)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(out / "shap_mean_abs_bar.png", dpi=160, facecolor=E.SURFACE)
    plt.close(fig)
    return mean_abs


def save_explain_compatible(model: M.Base, df_train: pd.DataFrame, y_train, expected, out: Path,
                            sources: List[str]) -> None:  # fmt: skip
    """judge_model.txt + .json readable by explain.load_judge / insight_report."""
    model.tree_model().save_model(str(out / "judge_model.txt"))
    meta = {
        "model": f"LightGBM regressor ({model.name}) trained on REAL ratings (benchmark SHAP step)",
        "features": C.FEATURES,
        "context_features": C.CONTEXT_FEATURES,
        "target": C.TARGET_DEFINITION,
        "target_mode": "rating",
        "params": getattr(model, "params", {}),
        "num_boost_round": getattr(model, "rounds", None),
        "training_corpus": {
            "sources": [Path(s).name for s in sources],
            "train_rows": int(len(df_train)),
            "train_players": int(df_train["player"].nunique()),
            "synthetic": False,
        },
        "expected_value_mean_train": float(np.mean(y_train)),
        "shap_expected_value": float(expected),
        "feature_reference": C.feature_reference(df_train),
        "git_commit": C.git_commit(),
    }
    (out / "judge_model.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")


def run(cfg: Dict, names: List[str], sources: Optional[List[str]] = None) -> pd.DataFrame:
    data = load_bench_data(cfg, sources)
    out_root = repo_path(cfg["out_dir"]) / "shap"
    if data.reserved.any():
        tr, ev = np.flatnonzero(~data.reserved), np.flatnonzero(data.reserved)
        label = f"reserved players, n={len(ev)}"
    else:
        tr = ev = np.arange(len(data.y))
        label = f"all rated floors, in-sample, n={len(ev)}"
    table = {}
    for name in names:
        model = M.try_build(name, cfg)
        if model is None:
            continue
        if not model.is_tree or name.startswith("judge_pretrained_cal"):
            print(f"[shap] {name} is not a tree model -> skipped")
            continue
        model.fit(data.X[tr], data.y[tr], data.df.iloc[tr], data.groups[tr])
        X_ev = data.X[ev]
        values, expected = tree_shap(model, X_ev)
        out = out_root / name
        mean_abs = figures(values, model.shap_input(X_ev), name, label, out)
        pd.DataFrame({"feature": C.FEATURES, "mean_abs_shap": mean_abs}).sort_values(
            "mean_abs_shap", ascending=False
        ).to_csv(out / "mean_abs_shap.csv", index=False)
        # additivity check: expected + sum(SHAP) == model output (before clipping)
        raw = expected + values.sum(axis=1)
        gap = float(np.max(np.abs(np.clip(raw, 0, 1) - model.predict(X_ev, data.df.iloc[ev]))))
        print(f"[shap] {name}: expected {expected:.3f}, max additivity gap {gap:.2e} -> {out}")
        if isinstance(model, M.LightGBM):
            save_explain_compatible(
                model, data.df.iloc[tr], data.y[tr], expected, out, data.sources
            )
        table[name] = mean_abs
    if not table:
        print("[shap] no tree model ran")
        return pd.DataFrame()
    agg = pd.DataFrame(table, index=C.FEATURES)
    agg.to_csv(out_root / "agreement_mean_abs_shap.csv")
    ranks = agg.rank(ascending=False).astype(int)
    corr = agg.rank().corr(method="pearson")  # = Spearman on mean |SHAP|
    lines = [
        "# Judge benchmark: SHAP agreement between tree models",
        "",
        f"Explained rows: {label}. Cells are the feature's rank by mean |SHAP| (1 = most important).",
        "",
        "| feature | " + " | ".join(agg.columns) + " |",
        "|---|" + "---|" * len(agg.columns),
    ]
    order = agg.mean(axis=1).sort_values(ascending=False).index
    for f in order:
        lines.append(f"| {f} | " + " | ".join(str(ranks.loc[f, c]) for c in agg.columns) + " |")
    lines += ["", "Spearman agreement of the importance rankings:", "", "```",
              corr.round(2).to_string(), "```"]  # fmt: skip
    (out_root / "agreement.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"[shap] wrote {out_root / 'agreement.md'}")
    return agg


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="TreeSHAP for the Judge benchmark's tree models.")
    ap.add_argument("--config", default=None)
    ap.add_argument("--data", nargs="+", default=None)
    ap.add_argument("--models", nargs="+", default=None)
    ap.add_argument("--out-dir", default=None)
    args = ap.parse_args(argv)
    cfg = load_config(args.config, {"out_dir": args.out_dir})
    run(cfg, args.models or cfg.get("shap_models", []), args.data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
