# tests/test_dungeon_structure.gd
# FORGE layout structure (DungeonGenerator, layout_mode = "forge"), room counts 3-9 x SEEDS seeds with
# varied hazard / scarcity / enemy-count knobs:
#   1. exact room count, start at (0,0), symmetric doors, every room reachable
#   2. exit BFS depth >= DungeonGenerator.min_critical_depth(n), exit is the unique deepest room, has
#      exactly one door and (n >= 3) is not in line with the start
#   3. loops: extra doors == gen.loops_added <= max_loops_for(n), none for n < 5, never start<->exit,
#      present on some seeds for every n >= 5
#   4. tags: depth == BFS depth, on_critical_path <=> on a shortest start->exit path, is_optional is
#      its complement, every n >= 5 floor has optional rooms, one breather (the exit's neighbour)
#   5. pacing: room-type counts follow the legacy formulas, treasure sits in an optional room when one
#      exists, breather is not a hazard room unless unavoidable, enemy counts ramp within each type
#   6. every open door has a corridor length on both sides (Room.gd builds loop corridors too)
#   7. same seed -> same floor; BSP baseline output is byte-identical to the pre-change generator
#
# Run:  godot --headless --path godot_prototype --script res://tests/test_dungeon_structure.gd
extends SceneTree

const SEEDS: int = 300
const COUNTS: Array = [3, 4, 5, 6, 7, 8, 9]
const OFFS := {"N": Vector2i(0, -1), "S": Vector2i(0, 1), "E": Vector2i(1, 0), "W": Vector2i(-1, 0)}
const OPP := {"N": "S", "S": "N", "E": "W", "W": "E"}
## md5 of 40 seeded BSP floors produced by the generator BEFORE the FORGE pacing change.
const BSP_HASH := "9c8e0b12b39760cbce45e1cd622c52c7"
const RT = DungeonGenerator.RoomType

var failures: Array[String] = []

func _fail(msg: String) -> void:
	if failures.size() < 40:
		failures.append(msg)

func _set_knobs(dm, s: int) -> void:
	dm.hazard_density = 0.05 + 0.75 * float(s % 5) / 4.0
	dm.resource_scarcity = 0.1 + 0.8 * float(s % 3) / 2.0
	dm.enemy_count_scale = [0.6, 1.0, 1.6][s % 3]

func _signature(rooms: Dictionary) -> String:
	var keys: Array = rooms.keys()
	keys.sort()
	var parts: Array[String] = []
	for k in keys:
		var r = rooms[k]
		parts.append("%s:%s:%d:%d:%d:%d:%s" % [str(k), str(r.doors), r.room_type, r.enemies_count,
			r.hazards_count, r.pickups_count, str(r.size)])
	return ",".join(parts)

func _bsp_hash(gen, dm) -> String:
	gen.layout_mode = DungeonGenerator.LAYOUT_BSP
	dm.enemy_count_scale = 1.0
	var acc: String = ""
	for s in range(1, 41):
		seed(s * 7919)
		dm.hazard_density = 0.05 + 0.75 * float(s % 5) / 4.0
		dm.resource_scarcity = 0.1 + 0.8 * float(s % 3) / 2.0
		var rooms: Dictionary = gen.generate_dungeon(dm, 6)
		var keys = rooms.keys()
		keys.sort()
		for p in keys:
			var r = rooms[p]
			acc += "%s|%d|%s|%d|%d|%d|%s|%s|%d;" % [str(p), r.room_type, str(r.doors), r.enemies_count,
				r.hazards_count, r.pickups_count, str(r.size), str(r.world_pos), r.visual_seed]
		acc += str(gen.exit_room_pos) + "#" + str(randi()) + "\n"
	gen.layout_mode = DungeonGenerator.LAYOUT_FORGE
	return acc.md5_text()

func _connected(rooms: Dictionary, a: Vector2i, b: Vector2i) -> bool:
	for dn in OFFS.keys():
		if a + OFFS[dn] == b:
			return rooms[a].doors[dn]
	return false

