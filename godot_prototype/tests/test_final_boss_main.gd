# tests/test_final_boss_main.gd
# Final Boss run goal end to end through Main.tscn, starting the way a player does:
# Play -> consent (agree) -> tutorial -> Floors 1-5 (calibration) -> adaptive floors cleared at a high
# difficulty -> Final Boss floor (boss enemy spawned) -> its portal opens the Victory screen.
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_final_boss_main.gd
extends SceneTree

const TAG := "test_fbm"
var failures: Array[String] = []
var checks := 0
var finished := false

func _initialize() -> void:
	_run()

func _eq(label: String, got: Variant, want: Variant) -> void:
	checks += 1
	if str(got) != str(want):
		failures.append("%s: got %s, expected %s" % [label, str(got), str(want)])

func _ok(label: String, cond: bool) -> void:
	_eq(label, cond, true)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _cleanup() -> void:
	for n in ["%s_settings.cfg", "%s_tel.json", "%s_tel.db", "%s_install.txt"]:
		var p := ProjectSettings.globalize_path("user://" + (n % TAG))
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

## Settings that push calculate_difficulty_score() to the top of the scale.
func _make_floor_hard(dm: DifficultyManager) -> void:
	dm.enemy_health = 120.0
	dm.enemy_damage = 50.0
	dm.enemy_speed = 220.0
	dm.enemy_aggro = 450.0
	dm.hazard_density = 0.8
	dm.resource_scarcity = 0.9

## Uses the exit portal and waits (answering the rating prompt) until the next floor is built.
func _escape_floor(main) -> void:
	var from: int = main.current_dungeon_level
	main._on_dungeon_escaped()
	var t0 := Time.get_ticks_msec()
	while main.current_dungeon_level == from and Time.get_ticks_msec() - t0 < 6000:
		if main.floor_rating.is_open:
			main.floor_rating.choose(3)
		await process_frame
	await _frames(4)

func _run() -> void:
	_cleanup()
	GameSettings.file_path = "user://%s_settings.cfg" % TAG
	BuildInfo.force_playtest = 1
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

	main.main_menu.visible = false
	main._on_play_pressed()
	await _frames(2)
	main.consent_screen._decide(true)
	await _frames(6)
	_eq("tutorial first", main.in_tutorial, true)
	main._on_dungeon_escaped()
	await _frames(8)
	_eq("floor 1 after tutorial", main.current_dungeon_level, 1)

	# Calibration floors 1-5 never count toward the goal.
	for f in range(1, 6):
		_make_floor_hard(dm)
		if f == 5:
			tl.total_deaths += 2 # a clean Floor 5 would unlock the optional Apex Trial (calibration Floor 6)
		await _escape_floor(main)
	_eq("adaptive floor 6 reached", main.current_dungeon_level, 6)
	_eq("calibration floors do not start a streak", dm.final_boss_streak, 0)
	_eq("no boss yet", dm.final_boss_active, false)

	# FINAL_BOSS_STREAK hard adaptive floors in a row summon the boss on the next floor.
	for k in range(DifficultyManager.FINAL_BOSS_STREAK):
		_eq("no boss before streak floor %d" % (k + 1), dm.final_boss_active, false)
		_make_floor_hard(dm)
		await _escape_floor(main)
	_eq("boss floor active", dm.final_boss_active, true)
	_eq("boss floor number", main.current_dungeon_level, 6 + DifficultyManager.FINAL_BOSS_STREAK)
	_eq("boss floor uses the short layout", main.active_rooms.size(), DifficultyManager.FINAL_BOSS_ROOMS)
	var bosses := 0
	for pos in main.active_rooms.keys():
		for c in main.active_rooms[pos].entities_container.get_children():
			if c is Enemy and c.is_final_boss:
				bosses += 1
	_eq("exactly one Final Boss spawned", bosses, 1)
	var rows_before: int = tl.get_floor_history().size()

	# Boss beaten and portal used -> Victory screen, no floor row, no rating.
	_eq("victory hidden before the end", main.victory_screen.is_open, false)
	main._on_dungeon_escaped()
	await _frames(4)
	_eq("victory screen open", main.victory_screen.is_open, true)
	_eq("no rating prompt for the boss floor", main.floor_rating.is_open, false)
	_eq("boss floor records no floor row", tl.get_floor_history().size(), rows_before)
	_eq("cannot pause on the victory screen", main._can_pause(), false)

	# Victory -> main menu starts clean: no boss on the next run.
	main._return_to_main_menu()
	await _frames(3)
	_eq("new run clears the boss", dm.final_boss_active, false)
	_eq("menu shown", main.main_menu.visible, true)

	tl.close()
	main.queue_free()
	await _frames(2)
	paused = false
	BuildInfo.force_playtest = -1
	_cleanup()
	finished = true
	_eq("ran to the end", finished, true)
	if failures.is_empty():
		print("[FORGE TEST] final boss through Main: PASS (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("[FORGE TEST] FAIL: " + f)
		quit(1)
