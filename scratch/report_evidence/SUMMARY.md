# FYP-1 report evidence — collected 2026-12-04

Read-only run on the dev laptop. No project file was edited, committed or deleted. All outputs are in `scratch/report_evidence/`.
The Godot user-data files (`forge_telemetry.db`, `forge_settings.cfg`, `forge_install_id.txt`, `session_telemetry.json`, `inference_benchmark.json`) were backed up and SHA-256 hashed before the tests and are **unchanged** afterwards. `benchmark_inference.gd` overwrites `inference_benchmark.json`, so I copied the new file to `godot/inference_benchmark_run.json` and put the original back (same hash and timestamp). Tests only write their own `test_*` files in user://.

## 1. Godot headless tests (Godot 4.7.2.stable.official.ed1daf0bf)

Command: `tools\godot.cmd --headless --path godot_prototype --script res://tests/<name>.gd`, 5-minute timeout, run one after another. Full logs (stdout plus `.err.log`) are in `godot/`. Start-Process did not report exit codes in this run, so each verdict comes from the test's own PASS/FAIL line and its stderr.

| Test | Result | Checks | Time | Last output lines |
|---|---|---|---|---|
| test_animations | PASS | – | 6.8 s | `[FORGE TEST] PASS: animations` |
| test_apex_and_leash | PASS | – | 0.7 s | leash + portal robustness checked / apex phases, varied telegraph, dash, combo, wide slam checked / `test_apex_and_leash: PASS` |
| test_archetype_mix | PASS | – | 0.5 s | calibration L1-L5 and static baseline mixes ok / stat multipliers ok / `PASS` |
| test_boss_cheat_button | PASS | 11 | 1.3 s | Logged session via json backend / Judge Floor 6: 4.6/5 stars / `OK: 11 checks passed` |
| test_bsp_generator | PASS | 200 seeds | 0.5 s | `PASS (200 seeds, room counts {6:137, 8:29, 5:14, 9:13, 7:7})` |
| test_bsp_main_flow | PASS | 153 | 1.3 s | Level 8 cleared → Intermediate preset, BSP layout / Judge Floor 9: 3.0/5 / `PASS (153 checks)` |
| test_cold_start (TC-02) | PASS | – | 0.4 s | Expert s0[damage]=0.000 ok / PPOPolicy loaded 3 layers / `TC-02 cold start: PASS` |
| test_damage_telemetry (TC-01) | PASS | – | 0.7 s | snapshot damage_taken=20 dealt=105 / `TC-01 telemetry capture: PASS` |
| test_difficulty_upgrades | PASS | 29 | 0.4 s | Recorded Calibration Floors 5–6 / `difficulty upgrades: PASS (29 checks)` |
| test_enemy_archetypes | PASS | – | 11.4 s | brute slam inside: hits=1 / outside: hits=0 / `PASS` |
| test_final_boss | PASS | 23 | 0.3 s | `final boss goal: PASS (23 checks)` |
| test_final_boss_main | PASS | 19 | 3.8 s | Logged session ×2 / `final boss through Main: PASS (19 checks)` |
| test_judge_model | PASS | 41 | 0.3 s | Judge loaded: ridge on 165 rated floors / `PASS (41 checks)` |
| test_overlay_sync | PASS | – | 0.5 s | Judge loaded / `test_overlay_sync: PASS` |
| test_playtest_flow | PASS | 121 | 2.1 s | Calibration L1 → L2 / Judge Floor 2: 1.9/5 / `PASS (121 checks)` |
| test_stale_portal_escape | PASS | 4 | 0.9 s | Judge Floor 1, Floor 2 / `OK: 4 checks passed` |
| test_static_baseline (TC-10) | PASS | 10 floors | 0.3 s | `TC-10 static baseline: PASS (floors 1-10, exactly +8% per floor)` |
| test_swarm_room | PASS | – | 0.4 s | mixed-slot checks done / apex champion brute hp=306 dmg=35 scale=1.28 / `PASS` |
| test_telemetry_fallback | PASS | 86 | 0.4 s | Logged session via json backend / `telemetry JSON fallback: PASS (86 checks)` |
| test_telemetry_logger | PASS | – | 0.4 s | Recorded Calibration Floors 4–5 / `TelemetryLogger unit tests: PASS` |
| test_telemetry_sqlite | PASS | 91 | 0.4 s | Imported 1 legacy session / Logged via sqlite / `telemetry SQLite: PASS (91 checks)` |
| ci_solvability_runner | PASS | 4000 layouts | 1.2 s | Map-gen 24,242 rooms, 45 distinct sizes, min 25 per 100-block (needs ≥6) / min exit depth 2, mean 3.98 / `PASS: every room reachable in all 4000 layouts` (0 exit-depth, overlap or size-bound failures) |
| benchmark_inference | **FAIL** (timing OK) | 1000 runs | 0.6 s | `invalid outputs (size != 7 or outside [-1,1]): 1000` / stderr: `FAIL: forward pass produced invalid outputs.` |

