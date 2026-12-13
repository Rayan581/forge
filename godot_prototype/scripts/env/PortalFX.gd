## Exit-portal visuals: violet light, orbiting pixel motes, and the opening animation
## (burst + light swell + scale-up) played once when the exit room is cleared.
## Purely cosmetic; Room.gd still owns the open/closed logic and the escape trigger.
class_name PortalFX
extends Node2D

const VIOLET := Color(0.78, 0.5, 1.0)
const CLOSED_ENERGY := 0.35
const OPEN_ENERGY := 1.15

var sprite: Sprite2D
var light: PointLight2D
var glow_light: PointLight2D
var motes: CPUParticles2D
var is_open: bool = false
var _primed: bool = false
var _activating: bool = false
var _t: float = 0.0

func setup(p_sprite: Sprite2D) -> void:
	sprite = p_sprite
	z_index = 1
	light = EnvArt.make_light(VIOLET, CLOSED_ENERGY, 170.0, true)
	light.name = "PortalLight"
	add_child(light)
	# Tight white-violet core so the vortex itself pops when open.
	glow_light = EnvArt.make_light(Color(0.95, 0.85, 1.0), 0.0, 60.0, false)
	glow_light.name = "PortalCore"
	add_child(glow_light)
	motes = CPUParticles2D.new()
	motes.name = "PortalMotes"
	motes.amount = 26
	motes.lifetime = 1.6
	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE_SURFACE
	motes.emission_sphere_radius = 46.0
	motes.gravity = Vector2.ZERO
	motes.orbit_velocity_min = 0.25
	motes.orbit_velocity_max = 0.45
	motes.radial_accel_min = -38.0
	motes.radial_accel_max = -20.0
	motes.scale_amount_min = 2.0
	motes.scale_amount_max = 3.0
	motes.color = VIOLET
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1.3, 1.2, 1.4, 1), Color(1, 1, 1, 0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	motes.color_ramp = ramp
	add_child(motes)
	_apply_steady()

## Next set_open() snaps to its state without animating (call when the room is (re)built).
func reset() -> void:
	_primed = false

## Called every frame by Room with the current portal state. The first call after setup()/reset()
## snaps; afterwards a closed -> open change plays the activation animation once.
func set_open(open: bool) -> void:
	if not _primed:
		_primed = true
		is_open = open
		_apply_steady()
		return
	if open == is_open:
		return
	is_open = open
	if open:
		_play_activation()
	elif not _activating:
		_apply_steady()

func _apply_steady() -> void:
	if light:
		light.energy = OPEN_ENERGY if is_open else CLOSED_ENERGY
	if glow_light:
		glow_light.energy = 0.7 if is_open else 0.0
	if motes:
		motes.speed_scale = 1.0 if is_open else 0.35
		motes.modulate = Color(1, 1, 1, 1.0 if is_open else 0.45)

func _play_activation() -> void:
	_activating = true
	EnvArt.burst(self, Vector2.ZERO, Color(0.9, 0.7, 1.0), 44, 150.0)
	EnvArt.burst(self, Vector2.ZERO, Color(1.0, 1.0, 1.0), 16, 90.0)
	motes.speed_scale = 1.0
	motes.modulate = Color(1, 1, 1, 1)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(light, "energy", 2.6, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(light, "texture_scale", light.texture_scale * 1.5, 0.25)
	tw.tween_property(glow_light, "energy", 1.6, 0.25)
	if sprite:
		sprite.scale = Vector2(0.6, 0.6)
		tw.tween_property(sprite, "scale", Vector2(1.45, 1.45), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(sprite, "modulate", Color(1.6, 1.4, 1.8, 1.0), 0.2)
	tw.chain().tween_interval(0.05)
	var tw2 := tw.chain().set_parallel(true)
	tw2.tween_property(light, "energy", OPEN_ENERGY, 0.6)
	tw2.tween_property(light, "texture_scale", light.texture_scale, 0.6)
	tw2.tween_property(glow_light, "energy", 0.7, 0.6)
	if sprite:
		tw2.tween_property(sprite, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)
		tw2.tween_property(sprite, "modulate", Color(1.1, 1.0, 1.2, 1.0), 0.5)
	tw2.chain().tween_callback(func(): _activating = false)

func _process(delta: float) -> void:
	_t += delta
	if sprite == null:
		return
	sprite.rotation += delta * (2.2 if is_open else 0.9)
	if _activating:
		return
	if is_open:
		var pulse := 1.0 + sin(_t * 5.5) * 0.07
		sprite.scale = Vector2(pulse, pulse)
		sprite.modulate = Color(1.1, 1.0, 1.2, 1.0)
		if light:
			light.energy = OPEN_ENERGY + sin(_t * 3.1) * 0.12
	else:
		sprite.scale = Vector2(0.85, 0.85)
		sprite.modulate = Color(0.5, 0.35, 0.6, 0.45)
		if light:
			light.energy = CLOSED_ENERGY + sin(_t * 1.7) * 0.05
