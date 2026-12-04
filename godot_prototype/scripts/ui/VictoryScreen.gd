## Run goal: shown when the Final Boss is beaten and the player steps through its portal.
## The game is complete; the player goes back to the main menu (a new run) or quits.
## Pauses the tree while open. Main owns what "menu" and "quit" actually do.
class_name VictoryScreen
extends CanvasLayer

signal main_menu_requested
signal quit_requested

var is_open: bool = false
var _root: Control
var _stats: Label
var _b_menu: Button

func _init() -> void:
	layer = 36
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

func _ready() -> void:
	_build()

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_root.add_child(ForgeUI.dimmer(0.78))

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var card := ForgeUI.panel(40)
	center.add_child(card)
	var col := ForgeUI.vbox(12)
	card.add_child(col)

	var over := ForgeUI.overline("Final Boss defeated")
	over.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(over)
	var title := ForgeUI.label("Victory", 40, ForgeUI.TEXT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := ForgeUI.label("You conquered the Forge. The game is complete.", 16, ForgeUI.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	_stats = ForgeUI.label("", 14, ForgeUI.DIM)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_stats)
	col.add_child(ForgeUI.spacer(10))

	_b_menu = ForgeUI.button("Return to Main Menu", true, Vector2(320, 52))
	var b_quit := ForgeUI.button("Quit Game", false, Vector2(320, 48))
	col.add_child(_b_menu)
	col.add_child(b_quit)
	_b_menu.pressed.connect(func(): _close(); main_menu_requested.emit())
	b_quit.pressed.connect(func(): _close(); quit_requested.emit())

func open(stats: String = "") -> void:
	if is_open:
		return
	_stats.text = stats
	is_open = true
	visible = true
	get_tree().paused = true
	ForgeUI.fade_in(_root, 0.35)
	_b_menu.call_deferred("grab_focus")

func _close() -> void:
	is_open = false
	visible = false
	get_tree().paused = false
