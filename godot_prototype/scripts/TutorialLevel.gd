## Hand-built tutorial floor played before Floor 1 of every run.
##
## Four rooms in a row, each with one planned situation:
##   0  Start   : MOVE (WASD / arrow keys). A small gold portal in the corner skips the tutorial.
##   1  Attack  : ATTACK (left click / J) against two slow, weak Crawlers.
##   2  Dodge   : DODGE ROLL (Space / Shift) past a spike strip and a weak Pyromancer's fireballs,
##                plus a red flask to show healing.
##   3  Exit    : clear the last two foes, then step into the portal to start Floor 1.
##
## The control hints are carved into the floor of each room (FloorPaint: pixel-art carvings drawn
## between the floor tiles and the EntitiesContainer), so they read as part of the level and sit
## under the player, enemies, spikes and flasks. Nothing here is driven by the DifficultyManager / PPO: enemy stats
## are fixed, and Main keeps telemetry recording off for the whole tutorial.
class_name TutorialLevel
extends RefCounted

## The player walked into the skip portal in the start room.
signal skip_requested

const ROOM_COUNT := 4
## Interior sizes (= 32 mod 64, see DungeonGenerator.WIDTH_STEPS / HEIGHT_STEPS).
const SIZES := [Vector2(800, 480), Vector2(800, 480), Vector2(864, 544), Vector2(864, 544)]
const SKIP_PORTAL_POS := Vector2(-300, 150)

## Fixed, forgiving enemy stats: [health, damage, speed, aggro] before archetype multipliers.
## The player hits for 35, so a Crawler (x1.0 hp) takes two hits and a Pyromancer (x0.75) one.
const ENEMY_STATS := [50.0, 5.0, 70.0, 260.0]
const PYRO_STATS := [40.0, 4.0, 60.0, 420.0]

## Builds the fixed layout into `gen` (rooms, start/exit positions, world positions, corridors) so
## Main's respawn and minimap code work unchanged. Returns gen.rooms.
func build_layout(gen: DungeonGenerator) -> Dictionary:
	var rooms: Dictionary = {}
	for i in range(ROOM_COUNT):
		var r := DungeonGenerator.RoomData.new()
		r.grid_pos = Vector2i(i, 0)
		r.size = SIZES[i]
		r.visual_seed = 9100 + i # same look every run
		r.depth = i
		r.doors["W"] = i > 0
		r.doors["E"] = i < ROOM_COUNT - 1
		r.is_cleared = true # rooms with foes are marked uncleared by populate()
		rooms[r.grid_pos] = r
	rooms[Vector2i(0, 0)].room_type = DungeonGenerator.RoomType.START
	rooms[Vector2i(0, 0)].is_visited = true
	rooms[Vector2i(1, 0)].room_type = DungeonGenerator.RoomType.COMBAT
	rooms[Vector2i(2, 0)].room_type = DungeonGenerator.RoomType.HAZARD
	rooms[Vector2i(3, 0)].room_type = DungeonGenerator.RoomType.EXIT
	gen.rooms = rooms
	gen.start_room_pos = Vector2i(0, 0)
	gen.exit_room_pos = Vector2i(ROOM_COUNT - 1, 0)
	gen._layout_world()
	return rooms

## Adds the planned situation and the floor paint to a room that Main has already initialised.
func populate(room: Room) -> void:
	var paint := FloorPaint.new()
	paint.name = "FloorPaint"
	room.add_child(paint)
	# Under everything that moves: drawn right after the room's own floor tiles.
	room.move_child(paint, room.entities_container.get_index())
	var hw: float = room.room_width / 2.0
	var hh: float = room.room_height / 2.0
	match room.room_data.grid_pos.x:
		0:
			paint.carve("move", Vector2(0, -125))
			paint.carve("arrow", Vector2(hw - 100, 0))
			paint.carve("skip", SKIP_PORTAL_POS + Vector2(0, -52))
			_add_skip_portal(room, SKIP_PORTAL_POS)
		1:
			paint.carve("attack", Vector2(0, -hh + 120))
			_spawn_enemy(room, Enemy.Archetype.MELEE_CRAWLER, Vector2(150, 10), ENEMY_STATS)
			_spawn_enemy(room, Enemy.Archetype.MELEE_CRAWLER, Vector2(220, 110), ENEMY_STATS)
		2:
			paint.carve("dodge", Vector2(-120, -hh + 115))
			paint.carve("heal", Vector2(330, 205))
			# Spike strip across the room with a gap at the bottom: roll through it or walk around.
			var y := -hh + 40.0
			while y < hh - 120.0:
				_spawn_hazard(room, Vector2(240, y))
				y += 32.0
			_spawn_enemy(room, Enemy.Archetype.RANGED_PYROMANCER, Vector2(hw - 70, -hh + 100), PYRO_STATS)
			_spawn_pickup(room, Vector2(330, 150))
		3:
			paint.carve("portal", Vector2(0, 110))
			_spawn_enemy(room, Enemy.Archetype.MELEE_CRAWLER, Vector2(-200, -120), ENEMY_STATS)
			_spawn_enemy(room, Enemy.Archetype.AGILE_SKIRMISHER, Vector2(240, -100), ENEMY_STATS)

