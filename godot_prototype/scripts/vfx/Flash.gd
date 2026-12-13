## Sprite flash helper (wraps scripts/vfx/flash.gdshader). All sprites share ONE ShaderMaterial and
## the flash values are per-node instance uniforms, so many enemies still batch together.
class_name Flash
extends RefCounted

const SHADER := preload("res://scripts/vfx/flash.gdshader")

## Colour language for enemy attack telegraphs (shared by Enemy.gd drawing and tints):
## orange = attack incoming (wind-up), red = about to hit (last ~30 % of the wind-up).
const TELL_ORANGE := Color(1.0, 0.58, 0.12)
const TELL_RED := Color(1.0, 0.12, 0.08)
const DASH_CYAN := Color(0.45, 0.9, 1.0)
## Silhouette rim colours (flash.gdshader rim_*): cool moonlight for enemies, warm for the hero so
## the player is the one warm-lit figure in a cool-rimmed crowd.
const RIM_ENEMY := Color(0.72, 0.8, 1.0)
const RIM_PLAYER := Color(1.0, 0.9, 0.7)

static var _shared: ShaderMaterial = null

## Gives the sprite the shared flash material. Returns the sprite (pass it to set_flash).
static func install(sprite: CanvasItem) -> CanvasItem:
	if sprite == null:
		return null
	if _shared == null:
		_shared = ShaderMaterial.new()
		_shared.shader = SHADER
	sprite.material = _shared
	sprite.set_instance_shader_parameter(&"flash_amount", 0.0)
	return sprite

static func set_flash(sprite: CanvasItem, amount: float, color: Color = Color.WHITE) -> void:
	if sprite == null or not is_instance_valid(sprite):
		return
	sprite.set_instance_shader_parameter(&"flash_amount", clampf(amount, 0.0, 1.0))
	sprite.set_instance_shader_parameter(&"flash_color", color)

## Silhouette rim light (readability against the dark floor). amount 0 disables it.
static func set_rim(sprite: CanvasItem, amount: float, color: Color = RIM_ENEMY) -> void:
	if sprite == null or not is_instance_valid(sprite):
		return
	sprite.set_instance_shader_parameter(&"rim_amount", clampf(amount, 0.0, 1.0))
	sprite.set_instance_shader_parameter(&"rim_color", color)

## Telegraph colour for wind-up progress p in [0,1]: orange, turning red (and pulsing) near the hit.
static func tell_color(p: float) -> Color:
	if p < 0.7:
		return TELL_ORANGE
	var k := clampf((p - 0.7) / 0.3, 0.0, 1.0)
	return TELL_ORANGE.lerp(TELL_RED, k)
