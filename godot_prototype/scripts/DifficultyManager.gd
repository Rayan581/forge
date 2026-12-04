class_name DifficultyManager
extends RefCounted

# Preset Profile Enums
enum ProfileTier { NOVICE, INTERMEDIATE, EXPERT, CUSTOM }

# Current Parameters (Continuous Vectors E and M)
# Enemy Vector E: [health, damage, speed, aggro_radius]
# Environmental Vector M: [hazard_density, resource_scarcity]
var current_profile: ProfileTier = ProfileTier.INTERMEDIATE

var enemy_health: float = 60.0        # Range: 20 to 120
var enemy_damage: float = 20.0        # Range: 5 to 50
var enemy_speed: float = 125.0        # Range: 60 to 220
var enemy_aggro: float = 240.0        # Range: 100 to 450
var hazard_density: float = 0.35      # Range: 0.05 to 0.80 (5% to 80%)
var resource_scarcity: float = 0.40   # Range: 0.10 to 0.90 (10% to 90%)

# --- PPO-controlled additions ---
var room_count_target: int = 6        # Range: 5 to 9 (rooms in next generated dungeon)
var enemy_count_scale: float = 1.0    # Range: 0.6 to 1.6 (multiplies per-room enemy counts)
var ranged_enemy_ratio: float = 0.35  # Range: 0.0 to 1.0 (proportion of spawned enemies that are Pyromancers)

# --- Archetype mix (CONTRACT.md section 3; must match the Python implementation) ---
# Order follows Enemy.Archetype: crawler, pyromancer, brute, skirmisher, swarmer.
const ARCHETYPE_LEVELS := [0.00, 0.50, 0.90, 0.70, 0.25]
const STATIC_BASELINE_A7: float = -0.1
var archetype_complexity: float = 0.45  # c in [0, 1]
var archetype_mix: PackedFloat32Array = PackedFloat32Array([0.0834, 0.4245, 0.1097, 0.2073, 0.1751])

## Softmax-based archetype mix for a given 8th action value a7 in [-1, 1].
## p = 0.85 * softmax(-|LEVEL_i - c| / 0.25) + 0.15 / 5, c = (a7 + 1) / 2.
static func compute_archetype_mix(a7: float) -> PackedFloat32Array:
	var c: float = (clampf(a7, -1.0, 1.0) + 1.0) / 2.0
	var n: int = ARCHETYPE_LEVELS.size()
	var e: Array = []
	var total: float = 0.0
	for i in range(n):
		var v: float = exp(-absf(ARCHETYPE_LEVELS[i] - c) / 0.25)
		e.append(v)
		total += v
	var out := PackedFloat32Array()
	for i in range(n):
		out.append(0.85 * (e[i] / total) + 0.15 / float(n))
	return out

## Sets archetype_mix / archetype_complexity / ranged_enemy_ratio from a7.
func set_archetype_from_a7(a7: float) -> void:
	archetype_complexity = (clampf(a7, -1.0, 1.0) + 1.0) / 2.0
	archetype_mix = compute_archetype_mix(a7)
	ranged_enemy_ratio = archetype_mix[Enemy.Archetype.RANGED_PYROMANCER]

## Sets an explicit mix (calibration floors). Complexity is the mix-weighted mean level.
func set_archetype_mix(mix: Array) -> void:
	archetype_mix = PackedFloat32Array(mix)
	var c: float = 0.0
	for i in range(ARCHETYPE_LEVELS.size()):
		c += archetype_mix[i] * ARCHETYPE_LEVELS[i]
	archetype_complexity = c
	ranged_enemy_ratio = archetype_mix[Enemy.Archetype.RANGED_PYROMANCER]

## Samples an archetype index from archetype_mix using u in [0, 1).
func sample_archetype(u: float) -> int:
	var acc: float = 0.0
	for i in range(archetype_mix.size()):
		acc += archetype_mix[i]
		if u < acc:
			return i
	return archetype_mix.size() - 1

