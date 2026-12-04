# FORGE code map: where everything lives, and every formula

Built from the actual code on disk (FYP folder, scanned 1 Dec 2026), on top of `Claude outputs/FORGE_Implementation_Reference.md`. Line numbers are of the files as scanned. If a file is edited later they drift by a few lines, so search the function name.

**Source tags used in every formula table**
- **[LIT]** the formula or method comes from published work (citation given).
- **[STD]** a standard textbook or library method (no specific paper cited in the code).
- **[OURS]** designed by us. Constants are design choices, not taken from a paper. Say this plainly to the panel.
- **[ADAPT]** a published idea adapted with our own constants.

Honest note on citations: the code itself cites no papers. The attributions below are my mapping from the method names to `references.bib` and `papers/`. Please check each [LIT] and [ADAPT] against your report's reference list before the defense.

`gp/` = `godot_prototype/`.

---

## 1. Path index (what is where)

### 1.1 Game (Godot 4, GDScript) in `gp/scripts/`
| File | Role |
|---|---|
| `Main.gd` | Floor flow: cold start, PPO call each floor, rating prompt, telemetry hooks (`build_new_dungeon` L327, `_on_dungeon_escaped` L445) |
| `DifficultyManager.gd` | All difficulty parameters, ranges, presets, calibration floors, obs/action maths, archetype mix, static/BSP baselines, Judge glue, old difficulty score |
| `PPOPolicy.gd` | Runs the trained network in pure GDScript, plus fallback heuristic |
| `JudgeModel.gd` | Ridge Judge in the game (standardise, predict, contributions) |
| `DungeonGenerator.gd` | Random-walk-with-branching layout, room roles, sizes |
| `BSPGenerator.gd` | BSP baseline layout |
| `Room.gd` | Spawns hazards, pickups, enemies, apex champion |
| `Enemy.gd` | 5 archetypes, stats multipliers, AI, apex boss phases |
| `Player.gd`, `Hazard.gd`, `Pickup.gd`, `ProjectileFireball.gd`, `SlamShockwave.gd` | Player and world mechanics |
| `TelemetryLogger.gd` + `gp/telemetry/*` (`schema.sql`, `queries.sql`, `SqliteBackend.gd`, `JsonBackend.gd`, `TelemetrySQL.gd`, `TelemetryBackend.gd`) | Logging, CR0, SQLite |
| `DefenseOverlay.gd`, `MiniMap.gd`, `LevelSplash.gd`, `DamageFloater.gd`, `MainMenu.gd`, `BuildInfo.gd`, `GameSettings.gd`, `ui/*` | UI, dev panel, consent, floor rating, pause |
| `gp/ai/policy_weights.json` | Shipped PPO weights (8-64-64-8). Older: `policy_weights_v2.json`, `_2`, `_working`, `_v1_7dim` |
| `gp/ai/judge_ridge.json` | Shipped Judge weights (written by `ridge_judge.py`) |
| `gp/scripts/ui/VictoryScreen.gd` | Victory screen after the Final Boss |
| `gp/scripts/TutorialLevel.gd` | Hand-built tutorial floor |
| `gp/tests/` | GDScript tests (`test_final_boss`, e.g. `test_cold_start`, `test_static_baseline`, `test_judge_model`, `test_apex_and_leash`, `test_bsp_generator`, `ci_solvability_runner`) |

### 1.2 Training and analysis, Python
| Path | Role |
|---|---|
| `ml_spike/train_ppo_difficulty.py` | **sim-v3** simulator (`DungeonDifficultyEnv`), reward, PPO setup, JSON export |
| `ml_spike/analysis/` | `evaluate_policies.py`, `export_best.py`, `export_telemetry.py`, `make_figures.py`, `sim_checks.py`, `train_with_logging.py`, results `results_sim_v3.md` |
| `ml_spike/judge/` | `common.py` (targets, features), `ridge_judge.py` (shipped Judge), `train_judge.py` + `explain.py` (old LightGBM + TreeSHAP), `make_synthetic_corpus.py`, `benchmark/` (model comparison) |
| `ml_spike/telemetry_data/telemetry_db.py` | Merges game DBs, builds Judge training data |
| `ml/` | New pipeline: `pipeline.py` (stages), `config.py`, `player_model.py` + `player_data.py` + `player_eval.py` + `train_player_model.py` (MLP1), `sim_v2.py` (**sim-v4**), `judge_bridge.py`, `judge_corpus.py`, `ppo_train.py`, `policy_shap.py`, `layouts.py` (BSP + random-walk in Python), `compare.py`, `report.py`, `configs/*.json` |
| `ml/README.md` | Run order and how the stages connect |
| `ml/runs/<run>/` | Generated outputs (not in git) |
| `ml_spike/tests/`, `ml/tests/` | pytest suites |

