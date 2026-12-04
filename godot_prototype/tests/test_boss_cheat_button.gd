# tests/test_boss_cheat_button.gd
# The Defense Panel's dev button "Start Final Boss" builds the boss floor at once (one boss, short
# layout), also during calibration, and does nothing twice or in the tutorial.
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_boss_cheat_button.gd
extends SceneTree

const TAG := "test_bosscheat"
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	_run()

func _eq(label: String, got: Variant, want: Variant) -> void:
	checks += 1
	if str(got) != str(want):
		failures.append("%s: got %s, expected %s" % [label, str(got), str(want)])

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _cleanup() -> void:
	for n in ["%s_settings.cfg", "%s_tel.json", "%s_tel.db", "%s_install.txt"]:
		var p := ProjectSettings.globalize_path("user://" + (n % TAG))
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

func _ok(label: String, cond: bool) -> void:
	_eq(label, cond, true)

func _bosses(main) -> int:
	var n := 0
	for pos in main.active_rooms.keys():
		for c in main.active_rooms[pos].entities_container.get_children():
			if c is Enemy and c.is_final_boss:
				n += 1
	return n

func _run() -> void:
	_cleanup()
	GameSettings.file_path = "user://%s_settings.cfg" % TAG
	BuildInfo.force_playtest = 0
	var main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var tl = main.telemetry_logger
	tl.backend_preference = "json"
	tl.json_path = "user://%s_tel.json" % TAG
	tl.db_path = "user://%s_tel.db" % TAG
	tl.install_id_path = "user://%s_install.txt" % TAG
	await _frames(3)
	var dm: DifficultyManager = main.difficulty_manager
	var ov = main.defense_overlay
	_eq("button exists", ov.boss_btn != null, true)

	main.main_menu.visible = false
	main._on_play_pressed()
	await _frames(2)
	main.consent_screen._decide(true)
	await _frames(6)
	ov.boss_btn.pressed.emit() # tutorial: ignored
	await _frames(4)
	_eq("ignored in the tutorial", dm.final_boss_active, false)
	main._on_dungeon_escaped()
	await _frames(8)
	_eq("floor 1", main.current_dungeon_level, 1)

	ov.boss_btn.pressed.emit()
	await _frames(8)
	_eq("boss floor active", dm.final_boss_active, true)
	_eq("boss floor after calibration", main.current_dungeon_level, 6)
	_eq("short layout", main.active_rooms.size(), DifficultyManager.FINAL_BOSS_ROOMS)
	_eq("exactly one boss", _bosses(main), 1)
	# pressed on Floor 1 it must still be a hard boss (calibration Floor 5 settings, not Floor 1's)
	_eq("boss floor uses the hardest calibration settings", dm.enemy_health, 90.0)
	_ok("boss score at the goal level", dm.calculate_difficulty_score().score >= DifficultyManager.FINAL_BOSS_SCORE_THRESHOLD)
	var boss_hp := 0.0
	for pos in main.active_rooms.keys():
		for c in main.active_rooms[pos].entities_container.get_children():
			if c is Enemy and c.is_final_boss:
				boss_hp = c.max_health
	_ok("boss health >= 225 (got %.0f)" % boss_hp, boss_hp >= 225.0)
	ov.boss_btn.pressed.emit() # a second press changes nothing
	await _frames(6)
	_eq("second press ignored", main.current_dungeon_level, 6)

	main.queue_free()
	await _frames(2)
	_cleanup()
	if failures.is_empty():
		print("[%s] OK: %d checks passed" % [TAG, checks])
		quit(0)
	else:
		for f in failures:
			printerr("[%s] FAIL %s" % [TAG, f])
		quit(1)
