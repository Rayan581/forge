## Directional sword-slash VFX that follows the aim direction (the player sprite itself only flips
## left/right). Uses the CC0 "pixel art sword slash" sheet (3x3 frames of 64x47, see
## assets/sprites/CREDITS.md); falls back to a procedural crescent if the texture is missing.
## Added as a child of the Player so it moves with the swing; frees itself.
##
## Pixel consistency: the source sheet is drawn at 1 px = 1 unit, but every other sprite is 16-px
## art at x2. The sheet is therefore downsampled once (nearest, 2:1) to 32x23 frames and drawn at
## x2, so the slash pixels match the hero's pixels. The aim is snapped to 8 directions (a free
## rotation shears pixel art) and the crescent sits in FRONT of the hero at chest height instead of
## being centred on him, so it never hides the player sprite.
class_name SlashArc
extends Node2D

const SHEET := "res://assets/sprites/vfx/slash_arc.png"
const DURATION := 0.18
const FRAMES := 9
const SRC_FRAME := Vector2i(64, 47)
const HALF_FRAME := Vector2i(32, 23)
## Chest height of the hero sprite (Player.tscn: sprite at y -15, 32 px tall).
const CHEST_Y := -12.0
## Crescent centre in front of the hero (the visual reach; the hit query is unchanged).
const FORWARD := 30.0
static var _tex: Texture2D = null
static var _checked := false

var aim_angle: float = 0.0
var mirrored: bool = false
var tint: Color = Color(1.0, 0.96, 0.84, 0.82)
var _age: float = 0.0
var _sprite: Sprite2D = null

static func spawn(owner_node: Node2D, angle: float, mirror: bool) -> SlashArc:
	var s := SlashArc.new()
	s.aim_angle = angle
	s.mirrored = mirror
	owner_node.add_child(s)
	return s

## Half-resolution copy of the sheet (3x3 frames of 32x23), built once.
static func _sheet() -> Texture2D:
	if _checked:
		return _tex
	_checked = true
	if not ResourceLoader.exists(SHEET):
		return null
	var src := load(SHEET) as Texture2D
	if src == null:
		return null
	var img := src.get_image()
	if img == null:
		_tex = src
		return _tex
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var out := Image.create(HALF_FRAME.x * 3, HALF_FRAME.y * 3, false, Image.FORMAT_RGBA8)
	for fy in 3:
		for fx in 3:
			var fr := img.get_region(Rect2i(fx * SRC_FRAME.x, fy * SRC_FRAME.y, SRC_FRAME.x, SRC_FRAME.y))
			fr.resize(HALF_FRAME.x, HALF_FRAME.y, Image.INTERPOLATE_NEAREST)
			out.blit_rect(fr, Rect2i(Vector2i.ZERO, HALF_FRAME), Vector2i(fx * HALF_FRAME.x, fy * HALF_FRAME.y))
	_tex = ImageTexture.create_from_image(out)
	return _tex

func _ready() -> void:
	# Snap the visual to 8 directions (the hit itself still uses the exact aim).
	var snapped_angle: float = round(aim_angle / (PI / 4.0)) * (PI / 4.0)
	var dir := Vector2.from_angle(snapped_angle)
	# Below the hero when swinging upward (the blade passes behind him), above otherwise.
	z_index = 11 if dir.y < -0.3 else 13
	z_as_relative = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	position = Vector2(0, CHEST_Y)
	rotation = snapped_angle
	var tex := _sheet()
	if tex:
		_sprite = Sprite2D.new()
		_sprite.texture = tex
		_sprite.hframes = 3
		_sprite.vframes = 3
		_sprite.frame = 1 # frame 0 is a near-empty lead-in
		_sprite.flip_v = mirrored # alternate swing direction (top->bottom / bottom->top)
		_sprite.scale = Vector2(2, 2)
		# Vertical swings sit a little further out: the hero is taller than he is wide, so the
		# crescent tips would otherwise cross his head (up) or feet (down).
		_sprite.position = Vector2(FORWARD + round(8.0 * absf(dir.y)), 0)
		_sprite.modulate = tint
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_sprite)

func _process(delta: float) -> void:
	_age += delta
	var t := clampf(_age / DURATION, 0.0, 1.0)
	if _sprite:
		_sprite.frame = mini(1 + int(t * float(FRAMES - 1)), FRAMES - 1)
	if t >= 1.0:
		queue_free()
		return
	queue_redraw()

func _draw() -> void:
	if _sprite:
		return
	# Procedural fallback: a pixel crescent sweeping across the aim direction.
	var t := clampf(_age / DURATION, 0.0, 1.0)
	var half := PI / 2.6
	var sweep := -half + 2.0 * half * minf(t * 1.6, 1.0)
	var a0 := -half if not mirrored else half
	var a1 := sweep if not mirrored else -sweep
	var alpha := 1.0 - t * t
	PixelDraw.ring(self, Vector2(FORWARD - 20.0, 0), 34.0, Color(1, 0.97, 0.85, 0.9 * alpha), 2, 1.0, minf(a0, a1), maxf(a0, a1))
