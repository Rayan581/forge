## FORGE audio: every sound effect, the adaptive music and the player's volume settings.
##
## Registered as the "AudioManager" autoload. Game code talks to it through the static `Sfx`
## facade (scripts/audio/Sfx.gd), which is a no-op when the autoload is absent, so scripts that run
## outside the full game (headless tests, tools) never depend on audio.
##
## Music model (all files in assets/audio/music, made by tools/generate_audio.py):
##   menu    menu.ogg, looping (title screen, pause-free)
##   floor   three sample-locked stems that always play together and are mixed live:
##             floor_calm     always on
##             floor_tension  volume = the Judge's predicted difficulty of the floor (set_intensity)
##             floor_combat   fades in while enemies near the player are aggroed, out ~3 s after
##   boss    boss.ogg, for the Final Boss floor, and automatically while an Apex champion is engaged
##   victory sting_victory.ogg then back to the menu theme
## Stings (sting_*.ogg) play once on top and duck the music. Pausing muffles the music.
##
## Ambience: ambience_crypt.wav (a seamless 24 s loop of low wind, rumble and rare drips) plays on
## the Ambience bus (sent into SFX, so the SFX slider controls it) whenever the floor or boss music
## is on, with occasional quiet one-shots (amb_drip, amb_chain) placed around the player.
##
## Enemy voices: play_enemy(kind, archetype, pos, boss) picks the archetype's own hurt / death /
## attack / tell sound from ENEMY_SFX. The hero's hurt sound follows what hit them (fireball, slam,
## bite) and a swing that kills plays the heavier player_kill instead of player_hit; both are
## worked out here from the sounds played in the same few milliseconds, so the game scripts only
## ever ask for player_hurt / player_hit.
##
## Swapping a sound: drop a new file with the same name over the old one (.wav or .ogg both work),
## or change its row in SFX below. Credits and licences: assets/audio/CREDITS.md.
extends Node

## Emitted whenever a volume or the mute state changes (the M key, a slider).
signal volumes_changed

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"

const BUS_MUSIC := &"Music"
const BUS_SFX := &"SFX"
const BUS_UI := &"UI"
const BUS_AMBIENCE := &"Ambience" # sends into SFX: the SFX slider sets it, AudioSettings needs no new row

