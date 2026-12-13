class_name Main
extends Node2D

var difficulty_manager: DifficultyManager
var telemetry_logger: TelemetryLogger
var dungeon_generator: DungeonGenerator
var ppo_policy: PPOPolicy

const POLICY_WEIGHTS_PATH := "res://ai/policy_weights.json"

var current_dungeon_level: int = 1
var active_rooms: Dictionary = {} # Vector2i -> Room
var current_player_room_pos: Vector2i = Vector2i.ZERO
var auto_kill_enabled: bool = false # Defense Panel testing toggle

# Camera Trauma Shake System
# Two layers: (1) trauma = smooth noise shake (squared falloff) for big events, (2) kick = a short
# directional push along the hit direction so impacts "read" which way they came from.
# Per event: hit dealt = kick only (3 px), kill = trauma 0.18 + kick 5 px, damage taken = trauma
# 0.30 + kick 7 px along the hit, hazard = 0.28, death = 0.55.
var camera_trauma: float = 0.0
var trauma_decay: float = 2.6 # trauma 0.3 fades in ~0.12 s
var max_shake_offset: Vector2 = Vector2(12.0, 9.0)
var max_shake_roll: float = 0.025
var _shake_noise := FastNoiseLite.new()
var _shake_time: float = 0.0
var _kick: Vector2 = Vector2.ZERO
var _kick_time: float = 0.0
var _kick_len: float = 0.1
## Accessibility: GameSettings.screen_shake (UI toggle) switches all shake/kick off; this 0..1
## multiplier tunes intensity. Hit-stop can be disabled with [accessibility] hit_stop = false.
var screen_shake_scale: float = 1.0
var _hitstop_lost_at_level_start: float = 0.0

# Snapshot of telemetry + a clock at the moment the current level began
var level_start_time_msec: int = 0
const MIN_FLOOR_CLEAR_FRAMES := 3 # an escape within this many frames of building the floor is a stale event
var level_built_frame: int = -100
var level_start_deaths: int = 0
var level_start_damage_taken: float = 0.0

var room_scene = preload("res://scenes/Room.tscn")
var damage_floater_scene = preload("res://scenes/DamageFloater.tscn")

@onready var player: Player = $Player
@onready var dungeon_container: Node2D = $DungeonContainer
@onready var defense_overlay: DefenseOverlay = $DefenseOverlay
@onready var camera: Camera2D = $Camera2D
@onready var level_splash: LevelSplash = $LevelSplash
@onready var main_menu: MainMenu = $MainMenu

var game_started: bool = false

# Playtest study: consent + post-floor difficulty rating (see GameSettings, ConsentScreen, FloorRating).
var settings: GameSettings
var floor_rating: FloorRating
var consent_screen: ConsentScreen = null
var pause_menu: PauseMenu
const VictoryScreenScript = preload("res://scripts/ui/VictoryScreen.gd")
var victory_screen # VictoryScreen; run goal: shown after the Final Boss floor
## True from the moment the exit portal is used until the next floor is built (blocks re-entry while
## the rating prompt / calibration banner is up).
var _floor_transition: bool = false

## Tutorial floor (TutorialLevel) played before Floor 1 of every run started from the menu. While it
## runs current_dungeon_level is 0 and telemetry recording is off: nothing from it reaches the study
## corpus, the Judge or the PPO policy.
var in_tutorial: bool = false
var tutorial: TutorialLevel = null
## Difficulty score of the floor that unlocked the Final Boss (shown on its banner).
var final_boss_trigger_score: int = 0

func _ready() -> void:
	add_to_group("forge_main") # combat feedback entry point (camera_kick / enemy_kill_feedback)
	_shake_noise.seed = 1337
	_shake_noise.frequency = 0.9
	HitStop.release()
	difficulty_manager = DifficultyManager.new()
	# Initialize Level 1 calibration parameters
	difficulty_manager.apply_calibration_level(1)
	
	telemetry_logger = TelemetryLogger.new()
	settings = GameSettings.new().load_from_disk()
	_load_feel_settings()
	_apply_session_consent()
	dungeon_generator = DungeonGenerator.new()
	_apply_cmdline_mode()

	ppo_policy = PPOPolicy.new()
	ppo_policy.load_weights(POLICY_WEIGHTS_PATH) # falls back to rule-based heuristic if missing
	
	# Connect Player signals
	player.health_changed.connect(_on_player_health_changed)
	player.player_damaged.connect(_on_player_damaged)
	player.player_healed.connect(_on_player_healed)
	player.player_died.connect(_on_player_died)
	player.player_moved.connect(_on_player_moved)
	
	# Connect Defense Overlay signals
	defense_overlay.setup(difficulty_manager, telemetry_logger)
	defense_overlay.regenerate_room_requested.connect(_on_rebuild_dungeon_requested)
	defense_overlay.parameters_updated.connect(_on_parameters_updated)
	defense_overlay.auto_kill_toggled.connect(_on_auto_kill_toggled)
	defense_overlay.final_boss_requested.connect(_on_final_boss_requested)
	defense_overlay.skip_placement_requested.connect(_on_skip_placement_requested)
	
	# Connect Main Menu signals
	main_menu.start_run_requested.connect(_on_play_pressed)
	main_menu.settings_changed.connect(_on_settings_changed)
	main_menu.setup(settings)

	floor_rating = FloorRating.new()
	add_child(floor_rating)
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.main_menu_requested.connect(_return_to_main_menu)
	pause_menu.quit_requested.connect(_quit_game)
	victory_screen = VictoryScreenScript.new()
	add_child(victory_screen)
	victory_screen.main_menu_requested.connect(_return_to_main_menu)
	victory_screen.quit_requested.connect(_quit_game)
	# Consent is asked every time the player presses Play (see _on_play_pressed), not at launch.
	
	# Hide player completely until Start Run is clicked from Menu
	player.visible = false
	player.position = Vector2(-9999, -9999)
	player.set_physics_process(false)
	defense_overlay.visible = false
	Sfx.music(&"menu")

