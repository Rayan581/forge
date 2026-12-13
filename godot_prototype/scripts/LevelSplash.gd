class_name LevelSplash
extends CanvasLayer

var font_cinzel: Font = null
var font_inter: Font = null

@onready var container: PanelContainer = $Control/CenterContainer/SplashPanel
@onready var title_label: Label = $Control/CenterContainer/SplashPanel/MarginContainer/VBoxContainer/TitleLabel
@onready var subtitle_label: Label = $Control/CenterContainer/SplashPanel/MarginContainer/VBoxContainer/SubtitleLabel
@onready var desc_label: Label = $Control/CenterContainer/SplashPanel/MarginContainer/VBoxContainer/DescLabel
@onready var challenge_label: Label = $Control/CenterContainer/SplashPanel/MarginContainer/VBoxContainer/ChallengeBadge

var current_tween: Tween = null
## Thin accent bar under the title, tinted per floor type (built in code).
var accent_rule: ColorRect = null
## "Entering · The Frozen Vault - The cold here never lifts" (built in code, hidden unless a new biome).
var biome_label: Label = null
## Full-screen black used for the floor-transition fade (under the banner, over the HUD).
var fade_rect: ColorRect = null
var _fade_tween: Tween = null
const FADE_OUT_SEC := 0.25
const FADE_IN_SEC := 0.55

func _ready() -> void:
	$Control.theme = ForgeUI.theme() # pixel frame for the banner card, same as every other screen
	if ResourceLoader.exists("res://assets/fonts/Cinzel.ttf"):
		font_cinzel = load("res://assets/fonts/Cinzel.ttf")
	if ResourceLoader.exists("res://assets/fonts/Inter.ttf"):
		font_inter = load("res://assets/fonts/Inter.ttf")
		
	if font_cinzel:
		title_label.add_theme_font_override("font", ForgeUI.spaced(font_cinzel, 2))
		challenge_label.add_theme_font_override("font", font_cinzel)
	for l in [title_label, subtitle_label, desc_label]:
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
		l.add_theme_constant_override("shadow_offset_y", 2)
	desc_label.add_theme_color_override("font_color", ForgeUI.MUTED)
	challenge_label.add_theme_font_override("font", ForgeUI.pixel())
	challenge_label.add_theme_font_size_override("font_size", 22)
	var rule_box := CenterContainer.new()
	rule_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	accent_rule = ColorRect.new()
	accent_rule.custom_minimum_size = Vector2(72, 2)
	accent_rule.color = ForgeUI.GOLD
	accent_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule_box.add_child(accent_rule)
	title_label.get_parent().add_child(rule_box)
	title_label.get_parent().move_child(rule_box, title_label.get_index() + 1)

	# Biome line above the title, only on the first floor of a new biome (show_biome_line).
	biome_label = Label.new()
	biome_label.name = "BiomeLabel"
	biome_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	biome_label.add_theme_font_override("font", ForgeUI.pixel())
	biome_label.add_theme_font_size_override("font_size", 20)
	biome_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	biome_label.add_theme_constant_override("shadow_offset_y", 2)
	biome_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	biome_label.visible = false
	title_label.get_parent().add_child(biome_label)
	title_label.get_parent().move_child(biome_label, title_label.get_index())

	fade_rect = ColorRect.new()
	fade_rect.name = "FadeRect"
	fade_rect.color = Color(ForgeUI.BG, 1.0)
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_rect.modulate.a = 0.0
	$Control.add_child(fade_rect)
	$Control.move_child(fade_rect, 0) # below the banner
	if font_inter:
		subtitle_label.add_theme_font_override("font", font_inter)
		desc_label.add_theme_font_override("font", font_inter)
		
	container.modulate.a = 0.0
	visible = false

var is_dismissing: bool = false
var banner_shown_time_msec: int = 0
const MIN_DISPLAY_DURATION_MSEC: int = 3000