## name: [variants, volume_db, pitch_jitter (+/- fraction), min_interval_s, bus]
## variants > 1 means files name_1 .. name_N, picked at random without immediate repeats.
const SFX := {
	&"player_swing": [3, -9.0, 0.05, 0.05, BUS_SFX],
	&"player_hit": [3, -5.0, 0.06, 0.04, BUS_SFX],
	&"player_hurt": [2, -4.0, 0.04, 0.10, BUS_SFX],
	&"player_death": [1, -1.0, 0.0, 0.5, BUS_SFX], # skeleton collapse: sparse clicks, so a little hotter than the old sweep
	&"bone_rattle": [2, -10.0, 0.08, 0.06, BUS_SFX], # loose-bone flavour (not wired into gameplay yet)
	&"player_dash": [1, -11.0, 0.05, 0.1, BUS_SFX],
	&"enemy_hurt": [3, -12.0, 0.08, 0.035, BUS_SFX],
	&"enemy_death": [3, -8.0, 0.07, 0.03, BUS_SFX],
	&"enemy_death_brute": [1, -5.0, 0.03, 0.1, BUS_SFX],
	&"enemy_death_swarmer": [1, -10.0, 0.1, 0.03, BUS_SFX],
	&"crawler_claw": [1, -12.0, 0.08, 0.06, BUS_SFX],
	&"fireball_charge": [1, -14.0, 0.04, 0.08, BUS_SFX],
	&"fireball_shoot": [1, -10.0, 0.06, 0.06, BUS_SFX],
	&"fireball_impact": [1, -12.0, 0.08, 0.05, BUS_SFX],
	&"slam_windup": [1, -9.0, 0.03, 0.2, BUS_SFX],
	&"slam_impact": [1, -5.0, 0.04, 0.1, BUS_SFX],
	&"slam_impact_boss": [1, -3.0, 0.03, 0.1, BUS_SFX],
	&"lunge_tell": [1, -13.0, 0.06, 0.08, BUS_SFX],
	&"swarm_bite": [1, -12.0, 0.12, 0.05, BUS_SFX],
	&"spike_stab": [1, -10.0, 0.06, 0.1, BUS_SFX],
	&"pickup_heal": [1, -8.0, 0.0, 0.1, BUS_SFX],
	&"room_clear": [1, -9.0, 0.0, 0.3, BUS_SFX],
	&"portal_open": [1, -8.0, 0.0, 0.5, BUS_SFX],
	&"portal_enter": [1, -7.0, 0.0, 0.5, BUS_SFX],
	&"floor_start": [1, -8.0, 0.0, 0.5, BUS_SFX],
	&"boss_roar": [1, -5.0, 0.03, 0.8, BUS_SFX],
	&"ui_hover": [1, -24.0, 0.04, 0.04, BUS_UI],
	&"ui_click": [1, -12.0, 0.03, 0.04, BUS_UI],
	&"ui_confirm": [1, -12.0, 0.0, 0.1, BUS_UI],
	&"ui_back": [1, -12.0, 0.0, 0.1, BUS_UI],
	&"ui_pause": [1, -10.0, 0.0, 0.1, BUS_UI],
	&"rating_prompt": [1, -10.0, 0.0, 0.3, BUS_UI],
	# Per-archetype enemy voices (see ENEMY_SFX). The crawler keeps enemy_hurt / enemy_death / crawler_claw.
	&"enemy_hurt_pyro": [2, -12.0, 0.07, 0.035, BUS_SFX],
	&"enemy_hurt_brute": [2, -9.0, 0.05, 0.05, BUS_SFX],
	&"enemy_hurt_skirm": [2, -13.0, 0.07, 0.035, BUS_SFX],
	&"enemy_hurt_swarmer": [2, -15.0, 0.1, 0.03, BUS_SFX],
	&"enemy_hurt_boss": [2, -7.0, 0.04, 0.08, BUS_SFX],
	&"enemy_death_pyro": [1, -8.0, 0.06, 0.03, BUS_SFX],
	&"enemy_death_skirm": [1, -9.0, 0.06, 0.03, BUS_SFX],
	&"enemy_death_boss": [1, -2.0, 0.0, 0.5, BUS_SFX],
	&"skirm_slash": [2, -11.0, 0.06, 0.06, BUS_SFX],
	# The hero: kill-confirm hit and hurt-by-source (chosen automatically, see play())
	&"player_kill": [2, -4.0, 0.05, 0.04, BUS_SFX],
	&"player_hurt_fire": [1, -4.0, 0.04, 0.10, BUS_SFX],
	&"player_hurt_slam": [1, -3.0, 0.04, 0.10, BUS_SFX],
	&"player_hurt_bite": [1, -5.0, 0.05, 0.10, BUS_SFX],
	# Footsteps (scripts/audio/Footsteps.gd) and ambience one-shots
	&"footstep": [4, -22.0, 0.06, 0.08, BUS_SFX],
	&"amb_drip": [3, -20.0, 0.12, 1.0, BUS_AMBIENCE],
	&"amb_chain": [2, -24.0, 0.08, 2.0, BUS_AMBIENCE],
}

## Archetype key used by ENEMY_SFX for an Apex champion or the Final Boss.
const ARCHETYPE_BOSS := -1
## kind -> {Enemy.Archetype (or ARCHETYPE_BOSS): sound}. Missing archetypes fall back to the crawler row.
const ENEMY_SFX := {
	&"hurt": {
		Enemy.Archetype.MELEE_CRAWLER: &"enemy_hurt",
		Enemy.Archetype.RANGED_PYROMANCER: &"enemy_hurt_pyro",
		Enemy.Archetype.HEAVY_BRUTE: &"enemy_hurt_brute",
		Enemy.Archetype.AGILE_SKIRMISHER: &"enemy_hurt_skirm",
		Enemy.Archetype.SWARMER: &"enemy_hurt_swarmer",
		ARCHETYPE_BOSS: &"enemy_hurt_boss",
	},
	&"death": {
		Enemy.Archetype.MELEE_CRAWLER: &"enemy_death",
		Enemy.Archetype.RANGED_PYROMANCER: &"enemy_death_pyro",
		Enemy.Archetype.HEAVY_BRUTE: &"enemy_death_brute",
		Enemy.Archetype.AGILE_SKIRMISHER: &"enemy_death_skirm",
		Enemy.Archetype.SWARMER: &"enemy_death_swarmer",
		ARCHETYPE_BOSS: &"enemy_death_boss",
	},
	&"attack": {
		Enemy.Archetype.MELEE_CRAWLER: &"crawler_claw",
		Enemy.Archetype.RANGED_PYROMANCER: &"fireball_shoot",
		Enemy.Archetype.HEAVY_BRUTE: &"slam_impact",
		Enemy.Archetype.AGILE_SKIRMISHER: &"skirm_slash",
		Enemy.Archetype.SWARMER: &"swarm_bite",
		ARCHETYPE_BOSS: &"slam_impact_boss",
	},
	&"tell": {
		Enemy.Archetype.RANGED_PYROMANCER: &"fireball_charge",
		Enemy.Archetype.HEAVY_BRUTE: &"slam_windup",
		Enemy.Archetype.AGILE_SKIRMISHER: &"lunge_tell",
		ARCHETYPE_BOSS: &"slam_windup",
	},
}

