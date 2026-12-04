"""Model zoo for the Judge benchmark. Every model maps the 18 Judge features to difficulty in [0, 1].

Interface (all models):
    m = build(name, cfg)
    m.fit(X_train, y_train, df_train, groups_train)   # y = (rating - 1) / 4
    pred = m.predict(X_test, df_test)                 # clipped to [0, 1]
    m.tree_model()                                    # object for shap.TreeExplainer, or None

Missing previous-floor context (first floor of a session) is NaN in X:
  * LightGBM / CatBoost  -> native missing-value handling (same as the shipped Judge)
  * RF / ExtraTrees      -> sentinel -1 (all 18 features are >= 0, so -1 is a clean "first floor" split)
  * linear / logistic / ordinal / MLP / GP -> median imputation + missing indicators + standardising

Optional dependencies (catboost, statsmodels not needed) are imported lazily; a missing package makes
that model "skipped" in the results instead of failing the run.
"""

from __future__ import annotations

from typing import Callable, Dict, Optional

import numpy as np
from ml_spike.judge import common as C

RATING_LEVELS = np.arange(1, 6)


def _clip(p):
    return np.clip(np.asarray(p, dtype=float), 0.0, 1.0)


def _to_rating(y):
    return np.rint(np.asarray(y, dtype=float) * 4 + 1).astype(int)


class SkipModel(Exception):
    """Raised by a factory when the model cannot run here (missing package / file)."""


class Base:
    name = "base"
    family = "other"
    is_tree = False

    def fit(self, X, y, df, groups):
        raise NotImplementedError

    def predict(self, X, df):
        raise NotImplementedError

    def tree_model(self):
        return None

    def shap_input(self, X):
        """Feature matrix exactly as the tree model sees it (for SHAP)."""
        return X


# ---- preprocessing for non-tree models ------------------------------------------------------
def _dense_pipeline(estimator):
    from sklearn.impute import SimpleImputer
    from sklearn.pipeline import make_pipeline
    from sklearn.preprocessing import StandardScaler

    return make_pipeline(
        SimpleImputer(strategy="median", add_indicator=True, keep_empty_features=True),
        StandardScaler(),
        estimator,
    )


def _inner_cv(groups, k=5):
    from sklearn.model_selection import GroupKFold

    n = len(set(np.asarray(groups).tolist()))
    return GroupKFold(n_splits=max(2, min(k, n)))


# ---- baselines ------------------------------------------------------------------------------
class Mean(Base):
    name, family = "mean", "baseline"

    def fit(self, X, y, df, groups):
        self.mu = float(np.mean(y))
        return self

    def predict(self, X, df):
        return np.full(len(X), self.mu)


class Formula(Base):
    """Hand formula difficulty_score()/100 (v1 = the old Judge; v2 = SHAP-reweighted, 2026-11-28).
    calibrated=True fits y = a * score + b on the training players (the score is not on the
    rating scale, so the raw version is mainly a sanity row)."""

    family = "baseline"

    def __init__(self, version="v1", calibrated=False):
        self.version, self.calibrated = version, calibrated
        self.name = ("old_formula" if version == "v1" else "formula_v2") + (
            "_cal" if calibrated else ""
        )
        if version == "v2":
            from ml_spike import train_ppo_difficulty as T

            if not hasattr(T, "difficulty_score_v2"):
                raise SkipModel("difficulty_score_v2 not in this checkout")
            self._fn = T.difficulty_score_v2

    def score(self, df):
        if self.version == "v1":
            return C.proxy_difficulty(df)
        cols = ["enemy_health", "enemy_damage", "enemy_speed", "enemy_aggro",
                "hazard_density", "resource_scarcity"]  # fmt: skip
        return np.array([self._fn(r) / 100.0 for r in df[cols].astype(float).to_dict("records")])

    def fit(self, X, y, df, groups):
        if self.calibrated:
            self.a, self.b = np.polyfit(self.score(df), y, 1)
        return self

    def predict(self, X, df):
        s = self.score(df)
        return _clip(self.a * s + self.b) if self.calibrated else _clip(s)


