## Shared, cached art helpers for the environment module (room decor, portal, pickups, chest).
## Everything here is cosmetic: textures/frames are built once and shared by every room.
class_name EnvArt
extends RefCounted

const TILESET: Texture2D = preload("res://assets/tiles/Dungeon_Tileset.png")
const SRC: int = 16

## Prop tiles in assets/tiles/Dungeon_Tileset.png (col,row). Transparent background.
const T_CRATE_METAL := Vector2i(8, 3)
const T_RUBBLE_BIG := Vector2i(9, 4)
const T_RUBBLE_SMALL := Vector2i(9, 5)
const T_COBWEB_CORNER := Vector2i(4, 6) # web in the top-left of the cell
const T_COBWEB_SMALL := Vector2i(5, 6) # small web, top-right of the cell
const T_BONES := Vector2i(8, 6)
const T_SHIELD := Vector2i(4, 7)
const T_SHACKLE := Vector2i(5, 7)
const T_SHACKLE_LONG := Vector2i(6, 7)
const T_SKULL := Vector2i(7, 7)
const T_CRATE_BROWN := Vector2i(0, 8)
const T_BOX_METAL := Vector2i(1, 8)
const T_BOX_SMALL := Vector2i(3, 8)
const T_SCONCE := Vector2i(2, 9)

## Room-type tint (subtle coloured fill light, never a recolour of the tiles). Index = RoomType.
const ROOM_TINTS: Array = [
	Color(0.55, 0.72, 1.0), # START: cool moonlight
	Color(1.0, 0.56, 0.38), # COMBAT: ember
	Color(0.55, 1.0, 0.5), # HAZARD: sickly green
	Color(1.0, 0.84, 0.42), # TREASURE: gold
	Color(0.78, 0.48, 1.0), # EXIT: arcane violet
]
const TORCH_COLOR := Color(1.0, 0.68, 0.36)
const CANDLE_COLOR := Color(1.0, 0.8, 0.5)

static var _atlas: Dictionary = {}
static var _frames: Dictionary = {}
static var _light_banded: Texture2D = null
static var _light_soft: Texture2D = null
static var _barrel: Texture2D = null

## 16x16 region of the dungeon tileset (draw/sprite it at scale 2).
static func tile(c: Vector2i) -> AtlasTexture:
	if not _atlas.has(c):
		var a := AtlasTexture.new()
		a.atlas = TILESET
		a.region = Rect2(c.x * SRC, c.y * SRC, SRC, SRC)
		_atlas[c] = a
	return _atlas[c]

## SpriteFrames from numbered PNGs (`pattern` has one %d, frames 1..count). Cached by key.
static func frames(key: String, anims: Array) -> SpriteFrames:
	if _frames.has(key):
		return _frames[key]
	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")
	# anims: [[name, pattern, count, fps, loop], ...]
	for a in anims:
		sf.add_animation(a[0])
		sf.set_animation_speed(a[0], a[3])
		sf.set_animation_loop(a[0], a[4])
		for i in range(1, int(a[2]) + 1):
			var path: String = a[1] % i
			if ResourceLoader.exists(path):
				sf.add_frame(a[0], load(path))
	_frames[key] = sf
	return sf

static func torch_frames() -> SpriteFrames:
	return frames("torch", [["burn", "res://assets/tiles/torch/torch_%d.png", 4, 8.0, true]])

static func side_torch_frames() -> SpriteFrames:
	return frames("side_torch", [["burn", "res://assets/sprites/props/side_torch/side_torch_%d.png", 4, 8.0, true]])

static func banner_frames() -> SpriteFrames:
	return frames("banner", [["wave", "res://assets/sprites/props/banner/banner_%d.png", 4, 5.0, true]])

static func candle_frames() -> SpriteFrames:
	return frames("candle", [["burn", "res://assets/sprites/props/candlestick/candlestick_%d.png", 4, 7.0, true]])

static func chest_frames() -> SpriteFrames:
	return frames("chest", [
		["idle", "res://assets/sprites/props/chest/chest_%d.png", 4, 5.0, true],
		["open", "res://assets/sprites/props/chest/chest_open_%d.png", 4, 9.0, false],
	])

