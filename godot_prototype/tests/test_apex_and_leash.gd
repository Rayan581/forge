extends SceneTree
# (1) Exit-room enemies are leashed and the portal opens only when every living enemy is dead.
# (2) Apex boss has phased combo / dash / wide-slam behaviour. AI is driven manually, frame by frame.
# Run: godot --headless --path godot_prototype --script res://tests/test_apex_and_leash.gd

var failures: Array[String] = []
var DummyScript: GDScript

func _fail(msg: String) -> void:
	failures.append(msg)
	printerr("[FORGE TEST] FAIL: " + msg)

func _make_room(room_type, slots: int = 3, hp: float = 90.0) -> Room:
	var room: Room = load("res://scenes/Room.tscn").instantiate()
	root.add_child(room)
	var dm := DifficultyManager.new()
	dm.set_archetype_mix([1.0, 0, 0, 0, 0])
	dm.enemy_health = hp
	var rd := DungeonGenerator.RoomData.new()
	rd.room_type = room_type
	rd.doors = {"N": true, "S": true, "E": true, "W": true}
	rd.enemies_count = slots
	room.initialize_room(rd, dm)
	return room

func _enemies(room: Room) -> Array:
	var out: Array = []
	for c in room.entities_container.get_children():
		if c is Enemy:
			out.append(c)
	return out

func _make_apex(dist: float) -> Dictionary:
	var room := _make_room(DungeonGenerator.RoomType.EXIT, 1)
	var apex: Enemy = _enemies(room)[0]
	apex.set_physics_process(false)
	apex.position = Vector2.ZERO
	var dummy: Node2D = DummyScript.new()
	root.add_child(dummy)
	dummy.global_position = apex.global_position + Vector2(dist, 0)
	apex.player_ref = dummy
	return {"room": room, "apex": apex, "dummy": dummy}

func _drive(apex: Enemy, dummy: Node2D, secs: float, until: Callable = Callable()) -> void:
	var t := 0.0
	while t < secs:
		if apex.attack_cooldown_timer > 0.0:
			apex.attack_cooldown_timer -= 1.0 / 60.0
		var d := apex.global_position.distance_to(dummy.global_position)
		var dir := (dummy.global_position - apex.global_position).normalized()
		apex._process_apex_ai(d, dir, 1.0 / 60.0)
		t += 1.0 / 60.0
		if until.is_valid() and until.call():
			return

func _initialize() -> void:
	DummyScript = GDScript.new()
	DummyScript.source_code = """extends Node2D
var hits: Array = []
func take_damage(amount: float, _from_dir: Vector2 = Vector2.ZERO) -> void:
	hits.append(amount)
"""
	DummyScript.reload()
	_run()