### 1.3 Docs and report
`README.md`, `CHANGES.md`, `TODO.md`; `Claude outputs/FORGE_Implementation_Reference.md`, `FORGE_Report_Review_Gaps.md`, `FORGE_Final1_Handoff_Judge_BSP.md`; `Claude outputs/Final1_Report/latex/` (report source; `references/references.bib`); `docs/` (proposal, mid report, guidelines); `papers/` (PDFs of the cited literature); `AI Logs/`.

---

## 2. Formulas by area

### 2.1 Action and observation (game side)
File: `gp/scripts/DifficultyManager.gd`. Python twin: `ml_spike/train_ppo_difficulty.py` (`denorm` L76, `norm` L82).

| # | Formula | Where | Tag |
|---|---|---|---|
| F1 | Denormalise an action: `t = (clamp(a,-1,1)+1)/2`; `value = min + t·(max − min)` | `_denormalize` L384 | [STD] linear rescale |
| F2 | Normalise a setting: `clamp((v − min)/(max − min), 0, 1)` | `_normalize` L380 | [STD] |
| F3 | Ranges: HP 20–120, damage 5–50, speed 60–220, aggro 100–450, hazard 0.05–0.80, scarcity 0.10–0.90, rooms 5–9 | `PARAM_RANGES` L72 | [OURS] |
| F4 | Observation (8-D): `[clamp(T/90,0,1), clamp(deaths/3,0,1), clamp(dmg/maxHP,0,1), norm HP, norm dmg, norm hazard, norm rooms, clamp(floor/10,0,1)]`. 90 = 2 × 45 s target | `build_observation` L391 | [OURS] |
| F5 | Floor 6 seed observation: mean over floors 1–5 of `time/90`, `round(mean deaths)/3`, `mean dmg/maxHP` | `build_observation_from_cr0` L409, `TelemetryLogger.compute_cr0_baseline` L146 (obs_* at L218) | [OURS] |
| F6 | Rooms from action: `round(denorm(a6, 5..9))` | `apply_ppo_action` L431 | [OURS] |
| F7 | Enemy count scale on PPO floors: `1 + 0.3·clamp((score − 40)/(70 − 40), 0, 1)` | `adaptive_count_scale` L461; Python `ml/sim_v2.py` L83–89 (must match) | [OURS] |

### 2.2 Archetype mix (enemy variety)
| # | Formula | Where | Tag |
|---|---|---|---|
| F8 | `c = (clamp(a7,-1,1)+1)/2`; levels `L = [0, 0.5, 0.9, 0.7, 0.25]` (crawler, pyro, brute, skirmisher, swarmer); `p_i = 0.85·softmax(−|L_i − c|/0.25) + 0.15/5` | `compute_archetype_mix` L33; Python `archetype_mix` `train_ppo_difficulty.py` L109 | softmax [STD]; the distance-kernel design and constants [OURS] |
| F9 | Explicit-mix floors: `c = Σ p_i·L_i` | `set_archetype_mix` L54 | [OURS] |
| F10 | Legacy 7-output policy: `a7 = 2·score/100 − 1` | `apply_ppo_action` L431, `legacy_a7_from_score` (py L117) | [OURS] |
| F11 | Static baseline `a7 = −0.1` (c = 0.45) | `STATIC_BASELINE_A7` L27 | [OURS] |

### 2.3 Old hand-weighted difficulty score (still drives game rules and the Judge's `prev_difficulty_score`)
File: `DifficultyManager.gd`, `calculate_difficulty_score` L583. Python port: `train_ppo_difficulty.py` `difficulty_score` L122. MLP1 copy: `ml/player_model.py` `_DIFF_W` L63.

`score = 100 · (0.28·n_dmg + 0.22·n_hp + 0.18·n_spd + 0.14·n_aggro + 0.10·n_haz + 0.08·n_scarcity)`, where each `n_x = clamp((x − lo)/(hi − lo), 0, 1)` with HP 20/100, damage 5/45, speed 60/160, aggro 100/350, hazard 0.05/0.75, scarcity 0.10/0.80.
Tier labels: <35 Easy, <60 Moderate, <80 Challenging, else Hardcore. Tag: **[OURS]** (hand-set weights; the weighted-linear "difficulty regressor" idea is generic). The "drivers %" it shows are each term's share, **not SHAP**.

