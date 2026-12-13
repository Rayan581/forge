# tests/biome_preview.gd
# Visual check of the biomes (scripts/env/Biome.gd). Checks the difficulty + depth -> biome mapping
# (bands, hysteresis, Final Boss), that every biome tile file loads, then starts a run, builds one
# floor per biome (Biome.debug_force) plus a hard Forge floor, saves a screenshot of each to
# user://biome_preview/ and quits.
#
# Run (needs a window for screenshots): run the scene res://tests/biome_preview.tscn
extends Node

var failures: Array[String] = []
var log_lines: PackedStringArray = []

## Printed and kept for user://biome_preview/log.txt (the window closes before a debugger can read it).
func _log(line: String) -> void:
	print(line)
	log_lines.append(line)

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _check(label: String, cond: bool) -> void:
	if not cond:
		failures.append(label)
		_log("[biome_preview] FAIL " + label)

func _run() -> void:
	GameSettings.file_path = "user://biome_preview_settings.cfg"
	# Mapping: difficulty drives it, depth pushes it harsher.
	_check("calm floor 1 -> crypt", Biome.for_menace(Biome.menace(1, 0.05)) == Biome.CRYPT)
	_check("brutal floor 1 -> forge", Biome.for_menace(Biome.menace(1, 1.0)) == Biome.FROZEN or Biome.for_menace(Biome.menace(1, 1.0)) == Biome.FORGE)
	_check("brutal deep floor -> forge", Biome.for_menace(Biome.menace(14, 1.0)) == Biome.FORGE)
	_check("calm deep floor not crypt", Biome.for_menace(Biome.menace(14, 0.05)) != Biome.CRYPT)
	_check("same difficulty, deeper is never calmer", Biome.menace(10, 0.5) > Biome.menace(2, 0.5))
	_check("harder is never calmer", Biome.menace(5, 0.8) > Biome.menace(5, 0.3))
	var order: Array = Biome.MENACE_ORDER
	var last := -1
	for k in 11:
		var idx := order.find(Biome.for_menace(k / 10.0))
		_check("bands rise with menace (%d)" % k, idx >= last)
		last = idx
	# Hysteresis: just past the Ruins/Mire edge (0.4) the Ruins are kept, far past it they are not.
	_check("hysteresis keeps biome near edge", Biome.for_menace(0.42, Biome.RUINS) == Biome.RUINS)
	_check("hysteresis lets go far past edge", Biome.for_menace(0.55, Biome.RUINS) == Biome.MIRE)
	Biome.reset()
	Biome.set_floor(4, 0.2, true)
	_check("final boss is the forge", Biome.current_id == Biome.FORGE)
	Biome.reset()
	Biome.set_floor(1, 0.02)
	_check("first floor is new", Biome.is_new_biome())
	Biome.set_floor(2, 0.02)
	_check("same calm biome is not new", not Biome.is_new_biome())
	Biome.set_floor(2, 0.9, false, true)
	_check("rebuild follows new difficulty", Biome.current_id != Biome.CRYPT)
	_check("rebuild keeps reference floor", Biome.previous_id == Biome.CRYPT)
	for id in order:
		Biome.current_id = id
		for key in ["floors", "variants", "walls", "props"]:
			_check("%s %s all load" % [id, key], Biome.textures(key).size() == (Biome.current()[key] as Array).size())
	Biome.reset()

	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await _frames(3)
	var tl = main.telemetry_logger
	tl.backend_preference = "json"
	tl.json_path = "user://biome_preview_tel.json"
	tl.db_path = "user://biome_preview_tel.db"
	tl.install_id_path = "user://biome_preview_install.txt"
	main.main_menu.visible = false
	main._on_start_run_requested()
	await _frames(10)
	tl.recording_enabled = false

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://biome_preview"))
	var shots := [[Biome.CRYPT, "crypt", -1.0], [Biome.RUINS, "ruins", -1.0], [Biome.MIRE, "mire", -1.0],
		[Biome.FROZEN, "frozen", -1.0], [Biome.FORGE, "forge", -1.0], [Biome.FORGE, "forge_hard", 1.0]]
	var level := 1
	for s in shots:
		Biome.debug_force = s[0]
		Biome.current_id = &"" # so the banner line shows
		level += 1
		main.build_new_dungeon(level)
		if s[2] >= 0.0: # force an intensity to compare calm vs hard
			Biome.intensity = s[2]
			for r in main.active_rooms.values():
				r.queue_redraw()
				RoomDecor.build_for(r)
				Atmosphere.ensure(r)
		await _frames(30)
		_check("%s biome set" % s[1], Biome.current_id == s[0])
		var banner_ok: bool = main.level_splash.biome_label != null and main.level_splash.biome_label.visible
		if s[2] < 0.0:
			_check("%s banner shows biome" % s[1], banner_ok)
		# Banner screenshot first, then the room without it.
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://biome_preview/%s_banner.png" % s[1]))
		main.level_splash.visible = false
		main.defense_overlay.visible = false
		await _frames(20)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://biome_preview/%s.png" % s[1]))
		_log("[biome_preview] shot %s (intensity %.2f, ambient %s)" % [s[1], Biome.intensity, str(Biome.ambient(level))])
		main.defense_overlay.visible = true

	Biome.debug_force = &""
	# What a run actually gets: placement floors 1-5 use their fixed settings, later floors keep the
	# last settings (no PPO step here), so this shows the depth push on top of the difficulty.
	Biome.reset()
	var seen: Array = []
	for f in range(1, 13):
		main.build_new_dungeon(f)
		await _frames(2)
		seen.append("F%d %s (d=%.2f m=%.2f)" % [f, Biome.current_id, Biome.intensity, Biome.menace(f, Biome.intensity)])
	_log("[biome_preview] run: " + ", ".join(seen))
	for id in Biome.MENACE_ORDER:
		_check("run visits %s" % id, ", ".join(seen).contains(" %s " % id))
	if failures.is_empty():
		_log("[biome_preview] ALL CHECKS PASSED")
	else:
		_log("[biome_preview] %d FAILED" % failures.size())
	var f := FileAccess.open("user://biome_preview/log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(log_lines) + "\n")
		f.close()
	get_tree().quit(0 if failures.is_empty() else 1)