**Totals:** 22 of 23 scripts PASS, plus 1 FAIL. Where a test printed a count, that adds up to 578 checks.

**Why benchmark_inference fails:** the shipped `ai/policy_weights.json` is now `sim-v4-mlp1-judge` with `obs_dim=8` and `act_dim=8` (layers 8→64→64→8; it is modified in the working tree). The benchmark still hard-codes `ACT_DIM = 7`, so all 1000 outputs fail the size check. This is a stale constant in the test, not a fault in the policy. The latency numbers are valid.

`render_ingame.gd` and `telemetry_scenario.gd` were not run: they are not `test_*` files and were outside the brief.

## 2. Python tests

`.venv\Scripts\python.exe -m pytest ml_spike/tests ml/tests -q` (run with `-p no:cacheprovider` and `PYTHONDONTWRITEBYTECODE=1` so no cache files land in the repo). Log: `pytest.log`.

**199 passed, 5 failed, 0 skipped**, 5 warnings, 105 s.

Failures:
- `ml_spike/tests/test_sb3_parity.py::test_exported_weights_match_checkpoint`: exported weights differ from the SB3 checkpoint (512/512 elements).
- `ml_spike/tests/test_sb3_parity.py::test_forward_pass_matches_sb3_predict`
- `ml_spike/tests/test_sim_v3.py::TestShippedPolicyPersonalises::test_meta_is_sim_v3`
- `ml_spike/tests/test_sim_v3.py::TestShippedPolicyPersonalises::test_damage_and_scarcity_differ_between_low_and_high_skill`: the scarcity gap between high and low skill is 0.076, and the test needs more than 0.10.
- `ml_spike/tests/test_sim_v3.py::TestShippedPolicyPersonalises::test_mean_output_differs_for_low_and_high_skill_first_observation`

All 5 failures check the *shipped* `policy_weights.json` against the old sim-v3 checkpoint and meta. The shipped file is now the sim-v4 Pilot-2 policy, so these tests are out of date rather than broken. The ml/ pipeline tests all pass.

## 3. Inference latency and laptop specs

`PPOPolicy.predict()` in GDScript, 200 warm-up runs then 1000 timed runs, headless:

| mean | median | p95 | p99 | min | max |
|---|---|---|---|---|---|
| **0.258 ms** | 0.237 ms | **0.355 ms** | 0.515 ms | 0.203 ms | **0.976 ms** |

The mean uses 1.55 % of a 60 FPS frame (16.67 ms). Even the max is below the NFR-06 limit of 1.0 ms. Raw JSON: `godot/inference_benchmark_run.json`. Caveat: pytest was running on the same machine during this benchmark, so the numbers are slightly pessimistic.

Laptop:
- **CPU:** 13th Gen Intel Core i7-13650HX (14 cores, 20 threads, 2.6 GHz base)
- **RAM:** 16 GB (15.6 GB usable)
- **OS:** Windows 11 Home 64-bit, build 10.0.26300
- **GPU:** NVIDIA GeForce RTX 4060 Laptop GPU, plus Intel UHD Graphics