class PretrainedJudge(Base):
    """The current Judge file, scored without retraining (optionally linearly re-scaled to the
    rating scale on the training players)."""

    family, is_tree = "judge", True

    def __init__(self, model_path, calibrated=False):
        import lightgbm as lgb
        from ml_spike.judge.benchmark.data import repo_path

        p = repo_path(model_path)
        if not p.exists():
            raise SkipModel(f"pretrained Judge not found: {p}")
        self.booster = lgb.Booster(model_file=str(p))
        if list(self.booster.feature_name()) != list(C.FEATURES):
            raise SkipModel(f"{p.name} features differ from the 18 Judge features")
        self.calibrated = calibrated
        self.name = "judge_pretrained" + ("_cal" if calibrated else "")

    def _raw(self, X):
        return self.booster.predict(X, num_iteration=self.booster.best_iteration or None)

    def fit(self, X, y, df, groups):
        if self.calibrated:
            self.a, self.b = np.polyfit(self._raw(X), y, 1)
        return self

    def predict(self, X, df):
        r = self._raw(X)
        return _clip(self.a * r + self.b) if self.calibrated else _clip(r)

    def tree_model(self):
        return self.booster


# ---- gradient boosting ----------------------------------------------------------------------
class LightGBM(Base):
    family, is_tree = "boosting", True

    def __init__(self, name, params, rounds, seed):
        self.name, self.params, self.rounds = name, dict(params), int(rounds)
        self.params["seed"] = seed

    def fit(self, X, y, df, groups):
        import lightgbm as lgb

        ds = lgb.Dataset(X, label=y, feature_name=C.FEATURES, free_raw_data=False)
        self.booster = lgb.train(self.params, ds, num_boost_round=self.rounds)
        return self

    def predict(self, X, df):
        return _clip(self.booster.predict(X))

    def tree_model(self):
        return self.booster


class CatBoost(Base):
    name, family, is_tree = "catboost", "boosting", True

    def __init__(self, seed):
        try:
            import catboost  # noqa: F401
        except ImportError as e:
            raise SkipModel("pip install catboost") from e
        self.seed = seed

    def fit(self, X, y, df, groups):
        from catboost import CatBoostRegressor

        self.model = CatBoostRegressor(
            iterations=500, depth=4, learning_rate=0.05, l2_leaf_reg=5.0, loss_function="RMSE",
            random_seed=self.seed, verbose=False, allow_writing_files=False, thread_count=4,
        )  # fmt: skip
        self.model.fit(X, y)
        return self

    def predict(self, X, df):
        return _clip(self.model.predict(X))

    def tree_model(self):
        return self.model


# ---- bagged trees ---------------------------------------------------------------------------
class Forest(Base):
    family, is_tree = "bagging", True
    SENTINEL = -1.0

    def __init__(self, kind, seed):
        self.kind, self.seed = kind, seed
        self.name = "random_forest" if kind == "rf" else "extra_trees"

    def shap_input(self, X):
        return np.where(np.isnan(X), self.SENTINEL, X)

    def fit(self, X, y, df, groups):
        from sklearn.ensemble import ExtraTreesRegressor, RandomForestRegressor

        cls = RandomForestRegressor if self.kind == "rf" else ExtraTreesRegressor
        self.model = cls(
            n_estimators=500, min_samples_leaf=3, max_features=0.5, random_state=self.seed,
            n_jobs=4,
        )  # fmt: skip
        self.model.fit(self.shap_input(X), y)
        return self

    def predict(self, X, df):
        return _clip(self.model.predict(self.shap_input(X)))

    def tree_model(self):
        return self.model


# ---- linear ---------------------------------------------------------------------------------
class Ridge(Base):
    name, family = "ridge", "linear"

    def fit(self, X, y, df, groups):
        from sklearn.linear_model import RidgeCV

        self.model = _dense_pipeline(RidgeCV(alphas=np.logspace(-3, 3, 25)))
        self.model.fit(X, y)
        return self

    def predict(self, X, df):
        return _clip(self.model.predict(X))


