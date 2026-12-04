"""The shipped Judge since 2026-11-29: ridge regression on the players' own 1-5 ratings.

Why ridge
---------
The Judge benchmark (ml/runs/judge_benchmark/summary.md, 150 rated floors from 6 players,
leave-one-player-out) put ordinal regression (MAE 0.111) and ridge (0.112) first, ahead of the
calibrated old formula (0.120) and the LightGBM settings of the previous Judge (0.150). Ridge and
ordinal are tied within noise; ridge is chosen because it is one weighted sum: easy to export to
the game, and its weights can be reported directly. Its exact SHAP values are weight x standardised
value, so the explanations need no extra library.

Honest caveat (also written into the exported meta): the margin over the calibrated old formula is
about 0.008 on the 0-1 scale (0.03 stars), the 95 % intervals overlap, and the data are 6 players.

The model
---------
Same preprocessing as the benchmark (ml_spike/judge/benchmark/models.py: Ridge):

    x -> median-impute (+ one "missing" indicator per feature that had gaps in training)
      -> standardise (mean / scale) -> ridge (alpha by RidgeCV) -> clip to [0, 1]

Output = predicted (rating - 1) / 4, so 0 = 1 star (very easy) and 1 = 5 stars (very hard).
The exported JSON holds every number needed to recompute this without scikit-learn (numpy here,
GDScript in godot_prototype/scripts/JudgeModel.gd). The old hand formula, linearly calibrated on the
same rated floors, is exported next to it as the fallback.

    python -m ml_spike.judge.ridge_judge                         # benchmark config data
    python -m ml_spike.judge.ridge_judge --data "path/*.db"      # other telemetry
Outputs: ml_spike/judge/judge_ridge.json (+ weights .md/.csv, contribution figure) and a copy for
the game at godot_prototype/ai/judge_ridge.json.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import shutil
from pathlib import Path
from typing import Dict, List, Optional

import numpy as np
import pandas as pd
from ml_spike.judge import common as C

MODEL_TYPE = "ridge_linear_v1"
DEFAULT_OUT = C.JUDGE_DIR / "judge_ridge.json"
GODOT_COPY = C.REPO_ROOT / "godot_prototype" / "ai" / "judge_ridge.json"
FIRST_FLOOR = "first_floor"  # display name of the grouped "previous floor missing" indicators
PREV_DEATHS_CAP = 3.5  # the Judge saw 0-3 deaths; a linear model would add ~+2 stars at 10 deaths
ALPHAS = np.logspace(-3, 3, 25)  # same grid as the benchmark


# ---- the exported model (numpy only) ----------------------------------------------------------
class RidgeJudge:
    """Loaded from the exported JSON. predict() / contributions() need numpy only."""

    def __init__(self, meta: Dict):
        if meta.get("model_type") != MODEL_TYPE:
            raise ValueError(f"not a ridge Judge export (model_type={meta.get('model_type')!r})")
        self.meta = meta
        self.features: List[str] = list(meta["features"])
        self.medians = np.asarray(meta["impute_median"], dtype=float)
        self.indicators: List[str] = list(meta["missing_indicators"])
        self.ind_idx = np.array([self.features.index(f) for f in self.indicators], dtype=int)
        self.columns: List[str] = list(meta["columns"])
        self.mean = np.asarray(meta["scaler_mean"], dtype=float)
        self.scale = np.asarray(meta["scaler_scale"], dtype=float)
        self.coef = np.asarray(meta["coef_standardised"], dtype=float)
        self.intercept = float(meta["intercept"])
        fb = meta.get("fallback_formula") or {}
        self.fb_a, self.fb_b = float(fb.get("a", 1.0)), float(fb.get("b", 0.0))

    @classmethod
    def load(cls, path: str | Path) -> "RidgeJudge":
        return cls(json.loads(Path(path).read_text(encoding="utf-8")))

    @staticmethod
    def is_export(path: str | Path) -> bool:
        p = Path(path)
        if p.suffix.lower() != ".json" or not p.exists():
            return False
        try:
            return json.loads(p.read_text(encoding="utf-8")).get("model_type") == MODEL_TYPE
        except (OSError, ValueError):
            return False

    def standardise(self, X) -> np.ndarray:
        X = np.atleast_2d(np.asarray(X, dtype=float))
        miss = np.isnan(X)
        filled = np.where(miss, self.medians[None, :], X)
        k = self.features.index("prev_deaths") if "prev_deaths" in self.features else -1
        if k >= 0:
            filled[:, k] = np.minimum(filled[:, k], PREV_DEATHS_CAP)
        ind = miss[:, self.ind_idx].astype(float)
        return (np.hstack([filled, ind]) - self.mean) / self.scale

    def predict_raw(self, X) -> np.ndarray:
        return self.standardise(X) @ self.coef + self.intercept

    def predict(self, X) -> np.ndarray:
        return np.clip(self.predict_raw(X), 0.0, 1.0)

    def contributions(self, X) -> pd.DataFrame:
        """Exact (linear) SHAP values per feature, in 0-1 difficulty units, against the mean
        training floor: prediction_raw = intercept + row sum. The missing-indicator columns are
        summed into one "first_floor" column."""
        Z = self.standardise(X)
        phi = Z * self.coef[None, :]
        n = len(self.features)
        out = pd.DataFrame(phi[:, :n], columns=self.features)
        out[FIRST_FLOOR] = phi[:, n:].sum(axis=1) if phi.shape[1] > n else 0.0
        return out

    def fallback(self, df: pd.DataFrame) -> np.ndarray:
        """Old hand formula, calibrated on the rated floors (used when no ridge export exists)."""
        return np.clip(self.fb_a * C.proxy_difficulty(df) + self.fb_b, 0.0, 1.0)


# ---- training ---------------------------------------------------------------------------------
def _fit_pipeline(X, y):
    from sklearn.impute import SimpleImputer
    from sklearn.linear_model import RidgeCV
    from sklearn.pipeline import make_pipeline
    from sklearn.preprocessing import StandardScaler

    pipe = make_pipeline(
        SimpleImputer(strategy="median", add_indicator=True, keep_empty_features=True),
        StandardScaler(),
        RidgeCV(alphas=ALPHAS),
    )
    return pipe.fit(X, y)


def export_pipeline(pipe) -> Dict:
    imp, sc, rg = pipe.steps[0][1], pipe.steps[1][1], pipe.steps[2][1]
    feats = list(C.FEATURES)
    ind = [feats[i] for i in (imp.indicator_.features_ if imp.indicator_ is not None else [])]
    cols = feats + [f"missing_{f}" for f in ind]
    scale = np.where(sc.scale_ == 0, 1.0, sc.scale_)
    coef = np.asarray(rg.coef_, dtype=float)
    # the same model in raw game units (for the report): y = b + sum w_j x_j + sum v_i missing_i
    w_raw = coef / scale
    b_raw = float(rg.intercept_ - np.sum(coef * sc.mean_ / scale))
    return {
        "model_type": MODEL_TYPE,
        "features": feats,
        "impute_median": [float(v) for v in imp.statistics_],
        "missing_indicators": ind,
        "columns": cols,
        "scaler_mean": [float(v) for v in sc.mean_],
        "scaler_scale": [float(v) for v in scale],
        "coef_standardised": [float(v) for v in coef],
        "intercept": float(rg.intercept_),
        "alpha": float(rg.alpha_),
        "raw_unit_weights": {c: float(w) for c, w in zip(cols, w_raw)},
        "raw_unit_intercept": b_raw,
    }


def feature_range(X: np.ndarray, q_lo=0.005, q_hi=0.995, margin=0.02) -> Dict:
    """Same rule as ml/judge_bridge.feature_range (training range for the OOD / anti-exploit check)."""
    out = {}
    for i, f in enumerate(C.FEATURES):
        col = X[:, i][~np.isnan(X[:, i])]
        if col.size == 0:
            out[f] = {"lo": None, "hi": None}
            continue
        lo, hi = float(np.quantile(col, q_lo)), float(np.quantile(col, q_hi))
        pad = margin * max(hi - lo, 1e-9)
        out[f] = {"lo": lo - pad, "hi": hi + pad}
    return out


def lopo_check(X, y, df, groups) -> Dict:
    """Leave-one-player-out MAE of ridge and of the calibrated old formula (same folds), so the
    exported file carries its own honest out-of-player error (used as the PPO exploit limit)."""
    pr, pf = np.full(len(y), np.nan), np.full(len(y), np.nan)
    proxy = C.proxy_difficulty(df)
    for p in np.unique(groups):
        tr, te = groups != p, groups == p
        pr[te] = np.clip(_fit_pipeline(X[tr], y[tr]).predict(X[te]), 0, 1)
        a, b = np.polyfit(proxy[tr], y[tr], 1)
        pf[te] = np.clip(a * proxy[te] + b, 0, 1)
    per_r = pd.Series(np.abs(pr - y)).groupby(groups).mean()
    per_f = pd.Series(np.abs(pf - y)).groupby(groups).mean()
    return {
        "split": "leave-one-player-out",
        "players": int(len(np.unique(groups))),
        "rows": int(len(y)),
        "ridge": {**C.regression_metrics(y, pr), "spearman": C.spearman(pr, y)},
        "old_formula_cal": {**C.regression_metrics(y, pf), "spearman": C.spearman(pf, y)},
        "players_where_ridge_better": int((per_r < per_f).sum()),
        "per_player_mae": {
            str(g): {"ridge": float(per_r[g]), "old_formula_cal": float(per_f[g])}
            for g in per_r.index
        },
    }


def train(cfg: Dict, sources: Optional[List[str]] = None) -> Dict:
    from ml_spike.judge.benchmark.data import load_bench_data

    data = load_bench_data(cfg, sources)
    X, y, df, groups = data.X, data.y, data.df, data.groups
    pipe = _fit_pipeline(X, y)
    meta = export_pipeline(pipe)
    model = RidgeJudge(meta)
    sk = np.clip(pipe.predict(X), 0, 1)
    if not np.allclose(model.predict(X), sk, atol=1e-9):
        raise RuntimeError("numpy re-implementation of the exported ridge does not match sklearn")
    # fallback: the old hand formula linearly calibrated on the same rated floors
    proxy = C.proxy_difficulty(df)
    a, b = np.polyfit(proxy, y, 1)
    # realised outcome -> rating scale (for the PPO exploit check: compare like with like)
    meas = df["measured_difficulty"].to_numpy(dtype=float)
    ma, mb = np.polyfit(meas, y, 1)
    contrib = model.contributions(X)
    mean_abs = contrib.abs().mean().sort_values(ascending=False)
    meta.update(
        output="difficulty = (rating - 1) / 4; stars = 1 + 4 * difficulty",
        output_scale="rating",
        target_mode="rating",
        trained_at=_dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        git_commit=C.git_commit(),
        sources=[str(Path(s).name) for s in data.sources],
        counts=data.counts,
        feature_range=feature_range(X),
        feature_reference=C.feature_reference(df),
        feature_labels=dict(C.FEATURE_LABELS, **{FIRST_FLOOR: "first floor of the session"}),
        fallback_formula={
            "name": "old_formula_cal",
            "definition": "clip(a * difficulty_score_v1 / 100 + b, 0, 1)",
            "a": float(a),
            "b": float(b),
        },  # fmt: skip
        measured_to_rating={
            "a": float(ma),
            "b": float(mb),
            "n": int(len(y)),
            "note": "rating01 ~ a * measured_difficulty + b on the rated floors (in-sample)",
        },  # fmt: skip
        in_sample={**C.regression_metrics(y, sk), "spearman": C.spearman(sk, y)},
        test_metrics=None,  # filled below
        mean_abs_contribution=mean_abs.to_dict(),
        explanation="contribution_j = coef_standardised_j * (x_j - mean_j) / scale_j (exact linear "
        "SHAP against the mean training floor); prediction = intercept + sum of contributions",
        caveat="Chosen from a 6-player benchmark. LOPO MAE ridge 0.112 vs calibrated old formula "
        "0.120 (0.03 stars), 95 % intervals overlap; the old formula ranks floors about as well "
        "(Spearman 0.79 vs 0.77). Retrain when more players are recorded.",
    )
    meta["examples"] = parity_examples(model, X)
    lopo = lopo_check(X, y, df, groups)
    meta["test_metrics"] = {"judge": lopo["ridge"], "proxy_cal": lopo["old_formula_cal"], **lopo}
    return {"meta": meta, "model": model, "data": data, "contrib": contrib}


def parity_examples(model: RidgeJudge, X: np.ndarray, n: int = 6) -> List[Dict]:
    """A few training rows with the expected output, for the GDScript parity test
    (godot_prototype/tests/test_judge_model.gd). Missing values are written as null."""
    first = np.flatnonzero(np.isnan(X[:, -1]))[:2]
    rest = np.flatnonzero(~np.isnan(X[:, -1]))
    idx = list(first) + list(
        rest[np.linspace(0, len(rest) - 1, max(n - len(first), 1)).astype(int)]
    )
    out = []
    for i in idx:
        x = X[i]
        c = model.contributions(x[None, :]).iloc[0]
        out.append({"x": [None if np.isnan(v) else float(v) for v in x],
                    "difficulty": float(model.predict(x[None, :])[0]),
                    "first_floor_contribution": float(c[FIRST_FLOOR]),
                    "top_feature": str(c.abs().idxmax())})  # fmt: skip
    return out


# ---- report files -----------------------------------------------------------------------------
def weights_table(meta: Dict) -> pd.DataFrame:
    rows = []
    labels = meta.get("feature_labels", {})
    mac = meta.get("mean_abs_contribution", {})
    for c, w_std, w_raw in zip(
        meta["columns"], meta["coef_standardised"], meta["raw_unit_weights"].values()
    ):
        base = c[len("missing_") :] if c.startswith("missing_") else c
        rows.append(dict(column=c, label=labels.get(base, base) + (" missing" if c != base else ""),
                         weight_standardised=w_std, weight_raw_units=w_raw,
                         stars_per_sd=4 * w_std, mean_abs_contribution=mac.get(c, np.nan)))  # fmt: skip
    t = pd.DataFrame(rows)
    return t.reindex(t["weight_standardised"].abs().sort_values(ascending=False).index)


def write_reports(res: Dict, out_json: Path) -> Dict[str, Path]:
    meta, contrib = res["meta"], res["contrib"]
    stem = out_json.with_suffix("")
    paths = {"weights_csv": Path(f"{stem}_weights.csv"), "weights_md": Path(f"{stem}_weights.md"),
             "figure": Path(f"{stem}_contributions.png")}  # fmt: skip
    t = weights_table(meta)
    t.to_csv(paths["weights_csv"], index=False)
    tm = meta["test_metrics"]
    lines = [
        "# Shipped Judge: ridge regression on player ratings",
        "",
        f"Trained {meta['trained_at']} on {meta['counts']['rows_rated']} rated floors from "
        f"{meta['counts']['players']} players ({', '.join(meta['sources'])}). alpha = {meta['alpha']:.3g}.",
        "",
        "Prediction (0-1, stars = 1 + 4 x value) = intercept + sum(weight x standardised feature), "
        f"intercept {meta['intercept']:.4f} (= mean rating {1 + 4 * meta['intercept']:.2f} stars).",
        "",
        f"Leave-one-player-out MAE: ridge {tm['ridge']['mae']:.3f} "
        f"({4 * tm['ridge']['mae']:.2f} stars), calibrated old formula {tm['old_formula_cal']['mae']:.3f} "
        f"({4 * tm['old_formula_cal']['mae']:.2f} stars); ridge better for "
        f"{tm['players_where_ridge_better']} of {tm['players']} players. Spearman ridge "
        f"{tm['ridge']['spearman']:.2f}, old formula {tm['old_formula_cal']['spearman']:.2f}.",
        "",
        f"Caveat: {meta['caveat']}",
        "",
        "| feature | weight (per SD) | stars per SD | weight (raw units) | mean abs contribution |",
        "|---|---|---|---|---|",
    ]
    for r in t.itertuples():
        lines.append(f"| {r.label} | {r.weight_standardised:+.4f} | {r.stars_per_sd:+.3f} | "
                     f"{r.weight_raw_units:+.5f} | {r.mean_abs_contribution:.4f} |")  # fmt: skip
    lines += ["", f"Fallback (no model file): {meta['fallback_formula']['definition']}, "
              f"a = {meta['fallback_formula']['a']:.4f}, b = {meta['fallback_formula']['b']:.4f}.", ""]  # fmt: skip
    paths["weights_md"].write_text("\n".join(lines), encoding="utf-8")
    try:
        import matplotlib

        matplotlib.use("Agg")
        import matplotlib.pyplot as plt

        mac = contrib.abs().mean().sort_values()
        labels = [meta["feature_labels"].get(k, k) for k in mac.index]
        fig, ax = plt.subplots(figsize=(7, 5.5), dpi=160)
        ax.barh(labels, 4 * mac.to_numpy(), color="#2a78d6")
        ax.set_xlabel("mean |contribution| (stars)")
        ax.set_title("Ridge Judge: mean absolute contribution per feature (= linear SHAP)")
        ax.grid(axis="x", color="#e4e3df")
        ax.set_axisbelow(True)
        fig.tight_layout()
        fig.savefig(paths["figure"])
        plt.close(fig)
    except ImportError:
        paths.pop("figure")
    return paths


def save(res: Dict, out_json: Path, godot_copy: Optional[Path] = GODOT_COPY) -> Dict[str, Path]:
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(res["meta"], indent=2, default=float), encoding="utf-8")
    paths = {"model": out_json, **write_reports(res, out_json)}
    if godot_copy is not None and godot_copy.parent.exists():
        shutil.copyfile(out_json, godot_copy)
        paths["godot"] = godot_copy
    return paths


def main(argv: Optional[List[str]] = None) -> int:
    from ml_spike.judge.benchmark.data import DEFAULT_CONFIG, load_config

    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--config", default=str(DEFAULT_CONFIG), help="benchmark config (data section)")
    ap.add_argument("--data", nargs="+", help="override data.sources")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--no-godot-copy", action="store_true")
    a = ap.parse_args(argv)
    cfg = load_config(a.config)
    res = train(cfg, a.data)
    paths = save(res, Path(a.out), None if a.no_godot_copy else GODOT_COPY)
    tm = res["meta"]["test_metrics"]
    print(
        f"[ridge_judge] {tm['rows']} rated floors, {tm['players']} players, alpha {res['meta']['alpha']:.3g}"
    )
    print(f"[ridge_judge] LOPO MAE ridge {tm['ridge']['mae']:.4f} vs old formula (calibrated) "
          f"{tm['old_formula_cal']['mae']:.4f}; ridge better for {tm['players_where_ridge_better']}/{tm['players']} players")  # fmt: skip
    for k, p in paths.items():
        print(f"  {k:12s} {p}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
