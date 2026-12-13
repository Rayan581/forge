class_name DungeonGenerator
extends RefCounted

enum RoomType { START, COMBAT, HAZARD, TREASURE, EXIT }

class RoomData:
	var grid_pos: Vector2i
	var world_pos: Vector2
	var room_type: RoomType = RoomType.COMBAT
	var doors: Dictionary = {"N": false, "S": false, "E": false, "W": false}
	var is_cleared: bool = false
	var is_visited: bool = false
	var enemies_count: int = 0
	var hazards_count: int = 0
	var pickups_count: int = 0
	## Interior size in pixels (CONTRACT section 4). Multiples of 32 so the 32 px tiles line up.
	var size: Vector2 = Vector2(880, 520)
	## BFS distance (in doors) from the start room.
	var depth: int = 0
	## Per-door corridor length in px: interior edge of this room to the interior edge of the
	## neighbour behind that door (includes both rooms' 32 px wall rings). Only set for open doors.
	var corridors: Dictionary = {}
	## Seed for purely cosmetic randomness (floor variants, torch placement).
	var visual_seed: int = 0
	## On THE critical path: one shortest start->exit door path (FORGE prefers the main path it was
	## built from when a loop creates an equally short alternative). Start and exit are always on it.
	var on_critical_path: bool = false
	## Off the critical path: a side branch the player can skip (FORGE puts treasure here first).
	var is_optional: bool = false
	## depth / exit depth, 0 at the start, 1 at the exit (FORGE pacing key).
	var path_progress: float = 0.0
	## FORGE only: the critical-path room just before the exit (few enemies, pickups first).
	var is_breather: bool = false

const WALL_THICK: float = 32.0
const DOOR_WIDTH: float = 96.0
## Room interior sizes are picked from these ladders. Every value is = 32 (mod 64) so the room's
## half-extent is = 16 (mod 32): the 96 px door (half = 48) then lands exactly on the 32 px tile grid
## measured from the room edge, and corridor lengths stay multiples of 32.
const WIDTH_STEPS: Array = [608, 672, 736, 800, 864, 928, 992, 1056, 1120]
const HEIGHT_STEPS: Array = [416, 480, 544, 608, 672]
const MIN_ROOM_SIZE: Vector2 = Vector2(560, 400)
const MAX_ROOM_SIZE: Vector2 = Vector2(1120, 720)
const LAYOUT_ATTEMPTS: int = 24
## FORGE: extra (loop) doors per floor, chosen uniformly in 0..max_loops_for(count).
const LOOP_TRY_LIMIT: int = 2

const DIRS: Array = [
	{"dir": Vector2i(0, -1), "name": "N", "opp": "S"},
	{"dir": Vector2i(0, 1), "name": "S", "opp": "N"},
	{"dir": Vector2i(1, 0), "name": "E", "opp": "W"},
	{"dir": Vector2i(-1, 0), "name": "W", "opp": "E"}
]

## Layout algorithm: LAYOUT_FORGE (random walk, the adaptive game) or LAYOUT_BSP (non-adaptive BSP
## baseline, see BSPGenerator.gd). Main sets it from DifficultyManager.generator_mode before each floor.
const LAYOUT_FORGE: String = "forge"
const LAYOUT_BSP: String = "bsp"
var layout_mode: String = LAYOUT_FORGE
var bsp_min_rooms: int = 5
var bsp_max_rooms: int = 9

var rooms: Dictionary = {} # Vector2i -> RoomData
var start_room_pos: Vector2i = Vector2i.ZERO
var exit_room_pos: Vector2i = Vector2i.ZERO
## FORGE: number of loop doors added to the last generated floor (0 for BSP).
var loops_added: int = 0
var _forge_exit_pos: Vector2i = Vector2i.ZERO
var _main_path: Dictionary = {} # FORGE: cells of the built main path (tie-break for _tag_paths)

