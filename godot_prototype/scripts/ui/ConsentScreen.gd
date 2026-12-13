## Per-run consent prompt for the FORGE playtest study, shown every time the player presses Play.
## Both answers have equal visual weight on purpose (no nudging). Emits `decided(true/false)`;
## Main stores it in GameSettings and applies it to this run only: yes = record telemetry and ask the
## post-floor difficulty rating, no = record nothing and skip the rating.
class_name ConsentScreen
extends CanvasLayer

signal decided(consent: bool)

var _root: Control
var _done: bool = false

func _init() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	_build()
	ForgeUI.fade_in(_root, 0.35)

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = ForgeUI.theme()
	add_child(_root)
	_root.add_child(ForgeUI.dimmer(0.82))

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var card := ForgeUI.panel(40)
	center.add_child(card)
	ForgeUI.pop_in.call_deferred(card, 0.3) # deferred: the card needs its laid-out size for the pivot
	var col := ForgeUI.vbox(12)
	card.add_child(col)

	col.add_child(ForgeUI.overline("Before this run"))
	col.add_child(ForgeUI.label("Record this play session?", 30, ForgeUI.TEXT, true))
	col.add_child(ForgeUI.paragraph(
		"FORGE is a Final Year Project at FAST-NUCES Islamabad. If you agree, the anonymous gameplay " +
		"statistics of this run are saved to train and evaluate the system, and after each floor you " +
		"are asked how hard it felt. If you don't, nothing from this run is saved and you are not asked.",
		15, 600))
	col.add_child(ForgeUI.spacer(6))

	var lists := ForgeUI.hbox(28)
	col.add_child(lists)
	lists.add_child(_list("What is recorded", ForgeUI.GREEN, [
		"Per floor: time, deaths, damage, kills",
		"The difficulty settings you played",
		"Your 1–5 difficulty rating after a floor",
	]))
	lists.add_child(_list("Never recorded", ForgeUI.EMBER, [
		"Your name, account or e-mail",
		"IP address or hardware identifiers",
		"Anything outside this game",
	]))
	col.add_child(ForgeUI.spacer(4))
	col.add_child(ForgeUI.paragraph(
		"Data stays in the game's folder on this PC until it is handed to the FORGE team. " +
		"A random ID groups sessions. This question is asked again every time you press Play.",
		13, 600, ForgeUI.DIM))
	col.add_child(ForgeUI.spacer(10))

	var row := ForgeUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row)
	var no := ForgeUI.button("Don't record", false, Vector2(240, 50))
	var yes := ForgeUI.button("Record this session", false, Vector2(300, 50))
	row.add_child(no)
	row.add_child(yes)
	no.pressed.connect(func(): _decide(false))
	yes.pressed.connect(func(): _decide(true))
	yes.call_deferred("grab_focus")

func _list(title: String, accent: Color, items: Array) -> VBoxContainer:
	var v := ForgeUI.vbox(6)
	v.custom_minimum_size = Vector2(286, 0)
	var t := ForgeUI.overline(title, accent)
	v.add_child(t)
	for it in items:
		var h := ForgeUI.hbox(8)
		var dot := ColorRect.new() # square pixel bullet
		dot.color = accent
		dot.custom_minimum_size = Vector2(6, 6)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(dot)
		h.add_child(ForgeUI.label(str(it), 14, ForgeUI.TEXT))
		v.add_child(h)
	return v

func _decide(consent: bool) -> void:
	if _done:
		return # both buttons clicked in quick succession: the first answer counts
	_done = true
	decided.emit(consent)
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.2)
	await tw.finished
	queue_free()