### 2.4 Cold start, calibration, CR0
| # | Formula | Where | Tag |
|---|---|---|---|
| F12 | 5 fixed calibration floors (rooms/HP/dmg/speed/aggro/hazard/scarcity/count/mix) | `CALIBRATION_LEVELS` L119 | [OURS] |
| F13 | Apex Trial floor (floor 6, HP 110, dmg 40, speed 200, aggro 400, hazard 0.75, scarcity 0.80, count 1.4) unlocked if `deaths == 0 and damage < maxHP` on floor 5 | `APEX_TRIAL` L197, `qualifies_for_apex_trial` L215 | [OURS] |
| F14 | Floor weights `[1, 1.5, 2, 2.5, 3]` | `TelemetryLogger.gd` L159 | [OURS] |
| F15 | pace = `clamp(1 − (s_per_room − 5)/12, 0, 1)`; survival = `clamp(1 − 0.5·deaths, 0, 1)`; defence = `clamp(1 − dmg/120, 0, 1)` | L186, L190, L194 | [OURS] |
| F16 | `CR0 = clamp(40·survival + 35·defence + 25·pace, 10, 95)`; tiers <40 Novice, <70 Intermediate, else Expert. Human-readable only, **not a policy input** | L205 | [OURS] |
| F17 | Presets Novice / Intermediate / Expert | `PRESETS` L83 | [OURS] |

### 2.5 Baselines
| # | Formula | Where | Tag |
|---|---|---|---|
| F18 | Static baseline: HP and damage × `(1 + 0.08·(floor − 1))`, other settings Intermediate | `apply_static_baseline` L281, `static_scale` L278; Python `step_static` L630 | [OURS] (the "+8 %/floor" rule is the usual fixed-ramp roguelike comparison, not a paper formula) |
| F19 | BSP baseline: recursive split ratio U(0.35, 0.65), depth ≤ 4, min leaf U(22, 30), 5–9 leaves, one door between sibling subtrees, start = a dead end, exit = deepest room | `BSPGenerator.gd` L24–26, `_split` L52, `_place` L88, `generate` L128; Python `ml/layouts.py` `bsp_layout` L265 | **[STD / LIT]** BSP dungeon generation is a standard PCG technique (see Shaker, Togelius, Nelson, *Procedural Content Generation in Games*; not in `references.bib`, add it if you cite it). Constants [OURS] |
| F20 | Fallback heuristic: `signal = clamp((0.5 − t)·1.4 − deaths·1.5 − dmg·0.8, −1, 1)`; moves HP/damage/hazard/rooms by `±0.12·signal`; speed/aggro `0.5·signal`; scarcity `0.3·signal`; `a7 = −0.1 + 0.9·signal` | `PPOPolicy.gd` `_fallback_heuristic` L98, signal at L110 | [OURS] |

### 2.6 Layout generator (FORGE)
File: `gp/scripts/DungeonGenerator.gd`. Python twin: `ml/layouts.py`, `ml_spike/train_ppo_difficulty.py` `_room_layout` L392.

| # | Formula | Where | Tag |
|---|---|---|---|
| F21 | Random walk: new room attaches to the newest room with p = 0.5, else a random queued room; spanning tree | `_random_layout` L188 | [OURS] (random walk is a generic PCG idea) |
| F22 | Layout choice: score = `2·max_depth + 1 (if exit not in line with start)`; accept early when `max_depth ≥ ceil(rooms/2)`; 24 attempts | L73, L87 | [OURS] |
| F23 | Exit = room at maximum BFS door depth (ties: not in line with start, then farthest) | `_pick_exit` L246 | [OURS] |
| F24 | Hazard rooms `clamp(int(hazard·n), 1, n)`, spikes per hazard room `clamp(int(hazard·10), 3, 10)` | L119, L127 | [OURS] |
| F25 | Treasure rooms `clamp(int((1 − scarcity)·2.5), 1, 3)` | L120 | [OURS] |
| F26 | Combat room spikes `clamp(int(hazard·4),0,4)`; flask with p = `1 − scarcity` | L136 | [OURS] |
| F27 | Exit room enemies `clamp(int(3 + 3·hazard), 3, 6)`, spikes `clamp(int(6·hazard), 1, 6)` | L140–141 | [OURS] |
| F28 | Enemy slots × count scale: `max(1, round(base·count_scale))` | `_scale_enemies` L157 | [OURS] |
| F29 | Room sizes from width steps 608…1120 and height steps 416…672 (64 px), exit biased larger | `_assign_sizes` L258 | [OURS] |