## Minimum gap between the interior edges of two grid-adjacent rooms (two 32 px wall rings plus
## at least 96 px of open corridor). Real corridor lengths vary per door, see RoomData.corridors.
var corridor_spacing: float = 160.0

## target_room_count now normally comes from p_diff.room_count_target, which the
## PPO policy sets after each level based on how the player performed. Main.gd
## still passes it explicitly so this function stays testable in isolation.
func generate_dungeon(p_diff: DifficultyManager, target_room_count: int = 6) -> Dictionary:
	rooms.clear()
	loops_added = 0
	if layout_mode == LAYOUT_BSP:
		return _generate_bsp(p_diff)

	# 1. FORGE layout: a critical path of guaranteed length is built first, then dead-end side
	#    branches (strictly shallower than the exit), then 0-2 loop doors that may not shortcut the
	#    path below min_critical_depth(). Deterministic under the global seed.
	target_room_count = maxi(1, target_room_count)
	var min_d: int = min_critical_depth(target_room_count)
	var max_d: int = maxi(min_d, mini(target_room_count - 1, int(ceil(target_room_count * 0.6))))
	var path_len: int = randi_range(min_d, max_d)
	var built: Dictionary = {}
	for attempt in range(LAYOUT_ATTEMPTS):
		built = _try_forge_layout(target_room_count, path_len)
		if not built.is_empty():
			break
	if built.is_empty():
		built = _fallback_forge_layout(target_room_count, path_len)
	rooms = built
	start_room_pos = Vector2i.ZERO
	exit_room_pos = _forge_exit_pos
	loops_added = _add_loops(target_room_count, min_d)

	# 2. Depths / critical path tags. Exit stays the unique deepest room (branches are built
	#    shallower and loops are rejected otherwise).
	_tag_paths()
	if exit_room_pos != start_room_pos:
		rooms[exit_room_pos].room_type = RoomType.EXIT

	# 3. Room types + enemy/hazard/pickup counts, paced along the critical path.
	_assign_types_paced(p_diff)

	# 4. Per-room sizes, then world positions / per-door corridor lengths.
	_assign_sizes(target_room_count)
	_layout_world()
	for pos in rooms.keys():
		rooms[pos].visual_seed = randi()
	return rooms

## BSP research baseline. Byte-for-byte the pre-pacing pipeline (same RNG call order): do not change.
func _generate_bsp(p_diff: DifficultyManager) -> Dictionary:
	var bsp_sizes: Dictionary = {}
	rooms = _bsp_layout(bsp_sizes)
	start_room_pos = Vector2i.ZERO

	# Exit = a room at the maximum BFS depth (door-graph distance), never the grid-Manhattan one.
	var depth_map = bfs_depths(rooms, start_room_pos)
	var max_depth = 0
	for pos in rooms.keys():
		rooms[pos].depth = depth_map[pos]
		max_depth = maxi(max_depth, depth_map[pos])
	exit_room_pos = _pick_exit(rooms, depth_map, max_depth)
	rooms[exit_room_pos].room_type = RoomType.EXIT
	_tag_paths() # pure bookkeeping, no RNG

	_assign_types_legacy(p_diff)
	for pos in rooms.keys():
		rooms[pos].size = bsp_sizes[pos] # BSP: room size follows the leaf size
	_layout_world()
	for pos in rooms.keys():
		rooms[pos].visual_seed = randi()
	return rooms