class ElasticNet(Base):
    name, family = "elastic_net", "linear"

    def __init__(self, seed):
        self.seed = seed

    def fit(self, X, y, df, groups):
        from sklearn.linear_model import ElasticNetCV

        cv = list(_inner_cv(groups).split(X, y, groups))  # inner folds by player too
        self.model = _dense_pipeline(
            ElasticNetCV(
                l1_ratio=[0.1, 0.5, 0.9, 1.0],
                alphas=np.logspace(-4, 0, 40),
                cv=cv,
                max_iter=20000,
                random_state=self.seed,
            )  # fmt: skip
        )
        self.model.fit(X, y)
        return self

    def predict(self, X, df):
        return _clip(self.model.predict(X))


# ---- classification on the 1-5 rating ------------------------------------------------------
class Logistic(Base):
    """Multinomial logistic regression on the rating; prediction = expected rating -> 0-1."""

    name, family = "logistic", "classification"

    def fit(self, X, y, df, groups):
        from sklearn.linear_model import LogisticRegression

        r = _to_rating(y)
        self.const = None
        if len(np.unique(r)) < 2:
            self.const = float(np.mean(y))
            return self
        self.model = _dense_pipeline(LogisticRegression(C=0.5, max_iter=5000))
        self.model.fit(X, r)
        return self

    def predict(self, X, df):
        if self.const is not None:
            return np.full(len(X), self.const)
        proba = self.model.predict_proba(X)
        exp_rating = proba @ self.model.classes_.astype(float)
        return _clip((exp_rating - 1) / 4)


class Ordinal(Base):
    """Cumulative-logit (proportional odds) ordinal regression with an L2 penalty, written out
    with scipy so it has no extra dependency. P(r <= k) = sigmoid(theta_k - x.w).
    Prediction = expected rating -> (E - 1) / 4."""

    name, family = "ordinal", "classification"

    def __init__(self, l2=1.0):
        self.l2 = l2

    def fit(self, X, y, df, groups):
        from scipy.optimize import minimize
        from sklearn.impute import SimpleImputer
        from sklearn.pipeline import make_pipeline
        from sklearn.preprocessing import StandardScaler

        self.prep = make_pipeline(
            SimpleImputer(strategy="median", add_indicator=True, keep_empty_features=True),
            StandardScaler(),
        )
        Z = self.prep.fit_transform(X)
        r = _to_rating(y)
        self.levels = np.unique(r)
        self.const = None
        if len(self.levels) < 2:
            self.const = float(np.mean(y))
            return self
        idx = np.searchsorted(self.levels, r)  # 0..K-1
        K, d = len(self.levels), Z.shape[1]
        cum = np.cumsum(np.bincount(idx, minlength=K))[:-1] / len(idx)
        theta0 = np.log(np.clip(cum, 1e-3, 1 - 1e-3) / (1 - np.clip(cum, 1e-3, 1 - 1e-3)))
        d0 = np.r_[theta0[0], np.log(np.maximum(np.diff(theta0), 1e-2))]

        def unpack(p):
            w, dd = p[:d], p[d:]
            theta = np.cumsum(np.r_[dd[0], np.exp(dd[1:])])
            return w, theta

        def nll(p):
            w, theta = unpack(p)
            eta = Z @ w
            cdf = 1 / (1 + np.exp(-(theta[None, :] - eta[:, None])))  # n x (K-1)
            cdf = np.hstack([np.zeros((len(Z), 1)), cdf, np.ones((len(Z), 1))])
            pk = cdf[np.arange(len(Z)), idx + 1] - cdf[np.arange(len(Z)), idx]
            return -np.sum(np.log(np.clip(pk, 1e-12, None))) + self.l2 * np.sum(w**2)

        res = minimize(nll, np.r_[np.zeros(d), d0], method="L-BFGS-B")
        self.w, self.theta = unpack(res.x)
        return self

    def proba(self, X):
        Z = self.prep.transform(X)
        eta = Z @ self.w
        cdf = 1 / (1 + np.exp(-(self.theta[None, :] - eta[:, None])))
        cdf = np.hstack([np.zeros((len(Z), 1)), cdf, np.ones((len(Z), 1))])
        return np.diff(cdf, axis=1)

    def predict(self, X, df):
        if self.const is not None:
            return np.full(len(X), self.const)
        exp_rating = self.proba(X) @ self.levels.astype(float)
        return _clip((exp_rating - 1) / 4)