# Real-value ranges used to map PPO's normalized [-1, 1] actions onto game parameters.
const PARAM_RANGES = {
	"enemy_health":      {"min": 20.0,  "max": 120.0},
	"enemy_damage":      {"min": 5.0,   "max": 50.0},
	"enemy_speed":       {"min": 60.0,  "max": 220.0},
	"enemy_aggro":       {"min": 100.0, "max": 450.0},
	"hazard_density":    {"min": 0.05,  "max": 0.80},
	"resource_scarcity": {"min": 0.10,  "max": 0.90},
	"room_count":        {"min": 5.0,   "max": 9.0},
}

# Presets matching Section 5 / Proposal Defense specifications
const PRESETS = {
	ProfileTier.NOVICE: {
		"name": "Novice (Casual)",
		"health": 35.0,
		"damage": 10.0,
		"speed": 85.0,
		"aggro": 160.0,
		"hazard": 0.15,
		"scarcity": 0.15,
		"description": "Slow, low-damage adversaries with abundant health drops and minimal traps."
	},
	ProfileTier.INTERMEDIATE: {
		"name": "Intermediate (Standard)",
		"health": 60.0,
		"damage": 20.0,
		"speed": 130.0,
		"aggro": 250.0,
		"hazard": 0.35,
		"scarcity": 0.40,
		"description": "Balanced combat pace with moderate traps and standard resource drops."
	},
	ProfileTier.EXPERT: {
		"name": "Expert (Brutal)",
		"health": 95.0,
		"damage": 35.0,
		"speed": 185.0,
		"aggro": 380.0,
		"hazard": 0.65,
		"scarcity": 0.75,
		"description": "High-velocity aggressive enemies, hazardous traps, and scarce survival drops."
	}
}

# 5-Stage Cold-Start Calibration Sequence (Proposal §5.4 / Table 4.1)
# These levels are not hand-drawn tilemaps; they are procedurally generated dungeons
# with fixed, calibrated difficulty vectors to evaluate the player's baseline capabilities.
const CALIBRATION_LEVELS = {
	1: {
		"title": "Level 1: Novice Initiation",
		"subtitle": "Cold-Start Calibration (1/5) · Pacing & Navigation",
		"rooms": 3,
		"health": 35.0,
		"damage": 10.0,
		"speed": 85.0,
		"aggro": 160.0,
		"hazard": 0.05,
		"scarcity": 0.15,
		"count_scale": 0.7,
		"archetype_mix": [0.70, 0.0, 0.0, 0.0, 0.30],
		"description": "Introductory floor with slow, low-damage adversaries and minimal environmental hazards."
	},
	2: {
		"title": "Level 2: Swarm Reflex",
		"subtitle": "Cold-Start Calibration (2/5) · Melee Combat & Reflexes",
		"rooms": 4,
		"health": 45.0,
		"damage": 14.0,
		"speed": 110.0,
		"aggro": 200.0,
		"hazard": 0.15,
		"scarcity": 0.25,
		"count_scale": 0.9,
		"archetype_mix": [0.50, 0.0, 0.0, 0.0, 0.50],
		"description": "Standard combat encounter testing basic swordplay, evasion, and crowd engagement."
	},
	3: {
		"title": "Level 3: Ranged Evasion & Traps",
		"subtitle": "Cold-Start Calibration (3/5) · Spatial Awareness & Projectiles",
		"rooms": 4,
		"health": 55.0,
		"damage": 18.0,
		"speed": 135.0,
		"aggro": 240.0,
		"hazard": 0.38,
		"scarcity": 0.35,
		"count_scale": 1.0,
		"archetype_mix": [0.0, 0.75, 0.0, 0.25, 0.0],
		"description": "Robed pyromancer casters testing projectile dodge roll evasion and spatial navigation."
	},
	4: {
		"title": "Level 4: Tactical Crucible",
		"subtitle": "Cold-Start Calibration (4/5) · Mixed Attrition & Priority Targeting",
		"rooms": 5,
		"health": 70.0,
		"damage": 24.0,
		"speed": 155.0,
		"aggro": 290.0,
		"hazard": 0.50,
		"scarcity": 0.55,
		"count_scale": 1.15,
		"archetype_mix": [0.25, 0.25, 0.0, 0.30, 0.20],
		"description": "Extended dungeon layout with mixed melee crawlers and ranged pyromancers."
	},
	5: {
		"title": "Level 5: Apex Gauntlet",
		"subtitle": "Cold-Start Calibration (5/5) · Mini-Boss Challenge & Climax",
		"rooms": 5,
		"health": 90.0,
		"damage": 30.0,
		"speed": 175.0,
		"aggro": 350.0,
		"hazard": 0.65,
		"scarcity": 0.70,
		"count_scale": 1.3,
		"archetype_mix": [0.15, 0.25, 0.30, 0.20, 0.10],
		"description": "High-intensity gauntlet with buffed adversaries and multi-caster projectile salvos."
	}
}

