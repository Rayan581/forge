## Reusable treasure chest (closed -> opening -> open) for a future key / credits system.
## NOT spawned anywhere yet. Usage:
##     var chest := Chest.new()
##     chest.position = Vector2(0, -80)
##     room.entities_container.add_child(chest)
##     chest.opened.connect(func(c): ...)   # grant loot here
##     chest.open()                          # e.g. when the player uses a key nearby
## Set `open_on_touch = true` to open it when the player walks into it.
## Art: "2D Pixel Dungeon Asset Pack" chest frames (assets/sprites/props/chest/).
class_name Chest
extends Area2D

signal opened(chest: Chest)
signal player_nearby_changed(near: bool)

@export var open_on_touch: bool = false

var is_open: bool = false
var player_near: bool = false
var sprite: AnimatedSprite2D
var light: PointLight2D
var _shine: CPUParticles2D
var _t: float = 0.0

func _init() -> void:
	collision_layer = 0
	collision_mask = 1 # player
	z_index = 3
	z_as_relative = false

func _ready() -> void:
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 26.0
	cs.shape = circle
	add_child(cs)
	# Solid body so the chest is not walked through (wall layer, like the room walls).
	var body := StaticBody2D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	var bcs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(26, 18)
	bcs.shape = rect
	bcs.position = Vector2(0, 4)
	body.add_child(bcs)
	add_child(body)

	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = EnvArt.chest_frames()
	sprite.scale = Vector2(2, 2)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	sprite.play(&"idle")
	sprite.animation_finished.connect(_on_anim_finished)

	light = EnvArt.make_light(Color(1.0, 0.82, 0.45), 0.0, 90.0, true)
	light.position = Vector2(0, -6)
	add_child(light)
	_shine = EnvArt.sparkles(Color(1.0, 0.85, 0.4), 6, 1.2, 10.0)
	_shine.position = Vector2(0, -8)
	_shine.emitting = false
	add_child(_shine)

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	queue_redraw()

func _draw() -> void:
	draw_set_transform(Vector2(0, 14), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 15.0, Color(0, 0, 0, 0.4))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Plays the opening animation once: lid opens, gold burst, light swells, then a soft glow stays.
func open() -> void:
	if is_open:
		return
	is_open = true
	sprite.play(&"open")
	var tw := create_tween()
	tw.tween_property(sprite, "scale", Vector2(2.3, 1.8), 0.08)
	tw.tween_property(sprite, "scale", Vector2(1.9, 2.2), 0.1)
	tw.tween_property(sprite, "scale", Vector2(2, 2), 0.12).set_trans(Tween.TRANS_BACK)
	var lt := create_tween()
	lt.tween_property(light, "energy", 1.8, 0.25).set_delay(0.2)
	lt.tween_property(light, "energy", 0.7, 0.6)
	get_tree().create_timer(0.25).timeout.connect(func():
		if is_instance_valid(self):
			EnvArt.burst(self, Vector2(0, -10), Color(1.0, 0.85, 0.35), 26, 110.0)
			EnvArt.burst(self, Vector2(0, -10), Color(1.0, 1.0, 0.9), 10, 60.0)
			_shine.emitting = true
			opened.emit(self))

func _on_anim_finished() -> void:
	if sprite.animation == &"open":
		sprite.pause() # hold the last (open, glowing) frame

func _process(delta: float) -> void:
	_t += delta
	if is_open and light:
		light.energy = 0.7 + sin(_t * 2.4) * 0.1
	elif player_near and sprite:
		# Gentle "interactable" pulse while the player stands next to a closed chest.
		var k := 1.0 + (sin(_t * 6.0) * 0.5 + 0.5) * 0.25
		sprite.modulate = Color(k, k, k)

func _on_body_entered(b: Node2D) -> void:
	if b is Player:
		player_near = true
		player_nearby_changed.emit(true)
		if open_on_touch:
			open()

func _on_body_exited(b: Node2D) -> void:
	if b is Player:
		player_near = false
		player_nearby_changed.emit(false)
		if sprite:
			sprite.modulate = Color.WHITE
