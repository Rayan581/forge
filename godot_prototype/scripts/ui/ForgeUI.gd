## Shared look for FORGE menus and overlays: palette, fonts, one Theme, and widget factories.
##
## Every screen (main menu, pause, settings, consent, floor rating, victory, HUD, floor splash,
## developer overlay) sets `theme = ForgeUI.theme()` on its root Control, so buttons, panels,
## toggles, sliders and tooltips all come from ONE Theme resource built here. Variants are theme
## type variations (PrimaryButton, TabButton, GhostButton, HudPanel, InsetPanel), not per-node
## StyleBox copies. Frames are pixel-art 9-slices (assets/ui/frame_*.png, drawn by
## scripts/ui/build_ui_art.gd) so the UI matches the game's pixel art.
class_name ForgeUI
extends RefCounted

# Palette: deep night-blue stone, ember gold accent.
const BG := Color("0a0e16")
const PANEL := Color(0.07, 0.09, 0.135, 0.96)
const PANEL_SOFT := Color(1.0, 1.0, 1.0, 0.035)
const BORDER := Color("273149")
const GOLD := Color("f2c14e")
const GOLD_HI := Color("ffd774")
const EMBER := Color("e8743b")
const TEXT := Color("e8ecf4")
const MUTED := Color("97a2b8")
const DIM := Color("5e6a84")
const INK := Color("1b1406")
const GREEN := Color("6fd39b")
const CRIMSON := Color("d9434b")
const VIOLET := Color("a77bf0")
const CYAN := Color("5ec8f0")

## 9-slice margin of the frame PNGs (4 art pixels at 2x).
const FRAME_MARGIN := 8.0
const UI_DIR := "res://assets/ui/"

static var _cinzel: Font = null
static var _inter: Font = null
static var _pixel: Font = null
static var _theme: Theme = null
static var _frames: Dictionary = {}

static func cinzel() -> Font:
	if _cinzel == null and ResourceLoader.exists("res://assets/fonts/Cinzel.ttf"):
		_cinzel = load("res://assets/fonts/Cinzel.ttf")
	return _cinzel

static func inter() -> Font:
	if _inter == null and ResourceLoader.exists("res://assets/fonts/Inter.ttf"):
		_inter = load("res://assets/fonts/Inter.ttf")
	return _inter

## Jersey 10 (OFL): numbers and short read-outs in the HUD and cards. Clear pixel digits
## (a 5 never reads as an S). Falls back to Inter.
static func pixel() -> Font:
	if _pixel == null:
		_pixel = load("res://assets/fonts/Jersey10.ttf") if ResourceLoader.exists("res://assets/fonts/Jersey10.ttf") else inter()
	return _pixel

## Cinzel with extra letter spacing, for titles and small all-caps overlines.
static func spaced(base: Font, spacing: int) -> Font:
	if base == null:
		return null
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = spacing
	return fv

# ------------------------------------------------------------------------------------------------
# Theme
# ------------------------------------------------------------------------------------------------

