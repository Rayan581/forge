## In-run HUD: health bar (smooth drain + delayed damage chip, low-health pulse and vignette),
## dash cooldown dial, floor / rooms-cleared line, enemies left in the current room, and short
## non-blocking banners (Room Cleared, Portal Open, champion / Final Boss arrival).
##
## Self-contained: it reads Main's public fields and connects to the Player's and Rooms' existing
## signals, so Main.gd needs no changes. Add it as a child of Main (scenes/Main.tscn does).
## It also drives LevelSplash's fade to black when the exit portal is taken.
## The Defense Overlay no longer has its own HP bar; its dev-only top bar starts right of this card
## (DefenseOverlay.tscn, TopBar offset_left = HUD_RIGHT_EDGE).
class_name GameHUD
extends CanvasLayer

## x where the HUD card ends (+ a gap); the overlay's dev top bar starts here.
const HUD_RIGHT_EDGE := 344.0

const LOW_HP := 0.3
const CHIP_HOLD := 0.45 # s the damage chip waits before draining
const CHIP_DRAIN := 0.9 # fraction of the bar per second
const POLL_SEC := 0.1
const BANNER_HOLD := 1.6
const PANEL_W := 300.0

var _main: Node = null
var _player: Node = null
var _bound: bool = false

var _root: Control
var _vignette: TextureRect
var _hp_panel: PanelContainer
var _hp_bar: HealthBar
var _hp_value: Label
var _dash: DashDial
var _floor_label: Label
var _rooms_label: Label
var _enemy_row: HBoxContainer
var _enemy_label: Label
var _banner_holder: CenterContainer
var _banner_tween: Tween = null
var _banner_queue: Array = []
var _banner_busy: bool = false

var _hp_ratio: float = 1.0
var _hit_flash: float = 0.0
var _shake_t: float = 0.0
var _poll_t: float = 0.0
var _time: float = 0.0
var _boss_banner_room: Object = null
## One counter for the HUD line and the Room Cleared banner: rooms of this floor that had enemies,
## and how many of those are cleared. Updated by _poll_world() (also run on every room_cleared).
var rooms_cleared: int = 0
var rooms_total: int = 0

func _init() -> void:
	layer = 3 # above the Defense Overlay (1), below the floor splash (4) and menus
	process_mode = Node.PROCESS_MODE_ALWAYS # keeps the fade/visibility in sync while paused

func _ready() -> void:
	_build()
	visible = false

