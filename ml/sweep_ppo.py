"""Small PPO hyper-parameter sweep on Pilot 2's simulator (FYP-1 report).

Only the PPO stage changes: every run uses Pilot 2's player model (MLP1), Judge, Judge->rating map
and sim config (ml/configs/pilot2.json + ml/runs/tel1127_pilot2/manifest.json), exactly as
``ml.pipeline ppo`` would. One-factor-at-a-time around the sim-v3 recipe (make_model defaults).
Nothing is shipped: outputs go to ml/runs/sweep1204/<config_id>/ only.

Per (config, seed) the job trains with ``ppo_train.train_one`` and then records
* validation reward / floor  (as ppo_train.run_stage: 100 episodes, seeds 50000+, explore off)
* exploit check            (ppo_train.exploit_check, old policy = the sim-v3 policy Pilot 2 was
                            checked against, godot_prototype/ai/policy_weights_v3.json, read only)
* compare-style scores     (as ml/compare.py: skill bands 0.1/0.2/0.45/0.7/0.9, seeds 10000+,
                            fit error, pace error, deaths/floor, in sim-v4 and in sim-v3)

Usage (repository root, the project's .venv):
  python -m ml.sweep_ppo run --ids B --steps 100000 --seeds 0            # timing run
  python -m ml.sweep_ppo run --ids all --steps 300000 --seeds 0 1 --jobs 2
  python -m ml.sweep_ppo ref                                              # Pilot 2's own models
  python -m ml.sweep_ppo summarize
"""

from __future__ import annotations

import argparse
import csv
import functools
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import numpy as np

from .config import REPO_ROOT, load_config

OUT = REPO_ROOT / "ml" / "runs" / "sweep1204"
PILOT2_CFG = "ml/configs/pilot2.json"
PILOT2_RUN = REPO_ROOT / "ml" / "runs" / "tel1127_pilot2"
OLD_POLICY = REPO_ROOT / "godot_prototype" / "ai" / "policy_weights_v3.json"
BASE_LR = 3e-4

# one factor at a time around the baseline (make_model: n_steps 512, batch 512, n_epochs 10,
# lr 3e-4 -> 3e-5 linear, gamma 0.9, gae_lambda 0.9, ent_coef 0, clip 0.2, [64, 64] tanh)
CONFIGS = {
    "B": {},
    "lr1e-4": {"lr_start": 1e-4},
    "lr1e-3": {"lr_start": 1e-3},
    "gamma0.99": {"gamma": 0.99},
    "gamma0.8": {"gamma": 0.8},
    "gae0.95": {"gae_lambda": 0.95},
    "ent0.01": {"ent_coef": 0.01},
    "nsteps256": {"n_steps": 256, "batch_size": 256},
    "nsteps1024": {"n_steps": 1024, "batch_size": 1024},
    "epochs5": {"n_epochs": 5},
    "epochs20": {"n_epochs": 20},
    "clip0.1": {"clip_range": 0.1},
    "clip0.3": {"clip_range": 0.3},
}
LABELS = {
    "B": "baseline", "lr1e-4": "lr 1e-4", "lr1e-3": "lr 1e-3", "gamma0.99": "gamma 0.99",
    "gamma0.8": "gamma 0.8", "gae0.95": "GAE lambda 0.95", "ent0.01": "entropy 0.01",
    "nsteps256": "n_steps 256", "nsteps1024": "n_steps 1024", "epochs5": "epochs 5",
    "epochs20": "epochs 20", "clip0.1": "clip 0.1", "clip0.3": "clip 0.3",
    "pilot2_ref": "Pilot 2 (1M steps)",
}  # fmt: skip


def _lin_lr(lr_start, f):
    """Same shape as make_model's schedule: lr_start -> lr_start / 10, linear in progress."""
    return lr_start * (0.1 + 0.9 * f)


def to_hyper(spec: dict) -> dict:
    h = {k: v for k, v in spec.items() if k != "lr_start"}
    if "lr_start" in spec:
        h["learning_rate"] = functools.partial(_lin_lr, float(spec["lr_start"]))
    return h