## Original (shuffle-based) type assignment. Kept unchanged for the BSP baseline.
func _assign_types_legacy(p_diff: DifficultyManager) -> void:
	var available_keys = []
	for pos in rooms.keys():
		if pos != start_room_pos and pos != exit_room_pos:
			available_keys.append(pos)
	available_keys.shuffle()

	# Determine special room ratios based on environmental vector M
	# High hazard density -> More hazard-heavy rooms
	# Low resource scarcity -> More treasure rooms with health pickups
	var num_hazard_rooms = clampi(int(p_diff.hazard_density * float(available_keys.size())), 1, available_keys.size())
	var num_treasure_rooms = clampi(int((1.0 - p_diff.resource_scarcity) * 2.5), 1, 3)

	for i in range(available_keys.size()):
		var pos = available_keys[i]
		var r = rooms[pos]
		if i < num_hazard_rooms:
			r.room_type = RoomType.HAZARD
			r.hazards_count = clampi(int(p_diff.hazard_density * 10.0), 3, 10)
			r.enemies_count = _scale_enemies(randi_range(1, 3), p_diff)
		elif i < num_hazard_rooms + num_treasure_rooms:
			r.room_type = RoomType.TREASURE
			r.pickups_count = randi_range(2, 4)
			r.enemies_count = _scale_enemies(randi_range(1, 2), p_diff)
		else:
			r.room_type = RoomType.COMBAT
			r.enemies_count = _scale_enemies(randi_range(2, 5), p_diff)
			r.hazards_count = clampi(int(p_diff.hazard_density * 4.0), 0, 4)
			r.pickups_count = 1 if randf() > p_diff.resource_scarcity else 0

	# Configure Exit Room
	rooms[exit_room_pos].enemies_count = _scale_enemies(clampi(int(3 + p_diff.hazard_density * 3.0), 3, 6), p_diff)
	rooms[exit_room_pos].hazards_count = clampi(int(p_diff.hazard_density * 6.0), 1, 6)

## FORGE pacing. The NUMBER of hazard / treasure / combat rooms and every per-room draw use exactly
## the legacy formulas and distributions (so the expected per-floor totals the PPO/Judge sim models,
## ml_spike/train_ppo_difficulty.py::_room_layout, are unchanged); only WHERE things go changes:
##   * treasure -> optional dead-end branches first, then other optional rooms, then the breather
##   * hazard   -> middle of the critical path, spaced (no two door-adjacent if avoidable),
##                 never the breather / first room if avoidable
##   * enemy counts (per type) sorted ascending by path_progress: easy near the start, ramping up,
##                 the breather gets the smallest draw
##   * combat-room pickups go to the breather first, then the deepest rooms
func _assign_types_paced(p_diff: DifficultyManager) -> void:
	var keys: Array = []
	for pos in rooms.keys():
		if pos != start_room_pos and pos != exit_room_pos:
			keys.append(pos)
	var avail: int = keys.size()
	if exit_room_pos != start_room_pos:
		_configure_exit(p_diff)
	if avail == 0:
		return
	var n_haz: int = clampi(int(p_diff.hazard_density * float(avail)), 1, avail)
	var n_tre: int = mini(clampi(int((1.0 - p_diff.resource_scarcity) * 2.5), 1, 3), avail - n_haz)
	var degree: Dictionary = {}
	for pos in keys:
		var n := 0
		for dn in ["N", "S", "E", "W"]:
			if rooms[pos].doors[dn]:
				n += 1
		degree[pos] = n

	var free: Array = keys.duplicate()
	# Treasure: optional dead ends (deepest first) > optional > breather > anything.
	var treasure: Array = []
	for i in range(n_tre):
		var best_pos = null
		var best_s := -INF
		for pos in free:
			var r: RoomData = rooms[pos]
			var sc: float = r.path_progress * 10.0 + randf()
			if r.is_optional:
				sc += 100.0 + (50.0 if degree[pos] == 1 else 0.0)
			elif r.is_breather:
				sc += 40.0
			if sc > best_s:
				best_s = sc
				best_pos = pos
		treasure.append(best_pos)
		free.erase(best_pos)
	# Hazard: mid critical path, spaced apart.
	var hazard: Array = []
	for i in range(n_haz):
		var best_pos = null
		var best_s := -INF
		for pos in free:
			var r: RoomData = rooms[pos]
			var sc: float = 60.0 - absf(r.path_progress - 0.55) * 80.0 + randf() * 8.0
			if r.on_critical_path:
				sc += 40.0
			if r.is_breather:
				sc -= 200.0
			if r.depth == 1:
				sc -= 25.0
			for h in hazard:
				if _door_adjacent(pos, h):
					sc -= 60.0
			if sc > best_s:
				best_s = sc
				best_pos = pos
		hazard.append(best_pos)
		free.erase(best_pos)
	var combat: Array = free

	for pos in hazard:
		rooms[pos].room_type = RoomType.HAZARD
		rooms[pos].hazards_count = clampi(int(p_diff.hazard_density * 10.0), 3, 10)
	for pos in treasure:
		rooms[pos].room_type = RoomType.TREASURE
		rooms[pos].pickups_count = randi_range(2, 4)
	for pos in combat:
		rooms[pos].room_type = RoomType.COMBAT
		rooms[pos].hazards_count = clampi(int(p_diff.hazard_density * 4.0), 0, 4)

	_ramp_enemies(hazard, 1, 3, p_diff)
	_ramp_enemies(treasure, 1, 2, p_diff)
	_ramp_enemies(combat, 2, 5, p_diff)

	# Combat pickups: same per-room draw as before, redistributed (breather first, then deepest).
	var n_pick := 0
	for pos in combat:
		if randf() > p_diff.resource_scarcity:
			n_pick += 1
	var order: Array = combat.duplicate()
	order.sort_custom(func(a, b): return _pickup_key(a) > _pickup_key(b))
	for i in range(order.size()):
		rooms[order[i]].pickups_count = 1 if i < n_pick else 0

