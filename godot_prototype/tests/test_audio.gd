# tests/test_audio.gd
# Audio: every sound named in AudioManager.SFX and every music file exists and loads, the buses
# exist, volume settings round-trip through a scratch file, the music state machine (menu -> floor
# -> combat layer -> Apex boss -> victory -> menu) behaves, the Judge intensity drives the tension
# layer, and a full Main run (menu -> floor 1 -> floor 2) drives the music without errors.
# Also: per-archetype enemy voices (play_enemy / resolve_enemy_sfx), the hero's kill-confirm hit and
# hurt-by-source variants, the Footsteps node (speed-scaled, silent while dashing / dead / still)
# and the crypt ambience bed (seamless loop, on with floor music, off at the menu, drips).
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_audio.gd
extends SceneTree

const AudioManagerScript = preload("res://scripts/audio/AudioManager.gd")
const SCRATCH := "user://test_audio_settings.cfg"

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	_run()

func _ok(label: String, cond: bool) -> void:
	checks += 1
	if not cond:
		failures.append(label)

func _run() -> void:
	await process_frame
	var am = root.get_node_or_null(^"AudioManager")
	_ok("autoload AudioManager present", am != null)
	if am == null:
		_finish()
		return
	_ok("Sfx facade finds the manager", Sfx.manager() == am)

	# 1. Buses
	for b in [&"Music", &"SFX", &"UI", &"Ambience"]:
		_ok("bus %s exists" % b, AudioServer.get_bus_index(b) != -1)
	_ok("Ambience bus sends into SFX (the SFX slider controls it)",
		AudioServer.get_bus_send(AudioServer.get_bus_index(&"Ambience")) == &"SFX")

	# 2. Every sound file exists and loads
	for sfx_name in AudioManagerScript.SFX.keys():
		var row: Array = AudioManagerScript.SFX[sfx_name]
		for v in range(int(row[0])):
			var file := String(sfx_name) + ("_%d" % (v + 1) if int(row[0]) > 1 else "")
			var s: AudioStream = am._load_sfx(file)
			_ok("sfx %s loads" % file, s != null and s.get_length() > 0.02)
	for m in ["menu", "floor_calm", "floor_tension", "floor_combat", "boss",
			"sting_victory", "sting_defeat", "sting_ppo", "sting_boss"]:
		var ms: AudioStream = am._load_music(m)
		_ok("music %s loads" % m, ms != null and ms.get_length() > 2.0)
	var amb: AudioStream = am._load_music("ambience_crypt")
	_ok("ambience bed loads (~24 s)", amb != null and absf(amb.get_length() - 24.0) < 0.1)
	_ok("ambience bed loops", amb is AudioStreamWAV and (amb as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED)
	for n in [&"enemy_hurt_pyro", &"enemy_hurt_brute", &"enemy_hurt_skirm", &"enemy_hurt_swarmer", &"enemy_hurt_boss",
			&"enemy_death_pyro", &"enemy_death_skirm", &"enemy_death_boss", &"skirm_slash", &"player_kill",
			&"player_hurt_fire", &"player_hurt_slam", &"player_hurt_bite", &"footstep", &"amb_drip", &"amb_chain", &"bone_rattle"]:
		_ok("new sound %s registered" % n, am.has_sfx(n))
	# Floor stems must be the same length or the live mix drifts apart
	var l0: float = am._load_music("floor_calm").get_length()
	for m in ["floor_tension", "floor_combat"]:
		_ok("%s same length as floor_calm" % m, absf(am._load_music(m).get_length() - l0) < 0.05)

	# 3. play() / play_at() / unknown names / rate limit
	_ok("play known sfx", am.play(&"ui_click"))
	_ok("rate limit blocks an immediate repeat", not am.play(&"ui_click"))
	_ok("play_at known sfx", am.play_at(&"enemy_hurt", Vector2(10, 10)))
	_ok("unknown sfx is refused", not am.play(&"does_not_exist"))

	# 4. Settings round-trip on a scratch file
	var saved_path: String = AudioManagerScript.settings_path
	var before := [am.master_volume, am.music_volume, am.sfx_volume, am.muted]
	AudioManagerScript.settings_path = SCRATCH
	am.set_volume(&"music", 0.25)
	am.set_volume(&"sfx", 0.6)
	am.set_muted(true)
	_ok("music bus follows slider", absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Music")) - linear_to_db(0.0625)) < 0.01)
	_ok("master bus muted", AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master")))
	am.music_volume = 0.9
	am.muted = false
	am.load_settings()
	_ok("music volume persisted", absf(am.music_volume - 0.25) < 0.001)
	_ok("sfx volume persisted", absf(am.sfx_volume - 0.6) < 0.001)
	_ok("mute persisted", am.muted)
	am.toggle_mute()
	_ok("toggle_mute unmutes", not am.muted)
	_ok("zero slider is silent", AudioManagerScript.slider_to_db(0.0) <= -79.0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH))
	am.master_volume = before[0]
	am.music_volume = before[1]
	am.sfx_volume = before[2]
	am.muted = before[3]
	am.apply_volumes()
	AudioManagerScript.settings_path = saved_path

	# 5. Music state machine
	am.set_music(&"menu")
	var t: Dictionary = am.stem_targets()
	_ok("menu: only the menu stem", t[&"menu"] == 1.0 and t[&"floor_calm"] == 0.0)
	am.set_music(&"floor")
	am.set_intensity(0.1)
	am.in_combat = false
	am.combat_level = 0.0
	t = am.stem_targets()
	_ok("easy floor: calm on, no tension, no combat", t[&"floor_calm"] == 1.0 and t[&"floor_tension"] == 0.0 and t[&"floor_combat"] == 0.0)
	am.set_intensity(0.95)
	t = am.stem_targets()
	_ok("hard floor: tension layer fully in", t[&"floor_tension"] > 0.99)
	am.combat_level = 1.0
	t = am.stem_targets()
	_ok("combat: combat layer in", t[&"floor_combat"] == 1.0)
	for s in [&"floor_calm", &"floor_tension", &"floor_combat"]:
		_ok("floor stem %s playing" % s, am._music[s].playing)
	am.boss_engaged = true
	t = am.stem_targets()
	_ok("apex engaged: boss stem replaces the floor mix", t[&"boss"] == 1.0 and t[&"floor_calm"] == 0.0)
	am.boss_engaged = false
	am.combat_level = 0.0
	am.set_music(&"boss")
	_ok("boss context: boss stem playing", am._music[&"boss"].playing and am.stem_targets()[&"boss"] == 1.0)
	am.set_music(&"victory")
	_ok("victory: sting playing", am._sting.playing)
	am._on_sting_finished()
	_ok("after the victory sting: menu theme", am.music_context == &"menu")
	_ok("sting by name", am.play_sting(&"sting_ppo"))

	# 5b. Per-archetype enemy voices
	var A := Enemy.Archetype
	var hurts := {}
	var deaths := {}
	for a in [A.MELEE_CRAWLER, A.RANGED_PYROMANCER, A.HEAVY_BRUTE, A.AGILE_SKIRMISHER, A.SWARMER]:
		hurts[am.resolve_enemy_sfx(&"hurt", a)] = true
		deaths[am.resolve_enemy_sfx(&"death", a)] = true
		_ok("archetype %d has an attack sound" % a, am.resolve_enemy_sfx(&"attack", a) != &"")
	_ok("5 archetypes, 5 distinct hurt sounds", hurts.size() == 5 and not hurts.has(&""))
	_ok("5 archetypes, 5 distinct death sounds", deaths.size() == 5 and not deaths.has(&""))
	_ok("crawler keeps enemy_hurt", am.resolve_enemy_sfx(&"hurt", A.MELEE_CRAWLER) == &"enemy_hurt")
	_ok("boss voice overrides archetype", am.resolve_enemy_sfx(&"hurt", A.HEAVY_BRUTE, true) == &"enemy_hurt_boss")
	_ok("boss death", am.resolve_enemy_sfx(&"death", A.HEAVY_BRUTE, true) == &"enemy_death_boss")
	_ok("skirmisher lunge has its own slash", am.resolve_enemy_sfx(&"attack", A.AGILE_SKIRMISHER) == &"skirm_slash")
	_ok("crawler has no tell", am.resolve_enemy_sfx(&"tell", A.MELEE_CRAWLER) == &"")
	_ok("unknown kind resolves to nothing", am.resolve_enemy_sfx(&"sneeze", A.SWARMER) == &"")
	_ok("play_enemy plays", am.play_enemy(&"hurt", A.RANGED_PYROMANCER, Vector2(5, 5)))
	_ok("play_enemy refuses an unknown kind", not am.play_enemy(&"sneeze", A.SWARMER, Vector2.ZERO))
	Sfx.play_enemy(&"death", A.SWARMER, Vector2(5, 5)) # facade, must not error

	# 5c. Kill-confirm and hurt-by-source
	am._last_played.erase(&"player_kill")
	am.play_at(&"enemy_death_skirm", Vector2(3, 3))
	am.play(&"player_hit")
	_ok("hit right after an enemy death -> player_kill", am._last_played.has(&"player_kill"))
	await _wait_ms(120)
	am._last_played.erase(&"player_hit")
	am.play(&"player_hit")
	_ok("hit with no death -> player_hit", am._last_played.has(&"player_hit"))
	am.play(&"player_hurt")       # the slam damages first, then plays its impact (as Enemy._do_slam does)
	am.play_at(&"slam_impact", Vector2(1, 1))
	await process_frame
	_ok("hurt by a slam -> player_hurt_slam", am.last_player_hurt == &"player_hurt_slam")
	await _wait_ms(120)
	Sfx.hurt_source(&"fire")
	am.play(&"player_hurt")
	await process_frame
	_ok("explicit fire hint -> player_hurt_fire", am.last_player_hurt == &"player_hurt_fire")
	await _wait_ms(120)
	am.play(&"player_hurt")
	await process_frame
	_ok("plain hurt -> player_hurt", am.last_player_hurt == &"player_hurt")

	# 5d. Footsteps
	var gs := GDScript.new()
	gs.source_code = "extends CharacterBody2D\nvar is_dashing := false\nvar current_health := 100.0\n"
	gs.reload()
	var body := CharacterBody2D.new()
	body.set_script(gs)
	root.add_child(body)
	var fs := Footsteps.new()
	body.add_child(fs)
	await process_frame
	fs.set_physics_process(false) # driven by hand below
	var steps_at := func(speed: float, secs_: float) -> int:
		var start_count: int = fs.steps_played
		body.velocity = Vector2(speed, 0)
		for i in range(int(secs_ * 60.0)):
			fs.tick(1.0 / 60.0)
		return fs.steps_played - start_count
	var slow: int = steps_at.call(90.0, 2.0)
	var fast: int = steps_at.call(240.0, 2.0)
	_ok("footsteps while walking (%d slow, %d fast)" % [slow, fast], slow >= 2)
	_ok("faster movement -> more steps", fast > slow)
	_ok("no steps standing still", steps_at.call(0.0, 1.0) == 0)
	body.set("is_dashing", true)
	_ok("no steps while dashing", steps_at.call(400.0, 1.0) == 0)
	body.set("is_dashing", false)
	body.set("current_health", 0.0)
	_ok("no steps when dead", steps_at.call(200.0, 1.0) == 0)
	var bare := Footsteps.new()
	root.add_child(bare) # parent is not a CharacterBody2D: must be a silent no-op
	bare.tick(0.5)
	_ok("footsteps without a body is a no-op", bare.steps_played == 0)
	bare.queue_free()
	body.queue_free()

	# 5e. Ambience
	am.set_music(&"menu")
	am._process_ambience(10.0)
	_ok("menu: no ambience", not am.ambience_on and not am.is_ambience_playing())
	am.set_music(&"floor")
	_ok("floor: ambience on and playing", am.ambience_on and am.is_ambience_playing())
	am._process_ambience(10.0)
	_ok("ambience fades up", am._amb_gain > 0.99)
	am._last_played.erase(&"amb_drip")
	am._last_played.erase(&"amb_chain")
	_ok("ambient one-shot plays", am.play_ambient_oneshot())
	am.set_music(&"boss")
	_ok("boss: ambience stays", am.ambience_on and am.is_ambience_playing())
	am.set_music(&"menu")
	_ok("back to menu: ambience off", not am.ambience_on)
	am._process_ambience(10.0)
	_ok("ambience faded out and stopped", not am.is_ambience_playing())

	# 6. Full game: Main drives the music
	var main_scene: PackedScene = load("res://scenes/Main.tscn")
	GameSettings.file_path = "user://test_audio_game_settings.cfg"
	var main = main_scene.instantiate()
	root.add_child(main)
	await process_frame
	_ok("Main at the menu -> menu music", am.music_context == &"menu")
	main.telemetry_logger.recording_enabled = false
	main._on_start_run_requested()
	await process_frame
	await process_frame
	_ok("floor 1 -> floor music", am.music_context == &"floor")
	_ok("floor 1 (calibration) intensity is low", am.intensity < 0.35)
	_ok("floor 1 -> ambience on", am.ambience_on and am.is_ambience_playing())
	main._return_to_main_menu()
	_ok("back to the menu -> menu music", am.music_context == &"menu")
	_ok("back to the menu -> ambience off", not am.ambience_on)
	main.queue_free()
	GameSettings.remove_file()
	await process_frame
	_finish()

## Real-time wait (headless frames run faster than game-time timers suggest).
func _wait_ms(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame

func _finish() -> void:
	if failures.is_empty():
		print("[FORGE TEST] test_audio: PASS (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("[FORGE TEST] FAIL: ", f)
		print("[FORGE TEST] test_audio: FAIL (%d of %d checks)" % [failures.size(), checks])
		quit(1)
