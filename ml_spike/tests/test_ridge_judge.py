"""The shipped ridge Judge (ml_spike/judge/ridge_judge.py) on SYNTHETIC smoke data, plus a check of
the exported file the game loads (godot_prototype/ai/judge_ridge.json)."""

import json

import numpy as np
import pytest
from ml_spike.judge import common as C
from ml_spike.judge import ridge_judge as RJ
from ml_spike.judge.benchmark import make_smoke_data
from ml_spike.judge.benchmark.data import BENCH_DIR, load_config


@pytest.fixture(scope="module")
def trained(tmp_path_factory):
    tmp = tmp_path_factory.mktemp("ridge")
    csv = tmp / "smoke.csv"
    make_smoke_data.generate(n_players=6, seed=1).to_csv(csv, index=False)
    cfg = load_config(BENCH_DIR / "smoke_config.json")
    cfg["data"]["sources"] = [str(csv)]
    cfg["data"]["reserved_players"] = []
    res = RJ.train(cfg)
    paths = RJ.save(res, tmp / "judge_ridge.json", godot_copy=None)
    return res, paths


def test_export_matches_sklearn_and_is_additive(trained):
    res, paths = trained
    X = res["data"].X
    pipe = RJ._fit_pipeline(X, res["data"].y)
    loaded = RJ.RidgeJudge.load(paths["model"])  # numpy-only re-implementation from the JSON
    assert np.allclose(loaded.predict(X), np.clip(pipe.predict(X), 0, 1), atol=1e-9)
    phi = loaded.contributions(X)
    assert np.allclose(loaded.intercept + phi.sum(axis=1), loaded.predict_raw(X), atol=1e-9)
    assert C.FEATURES == loaded.features and RJ.FIRST_FLOOR in phi.columns


def test_meta_has_fallback_lopo_and_examples(trained):
    res, paths = trained
    meta = json.loads(paths["model"].read_text())
    assert meta["output_scale"] == "rating" and meta["model_type"] == RJ.MODEL_TYPE
    tm = meta["test_metrics"]
    assert tm["split"] == "leave-one-player-out" and tm["players"] == 6
    assert 0 < tm["judge"]["mae"] < 1 and "old_formula_cal" in tm
    fb = meta["fallback_formula"]
    df = res["data"].df
    assert np.allclose(RJ.RidgeJudge(meta).fallback(df),
                       np.clip(fb["a"] * C.proxy_difficulty(df) + fb["b"], 0, 1))  # fmt: skip
    assert len(meta["examples"]) >= 3 and any(v is None for v in meta["examples"][0]["x"])
    assert paths["weights_md"].exists()


def test_judge_bridge_loads_ridge_and_maps_measured(trained):
    from ml.judge_bridge import JudgeScorer

    res, paths = trained
    js = JudgeScorer(paths["model"])
    assert js.kind == "ridge" and js.output_scale == "rating"
    X = res["data"].X
    assert np.allclose(js.predict(X), res["model"].predict(X))
    m = js.meta["measured_to_rating"]
    assert js.realised_on_judge_scale(0.3) == pytest.approx(np.clip(m["a"] * 0.3 + m["b"], 0, 1))
    assert np.isfinite(js.test_mae)


def test_shipped_game_file_is_valid():
    p = C.REPO_ROOT / "godot_prototype" / "ai" / "judge_ridge.json"
    if not p.exists():
        pytest.skip("no shipped judge_ridge.json")
    text = p.read_text()
    assert "NaN" not in text and "Infinity" not in text  # Godot's JSON parser rejects them
    model = RJ.RidgeJudge(json.loads(text))
    for ex in model.meta["examples"]:
        x = np.array([np.nan if v is None else v for v in ex["x"]], dtype=float)
        assert model.predict(x[None, :])[0] == pytest.approx(ex["difficulty"], abs=1e-9)


def test_previous_deaths_are_capped(trained):
    """Linear model: 10 deaths would add ~+2 stars; the input is capped at the trained range."""
    from ml_spike.judge import common as C
    from ml_spike.judge.ridge_judge import PREV_DEATHS_CAP

    res, _ = trained
    model = res["model"]
    x = np.array(res["data"].X[-1], dtype=float)
    k = C.FEATURES.index("prev_deaths")
    x[k] = PREV_DEATHS_CAP
    capped = float(model.predict(x[None, :])[0])
    x[k] = 10.0
    assert float(model.predict(x[None, :])[0]) == capped