# Optional 6th calibration floor ("Apex Trial", score ~86) for players who clear Floor 5 cleanly.
# Floor 5 tops out at 68/100, so without it no player is ever measured on the hardest settings.
# It is DATA ONLY: CR0 / the PPO seed use floors 1-5 (the training simulators calibrate on 5),
# and PPO starts one floor later. Main turns it on per run (begin_apex_trial / reset_run_state).
const APEX_TRIAL_LEVEL: int = 6
const APEX_TRIAL = {
	"title": "Level 6: Apex Trial",
	"subtitle": "Bonus Calibration · You cleared the Gauntlet, now the real test",
	"rooms": 6,
	"health": 110.0,
	"damage": 40.0,
	"speed": 200.0,
	"aggro": 400.0,
	"hazard": 0.75,
	"scarcity": 0.80,
	"count_scale": 1.4,
	"archetype_mix": [0.05, 0.25, 0.35, 0.25, 0.10],
	"description": "Unlocked by a clean Floor 5: elite brutes, fast skirmishers and caster volleys."
}
var apex_trial_enabled: bool = true # feature switch (tests and studies can turn it off)
var apex_trial_active: bool = false # true for this run once Floor 5 was cleared cleanly

## True when Floor 5 was clean enough to unlock the Apex Trial (no death, lost less than max HP).
func qualifies_for_apex_trial(deaths: int, damage_taken: float, player_max_hp: float) -> bool:
	return apex_trial_enabled and not is_baseline_mode() and deaths == 0 and damage_taken < player_max_hp

func begin_apex_trial() -> void:
	apex_trial_active = true

## Call when a new run starts.
func reset_run_state() -> void:
	apex_trial_active = false
	final_boss_active = false
	final_boss_streak = 0
	clear_previous_floor()

# --- Run goal: the Final Boss (supervisor suggestion, 2026-11-30) ---
# Clearing FINAL_BOSS_STREAK ADAPTIVE (PPO) floors in a row whose difficulty score
# (calculate_difficulty_score, 0-100) is at least FINAL_BOSS_SCORE_THRESHOLD summons the Final Boss
# on the next floor (a floor below the threshold resets the streak). The boss fight is the
# last fight of the run: beating it completes the game (victory screen, back to the main menu).
# 65 x 2: the adaptive floors of the 30 Nov playtest peaked at 63-68, so 65 is reachable only by a
# player the policy keeps pushing up, and 2 in a row rules out a single lucky floor.
# Calibration floors never count (Floor 5 = 68; the Apex Trial ~86 is data-only).
# The boss floor is SCRIPTED: no PPO step, no floor row, no rating prompt, so the policy's
# observation, action space and reward, the training data and the Judge are all unchanged.
# ALL boss tuning lives here: raise the multipliers to make the final fight harder later.
const FINAL_BOSS_SCORE_THRESHOLD: int = 65
const FINAL_BOSS_STREAK: int = 2           # cleared adaptive floors in a row at/above the threshold
const FINAL_BOSS_ROOMS: int = 3            # start room, one combat room, boss arena (exit room)
const FINAL_BOSS_HEALTH_MULT: float = 2.5  # boss HP = floor enemy_health x brute x2.0 x this (champion: 1.7)
const FINAL_BOSS_DAMAGE_MULT: float = 1.25 # boss hit = floor enemy_damage x brute x1.4 x this (champion: 1.25)
const FINAL_BOSS_SCALE: float = 1.6        # sprite/body size (champion: 1.28)
const FINAL_BOSS_ESCORTS: bool = true      # false = the boss arena holds only the boss
var final_boss_enabled: bool = true # feature switch (tests and studies can turn it off)
var final_boss_active: bool = false # true while this run's Final Boss floor is being played
var final_boss_streak: int = 0      # adaptive floors cleared in a row at/above the threshold