## `-- --mode=forge|static|bsp` picks the experimental condition for scripted runs (developer builds
## only; playtest builds always run FORGE). The Defense Panel can switch it too.
func _apply_cmdline_mode() -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--mode="):
			continue
		var mode: String = arg.substr(7).to_lower()
		if not BuildInfo.dev_tools_enabled():
			print("[FORGE] --mode=%s ignored in the playtest build (FORGE only)" % mode)
			return
		if mode not in [DifficultyManager.GENERATOR_FORGE, DifficultyManager.GENERATOR_STATIC, DifficultyManager.GENERATOR_BSP]:
			printerr("[FORGE] unknown --mode=%s (use forge, static or bsp)" % mode)
			return
		difficulty_manager.set_generator_mode(mode)
		if difficulty_manager.is_baseline_mode():
			difficulty_manager.apply_baseline(1)
		else:
			difficulty_manager.apply_calibration_level(1)
		print("[FORGE] generator mode: %s (command line)" % mode)

func _show_consent_screen() -> void:
	consent_screen = ConsentScreen.new()
	add_child(consent_screen)
	consent_screen.decided.connect(_on_consent_decided)

## Per-play consent: the answer covers this run only. Yes = telemetry is recorded and the post-floor
## difficulty rating is shown; No = nothing is written and no rating is asked.
func _on_consent_decided(consent: bool) -> void:
	settings.set_consent(consent)
	consent_screen = null
	_on_settings_changed()
	if not game_started:
		_begin_run(true)

func _on_settings_changed() -> void:
	_load_feel_settings()
	_apply_session_consent()
	main_menu.refresh_settings()

## Copies the consent answer of this run into the logger: consent flag on the session row, and
## whether anything is written to disk at all (off during the tutorial whatever the answer).
func _apply_session_consent() -> void:
	telemetry_logger.consent_given = settings.consent_given
	telemetry_logger.recording_enabled = settings.consent_given and not in_tutorial

## Esc during a run opens the pause menu (everything else that owns Esc is closed or handles it first).
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or event.is_echo():
		return
	if _can_pause():
		HitStop.release()
		var where := "Tutorial" if in_tutorial else "Floor %d" % current_dungeon_level
		pause_menu.open("%s  ·  %s" % [where, _fmt_time(telemetry_logger.elapsed_seconds)])
		get_viewport().set_input_as_handled()

func _can_pause() -> bool:
	return game_started and not _floor_transition and not pause_menu.is_open \
		and not floor_rating.is_open and consent_screen == null and not main_menu.visible \
		and not victory_screen.is_open \
		and not get_tree().paused

func _fmt_time(sec: float) -> String:
	var t := int(sec)
	return "%02d:%02d" % [t / 60, t % 60]

## Pause menu -> Return to Main Menu: store what was played, then start from a clean slate.
func _return_to_main_menu() -> void:
	HitStop.release()
	pause_menu.close_silently()
	_save_session_if_played()
	telemetry_logger.start_new_session() # the next run is its own session
	difficulty_manager.reset_run_state() # the Apex Trial is earned per run
	if difficulty_manager.is_baseline_mode():
		difficulty_manager.apply_baseline(1)
	else:
		difficulty_manager.apply_calibration_level(1)
	defense_overlay.sync_ui_with_manager()
	_clear_dungeon_container()
	active_rooms.clear()
	game_started = false
	_floor_transition = false
	in_tutorial = false
	tutorial = null
	current_dungeon_level = 1
	level_splash.visible = false
	player.visible = false
	player.position = Vector2(-9999, -9999)
	player.set_physics_process(false)
	defense_overlay.visible = false
	main_menu.show_menu()
	Sfx.music(&"menu")

## Pause menu -> Quit Game.
func _quit_game() -> void:
	HitStop.release()
	pause_menu.close_silently()
	_save_session_if_played()
	telemetry_logger.close()
	get_tree().quit()

func _save_session_if_played() -> void:
	if game_started and telemetry_logger.elapsed_seconds > 0.5:
		telemetry_logger.save_to_file()

## Closing the window mid-run keeps the data of the session so far.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and telemetry_logger != null:
		_save_session_if_played()
		telemetry_logger.close()

