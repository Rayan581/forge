class_name JudgeModel
extends RefCounted

## The Judge in the game: ridge regression on the players' own 1-5 floor ratings, exported by
## ml_spike/judge/ridge_judge.py to res://ai/judge_ridge.json (model_type "ridge_linear_v1").
## Pure GDScript, no runtime library: one weighted sum.
##
##   x (18 Judge features, NAN = missing) -> fill missing with the training median,
##     append one 1/0 "missing" indicator per feature listed in missing_indicators
##   z = (x - scaler_mean) / scaler_scale
##   difficulty = clamp(intercept + sum(coef_standardised * z), 0, 1)     stars = 1 + 4 * difficulty
##
## Explanations: contribution_j = coef_j * z_j is the exact SHAP value of a linear model against
## the mean training floor, so prediction = intercept + sum(contributions). The "missing" indicator
## columns are summed into one "first_floor" entry.
##
## The same numbers are recomputed in Python (RidgeJudge); ml_spike/tests/test_ridge_judge.py checks
## the formula against scikit-learn.

const MODEL_TYPE := "ridge_linear_v1"
const FIRST_FLOOR := "first_floor"

## Feature order (ml_spike.judge.common.FEATURES). The JSON must list the same names.
const FEATURES := [
	"enemy_health", "enemy_damage", "enemy_speed", "enemy_aggro", "hazard_density",
	"resource_scarcity", "room_count", "archetype_complexity", "archetype_mix_0",
	"archetype_mix_1", "archetype_mix_2", "archetype_mix_3", "archetype_mix_4",
	"enemy_count_scale", "prev_time_per_room", "prev_deaths", "prev_damage_frac",
	"prev_difficulty_score",
]
const N_SETTING_FEATURES := 14
## The Judge only saw 0-3 deaths on the previous floor. It is linear, so 10 deaths would add about
## +2 stars on their own; the input is capped here (same cap in ml_spike/judge/ridge_judge.py).
const PREV_DEATHS_CAP := 3.5

## Short names for the HUD driver list.
const DISPLAY_NAMES := {
	"enemy_health": "Enemy Health", "enemy_damage": "Enemy Damage", "enemy_speed": "Enemy Velocity",
	"enemy_aggro": "Aggro Radius", "hazard_density": "Hazard Density",
	"resource_scarcity": "Resource Scarcity", "room_count": "Room Count",
	"archetype_complexity": "Enemy Variety", "archetype_mix_0": "Crawler Share",
	"archetype_mix_1": "Pyromancer Share", "archetype_mix_2": "Brute Share",
	"archetype_mix_3": "Skirmisher Share", "archetype_mix_4": "Swarmer Share",
	"enemy_count_scale": "Enemy Count", "prev_time_per_room": "Last Floor Pace",
	"prev_deaths": "Last Floor Deaths", "prev_damage_frac": "Last Floor Damage",
	"prev_difficulty_score": "Last Floor Settings", "first_floor": "First Floor",
}

var loaded: bool = false
var path: String = ""
var meta: Dictionary = {}
var medians: PackedFloat64Array = PackedFloat64Array()
var indicator_idx: PackedInt32Array = PackedInt32Array()
var mean: PackedFloat64Array = PackedFloat64Array()
var scale: PackedFloat64Array = PackedFloat64Array()
var coef: PackedFloat64Array = PackedFloat64Array()
var intercept: float = 0.0
var range_lo: PackedFloat64Array = PackedFloat64Array()
var range_hi: PackedFloat64Array = PackedFloat64Array()

func load_model(p_path: String) -> bool:
	loaded = false
	path = p_path
	if not FileAccess.file_exists(p_path):
		push_warning("[JudgeModel] %s not found -- the old difficulty formula is used instead." % p_path)
		return false
	var f := FileAccess.open(p_path, FileAccess.READ)
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	f.close()
	if err != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_warning("[JudgeModel] %s is not valid JSON -- using the old formula." % p_path)
		return false
	return load_from_dict(json.data)