### 2.7 Enemies, apex boss and world
| # | Formula | Where | Tag |
|---|---|---|---|
| F30 | Enemy stats = PPO value × archetype multiplier `[hp, dmg, speed, aggro]`: crawler 1/1/1/1, pyro .75/.9/.92/(max(aggro,420)), brute 2/1.4/.55/.8, skirmisher .8/.8/1.3/1.2, swarmer .35/.45/1.15/1 | `ARCHETYPE_MULTIPLIERS` L15, `configure_parameters` L236 (py mirror: `HP_MULT` etc. `train_ppo_difficulty.py` L143) | [OURS] |
| F31 | Archetype sampled per spawn slot from the mix (cumulative sum); swarmer slot = 3 bodies | `sample_archetype` L63 (DifficultyManager), `Room.spawn_entities` L153 | [OURS] |
| F32 | Champion rule: exit-room slot 0 is an apex brute if `enemy_health ≥ 85` or `score ≥ 60` | `champion_enabled` L468 | [OURS] |
| F33 | Apex buff: HP ×1.7, damage ×1.25, scale ×1.28, aggro ≥ 700 | `Room.gd` L217–221, `Enemy.make_apex` L340 | [OURS] |
| F34 | Apex phase: phase 2 at HP ≤ 66 %, phase 3 at HP ≤ 33 %; wind-up ranges and dash cooldowns per phase | `Enemy.gd` L30–42, `_apex_update_phase` L485 | [OURS] |
| F35 | Combat constants: slam radius 90 / wind-up 0.7 s / cooldown 2.2 s; fireball 240 px/s for 4 s; pyro cast telegraph 0.5 s; skirmisher lunge 2.5× for 0.25 s, retreat 0.6 s; swarm bite 0.7 s | `Enemy.gd` L24–51, `ProjectileFireball.gd` L4–7 | [OURS] |
| F36 | Player: HP 100, speed 220, sword 35 dmg / 0.35 s, hit circle r 58, dash 2.45× for 0.2 s, 1 s cooldown, 0.6 s i-frames | `Player.gd` L11–30, L204, L222 | [OURS] |
| F37 | Spike 12 dmg every 0.75 s; flask heals 35 | `Hazard.gd` L6–7, `Pickup.gd` L6 | [OURS] |

### 2.8 PPO policy (run time)
| # | Formula | Where | Tag |
|---|---|---|---|
| F38 | Forward pass: `h1 = tanh(W1·obs + b1)`, `h2 = tanh(W2·h1 + b2)`, `a = clip(W3·h2 + b3, −1, 1)` (8→64→64→8) | `PPOPolicy.gd` `predict` L60 | [STD] MLP; matches Stable-Baselines3 `predict(deterministic=True)` |
| F39 | Policy export to JSON (weights and biases of actor net) | `train_ppo_difficulty.py` `export_policy_to_json` L726 | [OURS] |

### 2.9 PPO training
| # | Formula | Where | Tag |
|---|---|---|---|
| F40 | PPO clipped-surrogate objective, advantage via GAE, value loss. Implemented in the **Stable-Baselines3 library**, not in our repo | `make_model` L691 (`PPO("MlpPolicy", ...)`) | **[LIT]** Schulman et al. 2017, *Proximal Policy Optimization Algorithms* (`schulman2017proximal` in the bib). GAE is Schulman et al. 2016 (add to bib if cited) |
| F41 | Hyper-parameters: net [64,64] tanh, n_steps 512 × 8 envs, batch 512, 10 epochs, lr `3e-4·(0.1 + 0.9·f)` (decays to 3e-5), γ 0.9, λ 0.9, ent_coef 0, CPU, 1M steps × 3 seeds | `make_model` L691–705; `ml/config.py` ppo block | [OURS] tuning choices around the SB3 defaults |
| F42 | Wide action box [−4, 4] with penalty `1.5·Σ max(0, |a| − 1)²`; env clips to [−1, 1] | `TrainWrapper` L662, `OOB_LAMBDA` L233 | [OURS] |
| F43 | Best-seed choice on a held-out validation set (seeds 50000+) | `ml_spike/analysis/export_best.py`; `ml/ppo_train.py` `validation_reward` L72 | [OURS] |

### 2.10 Reward, sim-v3 (shipped policy)
File: `ml_spike/train_ppo_difficulty.py`, `reward_fn` L571. Target pace `TARGET_TPR = 45/6 = 7.5 s` per room.