## Main calls this for every cleared floor. Returns true when it completes the goal (Final Boss next).
func note_floor_for_final_boss(level_num: int, score: int) -> bool:
	if not final_boss_enabled or final_boss_active or is_baseline_mode() or is_in_calibration(level_num):
		return false
	final_boss_streak = final_boss_streak + 1 if score >= FINAL_BOSS_SCORE_THRESHOLD else 0
	return final_boss_streak >= FINAL_BOSS_STREAK

## The next floor is the boss floor. It keeps the cleared floor's enemy settings, in a short layout.
func begin_final_boss() -> void:
	final_boss_active = true
	room_count_target = FINAL_BOSS_ROOMS

func last_calibration_level() -> int:
	return APEX_TRIAL_LEVEL if apex_trial_active else 5

func is_in_calibration(level_num: int) -> bool:
	# The static and BSP baselines have no calibration phase and no PPO phase.
	if static_baseline_mode or bsp_baseline_mode:
		return false
	return level_num >= 1 and level_num <= last_calibration_level()

# --- Static non-adaptive roguelike baseline (comparison condition) ---
# When enabled, PPO adaptation and cold-start calibration are bypassed. Enemy
# health and damage grow by a fixed 8 % of their Intermediate-preset value for
# every floor after Floor 1; all other parameters stay at the Intermediate preset.
const STATIC_STEP: float = 0.08
var static_baseline_mode: bool = false

func static_scale(level_num: int) -> float:
	return 1.0 + STATIC_STEP * float(maxi(level_num - 1, 0))

func apply_static_baseline(level_num: int) -> void:
	var p = PRESETS[ProfileTier.INTERMEDIATE]
	var f: float = static_scale(level_num)
	current_profile = ProfileTier.CUSTOM
	enemy_health = p.health * f
	enemy_damage = p.damage * f
	enemy_speed = p.speed
	enemy_aggro = p.aggro
	hazard_density = p.hazard
	resource_scarcity = p.scarcity
	set_archetype_from_a7(STATIC_BASELINE_A7)  # fixed c = 0.45 on every floor
	room_count_target = 6
	enemy_count_scale = 1.0

# --- BSP non-adaptive baseline (comparison condition "Baseline A") ---
# Layouts come from BSPGenerator.gd instead of the random-walk generator, and every floor uses the
# fixed Intermediate preset (no calibration, no PPO, no +8 % growth). The room count is whatever the
# BSP tree produces (5-9), so room_count_target is set from the generated layout by Main.
var bsp_baseline_mode: bool = false

const GENERATOR_FORGE: String = "forge"
const GENERATOR_STATIC: String = "static"
const GENERATOR_BSP: String = "bsp"

## "forge" (calibration + PPO), "static" (+8 %/floor) or "bsp" (BSP layouts, fixed Intermediate).
func generator_mode() -> String:
	if bsp_baseline_mode:
		return GENERATOR_BSP
	if static_baseline_mode:
		return GENERATOR_STATIC
	return GENERATOR_FORGE

## Switch the condition. The modes are exclusive; unknown names fall back to "forge".
func set_generator_mode(mode: String) -> void:
	static_baseline_mode = mode == GENERATOR_STATIC
	bsp_baseline_mode = mode == GENERATOR_BSP

## True for the two non-adaptive comparison conditions.
func is_baseline_mode() -> bool:
	return static_baseline_mode or bsp_baseline_mode

## Layout algorithm DungeonGenerator should use for this condition.
func layout_mode() -> String:
	return GENERATOR_BSP if bsp_baseline_mode else GENERATOR_FORGE

func apply_bsp_baseline(_level_num: int) -> void:
	var p = PRESETS[ProfileTier.INTERMEDIATE]
	current_profile = ProfileTier.CUSTOM
	enemy_health = p.health
	enemy_damage = p.damage
	enemy_speed = p.speed
	enemy_aggro = p.aggro
	hazard_density = p.hazard
	resource_scarcity = p.scarcity
	set_archetype_from_a7(STATIC_BASELINE_A7)  # same fixed mix as the static baseline (c = 0.45)
	enemy_count_scale = 1.0

