# tests/render_hud.gd - NOT part of the CI suite. Renders every UI screen to PNGs (needs a display,
# not --headless):
#   godot --path godot_prototype --script res://tests/render_hud.gd -- <out_dir> [prefix]
# Add `--windowed --resolution 1280x720` before --script to check the smallest supported size.
# Shots: main menu (front, how-to-play, controls, settings), consent, floor splash, in-run HUD with
# a banner, pause, floor rating, victory.
extends SceneTree

var out := "user://"
var prefix := "hud_"

func _initialize() -> void:
	_run()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out.path_join(prefix + name + ".png"))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	if args.size() > 1:
		prefix = args[1]
	GameSettings.file_path = "user://render_hud_settings.cfg"
	BuildInfo.force_playtest = 1
	seed(7)
	var main: Main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.telemetry_logger.recording_enabled = false
	# Main menu.
	await create_timer(0.8).timeout
	await _shot("menu_front")
	main.main_menu.open_guide(MainMenu.Tab.HOW_TO_PLAY)
	await create_timer(0.4).timeout
	await _shot("menu_howto")
	main.main_menu.open_guide(MainMenu.Tab.CONTROLS)
	await create_timer(0.4).timeout
	await _shot("menu_controls")
	main.main_menu.open_guide(MainMenu.Tab.SETTINGS)
	await create_timer(0.4).timeout
	await _shot("menu_settings")
	main.main_menu.close_guide()
	# Consent card (shown on Play); render it standalone over the menu.
	var consent := ConsentScreen.new()
	root.add_child(consent)
	await create_timer(0.5).timeout
	await _shot("consent")
	consent.queue_free()
	main.main_menu.visible = false
	main._on_start_run_requested()
	await create_timer(0.8).timeout
	await _shot("floor_splash")
	main.level_splash.banner_shown_time_msec = -100000
	main.level_splash.dismiss_banner()
	await create_timer(0.6).timeout
	var p: Player = main.player
	p.take_damage(48.0)
	p.is_invulnerable = false
	await create_timer(0.7).timeout
	p.take_damage(30.0)
	p.dash_cooldown_timer = 0.55
	# Real path (no staged numbers): clear the player's combat room through the game itself.
	for r in main.active_rooms.values():
		if r.enemies_alive > 0 and r.room_data.room_type != DungeonGenerator.RoomType.EXIT:
			main.current_player_room_pos = r.room_data.grid_pos
			await create_timer(0.15).timeout
			r.kill_all_enemies()
			break
	await create_timer(0.35).timeout
	await _shot("ingame")
	main.pause_menu.open("Floor 1  ·  00:12")
	await create_timer(0.4).timeout
	await _shot("pause")
	main.pause_menu.resume()
	await create_timer(0.2).timeout
	# Floor rating card.
	main.floor_rating.ask(1)
	await create_timer(0.4).timeout
	await _shot("rating")
	main.floor_rating.choose(0)
	await create_timer(0.2).timeout
	# Victory card.
	main.victory_screen.open("Floors cleared: 7  ·  Time: 18:42  ·  Deaths: 3")
	await create_timer(0.6).timeout
	await _shot("victory")
	quit(0)
