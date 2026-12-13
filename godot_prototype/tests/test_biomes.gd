# tests/test_biomes.gd
# Headless checks for Biome mapping, hysteresis, Final Boss override, and tile texture loading.
# Run:  godot --headless --path godot_prototype --script res://tests/test_biomes.gd
extends SceneTree

var failures: Array[String] = []
var checks := 0

func _ok(label: String, cond: bool) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("[FORGE TEST] FAIL: " + label)

func _init() -> void:
	_ok("calm floor 1 -> crypt", Biome.for_menace(Biome.menace(1, 0.05)) == Biome.CRYPT)
	var m_brutal := Biome.menace(1, 1.0)
	_ok("brutal floor 1 -> frozen or forge", Biome.for_menace(m_brutal) == Biome.FROZEN or Biome.for_menace(m_brutal) == Biome.FORGE)
	_ok("brutal deep floor -> forge", Biome.for_menace(Biome.menace(14, 1.0)) == Biome.FORGE)
	_ok("calm deep floor not crypt", Biome.for_menace(Biome.menace(14, 0.05)) != Biome.CRYPT)
	_ok("deeper is never calmer", Biome.menace(10, 0.5) > Biome.menace(2, 0.5))
	_ok("harder is never calmer", Biome.menace(5, 0.8) > Biome.menace(5, 0.3))

	var order: Array = Biome.MENACE_ORDER
	var last := -1
	for k in 11:
		var idx := order.find(Biome.for_menace(k / 10.0))
		_ok("bands rise with menace (%d)" % k, idx >= last)
		last = idx

	_ok("hysteresis keeps biome near edge", Biome.for_menace(0.42, Biome.RUINS) == Biome.RUINS)
	_ok("hysteresis lets go far past edge", Biome.for_menace(0.55, Biome.RUINS) == Biome.MIRE)

	Biome.reset()
	Biome.set_floor(4, 0.2, true)
	_ok("final boss is forge", Biome.current_id == Biome.FORGE)

	Biome.reset()
	Biome.set_floor(1, 0.02)
	_ok("first floor is new biome", Biome.is_new_biome())
	Biome.set_floor(2, 0.02)
	_ok("same calm biome is not new", not Biome.is_new_biome())
	Biome.set_floor(2, 0.9, false, true)
	_ok("rebuild follows new difficulty", Biome.current_id != Biome.CRYPT)
	_ok("rebuild keeps reference floor", Biome.previous_id == Biome.CRYPT)

	for id in order:
		Biome.current_id = id
		for key in ["floors", "variants", "walls", "props"]:
			var expected_count := (Biome.current()[key] as Array).size()
			_ok("%s %s all load" % [id, key], Biome.textures(key).size() == expected_count)
		var amb := Biome.ambient(3)
		_ok("%s ambient valid" % id, amb.a == 1.0 and amb.r >= 0.0 and amb.g >= 0.0 and amb.b >= 0.0)

	Biome.reset()
	if failures.is_empty():
		print("[FORGE TEST] test_biomes: ALL %d CHECKS PASSED" % checks)
		quit(0)
	else:
		printerr("[FORGE TEST] test_biomes: %d/%d FAILED" % [failures.size(), checks])
		quit(1)