## Applies the per-floor settings of the active baseline (static or BSP). No-op in FORGE mode.
func apply_baseline(level_num: int) -> void:
	if bsp_baseline_mode:
		apply_bsp_baseline(level_num)
	elif static_baseline_mode:
		apply_static_baseline(level_num)

func apply_calibration_level(level_num: int) -> Dictionary:
	var cal_table: Dictionary = CALIBRATION_LEVELS
	if level_num == APEX_TRIAL_LEVEL and apex_trial_active:
		cal_table = {APEX_TRIAL_LEVEL: APEX_TRIAL}
	if cal_table.has(level_num):
		var cal = cal_table[level_num]
		current_profile = ProfileTier.CUSTOM
		enemy_health = cal.health
		enemy_damage = cal.damage
		enemy_speed = cal.speed
		enemy_aggro = cal.aggro
		hazard_density = cal.hazard
		resource_scarcity = cal.scarcity
		room_count_target = cal.rooms
		enemy_count_scale = cal.count_scale
		set_archetype_mix(cal.archetype_mix)  # also derives ranged_enemy_ratio = p[pyromancer]
		archetype_complexity = clampf(archetype_complexity, 0.0, 1.0)
		return cal
	return {}

func apply_preset(tier: ProfileTier) -> void:
	current_profile = tier
	if tier in PRESETS:
		var p = PRESETS[tier]
		enemy_health = p.health
		enemy_damage = p.damage
		enemy_speed = p.speed
		enemy_aggro = p.aggro
		hazard_density = p.hazard
		resource_scarcity = p.scarcity
		# Presets have no explicit mix: derive complexity from their predicted difficulty score.
		set_archetype_from_a7(2.0 * float(calculate_difficulty_score().score) / 100.0 - 1.0)

# --- PPO integration ---

func _normalize(value: float, key: String) -> float:
	var r = PARAM_RANGES[key]
	return clampf((value - r.min) / (r.max - r.min), 0.0, 1.0)

func _denormalize(action_val: float, key: String) -> float:
	var t = (clampf(action_val, -1.0, 1.0) + 1.0) / 2.0
	var r = PARAM_RANGES[key]
	return r.min + t * (r.max - r.min)

## Builds the 8-dim observation vector fed to the PPO policy at the end of each level.
## All values are normalized to roughly [0, 1] so the trained network sees consistent inputs.
func build_observation(completion_time_sec: float, deaths_this_level: int, damage_taken_this_level: float, player_max_health: float, level_num: int) -> PackedFloat32Array:
	var target_time = 45.0 # seconds — the "ideal pace" the policy was trained around
	var norm_time = clampf(completion_time_sec / (target_time * 2.0), 0.0, 1.0)
	var norm_deaths = clampf(float(deaths_this_level) / 3.0, 0.0, 1.0)
	var norm_dmg_ratio = clampf(damage_taken_this_level / maxf(1.0, player_max_health), 0.0, 1.0)
	var norm_hp = _normalize(enemy_health, "enemy_health")
	var norm_dmg = _normalize(enemy_damage, "enemy_damage")
	var norm_haz = _normalize(hazard_density, "hazard_density")
	var norm_rooms = _normalize(float(room_count_target), "room_count")
	var norm_level = clampf(float(level_num) / 10.0, 0.0, 1.0)

	return PackedFloat32Array([
		norm_time, norm_deaths, norm_dmg_ratio,
		norm_hp, norm_dmg, norm_haz, norm_rooms, norm_level
	])