```
r =   1 − min(2, |t_room − 7.5| / 7.5)                       # pace per room
    − 0.5·deaths;  − 0.3 if (deaths = 0 and t_room < 3.75);  − 0.4 if deaths ≥ 2
    − 0.45·|dmg_ratio − 0.35|                                  # FLOW_DMG_W, FLOW_DMG_TARGET (L212-213)
    − 0.30·|rooms − (5 + 4·skill)| / 4                         # ROOM_W (L218), hidden skill
    − 0.20·|c − skill|                                         # COMPLEX_W (L217), hidden skill
    − 0.40·|sev − (0.10 + 0.25·reflex)| / 0.30                 # SEV_W, SEV_LO/HI (L225)
    − 0.80·|ln(cover / (1.4 + 2.2·(1 − tactics)))|             # COVER_W, COVER_LO/HI (L231)
    − 0.15·mean(a²)                                            # BALANCE_W (L214)
    − 0.25·mean|a_t − a_{t−1}|                                 # SMOOTH_LAMBDA (L211)
```
Tag: the overall reward is **[OURS]**. Conceptual basis: keeping challenge matched to skill (the "flow" idea, Csikszentmihalyi 1990; and DDA literature, e.g. Hunicke 2005, Zohaib 2018, Xue 2017 in `papers/`) is **[ADAPT]**. The numeric targets (7.5 s, 0.35 damage, sev band, cover band) are [OURS] design priors. Say clearly that `rooms`, `c`, `sev`, `cover` terms use the simulator's hidden skill, so part of the personalisation is built into the reward. The "pace measured per room" fix is the anti-reward-hacking change in `CHANGES.md` CR-03.

### 2.11 Simulated player and physics (sim-v3)
File: `train_ppo_difficulty.py`. All [OURS] unless noted.

| Item | Formula / constant | Where |
|---|---|---|
| Latent skill | `skill ~ U(0.05, 0.95)`; reflex = skill + b, tactics = skill − b, `b ~ U(−0.12, 0.12)` | `SKILL_INIT`, `REFLEX_BIAS` L204–205, `_axes` L370 |
| Skill drift | `N(0.004, 0.007)` per floor; abrupt shift prob 0.05, size 0.15–0.30, half revert after 3–6 floors | L206–209, `_advance_skill` L375 |
| Hit probability | `mu0 = sigmoid(5.2·gap)`, `gap = 0.55·(load_r − rho) + 0.45·(load_t − tau) + penalty`; `mu` grows 3.5 % per room, clipped 0.03–0.97 | `_physics` L440, L166–177 |
| Room time | `t_room = 1.5 + (kill + evade + stagger)·caution + hazard_time`, noise lognormal σ 0.14 per room, 0.05 per floor | `_physics`, `_simulate` L516 |
| Damage and deaths | `gross·lognormal(0.22)`, `net = gross − heal_use·min(heal, gross)`, `deaths = floor(net)`, `+6 s` per death | `_simulate` L516 |
| Healing | `heal_use = 0.60 + 0.40·tactics`; pickup = 0.18 of max HP in sim (35 HP in game) | L197, L200 |
| Room layout | mirrors DungeonGenerator counts | `_room_layout` L392 |
| Calibration summary | mean time, round(mean deaths), mean damage over 5 cal floors | `_calibrate` L325 |

### 2.12 sim-v4: MLP1 player model plus Judge in the loop (new pipeline)
| # | Formula | Where | Tag |
|---|---|---|---|
| F44 | MLP1 output: `mean(x) = base(y, skill) + 0.25·tanh(MLP(f))`; `sigma = 0.01 + softplus(MLP(f))` | `ml/player_model.py` L22, `ResidualNet.forward` L155–158, `RES_MAX` L45, `SIGMA_MIN` L46 | residual-on-physics design [OURS]; heteroscedastic Gaussian and softplus [STD] |
| F45 | Loss: Gaussian negative log-likelihood `mean(log σ + 0.5·((x − μ)/σ)²)` | `_gaussian_nll` L162 | [STD] (heteroscedastic regression; ensembles in the style of Lakshminarayanan et al. 2017, not in bib, **verify before citing**) |
| F46 | Monotone penalty `mean(relu(−∂res/∂difficulty) + relu(∂res/∂skill))`, weight 1.0 | `_monotone_penalty` L167 | [OURS] (soft monotonicity constraint, a known idea) |
| F47 | Ensemble of 5 bootstrap-trained nets; a sample picks one member then draws a Gaussian | `PlayerModel.fit` L202, `sample_from_action` L323 | [STD] bootstrap ensemble |
| F48 | Base term: old physics averaged over 3 layouts and 5 damage-noise deciles | `analytic_base` L84 | [OURS] |
| F49 | Skill estimate before floor k: `est_k = EMA of competence(x_0..k−1)`, α = 0.3; `competence = 1 − (0.40·dmg + 0.35·deaths + 0.25·min(2·time, 1))` | `ml/player_data.py` L51, `competence` L95, `ema_skill_estimates` L105 | EMA [STD]; weights [OURS] |
| F50 | sim-v4 reward: `pace_w·(1 − time_err) − death_w·deaths − flow_dmg_w·|dmg − 0.35| − judge_w·max(0, |D_judge − D_target(skill)| − tol) − ood_w·ood − room_w… − balance_w·mean(a²) − smooth_w·mean|Δa|`; `D_target = judge_target + slope·(skill − 0.5)` | `ml/sim_v2.py` `reward` L220, `target_difficulty` L207; weights in `ml/config.py` sim block and `configs/pilot2.json`, `ridge_judge.json` | [OURS] (the band-around-a-target "dead-zone" loss `max(0, |e| − tol)` is a generic hinge) |
| F51 | Realised ("measured") difficulty: `0.40·min(dmg/maxHP,1) + 0.35·min(deaths,3)/3 + 0.25·min((time/rooms)/15 s, 1)` | `ml_spike/judge/common.py` L60/L136, `ml/judge_bridge.py` L37–48 | [OURS] (weights fixed before training, not tuned on test data) |
| F52 | Exploit check: `mean|D_judge − D_real| ≤ max(2·MAE, MAE + 0.05)`, OOD rate ≤ 0.10, saturation `|a| ≥ 0.98` ≤ 0.30, old-sim pacing regression ≤ 0.15 | `ml/ppo_train.py` `exploit_check` L124, thresholds `ml/config.py` L121–125 | [OURS] |
| F53 | Count scale in sim matches the game: `ml/sim_v2.py` L83–89 | | [OURS] |

