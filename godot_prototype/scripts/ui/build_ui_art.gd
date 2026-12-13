# scripts/ui/build_ui_art.gd - regenerates the pixel-art 9-slice frames in res://assets/ui/.
# Not part of the game or the CI suite. Run once after changing the palette below:
#   godot --headless --path godot_prototype --script res://scripts/ui/build_ui_art.gd
# then let the editor (or `godot --headless --path godot_prototype --import`) import the PNGs.
#
# Every frame is drawn on a 12 x 12 "art pixel" grid and saved at 2x (24 x 24 px), so with the
# 1280x720 canvas_items stretch one art pixel is 2 px at 720p and 3 px at 1080p: always whole
# pixels, never blurred. ForgeUI.frame() slices them with an 8 px (4 art px) margin.
extends SceneTree

const ART := 12
const SCALE := 2
const OUT := "res://assets/ui/"

const CLEAR := Color(0, 0, 0, 0)
const OUTLINE := Color("05070c")
const GOLD := Color("f2c14e")
const GOLD_HI := Color("ffe29a")
const GOLD_LO := Color("a9781f")

func _initialize() -> void:
	# name: [outline, bevel_hi, bevel_lo, fill, stud]
	var frames := {
		# Menu / dialog card: stone bevel with small gold rivets in the corners.
		"frame_panel": [OUTLINE, Color("3d4867"), Color("181e2f"), Color(0.07, 0.09, 0.135, 0.97), Color("b48a3c")],
		# In-run HUD card: same stone, more see-through, no rivets.
		"frame_hud": [Color(OUTLINE, 0.9), Color(0.24, 0.28, 0.4, 0.95), Color(0.09, 0.11, 0.18, 0.95), Color(0.055, 0.07, 0.11, 0.8), CLEAR],
		# Inset well (cards inside a panel, keycaps, chips).
		"frame_inset": [Color(OUTLINE, 0.8), Color("141a28"), Color("2c354e"), Color(1, 1, 1, 0.035), CLEAR],
		# Secondary button states.
		"frame_btn": [OUTLINE, Color("36425f"), Color("161b2a"), Color("121826"), CLEAR],
		"frame_btn_hover": [OUTLINE, GOLD_HI, GOLD_LO, Color("2a2414"), CLEAR],
		"frame_btn_pressed": [OUTLINE, GOLD_LO, GOLD, Color("3a2f12"), CLEAR],
		"frame_btn_disabled": [Color(OUTLINE, 0.6), Color("222838"), Color("1a1f2c"), Color(0.07, 0.08, 0.11, 0.6), CLEAR],
		# Primary (gold) button states.
		"frame_primary": [OUTLINE, GOLD_HI, Color("b8862a"), GOLD, CLEAR],
		"frame_primary_hover": [OUTLINE, Color("fff2c8"), Color("c99a35"), Color("ffd774"), CLEAR],
		"frame_primary_pressed": [OUTLINE, Color("b8862a"), GOLD_HI, Color("d9a63a"), CLEAR],
		# Keyboard / gamepad focus ring: drawn on top of the state frame, so its centre is empty.
		"frame_focus": [CLEAR, Color("fff2c8"), Color("fff2c8"), CLEAR, CLEAR],
	}
	for n in frames.keys():
		var c: Array = frames[n]
		var img := _frame(c[0], c[1], c[2], c[3], c[4])
		img.resize(ART * SCALE, ART * SCALE, Image.INTERPOLATE_NEAREST)
		var err := img.save_png(OUT + n + ".png")
		print("%s.png  %s" % [n, "ok" if err == OK else "ERROR %d" % err])
	_icons()
	quit(0)

