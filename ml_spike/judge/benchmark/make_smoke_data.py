"""SYNTHETIC smoke-test data for the Judge benchmark (no real players; checks the plumbing only).

Uses the sim-v3 corpus generator (make_synthetic_corpus.generate), groups every 3 simulated sessions
into one fake player (so player != session, as in real data), marks rows consented and adds a fake
1-5 rating = measured difficulty + a per-player bias + noise, rounded. Written as a v_corpus-style CSV.

    python -m ml_spike.judge.benchmark.make_smoke_data [--players 8] [--out ml/runs/judge_benchmark_smoke/smoke_corpus.csv]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import List, Optional

import numpy as np
from ml_spike.judge import common as C
from ml_spike.judge import make_synthetic_corpus
from ml_spike.judge.benchmark.data import repo_path

DEFAULT_OUT = "ml/runs/judge_benchmark_smoke/smoke_corpus.csv"


def generate(n_players: int = 8, sessions_per_player: int = 3, seed: int = 0):
    df = make_synthetic_corpus.generate(n_players=n_players * sessions_per_player, seed=seed)
    rng = np.random.default_rng(seed + 7)
    sessions = list(dict.fromkeys(df["session_id"]))
    player_of = {s: f"smoke_player_{i // sessions_per_player:02d}" for i, s in enumerate(sessions)}
    df["install_id"] = df["session_id"].map(player_of)
    df["consent"] = 1
    df["source"] = "smoke_synthetic"
    bias = {p: rng.normal(0, 0.08) for p in set(player_of.values())}
    measured = C.measured_difficulty(df)
    latent = measured + df["install_id"].map(bias).to_numpy() + rng.normal(0, 0.07, len(df))
    df["perceived_difficulty"] = np.clip(np.rint(1 + 4 * np.clip(latent, 0, 1)), 1, 5)
    df.loc[rng.random(len(df)) < 0.05, "perceived_difficulty"] = np.nan  # some skipped prompts
    return df


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--players", type=int, default=8)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--out", default=DEFAULT_OUT)
    a = ap.parse_args(argv)
    df = generate(a.players, seed=a.seed)
    out = repo_path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(out, index=False)
    print(f"wrote {out}: {len(df)} SYNTHETIC floors, {df['install_id'].nunique()} fake players")
    return 0


if __name__ == "__main__":
    sys.exit(main())