## Pixel 9-slice frame from assets/ui/<name>.png with the given content padding (cached).
## Returns a flat fallback if the PNG is missing, so the UI never breaks.
static func frame(name: String, pad_x: float = 12.0, pad_y: float = 8.0) -> StyleBox:
	var key := "%s/%d/%d" % [name, int(pad_x), int(pad_y)]
	if _frames.has(key):
		return _frames[key]
	var path := UI_DIR + name + ".png"
	var sb: StyleBox
	if ResourceLoader.exists(path):
		var st := StyleBoxTexture.new()
		st.texture = load(path)
		st.set_texture_margin_all(FRAME_MARGIN)
		st.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
		st.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
		sb = st
	else:
		sb = pixel_box(PANEL, BORDER, 2, 0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	_frames[key] = sb
	return sb

static func _icon(name: String) -> Texture2D:
	var path := UI_DIR + "icon_" + name + ".png"
	return load(path) if ResourceLoader.exists(path) else null

## The one FORGE Theme. Built once from the palette above; assign it to each screen's root Control.
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	if inter():
		t.default_font = inter()
	t.default_font_size = 15

	t.set_color("font_color", "Label", TEXT)

	# --- Button (secondary): stone frame, lights up gold. Focus ring drawn on top of the state.
	var cin := spaced(cinzel(), 1)
	t.set_stylebox("normal", "Button", frame("frame_btn", 16, 8))
	t.set_stylebox("hover", "Button", frame("frame_btn_hover", 16, 8))
	t.set_stylebox("pressed", "Button", frame("frame_btn_pressed", 16, 8))
	t.set_stylebox("hover_pressed", "Button", frame("frame_btn_pressed", 16, 8))
	t.set_stylebox("disabled", "Button", frame("frame_btn_disabled", 16, 8))
	t.set_stylebox("focus", "Button", frame("frame_focus", 16, 8))
	if cin:
		t.set_font("font", "Button", cin)
	t.set_font_size("font_size", "Button", 16)
	t.set_color("font_color", "Button", TEXT)
	for c in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", GOLD_HI)
	t.set_color("font_disabled_color", "Button", DIM)
	t.set_color("font_outline_color", "Button", Color(0, 0, 0, 0))

	# --- PrimaryButton: the gold call-to-action.
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", frame("frame_primary", 16, 8))
	t.set_stylebox("hover", "PrimaryButton", frame("frame_primary_hover", 16, 8))
	t.set_stylebox("pressed", "PrimaryButton", frame("frame_primary_pressed", 16, 8))
	t.set_stylebox("hover_pressed", "PrimaryButton", frame("frame_primary_pressed", 16, 8))
	t.set_font_size("font_size", "PrimaryButton", 19)
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(c, "PrimaryButton", INK)

	# --- TabButton: plain text, gold underline when selected.
	t.set_type_variation("TabButton", "Button")
	var idle := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0)
	idle.content_margin_left = 14
	idle.content_margin_right = 14
	idle.content_margin_top = 10
	idle.content_margin_bottom = 12
	var active := idle.duplicate() as StyleBoxFlat
	active.border_color = GOLD
	active.border_width_bottom = 3
	var hover := idle.duplicate() as StyleBoxFlat
	hover.border_color = Color(GOLD, 0.4)
	hover.border_width_bottom = 3
	t.set_stylebox("normal", "TabButton", idle)
	t.set_stylebox("hover", "TabButton", hover)
	t.set_stylebox("pressed", "TabButton", active)
	t.set_stylebox("hover_pressed", "TabButton", active)
	t.set_stylebox("focus", "TabButton", hover)
	if inter():
		t.set_font("font", "TabButton", inter())
	t.set_font_size("font_size", "TabButton", 15)
	t.set_color("font_color", "TabButton", MUTED)
	t.set_color("font_hover_color", "TabButton", TEXT)
	t.set_color("font_focus_color", "TabButton", TEXT)
	t.set_color("font_pressed_color", "TabButton", GOLD)
	t.set_color("font_hover_pressed_color", "TabButton", GOLD)

	# --- GhostButton: text-only link (Skip, status chip). Focus shows an underline.
	t.set_type_variation("GhostButton", "Button")
	var ghost := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0)
	ghost.set_content_margin_all(4)
	var ghost_f := ghost.duplicate() as StyleBoxFlat
	ghost_f.border_color = Color(GOLD, 0.7)
	ghost_f.border_width_bottom = 2
	for s in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(s, "GhostButton", ghost)
	t.set_stylebox("focus", "GhostButton", ghost_f)
	if inter():
		t.set_font("font", "GhostButton", inter())
	t.set_font_size("font_size", "GhostButton", 13)
	t.set_color("font_color", "GhostButton", DIM)
	for c in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(c, "GhostButton", TEXT)

	# --- CheckButton (toggle switch) and CheckBox: pixel icons, quiet row highlight.
	var clear := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0)
	clear.set_content_margin_all(6)
	var row_hover := _flat(PANEL_SOFT, Color(0, 0, 0, 0), 0)
	row_hover.set_content_margin_all(6)
	var row_focus := _flat(Color(GOLD, 0.06), Color(GOLD, 0.75), 2)
	row_focus.set_content_margin_all(6)
	for type in ["CheckButton", "CheckBox"]:
		t.set_stylebox("normal", type, clear)
		t.set_stylebox("pressed", type, clear)
		t.set_stylebox("disabled", type, clear)
		t.set_stylebox("hover", type, row_hover)
		t.set_stylebox("hover_pressed", type, row_hover)
		t.set_stylebox("focus", type, row_focus)
		if inter():
			t.set_font("font", type, inter())
		t.set_font_size("font_size", type, 15)
		for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			t.set_color(c, type, TEXT)
		t.set_color("font_disabled_color", type, DIM)
		t.set_constant("h_separation", type, 12)
	var ton := _icon("toggle_on")
	var toff := _icon("toggle_off")
	if ton and toff:
		for k in ["checked", "checked_disabled"]:
			t.set_icon(k, "CheckButton", ton)
		for k in ["unchecked", "unchecked_disabled"]:
			t.set_icon(k, "CheckButton", toff)
	var con := _icon("check_on")
	var coff := _icon("check_off")
	if con and coff:
		for k in ["checked", "checked_disabled"]:
			t.set_icon(k, "CheckBox", con)
		for k in ["unchecked", "unchecked_disabled"]:
			t.set_icon(k, "CheckBox", coff)

	# --- HSlider: chunky pixel track, ember fill, gold when hovered/focused.
	t.set_stylebox("slider", "HSlider", _flat(Color(BORDER, 1.0), Color("05070c"), 0, 3))
	t.set_stylebox("grabber_area", "HSlider", _flat(EMBER, Color(0, 0, 0, 0), 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", _flat(GOLD, Color(0, 0, 0, 0), 0, 3))
	var ring := _flat(Color(0, 0, 0, 0), Color(GOLD, 0.8), 2)
	ring.expand_margin_left = 8
	ring.expand_margin_right = 8
	ring.expand_margin_top = 4
	ring.expand_margin_bottom = 4
	t.set_stylebox("focus", "HSlider", ring)
	var gr := _icon("grabber")
	var grh := _icon("grabber_hi")
	if gr and grh:
		t.set_icon("grabber", "HSlider", gr)
		t.set_icon("grabber_highlight", "HSlider", grh)
		t.set_icon("grabber_disabled", "HSlider", gr)

	# --- Panels: menu card, HUD card, inset well.
	t.set_stylebox("panel", "PanelContainer", frame("frame_panel", 0, 0))
	t.set_type_variation("HudPanel", "PanelContainer")
	t.set_stylebox("panel", "HudPanel", frame("frame_hud", 14, 10))
	t.set_type_variation("InsetPanel", "PanelContainer")
	t.set_stylebox("panel", "InsetPanel", frame("frame_inset", 18, 16))

	# --- Tooltips and separators.
	t.set_stylebox("panel", "TooltipPanel", frame("frame_panel", 12, 8))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 13)
	var line := StyleBoxLine.new()
	line.color = Color(BORDER, 0.9)
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	var vline := line.duplicate() as StyleBoxLine
	vline.vertical = true
	t.set_stylebox("separator", "VSeparator", vline)
	_theme = t
	return t

## Crisp flat box (no rounding, no anti-aliasing) used inside the theme where no frame fits.
static func _flat(bg: Color, border: Color, border_w: int, pad: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.anti_aliasing = false
	s.set_content_margin_all(pad)
	return s

# ------------------------------------------------------------------------------------------------
# Widgets
# ------------------------------------------------------------------------------------------------

static func label(text: String, size: int, color: Color = TEXT, heading: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	var f := cinzel() if heading else inter()
	if f:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

## Pixel-font label for numbers and short HUD read-outs, with a hard 1 px drop shadow.
static func pixel_label(text: String, size: int, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", pixel())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l

## Wrapping paragraph with a fixed width (wrapping labels need a width to lay out).
static func paragraph(text: String, size: int, width: float, color: Color = MUTED) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	l.add_theme_constant_override("line_spacing", 3)
	return l

## Small spaced all-caps label above a title.
static func overline(text: String, color: Color = EMBER) -> Label:
	var l := label(text.to_upper(), 12, color)
	var f := spaced(inter(), 3)
	if f:
		l.add_theme_font_override("font", f)
	return l

## Flat box. Kept for callers that need a tinted state (rating buttons, accent banners); it is
## drawn pixel-crisp (tiny stepped corners, no anti-aliasing) to sit with the frame art.
static func box(radius: int = 14, bg: Color = PANEL, border: Color = BORDER, border_w: int = 1, pad: int = 0) -> StyleBoxFlat:
	var s := pixel_box(bg, border, maxi(border_w, 1) if border_w > 0 else 0, pad)
	if radius <= 0:
		s.set_corner_radius_all(0)
	return s

## Pixel-style flat box: 2 px stepped corners (corner_detail 1), no anti-aliasing.
static func pixel_box(bg: Color, border: Color, border_w: int = 2, pad: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(2)
	s.corner_detail = 1
	s.anti_aliasing = false
	s.set_content_margin_all(pad)
	return s

## Menu / dialog card (themed pixel frame) with inner padding.
static func panel(pad: int = 32) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", frame("frame_panel", pad, pad))
	return p

static func vbox(sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func hbox(sep: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## primary = filled gold call-to-action; otherwise a quiet stone button that lights up gold.
## Style comes from the theme (PrimaryButton / Button); this only sets size, focus and juice.
static func button(text: String, primary: bool = false, min_size: Vector2 = Vector2(300, 50)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		b.theme_type_variation = &"PrimaryButton"
	hover_grabs_focus(b)
	juice(b)
	return b

## Tab header button: plain text, gold underline when selected.
static func tab_button(text: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.theme_type_variation = &"TabButton"
	hover_grabs_focus(b)
	return b

## Text-only button (Skip, status chips).
static func ghost_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = &"GhostButton"
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b

## A keyboard/mouse key drawn as a small pixel keycap.
static func keycap(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", frame("frame_btn", 10, 3))
	var l := label(text, 13, TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(14, 0)
	p.add_child(l)
	return p

## Row of input hints: [[key, what it does], ...] drawn as small keycaps with a caption.
static func key_hint(pairs: Array, centered: bool = false) -> HBoxContainer:
	var row := hbox(16)
	if centered:
		row.alignment = BoxContainer.ALIGNMENT_CENTER
	for p in pairs:
		var h := hbox(6)
		var cap := keycap(str(p[0]))
		cap.modulate = Color(1, 1, 1, 0.8)
		h.add_child(cap)
		var l := label(str(p[1]), 13, DIM)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(l)
		row.add_child(h)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row

## Thin horizontal rule.
static func rule(width: float = 0.0, color: Color = BORDER) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(width, 2)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

## Full-screen translucent backdrop that also swallows clicks to whatever is below.
static func dimmer(alpha: float = 0.72) -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(BG, alpha)
	d.set_anchors_preset(Control.PRESET_FULL_RECT)
	d.mouse_filter = Control.MOUSE_FILTER_STOP
	return d

## Toggle switch styled by the theme (pixel switch icon, readable label).
static func toggle(text: String, on: bool) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_ALL
	c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hover_grabs_focus(c)
	return c

## Mouse hover moves keyboard focus too, so mouse and keyboard/gamepad never highlight two
## different buttons at once.
static func hover_grabs_focus(c: Control) -> void:
	c.mouse_entered.connect(func():
		if c.is_visible_in_tree() and c.focus_mode != Control.FOCUS_NONE and not c.has_focus():
			c.grab_focus())

## Restrained button feedback: a small nudge when focus arrives, a squash on press. Scale only
## (pivot at the centre), so it never fights the parent container's layout.
static func juice(b: Control) -> void:
	b.focus_entered.connect(func(): _bump(b, 1.035, 0.16))
	b.focus_exited.connect(func(): _bump(b, 1.0, 0.1))
	if b is BaseButton:
		(b as BaseButton).button_down.connect(func(): _bump(b, 0.97, 0.06))
		(b as BaseButton).button_up.connect(func(): _bump(b, 1.035 if b.has_focus() else 1.0, 0.12))

static func _bump(b: Control, to: float, dur: float) -> void:
	if not b.is_inside_tree():
		return
	var old = b.get_meta("_juice_tw") if b.has_meta("_juice_tw") else null
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	b.pivot_offset = b.size * 0.5
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2(to, to), dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	b.set_meta("_juice_tw", tw)

## Links controls into one up/down (or left/right) focus loop: arrows, D-pad and stick wrap around
## from the last item to the first. Pass the controls in visual order.
static func chain_focus(items: Array, vertical: bool = true, wrap: bool = true) -> void:
	var list: Array = items.filter(func(x): return x is Control and (x as Control).focus_mode != Control.FOCUS_NONE)
	var n := list.size()
	if n < 2:
		return
	# Without wrap the ends keep Godot's geometric neighbour (e.g. up from a page's first slider
	# still reaches the tab row above it).
	for i in range(n):
		var c: Control = list[i]
		if wrap or i > 0:
			var prev: Control = list[(i - 1 + n) % n]
			if vertical:
				c.focus_neighbor_top = c.get_path_to(prev)
				c.focus_previous = c.get_path_to(prev)
			else:
				c.focus_neighbor_left = c.get_path_to(prev)
		if wrap or i < n - 1:
			var next: Control = list[(i + 1) % n]
			if vertical:
				c.focus_neighbor_bottom = c.get_path_to(next)
				c.focus_next = c.get_path_to(next)
			else:
				c.focus_neighbor_right = c.get_path_to(next)

## Slider setup shared by the settings screens (look comes from the theme's HSlider).
static func style_slider(s: HSlider) -> void:
	s.focus_mode = Control.FOCUS_ALL
	s.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hover_grabs_focus(s)

## Card that pops in: alpha fade plus a small scale-up around its centre. Use on a PanelContainer
## that is the only child of a CenterContainer (so scaling cannot fight the layout).
static func pop_in(card: Control, duration: float = 0.22) -> Tween:
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.96, 0.96)
	card.modulate.a = 0.0
	var tw := card.create_tween().set_parallel(true)
	tw.tween_property(card, "modulate:a", 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "scale", Vector2.ONE, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tw

## Fades a control in. Alpha only: position tweens would fight the parent container's layout.
static func fade_in(node: CanvasItem, duration: float = 0.28) -> Tween:
	node.modulate.a = 0.0
	var tw := node.create_tween()
	tw.tween_property(node, "modulate:a", 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return tw
