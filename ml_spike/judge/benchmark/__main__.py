"""One command for the whole benchmark: data check -> benchmark (all splits) -> SHAP.

    python -m ml_spike.judge.benchmark            # real data, config.json
    python -m ml_spike.judge.benchmark --smoke    # synthetic smoke test, smoke_config.json
    python -m ml_spike.judge.benchmark --data "D:/telemetry/*.db" --no-shap
"""

from __future__ import annotations

import argparse
import sys
from typing import List, Optional

from ml_spike.judge.benchmark import make_smoke_data, run_benchmark, shap_step
from ml_spike.judge.benchmark.data import BENCH_DIR, load_config


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="FORGE Judge benchmark (all steps).")
    ap.add_argument("--smoke", action="store_true", help="synthetic smoke test (no real data)")
    ap.add_argument("--config", default=None)
    ap.add_argument("--data", nargs="+", default=None)
    ap.add_argument("--no-shap", action="store_true")
    a = ap.parse_args(argv)
    config = a.config or str(BENCH_DIR / ("smoke_config.json" if a.smoke else "config.json"))
    if a.smoke:
        cfg = load_config(config)
        make_smoke_data.main(["--out", cfg["data"]["sources"][0]])
    extra = ["--config", config] + (["--data", *a.data] if a.data else [])
    rc = run_benchmark.main(extra)
    if rc == 0 and not a.no_shap:
        rc = shap_step.main(extra)
    return rc


if __name__ == "__main__":
    sys.exit(main())