func _check(gen, dm, n: int, s: int, stats: Dictionary) -> void:
	var rooms: Dictionary = gen.rooms
	var tag := "n=%d seed=%d" % [n, s]
	var start: Vector2i = gen.start_room_pos
	var ex: Vector2i = gen.exit_room_pos
	if rooms.size() != n:
		_fail("%s: %d rooms" % [tag, rooms.size()])
		return
	if start != Vector2i.ZERO or not rooms.has(ex) or ex == start:
		_fail("%s: bad start/exit %s %s" % [tag, str(start), str(ex)])
		return
	# doors + corridors
	var edges := 0
	for pos in rooms.keys():
		var r = rooms[pos]
		for dn in OFFS.keys():
			if not r.doors[dn]:
				continue
			var nb: Vector2i = pos + OFFS[dn]
			if not rooms.has(nb) or not rooms[nb].doors[OPP[dn]]:
				_fail("%s: asymmetric door %s %s" % [tag, str(pos), dn])
				continue
			if not r.corridors.has(dn) or absf(r.corridors[dn] - rooms[nb].corridors.get(OPP[dn], -1.0)) > 0.01 \
					or r.corridors[dn] < 96.0:
				_fail("%s: corridor %s %s missing/mismatched" % [tag, str(pos), dn])
			edges += 1
	edges /= 2
	var depths: Dictionary = DungeonGenerator.bfs_depths(rooms, start)
	if depths.size() != n:
		_fail("%s: only %d/%d rooms reachable" % [tag, depths.size(), n])
		return
	var ed: int = depths[ex]
	var min_d: int = DungeonGenerator.min_critical_depth(n)
	if ed < min_d:
		_fail("%s: exit depth %d < min %d" % [tag, ed, min_d])
	for pos in depths.keys():
		if pos != ex and depths[pos] >= ed:
			_fail("%s: room %s depth %d >= exit depth %d" % [tag, str(pos), depths[pos], ed])
	if n >= 3 and (ex.x == 0 or ex.y == 0):
		_fail("%s: exit %s in line with start" % [tag, str(ex)])
	var exit_doors := 0
	for dn in OFFS.keys():
		if rooms[ex].doors[dn]:
			exit_doors += 1
	if exit_doors != 1:
		_fail("%s: exit has %d doors" % [tag, exit_doors])
	# loops
	var loops: int = edges - (n - 1)
	if loops != gen.loops_added or loops < 0 or loops > DungeonGenerator.max_loops_for(n):
		_fail("%s: %d loops (loops_added=%d, max %d)" % [tag, loops, gen.loops_added, DungeonGenerator.max_loops_for(n)])
	if loops > 0:
		stats["loops_%d" % n] = stats.get("loops_%d" % n, 0) + 1
	stats["depth_sum_%d" % n] = stats.get("depth_sum_%d" % n, 0) + ed
	# tags
	var to_exit: Dictionary = DungeonGenerator.bfs_depths(rooms, ex)
	var n_opt := 0
	var n_crit := 0
	var crit_depths := {}
	var breathers: Array = []
	for pos in rooms.keys():
		var r = rooms[pos]
		if r.on_critical_path:
			n_crit += 1
			crit_depths[r.depth] = pos
			if depths[pos] + to_exit[pos] != ed:
				_fail("%s: critical room %s not on a shortest path" % [tag, str(pos)])
		if r.depth != depths[pos] or r.is_optional == r.on_critical_path:
			_fail("%s: bad tags on %s" % [tag, str(pos)])
		if r.is_optional:
			n_opt += 1
		if r.is_breather:
			breathers.append(pos)
	# the critical rooms form ONE door-connected path start -> exit with one room per depth
	if n_crit != ed + 1 or crit_depths.size() != ed + 1 or crit_depths.get(0) != start or crit_depths.get(ed) != ex:
		_fail("%s: critical path is not a single start->exit path (%d rooms, exit depth %d)" % [tag, n_crit, ed])
	else:
		for k in range(ed):
			if not _connected(rooms, crit_depths[k], crit_depths[k + 1]):
				_fail("%s: critical path broken between depth %d and %d" % [tag, k, k + 1])
	if n >= 5 and n_opt == 0:
		_fail("%s: no optional rooms" % tag)
	if n_opt > 0:
		stats["opt_%d" % n] = stats.get("opt_%d" % n, 0) + 1
	if ed >= 2 and (breathers.size() != 1 or rooms[breathers[0]].depth != ed - 1 or not rooms[breathers[0]].on_critical_path):
		_fail("%s: breather %s" % [tag, str(breathers)])
	# pacing
	if rooms[start].room_type != RT.START or rooms[ex].room_type != RT.EXIT:
		_fail("%s: start/exit types" % tag)
	var avail := n - 2
	var want_h: int = clampi(int(dm.hazard_density * float(avail)), 1, avail)
	var want_t: int = mini(clampi(int((1.0 - dm.resource_scarcity) * 2.5), 1, 3), avail - want_h)
	var by_type := {RT.HAZARD: [], RT.TREASURE: [], RT.COMBAT: []}
	var opt_free := false
	for pos in rooms.keys():
		var r = rooms[pos]
		if pos == start or pos == ex:
			continue
		if not by_type.has(r.room_type):
			_fail("%s: room %s has type %d" % [tag, str(pos), r.room_type])
			continue
		by_type[r.room_type].append(pos)
		if r.is_optional and r.room_type != RT.TREASURE:
			opt_free = true
	if by_type[RT.HAZARD].size() != want_h or by_type[RT.TREASURE].size() != want_t:
		_fail("%s: %d hazard / %d treasure rooms, want %d / %d" % [tag, by_type[RT.HAZARD].size(),
			by_type[RT.TREASURE].size(), want_h, want_t])
	if want_t > 0 and n_opt > 0:
		var any_opt := false
		for pos in by_type[RT.TREASURE]:
			if rooms[pos].is_optional:
				any_opt = true
		if not any_opt:
			_fail("%s: optional rooms exist but no treasure in them" % tag)
		# treasure never on the critical path while an optional room is still non-treasure
		for pos in by_type[RT.TREASURE]:
			if rooms[pos].on_critical_path and opt_free:
				_fail("%s: treasure on critical path %s while optional rooms free" % [tag, str(pos)])
	if not breathers.is_empty():
		var b = rooms[breathers[0]]
		if b.room_type == RT.HAZARD and by_type[RT.COMBAT].size() > 0:
			_fail("%s: breather is a hazard room although combat rooms exist" % tag)
	for t in by_type.keys():
		var grp: Array = by_type[t]
		for a in grp:
			for b in grp:
				var ka: float = -1.0 if rooms[a].is_breather else rooms[a].path_progress
				var kb: float = -1.0 if rooms[b].is_breather else rooms[b].path_progress
				if ka < kb and rooms[a].enemies_count > rooms[b].enemies_count:
					_fail("%s: enemy ramp broken (%s %d > %s %d)" % [tag, str(a), rooms[a].enemies_count,
						str(b), rooms[b].enemies_count])