## Main menu -> Enter the Dungeon: ask for consent for this run, then the tutorial, then Floor 1.
func _on_play_pressed() -> void:
	if game_started or consent_screen != null:
		return
	_show_consent_screen()

## Starts a run straight at Floor 1 with the stored consent answer (no prompt, no tutorial).
## Used by tests and tools; players come through _on_play_pressed().
func _on_start_run_requested() -> void:
	_begin_run(false)

func _begin_run(with_tutorial: bool) -> void:
	game_started = true
	Biome.reset()
	_apply_session_consent()
	floor_rating.reset_for_new_run() # "Don't ask again" lasts for one run only
	player.visible = true
	player.set_physics_process(true)
	defense_overlay.visible = true
	if with_tutorial:
		call_deferred("build_tutorial")
	else:
		call_deferred("build_new_dungeon", 1)

## Builds the hand-made tutorial floor (TutorialLevel). No telemetry floor is opened for it.
func build_tutorial() -> void:
	HitStop.release()
	in_tutorial = true
	_apply_session_consent() # recording off while in the tutorial
	current_dungeon_level = 0
	_clear_dungeon_container()
	active_rooms.clear()
	Biome.reset() # the tutorial is the Crypt at rest; Floor 1 then announces the Crypt as new
	Sfx.biome_tone(1.0)
	tutorial = TutorialLevel.new()
	tutorial.skip_requested.connect(_finish_tutorial, CONNECT_DEFERRED)
	var data: Dictionary = tutorial.build_layout(dungeon_generator)
	for pos in data.keys():
		var r_inst = room_scene.instantiate()
		dungeon_container.add_child(r_inst)
		r_inst.telemetry_logger = telemetry_logger
		r_inst.initialize_room(data[pos], difficulty_manager)
		tutorial.populate(r_inst)
		r_inst.room_entered.connect(_on_room_entered)
		r_inst.enemy_killed.connect(func(): add_camera_trauma(0.18))
		r_inst.enemy_damaged_in_room.connect(func(amount, p): spawn_damage_floater(p, amount, false))
		r_inst.player_hit_hazard.connect(func(): add_camera_trauma(0.28))
		r_inst.dungeon_escaped.connect(_on_dungeon_escaped)
		active_rooms[pos] = r_inst
	var start_pos: Vector2i = dungeon_generator.start_room_pos
	current_player_room_pos = start_pos
	defense_overlay.setup_minimap(data, start_pos)
	_show_room_info(start_pos)
	player.reset(data[start_pos].world_pos)
	_floor_transition = false
	level_built_frame = Engine.get_process_frames()
	Sfx.intensity(0.0)
	Sfx.music(&"floor")
	Sfx.play(&"floor_start")
	if level_splash:
		level_splash.show_level_announcement(0, true, {
			"title": "Tutorial",
			"subtitle": "Learn the ropes · nothing here is recorded",
			"description": "Follow the marks on the floor. The portal in the last room starts Floor 1.",
			"rooms": data.size(),
		}, 0, "Tutorial")

## Tutorial exit portal or skip portal: start the real run on Floor 1 with a fresh telemetry session.
func _finish_tutorial() -> void:
	if not in_tutorial or _floor_transition:
		return
	_floor_transition = true
	HitStop.release()
	Sfx.play(&"portal_enter")
	in_tutorial = false
	tutorial = null
	telemetry_logger.start_new_session() # nothing counted during the tutorial carries over
	_apply_session_consent()
	call_deferred("build_new_dungeon", 1)

## HUD room/floor line; the tutorial reads "Tutorial" instead of "Floor 0".
func _show_room_info(grid_pos: Vector2i) -> void:
	var is_calibrating = difficulty_manager.is_in_calibration(current_dungeon_level)
	defense_overlay.update_room_info(current_dungeon_level, grid_pos, is_calibrating)
	if in_tutorial:
		defense_overlay.room_label.text = "Tutorial"
func _process(delta: float) -> void:
	telemetry_logger.update_time(delta)
	telemetry_logger.record_frame(delta) # [telemetry] frame-time stats per floor
	defense_overlay.update_telemetry_ui()
	
	# Hit-stop safety: never leave time_scale low under a pause/menu or past its end time.
	if HitStop.active and get_tree().paused:
		HitStop.release()
	HitStop.watchdog()

	# Camera follows player smoothly with trauma shake + directional kick. Real-time clock so the
	# shake keeps moving (smoothly) during a hit-stop freeze.
	if is_instance_valid(player):
		camera.global_position = player.global_position
		var real_dt := delta / maxf(Engine.time_scale, 0.01)
		_shake_time += real_dt
		var off := Vector2.ZERO
		var rot := 0.0
		if camera_trauma > 0.0:
			camera_trauma = maxf(0.0, camera_trauma - trauma_decay * real_dt)
			var shake_amount := camera_trauma * camera_trauma * screen_shake_scale
			var t := _shake_time * 60.0
			off = Vector2(max_shake_offset.x * shake_amount * _shake_noise.get_noise_2d(t, 0.0),
				max_shake_offset.y * shake_amount * _shake_noise.get_noise_2d(0.0, t))
			rot = max_shake_roll * shake_amount * _shake_noise.get_noise_2d(t, t)
		if _kick_time > 0.0:
			_kick_time = maxf(0.0, _kick_time - real_dt)
			var k := _kick_time / _kick_len
			off += _kick * (k * k) * screen_shake_scale # snap out, ease back
		if not GameSettings.screen_shake: # toggled off mid-shake
			camera_trauma = 0.0
			_kick_time = 0.0
			off = Vector2.ZERO
			rot = 0.0
		camera.offset = off.round() # whole pixels: no sub-pixel shimmer on the pixel art
		camera.rotation = rot