# ---- small nonlinear smoothers --------------------------------------------------------------
class MLP(Base):
    """Small MLP (one hidden layer of 16, strong L2, LBFGS); average of 5 seeds to tame variance."""

    name, family = "mlp", "neural"

    def __init__(self, seed):
        self.seed = seed

    def fit(self, X, y, df, groups):
        from sklearn.neural_network import MLPRegressor

        self.models = []
        for s in range(5):
            m = _dense_pipeline(
                MLPRegressor(
                    hidden_layer_sizes=(16,),
                    alpha=1.0,
                    solver="lbfgs",
                    max_iter=3000,
                    random_state=self.seed + s,
                )  # fmt: skip
            )
            self.models.append(m.fit(X, y))
        return self

    def predict(self, X, df):
        return _clip(np.mean([m.predict(X) for m in self.models], axis=0))


class GaussianProcess(Base):
    name, family = "gaussian_process", "kernel"

    def __init__(self, seed):
        self.seed = seed

    def fit(self, X, y, df, groups):
        from sklearn.gaussian_process import GaussianProcessRegressor
        from sklearn.gaussian_process.kernels import RBF, ConstantKernel, WhiteKernel

        kernel = ConstantKernel(0.05, (1e-4, 1.0)) * RBF(3.0, (0.1, 100.0)) + WhiteKernel(
            0.02, (1e-4, 0.5)
        )
        self.model = _dense_pipeline(
            GaussianProcessRegressor(
                kernel=kernel, normalize_y=True, n_restarts_optimizer=2, random_state=self.seed
            )  # fmt: skip
        )
        self.model.fit(X, y)
        return self

    def predict(self, X, df):
        return _clip(self.model.predict(X))


# ---- registry -------------------------------------------------------------------------------
def _lgb_judge_params():
    from ml_spike.judge.train_judge import LGB_PARAMS

    return dict(LGB_PARAMS)


LGB_SMALL = {
    "objective": "regression", "metric": "l1", "learning_rate": 0.05, "num_leaves": 7,
    "min_data_in_leaf": 5, "feature_fraction": 0.8, "bagging_fraction": 0.8, "bagging_freq": 1,
    "lambda_l2": 5.0, "verbose": -1, "deterministic": True, "force_row_wise": True,
    "num_threads": 4,
}  # fmt: skip


def registry(cfg: Dict) -> Dict[str, Callable[[], Base]]:
    seed = int(cfg.get("seed", 0))
    rounds = int(cfg.get("lightgbm_rounds", 300))
    pj = cfg.get("pretrained_judge_model", str(C.DEFAULT_MODEL))
    return {
        "mean": Mean,
        "old_formula": lambda: Formula("v1", False),
        "old_formula_cal": lambda: Formula("v1", True),
        "formula_v2": lambda: Formula("v2", False),
        "formula_v2_cal": lambda: Formula("v2", True),
        "judge_pretrained": lambda: PretrainedJudge(pj, False),
        "judge_pretrained_cal": lambda: PretrainedJudge(pj, True),
        # same hyper-parameters as the shipped Judge (train_judge.LGB_PARAMS), retrained on ratings
        "lightgbm": lambda: LightGBM("lightgbm", _lgb_judge_params(), rounds, seed),
        # small-data variant: fewer leaves, smaller leaf minimum, more L2
        "lightgbm_small": lambda: LightGBM("lightgbm_small", LGB_SMALL, 200, seed),
        "ridge": Ridge,
        "elastic_net": lambda: ElasticNet(seed),
        "logistic": Logistic,
        "ordinal": Ordinal,
        "random_forest": lambda: Forest("rf", seed),
        "extra_trees": lambda: Forest("et", seed),
        "catboost": lambda: CatBoost(seed),
        "mlp": lambda: MLP(seed),
        "gaussian_process": lambda: GaussianProcess(seed),
    }


def build(name: str, cfg: Dict) -> Base:
    reg = registry(cfg)
    if name not in reg:
        raise SystemExit(f"unknown model {name!r}; known: {', '.join(reg)}")
    return reg[name]()


def try_build(name: str, cfg: Dict) -> Optional[Base]:
    try:
        return build(name, cfg)
    except SkipModel as e:
        print(f"[models] skipping {name}: {e}")
        return None