## Builds the initial observation vector s₀ seeded by the composite 5-level CR₀ baseline.
## Ensures the entire calibration history directly guides the neural PPO policy for Floor 6+.
func build_observation_from_cr0(cr0_profile: Dictionary, level_num: int = 6) -> PackedFloat32Array:
	# Use the calibration averages expressed on the training observation scales
	# (see TelemetryLogger.compute_cr0_baseline). The CR0 score itself is a
	# human-readable summary and is not an input of the trained policy.
	var norm_time = cr0_profile.get("obs_time", 0.5)
	var norm_deaths = cr0_profile.get("obs_deaths", 0.0)
	var norm_dmg_ratio = cr0_profile.get("obs_dmg_ratio", 0.3)
	var norm_hp = _normalize(enemy_health, "enemy_health")
	var norm_dmg = _normalize(enemy_damage, "enemy_damage")
	var norm_haz = _normalize(hazard_density, "hazard_density")
	var norm_rooms = _normalize(float(room_count_target), "room_count")
	var norm_level = clampf(float(level_num) / 10.0, 0.0, 1.0)

	return PackedFloat32Array([
		norm_time, norm_deaths, norm_dmg_ratio,
		norm_hp, norm_dmg, norm_haz, norm_rooms, norm_level
	])

## Applies the continuous action vector output by the PPO policy.
## action = [enemy_health, enemy_damage, enemy_speed, enemy_aggro,
##           hazard_density, resource_scarcity, room_count, archetype_complexity]  (each in [-1, 1])
## A legacy 7-dim vector (old weights) is accepted: a7 = 2 * difficulty_score / 100 - 1.
func apply_ppo_action(action: PackedFloat32Array) -> void:
	if action.size() < 7:
		push_warning("[DifficultyManager] PPO action vector too short, ignoring.")
		return
	current_profile = ProfileTier.CUSTOM
	enemy_health = _denormalize(action[0], "enemy_health")
	enemy_damage = _denormalize(action[1], "enemy_damage")
	enemy_speed = _denormalize(action[2], "enemy_speed")
	enemy_aggro = _denormalize(action[3], "enemy_aggro")
	hazard_density = _denormalize(action[4], "hazard_density")
	resource_scarcity = _denormalize(action[5], "resource_scarcity")
	room_count_target = int(round(_denormalize(action[6], "room_count")))

	var a7: float
	if action.size() >= 8:
		a7 = action[7]
	else:
		# Legacy 7-output policy: derive complexity from the predicted difficulty score.
		var ppo_challenge: float = calculate_difficulty_score().score / 100.0
		a7 = 2.0 * ppo_challenge - 1.0
	set_archetype_from_a7(a7)
	# More enemies on harder PPO floors (before: always 1.0, so no adaptive floor ever had the
	# crowd of Floor 4-5). Same rule in ml/sim_v2.py adaptive_count_scale (keep them identical).
	enemy_count_scale = adaptive_count_scale(calculate_difficulty_score().score)

## Enemy count multiplier of a PPO floor from its 0-100 score: 1.0 up to 40, rising linearly to
## 1.3 at 70 and above (1.3 = Floor 5, the largest count the recorded players have faced).
const COUNT_SCALE_START: float = 40.0
const COUNT_SCALE_FULL: float = 70.0
const COUNT_SCALE_MAX: float = 1.3
static func adaptive_count_scale(score: float) -> float:
	var t: float = clampf((score - COUNT_SCALE_START) / (COUNT_SCALE_FULL - COUNT_SCALE_START), 0.0, 1.0)
	return 1.0 + (COUNT_SCALE_MAX - 1.0) * t

## Exit-room champion (buffed brute): Floor 5 / Apex Trial (enemy health >= 85) as before, and now
## also any FORGE floor scoring >= 60 (before, PPO floors never reached 85 health, so no champion).
const CHAMPION_MIN_SCORE: int = 60
func champion_enabled() -> bool:
	if enemy_health >= 85.0:
		return true
	return not is_baseline_mode() and calculate_difficulty_score().score >= CHAMPION_MIN_SCORE

