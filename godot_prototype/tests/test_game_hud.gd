# tests/test_game_hud.gd
# In-run HUD (scripts/ui/GameHUD.gd): binds to Main without Main.gd changes, health bar chip,
# enemies-left counter, Room Cleared / Portal Open banners, portal fade, screen-shake setting,
# shared UI theme, Defense Overlay without its old HP bar, minimap fog-of-war toggle, death banner.
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_game_hud.gd
extends SceneTree

const TAG := "test_hud"
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	_run()

func _eq(label: String, got: Variant, want: Variant) -> void:
	checks += 1
	if str(got) != str(want):
		failures.append("%s: got %s, expected %s" % [label, str(got), str(want)])

func _ok(label: String, cond: bool) -> void:
	checks += 1
	if not cond:
		failures.append(label)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _cleanup() -> void:
	for n in ["%s_settings.cfg", "%s_tel.json", "%s_tel.db", "%s_install.txt"]:
		var p := ProjectSettings.globalize_path("user://" + (n % TAG))
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

func _room_here(main) -> Room:
	return main.active_rooms.get(main.current_player_room_pos)

func _run() -> void:
	_cleanup()
	GameSettings.file_path = "user://%s_settings.cfg" % TAG
	BuildInfo.force_playtest = 1

	# Screen-shake setting persists and does not disturb consent.
	var s := GameSettings.new().load_from_disk()
	_eq("shake default on", GameSettings.screen_shake, true)
	s.set_consent(true)
	GameSettings.set_screen_shake(false)
	GameSettings.screen_shake = true # simulate a fresh launch
	var s2 := GameSettings.new().load_from_disk()
	_eq("shake off persisted", GameSettings.screen_shake, false)
	_eq("consent kept by shake save", s2.consent_given, true)
	s2.set_consent(true) # an instance save keeps the shake value
	GameSettings.screen_shake = true
	GameSettings.new().load_from_disk()
	_eq("shake survives consent save", GameSettings.screen_shake, false)
	GameSettings.set_screen_shake(true)

	var main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var tl = main.telemetry_logger
	tl.backend_preference = "json"
	tl.json_path = "user://%s_tel.json" % TAG
	tl.db_path = "user://%s_tel.db" % TAG
	tl.install_id_path = "user://%s_install.txt" % TAG
	await _frames(3)
	var hud: GameHUD = main.get_node_or_null("GameHUD")
	_ok("HUD node in Main.tscn", hud != null)
	if hud == null:
		_finish()
		return
	_eq("HUD hidden on the menu", hud.visible, false)

	main.main_menu.visible = false
	main._on_start_run_requested() # straight to Floor 1, no tutorial
	await _frames(8)
	_eq("HUD bound", hud._bound, true)
	_eq("HUD visible in a run", hud.visible, true)
	var ov = main.defense_overlay
	_ok("overlay has no HP bar of its own", ov.get_node_or_null("Control/TopBar/HPBar") == null and ov.get_node_or_null("Control/TopBar/HPText") == null)
	_eq("overlay floor label still set (playtest)", ov.room_label.text, "Floor 1")
	_eq("overlay floor label hidden in playtest (HUD shows it)", ov.room_label.visible, false)
	_ok("overlay top bar starts right of the HUD card", ov.get_node("Control/TopBar").offset_left >= GameHUD.HUD_RIGHT_EDGE)
	_ok("HUD uses the shared theme", hud._root.theme == ForgeUI.theme())
	_ok("theme has pixel button frames", ForgeUI.theme().get_stylebox("normal", "Button") is StyleBoxTexture)
	main.level_splash.banner_shown_time_msec = -100000 # as if the player moved after 3 s
	main.level_splash.dismiss_banner()
	await create_timer(0.6).timeout
	_eq("floor line", hud._floor_label.text, "Floor 1")
	_ok("rooms line shows a count", hud._rooms_label.text.begins_with("Rooms cleared  0 / "))

	# Health: damage drops the fill at once, the chip lags behind, then drains.
	var p: Player = main.player
	p.take_damage(30.0)
	await _frames(2)
	_eq("hp text", hud._hp_value.text, "70 / 100")
	_ok("fill dropped", absf(hud._hp_bar.fill - 0.7) < 0.01)
	_ok("chip holds old value", hud._hp_bar.chip > 0.95)
	await create_timer(1.6).timeout
	_ok("chip drained", absf(hud._hp_bar.chip - hud._hp_bar.fill) < 0.01)
	p.is_invulnerable = false
	p.take_damage(55.0)
	await create_timer(0.3).timeout
	_eq("low-health pulse on", hud._hp_bar.low, true)
	_ok("vignette visible at low HP", hud._vignette.modulate.a > 0.05)
	p.heal(100.0)
	await create_timer(1.2).timeout
	_eq("low-health pulse off after heal", hud._hp_bar.low, false)
	_ok("fill healed", absf(hud._hp_bar.fill - 1.0) < 0.01)

	# Dash dial follows the player's cooldown.
	p.dash_cooldown_timer = p.dash_cooldown * 0.5
	await _frames(2) # process_frame fires before nodes' _process
	_ok("dash dial half charged (got %.2f)" % hud._dash.charge, absf(hud._dash.charge - 0.5) < 0.1)
	p.dash_cooldown_timer = 0.0

	# Minimap fog of war: off by default (study behaviour: every room drawn); on hides far rooms.
	var mm: MiniMap = ov.minimap
	_eq("fog off by default", GameSettings.minimap_fog, false)
	var far_pos = null
	for pos in mm.rooms_data.keys():
		if pos != mm.current_player_grid_pos and not mm.rooms_data[pos].is_visited and not mm._next_to_visited(pos):
			far_pos = pos
			break
	if far_pos != null:
		_eq("no fog: far room drawn", mm.is_room_shown(far_pos), true)
		GameSettings.minimap_fog = true
		_eq("fog: far room hidden", mm.is_room_shown(far_pos), false)
		_eq("fog: player's room drawn", mm.is_room_shown(mm.current_player_grid_pos), true)
		GameSettings.minimap_fog = false
	GameSettings.set_minimap_fog(true)
	GameSettings.minimap_fog = false
	GameSettings.new().load_from_disk()
	_eq("fog setting persisted", GameSettings.minimap_fog, true)
	GameSettings.set_minimap_fog(false)

	# Death banner (Main respawns the player; the HUD says so).
	hud._on_player_died()
	await _frames(2)
	_eq("death banner", hud.current_banner_title(), "YOU FELL")
	hud._clear_banners()

	# Enemies counter: put the player in a combat room.
	var combat: Room = null
	var exit_room: Room = null
	for r in main.active_rooms.values():
		if r.room_data.room_type == DungeonGenerator.RoomType.EXIT:
			exit_room = r
		elif r.enemies_alive > 0 and combat == null:
			combat = r
	_ok("found a combat room", combat != null)
	if combat:
		main.current_player_room_pos = combat.room_data.grid_pos
		await create_timer(0.25).timeout
		var n := combat.living_enemy_count()
		_eq("enemy counter visible", hud._enemy_row.visible, n > 0)
		_ok("enemy counter text", hud._enemy_label.text.begins_with("%d " % n))
		# Checked inside the room_cleared frame (this handler runs after the HUD's own).
		var snap := {}
		combat.room_cleared.connect(func(_r):
			snap.merge({"line": hud._rooms_label.text, "sub": hud.current_banner_sub(),
				"cleared": hud.rooms_cleared, "total": hud.rooms_total,
				"enemy_row": hud._enemy_row.visible}), CONNECT_ONE_SHOT)
		var total_before := hud.rooms_total
		combat.kill_all_enemies()
		await create_timer(0.3).timeout # kill() plays the death before enemy_defeated fires
		_ok("room_cleared fired", not snap.is_empty())
		if not snap.is_empty():
			_eq("same frame: banner sub == HUD line", snap.sub, snap.line)
			_eq("same frame: HUD line text", snap.line, "Rooms cleared  1 / %d" % total_before)
			_eq("same frame: cleared count", snap.cleared, 1)
			_eq("same frame: denominator unchanged", snap.total, total_before)
			_eq("same frame: enemy counter hidden", snap.enemy_row, false)
		_eq("room cleared banner", hud.current_banner_title(), "ROOM CLEARED")
		_eq("enemy counter hidden when clear", hud._enemy_row.visible, false)
		_ok("rooms line counts the clear", hud._rooms_label.text.begins_with("Rooms cleared  1 / "))
	# Portal banner after the room banner.
	if exit_room:
		exit_room.kill_all_enemies()
		await create_timer(2.6).timeout
		_eq("portal open banner", hud.current_banner_title(), "PORTAL OPEN")

	# Taking the portal fades to black; the next floor's banner fades back in.
	main.level_built_frame = -100
	await _frames(2)
	if exit_room:
		exit_room.emit_signal("dungeon_escaped")
		await _frames(2)
		if main.floor_rating.is_open:
			_ok("faded to black behind the rating", main.level_splash.fade_rect.modulate.a > 0.0)
			main.floor_rating.choose(3)
		await _frames(6)
		_eq("next floor built", main.current_dungeon_level, 2)
		await create_timer(0.8).timeout
		_ok("fade cleared on the new floor", main.level_splash.fade_rect.modulate.a < 0.05)
		_eq("banners cleared on transition", hud.current_banner_title(), "")

	# Back to the menu: HUD hidden, no black screen left.
	main._return_to_main_menu()
	await _frames(3)
	_eq("HUD hidden after leaving", hud.visible, false)
	_eq("no fade left", main.level_splash.is_faded(), false)
	_finish()

func _finish() -> void:
	_cleanup()
	BuildInfo.force_playtest = -1
	if failures.is_empty():
		print("[%s] OK: %d checks passed" % [TAG, checks])
		quit(0)
	else:
		for f in failures:
			printerr("[%s] FAIL %s" % [TAG, f])
		print("[%s] FAILED %d/%d" % [TAG, failures.size(), checks])
		quit(1)