func _configure_exit(p_diff: DifficultyManager) -> void:
	rooms[exit_room_pos].enemies_count = _scale_enemies(clampi(int(3 + p_diff.hazard_density * 3.0), 3, 6), p_diff)
	rooms[exit_room_pos].hazards_count = clampi(int(p_diff.hazard_density * 6.0), 1, 6)

## Pickup priority: the breather first, then the deepest rooms.
func _pickup_key(pos: Vector2i) -> float:
	return 2.0 if rooms[pos].is_breather else rooms[pos].path_progress

## Pacing key: progress along the path; the breather sorts below everything.
func _intensity(pos: Vector2i) -> float:
	var r: RoomData = rooms[pos]
	return -1.0 if r.is_breather else r.path_progress

## Draws one base count per room (same distribution as the legacy per-room draw), then hands the
## smallest draws to the earliest rooms, so the total is unchanged but the floor ramps up.
func _ramp_enemies(group: Array, lo: int, hi: int, p_diff: DifficultyManager) -> void:
	var draws: Array = []
	for i in range(group.size()):
		draws.append(randi_range(lo, hi))
	draws.sort()
	var order: Array = group.duplicate()
	order.sort_custom(func(a, b): return _intensity(a) < _intensity(b))
	for i in range(order.size()):
		rooms[order[i]].enemies_count = _scale_enemies(draws[i], p_diff)

func _door_adjacent(a: Vector2i, b: Vector2i) -> bool:
	for d in DIRS:
		if a + d.dir == b:
			return rooms[a].doors[d.name]
	return false

## Applies the PPO-controlled enemy_count_scale on top of the base random count,
## keeping at least 1 enemy in rooms that were meant to have any.
func _scale_enemies(base_count: int, p_diff: DifficultyManager) -> int:
	if base_count <= 0:
		return 0
	return max(1, int(round(base_count * p_diff.enemy_count_scale)))


## --- Layout helpers -------------------------------------------------------------------------

func _new_room(pos: Vector2i) -> RoomData:
	var r = RoomData.new()
	r.grid_pos = pos
	return r

func _make_start() -> Dictionary:
	var layout: Dictionary = {}
	var start = _new_room(Vector2i.ZERO)
	start.room_type = RoomType.START
	start.is_visited = true
	start.is_cleared = true
	layout[Vector2i.ZERO] = start
	return layout

func _connect(layout: Dictionary, parent_pos: Vector2i, d: Dictionary) -> Vector2i:
	var np = parent_pos + d.dir
	layout[np] = _new_room(np)
	layout[parent_pos].doors[d.name] = true
	layout[np].doors[d.opp] = true
	return np