# ------------------------------------------------------------------------------------------------
# Build
# ------------------------------------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = ForgeUI.theme()
	add_child(_root)

	_vignette = TextureRect.new()
	_vignette.texture = _vignette_texture()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	_root.add_child(_vignette)

	# Anchored to the top-left corner (not a fixed position) so it hugs the corner at any size.
	var col := ForgeUI.vbox(6)
	col.set_anchors_preset(Control.PRESET_TOP_LEFT)
	col.offset_left = 16
	col.offset_top = 14
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(col)

	# Health + dash card (pixel frame from the theme).
	_hp_panel = PanelContainer.new()
	_hp_panel.theme_type_variation = &"HudPanel"
	_hp_panel.custom_minimum_size = Vector2(PANEL_W, 0)
	_hp_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_hp_panel)
	var row := ForgeUI.hbox(12)
	_hp_panel.add_child(row)

	var hp_col := ForgeUI.vbox(5)
	hp_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hp_col)
	var head := ForgeUI.hbox(6)
	hp_col.add_child(head)
	var hp_tag := ForgeUI.label("HEALTH", 12, ForgeUI.MUTED)
	var sp := ForgeUI.spaced(ForgeUI.inter(), 2)
	if sp:
		hp_tag.add_theme_font_override("font", sp)
	hp_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hp_tag)
	_hp_value = ForgeUI.pixel_label("100 / 100", 24, ForgeUI.TEXT)
	head.add_child(_hp_value)
	_hp_bar = HealthBar.new()
	_hp_bar.custom_minimum_size = Vector2(0, 16)
	hp_col.add_child(_hp_bar)

	var dash_col := ForgeUI.vbox(2)
	dash_col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(dash_col)
	_dash = DashDial.new()
	_dash.custom_minimum_size = Vector2(36, 36)
	_dash.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dash_col.add_child(_dash)
	var dash_key := ForgeUI.label("DASH", 11, ForgeUI.MUTED)
	if sp:
		dash_key.add_theme_font_override("font", sp)
	dash_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dash_col.add_child(dash_key)

	# Floor / rooms line.
	var info := ForgeUI.hbox(10)
	info.add_theme_constant_override("separation", 10)
	col.add_child(info)
	info.add_child(ForgeUI.spacer(0)) # tiny indent so the text lines up with the card's text
	_floor_label = ForgeUI.label("Floor 1", 18, ForgeUI.GOLD, true)
	var fl := ForgeUI.spaced(ForgeUI.cinzel(), 1)
	if fl:
		_floor_label.add_theme_font_override("font", fl)
	_shadow(_floor_label)
	info.add_child(_floor_label)
	_rooms_label = ForgeUI.pixel_label("", 22, ForgeUI.TEXT)
	_rooms_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(_rooms_label)

	# Enemies left in this room.
	_enemy_row = ForgeUI.hbox(8)
	col.add_child(_enemy_row)
	_enemy_row.add_child(ForgeUI.spacer(0))
	var dot := EnemyDot.new()
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_enemy_row.add_child(dot)
	_enemy_label = ForgeUI.pixel_label("", 22, Color(ForgeUI.TEXT, 0.92))
	_enemy_row.add_child(_enemy_label)
	_enemy_row.visible = false

	# Banner slot (top centre, below the top bar).
	_banner_holder = CenterContainer.new()
	_banner_holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_holder.offset_top = 92
	_banner_holder.offset_bottom = 180
	_banner_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_banner_holder)

func _shadow(l: Label) -> void:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)