# --- Planned entities (mirrors Room.spawn_entities, with fixed positions and stats) ---------------

func _spawn_enemy(room: Room, arch: int, pos: Vector2, stats: Array) -> void:
	var e: Enemy = room.enemy_scene.instantiate()
	e.position = pos
	e.set_archetype(arch)
	e.configure_parameters(stats[0], stats[1], stats[2], stats[3])
	e.set_leash(room._leash_rect()) # tutorial foes never follow the player into another room
	e.enemy_damaged.connect(func(dmg, p2): room.emit_signal("enemy_damaged_in_room", dmg, p2))
	e.enemy_defeated.connect(room._on_enemy_defeated)
	room.entities_container.add_child(e)
	room.enemies_alive += 1
	room.room_data.is_cleared = false

func _spawn_hazard(room: Room, pos: Vector2) -> void:
	var h = room.hazard_scene.instantiate()
	h.position = pos
	h.player_hit_hazard.connect(func(): room.emit_signal("player_hit_hazard"))
	room.entities_container.add_child(h)

func _spawn_pickup(room: Room, pos: Vector2) -> void:
	var pk = room.pickup_scene.instantiate()
	pk.position = pos
	pk.pickup_collected.connect(func(type): room.emit_signal("player_collected_pickup", type))
	room.entities_container.add_child(pk)

func _add_skip_portal(room: Room, pos: Vector2) -> void:
	var portal := SkipPortal.new()
	portal.name = "SkipPortal"
	portal.position = pos
	portal.entered.connect(func(): skip_requested.emit())
	room.entities_container.add_child(portal)

# --- Floor carvings ------------------------------------------------------------------------------

## Control hints carved into the room floor. Each one is a pixel-art PNG in res://assets/tutorial/
## (generated by tools/gen_tutorial_carvings.py: hand-jittered strokes shaded as a groove with a
## light chipped lip), drawn at 2x with nearest filtering exactly like the floor tiles. It is a plain
## Node2D in the room, placed before EntitiesContainer, so it sits on the floor under everything.
class FloorPaint extends Node2D:
	const DIR := "res://assets/tutorial/carve_%s.png"

	func _init() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	## Adds carving `id` (carve_<id>.png) centred at `pos` (room coordinates).
	func carve(id: String, pos: Vector2) -> void:
		var path := DIR % id
		if not ResourceLoader.exists(path):
			push_warning("[Tutorial] missing floor carving " + path)
			return
		var s := Sprite2D.new()
		s.name = "Carve_" + id
		s.texture = load(path)
		s.scale = Vector2(2, 2) # same pixel size as the 16 px tiles drawn at 32 px
		s.position = pos.round()
		add_child(s)

## Small gold portal in the start room: walking into it skips the rest of the tutorial.
class SkipPortal extends Area2D:
	signal entered
	var _sprite: Sprite2D
	var _fired := false

	func _init() -> void:
		collision_layer = 0
		collision_mask = 1 # the player, like Room's ExitPortal
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 22.0
		shape.shape = circle
		add_child(shape)
		_sprite = Sprite2D.new()
		if ResourceLoader.exists("res://assets/sprites/portal_exit.png"):
			_sprite.texture = load("res://assets/sprites/portal_exit.png")
		_sprite.scale = Vector2(0.6, 0.6)
		_sprite.modulate = Color(1.35, 1.1, 0.55, 0.85) # gold, so it is not mistaken for the exit
		add_child(_sprite)
		body_entered.connect(_on_body_entered)

	func _process(delta: float) -> void:
		_sprite.rotation += delta * 1.4

	func _on_body_entered(body: Node2D) -> void:
		if body is Player and not _fired:
			_fired = true
			entered.emit()
