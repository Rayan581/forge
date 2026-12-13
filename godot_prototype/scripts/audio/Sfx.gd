## Static shortcut to the AudioManager autoload: `Sfx.play(&"player_swing")`.
## Every call is a no-op when the autoload is not there (tools, scripts run outside the game), so game
## code never has to check. See AudioManager.gd for the sound list and the music model.
class_name Sfx
extends RefCounted

static func manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(^"AudioManager")

## Non-positional sound (player actions, UI).
static func play(sfx_name: StringName, pitch: float = 1.0, volume_offset_db: float = 0.0) -> void:
	var am := manager()
	if am:
		am.play(sfx_name, pitch, volume_offset_db)

## Sound at a world position (enemies, hazards, projectiles): quieter and panned off-screen.
static func play_at(sfx_name: StringName, world_pos: Vector2, pitch: float = 1.0, volume_offset_db: float = 0.0) -> void:
	var am := manager()
	if am:
		am.play_at(sfx_name, world_pos, pitch, volume_offset_db)

## &"menu" | &"floor" | &"boss" | &"victory" | &"none"
static func music(context: StringName) -> void:
	var am := manager()
	if am:
		am.set_music(context)

## One-shot music cue: &"sting_victory", &"sting_defeat", &"sting_ppo", &"sting_boss".
static func sting(sting_name: StringName) -> void:
	var am := manager()
	if am:
		am.play_sting(sting_name)

## The Judge's predicted difficulty of the floor (0..1): raises the music's tension layer.
static func intensity(value: float) -> void:
	var am := manager()
	if am:
		am.set_intensity(value)

## An enemy's own sound, chosen by archetype: kind &"hurt" | &"death" | &"attack" | &"tell",
## archetype = Enemy.Archetype value, boss = Apex champion / Final Boss (uses the boss voice).
## e.g. `Sfx.play_enemy(&"hurt", archetype, global_position, is_apex or is_final_boss)`
static func play_enemy(kind: StringName, archetype: int, world_pos: Vector2, boss: bool = false, pitch: float = 1.0) -> void:
	var am := manager()
	if am:
		am.play_enemy(kind, archetype, world_pos, boss, pitch)

## Tells the audio what is about to hurt the hero (&"fire" | &"slam" | &"bite"), for attacks that
## make no sound of their own at the moment of the hit. Call it just before player.take_damage().
static func hurt_source(source: StringName) -> void:
	var am := manager()
	if am:
		am.hint_hurt_source(source)

## The current biome's ambience tone: pitch of the ambience bed (1.0 = Crypt; lower = deeper/colder).
static func biome_tone(pitch: float) -> void:
	var am := manager()
	if am and am.has_method("set_ambience_pitch"):
		am.set_ambience_pitch(pitch)

## The crypt ambience bed. Normally automatic (on with Sfx.music(&"floor") / &"boss", off otherwise).
static func ambience(on: bool) -> void:
	var am := manager()
	if am:
		am.set_ambience(on)
