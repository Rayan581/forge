class_name MiniMap
extends Control

var rooms_data: Dictionary = {}
var current_player_grid_pos: Vector2i = Vector2i.ZERO
var cell_size: float = 24.0
var cell_spacing: float = 6.0
var reveal_exit: bool = false # set true by DefenseOverlay's Auto-Kill testing toggle

const DIRS := {"N": Vector2i(0, -1), "S": Vector2i(0, 1), "E": Vector2i(1, 0), "W": Vector2i(-1, 0)}

# Room colours from the shared UI palette (ForgeUI).
const C_UNKNOWN := Color(0.16, 0.19, 0.27)
const C_START := Color("3f8fb8")
const C_EXIT := Color("8e5fd6")
const C_HAZARD := Color("b8383f")
const C_TREASURE := Color("d9ab3f")
const C_CLEARED := Color("4fa878")
const C_ACTIVE := Color("a8553a")
const C_EDGE := Color("05070c")

func set_dungeon_data(p_rooms: Dictionary, p_start: Vector2i) -> void:
	rooms_data = p_rooms
	current_player_grid_pos = p_start
	queue_redraw()

func set_reveal_exit(enabled: bool) -> void:
	reveal_exit = enabled
	queue_redraw()

func update_player_pos(p_pos: Vector2i) -> void:
	current_player_grid_pos = p_pos
	if rooms_data.has(p_pos):
		rooms_data[p_pos].is_visited = true
	queue_redraw()

## Fog of war (GameSettings.minimap_fog, off by default): a room is drawn when visited, when it is
## the player's room, when the exit is revealed (Auto-Kill testing), or as an outline when a door of
## a visited room leads to it. Without fog every room is drawn, as before.
func is_room_shown(pos: Vector2i) -> bool:
	if not rooms_data.has(pos):
		return false
	if not GameSettings.minimap_fog:
		return true
	var r = rooms_data[pos]
	if r.is_visited or pos == current_player_grid_pos:
		return true
	if reveal_exit and r.room_type == DungeonGenerator.RoomType.EXIT:
		return true
	return _next_to_visited(pos)

func _next_to_visited(pos: Vector2i) -> bool:
	for d in DIRS.keys():
		var n: Vector2i = pos + DIRS[d]
		if rooms_data.has(n) and (rooms_data[n].is_visited or n == current_player_grid_pos):
			var back := {"N": "S", "S": "N", "E": "W", "W": "E"}[d] as String
			if rooms_data[n].doors.get(back, false):
				return true
	return false

## Maps world space (room world_pos / size) into the panel, so rooms keep their relative sizes.
## Everything is snapped to whole pixels so it reads as pixel art next to the HUD.
func _draw() -> void:
	# Frame first (same pixel frame as the HUD card).
	draw_style_box(ForgeUI.frame("frame_hud", 0, 0), Rect2(Vector2.ZERO, size))
	if rooms_data.is_empty():
		return
	var pad = 12.0
	var lo = Vector2(INF, INF)
	var hi = Vector2(-INF, -INF)
	for pos in rooms_data.keys():
		var r0 = rooms_data[pos]
		lo = lo.min(r0.world_pos - r0.size / 2.0)
		hi = hi.max(r0.world_pos + r0.size / 2.0)
	var extent = hi - lo
	var scl = minf((size.x - 2.0 * pad) / extent.x, (size.y - 2.0 * pad) / extent.y)
	var origin = (size - extent * scl) / 2.0 - lo * scl

	# Corridors between connected rooms (centre to centre), only between rooms that are drawn.
	for pos in rooms_data.keys():
		if not is_room_shown(pos):
			continue
		var rc = rooms_data[pos]
		var c0: Vector2 = (origin + rc.world_pos * scl).floor()
		for d in ["E", "S"]:
			var n: Vector2i = pos + DIRS[d]
			if rc.doors[d] and rooms_data.has(n) and is_room_shown(n):
				var c1: Vector2 = (origin + rooms_data[n].world_pos * scl).floor()
				draw_rect(Rect2(c0.min(c1) - Vector2(1, 1), (c1 - c0).abs() + Vector2(2, 2)), Color(0.36, 0.41, 0.52))

	# Rooms.
	for pos in rooms_data.keys():
		if not is_room_shown(pos):
			continue
		var r = rooms_data[pos]
		var rsz := Vector2(maxf(roundf(r.size.x * scl), 4.0), maxf(roundf(r.size.y * scl), 4.0))
		var rc0: Vector2 = (origin + r.world_pos * scl).floor()
		var r_rect := Rect2((rc0 - rsz / 2.0).floor(), rsz)

		# When Auto-Kill testing mode is on, reveal the exit room (the one with
		# the door/portal) even before the player has ever set foot in it.
		var is_exit_revealed = reveal_exit and r.room_type == DungeonGenerator.RoomType.EXIT
		var known: bool = r.is_visited or is_exit_revealed

		if GameSettings.minimap_fog and not known and pos != current_player_grid_pos:
			# Fog: a room seen only through a door is an outline.
			draw_rect(r_rect, Color(C_UNKNOWN, 0.5))
			draw_rect(r_rect, Color(0.36, 0.41, 0.52), false, 2.0)
			continue

		var room_color := C_UNKNOWN
		if known:
			if r.room_type == DungeonGenerator.RoomType.START:
				room_color = C_START
			elif r.room_type == DungeonGenerator.RoomType.EXIT:
				room_color = C_EXIT
			elif r.room_type == DungeonGenerator.RoomType.HAZARD:
				room_color = C_HAZARD
			elif r.room_type == DungeonGenerator.RoomType.TREASURE:
				room_color = C_TREASURE
			elif r.is_cleared:
				room_color = C_CLEARED
			else:
				room_color = C_ACTIVE

		draw_rect(r_rect, room_color)
		# pixel bevel: light top edge, dark outline
		draw_rect(Rect2(r_rect.position, Vector2(r_rect.size.x, 2)), room_color.lightened(0.25))
		draw_rect(r_rect, C_EDGE, false, 2.0)

		# Ring marker so a revealed-but-unvisited exit room reads clearly as
		# "the room with the door", distinct from one you've already explored.
		if is_exit_revealed and not r.is_visited:
			draw_rect(Rect2(rc0 - Vector2(3, 3), Vector2(6, 6)), Color(1, 1, 1, 0.9), false, 2.0)

		# Current player marker: white frame + square pip.
		if pos == current_player_grid_pos:
			draw_rect(r_rect.grow(2.0), Color(1, 1, 1), false, 2.0)
			draw_rect(Rect2(rc0 - Vector2(3, 3), Vector2(6, 6)), C_EDGE)
			draw_rect(Rect2(rc0 - Vector2(2, 2), Vector2(4, 4)), Color(1, 1, 1))
