"""Config + data loading for the Judge benchmark.

Rows = real floors that carry a 1-5 rating. Target = (rating - 1) / 4, exactly the Judge's
``--target rating`` definition (ml_spike/judge/common.py). Features = the same 18 Judge features
(C.FEATURES), built by C.prepare() on ALL floors of a session first, so a floor's previous-floor
context comes from its true predecessor even when that predecessor is filtered out later.
"""

from __future__ import annotations

import glob
import json
import os
import sqlite3
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional

import numpy as np
import pandas as pd
from ml_spike.judge import common as C

BENCH_DIR = Path(__file__).resolve().parent
DEFAULT_CONFIG = BENCH_DIR / "config.json"


# ---- config ---------------------------------------------------------------------------------
def load_config(path: Optional[str | Path] = None, overrides: Optional[Dict] = None) -> Dict:
    path = Path(path or DEFAULT_CONFIG)
    cfg = json.loads(path.read_text(encoding="utf-8"))
    cfg["_config_path"] = str(path)
    for k, v in (overrides or {}).items():
        if v is None:
            continue
        node = cfg
        keys = k.split(".")
        for kk in keys[:-1]:
            node = node.setdefault(kk, {})
        node[keys[-1]] = v
    return cfg


def repo_path(p: str | Path) -> Path:
    p = Path(os.path.expandvars(os.path.expanduser(str(p))))
    return p if p.is_absolute() else C.REPO_ROOT / p


def resolve_sources(sources: List[str]) -> List[Path]:
    out: List[Path] = []
    for s in sources:
        if s == "auto":
            from ml_spike.telemetry_data.telemetry_db import TelemetryDatabase

            found = TelemetryDatabase.locate_game_db()
            if found:
                out.append(Path(found))
            continue
        pattern = str(repo_path(s))
        hits = sorted(glob.glob(pattern)) if any(ch in pattern for ch in "*?[") else [pattern]
        out.extend(Path(h) for h in hits if Path(h).exists())
    # de-duplicate, keep order
    seen, uniq = set(), []
    for p in out:
        key = str(p.resolve())
        if key not in seen:
            seen.add(key)
            uniq.append(p)
    return uniq


# ---- reading --------------------------------------------------------------------------------
def _has_v_corpus(db: Path) -> bool:
    uri = db.resolve().as_uri() + "?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    try:
        row = conn.execute(
            "SELECT 1 FROM sqlite_master WHERE name='v_corpus' AND type IN ('view','table')"
        ).fetchone()
        return row is not None
    finally:
        conn.close()


def read_source(path: Path, consented_only: bool) -> pd.DataFrame:
    """One corpus file. A game DB without the v_corpus view is first synced (read-only on the
    source) into a temporary TelemetryDatabase, as train_judge.evaluate_real does."""
    if path.suffix.lower() in (".db", ".sqlite", ".sqlite3") and not _has_v_corpus(path):
        from ml_spike.telemetry_data.telemetry_db import TelemetryDatabase

        with tempfile.TemporaryDirectory() as tmp:
            db = TelemetryDatabase(os.path.join(tmp, "synced.db"))
            db.sync_from_game_db(str(path))
            df = C.read_corpus(db.db_path, consented_only)
    else:
        df = C.read_corpus(path, consented_only)
    df["source_file"] = path.name
    return df


@dataclass
class BenchData:
    df: pd.DataFrame  # rated, usable rows (C.prepare output + "rating", "player")
    X: np.ndarray
    y: np.ndarray  # (rating - 1) / 4
    rating: np.ndarray  # int 1-5
    groups: np.ndarray  # player id per row
    reserved: np.ndarray  # bool per row
    counts: Dict = field(default_factory=dict)
    sources: List[str] = field(default_factory=list)


def _reserved_ids(cfg_data: Dict) -> List[str]:
    ids = [str(x).strip() for x in cfg_data.get("reserved_players") or [] if str(x).strip()]
    f = cfg_data.get("reserved_file")
    if f:
        txt = repo_path(f).read_text(encoding="utf-8")
        ids += [ln.split("#")[0].strip() for ln in txt.splitlines() if ln.split("#")[0].strip()]
    return ids


def _match_reserved(players: pd.Series, ids: List[str]) -> np.ndarray:
    """install_id equal to, or starting with, any reserved id (so short prefixes work)."""
    if not ids:
        return np.zeros(len(players), dtype=bool)
    p = players.astype(str)
    hit = np.zeros(len(p), dtype=bool)
    for rid in ids:
        m = (p == rid) | p.str.startswith(rid)
        if not m.any():
            print(f"[data] WARNING reserved id {rid!r} matches no player")
        hit |= m.to_numpy()
    return hit


def load_bench_data(cfg: Dict, sources: Optional[List[str]] = None) -> BenchData:
    dc = cfg["data"]
    paths = resolve_sources(sources or dc["sources"])
    if not paths:
        raise SystemExit(
            f"No telemetry found for data.sources={sources or dc['sources']} "
            f"(relative paths are from {C.REPO_ROOT}). Edit data.sources in {cfg['_config_path']} "
            "or pass --data path/to/*.db"
        )
    frames = [read_source(p, dc.get("consented_only", True)) for p in paths]
    raw = pd.concat(frames, ignore_index=True)
    n_before = len(raw)
    raw = raw.drop_duplicates(["session_id", "floor_num"], keep="last").reset_index(drop=True)
    df, counts = C.prepare(raw, "rating")  # rated rows only; context built before filtering
    counts["duplicates_dropped"] = int(n_before - len(raw))
    phases = [p.lower() for p in dc.get("exclude_phases") or []]
    if phases and "phase" in df:
        keep = ~df["phase"].astype(str).str.lower().isin(phases)
        counts["excluded_phases"] = int((~keep).sum())
        df = df[keep].reset_index(drop=True)
    gcol = C.group_column(df)
    if gcol != "install_id":
        print("[data] WARNING install_id missing on some rows -> grouping by session_id")
    df["player"] = df[gcol].astype(str)
    df["rating"] = np.rint(df["difficulty"].to_numpy(dtype=float) * 4 + 1).astype(int)
    reserved = _match_reserved(df["player"], _reserved_ids(dc))
    counts.update(
        rows_rated=int(len(df)),
        players=int(df["player"].nunique()),
        reserved_rows=int(reserved.sum()),
        reserved_players=int(df.loc[reserved, "player"].nunique()),
        rating_counts={int(k): int(v) for k, v in df["rating"].value_counts().sort_index().items()},
    )
    return BenchData(
        df=df,
        X=C.feature_matrix(df),
        y=df["difficulty"].to_numpy(dtype=float),
        rating=df["rating"].to_numpy(dtype=int),
        groups=df["player"].to_numpy(),
        reserved=reserved,
        counts=counts,
        sources=[str(p) for p in paths],
    )