## Small pixel icons for the theme: toggle switch (on/off), checkbox (on/off), slider grabber.
## Each string row is one art pixel row; the legend maps characters to colours.
func _icons() -> void:
	var legend := {
		".": CLEAR, "o": OUTLINE, "k": Color("232b40"), "d": Color("161b2a"), "m": Color("5e6a84"),
		"w": Color("e8ecf4"), "g": GOLD, "h": GOLD_HI, "l": GOLD_LO, "e": Color("e8743b"),
	}
	var icons := {
		"toggle_off": [
			".oooooooooooo.",
			"okkkkkkkkkkkko",
			"okmmmmddddddko",
			"okmwwmddddddko",
			"okmwwmddddddko",
			"okmmmmddddddko",
			"okkkkkkkkkkkko",
			".oooooooooooo.",
		],
		"toggle_on": [
			".oooooooooooo.",
			"ollllllllllllo",
			"olggggggwwwwlo",
			"olgggggghwwwlo",
			"olgggggghwwwlo",
			"olggggggwwwwlo",
			"ollllllllllllo",
			".oooooooooooo.",
		],
		"check_off": [
			".oooooooo.",
			"okkkkkkkko",
			"okddddddko",
			"okddddddko",
			"okddddddko",
			"okddddddko",
			"okddddddko",
			"okddddddko",
			"okkkkkkkko",
			".oooooooo.",
		],
		"check_on": [
			".oooooooo.",
			"ollllllllo",
			"olgggggwlo",
			"olggggwwlo",
			"olwgggwglo",
			"olwwgwwglo",
			"olgwwwgglo",
			"olggwggglo",
			"ollllllllo",
			".oooooooo.",
		],
		"grabber": [
			".oooo.",
			"owwwwo",
			"owwwmo",
			"owwwmo",
			"ommmmo",
			".oooo.",
		],
		"grabber_hi": [
			".oooo.",
			"ohhhho",
			"ohhhgo",
			"ohhhgo",
			"oggggo",
			".oooo.",
		],
	}
	for n in icons.keys():
		var rows: Array = icons[n]
		var img := Image.create(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
		for y in rows.size():
			for x in rows[y].length():
				img.set_pixel(x, y, legend.get(rows[y][x], CLEAR))
		img.resize(img.get_width() * SCALE, img.get_height() * SCALE, Image.INTERPOLATE_NEAREST)
		var err := img.save_png(OUT + "icon_" + n + ".png")
		print("icon_%s.png  %s" % [n, "ok" if err == OK else "ERROR %d" % err])

## Pixel frame: 1 px outline with notched corners, a 1 px bevel ring (light top-left, dark
## bottom-right), solid fill, optional 1 px rivets just inside the corners.
func _frame(outline: Color, hi: Color, lo: Color, fill: Color, stud: Color) -> Image:
	var img := Image.create(ART, ART, false, Image.FORMAT_RGBA8)
	img.fill(CLEAR)
	var e := ART - 1
	for y in ART:
		for x in ART:
			var c := fill
			var corner := (x == 0 or x == e) and (y == 0 or y == e)
			if corner:
				c = CLEAR
			elif x == 0 or y == 0 or x == e or y == e:
				c = outline
			elif x == 1 or y == 1:
				c = hi if not ((x == e - 1 and y == 1) or (x == 1 and y == e - 1)) else hi.lerp(lo, 0.5)
				if (x == e - 1 or y == e - 1) and not (x == 1 and y == 1):
					c = hi.lerp(lo, 0.5)
			elif x == e - 1 or y == e - 1:
				c = lo
			img.set_pixel(x, y, c)
	# The bevel ring's own corners: outline-coloured so the notch reads as a rounded pixel corner.
	if outline.a > 0.0:
		for p in [Vector2i(1, 1), Vector2i(e - 1, 1), Vector2i(1, e - 1), Vector2i(e - 1, e - 1)]:
			var base: Color = img.get_pixelv(p)
			img.set_pixelv(p, base.lerp(outline, 0.35))
	if stud.a > 0.0:
		for p in [Vector2i(3, 3), Vector2i(e - 3, 3), Vector2i(3, e - 3), Vector2i(e - 3, e - 3)]:
			img.set_pixelv(p, stud)
	return img