func _init() -> void:
	var gen = load("res://scripts/DungeonGenerator.gd").new()
	var dm = load("res://scripts/DifficultyManager.gd").new()
	gen.layout_mode = DungeonGenerator.LAYOUT_FORGE
	var stats: Dictionary = {}
	for n in COUNTS:
		for s in range(1, SEEDS + 1):
			_set_knobs(dm, s)
			seed(s * 31 + n)
			gen.generate_dungeon(dm, n)
			var sig := _signature(gen.rooms)
			_check(gen, dm, n, s, stats)
			if s <= 20:
				seed(s * 31 + n)
				gen.generate_dungeon(dm, n)
				if _signature(gen.rooms) != sig:
					_fail("n=%d seed=%d: not deterministic" % [n, s])
		if n >= 5 and stats.get("loops_%d" % n, 0) == 0:
			_fail("n=%d: no loops in any of %d seeds" % [n, SEEDS])
		print("[FORGE TEST] n=%d: mean exit depth %.2f (min %d), floors with loops %d/%d, with optional rooms %d/%d" % [
			n, float(stats.get("depth_sum_%d" % n, 0)) / SEEDS, DungeonGenerator.min_critical_depth(n),
			stats.get("loops_%d" % n, 0), SEEDS, stats.get("opt_%d" % n, 0), SEEDS])
	var h := _bsp_hash(gen, dm)
	if h != BSP_HASH:
		_fail("BSP baseline output changed: %s != %s" % [h, BSP_HASH])
	if failures.is_empty():
		print("[FORGE TEST] test_dungeon_structure: PASS (%d seeds x room counts %s, BSP hash unchanged)" % [SEEDS, str(COUNTS)])
		quit(0)
	else:
		for f in failures:
			printerr("[FORGE TEST] FAIL: " + f)
		quit(1)
