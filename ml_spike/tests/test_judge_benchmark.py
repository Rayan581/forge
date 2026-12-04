"""Smoke test for the Judge benchmark (ml_spike/judge/benchmark) on SYNTHETIC data. Fast subset."""

import json

import numpy as np
import pandas as pd
import pytest
from ml_spike.judge import common as C
from ml_spike.judge.benchmark import make_smoke_data, run_benchmark, shap_step
from ml_spike.judge.benchmark.data import BENCH_DIR, load_bench_data, load_config

FAST_MODELS = ["mean", "old_formula_cal", "lightgbm_small", "ridge", "ordinal", "random_forest"]


@pytest.fixture(scope="module")
def smoke(tmp_path_factory):
    tmp = tmp_path_factory.mktemp("bench")
    csv = tmp / "smoke.csv"
    make_smoke_data.generate(n_players=6, seed=1).to_csv(csv, index=False)
    cfg = load_config(BENCH_DIR / "smoke_config.json")
    cfg["data"]["sources"] = [str(csv)]
    cfg["data"]["reserved_players"] = ["smoke_player_05"]
    cfg.update(
        models=FAST_MODELS,
        bootstrap=20,
        group_kfold_k=3,
        group_kfold_repeats=1,
        out_dir=str(tmp / "out"),
        shap_models=["lightgbm_small", "random_forest"],
    )
    path = tmp / "cfg.json"
    path.write_text(json.dumps({k: v for k, v in cfg.items() if not k.startswith("_")}))
    return path, tmp / "out"


def test_data_uses_judge_features_and_rating_target(smoke):
    cfg = load_config(smoke[0])
    d = load_bench_data(cfg)
    assert d.X.shape[1] == len(C.FEATURES) == 18
    assert np.allclose(d.y, (d.rating - 1) / 4)
    assert d.df["player"].nunique() == 6 and d.reserved.any()


def test_benchmark_runs_all_splits(smoke):
    path, out = smoke
    assert run_benchmark.main(["--config", str(path)]) == 0
    for split in ("lopo", "group_kfold", "reserved"):
        res = pd.read_csv(out / split / "results.csv")
        assert set(FAST_MODELS) == set(res["model"])
        assert res["mae"].notna().all() and (res["failed_folds"] == 0).all()
        assert (out / split / "benchmark.png").exists()
    lopo = pd.read_csv(out / "lopo" / "predictions.csv")
    assert "smoke_player_05" not in set(lopo["player"])  # reserved kept out of CV


def test_shap_step_is_additive_and_explain_compatible(smoke):
    path, out = smoke
    agg = shap_step.main(["--config", str(path)])
    assert agg == 0
    assert (out / "shap" / "agreement.md").exists()
    from ml_spike.judge import explain

    booster, meta = explain.load_judge(
        out / "shap" / "lightgbm_small" / "judge_model.txt",
        out / "shap" / "lightgbm_small" / "judge_model.json",
    )
    assert meta["target_mode"] == "rating" and booster.num_feature() == 18
