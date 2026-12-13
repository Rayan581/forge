class_name DamageFloater
extends Node2D

## Combat number popup. Pixel look: aliasing-free font (antialiasing off) with a hard outline and a
## 2 px drop shadow. Pops in (scale overshoot), drifts up with a little random spread, then fades.
##   damage dealt  : yellow;  big hits (>= BIG_HIT) larger, orange, with a "!"
##   kill          : mark_kill() turns it into a bigger white-orange "KO"-style pop
##   damage taken  : red
##   heal          : green "+N"
## Main merges hits that land on the same spot within a few frames via add_amount() (no spam).

const BIG_HIT := 50.0
const LIFETIME := 0.75
const PIXEL_FONT_SIZE := 16

static var _font: Font = null

@onready var label: Label = $Label

var amount_total: float = 0.0
var is_player_damage: bool = false
var is_heal: bool = false
var is_kill: bool = false
var born_msec: int = 0
var _pop_tween: Tween = null
## Extra lift above the spawn point so the number clears the sprite + health bar.
const HEAD_CLEARANCE := 22.0
## Sideways lean for numbers on the player (damage taken / heals).
const SIDE_LEAN := 18.0
var _base: Vector2 = Vector2.ZERO
var _drift: Vector2 = Vector2.ZERO

static func _pixel_font() -> Font:
	if _font == null and ResourceLoader.exists("res://assets/fonts/Inter.ttf"):
		var base = load("res://assets/fonts/Inter.ttf")
		if base is FontFile:
			var f: FontFile = (base as FontFile).duplicate()
			f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
			f.hinting = TextServer.HINTING_NORMAL
			f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
			_font = f
	return _font

func setup(amount: float, p_is_player_damage: bool, p_is_heal: bool = false) -> void:
	if not label:
		label = $Label
	amount_total = amount
	is_player_damage = p_is_player_damage
	is_heal = p_is_heal
	born_msec = Time.get_ticks_msec()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var f := _pixel_font()
	if f:
		label.add_theme_font_override("font", f)
	label.add_theme_constant_override("outline_size", 5)
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.add_theme_constant_override("shadow_outline_size", 5)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	_restyle()
	_pop(1.0)

	# Start ABOVE the character's head, not on it: the spawn point is the body origin (feet), and
	# both the hero and the 16-px enemies are ~32 units tall plus a health bar. Numbers taken by the
	# player also lean to the side so they never sit on the hero sprite.
	_base = position + Vector2(0.0, -HEAD_CLEARANCE)
	if is_player_damage or is_heal:
		_base += Vector2(SIDE_LEAN if randf() < 0.5 else -SIDE_LEAN, -6.0)
	position = _base.round()
	# Upward drift with slight random spread, ease out; fade in the last third. The drift is tweened
	# on an offset and the node is placed on whole pixels each frame (no sub-pixel text shimmer).
	var drift_x := randf_range(-10.0, 10.0)
	var rise := randf_range(26.0, 34.0)
	var float_tween := create_tween().set_parallel(true)
	float_tween.tween_method(func(v: float) -> void: _drift.y = v, 0.0, -rise, LIFETIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	float_tween.tween_method(func(v: float) -> void: _drift.x = v, 0.0, drift_x, LIFETIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	float_tween.tween_property(self, "modulate:a", 0.0, LIFETIME * 0.35).set_delay(LIFETIME * 0.65)
	float_tween.chain().tween_callback(queue_free)

func _process(_delta: float) -> void:
	position = (_base + _drift).round()

## Merges another hit into this popup (same target, same moment): sums and re-pops.
func add_amount(amount: float) -> void:
	amount_total += amount
	_restyle()
	_pop(1.15)

## The hit that produced this popup killed its target.
func mark_kill() -> void:
	if is_kill:
		return
	is_kill = true
	_restyle()
	_pop(1.35)

func age_sec() -> float:
	return float(Time.get_ticks_msec() - born_msec) / 1000.0

func _restyle() -> void:
	var size := PIXEL_FONT_SIZE
	var col: Color
	var outline: Color
	if is_heal:
		label.text = "+%d" % int(round(amount_total))
		col = Color(0.35, 1.0, 0.45)
		outline = Color(0.03, 0.22, 0.08)
	elif is_player_damage:
		label.text = "-%d" % int(round(amount_total))
		col = Color(1.0, 0.3, 0.28)
		outline = Color(0.3, 0.02, 0.04)
		if amount_total >= 25.0:
			size = 20
	else:
		label.text = "%d" % int(round(amount_total))
		col = Color(1.0, 0.9, 0.35)
		outline = Color(0.3, 0.16, 0.02)
		if amount_total >= BIG_HIT:
			label.text += "!"
			col = Color(1.0, 0.6, 0.15)
			size = 20
		if is_kill:
			col = Color(1.0, 0.98, 0.9)
			outline = Color(0.55, 0.12, 0.02)
			size = 22
	label.add_theme_color_override("font_color", col)
	label.add_theme_color_override("font_outline_color", outline)
	label.add_theme_font_size_override("font_size", size)

func _pop(strength: float) -> void:
	if _pop_tween and _pop_tween.is_valid():
		_pop_tween.kill()
	scale = Vector2.ONE * 0.4
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "scale", Vector2.ONE * 1.3 * strength, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop_tween.tween_property(self, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