## An attack sound played within LINK_MSEC of the hero's player_hurt picks its hurt variant.
const HURT_SOURCE_SFX := {
	&"fireball_impact": &"player_hurt_fire",
	&"slam_impact": &"player_hurt_slam",
	&"slam_impact_boss": &"player_hurt_slam",
	&"swarm_bite": &"player_hurt_bite",
}
## Sfx.hurt_source(&"fire" | &"slam" | &"bite") -> sound
const HURT_SOURCE_NAMES := {&"fire": &"player_hurt_fire", &"slam": &"player_hurt_slam", &"bite": &"player_hurt_bite"}
const LINK_MSEC := 60

## Music contexts
const MUSIC_NONE := &"none"
const MUSIC_MENU := &"menu"
const MUSIC_FLOOR := &"floor"
const MUSIC_BOSS := &"boss"
const MUSIC_VICTORY := &"victory"

const STEM_DB := {&"menu": -6.0, &"floor_calm": -7.0, &"floor_tension": -7.0, &"floor_combat": -7.0, &"boss": -7.0}
const STING_DB := -5.0
const CROSSFADE := 1.4        # seconds between contexts
const COMBAT_IN := 0.8        # combat stem fade-in time
const COMBAT_OUT := 3.0       # ... and fade-out time once the fight is over
const COMBAT_HOLD := 2.5      # stay "in combat" this long after the last aggroed enemy
const COMBAT_RADIUS := 560.0  # an aggroed enemy further than this from the player does not count
const BOSS_HOLD := 4.0
const DUCK_DB := -9.0         # music level under a sting
const PAUSE_CUTOFF := 900.0   # music low-pass while the game is paused

const AMBIENCE_FILE := "ambience_crypt"
const AMBIENCE_DB := -15.0
const AMBIENCE_FADE := 2.0        # seconds to fade the bed in / out
const AMBIENCE_PAUSED_GAIN := 0.4 # quieter (not silent) under the pause menu
const AMB_ONESHOT_GAP := Vector2(6.0, 15.0) # random seconds between drips / chain rattles

const POOL_SIZE := 20
const POOL_2D_SIZE := 16

## Player settings (separate from GameSettings so the consent file is never touched by audio).
static var settings_path: String = "user://forge_audio.cfg"
var master_volume: float = 0.9
var music_volume: float = 0.7
var sfx_volume: float = 0.85
var muted: bool = false

var music_context: StringName = MUSIC_NONE
var intensity: float = 0.0          # Judge difficulty 0..1 of the current floor -> tension stem
var combat_level: float = 0.0       # smoothed 0..1 -> combat stem
var in_combat: bool = false
var boss_engaged: bool = false      # an Apex champion is fighting the player on a normal floor

var _streams: Dictionary = {}       # path -> AudioStream (cache)
var _last_played: Dictionary = {}   # sfx name -> msec
var _last_variant: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool2d: Array[AudioStreamPlayer2D] = []
var _music: Dictionary = {}         # stem name -> AudioStreamPlayer
var _stem_gain: Dictionary = {}     # stem name -> current linear gain (0..1, before STEM_DB)
var _sting: AudioStreamPlayer
var _duck_until_msec: int = 0
var _duck_gain: float = 1.0
var _poll_timer: float = 0.0
var _last_aggro_msec: int = -100000
var _last_boss_msec: int = -100000
var _pause_filter: AudioEffectLowPassFilter
var _victory_pending: bool = false

