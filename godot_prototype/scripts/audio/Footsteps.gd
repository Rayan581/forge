## Footstep sounds for a CharacterBody2D. Add it as a child (the Player does this in _ready):
##     add_child(Footsteps.new())
## It plays a soft stone step every `stride_px` pixels travelled, so steps come faster the faster the
## parent moves, alternating a left / right pitch over the four `footstep` variants. It is silent
## while the parent stands still, is dashing (`is_dashing`), is dead (`current_health <= 0` or
## `is_dying`), is hidden, or the game is paused. No-op without the AudioManager autoload (via Sfx).
class_name Footsteps
extends Node

## Emitted on every step (whether or not the AudioManager is there to play it).
signal stepped(left_foot: bool)

@export var sound: StringName = &"footstep"
## Pixels travelled per step at any speed: the step interval is stride_px / speed.
@export var stride_px: float = 42.0
## Below this speed the parent counts as standing still.
@export var min_speed: float = 30.0
## Never step faster than this, however fast the parent is pushed (knockback).
@export var min_interval: float = 0.16
## Play in the world (panned, for enemies) instead of non-positionally (the player).
@export var positional: bool = false
@export var volume_offset_db: float = 0.0

var steps_played: int = 0
var _travel: float = 0.0
var _since_last: float = 0.0
var _left: bool = false

func _ready() -> void:
	_travel = stride_px * 0.5 # the first step lands half a stride after starting to move

func _physics_process(delta: float) -> void:
	tick(delta)

## Advances the step clock by delta seconds (called every physics frame; public for tests).
func tick(delta: float) -> void:
	_since_last += delta
	var body := get_parent() as CharacterBody2D
	if body == null or not can_step(body):
		_travel = stride_px * 0.5
		return
	var speed := body.velocity.length()
	if speed < min_speed:
		_travel = stride_px * 0.5
		return
	_travel += speed * delta
	if _travel >= stride_px and _since_last >= min_interval:
		_travel = fmod(_travel, stride_px)
		_step(body)

func can_step(body: Node) -> bool:
	if not body.is_inside_tree() or not (body as CanvasItem).is_visible_in_tree():
		return false
	if body.get("is_dashing") == true or body.get("is_dying") == true:
		return false
	var hp = body.get("current_health")
	if hp != null and float(hp) <= 0.0:
		return false
	return true

func _step(body: Node2D) -> void:
	_left = not _left
	_since_last = 0.0
	steps_played += 1
	var pitch := 0.96 if _left else 1.04
	if positional:
		Sfx.play_at(sound, body.global_position, pitch, volume_offset_db)
	else:
		Sfx.play(sound, pitch, volume_offset_db)
	stepped.emit(_left)
