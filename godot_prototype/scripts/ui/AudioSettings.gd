## Volume controls (Master / Music / Effects sliders + Mute), shared by the pause menu and the
## main menu's Sound tab. Values live in AudioManager and are saved to user://forge_audio.cfg.
class_name AudioSettings
extends VBoxContainer

const ROWS := [[&"master", "Master"], [&"music", "Music"], [&"sfx", "Effects"]]

var _sliders: Dictionary = {}
var _mute: CheckButton
var _label_width: float

func _init(label_width: float = 110.0, slider_width: float = 220.0) -> void:
	_label_width = label_width
	add_theme_constant_override("separation", 10)
	for row in ROWS:
		var h := ForgeUI.hbox(14)
		var l := ForgeUI.label(row[1], 15, ForgeUI.TEXT)
		l.custom_minimum_size = Vector2(label_width, 0)
		h.add_child(l)
		var s := HSlider.new()
		s.min_value = 0.0
		s.max_value = 1.0
		s.step = 0.05
		s.custom_minimum_size = Vector2(slider_width, 24)
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ForgeUI.style_slider(s)
		var pct := ForgeUI.pixel_label("", 22, ForgeUI.MUTED)
		pct.custom_minimum_size = Vector2(44, 0)
		var kind: StringName = row[0]
		s.value_changed.connect(func(v: float):
			pct.text = "%d%%" % int(round(v * 100.0))
			var am := Sfx.manager()
			if am:
				am.set_volume(kind, v))
		h.add_child(s)
		h.add_child(pct)
		add_child(h)
		_sliders[kind] = s
	_mute = ForgeUI.toggle("Mute all sound  (M)", false)
	_mute.toggled.connect(func(on: bool):
		var am := Sfx.manager()
		if am and am.muted != on:
			am.set_muted(on))
	add_child(_mute)
	refresh()

func _ready() -> void:
	visibility_changed.connect(refresh)
	var am := Sfx.manager()
	if am:
		am.volumes_changed.connect(refresh)

## The focusable controls in visual order (sliders, then the mute toggle), for focus chaining.
func focusables() -> Array:
	var out: Array = []
	for row in ROWS:
		out.append(_sliders[row[0]])
	out.append(_mute)
	return out

## Re-reads the current values (the M key can change mute while this panel is hidden).
func refresh() -> void:
	var am := Sfx.manager()
	for kind in _sliders.keys():
		var s: HSlider = _sliders[kind]
		s.editable = am != null
		s.set_value_no_signal(am.get_volume(kind) if am else 0.0)
		var pct: Label = s.get_parent().get_child(2)
		pct.text = "%d%%" % int(round(s.value * 100.0))
	_mute.disabled = am == null
	_mute.set_pressed_no_signal(am.muted if am else false)