## Transparent centre, crimson edges (radial). Its alpha is driven by health and hits.
func _vignette_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([Color(0.55, 0.02, 0.04, 0.0), Color(0.55, 0.02, 0.04, 0.12), Color(0.45, 0.0, 0.02, 0.85)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.08, 0.5)
	t.width = 128
	t.height = 72
	return t

# ------------------------------------------------------------------------------------------------
# Binding to Main / Player / Rooms
# ------------------------------------------------------------------------------------------------

func _find_main() -> Node:
	var n: Node = get_parent()
	while n != null:
		if n is Main:
			return n
		n = n.get_parent()
	var cs := get_tree().current_scene
	return cs if cs is Main else null

func _try_bind() -> void:
	_main = _find_main()
	if _main == null:
		return
	_player = _main.get("player")
	if _player == null:
		_player = _main.get_node_or_null("Player")
	var dc: Node = _main.get_node_or_null("DungeonContainer")
	if _player == null or dc == null:
		return
	_player.health_changed.connect(_on_health_changed)
	_player.player_damaged.connect(_on_player_damaged)
	_player.player_healed.connect(func(_a): _hp_bar.flash_heal())
	if _player.has_signal("player_died"):
		_player.player_died.connect(_on_player_died)
	dc.child_entered_tree.connect(_on_room_added)
	for r in dc.get_children():
		_on_room_added(r)
	_on_health_changed(float(_player.current_health), float(_player.max_health))
	_hp_bar.snap()
	_bound = true

func _on_room_added(node: Node) -> void:
	if not (node is Room):
		return
	var r: Room = node
	if not r.room_cleared.is_connected(_on_room_cleared):
		r.room_cleared.connect(_on_room_cleared)
		r.room_entered.connect(_on_room_entered)
		r.dungeon_escaped.connect(_on_escaped)

# ------------------------------------------------------------------------------------------------
# Per-frame
# ------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _bound:
		_try_bind()
		if not _bound:
			return
	var in_run: bool = bool(_main.get("game_started"))
	var ov = _main.get("defense_overlay")
	var menu = _main.get("main_menu")
	var show: bool = in_run and (ov == null or ov.visible) and (menu == null or not menu.visible)
	if visible != show:
		visible = show
		if not show:
			_clear_banners()
	if not in_run:
		var ls = _main.get("level_splash")
		if ls and ls.has_method("is_faded") and ls.is_faded():
			ls.clear_fade() # back at the menu: never leave the screen black
	if not visible or get_tree().paused:
		return
	_time += delta

	# Dash dial.
	var cd: float = maxf(float(_player.get("dash_cooldown")), 0.01)
	var left: float = maxf(float(_player.get("dash_cooldown_timer")), 0.0)
	_dash.set_charge(1.0 - clampf(left / cd, 0.0, 1.0), bool(_player.get("is_dashing")))

	# Health feedback: bar animation, low-health pulse, vignette.
	_hp_bar.low = _hp_ratio <= LOW_HP and _hp_ratio > 0.0
	_hit_flash = maxf(0.0, _hit_flash - delta * 2.2)
	var low_a := 0.0
	if _hp_bar.low:
		var depth := 1.0 - _hp_ratio / LOW_HP # 0 at 30 %, 1 at 0 HP
		low_a = (0.28 + 0.22 * depth) * (0.75 + 0.25 * sin(_time * 5.0))
		_hp_value.add_theme_color_override("font_color", ForgeUI.CRIMSON.lerp(Color.WHITE, 0.35 + 0.25 * sin(_time * 5.0)))
	else:
		_hp_value.add_theme_color_override("font_color", ForgeUI.TEXT)
	_vignette.modulate.a = clampf(maxf(low_a, _hit_flash), 0.0, 1.0)

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		var k := _shake_t / 0.25
		_hp_panel.position = Vector2(randf_range(-3, 3), randf_range(-2, 2)) * k
	elif _hp_panel.position != Vector2.ZERO:
		_hp_panel.position = Vector2.ZERO

	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL_SEC
		_poll_world()
		_pump_banners()

func _poll_world() -> void:
	var in_tut: bool = bool(_main.get("in_tutorial"))
	var level: int = int(_main.get("current_dungeon_level"))
	var dm = _main.get("difficulty_manager")
	if in_tut:
		_floor_label.text = "Tutorial"
	elif dm and dm.final_boss_active:
		_floor_label.text = "Floor %d  ·  Final Boss" % level
	else:
		_floor_label.text = "Floor %d" % level

	var rooms: Dictionary = _main.get("active_rooms")
	var total := 0
	var cleared := 0
	for r in rooms.values():
		if not is_instance_valid(r) or r.room_data == null:
			continue
		if r.enemies_alive > 0:
			r.set_meta("hud_combat", true)
		if r.has_meta("hud_combat"):
			total += 1
			if r.room_data.is_cleared:
				cleared += 1
	rooms_cleared = cleared
	rooms_total = total
	_rooms_label.text = rooms_text()

	var here = rooms.get(_main.get("current_player_room_pos"))
	var n := 0
	if is_instance_valid(here) and here.has_method("living_enemy_count"):
		n = here.living_enemy_count()
	_enemy_row.visible = n > 0
	if n > 0:
		_enemy_label.text = "%d %s left in this room" % [n, "enemy" if n == 1 else "enemies"]

# ------------------------------------------------------------------------------------------------
# Signals
# ------------------------------------------------------------------------------------------------

func rooms_text() -> String:
	return "Rooms cleared  %d / %d" % [rooms_cleared, rooms_total] if rooms_total > 0 else ""

func _on_health_changed(curr: float, max_val: float) -> void:
	_hp_ratio = clampf(curr / maxf(max_val, 1.0), 0.0, 1.0)
	_hp_bar.set_target(_hp_ratio, max_val)
	_hp_value.text = "%d / %d" % [int(ceil(curr)), int(max_val)]

func _on_player_damaged(_amount: float) -> void:
	_hit_flash = 0.45
	_hp_bar.flash_hit()
	if GameSettings.screen_shake:
		_shake_t = 0.25

## Death: Main respawns the player in the start room after a short beat; say so.
func _on_player_died() -> void:
	_queue_banner("death", "You Fell", "Rising again at the start of this floor", ForgeUI.CRIMSON, true)

func _on_room_cleared(room: Room) -> void:
	if room == null or room.room_data == null:
		return
	room.set_meta("hud_combat", true)
	_poll_world() # HUD line and enemy counter update in the same frame as the banner
	if room.room_data.room_type == DungeonGenerator.RoomType.EXIT:
		var dm = _main.get("difficulty_manager") if _main else null
		if bool(_main.get("in_tutorial")):
			_queue_banner("portal", "Portal Open", "Step through to begin Floor 1", ForgeUI.VIOLET)
		elif dm and dm.final_boss_active:
			_queue_banner("portal", "Champion Defeated", "The portal is open. Step through to finish FORGE", ForgeUI.GOLD)
		else:
			_queue_banner("portal", "Portal Open", "Step through to descend", ForgeUI.VIOLET)
	else:
		_queue_banner("cleared", "Room Cleared", rooms_text(), ForgeUI.GREEN)

func _on_room_entered(room: Room) -> void:
	if room == null or room.room_data == null or _main == null:
		return
	if room.room_data.room_type != DungeonGenerator.RoomType.EXIT or room.room_data.is_cleared:
		return
	if _boss_banner_room == room or room.living_enemy_count() == 0:
		return
	var dm = _main.get("difficulty_manager")
	if dm == null or bool(_main.get("in_tutorial")):
		return
	if dm.final_boss_active:
		_boss_banner_room = room
		_queue_banner("boss", "The Forge's Champion", "Final Boss  ·  defeat it to finish FORGE", ForgeUI.CRIMSON, true)
	elif dm.has_method("champion_enabled") and dm.champion_enabled():
		_boss_banner_room = room
		_queue_banner("boss", "A Champion Guards the Exit", "Defeat it to open the portal", ForgeUI.EMBER, true)

## Portal taken: Main decides whether it counts (stale events are ignored), so check after it ran.
func _on_escaped() -> void:
	call_deferred("_after_escape")

func _after_escape() -> void:
	if _main == null or not bool(_main.get("game_started")) or not bool(_main.get("_floor_transition")):
		return
	_clear_banners()
	var ls = _main.get("level_splash")
	if ls and ls.has_method("fade_to_black"):
		ls.fade_to_black()

# ------------------------------------------------------------------------------------------------
# Banners
# ------------------------------------------------------------------------------------------------

func _queue_banner(kind: String, title: String, sub: String, accent: Color, priority: bool = false) -> void:
	for b in _banner_queue:
		if b.kind == kind:
			return # several rooms cleared at once (auto-kill): one banner is enough
	var item := {"kind": kind, "title": title, "sub": sub, "accent": accent}
	if priority:
		_banner_queue.push_front(item)
	else:
		_banner_queue.append(item)
	if _banner_queue.size() > 3:
		_banner_queue.resize(3)
	_pump_banners()

func _splash_up() -> bool:
	var ls = _main.get("level_splash") if _main else null
	return ls != null and ls.visible and ls.container != null and ls.container.modulate.a > 0.05

func _pump_banners() -> void:
	if _banner_busy or _banner_queue.is_empty() or not visible or _splash_up():
		return
	var item: Dictionary = _banner_queue.pop_front()
	_banner_busy = true
	var card := _make_banner(item.title, item.sub, item.accent)
	_banner_holder.add_child(card)
	_banner_holder.modulate.a = 0.0
	_banner_holder.position.y = 80.0
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.set_parallel(true)
	_banner_tween.tween_property(_banner_holder, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner_holder, "position:y", 92.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.chain().tween_interval(BANNER_HOLD + (0.6 if item.kind == "boss" else 0.0))
	_banner_tween.chain().tween_property(_banner_holder, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_banner_tween.chain().tween_callback(func():
		card.queue_free()
		_banner_busy = false
		_pump_banners())

func _clear_banners() -> void:
	_banner_queue.clear()
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	for c in _banner_holder.get_children():
		c.queue_free()
	_banner_holder.modulate.a = 0.0
	_banner_busy = false

func _make_banner(title: String, sub: String, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var st := ForgeUI.pixel_box(Color(0.055, 0.07, 0.11, 0.9), Color(accent, 0.6), 2, 0)
	st.border_width_top = 4
	st.content_margin_left = 30
	st.content_margin_right = 30
	st.content_margin_top = 10
	st.content_margin_bottom = 12
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 0
	st.shadow_offset = Vector2(0, 4) # hard pixel drop shadow
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := ForgeUI.vbox(3)
	p.add_child(v)
	var h := ForgeUI.hbox(14)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	var r1 := ForgeUI.rule(36, Color(accent, 0.6))
	r1.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(r1)
	var t := ForgeUI.label(title.to_upper(), 22, accent.lerp(Color.WHITE, 0.15), true)
	var tf := ForgeUI.spaced(ForgeUI.cinzel(), 3)
	if tf:
		t.add_theme_font_override("font", tf)
	_shadow(t)
	h.add_child(t)
	var r2 := ForgeUI.rule(36, Color(accent, 0.6))
	r2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(r2)
	if sub != "":
		var s := ForgeUI.pixel_label(sub, 22, ForgeUI.MUTED)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(s)
	return p

## Test/tool hook: subtitle of the banner on screen, else of the next queued one ("" if none).
func current_banner_sub() -> String:
	for c in _banner_holder.get_children():
		if not c.is_queued_for_deletion():
			var v: Node = c.get_child(0)
			return (v.get_child(1) as Label).text if v.get_child_count() > 1 else ""
	return _banner_queue[0].sub if not _banner_queue.is_empty() else ""

## Test/tool hook: the banner currently on screen ("" if none).
func current_banner_title() -> String:
	for c in _banner_holder.get_children():
		if not c.is_queued_for_deletion():
			var lbl: Label = c.get_child(0).get_child(0).get_child(1)
			return lbl.text
	return ""

# ------------------------------------------------------------------------------------------------
# Widgets
# ------------------------------------------------------------------------------------------------

## Pixel-style health bar: fill eases to the target, a pale "chip" shows recent damage and drains
## after a short hold, healing previews in green ahead of the fill. Ticks every 25 HP.
class HealthBar extends Control:
	var target: float = 1.0
	var fill: float = 1.0
	var chip: float = 1.0
	var max_hp: float = 100.0
	var hold: float = 0.0
	var low: bool = false
	var hit: float = 0.0
	var heal_glow: float = 0.0
	var t: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_target(ratio: float, p_max: float) -> void:
		max_hp = p_max
		if ratio < target:
			chip = maxf(chip, fill) # damage: the fill drops at once, the chip keeps the old value
			fill = ratio
			hold = GameHUD.CHIP_HOLD
		target = ratio
		chip = maxf(chip, fill)
		queue_redraw()

	func snap() -> void:
		fill = target
		chip = target
		queue_redraw()

	func flash_hit() -> void:
		hit = 1.0

	func flash_heal() -> void:
		heal_glow = 1.0

	func _process(delta: float) -> void:
		t += delta
		if fill < target:
			fill = minf(target, fill + delta * 1.2) # heal: grow smoothly
		if hold > 0.0:
			hold -= delta
		elif chip > fill:
			chip = maxf(fill, chip - delta * GameHUD.CHIP_DRAIN)
		hit = maxf(0.0, hit - delta * 4.0)
		heal_glow = maxf(0.0, heal_glow - delta * 2.0)
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.025, 0.04, 0.95))
		var inner := Rect2(2, 2, w - 4, h - 4)
		draw_rect(inner, Color(0.16, 0.05, 0.07, 1.0))
		# heal preview (target ahead of fill)
		if target > fill:
			draw_rect(Rect2(inner.position, Vector2(inner.size.x * target, inner.size.y)), Color(ForgeUI.GREEN, 0.8))
		# damage chip
		if chip > fill:
			draw_rect(Rect2(inner.position, Vector2(inner.size.x * chip, inner.size.y)), Color(1.0, 0.86, 0.62, 0.9))
		var base := Color("c8323c")
		if fill > 0.6:
			base = Color("d64b3f")
		var col := base
		if low:
			col = base.lerp(Color(1.0, 0.45, 0.4), 0.5 + 0.5 * sin(t * 9.0))
		col = col.lerp(Color.WHITE, hit * 0.55)
		col = col.lerp(ForgeUI.GREEN, heal_glow * 0.35)
		var fw := inner.size.x * fill
		if fw > 0.0:
			draw_rect(Rect2(inner.position, Vector2(fw, inner.size.y)), col)
			# top highlight + bottom shade for a chunky pixel look
			draw_rect(Rect2(inner.position, Vector2(fw, 2)), Color(1, 1, 1, 0.28))
			draw_rect(Rect2(inner.position + Vector2(0, inner.size.y - 2), Vector2(fw, 2)), Color(0, 0, 0, 0.25))
		# ticks every 25 HP
		var step := 25.0
		var n := int(max_hp / step)
		if n >= 2 and n <= 16:
			for i in range(1, n + 1):
				var x := roundf(inner.position.x + inner.size.x * (i * step / max_hp))
				if x < inner.end.x - 2:
					draw_rect(Rect2(x, inner.position.y, 2, inner.size.y), Color(0, 0, 0, 0.45))
		draw_rect(Rect2(0, 0, w, h), Color("05070c"), false, 2.0)

## Square pixel "gem" that fills from the bottom while the dodge roll recharges; flashes when ready.
## (Class name kept: tests and tools read `charge`.)
class DashDial extends Control:
	var charge: float = 1.0
	var dashing: bool = false
	var pop: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_charge(c: float, is_dashing: bool) -> void:
		if c >= 1.0 and charge < 1.0:
			pop = 1.0
		charge = c
		dashing = is_dashing
		pop = maxf(0.0, pop - get_process_delta_time() * 3.0)
		queue_redraw()

	func _draw() -> void:
		var s := floorf(minf(size.x, size.y) / 2.0) * 2.0
		var r := Rect2(((size - Vector2(s, s)) * 0.5).floor(), Vector2(s, s))
		var is_ready := charge >= 1.0
		draw_rect(r, Color("05070c"))
		var inner := r.grow(-2.0)
		draw_rect(inner, Color(0.04, 0.06, 0.1, 1.0))
		# fill rises in 2 px steps
		var fh := floorf(inner.size.y * clampf(charge, 0.0, 1.0) / 2.0) * 2.0
		if fh > 0.0:
			var fill_col := ForgeUI.CYAN if is_ready else Color(ForgeUI.CYAN, 0.45)
			fill_col = fill_col.lerp(Color.WHITE, pop * 0.6)
			draw_rect(Rect2(inner.position.x, inner.end.y - fh, inner.size.x, fh), Color(fill_col, 0.35 if is_ready else 0.55))
			draw_rect(Rect2(inner.position.x, inner.end.y - fh, inner.size.x, 2), Color(fill_col, 0.9))
		# bevel
		var hi := Color(ForgeUI.CYAN, 0.9) if is_ready else Color(0.24, 0.28, 0.4)
		draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2)), hi)
		draw_rect(Rect2(inner.position, Vector2(2, inner.size.y)), hi)
		# double chevron made of 2 px blocks (no font glyph needed)
		var g := Color(1, 1, 1, 0.95) if is_ready else Color(ForgeUI.MUTED, 0.7)
		if dashing:
			g = ForgeUI.CYAN
		var c := (r.position + r.size * 0.5).floor()
		for dx in [-5.0, 1.0]:
			for i in range(4):
				var off := float(i) * 2.0
				draw_rect(Rect2(c.x + dx + off, c.y - 7.0 + off, 2, 2), g)
				draw_rect(Rect2(c.x + dx + off, c.y + 5.0 - off, 2, 2), g)

class EnemyDot extends Control:
	func _draw() -> void:
		var c := (size * 0.5).floor()
		draw_rect(Rect2(c - Vector2(5, 5), Vector2(10, 10)), Color("05070c"))
		draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), ForgeUI.CRIMSON)
		draw_rect(Rect2(c - Vector2(3, 3), Vector2(2, 2)), Color(1, 0.7, 0.7))