func show_level_announcement(level_num: int, is_calibrating: bool, cal_data: Dictionary, diff_score: int, diff_label: String) -> void:
	if current_tween and current_tween.is_valid():
		current_tween.kill()
		
	is_dismissing = false
	banner_shown_time_msec = Time.get_ticks_msec()
	visible = true
	container.modulate.a = 0.0
	container.pivot_offset = container.size * 0.5
	container.scale = Vector2(0.92, 0.92)
	_fade_from_black()
	_hide_biome_line()

	if is_calibrating and not cal_data.is_empty():
		title_label.text = cal_data.get("title", "Level " + str(level_num))
		_tint(ForgeUI.GOLD)
		subtitle_label.text = cal_data.get("subtitle", "Cold-Start Calibration Stage")
		desc_label.text = cal_data.get("description", "")
		challenge_label.text = "Target Challenge: %s (%d/100) · Rooms: %d" % [
			diff_label, diff_score, cal_data.get("rooms", 4)
		]
	else:
		title_label.text = "Floor " + str(level_num) + ": Adaptive Realm"
		_tint(ForgeUI.GREEN)
		subtitle_label.text = "Adaptive Closed-Loop PPO Mode Engaged"
		desc_label.text = "Room topology, enemy aggression, and hazard density synthesized in real time from your past combat telemetry."
		challenge_label.text = "Conditioned Challenge: %s (%d/100)" % [diff_label, diff_score]
	# Playtest builds hide the difficulty score so it cannot anchor the player's own 1-5 rating.
	challenge_label.visible = BuildInfo.dev_tools_enabled()
		
	current_tween = create_tween()
	# Slide & Pop into full view and stay there until player starts moving (after at least 3 seconds)
	current_tween.parallel().tween_property(container, "modulate:a", 1.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	current_tween.parallel().tween_property(container, "scale", Vector2(1.0, 1.0), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Adds the biome line to the banner that is showing (call after show_level_announcement or
## show_final_boss_announcement; each of those hides it again).
func show_biome_line(biome_name: String, tagline: String, accent: Color) -> void:
	if biome_label == null:
		return
	biome_label.text = "Entering · %s\n%s" % [biome_name.to_upper(), tagline]
	biome_label.add_theme_color_override("font_color", accent)
	biome_label.visible = true

func _hide_biome_line() -> void:
	if biome_label:
		biome_label.visible = false

## One accent colour per floor type: title, accent bar and a softer subtitle.
func _tint(c: Color) -> void:
	title_label.modulate = Color.WHITE
	title_label.add_theme_color_override("font_color", c)
	subtitle_label.modulate = Color.WHITE
	subtitle_label.add_theme_color_override("font_color", c.lerp(ForgeUI.TEXT, 0.55))
	challenge_label.add_theme_color_override("font_color", c.lerp(ForgeUI.TEXT, 0.3))
	if accent_rule:
		accent_rule.color = Color(c, 0.8)

func dismiss_banner() -> void:
	if not visible or is_dismissing or container.modulate.a <= 0.0:
		return
	# Enforce minimum display time of 3 seconds before allowing fade-out
	var elapsed = Time.get_ticks_msec() - banner_shown_time_msec
	if elapsed < MIN_DISPLAY_DURATION_MSEC:
		return
		
	is_dismissing = true
	if current_tween and current_tween.is_valid():
		current_tween.kill()
		
	current_tween = create_tween()
	current_tween.parallel().tween_property(container, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	current_tween.parallel().tween_property(container, "scale", Vector2(1.04, 1.04), 0.45)
	await current_tween.finished
	visible = false
	is_dismissing = false

## Run goal: announces the Final Boss floor (stays up until the player moves, like a floor banner).
func show_final_boss_announcement(level_num: int, cleared_score: int) -> void:
	if current_tween and current_tween.is_valid():
		current_tween.kill()
	is_dismissing = false
	banner_shown_time_msec = Time.get_ticks_msec()
	visible = true
	container.modulate.a = 0.0
	container.pivot_offset = container.size * 0.5
	container.scale = Vector2(0.92, 0.92)
	_fade_from_black()
	_hide_biome_line()
	title_label.text = "Floor %d: The Final Boss" % level_num
	_tint(ForgeUI.CRIMSON)
	subtitle_label.text = "Difficulty goal reached (%d/100) · Final Fight" % cleared_score
	desc_label.text = "The Forge's champion waits in the exit chamber. Defeat it and step through the portal to complete the game."
	challenge_label.text = "★ Win this fight to finish FORGE ★"
	challenge_label.visible = true
	current_tween = create_tween()
	current_tween.parallel().tween_property(container, "modulate:a", 1.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	current_tween.parallel().tween_property(container, "scale", Vector2(1.0, 1.0), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func show_ppo_activation_banner() -> void:
	if current_tween and current_tween.is_valid():
		current_tween.kill()
		
	visible = true
	container.modulate.a = 0.0
	container.pivot_offset = container.size * 0.5
	container.scale = Vector2(0.92, 0.92)
	
	_hide_biome_line()
	title_label.text = "CALIBRATION COMPLETE"
	_tint(ForgeUI.CYAN)
	subtitle_label.text = "Player Baseline Established (CR₀) · Engaging PPO Policy"
	desc_label.text = "Cold-Start phase finished. The neural PPO generator is now actively tailoring room density, enemy velocity, and hazard placements to your individual flow state."
	challenge_label.text = "★ Level 6+ · Full Adaptive Closed-Loop Active ★"
	challenge_label.visible = true
	
	current_tween = create_tween()
	current_tween.parallel().tween_property(container, "modulate:a", 1.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	current_tween.parallel().tween_property(container, "scale", Vector2(1.0, 1.0), 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	current_tween.tween_interval(3.2)
	current_tween.parallel().tween_property(container, "modulate:a", 0.0, 0.5)
	await current_tween.finished
	visible = false

# ------------------------------------------------------------------------------------------------
# Floor-transition fade
# ------------------------------------------------------------------------------------------------

## Fades the screen to black (portal taken). The next floor's banner fades it back in; call
## clear_fade() if no new floor follows. Runs while the tree is paused (rating prompt).
func fade_to_black(duration: float = FADE_OUT_SEC) -> void:
	if fade_rect == null:
		return
	visible = true
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(fade_rect, "modulate:a", 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)

## New floor built: start black (if not already) and reveal it.
func _fade_from_black(duration: float = FADE_IN_SEC) -> void:
	if fade_rect == null:
		return
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	fade_rect.modulate.a = maxf(fade_rect.modulate.a, 0.85)
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(fade_rect, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

## Removes any fade at once (run left, or a transition that did not lead to a new floor).
func clear_fade() -> void:
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	if fade_rect:
		fade_rect.modulate.a = 0.0

func is_faded() -> bool:
	return fade_rect != null and fade_rect.modulate.a > 0.01