func add_camera_trauma(amount: float) -> void:
	if not GameSettings.screen_shake:
		return
	camera_trauma = clampf(camera_trauma + amount, 0.0, 1.0)

## Directional camera push of `pixels` along `dir` that eases back over `duration` seconds.
## A stronger kick replaces a weaker one; weaker kicks during a strong one are ignored.
func camera_kick(dir: Vector2, pixels: float, duration: float = 0.1) -> void:
	if not GameSettings.screen_shake or dir == Vector2.ZERO:
		return
	var cur := _kick.length() * pow(_kick_time / maxf(_kick_len, 0.001), 2.0)
	if pixels < cur:
		return
	_kick = dir.normalized() * pixels
	_kick_len = maxf(duration, 0.02)
	_kick_time = _kick_len

func _load_feel_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(GameSettings.file_path) == OK:
		screen_shake_scale = clampf(float(cfg.get_value("accessibility", "shake_intensity", 1.0)), 0.0, 1.0)
		HitStop.enabled = bool(cfg.get_value("accessibility", "hit_stop", true))
	else:
		screen_shake_scale = 1.0
		HitStop.enabled = true

# Damage-number anti-spam: hits on the same spot within MERGE_SEC are summed into one popup, and
# popups that still overlap are stacked upward instead of drawn on top of each other.
const FLOATER_MERGE_SEC := 0.12
const FLOATER_MERGE_DIST := 26.0
var _recent_floaters: Array = []

func spawn_damage_floater(pos: Vector2, amount: float, is_player_damage: bool, is_heal: bool = false) -> void:
	var stack := 0
	var alive: Array = []
	for f in _recent_floaters:
		if not is_instance_valid(f) or f.age_sec() > 0.45:
			continue
		alive.append(f)
		if f.is_player_damage != is_player_damage or f.is_heal != is_heal:
			continue
		var origin: Vector2 = f.get_meta("origin", f.global_position)
		if origin.distance_to(pos) < FLOATER_MERGE_DIST:
			if f.age_sec() < FLOATER_MERGE_SEC and not f.is_kill:
				f.add_amount(amount)
				_recent_floaters = alive
				return
			stack += 1
	_recent_floaters = alive
	var floater = damage_floater_scene.instantiate()
	floater.global_position = pos + Vector2(randf_range(-6.0, 6.0), -14.0 - 12.0 * mini(stack, 3))
	floater.set_meta("origin", pos)
	add_child(floater)
	floater.setup(amount, is_player_damage, is_heal)
	_recent_floaters.append(floater)

## Called by Enemy (group "forge_main") when a hit kills it: upgrade that hit's popup to a kill pop.
func enemy_kill_feedback(pos: Vector2) -> void:
	for f in _recent_floaters:
		if is_instance_valid(f) and not f.is_player_damage and not f.is_heal and f.age_sec() < 0.2 \
				and f.get_meta("origin", f.global_position).distance_to(pos) < FLOATER_MERGE_DIST:
			f.mark_kill()
			return

func _on_player_damaged(amount: float) -> void:
	telemetry_logger.record_damage_taken(amount)
	add_camera_trauma(0.30) # Screen trauma punch on hit
	camera_kick(player.last_hit_dir, 7.0, 0.16) # pushed the way the blow travelled
	spawn_damage_floater(player.global_position, amount, true)

func _on_player_healed(amount: float) -> void:
	spawn_damage_floater(player.global_position, amount, false, true)

func _on_enemy_damaged(amount: float, pos: Vector2) -> void:
	telemetry_logger.record_damage_dealt(amount)
	spawn_damage_floater(pos, amount, false)