## Hard lower bound on the start->exit door distance of a FORGE floor with `count` rooms.
static func min_critical_depth(count: int) -> int:
	if count <= 1:
		return 0
	if count == 2:
		return 1
	return maxi(2, int(ceil(count * 0.5)))

static func max_loops_for(count: int) -> int:
	if count < 5:
		return 0
	return 1 if count < 7 else LOOP_TRY_LIMIT

## FORGE layout, one try: a self-avoiding walk of `path_len` doors (the critical path, ending on a
## cell not in line with the start), then side branches grown from non-exit rooms so that every
## branch room stays strictly shallower than the exit. Returns {} if the walk boxed itself in.
func _try_forge_layout(count: int, path_len: int) -> Dictionary:
	var layout = _make_start()
	var depth: Dictionary = {Vector2i.ZERO: 0}
	var cur := Vector2i.ZERO
	_main_path = {cur: true}
	for step in range(path_len):
		var options: Array = []
		for d in DIRS:
			var np: Vector2i = cur + d.dir
			if layout.has(np):
				continue
			if step == path_len - 1 and path_len >= 2 and (np.x == 0 or np.y == 0):
				continue # exit must not be in line with the start
			options.append(d)
		if options.is_empty():
			return {}
		cur = _connect(layout, cur, options[randi() % options.size()])
		depth[cur] = step + 1
		_main_path[cur] = true
	_forge_exit_pos = cur
	if not _grow_branches(layout, depth, count, path_len, cur):
		return {}
	return layout

## Grows optional side rooms until the layout has `count` rooms. A branch keeps extending its last
## room 40% of the time (longer side passages), otherwise it starts from any eligible room.
func _grow_branches(layout: Dictionary, depth: Dictionary, count: int, path_len: int, exit_pos: Vector2i) -> bool:
	var last = null
	var guard := 0
	while layout.size() < count:
		guard += 1
		if guard > 64:
			return false
		var cands: Array = []
		for pos in layout.keys():
			if pos == exit_pos or depth[pos] + 1 >= path_len:
				continue
			for d in DIRS:
				if not layout.has(pos + d.dir):
					cands.append(pos)
					break
		if cands.is_empty():
			return false
		var parent: Vector2i = cands[randi() % cands.size()]
		if last != null and last in cands and randf() < 0.4:
			parent = last
		var dirs: Array = DIRS.duplicate()
		dirs.shuffle()
		for d in dirs:
			if not layout.has(parent + d.dir):
				last = _connect(layout, parent, d)
				depth[last] = depth[parent] + 1
				break
	return true

## Deterministic last resort (never needed in the CI sweep): straight east path with a final step
## south (exit off-axis), branches hung north then south of the path rooms.
func _fallback_forge_layout(count: int, path_len: int) -> Dictionary:
	var layout = _make_start()
	var pos := Vector2i.ZERO
	_main_path = {pos: true}
	for i in range(path_len):
		pos = _connect(layout, pos, DIRS[1] if (i == path_len - 1 and path_len >= 2) else DIRS[2])
		_main_path[pos] = true
	_forge_exit_pos = pos
	for side in [DIRS[0], DIRS[1]]:
		for x in range(maxi(0, path_len - 1)):
			if layout.size() >= count:
				return layout
			var p := Vector2i(x, 0)
			if layout.has(p) and not layout.has(p + side.dir) and x + 1 < path_len:
				_connect(layout, p, side)
	while layout.size() < count: # unreachable for count <= 2 * path_len - 1; keeps the count exact
		pos = _connect(layout, pos, DIRS[2])
		_forge_exit_pos = pos
		_main_path[pos] = true
	return layout