## Radial light texture with hard, stepped bands (pixel-art friendly) for torches/candles.
static func light_banded() -> Texture2D:
	if _light_banded == null:
		_light_banded = _radial([0.0, 0.22, 0.4, 0.56, 0.7, 0.82, 0.92], [1.0, 0.78, 0.56, 0.38, 0.22, 0.1, 0.0], true)
	return _light_banded

## Smooth radial falloff for big room fill lights and the player's lantern.
static func light_soft() -> Texture2D:
	if _light_soft == null:
		_light_soft = _radial([0.0, 0.35, 0.7, 1.0], [1.0, 0.6, 0.18, 0.0], false)
	return _light_soft

static func _radial(offs: Array, vals: Array, banded: bool) -> Texture2D:
	var g := Gradient.new()
	var po := PackedFloat32Array()
	var pc := PackedColorArray()
	for i in offs.size():
		po.append(offs[i])
		var v: float = vals[i]
		pc.append(Color(v, v, v, 1.0 if v > 0.0 else 0.0))
	g.offsets = po
	g.colors = pc
	if banded:
		g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 96 if banded else 128
	t.height = t.width
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t

static func make_light(color: Color, energy: float, radius_px: float, banded: bool = true) -> PointLight2D:
	var l := PointLight2D.new()
	l.texture = light_banded() if banded else light_soft()
	l.color = color
	l.energy = energy
	# Texture spans `width` px; scale so the visible radius is roughly radius_px.
	var w: float = 96.0 if banded else 128.0
	l.texture_scale = radius_px * 2.0 / w
	l.shadow_enabled = false
	return l

## Programmatic 16x16 barrel in the tileset's palette (no barrel in the pack).
static func barrel() -> Texture2D:
	if _barrel != null:
		return _barrel
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var outline := Color8(34, 20, 28)
	var wood := Color8(139, 84, 56)
	var wood_d := Color8(101, 58, 42)
	var wood_l := Color8(171, 110, 72)
	var hoop := Color8(150, 160, 176)
	var hoop_d := Color8(98, 104, 122)
	# Body columns 3..12, rows 2..14 with a bulge in the middle rows.
	for y in range(2, 15):
		var bulge := 1 if (y >= 5 and y <= 11) else 0
		var x0 := 4 - bulge
		var x1 := 11 + bulge
		for x in range(x0, x1 + 1):
			var c := wood
			if x == x0 + 1: c = wood_l
			elif x >= x1 - 1: c = wood_d
			elif (x - x0) % 3 == 0: c = wood_d # stave lines
			if y == 4 or y == 12: c = hoop if x < x1 - 1 else hoop_d
			img.set_pixel(x, y, c)
		img.set_pixel(x0 - 1, y, outline)
		img.set_pixel(x1 + 1, y, outline)
	for x in range(3, 13):
		img.set_pixel(x, 1, outline)
		img.set_pixel(x, 15, outline)
	# Lid
	for x in range(5, 11):
		img.set_pixel(x, 2, wood_l)
		img.set_pixel(x, 3, wood_d)
	_barrel = ImageTexture.create_from_image(img)
	return _barrel

## Small pixel-square particle emitter (CPUParticles2D: works in every renderer and headless).
static func sparkles(color: Color, amount: int, lifetime: float, radius: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector2.UP
	p.spread = 25.0
	p.gravity = Vector2(0, -14)
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 12.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 3.0
	p.color = color
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	p.color_ramp = ramp
	return p

## One-shot burst left behind in `parent` (frees itself). Used for pickups / chest / portal.
static func burst(parent: Node, pos: Vector2, color: Color, amount: int = 18, speed: float = 70.0) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = amount
	p.lifetime = 0.6
	p.spread = 180.0
	p.gravity = Vector2(0, 40)
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = 40.0
	p.damping_max = 80.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	p.color = color
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	p.color_ramp = ramp
	p.position = pos
	p.z_index = 6
	p.z_as_relative = false
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