# ---------------------------------------------------------------------------------------------
# The Judge (2026-11-29): ridge regression on the players' 1-5 ratings (ml_spike/judge/ridge_judge.py,
# winner of the Judge benchmark in ml/runs/judge_benchmark). It predicts how hard the CURRENT
# settings will feel for this player, using the previous floor's outcome as context, and explains
# the prediction with exact per-feature contributions. If res://ai/judge_ridge.json is missing or
# invalid, the old hand formula below is used instead (linearly rescaled onto the rating scale).
#
# calculate_difficulty_score() stays the old 0-100 formula ON PURPOSE: it drives game rules tuned
# on it (count scale, champion, calibration labels, legacy a7) and the Judge's own
# prev_difficulty_score input, so changing it would change the game and break the model's input.
# ---------------------------------------------------------------------------------------------
const JudgeModelScript = preload("res://scripts/JudgeModel.gd")
const JUDGE_MODEL_PATH: String = "res://ai/judge_ridge.json"
## Old formula -> rating scale when there is no model file: clamp(A * score / 100 + B, 0, 1).
## Same fit as the export's fallback_formula (150 rated floors, 6 players, 2026-11-29).
const FORMULA_FALLBACK_A: float = 1.3008
const FORMULA_FALLBACK_B: float = -0.0546
var judge_enabled: bool = true # tests / studies can force the formula fallback
var judge_model = null # JudgeModel, loaded on first use
var _judge_load_tried: bool = false
## Outcome of the previous floor of this run ({} on the first floor): time, deaths, dmg_frac,
## rooms, score (the old 0-100 formula of that floor's settings).
var prev_floor_context: Dictionary = {}

func _ensure_judge() -> void:
	if _judge_load_tried:
		return
	_judge_load_tried = true
	var m = JudgeModelScript.new()
	if m.load_model(JUDGE_MODEL_PATH):
		judge_model = m
		print("[DifficultyManager] Judge loaded: ridge on %s rated floors (%s)" % [
			str(m.meta.get("counts", {}).get("rows_rated", "?")), JUDGE_MODEL_PATH])

## Uses an already loaded model (tests) instead of the file.
func set_judge_model(m) -> void:
	judge_model = m
	_judge_load_tried = true

func judge_active() -> bool:
	if not judge_enabled:
		return false
	_ensure_judge()
	return judge_model != null and judge_model.loaded

## Main calls this when a floor ends, so the next floor's prediction knows how it went.
func set_previous_floor(completion_time_sec: float, deaths: int, damage_taken: float, player_max_hp: float, rooms: int, score: float) -> void:
	var hp: float = player_max_hp if player_max_hp > 0.0 else 100.0
	prev_floor_context = {
		"time_per_room": completion_time_sec / maxf(float(rooms), 1.0),
		"deaths": float(deaths),
		"dmg_frac": damage_taken / hp,
		"score": score,
	}

func clear_previous_floor() -> void:
	prev_floor_context = {}

## The Judge's 18 inputs for the current settings, in JudgeModel.FEATURES order (NAN = missing).
func judge_features() -> Array:
	var x: Array = [enemy_health, enemy_damage, enemy_speed, enemy_aggro, hazard_density,
		resource_scarcity, float(room_count_target), archetype_complexity]
	for a in range(5):
		x.append(float(archetype_mix[a]) if archetype_mix.size() > a else 0.0)
	x.append(enemy_count_scale)
	if prev_floor_context.is_empty():
		x.append_array([NAN, NAN, NAN, NAN])
	else:
		x.append_array([prev_floor_context.time_per_room, prev_floor_context.deaths,
			prev_floor_context.dmg_frac, prev_floor_context.score])
	return x

static func judge_tier_label(stars: float) -> String:
	if stars < 2.0:
		return "Accessible / Easy"
	elif stars < 3.0:
		return "Balanced / Moderate"
	elif stars < 4.0:
		return "Intense / Challenging"
	return "Brutal / Hardcore"

