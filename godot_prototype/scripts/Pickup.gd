class_name Pickup
extends Area2D

signal pickup_collected(pickup_type: String)

@export var heal_amount: float = 35.0
var bob_offset: float = 0.0

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
var base_scale: Vector2 = Vector2(2, 2)
## Magical glow: a small rose light and rising pixel sparkles (cosmetic, scripts/env/EnvArt.gd).
const GLOW_COLOR := Color(1.0, 0.42, 0.5)
var glow_light: PointLight2D = null

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	if not sprite and has_node("AnimatedSprite2D"):
		sprite = $AnimatedSprite2D
	if sprite:
		base_scale = sprite.scale
		sprite.frame = randi() % 4 # desync multiple flasks
		sprite.play(&"idle")
	glow_light = EnvArt.make_light(GLOW_COLOR, 0.65, 56.0, true)
	glow_light.name = "GlowLight"
	glow_light.position = Vector2(0, -6)
	add_child(glow_light)
	var sp := EnvArt.sparkles(Color(1.0, 0.65, 0.7), 5, 1.4, 9.0)
	sp.name = "Sparkles"
	sp.position = Vector2(0, -6)
	sp.preprocess = 1.4
	add_child(sp)

func _process(delta: float) -> void:
	bob_offset += delta * 3.5
	if sprite:
		# Bob in whole art pixels (2 units) so the flask never sits between pixels
		sprite.position.y = -6.0 + round(sin(bob_offset) * 1.5) * 2.0
		# (no scale pulse: a 4 % scale wobble resamples the 16-px flask into uneven pixels; the
		# glow light pulse below carries the "magic" instead)
		sprite.scale = base_scale
		queue_redraw()
	if glow_light:
		glow_light.energy = 0.6 + sin(bob_offset * 1.8) * 0.12

func _draw() -> void:
	# Ground shadow that shrinks as the flask bobs up (stepped, art-pixel grid)
	var lift := (sin(bob_offset) + 1.0) * 0.5
	PixelDraw.shadow(self, Vector2(0, 8), 10.0 - lift * 2.0, 0.5 - lift * 0.12)

func _on_body_entered(body: Node2D) -> void:
	if body is Player:
		if body.current_health < body.max_health:
			body.heal(heal_amount)
			Sfx.play(&"pickup_heal")
			emit_signal("pickup_collected", "health")
			EnvArt.burst(get_parent(), position + Vector2(0, -6), Color(1.0, 0.5, 0.58), 16, 80.0)
			queue_free()
