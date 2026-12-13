## One-shot combat VFX: hit sparks, slam dust, death bursts. Everything is spawned into a world node
## (the room / enemy parent) and frees itself. Particles are programmatic CPUParticles2D squares
## (no texture = crisp pixel squares); the hit flash uses the CC0 spark strip in assets/sprites/vfx
## (see assets/sprites/CREDITS.md) when it is imported, otherwise particles only.
class_name ImpactFX
extends RefCounted

const SPARK_SHEET := "res://assets/sprites/vfx/hit_spark.png"
const SPARK_FRAMES := 9
static var _spark_tex: Texture2D = null
static var _spark_checked := false

static func _spark_texture() -> Texture2D:
	if not _spark_checked:
		_spark_checked = true
		if ResourceLoader.exists(SPARK_SHEET):
			_spark_tex = load(SPARK_SHEET) as Texture2D
	return _spark_tex

static func _ramp(c: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	g.add_point(0.35, c)
	return g

static func _particles(parent: Node, pos: Vector2, amount: int, lifetime: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.emitting = false # configure + position first; callers set emitting = true last
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.local_coords = false
	p.z_index = 20
	p.z_as_relative = false
	p.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	return p

## Spark burst where the player's blade connects. dir = hit direction (sparks fly along it).
static func hit_sparks(parent: Node, pos: Vector2, dir: Vector2, color: Color, big: bool = false) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := _particles(parent, pos, 14 if big else 9, 0.28)
	p.direction = dir if dir != Vector2.ZERO else Vector2.UP
	p.spread = 55.0
	p.initial_velocity_min = 110.0
	p.initial_velocity_max = 260.0 if big else 200.0
	p.damping_min = 500.0
	p.damping_max = 800.0
	p.gravity = Vector2(0, 120)
	# Fixed art-pixel sizes (2 units = 1 art pixel): in-between sizes read as blurry mixed scales.
	p.scale_amount_min = 2.0
	p.scale_amount_max = 2.0
	p.color_ramp = _ramp(color)
	p.emitting = true
	# Pixel spark flash sprite (CC0 strip, 9 frames of 32x32)
	var tex := _spark_texture()
	if tex:
		var s := Sprite2D.new()
		s.texture = tex
		s.hframes = SPARK_FRAMES
		s.frame = 0
		s.z_index = 21
		s.z_as_relative = false
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# x2 like every sprite; variety from flips (a free rotation would shear the pixels)
		s.scale = Vector2(2.0, 2.0)
		s.flip_h = randf() < 0.5
		s.flip_v = randf() < 0.5
		s.modulate = Color(1, 1, 1).lerp(color, 0.35)
		parent.add_child(s)
		s.global_position = pos.round()
		var tw := s.create_tween()
		tw.tween_property(s, "frame", SPARK_FRAMES - 1, 0.22)
		tw.tween_callback(s.queue_free)

## Ground-slam dust ring (brute / apex). radius = slam radius.
static func slam_dust(parent: Node, pos: Vector2, radius: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := _particles(parent, pos, 26 if radius > 100.0 else 18, 0.5)
	p.z_index = 8
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 14.0
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = radius * 1.2
	p.initial_velocity_max = radius * 2.2
	p.damping_min = radius * 3.0
	p.damping_max = radius * 4.5
	p.gravity = Vector2(0, -30)
	p.scale_amount_min = 4.0
	p.scale_amount_max = 4.0
	var g := Gradient.new()
	g.set_color(0, Color(0.85, 0.75, 0.6, 0.9))
	g.set_color(1, Color(0.45, 0.38, 0.3, 0.0))
	p.color_ramp = g
	p.emitting = true

## Burst of pixels when an enemy dies (archetype colour).
static func death_burst(parent: Node, pos: Vector2, color: Color, big: bool = false) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := _particles(parent, pos, 28 if big else 16, 0.55)
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 8.0 if not big else 16.0
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 190.0 if big else 150.0
	p.damping_min = 180.0
	p.damping_max = 300.0
	p.gravity = Vector2(0, -40)
	p.scale_amount_min = 4.0 if big else 2.0
	p.scale_amount_max = 4.0 if big else 2.0
	p.color_ramp = _ramp(color)
	p.emitting = true