## 4. Telemetry

Newest merged DB: `ml/runs/tel1201_data/forge_merged_v3.db` (1 Dec 2026, 18:10). `local_1201_copy.db` (2 Dec) is newer but is a local copy, not a merge. Opened read-only. Raw output: `telemetry_merged_v3.txt`.

| Metric | Value |
|---|---|
| Distinct players (install_id in sessions) | **7**. Only 6 of them have floors: 44 / 58 / 7 / 24 / 20 / 26 floors. One of the six is the relabelled id `pc1127_pilot2_run`. |
| Sessions | **32** (20 adaptive, 7 static, 5 unknown), 11 Oct – 30 Nov 2026 |
| Floors | **179** (58 calibration, 75 adaptive phase, 46 static phase; 161 forge generator, 18 BSP) |
| Rated floors (perceived_difficulty not null) | **175** |
| Floors with floor_num ≥ 6 | **96**. 95 are rated. Static-mode floors ≥ 6 are counted here, so this is higher than the 75 adaptive-phase floors. |
| frame_avg_ms | mean 9.16, p95 16.70, max 16.84 |
| frame_p95_ms | mean 9.16, p95 16.67, max 16.67 |
| frame_max_ms | mean 24.35, p95 51.89, max 144.52 |
| Floor completion time | mean **68.7 s** (p95 178.8 s, max 1547.7 s) |
| Deaths per floor | mean **0.32** (p95 2, max 6; 57 in total) |

Local DB `%APPDATA%\Godot\app_userdata\FORGE - Adaptive Dungeon Prototype\forge_telemetry.db`: **0 sessions newer than 1 Dec 2026.** It holds 3 sessions, 2 install_ids and 15 floors in total, and the newest session (30 Nov, 10:36 PKT) is already in merged_v3. The `[unnamed project]` user-data folder is empty. Nothing was merged. Raw output: `telemetry_appdata.txt`.

## 5. Git

- HEAD: `d22c6efb17dc19ca9aa06905403ab67141f40ad2 Fri Nov 27 21:56:45 2026 +0500` (branch `newpipe`)
- `git describe --tags`: **no tags** ("No tags can describe d22c6ef…")
- `git status --short`: **23 modified, 43 untracked** (untracked directories count as one entry each)

Modified under scripts, tests and ml:
- godot_prototype/scripts: DefenseOverlay.gd, DifficultyManager.gd, Enemy.gd, GameSettings.gd, LevelSplash.gd, Main.gd, MainMenu.gd, Room.gd, TelemetryLogger.gd, ui/ConsentScreen.gd
- godot_prototype/tests: test_playtest_flow.gd
- ml: README.md, config.py, judge_bridge.py, pipeline.py, ppo_train.py, report.py, sim_v2.py, tests/test_pipeline.py

New (untracked) under scripts, tests and ml (`.uid` sidecars not listed):
- godot_prototype/scripts: JudgeModel.gd, TutorialLevel.gd, ui/VictoryScreen.gd
- godot_prototype/tests: test_apex_and_leash.gd, test_boss_cheat_button.gd, test_final_boss.gd, test_final_boss_main.gd, test_judge_model.gd, test_stale_portal_escape.gd
- ml: configs/ridge_judge.json, configs/tel1201_apex.json, configs/tel1201_ground.json, configs/tel1201_v2.json, judge_shap_constrained.py

Other modified files: CHANGES.md, TODO.md, godot_prototype/ai/policy_weights.json, tools/godot.ps1. The new ai files are judge_ridge.json and policy_weights_v3.json.

## 6. draw.io desktop

**Not installed.** Checked `C:\Program Files\draw.io`, `C:\Program Files (x86)\draw.io`, `%LOCALAPPDATA%\Programs\draw.io` and PATH.

## 7. TeX

**Not installed.** pdflatex, xelatex, lualatex, latexmk, miktex and tlmgr are not on PATH, and there is no MiKTeX folder in Program Files or LocalAppData and no `C:\texlive`.