## rebuild = true regenerates the CURRENT floor (Defense Panel): telemetry keeps counting the same
## floor attempt instead of silently discarding what happened before the rebuild.
func build_new_dungeon(level_num: int, rebuild: bool = false) -> void:
	var same_floor_rebuild := rebuild and level_num == telemetry_logger.floor_num
	HitStop.release()
	current_dungeon_level = level_num
	var is_calibrating = difficulty_manager.is_in_calibration(level_num)
	var cal_data: Dictionary = {}
	
	if is_calibrating:
		cal_data = difficulty_manager.apply_calibration_level(level_num)
	elif difficulty_manager.is_baseline_mode():
		difficulty_manager.apply_baseline(level_num)
	
	defense_overlay.sync_ui_with_manager()
	
	# Clear old rooms
	_clear_dungeon_container()
	active_rooms.clear()
	
	# 1. Procedurally generate dungeon layout on grid
	var room_count = difficulty_manager.room_count_target
	dungeon_generator.layout_mode = difficulty_manager.layout_mode()
	var generated_data = dungeon_generator.generate_dungeon(difficulty_manager, room_count)
	if dungeon_generator.layout_mode == DungeonGenerator.LAYOUT_BSP:
		difficulty_manager.room_count_target = generated_data.size() # BSP picks its own room count

	# Visual biome: the Judge's prediction for this floor (mostly) and its depth pick it; the
	# prediction also sets its intensity (cosmetic only; scripts/env/Biome.gd).
	Biome.set_floor(level_num, float(difficulty_manager.judge_report().difficulty),
		difficulty_manager.final_boss_active, same_floor_rebuild)
	var biome_def := Biome.current()
	Sfx.biome_tone(float(biome_def["ambience_pitch"]))

	# 2. Instantiate Room scenes for each generated room
	for pos in generated_data.keys():
		var r_data = generated_data[pos]
		var r_inst = room_scene.instantiate()
		dungeon_container.add_child(r_inst)
		r_inst.telemetry_logger = telemetry_logger
		r_inst.initialize_room(r_data, difficulty_manager)
		
		# Connect room signals
		r_inst.room_entered.connect(_on_room_entered)
		r_inst.room_cleared.connect(_on_room_cleared)
		r_inst.enemy_killed.connect(_on_enemy_killed)
		r_inst.enemy_damaged_in_room.connect(_on_enemy_damaged)
		r_inst.player_hit_hazard.connect(_on_player_hit_hazard)
		r_inst.player_collected_pickup.connect(_on_pickup_collected)
		r_inst.dungeon_escaped.connect(_on_dungeon_escaped)
		
		active_rooms[pos] = r_inst
		
	# 3. Setup MiniMap
	var start_pos = dungeon_generator.start_room_pos
	current_player_room_pos = start_pos
	defense_overlay.setup_minimap(generated_data, start_pos)
	defense_overlay.update_room_info(current_dungeon_level, start_pos, is_calibrating)
	
	# 4. Place player in start room
	var start_world_pos = generated_data[start_pos].world_pos
	player.reset(start_world_pos)

	# 5. Snapshot the clock + telemetry for this level (a same-floor rebuild keeps the original
	#    snapshot, so time/deaths/damage cover the whole attempt and match the session totals)
	if same_floor_rebuild:
		telemetry_logger.restart_floor_layout(generated_data.size()) # [telemetry] keeps counters, flags override
	else:
		level_start_time_msec = Time.get_ticks_msec()
		_hitstop_lost_at_level_start = HitStop.lost_msec
		level_start_deaths = telemetry_logger.total_deaths
		level_start_damage_taken = telemetry_logger.damage_taken
		telemetry_logger.begin_floor(level_num, generated_data.size()) # [telemetry] reset per-floor counters, rooms_total
	telemetry_logger.record_room_visited(start_pos) # [telemetry] the start room counts as visited
	_floor_transition = false
	level_built_frame = Engine.get_process_frames()

	# 6. Display Level Splash banner. The badge shows the Judge's prediction for this floor (ridge on
	#    player ratings, 0-100 = (stars - 1) / 4); without a model file it is the old formula, rescaled.
	var judge = difficulty_manager.judge_report()
	print("[FORGE][JUDGE] Floor %d: predicted %.1f/5 stars (%s, old formula %d/100%s)" % [
		level_num, judge.stars, judge.source, judge.formula_score,
		", outside training range" if judge.ood > 0.0 else ""])
	# Music: the floor loop's tension layer follows the Judge's prediction; the Final Boss has its own theme.
	if difficulty_manager.final_boss_active:
		Sfx.music(&"boss")
		Sfx.sting(&"sting_boss")
	else:
		Sfx.intensity(float(judge.difficulty))
		Sfx.music(&"floor")
		Sfx.play(&"floor_start")
	if level_splash and difficulty_manager.final_boss_active:
		level_splash.show_final_boss_announcement(current_dungeon_level, final_boss_trigger_score)
	elif level_splash:
		level_splash.show_level_announcement(
			current_dungeon_level, is_calibrating, cal_data,
			judge.score, judge.label
		)
	# A new biome gets its own name on the banner ("Entering · The Frozen Vault").
	if level_splash and Biome.is_new_biome() and not same_floor_rebuild:
		level_splash.show_biome_line(biome_def["name"], biome_def["tagline"], biome_def["accent"])

	# 7. Testing aid: Auto-Kill wipe if enabled
	if auto_kill_enabled:
		_kill_all_enemies_in_all_rooms()

func _on_room_entered(room_node: Room) -> void:
	if room_node and room_node.room_data:
		current_player_room_pos = room_node.room_data.grid_pos
		telemetry_logger.record_room_visited(current_player_room_pos) # [telemetry] exploration %
		defense_overlay.update_minimap_player(current_player_room_pos)
		_show_room_info(current_player_room_pos)

