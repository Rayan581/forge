## Accessibility toggles shared by the pause menu and the main menu's Settings tab.
## Values live in GameSettings (static, saved to user://forge_settings.cfg).
class_name AccessibilitySettings
extends VBoxContainer

var _shake: CheckButton

func _init() -> void:
	add_theme_constant_override("separation", 6)
	_shake = ForgeUI.toggle("Screen shake", GameSettings.screen_shake)
	_shake.tooltip_text = "Camera shake when you hit, get hit or defeat enemies."
	_shake.toggled.connect(func(on: bool): GameSettings.set_screen_shake(on))
	add_child(_shake)

func _ready() -> void:
	visibility_changed.connect(refresh)

func refresh() -> void:
	_shake.set_pressed_no_signal(GameSettings.screen_shake)

func focusables() -> Array:
	return [_shake]