def pilot2_setup():
    """Pilot 2's config, with the rating map / overrides its sim stage fitted, and model paths."""
    from . import pipeline as PL

    cfg = load_config(PILOT2_CFG, [])
    man = PL.Manifest(PILOT2_RUN / "manifest.json")
    PL._sim_cfg_from_manifest(cfg, man)
    s = man.get("sim")
    return cfg, PL._abs(s["player_model"]), PL._abs(s["judge"])


# ------------------------------------------------------------------------------------------------
def evaluate(cfg, pm, jd, model_zip: Path, policy_json: Path, episodes_cmp: int) -> dict:
    from stable_baselines3 import PPO

    from . import compare as CMP
    from . import ppo_train as P
    from . import sim_v2 as S

    t0 = time.time()
    pc, cb = cfg["ppo"], cfg["baselines"]
    env = S.make_env_factory(pm, jd, {**cfg["sim"], "explore_outcome_p": 0.0})()
    model = PPO.load(str(model_zip), device="cpu")
    val = P.validation_reward(env, P.model_policy(model), int(pc["validation_episodes"]))
    policy = S.json_policy_fn(policy_json)
    old = S.json_policy_fn(OLD_POLICY)
    check = P.exploit_check(env, policy, env.judge.test_mae, pc, old)
    check.pop("new_sim", None)
    # compare.py-style scores (same seeds, profiles and metrics)
    cenv = S.DungeonDifficultyEnvV2(pm, jd, cfg["sim"])
    target = cenv.target_difficulty(0.5)
    bands, new_all, old_all = {}, [], []
    for prof in cb["profiles"]:
        seeds = [10_000 + i for i in range(episodes_cmp)]
        opts = {"skill": float(prof)}
        ne = [S.run_episode(cenv, policy, s, opts) for s in seeds]
        oe = [CMP.old_episode(policy, s, opts, target) for s in seeds]
        bands[str(prof)] = dict(new_sim=CMP._metrics(ne), old_sim=CMP._metrics(oe))
        new_all += ne
        old_all += oe
    return dict(
        validation_reward=val, exploit_check=check, compare_episodes=episodes_cmp,
        compare_new_sim=CMP._metrics(new_all), compare_old_sim=CMP._metrics(old_all),
        compare_bands=bands, eval_seconds=round(time.time() - t0, 1),
    )  # fmt: skip


def job(cfg_id: str, seed: int, steps: int, episodes_cmp: int, n_envs: int, suffix: str = ""):
    from stable_baselines3 import PPO

    from . import ppo_train as P
    from . import sim_v2 as S

    cfg, pm, jd = pilot2_setup()
    out = OUT / (cfg_id + suffix)
    out.mkdir(parents=True, exist_ok=True)
    spec = CONFIGS[cfg_id]
    (out / "config.json").write_text(json.dumps(dict(id=cfg_id, spec=spec), indent=2), "utf-8")
    t0 = time.time()
    factory = S.make_env_factory(pm, jd, cfg["sim"])
    path, progress = P.train_one(factory, seed, steps, n_envs, out, to_hyper(spec), None, "subproc")
    train_s = time.time() - t0
    pj = P.export_json(PPO.load(str(path), device="cpu"), out / f"policy_seed{seed}.json",
                       dict(sweep="sweep1204", config=cfg_id, seed=seed))  # fmt: skip
    res = evaluate(cfg, pm, jd, path, pj, episodes_cmp)
    res.update(id=cfg_id + suffix, seed=seed, total_timesteps=steps, n_envs=n_envs, spec=spec,
               train_seconds=round(train_s, 1), steps_per_s=round(steps / train_s, 1),
               model=str(path), progress=str(progress))  # fmt: skip
    (out / f"eval_seed{seed}.json").write_text(json.dumps(res, indent=2, default=float), "utf-8")
    ec = res["exploit_check"]
    print(f"[sweep] {cfg_id}{suffix} seed {seed}: train {train_s / 60:.1f} min ({steps / train_s:.0f} st/s), "
          f"val {res['validation_reward']:+.4f}, exploit {'PASS' if ec['passed'] else 'FAIL'}, "
          f"eval {res['eval_seconds'] / 60:.1f} min", flush=True)  # fmt: skip