func _on_room_cleared(_room_node: Room) -> void:
	telemetry_logger.record_room_cleared()
	telemetry_logger.save_to_file()
	defense_overlay.update_minimap_player(current_player_room_pos)

func _on_player_moved() -> void:
	if level_splash:
		level_splash.dismiss_banner()

func _on_player_health_changed(curr: float, max_val: float) -> void:
	defense_overlay.update_player_hp(curr, max_val)

func _on_player_died() -> void:
	HitStop.release() # the death beat should play at full speed
	add_camera_trauma(0.55) # Strong shake on death
	telemetry_logger.record_death()
	telemetry_logger.save_to_file()
	
	# Small delay then respawn in start room
	await get_tree().create_timer(1.2).timeout
	if not game_started:
		return # the player left to the main menu during the respawn delay
	var start_pos = dungeon_generator.start_room_pos
	if dungeon_generator.rooms.has(start_pos):
		var start_world_pos = dungeon_generator.rooms[start_pos].world_pos
		player.reset(start_world_pos)
		current_player_room_pos = start_pos
		defense_overlay.update_minimap_player(start_pos)
		_show_room_info(start_pos)

## Removes the previous floor at once. queue_free() alone keeps the old rooms alive (and their open exit
## portals still listing the player as overlapping) until the end of the frame, so a stale portal could
## fire dungeon_escaped on the NEW floor and clear it in 0.0 s.
func _clear_dungeon_container() -> void:
	for child in dungeon_container.get_children():
		dungeon_container.remove_child(child)
		child.queue_free()

