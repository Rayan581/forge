class_name Hazard
extends Area2D

signal player_hit_hazard

@export var damage_amount: float = 12.0
@export var damage_interval: float = 0.75

var target_player: Player = null
var tick_timer: float = 0.0

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
var base_scale: Vector2 = Vector2(2, 2)
var _glint_phase: float = 0.0
var _t: float = 0.0

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if not sprite and has_node("AnimatedSprite2D"):
		sprite = $AnimatedSprite2D
	if sprite:
		base_scale = sprite.scale
		sprite.play(&"idle") # spikes are always armed: damage logic is unchanged
		# Readable in the dark: slightly over-bright steel (the room is under ambient darkness)
		sprite.self_modulate = Color(1.25, 1.2, 1.2)
	_glint_phase = randf() * TAU

## Drop shadow + a steady hazard border under the spike plate, and a periodic steel glint on top,
## so spikes read clearly under the dungeon's ambient darkness. Cosmetic only.
## Palette rule: pulsing orange/red is reserved for enemy attack telegraphs ("about to hit"); an
## always-armed trap gets a STEADY dull rust border with hazard-stripe corner ticks instead.
const RUST := Color(0.62, 0.24, 0.16, 0.55)
const RUST_DARK := Color(0.16, 0.05, 0.06, 0.6)
func _draw() -> void:
	draw_rect(Rect2(-14, -12, 32, 32), Color(0.03, 0.0, 0.05, 0.45)) # drop shadow, offset down-right
	# 1-art-pixel border just outside the plate, with darker corner ticks (2-unit grid)
	draw_rect(Rect2(-18, -18, 36, 2), RUST)
	draw_rect(Rect2(-18, 16, 36, 2), RUST)
	draw_rect(Rect2(-18, -16, 2, 32), RUST)
	draw_rect(Rect2(16, -16, 2, 32), RUST)
	for c in [Vector2(-18, -18), Vector2(12, -18), Vector2(-18, 14), Vector2(12, 14)]:
		draw_rect(Rect2(c, Vector2(6, 4)), RUST_DARK)

func _process(delta: float) -> void:
	_t += delta
	if sprite:
		# Brief glint sweeping the spike tips every few seconds
		var g := maxf(0.0, sin(_t * 1.3 + _glint_phase) - 0.92) * 12.0
		sprite.modulate = Color(1.0 + g, 1.0 + g, 1.0 + g * 1.1)
	if target_player:
		tick_timer -= delta
		if tick_timer <= 0.0:
			tick_timer = damage_interval
			var push_dir = (target_player.global_position - global_position).normalized()
			if push_dir == Vector2.ZERO:
				push_dir = Vector2.UP
			target_player.take_damage(damage_amount, push_dir * 0.75)
			emit_signal("player_hit_hazard")
			Sfx.play_at(&"spike_stab", global_position)
			# Spike stab: retract-and-punch-out animation plus a scale punch
			if sprite:
				sprite.play(&"stab")
				var tw = create_tween()
				tw.tween_property(sprite, "scale", base_scale * 1.15, 0.06)
				tw.tween_property(sprite, "scale", base_scale, 0.1)
				tw.tween_callback(func(): if is_instance_valid(sprite) and not sprite.is_playing(): sprite.play(&"idle"))

func _on_body_entered(body: Node2D) -> void:
	if body is Player:
		target_player = body
		tick_timer = 0.05 # Immediate damage upon stepping on spikes

func _on_body_exited(body: Node2D) -> void:
	if body == target_player:
		target_player = null