## The Judge's prediction for the current settings.
## {source: "ridge" | "formula", difficulty: 0-1, stars: 1-5, score: 0-100, label, drivers:
##  [{name, stars (signed contribution), pct}], formula_score: old 0-100 score, first_floor, ood}
func judge_report() -> Dictionary:
	var formula := calculate_difficulty_score()
	var rep := {"formula_score": formula.score, "first_floor": prev_floor_context.is_empty(), "ood": 0.0}
	if judge_active():
		var x := judge_features()
		var d: float = judge_model.predict(x)
		var contrib: Dictionary = judge_model.contributions(x)
		var total := 0.0
		for k in contrib:
			total += absf(contrib[k])
		total = maxf(total, 1e-6)
		var drivers: Array = []
		for k in contrib:
			drivers.append({"name": JudgeModelScript.DISPLAY_NAMES.get(k, k), "key": k,
				"stars": 4.0 * contrib[k], "pct": int(round(100.0 * absf(contrib[k]) / total))})
		drivers.sort_custom(func(a, b): return absf(a.stars) > absf(b.stars))
		rep.merge({"source": "ridge", "difficulty": d, "drivers": drivers, "ood": judge_model.ood_fraction(x)})
	else:
		var d2: float = clampf(FORMULA_FALLBACK_A * float(formula.score) / 100.0 + FORMULA_FALLBACK_B, 0.0, 1.0)
		rep.merge({"source": "formula", "difficulty": d2, "drivers": formula.drivers})
	rep["stars"] = 1.0 + 4.0 * float(rep.difficulty)
	rep["score"] = int(round(100.0 * float(rep.difficulty)))
	rep["label"] = judge_tier_label(rep.stars)
	return rep

# Calculates a 0-100 predicted difficulty score (the OLD hand formula; see the Judge section above)
func calculate_difficulty_score() -> Dictionary:
	# Normalize features between 0.0 and 1.0
	var norm_hp = clampf((enemy_health - 20.0) / 100.0, 0.0, 1.0)
	var norm_dmg = clampf((enemy_damage - 5.0) / 45.0, 0.0, 1.0)
	var norm_spd = clampf((enemy_speed - 60.0) / 160.0, 0.0, 1.0)
	var norm_aggro = clampf((enemy_aggro - 100.0) / 350.0, 0.0, 1.0)
	var norm_haz = clampf((hazard_density - 0.05) / 0.75, 0.0, 1.0)
	var norm_scarcity = clampf((resource_scarcity - 0.10) / 0.80, 0.0, 1.0)
	
	# Weighted linear model simulating auxiliary difficulty regressor
	var w_dmg = 0.28
	var w_hp = 0.22
	var w_spd = 0.18
	var w_aggro = 0.14
	var w_haz = 0.10
	var w_scarcity = 0.08
	# Archetype complexity is NOT part of the score: test_static_baseline/test_cold_start and the
	# calibration difficulty labels depend on it, and the legacy-7 fallback derives a7 FROM this
	# score (using it here would be circular). It is shown separately (DefenseOverlay).
	
	var raw_score = (
		norm_dmg * w_dmg +
		norm_hp * w_hp +
		norm_spd * w_spd +
		norm_aggro * w_aggro +
		norm_haz * w_haz +
		norm_scarcity * w_scarcity
	)
	
	var score_100 = int(round(raw_score * 100.0))
	var tier_label = "Balanced"
	if score_100 < 35:
		tier_label = "Accessible / Easy"
	elif score_100 < 60:
		tier_label = "Balanced / Moderate"
	elif score_100 < 80:
		tier_label = "Intense / Challenging"
	else:
		tier_label = "Brutal / Hardcore"
		
	# Feature contributions (SHAP-style attribution percentages)
	var total_contrib = (
		norm_dmg * w_dmg + norm_hp * w_hp + norm_spd * w_spd +
		norm_aggro * w_aggro + norm_haz * w_haz + norm_scarcity * w_scarcity
	)
	if total_contrib <= 0.001:
		total_contrib = 1.0
		
	var drivers = [
		{"name": "Enemy Damage", "pct": int(round((norm_dmg * w_dmg / total_contrib) * 100.0))},
		{"name": "Enemy Health", "pct": int(round((norm_hp * w_hp / total_contrib) * 100.0))},
		{"name": "Enemy Velocity", "pct": int(round((norm_spd * w_spd / total_contrib) * 100.0))},
		{"name": "Aggro Radius", "pct": int(round((norm_aggro * w_aggro / total_contrib) * 100.0))},
		{"name": "Hazard Density", "pct": int(round((norm_haz * w_haz / total_contrib) * 100.0))},
		{"name": "Resource Scarcity", "pct": int(round((norm_scarcity * w_scarcity / total_contrib) * 100.0))}
	]
	drivers.sort_custom(func(a, b): return a.pct > b.pct)
	
	return {
		"score": score_100,
		"label": tier_label,
		"drivers": drivers
	}