var ambience_on: bool = false
var _ambience: AudioStreamPlayer
var _amb_gain: float = 0.0
var _amb_timer: float = 8.0
var _hurt_hint: StringName = &""
var _hurt_hint_msec: int = -100000
var _last_enemy_death_msec: int = -100000
var _hurt_pending: bool = false
var _hurt_args: Array = [1.0, 0.0]
## The sound the last player_hurt actually resolved to (for tests / debugging).
var last_player_hurt: StringName = &""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # music fades and the pause muffle run while paused
	ensure_buses()
	load_settings()
	apply_volumes()
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = BUS_SFX
		add_child(p)
		_pool.append(p)
	for i in range(POOL_2D_SIZE):
		var p2 := AudioStreamPlayer2D.new()
		p2.bus = BUS_SFX
		p2.max_distance = 1400.0
		p2.attenuation = 1.4
		p2.panning_strength = 0.7
		add_child(p2)
		_pool2d.append(p2)
	for stem in [&"menu", &"floor_calm", &"floor_tension", &"floor_combat", &"boss"]:
		var m := AudioStreamPlayer.new()
		m.bus = BUS_MUSIC
		m.stream = _load_music(String(stem))
		m.volume_db = -80.0
		add_child(m)
		_music[stem] = m
		_stem_gain[stem] = 0.0
	_sting = AudioStreamPlayer.new()
	_sting.bus = BUS_MUSIC
	_sting.volume_db = STING_DB
	add_child(_sting)
	_sting.finished.connect(_on_sting_finished)
	_ambience = AudioStreamPlayer.new()
	_ambience.bus = BUS_AMBIENCE
	_ambience.volume_db = -80.0
	_ambience.stream = _load_music(AMBIENCE_FILE)
	_make_loop(_ambience.stream)
	add_child(_ambience)
	if ambience_on:
		set_ambience(true)
	get_tree().node_added.connect(_on_node_added)
	if music_context != MUSIC_NONE: # set_music() arrived before the players existed
		var ctx := music_context
		music_context = MUSIC_NONE
		set_music(ctx)

# --------------------------------------------------------------------------------------------
# Buses and settings
# --------------------------------------------------------------------------------------------

## Creates the Music / SFX / UI / Ambience buses if the project's bus layout does not have them.
func ensure_buses() -> void:
	for b in [BUS_MUSIC, BUS_SFX, BUS_UI, BUS_AMBIENCE]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, b)
			AudioServer.set_bus_send(idx, BUS_SFX if b == BUS_AMBIENCE else &"Master")
	var mi := AudioServer.get_bus_index(BUS_MUSIC)
	for e in range(AudioServer.get_bus_effect_count(mi)):
		if AudioServer.get_bus_effect(mi, e) is AudioEffectLowPassFilter:
			_pause_filter = AudioServer.get_bus_effect(mi, e)
			AudioServer.set_bus_effect_enabled(mi, e, false)
	if _pause_filter == null:
		_pause_filter = AudioEffectLowPassFilter.new()
		_pause_filter.cutoff_hz = PAUSE_CUTOFF
		AudioServer.add_bus_effect(mi, _pause_filter)
		AudioServer.set_bus_effect_enabled(mi, AudioServer.get_bus_effect_count(mi) - 1, false)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		master_volume = clampf(float(cfg.get_value("audio", "master", master_volume)), 0.0, 1.0)
		music_volume = clampf(float(cfg.get_value("audio", "music", music_volume)), 0.0, 1.0)
		sfx_volume = clampf(float(cfg.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
		muted = bool(cfg.get_value("audio", "muted", muted))

func save_settings() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("audio", "muted", muted)
	return cfg.save(settings_path) == OK

## kind: &"master" | &"music" | &"sfx" (sfx also drives the UI bus). value 0..1 (perceptual).
func set_volume(kind: StringName, value: float, save: bool = true) -> void:
	value = clampf(value, 0.0, 1.0)
	match kind:
		&"master": master_volume = value
		&"music": music_volume = value
		&"sfx": sfx_volume = value
	apply_volumes()
	if save:
		save_settings()

func get_volume(kind: StringName) -> float:
	match kind:
		&"master": return master_volume
		&"music": return music_volume
		&"sfx": return sfx_volume
	return 0.0

func set_muted(on: bool, save: bool = true) -> void:
	muted = on
	apply_volumes()
	if save:
		save_settings()

func toggle_mute() -> void:
	set_muted(not muted)

## Slider position -> dB with a perceptual (squared) curve, so 50 % sounds like half as loud.
static func slider_to_db(v: float) -> float:
	return -80.0 if v <= 0.001 else linear_to_db(v * v)

func apply_volumes() -> void:
	var m := AudioServer.get_bus_index(&"Master")
	AudioServer.set_bus_volume_db(m, slider_to_db(master_volume))
	AudioServer.set_bus_mute(m, muted)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BUS_MUSIC), slider_to_db(music_volume))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BUS_SFX), slider_to_db(sfx_volume))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BUS_UI), slider_to_db(sfx_volume))
	volumes_changed.emit()