def ref(episodes_cmp: int):
    """Pilot 2's own seed 0/1 models (1M steps), scored with exactly the same evaluation."""
    from stable_baselines3 import PPO

    from . import ppo_train as P

    cfg, pm, jd = pilot2_setup()
    out = OUT / "pilot2_ref"
    out.mkdir(parents=True, exist_ok=True)
    for seed in (0, 1):
        z = PILOT2_RUN / "4_ppo" / f"ppo_seed{seed}.zip"
        pj = P.export_json(PPO.load(str(z), device="cpu"), out / f"policy_seed{seed}.json",
                           dict(sweep="sweep1204", config="pilot2_ref", seed=seed))  # fmt: skip
        res = evaluate(cfg, pm, jd, z, pj, episodes_cmp)
        res.update(id="pilot2_ref", seed=seed, total_timesteps=1_000_000, model=str(z),
                   progress=str(PILOT2_RUN / "4_ppo" / f"seed{seed}" / "progress.csv"))  # fmt: skip
        (out / f"eval_seed{seed}.json").write_text(json.dumps(res, indent=2, default=float), "utf-8")
        print(f"[sweep] pilot2_ref seed {seed}: val {res['validation_reward']:+.4f}", flush=True)


def run(ids, seeds, steps, jobs, episodes_cmp, n_envs, suffix=""):
    """Launch (config, seed) jobs as separate processes, ``jobs`` at a time."""
    queue = [(i, s) for i in ids for s in seeds]
    running, t0 = [], time.time()
    logdir = OUT / "logs"
    logdir.mkdir(parents=True, exist_ok=True)
    # one BLAS thread per process: with ~9 processes per job, per-thread OpenBLAS buffers
    # otherwise exhaust the Windows commit limit when jobs run in parallel
    env = {**os.environ, "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1", "MKL_NUM_THREADS": "1"}
    while queue or running:
        while queue and len(running) < jobs:
            i, s = queue.pop(0)
            log = open(logdir / f"{i}{suffix}_seed{s}.log", "w", encoding="utf-8")
            cmd = [sys.executable, "-m", "ml.sweep_ppo", "job", "--id", i, "--seed", str(s),
                   "--steps", str(steps), "--episodes-cmp", str(episodes_cmp), "--n-envs", str(n_envs), "--suffix", suffix]  # fmt: skip
            running.append((i, s, subprocess.Popen(cmd, cwd=REPO_ROOT, env=env, stdout=log, stderr=subprocess.STDOUT), log))
            print(f"[sweep] start {i} seed {s} ({time.time() - t0:.0f}s)", flush=True)
        time.sleep(5)
        for r in list(running):
            if r[2].poll() is not None:
                r[3].close()
                running.remove(r)
                print(f"[sweep] done {r[0]} seed {r[1]} rc={r[2].returncode} ({(time.time() - t0) / 60:.1f} min)", flush=True)


# ------------------------------------------------------------------------------------------------
def _load():
    rows = {}
    for d in sorted(OUT.iterdir()):
        evs = sorted(d.glob("eval_seed*.json")) if d.is_dir() else []
        if evs:
            rows[d.name] = [json.loads(e.read_text(encoding="utf-8")) for e in evs]
    return rows