func _on_dungeon_escaped() -> void:
	if in_tutorial:
		_finish_tutorial() # the tutorial is never recorded, rated or fed to the policy
		return
	if _floor_transition:
		return
	# A floor cannot be cleared in the frame it was built: that is a stale or duplicate portal event.
	if Engine.get_process_frames() - level_built_frame < MIN_FLOOR_CLEAR_FRAMES:
		return
	_floor_transition = true
	HitStop.release()
	Sfx.play(&"portal_enter")
	# Run goal: the Final Boss floor is the last fight. It is scripted, so it records no floor row,
	# asks no rating and runs no PPO step (the policy and its training data stay untouched).
	if difficulty_manager.final_boss_active:
		_on_final_boss_defeated()
		return
	# 1. Measure level performance
	# Wall clock minus the simulated time frozen by hit-stop, so completion_time (a PPO / Judge input)
	# is not inflated by the hit-stop juice (keeps it comparable with pre-hit-stop telemetry).
	var hitstop_lost_sec := maxf(0.0, HitStop.lost_msec - _hitstop_lost_at_level_start) / 1000.0
	var completion_time_sec = maxf(0.0, float(Time.get_ticks_msec() - level_start_time_msec) / 1000.0 - hitstop_lost_sec)
	var deaths_this_level = telemetry_logger.total_deaths - level_start_deaths
	var damage_taken_this_level = telemetry_logger.damage_taken - level_start_damage_taken
	var diff_report = difficulty_manager.calculate_difficulty_score()

	# [telemetry] one row per finished floor: params this floor was played with + outcome
	telemetry_logger.record_floor(difficulty_manager, {
		"floor_num": current_dungeon_level,
		"completion_time": completion_time_sec,
		"deaths": deaths_this_level,
		"damage_taken": damage_taken_this_level,
		"player_max_hp": player.max_health,
		"difficulty_score": diff_report.score,
	})

	# The Judge's next prediction uses how this floor went (previous-floor context features)
	difficulty_manager.set_previous_floor(completion_time_sec, deaths_this_level, damage_taken_this_level,
		player.max_health, dungeon_generator.rooms.size(), diff_report.score)

	# Post-floor difficulty rating (pauses the game; only for players who agreed to share data)
	await _ask_floor_rating(current_dungeon_level)

	var next_level = current_dungeon_level + 1

	# Baselines: no calibration, no PPO. Static follows the fixed +8 % per floor rule; BSP keeps the
	# Intermediate preset on every floor and only the BSP layout changes.
	if difficulty_manager.is_baseline_mode():
		difficulty_manager.apply_baseline(next_level)
		defense_overlay.sync_ui_with_manager()
		if difficulty_manager.bsp_baseline_mode:
			print("[FORGE][BSP] Level %d cleared in %.1fs, %d deaths -> next: Intermediate preset, BSP layout" % [
				current_dungeon_level, completion_time_sec, deaths_this_level])
		else:
			print("[FORGE][STATIC] Level %d cleared in %.1fs, %d deaths -> next: hp=%.0f dmg=%.0f (x%.2f)" % [
				current_dungeon_level, completion_time_sec, deaths_this_level,
				difficulty_manager.enemy_health, difficulty_manager.enemy_damage,
				difficulty_manager.static_scale(next_level)
			])
		telemetry_logger.save_to_file()
		call_deferred("build_new_dungeon", next_level)
		return

	# Record calibration performance for floors 1 to 5
	if difficulty_manager.is_in_calibration(current_dungeon_level):
		telemetry_logger.record_calibration_floor(
			current_dungeon_level,
			completion_time_sec,
			deaths_this_level,
			damage_taken_this_level,
			difficulty_manager.room_count_target,
			diff_report.score
		)

	# A clean Floor 5 unlocks the optional Apex Trial (a 6th, harder calibration floor; data only).
	if current_dungeon_level == 5 and not difficulty_manager.apex_trial_active and difficulty_manager.qualifies_for_apex_trial(deaths_this_level, damage_taken_this_level, player.max_health):
		difficulty_manager.begin_apex_trial()
		print("[FORGE][COLD-START] Clean Floor 5 -> Apex Trial unlocked (Floor 6, calibration)")

	# Run goal: FINAL_BOSS_STREAK cleared adaptive floors in a row at/above the threshold summon the Final Boss.
	if difficulty_manager.note_floor_for_final_boss(current_dungeon_level, diff_report.score):
		final_boss_trigger_score = diff_report.score
		difficulty_manager.begin_final_boss()
		print("[FORGE][GOAL] Floor %d cleared at difficulty %d/100 (goal: %d floors >= %d) -> Final Boss on Floor %d" % [
			current_dungeon_level, diff_report.score, DifficultyManager.FINAL_BOSS_STREAK,
			DifficultyManager.FINAL_BOSS_SCORE_THRESHOLD, next_level])
		telemetry_logger.save_to_file()
		call_deferred("build_new_dungeon", next_level)
		return
	elif not difficulty_manager.is_in_calibration(current_dungeon_level):
		print("[FORGE][GOAL] Floor %d difficulty %d/100 -> streak %d/%d (needs >= %d)" % [
			current_dungeon_level, diff_report.score, difficulty_manager.final_boss_streak,
			DifficultyManager.FINAL_BOSS_STREAK, DifficultyManager.FINAL_BOSS_SCORE_THRESHOLD])

	# Special milestone: the last calibration floor (5, or 6 with the Apex Trial) finishes Cold-Start!
	if difficulty_manager.is_in_calibration(current_dungeon_level) and current_dungeon_level == difficulty_manager.last_calibration_level():
		var cr0_profile = telemetry_logger.compute_cr0_baseline(player.max_health)
		print("[FORGE][COLD-START] All 5 calibration floors complete!")
		print("[FORGE][COLD-START] Composite Initial Combat Rating CR0: %.1f/100 (%s)" % [
			cr0_profile.cr0_score, cr0_profile.tier_name
		])
		print("[FORGE][COLD-START] Weighted Metrics -> Pace: %.2f | Deaths: %.2f | Dmg: %.2f" % [
			cr0_profile.weighted_time_ratio, cr0_profile.weighted_death_ratio, cr0_profile.weighted_damage_ratio
		])
		
		# Show PPO Activation celebration banner
		if level_splash:
			level_splash.show_ppo_activation_banner()
			Sfx.sting(&"sting_ppo")
			# Allow player to read the activation message before loading floor 6
			await get_tree().create_timer(2.4).timeout

		# Seed the first PPO floor from the floors 1-5 summary. The observation's settings part is
		# Floor 5's, as in training (the Apex Trial is not part of the policy's input).
		difficulty_manager.apply_calibration_level(5)
		var obs_s0 = difficulty_manager.build_observation_from_cr0(cr0_profile, 6)
		var initial_action = ppo_policy.predict(obs_s0)
		telemetry_logger.note_policy_step(obs_s0, initial_action) # [telemetry] obs/action behind floor 6
		difficulty_manager.apply_ppo_action(initial_action)
		defense_overlay.sync_ui_with_manager()

		print("[FORGE][PPO] Floor %d seeded from CR0: rooms=%d hp=%.0f dmg=%.0f spd=%.0f haz=%.2f" % [
			next_level, difficulty_manager.room_count_target, difficulty_manager.enemy_health,
			difficulty_manager.enemy_damage, difficulty_manager.enemy_speed,
			difficulty_manager.hazard_density
		])

	# 2. PPO adaptation step for Floor 7 onward (online step-by-step rolling adaptation)
	elif next_level >= 7 and not difficulty_manager.is_in_calibration(next_level):
		var obs = difficulty_manager.build_observation(
			completion_time_sec, deaths_this_level, damage_taken_this_level,
			player.max_health, current_dungeon_level
		)
		var action = ppo_policy.predict(obs)
		telemetry_logger.note_policy_step(obs, action) # [telemetry] obs/action behind the next floor
		difficulty_manager.apply_ppo_action(action)
		defense_overlay.sync_ui_with_manager()

		print("[FORGE][PPO] Level %d cleared in %.1fs, %d deaths -> next: rooms=%d hp=%.0f dmg=%.0f haz=%.2f" % [
			current_dungeon_level, completion_time_sec, deaths_this_level,
			difficulty_manager.room_count_target, difficulty_manager.enemy_health,
			difficulty_manager.enemy_damage, difficulty_manager.hazard_density
		])
	else:
		print("[FORGE][CALIBRATION] Level %d completed in %.1fs with %d deaths. Advancing to Calibration Level %d." % [
			current_dungeon_level, completion_time_sec, deaths_this_level, next_level
		])

	# 3. Save telemetry snapshot and advance to next level
	telemetry_logger.save_to_file()
	call_deferred("build_new_dungeon", next_level)