### 2.13 Judge (difficulty predictor)
**Shipped Judge: ridge regression on the players' 1–5 ratings.**

| # | Formula | Where | Tag |
|---|---|---|---|
| F54 | Target: `(rating − 1)/4` if rated; else measured difficulty (F51) | `ml_spike/judge/common.py` `rating_difficulty` L149, `judge_target` L155 | [OURS] |
| F55 | 18 features: 14 settings (HP, dmg, speed, aggro, hazard, scarcity, rooms, c, 5 mix shares, count scale) + 4 previous-floor values (pace, deaths, damage fraction, old score) | `JudgeModel.FEATURES` L24; `DifficultyManager.judge_features` L532 | [OURS] |
| F56 | Pipeline: median impute + missing indicators → standardise `z = (x − mean)/scale` → ridge → clip to [0,1]; alpha chosen by `RidgeCV` over `logspace(−3, 3, 25)` (alpha = 3.16 shipped) | `ridge_judge.py` L19–20, `_fit_pipeline` L117, `ALPHAS` L51 | **[STD]** ridge regression (Hoerl & Kennard 1970; scikit-learn `RidgeCV`) |
| F57 | Prediction: `difficulty = clamp(intercept + Σ coef_i·z_i, 0, 1)`, `stars = 1 + 4·difficulty`; intercept 0.4667 | `JudgeModel.predict` L128, `ridge_judge.py` `predict_raw` L94 | [STD] |
| F58 | Explanation: `contribution_i = coef_i·z_i` = exact SHAP value of a linear model (baseline = mean training floor); missing indicators summed as "first_floor". HUD shows `stars_i = 4·contribution_i`, `pct_i = |c_i| / Σ|c|` | `JudgeModel.contributions` L136, `DifficultyManager.judge_report` L557 | **[LIT]** linear-model SHAP, Lundberg & Lee 2017 (`lundberg2017unified`) |
| F59 | Out-of-range share: fraction of the 14 setting features outside the trained min/max range | `JudgeModel.ood_fraction` L149 | [OURS] |
| F60 | Fallback if no model file: `clamp(1.3008·score/100 − 0.0546, 0, 1)` (old score linearly fitted to ratings) | `DifficultyManager.gd` L488–489, `ridge_judge.py` L209 (`np.polyfit`) | [STD] least-squares line; [OURS] use |
| F61 | Benchmark: leave-one-player-out CV on 150–165 rated floors, MAE, Spearman, player-level bootstrap 95 % CI; ridge 0.112 vs calibrated old formula 0.118–0.120 | `ml_spike/judge/benchmark/run_benchmark.py` `metrics` L68, `bootstrap` L94; `ridge_judge.lopo_check` L171 | MAE, Spearman, bootstrap [STD]. Ordinal-regression evaluation measures: Baccianella et al. 2009 is in `papers/` (check whether your report cites it for MAE/ordinal metrics) |