## Adds 0..max_loops_for(count) extra doors between grid-adjacent, not-yet-connected rooms. The exit
## is never part of a loop (so it stays a one-door end room), start<->exit is never joined, and a
## loop is rejected if the exit's BFS depth would drop below `min_d` or the exit would stop being the
## unique deepest room.
func _add_loops(count: int, min_d: int) -> int:
	var max_loops := max_loops_for(count)
	if max_loops == 0:
		return 0
	var want := randi_range(0, max_loops)
	if want == 0:
		return 0
	var cands: Array = []
	for pos in rooms.keys():
		for d in [DIRS[1], DIRS[2]]: # S and E: each unordered pair once
			var np: Vector2i = pos + d.dir
			if not rooms.has(np) or rooms[pos].doors[d.name]:
				continue
			if pos == exit_room_pos or np == exit_room_pos:
				continue
			cands.append([pos, d])
	cands.shuffle()
	var added := 0
	for c in cands:
		if added >= want:
			break
		var a: Vector2i = c[0]
		var d: Dictionary = c[1]
		var b: Vector2i = a + d.dir
		rooms[a].doors[d.name] = true
		rooms[b].doors[d.opp] = true
		if _exit_ok(min_d):
			added += 1
		else:
			rooms[a].doors[d.name] = false
			rooms[b].doors[d.opp] = false
	return added

func _exit_ok(min_d: int) -> bool:
	var depths := bfs_depths(rooms, start_room_pos)
	var ed: int = depths.get(exit_room_pos, -1)
	if ed < min_d:
		return false
	for pos in depths.keys():
		if pos != exit_room_pos and depths[pos] >= ed:
			return false
	return true

## Fills depth / on_critical_path / is_optional / path_progress / is_breather. No RNG.
## The critical path is traced back from the exit along strictly decreasing BFS depth, preferring
## main-path cells (FORGE) and otherwise DIRS order, so it is one well-defined shortest path.
func _tag_paths() -> void:
	var from_start := bfs_depths(rooms, start_room_pos)
	var ed: int = from_start.get(exit_room_pos, 0)
	for pos in rooms.keys():
		var r: RoomData = rooms[pos]
		r.depth = from_start.get(pos, -1)
		r.on_critical_path = false
		r.path_progress = float(r.depth) / float(ed) if ed > 0 else 0.0
		r.is_breather = false
	var cur: Vector2i = exit_room_pos
	rooms[cur].on_critical_path = true
	while cur != start_room_pos:
		var nxt = null
		for d in DIRS:
			var nb: Vector2i = cur + d.dir
			if rooms[cur].doors[d.name] and rooms.has(nb) and from_start.get(nb, -1) == from_start[cur] - 1:
				if nxt == null or (layout_mode != LAYOUT_BSP and _main_path.has(nb) and not _main_path.has(nxt)):
					nxt = nb
		if nxt == null:
			break # disconnected exit: cannot happen for generated layouts
		cur = nxt
		rooms[cur].on_critical_path = true
		if from_start[cur] == ed - 1 and cur != start_room_pos and layout_mode != LAYOUT_BSP:
			rooms[cur].is_breather = true
	for pos in rooms.keys():
		rooms[pos].is_optional = not rooms[pos].on_critical_path

## BSP baseline layout as RoomData (start at grid 0,0). Fills `sizes_out` with pos -> size.
func _bsp_layout(sizes_out: Dictionary) -> Dictionary:
	var bsp := BSPGenerator.new()
	bsp.min_rooms = bsp_min_rooms
	bsp.max_rooms = bsp_max_rooms
	var data: Dictionary = bsp.generate()
	var layout: Dictionary = _make_start()
	for pos in data.sizes.keys():
		if not layout.has(pos):
			layout[pos] = _new_room(pos)
		for dn in ["N", "S", "E", "W"]:
			layout[pos].doors[dn] = bool(data.doors[pos][dn])
		sizes_out[pos] = data.sizes[pos]
	return layout