# --------------------------------------------------------------------------------------------
# Sound effects
# --------------------------------------------------------------------------------------------

func has_sfx(sfx_name: StringName) -> bool:
	return SFX.has(sfx_name)

## Plays a sound effect without position (player actions, UI). pitch multiplies the jitter.
## player_hurt is resolved at the end of the frame (so the attack sound that caused it, often played
## just after the damage, can pick the fire / slam / bite variant); player_hit becomes player_kill
## when an enemy died in the same instant.
func play(sfx_name: StringName, pitch: float = 1.0, volume_offset_db: float = 0.0) -> bool:
	if sfx_name == &"player_hurt" and not _pool.is_empty():
		if not _hurt_pending:
			_hurt_pending = true
			_hurt_args = [pitch, volume_offset_db]
			call_deferred(&"_flush_player_hurt")
		return true
	if sfx_name == &"player_hit" and Time.get_ticks_msec() - _last_enemy_death_msec <= LINK_MSEC:
		sfx_name = &"player_kill"
	return _play_now(sfx_name, pitch, volume_offset_db)

func _play_now(sfx_name: StringName, pitch: float, volume_offset_db: float) -> bool:
	var stream := _pick_stream(sfx_name)
	if stream == null:
		return false
	var row: Array = SFX[sfx_name]
	var p := _free_player()
	p.stream = stream
	p.bus = row[4]
	p.volume_db = float(row[1]) + volume_offset_db
	p.pitch_scale = pitch * (1.0 + randf_range(-row[2], row[2]))
	p.play()
	return true

## Plays a sound effect in the world: quieter and panned when it happens away from the camera.
func play_at(sfx_name: StringName, world_pos: Vector2, pitch: float = 1.0, volume_offset_db: float = 0.0) -> bool:
	var stream := _pick_stream(sfx_name)
	if stream == null:
		return false
	var row: Array = SFX[sfx_name]
	var p := _free_player_2d()
	p.stream = stream
	p.bus = row[4]
	p.global_position = world_pos
	p.volume_db = float(row[1]) + volume_offset_db + 2.0 # 2D players lose ~2 dB to panning
	p.pitch_scale = pitch * (1.0 + randf_range(-row[2], row[2]))
	p.play()
	return true

## An enemy's own sound. kind: &"hurt" | &"death" | &"attack" | &"tell"; archetype: Enemy.Archetype
## value; boss: an Apex champion or the Final Boss (uses the boss row whatever its archetype).
func play_enemy(kind: StringName, archetype: int, world_pos: Vector2, boss: bool = false, pitch: float = 1.0,
		volume_offset_db: float = 0.0) -> bool:
	var sfx_name := resolve_enemy_sfx(kind, archetype, boss)
	if sfx_name == &"":
		return false
	return play_at(sfx_name, world_pos, pitch, volume_offset_db)

func resolve_enemy_sfx(kind: StringName, archetype: int, boss: bool = false) -> StringName:
	var table: Dictionary = ENEMY_SFX.get(kind, {})
	var key: int = ARCHETYPE_BOSS if boss else archetype
	var sfx_name: StringName = table.get(key, table.get(Enemy.Archetype.MELEE_CRAWLER, &""))
	if sfx_name == &"" and boss: # no boss row for this kind: use the archetype's own
		sfx_name = table.get(archetype, &"")
	return sfx_name if SFX.has(sfx_name) else &""

## Explicit hint for the hero's next hurt sound: &"fire" | &"slam" | &"bite".
func hint_hurt_source(source: StringName) -> void:
	if HURT_SOURCE_NAMES.has(source):
		_hurt_hint = HURT_SOURCE_NAMES[source]
		_hurt_hint_msec = Time.get_ticks_msec()