**Earlier Judge: LightGBM plus TreeSHAP (offline only, loses on real data).**
| # | Formula | Where | Tag |
|---|---|---|---|
| F62 | LightGBM regression, `num_leaves 31`, `learning_rate 0.05`, grouped 5-fold CV by player, held-out 600 players, trained on 30,199 synthetic floors | `ml_spike/judge/train_judge.py` L42–45 | [STD] gradient boosting (Ke et al. 2017, not in bib) |
| F63 | TreeSHAP: `shap.TreeExplainer(booster)`; per-floor "Design Insight Report" | `ml_spike/judge/explain.py` L45, `insight_report` L98 | **[LIT]** Lundberg et al. 2020 (`lundberg2020local`); Shapley values, Lundberg & Lee 2017 |
| F64 | Synthetic corpus (3,000 simulated players, sim-v3) | `ml_spike/judge/make_synthetic_corpus.py` | [OURS] |
| F65 | MLP1-simulated corpus from real players | `ml/judge_corpus.py` | [OURS] |

### 2.14 SHAP of the PPO policy
| # | Formula | Where | Tag |
|---|---|---|---|
| F66 | Exact SHAP of the 8→8 policy over all 2⁸ coalitions, independent masker, background of 100 observations, 400 explained; output = mean |SHAP| heatmap (obs × action) | `ml/policy_shap.py` L46–47, config `policy_shap` | **[LIT]** Shapley values / SHAP, Lundberg & Lee 2017 (`lundberg2017unified`); Exact explainer from the `shap` library |

### 2.15 Evaluation metrics
| # | Formula | Where | Tag |
|---|---|---|---|
| F67 | Pacing error `min(2, |t_room − 7.5|/7.5)`; adaptation speed = floors until pace error ≤ `max(0.15, pre-shift + 0.05)` for 2 floors after a −0.30 skill shift | `ml/compare.py` `recovery_floors` L105, `shift_impact` L119 | [OURS] |
| F68 | Layout variety: solvable %, dead ends, branching, size variance, unique shapes, pairwise layout distance on a 21×21 occupancy canvas | `ml/layouts.py` `solvable` L303, `metrics` L327, `pairwise_distance` L355, `variety_table` L381 | [OURS]; diversity-of-scenarios idea relates to Li et al. 2025 (`li2025measuring`) |
| F69 | Solvability harness: 500 seeds × room counts 3–9 (BFS reachability, no overlaps, exit at max depth ≥ 2) | `gp/tests/ci_solvability_runner.gd` | [OURS] |

### 2.16 Telemetry
Schema `gp/telemetry/schema.sql` (v3: `floors.generator`), queries `queries.sql`, view `v_corpus` is what the Judge reads. Python side: `ml_spike/telemetry_data/telemetry_db.py` (`JUDGE_FEATURES`, `sync_from_game_db`, `get_judge_training_data`). Frame stats (`TelemetryLogger.get_frame_stats` L316): `p95 = sorted[ceil(0.95·n) − 1]` [STD].

### 2.17 Run goal: the Final Boss (added 1 Dec 2026)
Supervisor suggestion of 30 Nov: if the player reaches a set difficulty, the final boss arrives. All tuning constants live in `gp/scripts/DifficultyManager.gd` L228-260.

| # | Rule / formula | Where | Tag |
|---|---|---|---|
| F70 | Trigger: `streak = streak + 1 if score >= 65 else 0`; Final Boss next floor when `streak >= 2`. Only adaptive (PPO) floors count: calibration, static and BSP floors never do. `score` = the old 0-100 difficulty score (F section 2.3) | `FINAL_BOSS_SCORE_THRESHOLD` L239, `FINAL_BOSS_STREAK` L240, `note_floor_for_final_boss` L251; called in `Main.gd` L438-451 | [OURS]. 65 chosen because the 30 Nov playtest floors peaked at 63-68 |
| F71 | Boss floor is scripted: 3 rooms (start, one combat room, boss arena), keeps the last floor's enemy settings; no PPO step, no floor row, no rating prompt, so the policy, reward, training data and Judge are unchanged | `FINAL_BOSS_ROOMS` L241, `begin_final_boss` L257; `Main.gd` L374-377 | [OURS] |
| F72 | Boss stats: `HP = floor_hp x brute 2.0 x 2.5`, `damage = floor_dmg x brute 1.4 x 1.25`, scale 1.6 (normal champion: HP x1.7, dmg x1.25, scale 1.28). Same Apex AI (3 phases, F34), crimson tint. `FINAL_BOSS_ESCORTS = true` keeps the other exit-room enemies | `FINAL_BOSS_HEALTH_MULT` L242, `_DAMAGE_MULT` L243, `_SCALE` L244, `_ESCORTS` L245; applied in `Room.gd` L179-215; `Enemy.make_final_boss` L349, tint L347 | [OURS] |
| F73 | Announcement banner and victory | `LevelSplash.show_final_boss_announcement` L89; `Main._on_final_boss_defeated` L511; `gp/scripts/ui/VictoryScreen.gd` (new) | UI |
| F74 | Test | `gp/tests/test_final_boss.gd` (streak, reset on a low floor, calibration never counts, boss floor layout) | |


