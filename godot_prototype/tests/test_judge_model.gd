# tests/test_judge_model.gd
# The in-game Judge (ridge on player ratings, 2026-11-29):
#   (1) res://ai/judge_ridge.json loads and JudgeModel.gd reproduces the Python predictions stored
#       in the file's "examples" (written by ml_spike/judge/ridge_judge.py) to 1e-6,
#   (2) contributions are additive: intercept + sum = prediction (before clipping),
#   (3) DifficultyManager.judge_report() uses the model, reads the previous-floor context and
#       falls back to the old formula when the Judge is switched off or the file is missing,
#   (4) calculate_difficulty_score() (game rules) is unchanged.
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_judge_model.gd
extends SceneTree

var failures: Array[String] = []
var checks: int = 0

func _ok(label: String, cond: bool) -> void:
	checks += 1
	if not cond:
		failures.append(label)

func _near(label: String, got: float, want: float, tol: float = 1e-6) -> void:
	_ok("%s (got %.6f, want %.6f)" % [label, got, want], absf(got - want) < tol)

func _init() -> void:
	var JM = load("res://scripts/JudgeModel.gd")
	var m = JM.new()
	_ok("judge_ridge.json loads", m.load_model("res://ai/judge_ridge.json"))
	if m.loaded:
		# (1) parity with Python
		var ex: Array = m.meta.get("examples", [])
		_ok("file has parity examples", ex.size() >= 3)
		for i in range(ex.size()):
			var x: Array = ex[i].x
			_near("example %d prediction" % i, m.predict(x), float(ex[i].difficulty))
			var c: Dictionary = m.contributions(x)
			_near("example %d first-floor contribution" % i, c[JM.FIRST_FLOOR], float(ex[i].first_floor_contribution))
			# (2) additivity
			var s: float = m.intercept
			for k in c:
				s += c[k]
			_near("example %d additive" % i, clampf(s, 0.0, 1.0), float(ex[i].difficulty))
		# the previous-floor death count is capped (the Judge only saw 0-3): 10 deaths == 3.5 deaths
		var xd: Array = ex[ex.size() - 1].x.duplicate()
		xd[15] = 3.5
		var p35: float = m.predict(xd)
		xd[15] = 10.0
		_near("10 deaths read as the 3.5 cap", m.predict(xd), p35)
		# a broken file is refused (wrong feature order)
		var bad: Dictionary = m.meta.duplicate(true)
		var f: Array = bad.features
		var tmp = f[0]
		f[0] = f[1]
		f[1] = tmp
		_ok("wrong feature order refused", not JM.new().load_from_dict(bad))

	# (3) DifficultyManager integration
	var DM = load("res://scripts/DifficultyManager.gd")
	var dm = DM.new()
	dm.apply_calibration_level(3)
	var r1: Dictionary = dm.judge_report()
	_ok("report source is ridge (got %s)" % r1.source, r1.source == "ridge")
	_ok("first floor flagged", r1.first_floor)
	_ok("stars in 1..5 (got %.2f)" % r1.stars, r1.stars >= 1.0 and r1.stars <= 5.0)
	_ok("drivers carry signed stars", r1.drivers.size() > 0 and r1.drivers[0].has("stars"))
	var x1: Array = dm.judge_features()
	_ok("18 features", x1.size() == 18)
	_ok("context missing on the first floor", is_nan(float(x1[14])))
	dm.set_previous_floor(60.0, 2, 80.0, 100.0, 6, 40.0)
	var x2: Array = dm.judge_features()
	_near("prev time per room", float(x2[14]), 10.0)
	_near("prev deaths", float(x2[15]), 2.0)
	_near("prev damage fraction", float(x2[16]), 0.8)
	_near("prev score", float(x2[17]), 40.0)
	var r2: Dictionary = dm.judge_report()
	_ok("context clears the first-floor flag", not r2.first_floor)
	_ok("context changes the prediction", absf(r2.difficulty - r1.difficulty) > 1e-6)
	dm.reset_run_state()
	_ok("new run clears the context", dm.prev_floor_context.is_empty())
	# fallback: Judge off -> old formula on the rating scale
	dm.judge_enabled = false
	var r3: Dictionary = dm.judge_report()
	_ok("fallback source is formula", r3.source == "formula")
	var want: float = clampf(DM.FORMULA_FALLBACK_A * float(r3.formula_score) / 100.0 + DM.FORMULA_FALLBACK_B, 0.0, 1.0)
	_near("fallback value", r3.difficulty, want)
	# fallback: model file missing
	var dm2 = DM.new()
	var missing = JM.new()
	missing.load_model("res://ai/does_not_exist.json")
	dm2.set_judge_model(missing)
	_ok("missing file -> formula", dm2.judge_report().source == "formula")
	# the shipped fallback constants match the exported calibration
	if m.loaded:
		var fb: Dictionary = m.meta.get("fallback_formula", {})
		_near("fallback a matches export", DM.FORMULA_FALLBACK_A, float(fb.get("a", 0.0)), 1e-3)
		_near("fallback b matches export", DM.FORMULA_FALLBACK_B, float(fb.get("b", 0.0)), 1e-3)

	# (4) the game-rule score is still the old formula: Floor 5 settings score 68
	dm.apply_calibration_level(5)
	_ok("old formula unchanged (Floor 5 = %d)" % dm.calculate_difficulty_score().score, dm.calculate_difficulty_score().score == 68)

	if failures.is_empty():
		print("[FORGE TEST] test_judge_model: PASS (%d checks)" % checks)
		quit(0)
	else:
		for f2 in failures:
			printerr("[FORGE TEST] FAIL ", f2)
		print("[FORGE TEST] test_judge_model: FAIL (%d of %d)" % [failures.size(), checks])
		quit(1)