func load_from_dict(d: Dictionary) -> bool:
	loaded = false
	if str(d.get("model_type", "")) != MODEL_TYPE:
		push_warning("[JudgeModel] unknown model_type %s -- using the old formula." % str(d.get("model_type")))
		return false
	var feats: Array = d.get("features", [])
	if feats.size() != FEATURES.size():
		push_warning("[JudgeModel] feature count %d != %d -- using the old formula." % [feats.size(), FEATURES.size()])
		return false
	for i in range(FEATURES.size()):
		if str(feats[i]) != FEATURES[i]:
			push_warning("[JudgeModel] feature %d is %s, expected %s -- using the old formula." % [i, feats[i], FEATURES[i]])
			return false
	medians = PackedFloat64Array(d.get("impute_median", []))
	mean = PackedFloat64Array(d.get("scaler_mean", []))
	scale = PackedFloat64Array(d.get("scaler_scale", []))
	coef = PackedFloat64Array(d.get("coef_standardised", []))
	intercept = float(d.get("intercept", 0.0))
	indicator_idx = PackedInt32Array()
	for name in d.get("missing_indicators", []):
		indicator_idx.append(FEATURES.find(str(name)))
	var n_cols := FEATURES.size() + indicator_idx.size()
	if medians.size() != FEATURES.size() or mean.size() != n_cols or scale.size() != n_cols or coef.size() != n_cols or indicator_idx.has(-1):
		push_warning("[JudgeModel] inconsistent array sizes in the model file -- using the old formula.")
		return false
	range_lo = PackedFloat64Array()
	range_hi = PackedFloat64Array()
	var fr: Dictionary = d.get("feature_range", {})
	for fname in FEATURES:
		var r = fr.get(fname, {})
		var lo = r.get("lo") if r is Dictionary else null
		var hi = r.get("hi") if r is Dictionary else null
		range_lo.append(-INF if lo == null else float(lo))
		range_hi.append(INF if hi == null else float(hi))
	meta = d
	loaded = true
	return true

## Standardised columns for one floor (length 18 + number of indicators).
func standardise(x: Array) -> PackedFloat64Array:
	var z := PackedFloat64Array()
	var n := FEATURES.size()
	z.resize(n + indicator_idx.size())
	for i in range(n):
		var v: float = float(x[i]) if i < x.size() and x[i] != null else NAN
		if is_nan(v):
			v = medians[i]
		if FEATURES[i] == "prev_deaths":
			v = minf(v, PREV_DEATHS_CAP)
		z[i] = (v - mean[i]) / scale[i]
	for k in range(indicator_idx.size()):
		var j: int = indicator_idx[k]
		var miss: float = 1.0 if (j >= x.size() or x[j] == null or is_nan(float(x[j]))) else 0.0
		z[n + k] = (miss - mean[n + k]) / scale[n + k]
	return z

## Predicted difficulty in [0, 1] = (rating - 1) / 4.
func predict(x: Array) -> float:
	var z := standardise(x)
	var s := intercept
	for i in range(z.size()):
		s += coef[i] * z[i]
	return clampf(s, 0.0, 1.0)

## {feature_name: contribution in 0-1 difficulty units}; indicators summed into "first_floor".
func contributions(x: Array) -> Dictionary:
	var z := standardise(x)
	var n := FEATURES.size()
	var out := {}
	for i in range(n):
		out[FEATURES[i]] = coef[i] * z[i]
	var ff := 0.0
	for k in range(indicator_idx.size()):
		ff += coef[n + k] * z[n + k]
	out[FIRST_FLOOR] = ff
	return out

## Share of the 14 setting features outside the range the Judge was trained on (0 = all inside).
func ood_fraction(x: Array) -> float:
	var outside := 0
	for i in range(N_SETTING_FEATURES):
		var v := float(x[i])
		if v < range_lo[i] - 1e-9 or v > range_hi[i] + 1e-9:
			outside += 1
	return float(outside) / float(N_SETTING_FEATURES)