## Final Boss beaten and its portal used: the game is complete.
func _on_final_boss_defeated() -> void:
	print("[FORGE][GOAL] Final Boss defeated on Floor %d -> game complete" % current_dungeon_level)
	telemetry_logger.save_to_file()
	HitStop.release()
	player.set_physics_process(false)
	Sfx.music(&"victory")
	victory_screen.open("Floors cleared: %d  ·  Time: %s  ·  Deaths: %d" % [
		current_dungeon_level, _fmt_time(telemetry_logger.elapsed_seconds), telemetry_logger.total_deaths])

## Shows the 1-5 "how hard did that floor feel?" prompt and stores the answer on the floor row.
func _ask_floor_rating(floor_num: int) -> void:
	if settings == null or floor_rating == null or not settings.should_ask_rating():
		return # the player did not agree to record this run
	if floor_rating.stop_asking:
		return # the player ticked "Don't ask again" on an earlier floor of this run
	var value: int = await floor_rating.ask(floor_num)
	if value > 0:
		telemetry_logger.set_perceived_difficulty(floor_num, float(value))

func _on_enemy_killed() -> void:
	add_camera_trauma(0.18) # Satisfying tactile punch on kill (plus the directional kick from Player)
	telemetry_logger.record_enemy_defeated()

func _on_player_hit_hazard() -> void:
	add_camera_trauma(0.28)
	telemetry_logger.record_hazard_hit()

func _on_pickup_collected(_type: String) -> void:
	telemetry_logger.record_pickup_collected()

func _on_parameters_updated() -> void:
	pass

func _on_auto_kill_toggled(enabled: bool) -> void:
	auto_kill_enabled = enabled
	if enabled:
		_kill_all_enemies_in_all_rooms()

func _kill_all_enemies_in_all_rooms() -> void:
	for pos in active_rooms.keys():
		var r = active_rooms[pos]
		if is_instance_valid(r):
			r.kill_all_enemies()

## Dev cheat (Defense Panel button): the next floor is the Final Boss floor, whatever the streak.
func _on_final_boss_requested() -> void:
	if not game_started or in_tutorial or _floor_transition or difficulty_manager.final_boss_active:
		return
	if difficulty_manager.is_baseline_mode():
		return # the baselines have no run goal
	_floor_transition = true # build_new_dungeon() clears it again
	# The boss keeps the floor's enemy settings (and scales from them). Pressed early, those are the
	# easy calibration settings (Floor 1: 12/100), which made a weak boss with a few enemies. Below the
	# goal threshold use the hardest calibration floor's settings (68/100), like a real arrival does.
	if difficulty_manager.calculate_difficulty_score().score < DifficultyManager.FINAL_BOSS_SCORE_THRESHOLD:
		difficulty_manager.apply_calibration_level(5)
		defense_overlay.sync_ui_with_manager()
	final_boss_trigger_score = difficulty_manager.calculate_difficulty_score().score
	difficulty_manager.begin_final_boss()
	var next_level: int = maxi(current_dungeon_level + 1, difficulty_manager.last_calibration_level() + 1)
	print("[FORGE][GOAL] Dev cheat: Final Boss on Floor %d (score %d/100)" % [next_level, final_boss_trigger_score])
	telemetry_logger.save_to_file()
	call_deferred("build_new_dungeon", next_level)

## Dev option (Defense Panel button): skip the placement (calibration) floors. No floor 1-5 records
## exist, so CR0 falls back to the neutral Intermediate summary and the PPO policy seeds Floor 6 from
## it, exactly like the end of Floor 5. The run is flagged as a manual override in telemetry.
func _on_skip_placement_requested() -> void:
	if not game_started or in_tutorial or _floor_transition or difficulty_manager.final_boss_active:
		return
	if difficulty_manager.is_baseline_mode() or not difficulty_manager.is_in_calibration(current_dungeon_level):
		return # baselines have no placement phase; already past it otherwise
	_floor_transition = true # build_new_dungeon() clears it again
	var next_level: int = difficulty_manager.last_calibration_level() + 1
	var cr0_profile = telemetry_logger.compute_cr0_baseline(player.max_health)
	difficulty_manager.apply_calibration_level(5) # the policy's observation uses Floor 5's settings
	var obs_s0 = difficulty_manager.build_observation_from_cr0(cr0_profile, 6)
	var initial_action = ppo_policy.predict(obs_s0)
	telemetry_logger.note_policy_step(obs_s0, initial_action)
	difficulty_manager.apply_ppo_action(initial_action)
	defense_overlay.sync_ui_with_manager()
	print("[FORGE][COLD-START] Dev option: placement floors skipped -> Floor %d seeded from neutral CR0" % next_level)
	telemetry_logger.save_to_file()
	call_deferred("build_new_dungeon", next_level)

func _on_rebuild_dungeon_requested() -> void:
	if in_tutorial:
		call_deferred("build_tutorial")
		return
	call_deferred("build_new_dungeon", current_dungeon_level, true)