def summarize():
    rows = _load()
    order = [k for k in [*CONFIGS, "pilot2_ref"] if k in rows]
    order += sorted(k for k in rows if k not in order and not k.startswith("_"))
    metrics = {
        "val_reward": lambda e: e["validation_reward"],
        "judge_gap": lambda e: e["exploit_check"]["judge_gap"],
        "ood_rate": lambda e: e["exploit_check"]["ood_rate"],
        "saturation": lambda e: e["exploit_check"]["saturation"],
        "old_sim_pace": lambda e: e["exploit_check"]["old_sim_new_policy"]["pace_err"],
        "v4_fit_err": lambda e: e["compare_new_sim"]["fit_err"],
        "v4_pace_err": lambda e: e["compare_new_sim"]["pace_err"],
        "v4_deaths": lambda e: e["compare_new_sim"]["deaths"],
        "v3_pace_err": lambda e: e["compare_old_sim"]["pace_err"],
        **{f"v4_fit_skill{p}": (lambda e, p=p: e["compare_bands"][p]["new_sim"]["fit_err"])
           for p in ["0.1", "0.2", "0.45", "0.7", "0.9"]},
    }  # fmt: skip
    table = []
    for k in order:
        evs = rows[k]
        r = dict(config=k, label=LABELS.get(k, k), steps=evs[0]["total_timesteps"],
                 seeds=" ".join(str(e["seed"]) for e in evs),
                 passed=f"{sum(e['exploit_check']['passed'] for e in evs)}/{len(evs)}")  # fmt: skip
        for m, f in metrics.items():
            v = np.array([f(e) for e in evs], dtype=float)
            r[f"{m}_mean"], r[f"{m}_std"] = float(v.mean()), float(v.std(ddof=1)) if len(v) > 1 else 0.0
        r["failed_checks"] = ";".join(sorted({c for e in evs for c, ok in e["exploit_check"]["checks"].items() if not ok}))
        r["steps_per_s"] = float(np.mean([e.get("steps_per_s", np.nan) for e in evs]))
        table.append(r)
    with open(OUT / "summary.csv", "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(table[0]))
        w.writeheader()
        for r in table:
            w.writerow({k: (round(v, 4) if isinstance(v, float) else v) for k, v in r.items()})
    _write_table_md(table)
    _figures(rows, table)
    return table


def _write_table_md(table):
    """Markdown table (mean ± std over seeds) -> summary_table.md, pasted into summary.md."""

    def ms(r, m, nd=3):
        return f"{r[m + '_mean']:+.{nd}f} ± {r[m + '_std']:.{nd}f}" if m == "val_reward" else \
            f"{r[m + '_mean']:.{nd}f} ± {r[m + '_std']:.{nd}f}"

    base = next((r for r in table if r["config"] == "B"), None)
    lines = [
        "| config | val reward/floor | Δ vs B | exploit pass | judge gap | sat. | old-sim pace | "
        "v4 fit err | v4 pace err | v4 deaths/floor | v3 pace err |",
        "|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for r in table:
        d = f"{r['val_reward_mean'] - base['val_reward_mean']:+.3f}" if base else ""
        lines.append(
            f"| {r['label']} | {ms(r, 'val_reward')} | {d} | {r['passed']}"
            f"{' (' + r['failed_checks'] + ')' if r['failed_checks'] else ''} | {ms(r, 'judge_gap')} | "
            f"{ms(r, 'saturation')} | {ms(r, 'old_sim_pace')} | {ms(r, 'v4_fit_err')} | "
            f"{ms(r, 'v4_pace_err')} | {ms(r, 'v4_deaths')} | {ms(r, 'v3_pace_err')} |"
        )
    lines += ["", "Difficulty-fit error |D_real - D_target| in sim-v4 by skill band (mean over seeds):", "",
              "| config | skill 0.1 | 0.2 | 0.45 | 0.7 | 0.9 |", "|---|---|---|---|---|---|"]
    for r in table:
        lines.append(f"| {r['label']} | " + " | ".join(
            f"{r[f'v4_fit_skill{p}_mean']:.3f}" for p in ["0.1", "0.2", "0.45", "0.7", "0.9"]) + " |")
    (OUT / "summary_table.md").write_text("\n".join(lines) + "\n", "utf-8")


def _figures(rows, table):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import pandas as pd

    sweep = [r for r in table if r["config"] in CONFIGS]
    base = next((r for r in table if r["config"] == "B"), None)
    fig, ax = plt.subplots(figsize=(7.5, 3.8))
    x = np.arange(len(sweep))
    cols = ["#1f4e9e" if r["config"] == "B" else ("#9bb5de" if r["passed"].startswith(r["passed"].split("/")[1]) else "#d99a9a") for r in sweep]
    b0 = base["val_reward_mean"] if base else 0.0
    means = [r["val_reward_mean"] - b0 for r in sweep]
    ax.bar(x, means, color=cols, width=0.7, zorder=2)
    for i, r in enumerate(sweep):
        pts = [e["validation_reward"] - b0 for e in rows[r["config"]]]
        ax.scatter([i] * len(pts), pts, color="#222", s=14, zorder=3)
    ax.axhline(0, color="#1f4e9e", lw=1, zorder=1)
    ref = next((r for r in table if r["config"] == "pilot2_ref"), None)
    if ref:
        ax.axhline(ref["val_reward_mean"] - b0, color="#c9a227", ls=":", lw=1.2,
                   label=f"Pilot 2 (shipped, 1M steps): {ref['val_reward_mean'] - b0:+.3f}", zorder=1)
    ax.set_xticks(x, [r["label"] for r in sweep], rotation=40, ha="right", fontsize=8)
    ax.set_ylabel("Δ validation reward / floor vs baseline\n(higher = better)", fontsize=8)
    nfail = sum(not r["passed"].startswith(r["passed"].split("/")[1]) for r in sweep)
    note = "red = exploit check failed" if nfail else "all runs pass the exploit check"
    ax.set_title(f"PPO hyper-parameter sweep, one factor at a time ({sweep[0]['steps'] // 1000}k steps each)\n"
                 f"bar = mean, dots = 2 seeds; {note}", fontsize=9)  # fmt: skip
    ax.legend(fontsize=7, frameon=False, loc="lower right")
    ax.spines[["top", "right"]].set_visible(False)
    fig.tight_layout()
    fig.savefig(OUT / "fig_hparam_sweep.png", dpi=200)
    plt.close(fig)

    others = sorted([r for r in sweep if r["config"] != "B"], key=lambda r: -r["val_reward_mean"])[:3]
    fig, ax = plt.subplots(figsize=(7.5, 3.8))
    palette = ["#1f4e9e", "#d1495b", "#2e8b57", "#c9a227"]
    for c, r in zip(palette, ([base] if base else []) + others):
        curves = []
        for e in rows[r["config"]]:
            df = pd.read_csv(e["progress"])
            df = df.dropna(subset=["rollout/ep_rew_mean"])
            curves.append(df[["time/total_timesteps", "rollout/ep_rew_mean"]].to_numpy())
        n = min(len(cv) for cv in curves)
        xs = curves[0][:n, 0]
        ys = np.array([pd.Series(cv[:n, 1]).rolling(8, min_periods=1).mean().to_numpy() for cv in curves])
        ax.plot(xs, ys.mean(0), color=c, lw=1.5, label=r["label"])
        ax.fill_between(xs, ys.min(0), ys.max(0), color=c, alpha=0.15, lw=0)
    ax.set_xlabel("environment steps", fontsize=8)
    ax.set_ylabel("training episode reward (30 floors)", fontsize=8)
    ax.set_title("Training curves: baseline vs best 3 settings (line = seed mean, band = min-max; 8-update moving average)", fontsize=9)
    ax.legend(fontsize=7, frameon=False)
    ax.spines[["top", "right"]].set_visible(False)
    fig.tight_layout()
    fig.savefig(OUT / "fig_hparam_curves.png", dpi=200)
    plt.close(fig)


def main(argv=None):
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    a = sp.add_parser("run")
    a.add_argument("--ids", nargs="+", default=["all"])
    a.add_argument("--seeds", nargs="+", type=int, default=[0, 1])
    a.add_argument("--steps", type=int, default=300_000)
    a.add_argument("--jobs", type=int, default=1)
    a.add_argument("--episodes-cmp", type=int, default=60)
    a.add_argument("--n-envs", type=int, default=8)
    a.add_argument("--suffix", default="")
    j = sp.add_parser("job")
    j.add_argument("--id", required=True)
    j.add_argument("--seed", type=int, required=True)
    j.add_argument("--steps", type=int, required=True)
    j.add_argument("--episodes-cmp", type=int, default=60)
    j.add_argument("--n-envs", type=int, default=8)
    j.add_argument("--suffix", default="")
    r = sp.add_parser("ref")
    r.add_argument("--episodes-cmp", type=int, default=60)
    sp.add_parser("summarize")
    args = ap.parse_args(argv)
    if args.cmd == "run":
        ids = list(CONFIGS) if args.ids == ["all"] else args.ids
        run(ids, args.seeds, args.steps, args.jobs, args.episodes_cmp, args.n_envs, args.suffix)
    elif args.cmd == "job":
        job(args.id, args.seed, args.steps, args.episodes_cmp, args.n_envs, args.suffix)
    elif args.cmd == "ref":
        ref(args.episodes_cmp)
    else:
        summarize()


if __name__ == "__main__":
    main()
