## Global ambient darkness for the dungeon world.
##
## A single CanvasModulate named "ForgeAtmosphere" darkens the world canvas (layer 0) only; every HUD,
## menu, splash and tutorial overlay in FORGE lives on a CanvasLayer, which CanvasModulate does not
## touch. Rooms call Atmosphere.ensure(self) when they are built, so Main.gd needs no changes: the
## node is added lazily, once, under the scene root (current_scene, or the room's top-most ancestor
## when the game runs from a test script without a current scene).
##
## It also carries a soft "lantern" PointLight2D that follows the player, so the player, nearby
## enemies and damage numbers stay readable in the dark between torches.
class_name Atmosphere
extends CanvasModulate

const NODE_NAME := "ForgeAtmosphere"
## Ambient multiplier on floor 1; each deeper floor gets a little darker and colder.
const BASE_AMBIENT := Color(0.62, 0.59, 0.70)
const DEPTH_STEP := 0.035
const MIN_FACTOR := 0.8

var _lantern: PointLight2D
var _player: Node2D = null

static func ensure(from: Node) -> Atmosphere:
	if from == null or not from.is_inside_tree():
		return null
	var host := _host_for(from)
	if host == null:
		return null
	# The instance is remembered on the host as metadata, so the several rooms built in one frame
	# (before the deferred add has happened) all share it.
	var existing = host.get_meta(NODE_NAME) if host.has_meta(NODE_NAME) else null
	if is_instance_valid(existing) and existing is Atmosphere and not existing.is_queued_for_deletion():
		if existing.is_inside_tree():
			existing.refresh()
		return existing
	var a := Atmosphere.new()
	a.name = NODE_NAME
	host.set_meta(NODE_NAME, a)
	# Deferred: rooms are usually built while their parent is busy adding children.
	host.add_child.call_deferred(a)
	return a

static func _host_for(from: Node) -> Node:
	var tree := from.get_tree()
	if tree.current_scene != null and tree.current_scene.is_ancestor_of(from):
		return tree.current_scene
	var n := from
	while n.get_parent() != null and n.get_parent() != tree.root:
		n = n.get_parent()
	return n if n != from else null

func _ready() -> void:
	_lantern = EnvArt.make_light(Color(1.0, 0.9, 0.78), 0.55, 150.0, false)
	_lantern.name = "PlayerLantern"
	add_child(_lantern)
	refresh()

## Re-reads the floor number (Main.current_dungeon_level, read defensively) and sets the ambient.
func refresh() -> void:
	var level := 1
	var host := get_parent()
	if host != null:
		var v = host.get("current_dungeon_level")
		if v != null:
			level = int(v)
	var f := maxf(MIN_FACTOR, 1.0 - DEPTH_STEP * float(maxi(level - 1, 0)))
	color = Color(BASE_AMBIENT.r * f, BASE_AMBIENT.g * f, BASE_AMBIENT.b * minf(1.0, f + 0.05), 1.0)

func _process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node2D
	if _player != null and _lantern != null:
		_lantern.global_position = _player.global_position
		_lantern.enabled = _player.is_visible_in_tree()