func _run() -> void:
	await process_frame

	# ---- (1) leash + portal ----
	var room := _make_room(DungeonGenerator.RoomType.EXIT, 4, 60.0)
	for e in _enemies(room):
		if e.leash_rect.size == Vector2.ZERO:
			_fail("exit-room enemy has no leash")
		e.position = Vector2(5000, -5000)
		e._apply_leash()
		var half := Vector2(room.room_width, room.room_height) / 2.0
		var slack: float = e.leash_chase_range + 150.0
		if absf(e.position.x) > half.x + slack or absf(e.position.y) > half.y + slack:
			_fail("leashed enemy escaped the room: %s" % str(e.position))
	var combat := _make_room(DungeonGenerator.RoomType.COMBAT, 2, 60.0)
	for e in _enemies(combat):
		if e.leash_rect.size != Vector2.ZERO:
			_fail("non-exit room enemies should not be leashed")
	if room.is_portal_open():
		_fail("portal open while enemies are alive")
	room.enemies_alive = 0
	room.room_data.is_cleared = true
	if room.is_portal_open():
		_fail("portal opened although living enemies remain (counter drift)")
	room.kill_all_enemies()
	if not room.is_portal_open():
		_fail("portal should open once every enemy is dead")
	print("[FORGE TEST] leash + portal robustness checked")

	# ---- (2) apex behaviour ----
	var ctx := _make_apex(300.0)
	var apex: Enemy = ctx.apex
	var dummy: Node2D = ctx.dummy
	if not apex.is_apex or apex.archetype != Enemy.Archetype.HEAVY_BRUTE:
		_fail("exit-room champion should be an apex brute")

	apex.current_health = apex.max_health * 0.9
	apex._apex_update_phase()
	var p1 := apex.apex_phase
	apex.current_health = apex.max_health * 0.6
	apex._apex_update_phase()
	var p2 := apex.apex_phase
	apex.current_health = apex.max_health * 0.3
	apex._apex_update_phase()
	if p1 != 1 or p2 != 2 or apex.apex_phase != 3:
		_fail("apex phases wrong: %d %d %d (want 1 2 3)" % [p1, p2, apex.apex_phase])
	apex.current_health = apex.max_health
	apex.apex_phase = 1

	var lo := 99.0
	var hi := 0.0
	for i in range(60):
		apex._apex_begin_windup()
		lo = minf(lo, apex.apex_windup)
		hi = maxf(hi, apex.apex_windup)
	if hi - lo < 0.15 or hi > Enemy.APEX_WINDUP_MAX[0] + 1e-4 or lo < Enemy.APEX_WINDUP_MIN[0] - 1e-4:
		_fail("phase-1 telegraphs not varied/in range: %.2f..%.2f" % [lo, hi])
	apex.apex_phase = 3
	for i in range(60):
		apex._apex_begin_windup()
		if apex.apex_windup > Enemy.APEX_WINDUP_MAX[2] + 1e-4:
			_fail("phase-3 telegraph too long: %.2f" % apex.apex_windup)
			break
	apex.apex_phase = 1
	apex.current_state = Enemy.State.CHASE

	apex.apex_dash_cd = 0.0
	apex.attack_cooldown_timer = 0.0
	_drive(apex, dummy, 0.1)
	if apex.current_state != Enemy.State.CHARGING:
		_fail("apex did not telegraph a dash at range (state %d)" % apex.current_state)
	var seen := {"lunge": false} # lambdas capture locals by value, so use a dictionary
	_drive(apex, dummy, 1.0, func():
		if apex.current_state == Enemy.State.LUNGE:
			seen.lunge = true
		return seen.lunge)
	if not seen.lunge:
		_fail("apex dash never started")
	_drive(apex, dummy, 1.0, func(): return apex.current_state == Enemy.State.WIND_UP)
	if apex.current_state != Enemy.State.WIND_UP:
		_fail("apex dash should end in a slam wind-up (state %d)" % apex.current_state)

	dummy.hits.clear()
	apex.current_state = Enemy.State.CHASE
	apex.apex_dash_cd = 99.0
	apex.attack_cooldown_timer = 0.0
	apex.apex_phase = 3
	dummy.global_position = apex.global_position + Vector2(60, 0)
	apex.apex_combo_left = 2
	apex._apex_begin_windup()
	apex.apex_radius = Enemy.SLAM_RADIUS
	var slams := 0
	var prev_state: int = apex.current_state
	var t := 0.0
	while t < 4.0 and slams < 3:
		_drive(apex, dummy, 1.0 / 60.0)
		t += 1.0 / 60.0
		if prev_state == Enemy.State.WIND_UP and apex.current_state == Enemy.State.ATTACK:
			slams += 1
		prev_state = apex.current_state
	if slams < 3:
		_fail("combo chained only %d slams (want 3)" % slams)
	if dummy.hits.size() < 3:
		_fail("combo should hit a player who stays in range 3 times (got %d)" % dummy.hits.size())

	dummy.hits.clear()
	dummy.global_position = apex.global_position + Vector2(Enemy.SLAM_RADIUS + 30.0, 0)
	apex._do_slam(Enemy.SLAM_RADIUS)
	var normal_hits: int = dummy.hits.size()
	apex._do_slam(Enemy.APEX_WIDE_RADIUS)
	if normal_hits != 0 or dummy.hits.size() != 1:
		_fail("wide slam should hit outside the normal radius (normal=%d wide=%d)" % [normal_hits, dummy.hits.size()])
	print("[FORGE TEST] apex phases / varied telegraph / dash / combo / wide slam checked")

	if failures.is_empty():
		print("[FORGE TEST] test_apex_and_leash: PASS")
		quit(0)
	else:
		quit(1)