## BFS over the door graph. Returns Vector2i -> depth (number of doors from `from`).
static func bfs_depths(layout: Dictionary, from: Vector2i) -> Dictionary:
	var depths: Dictionary = {from: 0}
	var queue: Array[Vector2i] = [from]
	var offs = {"N": Vector2i(0, -1), "S": Vector2i(0, 1), "E": Vector2i(1, 0), "W": Vector2i(-1, 0)}
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for dn in offs.keys():
			if layout[cur].doors[dn]:
				var nxt: Vector2i = cur + offs[dn]
				if layout.has(nxt) and not depths.has(nxt):
					depths[nxt] = depths[cur] + 1
					queue.append(nxt)
	return depths

## Among rooms at the maximum BFS depth prefer one that is not in line with the start (so it can't
## be seen straight down a chain of doors), then the one farthest away on the grid.
func _pick_exit(layout: Dictionary, depths: Dictionary, max_d: int) -> Vector2i:
	var best_pos = Vector2i.ZERO
	var best_key = -1
	for pos in layout.keys():
		if depths.get(pos, -1) != max_d:
			continue
		var key = abs(pos.x) + abs(pos.y) + (100 if (pos.x != 0 and pos.y != 0) else 0)
		if key > best_key:
			best_key = key
			best_pos = pos
	return best_pos

func _assign_sizes(count: int) -> void:
	# Bigger dungeons use slightly smaller rooms so the world stays traversable.
	var cap_w: int = WIDTH_STEPS.size() - (1 if count >= 8 else 0)
	var cap_h: int = HEIGHT_STEPS.size() - (1 if count >= 8 else 0)
	for pos in rooms.keys():
		var r: RoomData = rooms[pos]
		var bw = 0
		var bh = 0
		match r.room_type:
			RoomType.EXIT:
				bw = 3
				bh = 1
			RoomType.COMBAT:
				bw = 1
			RoomType.TREASURE, RoomType.START:
				bw = -1
		var wi = clampi(randi_range(0, cap_w - 1) + bw, 0, cap_w - 1)
		var hi = clampi(randi_range(0, cap_h - 1) + bh, 0, cap_h - 1)
		r.size = Vector2(WIDTH_STEPS[wi], HEIGHT_STEPS[hi])

## Rooms sit on the centres of a column/row table (each column as wide as its widest room, each
## row as tall as its tallest), so neighbouring doors always line up in a straight corridor while
## the corridor length adapts to both rooms' sizes.
func _layout_world() -> void:
	var col_w: Dictionary = {}
	var row_h: Dictionary = {}
	for pos in rooms.keys():
		col_w[pos.x] = maxf(col_w.get(pos.x, 0.0), rooms[pos].size.x)
		row_h[pos.y] = maxf(row_h.get(pos.y, 0.0), rooms[pos].size.y)
	var cx: Dictionary = {}
	var cy: Dictionary = {}
	var xs = col_w.keys()
	xs.sort()
	var cursor = 0.0
	for x in xs:
		cx[x] = cursor + col_w[x] / 2.0
		cursor += col_w[x] + corridor_spacing
	var ys = row_h.keys()
	ys.sort()
	cursor = 0.0
	for y in ys:
		cy[y] = cursor + row_h[y] / 2.0
		cursor += row_h[y] + corridor_spacing
	var origin = Vector2(cx[0], cy[0]) # start room (grid 0,0) sits at the world origin
	for pos in rooms.keys():
		rooms[pos].world_pos = Vector2(cx[pos.x], cy[pos.y]) - origin
	for pos in rooms.keys():
		var r: RoomData = rooms[pos]
		r.corridors.clear()
		for d in DIRS:
			if r.doors[d.name] and rooms.has(pos + d.dir):
				var nb: RoomData = rooms[pos + d.dir]
				if d.dir.x != 0:
					r.corridors[d.name] = absf(nb.world_pos.x - r.world_pos.x) - (r.size.x + nb.size.x) / 2.0
				else:
					r.corridors[d.name] = absf(nb.world_pos.y - r.world_pos.y) - (r.size.y + nb.size.y) / 2.0
