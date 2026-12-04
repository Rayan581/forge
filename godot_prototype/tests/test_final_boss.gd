# tests/test_final_boss.gd
# Checks the run goal (supervisor suggestion, 2026-11-30): FINAL_BOSS_STREAK cleared adaptive floors
# in a row at/above FINAL_BOSS_SCORE_THRESHOLD summon the Final Boss; calibration floors and the
# baselines never count; a floor below the threshold resets the streak; a new run resets everything;
# the boss floor uses a short layout and does not change the PPO observation size.
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_final_boss.gd
extends SceneTree

var failures: Array[String] = []
var checks: int = 0

func _ok(label: String, cond: bool) -> void:
	checks += 1
	if not cond:
		failures.append(label)

func _init() -> void:
	var DM = load("res://scripts/DifficultyManager.gd")
	var T: int = DM.FINAL_BOSS_SCORE_THRESHOLD
	var N: int = DM.FINAL_BOSS_STREAK
	_ok("threshold is 65", T == 65)
	_ok("streak is 2", N == 2)

	var dm = DM.new()
	# Calibration floors (1-5) never count, even at a high score
	for f in range(1, 6):
		_ok("calibration floor %d does not count" % f, not dm.note_floor_for_final_boss(f, 99))
	_ok("no streak from calibration", dm.final_boss_streak == 0)
	# Apex Trial (Floor 6 as calibration) does not count either
	dm.begin_apex_trial()
	_ok("Apex Trial floor does not count", not dm.note_floor_for_final_boss(6, 99))
	dm.reset_run_state()

	# Adaptive floors: below / at threshold, reset, then N in a row
	_ok("one floor at threshold is not enough", not dm.note_floor_for_final_boss(6, T))
	_ok("a floor below resets the streak", not dm.note_floor_for_final_boss(7, T - 1) and dm.final_boss_streak == 0)
	var got := false
	for k in range(N):
		got = dm.note_floor_for_final_boss(8 + k, T + 2)
	_ok("%d floors in a row reach the goal" % N, got)

	# Boss floor
	dm.begin_final_boss()
	_ok("boss floor active", dm.final_boss_active)
	_ok("boss floor uses a short layout", dm.room_count_target == DM.FINAL_BOSS_ROOMS)
	_ok("boss floor does not re-trigger", not dm.note_floor_for_final_boss(20, 99))
	var obs: PackedFloat32Array = dm.build_observation(40.0, 0, 10.0, 100.0, 10)
	_ok("PPO observation still 8-dim", obs.size() == 8)

	# New run resets the goal
	dm.reset_run_state()
	_ok("new run clears the boss", not dm.final_boss_active and dm.final_boss_streak == 0)

	# Baselines and the feature switch never trigger it
	var st = DM.new()
	st.set_generator_mode("static")
	for k in range(N + 1):
		_ok("static baseline floor %d does not count" % (k + 1), not st.note_floor_for_final_boss(k + 1, 99))
	var off = DM.new()
	off.final_boss_enabled = false
	for k in range(N + 1):
		_ok("switched off: floor %d does not count" % (7 + k), not off.note_floor_for_final_boss(7 + k, 99))

	var expected := 2 + 5 + 1 + 1 + 2 + 1 + 4 + 1 + (N + 1) * 2
	if checks != expected:
		failures.append("ran %d checks, expected %d (script error?)" % [checks, expected])
	if failures.is_empty():
		print("[FORGE TEST] final boss goal: PASS (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("[FORGE TEST] FAIL: " + f)
		quit(1)
