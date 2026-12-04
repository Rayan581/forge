# tests/test_stale_portal_escape.gd
# Regression: Floor N+1 was "cleared in 0.0 s". The previous floor's rooms are only queue_free()d,
# so for the rest of that frame an old, still-open exit portal (it still lists the player as
# overlapping) can fire dungeon_escaped on the NEW floor, which then counts as cleared at once.
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_stale_portal_escape.gd
extends SceneTree

const TAG := "test_stale"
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
	main.main_menu.visible = false
	main._on_play_pressed()
	await _frames(2)
	main.consent_screen._decide(true)
	await _frames(6)
	main._on_dungeon_escaped() # tutorial -> Floor 1
	await _frames(8)
	_eq("floor 1", main.current_dungeon_level, 1)

	# the rooms of Floor 1 are about to be replaced; keep them as the "stale" ones
	var old_rooms: Array = main.dungeon_container.get_children()
	main.build_new_dungeon(2)
	# same frame, before the old rooms are freed: a stale portal fires on the old room
	for r in old_rooms:
		if is_instance_valid(r):
			r.emit_signal("dungeon_escaped")
	await _frames(4)
	_eq("a stale portal must not clear Floor 2", main.current_dungeon_level, 2)
	_eq("no floor row written for an instant clear", main.floor_rating.is_open, false)

	# an instant "escape" from the new floor's own rooms is ignored too (nobody clears a floor in 0.5 s)
	main._on_dungeon_escaped()
	await _frames(4)
	_eq("a 0 s escape is ignored", main.current_dungeon_level, 2)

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