func _flush_player_hurt() -> void:
	_hurt_pending = false
	var sfx_name := &"player_hurt"
	if _hurt_hint != &"" and Time.get_ticks_msec() - _hurt_hint_msec <= LINK_MSEC:
		sfx_name = _hurt_hint
	_hurt_hint = &""
	last_player_hurt = sfx_name
	_play_now(sfx_name, float(_hurt_args[0]), float(_hurt_args[1]))

## Remembers the context a sound gives to the hero's hit / hurt sounds (before rate limiting).
func _note(sfx_name: StringName) -> void:
	if HURT_SOURCE_SFX.has(sfx_name):
		_hurt_hint = HURT_SOURCE_SFX[sfx_name]
		_hurt_hint_msec = Time.get_ticks_msec()
	elif String(sfx_name).begins_with("enemy_death"):
		_last_enemy_death_msec = Time.get_ticks_msec()

func _pick_stream(sfx_name: StringName) -> AudioStream:
	if _pool.is_empty():
		return null # not ready yet
	if not SFX.has(sfx_name):
		push_warning("[Audio] unknown sound '%s'" % sfx_name)
		return null
	_note(sfx_name)
	var row: Array = SFX[sfx_name]
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(sfx_name, -100000)) < int(float(row[3]) * 1000.0):
		return null # rate limit: the same sound stacking in one frame only gets louder and harsher
	_last_played[sfx_name] = now
	var variants: int = row[0]
	var file := String(sfx_name)
	if variants > 1:
		var v := randi() % variants
		if v == int(_last_variant.get(sfx_name, -1)):
			v = (v + 1) % variants
		_last_variant[sfx_name] = v
		file += "_%d" % (v + 1)
	return _load_sfx(file)

func _load_sfx(file: String) -> AudioStream:
	for ext in [".wav", ".ogg"]:
		var s := _load_cached(SFX_DIR + file + ext)
		if s != null:
			return s
	push_warning("[Audio] missing file %s%s.wav" % [SFX_DIR, file])
	return null

func _load_music(file: String) -> AudioStream:
	for ext in [".ogg", ".wav"]:
		var s := _load_cached(MUSIC_DIR + file + ext)
		if s != null:
			return s
	push_warning("[Audio] missing music %s%s.ogg" % [MUSIC_DIR, file])
	return null

func _load_cached(path: String) -> AudioStream:
	if _streams.has(path):
		return _streams[path]
	if not ResourceLoader.exists(path):
		return null
	var s := load(path) as AudioStream
	_streams[path] = s
	return s

func _free_player() -> AudioStreamPlayer:
	for p in _pool:
		if not p.playing:
			return p
	var oldest: AudioStreamPlayer = _pool.pop_front() # steal the voice that started first
	oldest.stop()
	_pool.append(oldest)
	return oldest

func _free_player_2d() -> AudioStreamPlayer2D:
	for p in _pool2d:
		if not p.playing:
			return p
	var oldest: AudioStreamPlayer2D = _pool2d.pop_front()
	oldest.stop()
	_pool2d.append(oldest)
	return oldest

# --------------------------------------------------------------------------------------------
# Music
# --------------------------------------------------------------------------------------------

## Switches the music: MUSIC_MENU, MUSIC_FLOOR, MUSIC_BOSS, MUSIC_VICTORY or MUSIC_NONE.
## Re-entering MUSIC_FLOOR on a new floor keeps the loop running (no restart between floors).
func set_music(context: StringName) -> void:
	if context == music_context:
		return
	music_context = context
	_victory_pending = false
	boss_engaged = false
	_last_boss_msec = -100000
	match context:
		MUSIC_MENU:
			_start_stems([&"menu"])
		MUSIC_FLOOR:
			_start_stems([&"floor_calm", &"floor_tension", &"floor_combat"])
		MUSIC_BOSS:
			_start_stems([&"boss"])
		MUSIC_VICTORY:
			_victory_pending = true
			play_sting(&"sting_victory", false)
		_:
			pass
	set_ambience(context == MUSIC_FLOOR or context == MUSIC_BOSS)