### 2.18 Tutorial level and per-play consent (added 1 Dec 2026)
| # | Rule | Where | Tag |
|---|---|---|---|
| F75 | Tutorial: hand-built 4-room floor before Floor 1 of every run from the menu (move, attack, dodge, exit portal; a skip portal in the start room). Fixed weak enemies `[hp, dmg, speed, aggro] = [50, 5, 70, 260]` (crawler) and `[40, 4, 60, 420]` (pyromancer). Not driven by DifficultyManager or PPO; `current_dungeon_level = 0` while it runs | `gp/scripts/TutorialLevel.gd` (`ROOM_COUNT` L20, `ENEMY_STATS` L27, `PYRO_STATS` L28, `build_layout` L32, `populate` L56); `Main.build_tutorial` L229, `_finish_tutorial` L266 | [OURS] |
| F76 | Per-play consent: the consent screen is shown every time Play is pressed; the answer covers that run only. `consent_decided` / `consent_given` stored in `user://forge_settings.cfg`; an unanswered prompt never counts as consent. Agreeing also turns on the post-floor rating (`should_ask_rating() = consent_given`) | `GameSettings.gd` (`load_from_disk`, `set_consent`, `should_ask_rating`), `ui/ConsentScreen.gd` (`decided` signal L8), `Main._on_play_pressed` L206, `_on_consent_decided` L127 | [OURS] |
| F77 | Recording switch: `recording_enabled = consent_given and not in_tutorial`. When false nothing is written (no session row, floor rows or ratings). The session row stores `consent = 1 if consent_given else 0` | `Main._apply_session_consent` L140; `TelemetryLogger.gd` `recording_enabled` L45, guards at L250, L422, L445, consent column L533 | [OURS] |
| F78 | Main menu text: privacy tab and status chip say data is asked before each run; the tutorial is never recorded | `MainMenu.gd` L464, L514 | UI |

This replaces the older behaviour in section 4 of the implementation reference (consent at launch, every floor logged whether or not consented): now declining records nothing.

---

## 3. Literature quick list (what each source backs)

| Source | Backs | In `references.bib`? |
|---|---|---|
| Schulman et al. 2017, PPO | F40 PPO algorithm | yes `schulman2017proximal` |
| Lundberg & Lee 2017, SHAP | F58 linear SHAP, F66 policy SHAP, F63 | yes `lundberg2017unified` |
| Lundberg et al. 2020, TreeSHAP | F63 | yes `lundberg2020local` |
| Csikszentmihalyi 1990, Flow | idea behind the pacing/flow reward (F, §2.10) | PDF in `papers/`, no bib key found; check |
| Hunicke 2005; Zohaib 2018; Xue 2017; Pfau 2020; Fisher 2024; Chrysafiadi 2023; Fuchs 2024 (DDA) | idea of adapting difficulty to the player (§2.10, §2.5) | most yes (`zohaib2018dynamic`, `xue2017dynamic`, `pfau2020enemy`, `fisher2024exploring`, `chrysafiadi2023fuzzy`, `fuchs2024personalized`); Hunicke not found in bib |
| Khalifa 2020 PCGRL; Earle 2021 | RL-for-level-generation framing (we use a custom env, CR-02) | yes |
| Li et al. 2025, diversity of scenarios | layout variety metric idea (F68) | yes `li2025measuring` |
| Baccianella 2009, ordinal-regression measures | Judge ordinal comparison (F61) | PDF in `papers/`; check bib |
| Hoerl & Kennard 1970 (ridge); Ke et al. 2017 (LightGBM); Schulman 2016 (GAE); Shaker et al. (PCG book, BSP) | methods named above | **no**, add if you want to cite them |

Everything not listed here is our own design (tagged [OURS]).

---

## 4. Known mismatches to remember when explaining formulas
- sim-v3 pickup heals 0.18 of max HP, the game 35 HP; the apex champion and spike tick damage are not simulated.
- `enemy_count_scale` was fixed to 1.0 on PPO floors in the old docs; it is now `adaptive_count_scale` (F7).
- Shipped policy `gp/ai/policy_weights.json` is sim-v3; a sim-v4 policy exists only if you copy `ml/runs/<run>/4_ppo/policy_weights.json` over it.
- The in-game Judge is ridge on 6 players' ratings; it beats the hand formula by about 0.03 stars with overlapping 95 % intervals.
