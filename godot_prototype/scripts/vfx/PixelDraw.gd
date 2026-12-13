## Pixel-grid drawing helpers for procedural VFX that sit next to the pixel art.
##
## Every sprite in FORGE is 16-px art drawn at an integer x2, so one "art pixel" is 2 world units.
## Vector draw_circle / draw_arc calls with 1.2-1.5 px widths render as soft, sub-pixel lines that do
## not match the sprites (and the 1280x720 -> window stretch makes them uneven). These helpers draw
## the same shapes as 2x2 blocks snapped to the art-pixel grid of the canvas item, so shadows, rings
## and telegraph edges look like they belong to the sprite sheet. Pure drawing: call from _draw().
class_name PixelDraw
extends RefCounted

const PX := 2.0

static func _snap(v: Vector2) -> Vector2:
	return (v / PX).floor() * PX

## Filled ellipse built from horizontal 2-unit rows (stepped edge, no anti-aliasing).
## Typical use: ground contact shadows (ry ~ 0.4 * rx).
static func ellipse(ci: CanvasItem, center: Vector2, rx: float, ry: float, color: Color) -> void:
	if rx < 1.0 or ry < 1.0 or color.a <= 0.0:
		return
	var c := _snap(center)
	var rows := int(ceil(ry / PX))
	for k in range(-rows, rows):
		var yc := (float(k) + 0.5) * PX
		var f := 1.0 - (yc * yc) / (ry * ry)
		if f <= 0.0:
			continue
		var half: float = round(rx * sqrt(f) / PX) * PX
		if half < PX:
			continue
		ci.draw_rect(Rect2(c.x - half, c.y + float(k) * PX, half * 2.0, PX), color)

## Two-tone contact shadow: a soft outer ellipse plus a darker core (reads as "grounded").
static func shadow(ci: CanvasItem, center: Vector2, rx: float, alpha: float = 0.42) -> void:
	var ry := maxf(rx * 0.4, PX * 2.0)
	var col := Color(0.03, 0.0, 0.05, alpha * 0.55)
	ellipse(ci, center, rx, ry, col)
	ellipse(ci, center, rx * 0.7, ry * 0.65, Color(0.03, 0.0, 0.05, alpha * 0.6))

## Ring of 2x2 pixels (radius r, optional vertical squash, optional arc a0..a1 in radians).
## thickness is in art pixels (1 = 2 units).
static func ring(ci: CanvasItem, center: Vector2, r: float, color: Color, thickness: int = 1,
		squash: float = 1.0, a0: float = 0.0, a1: float = TAU) -> void:
	if r < PX or color.a <= 0.0:
		return
	var c := _snap(center)
	var seen := {}
	for t in range(maxi(thickness, 1)):
		var rr := r - float(t) * PX
		if rr < PX:
			break
		var steps := maxi(int(ceil(absf(a1 - a0) * rr / (PX * 0.7))), 6)
		for i in range(steps + 1):
			var a := a0 + (a1 - a0) * float(i) / float(steps)
			var p := Vector2(cos(a) * rr, sin(a) * rr * squash)
			var q := Vector2i(int(round(p.x / PX)), int(round(p.y / PX)))
			if seen.has(q):
				continue
			seen[q] = true
			ci.draw_rect(Rect2(c + Vector2(q) * PX, Vector2(PX, PX)), color)

## Filled disc with an optional dithered (checkerboard) body: dither keeps big danger areas
## readable without hiding the floor or the enemies standing in them.
static func disc(ci: CanvasItem, center: Vector2, r: float, color: Color, dither: bool = false) -> void:
	if r < PX or color.a <= 0.0:
		return
	if not dither:
		ellipse(ci, center, r, r, color)
		return
	var c := _snap(center)
	var n := int(ceil(r / PX))
	for k in range(-n, n):
		var yc := (float(k) + 0.5) * PX
		var f := 1.0 - (yc * yc) / (r * r)
		if f <= 0.0:
			continue
		var half: int = int(round(r * sqrt(f) / PX))
		for i in range(-half, half):
			if (i + k) & 1:
				continue
			ci.draw_rect(Rect2(c.x + float(i) * PX, c.y + float(k) * PX, PX, PX), color)
