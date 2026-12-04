"""Sign-constrained version of the ridge Judge, and difficulty-score weights from its SHAP values.

The unconstrained ridge Judge gives some settings a physically wrong sign (more hazards or a larger
enemy count reads as EASIER), which PPO can exploit. Here ridge is refitted with those weights held
>= 0 (enemy-mix shares and previous-floor context stay free: they have no fixed direction). The
difficulty-score weights are the mean |linear SHAP| of the six score settings, renormalised to 1.

    python -m ml.judge_shap_constrained --run ml/runs/<run>   # writes <run>/2_judge/judge_ridge.json
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from scipy.optimize import lsq_linear

from ml_spike.judge import common as C
from ml_spike.judge import ridge_judge as R
from ml_spike.judge.benchmark.data import DEFAULT_CONFIG, load_bench_data, load_config

# settings where "more" cannot make a floor easier
NON_NEGATIVE = [
    "enemy_health", "enemy_damage", "enemy_speed", "enemy_aggro", "hazard_density",
    "resource_scarcity", "room_count", "enemy_count_scale",
]  # fmt: skip
SCORE_SETTINGS = NON_NEGATIVE[:6]


def fit_constrained(X, y):
    """Same preprocessing and alpha as the shipped ridge; only the solve has lower bounds."""
    meta = R.export_pipeline(R._fit_pipeline(X, y))
    m = R.RidgeJudge(meta)
    Z = m.standardise(X)
    zc = Z - Z.mean(axis=0)
    k = Z.shape[1]
    A = np.vstack([zc, np.sqrt(meta["alpha"]) * np.eye(k)])
    b = np.concatenate([y - y.mean(), np.zeros(k)])
    lo = np.array([0.0 if c in NON_NEGATIVE else -np.inf for c in meta["columns"]])
    w = lsq_linear(A, b, bounds=(lo, np.full(k, np.inf)), method="bvls").x
    icpt = float(y.mean() - Z.mean(axis=0) @ w)
    scale = np.asarray(meta["scaler_scale"])
    w_raw = w / scale
    meta.update(
        coef_standardised=[float(v) for v in w],
        intercept=icpt,
        raw_unit_weights={c: float(v) for c, v in zip(meta["columns"], w_raw)},
        raw_unit_intercept=float(icpt - np.sum(w * np.asarray(meta["scaler_mean"]) / scale)),
        constraint={"non_negative": NON_NEGATIVE},
    )
    return meta


def score_weights(mean_abs: dict, coef: dict) -> dict:
    raw = {s: (mean_abs[s] if coef[s] > 1e-9 else 0.0) for s in SCORE_SETTINGS}
    tot = sum(raw.values())
    return {s: float(v / tot) for s, v in raw.items()}


def build(data_sources, out_json: Path) -> dict:
    data = load_bench_data(load_config(str(DEFAULT_CONFIG)), data_sources)
    X, y, df, g = data.X, data.y, data.df, data.groups
    meta = fit_constrained(X, y)
    model = R.RidgeJudge(meta)
    # leave-one-player-out error of the constrained model (used as the exploit-check limit)
    pred = np.full(len(y), np.nan)
    for p in np.unique(g):
        pred[g == p] = R.RidgeJudge(fit_constrained(X[g != p], y[g != p])).predict(X[g == p])
    unc = R.lopo_check(X, y, df, g)
    lopo = {**C.regression_metrics(y, pred), "spearman": C.spearman(pred, y)}
    contrib = model.contributions(X)
    mac = contrib.abs().mean().sort_values(ascending=False).to_dict()
    proxy = C.proxy_difficulty(df)
    a, b = np.polyfit(proxy, y, 1)
    ma, mb = np.polyfit(df["measured_difficulty"].to_numpy(dtype=float), y, 1)
    coef = dict(zip(meta["columns"], meta["coef_standardised"]))
    meta.update(
        output="difficulty = (rating - 1) / 4; stars = 1 + 4 * difficulty",
        output_scale="rating", target_mode="rating",
        sources=[str(Path(s).name) for s in data.sources], counts=data.counts,
        feature_range=R.feature_range(X), feature_reference=C.feature_reference(df),
        feature_labels=dict(C.FEATURE_LABELS, **{R.FIRST_FLOOR: "first floor of the session"}),
        fallback_formula={"name": "old_formula_cal", "a": float(a), "b": float(b)},
        measured_to_rating={"a": float(ma), "b": float(mb), "n": int(len(y))},
        mean_abs_contribution=mac,
        test_metrics={"judge": lopo, "unconstrained_ridge": unc["ridge"],
                      "proxy_cal": unc["old_formula_cal"]},
        score_weights=score_weights(mac, coef),
    )  # fmt: skip
    meta["examples"] = R.parity_examples(model, X)
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(meta, indent=2, default=float), encoding="utf-8")
    return meta


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--data", nargs="+", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    m = build(a.data, Path(a.out))
    t = m["test_metrics"]
    print(f"LOPO MAE constrained {t['judge']['mae']:.4f} (Spearman {t['judge']['spearman']:.2f}), "
          f"unconstrained {t['unconstrained_ridge']['mae']:.4f}, old formula {t['proxy_cal']['mae']:.4f}")  # fmt: skip
    for c, w in zip(m["columns"], m["coef_standardised"]):
        if not c.startswith("missing_"):
            print(f"  {c:24s} w={w:+.4f}  mean|SHAP|={m['mean_abs_contribution'].get(c, 0):.4f}")
    print("score weights:", {k: round(v, 3) for k, v in m["score_weights"].items()})
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