## The crypt ambience bed (on with the floor / boss music, off in menus). Fades in and out.
func set_ambience(on: bool) -> void:
	ambience_on = on
	if on and _ambience != null and _ambience.stream != null and not _ambience.playing:
		_amb_gain = 0.0
		_ambience.volume_db = -80.0
		_ambience.play()
		_amb_timer = randf_range(AMB_ONESHOT_GAP.x * 0.5, AMB_ONESHOT_GAP.y * 0.5)

## Biome tone (Biome.gd "ambience_pitch"): the same bed pitched down reads deeper / colder.
func set_ambience_pitch(pitch: float) -> void:
	if _ambience != null:
		_ambience.pitch_scale = clampf(pitch, 0.5, 1.5)

func is_ambience_playing() -> bool:
	return _ambience != null and _ambience.playing

static func _make_loop(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		if w.loop_mode == AudioStreamWAV.LOOP_DISABLED or w.loop_end <= 0:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(round(w.get_length() * float(w.mix_rate)))

func _process_ambience(delta: float) -> void:
	if _ambience == null:
		return
	var paused := get_tree().paused
	var target := (AMBIENCE_PAUSED_GAIN if paused else 1.0) if ambience_on else 0.0
	_amb_gain = move_toward(_amb_gain, target, delta / AMBIENCE_FADE)
	_ambience.volume_db = -80.0 if _amb_gain <= 0.001 else linear_to_db(_amb_gain) + AMBIENCE_DB
	if not ambience_on and _amb_gain <= 0.001 and _ambience.playing:
		_ambience.stop()
	if ambience_on and not paused:
		_amb_timer -= delta
		if _amb_timer <= 0.0:
			_amb_timer = randf_range(AMB_ONESHOT_GAP.x, AMB_ONESHOT_GAP.y)
			play_ambient_oneshot()

## A drip or chain rattle somewhere around the player (panned), or centred without a player.
func play_ambient_oneshot() -> bool:
	var sfx_name := &"amb_drip" if randf() < 0.7 else &"amb_chain"
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player and player.is_inside_tree():
		var pos := player.global_position + Vector2.from_angle(randf() * TAU) * randf_range(200.0, 520.0)
		return play_at(sfx_name, pos, randf_range(0.85, 1.1))
	return play(sfx_name, randf_range(0.85, 1.1))

## Judge-predicted difficulty of the floor (0..1): drives the tension stem.
func set_intensity(value: float) -> void:
	intensity = clampf(value, 0.0, 1.0)

## Target linear gain of each stem for the current state.
func stem_targets() -> Dictionary:
	var t := {&"menu": 0.0, &"floor_calm": 0.0, &"floor_tension": 0.0, &"floor_combat": 0.0, &"boss": 0.0}
	match music_context:
		MUSIC_MENU:
			t[&"menu"] = 1.0
		MUSIC_FLOOR:
			if boss_engaged:
				t[&"boss"] = 1.0
			else:
				t[&"floor_calm"] = 1.0 - 0.25 * combat_level
				# Easy floors are calm; from ~2 stars upward the tension layer creeps in, full at ~4.4 stars
				t[&"floor_tension"] = smoothstep(0.3, 0.85, intensity) * (1.0 - 0.4 * combat_level)
				t[&"floor_combat"] = combat_level
		MUSIC_BOSS:
			t[&"boss"] = 1.0
		MUSIC_VICTORY:
			pass
	return t

func _start_stems(stems: Array) -> void:
	if _music.is_empty():
		return # called before _ready (a scene built in the same frame); _ready starts the music
	# Stems of one group start on the same frame and have the same length, so they stay locked.
	var already := true
	for s in stems:
		var p: AudioStreamPlayer = _music[s]
		if not p.playing:
			already = false
	if already:
		return
	for s in stems:
		var p: AudioStreamPlayer = _music[s]
		if p.stream:
			if p.stream is AudioStreamOggVorbis:
				(p.stream as AudioStreamOggVorbis).loop = true
			elif p.stream is AudioStreamWAV:
				(p.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			_stem_gain[s] = 0.0
			p.volume_db = -80.0
			p.play()

## One-shot music cue (sting_victory, sting_defeat, sting_ppo, sting_boss) on top of the music.
func play_sting(sting_name: StringName, duck: bool = true) -> bool:
	var s := _load_music(String(sting_name))
	if s == null or _sting == null:
		return false
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = false
	_sting.stream = s
	_sting.play()
	if duck:
		_duck_until_msec = Time.get_ticks_msec() + int(s.get_length() * 1000.0 * 0.8)
	return true

func _on_sting_finished() -> void:
	if _victory_pending:
		_victory_pending = false
		music_context = MUSIC_MENU
		_start_stems([&"menu"])

func _process(delta: float) -> void:
	_poll_timer -= delta
	if _poll_timer <= 0.0:
		_poll_timer = 0.2
		_poll_combat()
	# Combat stem: quick in, slow out
	var want := 1.0 if in_combat else 0.0
	var rate := (1.0 / COMBAT_IN) if want > combat_level else (1.0 / COMBAT_OUT)
	combat_level = move_toward(combat_level, want, rate * delta)
	# Ducking under stings
	var duck_target := 10.0 ** (DUCK_DB / 20.0) if (Time.get_ticks_msec() < _duck_until_msec and _sting.playing) else 1.0
	_duck_gain = move_toward(_duck_gain, duck_target, delta * 1.5)
	# Stem gains
	var targets := stem_targets()
	for s in _music.keys():
		var g: float = _stem_gain[s]
		g = move_toward(g, targets[s], delta / CROSSFADE)
		_stem_gain[s] = g
		var p: AudioStreamPlayer = _music[s]
		p.volume_db = -80.0 if g <= 0.001 else linear_to_db(g * _duck_gain) + float(STEM_DB[s])
		if g <= 0.001 and targets[s] == 0.0 and p.playing and not _stem_group_active(s):
			p.stop()
	_process_ambience(delta)
	# Pause muffle
	var mi := AudioServer.get_bus_index(BUS_MUSIC)
	for e in range(AudioServer.get_bus_effect_count(mi)):
		if AudioServer.get_bus_effect(mi, e) == _pause_filter:
			AudioServer.set_bus_effect_enabled(mi, e, get_tree().paused)

## Floor stems keep running while the floor context is active (even when silent) so they stay in sync.
func _stem_group_active(stem: StringName) -> bool:
	if music_context == MUSIC_FLOOR and stem in [&"floor_calm", &"floor_tension", &"floor_combat"]:
		return true
	return false

## Combat = an enemy near the player is out of its idle wander. Apex champions switch to the boss theme.
func _poll_combat() -> void:
	var now := Time.get_ticks_msec()
	if music_context != MUSIC_FLOOR or get_tree().paused:
		if music_context != MUSIC_FLOOR:
			in_combat = false
		return
	var player := get_tree().get_first_node_in_group("player") as Node2D
	var aggro := false
	var boss := false
	if player and player.is_visible_in_tree():
		for e in get_tree().get_nodes_in_group("enemies"):
			if not (e is Enemy) or e.is_dying or e.current_health <= 0.0:
				continue
			if e.global_position.distance_to(player.global_position) > COMBAT_RADIUS * (1.6 if e.is_apex else 1.0):
				continue
			if e.current_state != Enemy.State.WANDER:
				aggro = true
				if e.is_apex:
					boss = true
	if aggro:
		_last_aggro_msec = now
	if boss:
		_last_boss_msec = now
	in_combat = now - _last_aggro_msec < int(COMBAT_HOLD * 1000.0)
	boss_engaged = now - _last_boss_msec < int(BOSS_HOLD * 1000.0)
	if boss_engaged:
		_start_stems([&"boss"]) # no-op while it is already playing; it fades out by itself later

# --------------------------------------------------------------------------------------------
# UI sounds for every button/slider in the game, without touching each menu script
# --------------------------------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		var b := node as BaseButton
		if not b.pressed.is_connected(_on_ui_pressed):
			b.pressed.connect(_on_ui_pressed)
			b.mouse_entered.connect(_on_ui_hover.bind(b))
	elif node is Slider:
		var sl := node as Slider
		if not sl.value_changed.is_connected(_on_ui_slider):
			sl.value_changed.connect(_on_ui_slider)

func _on_ui_pressed() -> void:
	play(&"ui_click")

func _on_ui_hover(b: BaseButton) -> void:
	if is_instance_valid(b) and not b.disabled:
		play(&"ui_hover")

func _on_ui_slider(_v: float) -> void:
	play(&"ui_hover")

## M toggles mute anywhere (menus, runs, pause).
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M \
			and not event.ctrl_pressed and not event.alt_pressed:
		toggle_mute()
