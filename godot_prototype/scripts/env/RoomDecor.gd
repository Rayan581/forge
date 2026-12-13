## Cosmetic dressing for one Room: wall fixtures (torches, banners, shackles), floor props (crates,
## barrels, bones, cobwebs, candles), procedural floor/wall detail, wall-edge shadow bands, lights and
## small ambient effects (drips, dust, glowing fungus). Seeded by room_data.visual_seed, so a room
## always looks the same. Nothing here affects gameplay except the small colliders on crates/barrels,
## which only ever sit in the outer floor ring against a wall, away from door gaps.
##
## Two nodes are created per room:
##   DecorFloor (RoomDecor.FloorLayer) - placed before EntitiesContainer: decals, shade, floor props
##   Decor      (RoomDecor)            - after it: wall fixtures, lights, particles, light flicker
class_name RoomDecor
extends Node2D

const TILE := 32.0
const T := 32.0 # wall thickness (DungeonGenerator.WALL_THICK)
const MAX_LIGHTS := 9 # per room, keeps every canvas item well under the 2D per-item light limit

var room: Node2D
var w: float
var h: float
var hd: float
var rtype: int = 1
var floor_layer: FloorLayer
var rng := RandomNumberGenerator.new()
## [light, base_energy, phase, speed, amplitude]
var _flicker: Array = []
var _light_count: int = 0
var _t: float = 0.0
var _taken: Dictionary = {} # Vector2i cells used by floor props

## Builds (or rebuilds) the decor for `p_room`. Removes any previous decor nodes first.
static func build_for(p_room: Node2D) -> RoomDecor:
	for n in ["Decor", "DecorFloor"]:
		var old := p_room.get_node_or_null(n)
		if old:
			p_room.remove_child(old)
			old.queue_free()
	var d := RoomDecor.new()
	d.name = "Decor"
	d.room = p_room
	p_room.add_child(d)
	d._build()
	return d

func _door(side: String) -> bool:
	return bool(room.room_data.doors.get(side, false))

## True when `along` (coordinate along that wall, centred) is within a door gap + margin.
func _near_door(side: String, along: float, margin: float) -> bool:
	return _door(side) and absf(along) < hd + margin

func _build() -> void:
	var data = room.room_data
	w = room.room_width
	h = room.room_height
	hd = room.door_width / 2.0
	rtype = int(data.room_type)
	rng.seed = int(data.visual_seed) + 17
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 0

	floor_layer = FloorLayer.new()
	floor_layer.name = "DecorFloor"
	floor_layer.decor = self
	floor_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	room.add_child(floor_layer)
	var ec = room.get_node_or_null("EntitiesContainer")
	if ec:
		room.move_child(floor_layer, ec.get_index())

	_build_room_fill_light()
	_build_north_wall()
	_build_side_walls()
	_build_floor_props()
	_build_ambient_fx()
	floor_layer.prepare(int(data.visual_seed) + 101)

# --- Lights -----------------------------------------------------------------------------------------

func _add_light(pos: Vector2, color: Color, energy: float, radius: float, banded: bool, flicker: float, parent: Node = null) -> PointLight2D:
	if _light_count >= MAX_LIGHTS:
		return null
	_light_count += 1
	var l := EnvArt.make_light(color, energy, radius, banded)
	l.position = pos
	(parent if parent != null else self).add_child(l)
	if flicker > 0.0:
		_flicker.append([l, energy, rng.randf() * TAU, rng.randf_range(7.0, 11.0), flicker])
	return l

## Subtle room-type tint: one big soft light at the centre. Corners fall outside it, which gives
## the vignette (darker corners) on top of the global ambient darkness.
func _build_room_fill_light() -> void:
	var tint: Color = EnvArt.ROOM_TINTS[clampi(rtype, 0, EnvArt.ROOM_TINTS.size() - 1)]
	tint = tint.lerp(Biome.current()["fill"], 0.5) # the biome's own light colours the whole room
	var radius := maxf(w, h) * 0.62
	_add_light(Vector2.ZERO, tint, 0.42 * Biome.light_boost(), radius, false, 0.0)

# --- Walls --------------------------------------------------------------------------------------------

func _tile_slots_x() -> Array:
	var xs: Array = []
	var nx := int(round(w / TILE))
	for i in range(nx):
		xs.append(-w / 2.0 + TILE * (i + 0.5))
	return xs

func _build_north_wall() -> void:
	var wall_y := -h / 2.0 - T / 2.0
	var used: Array = []
	# Torches: evenly spread with a little jitter, never next to the north door.
	var n := clampi(int(w / 256.0), 2, 4)
	var span := w / float(n)
	for k in range(n):
		var x: float = round((-w / 2.0 + span * (k + 0.5) + rng.randf_range(-24.0, 24.0)) / TILE) * TILE
		x = clampf(x, -w / 2.0 + TILE * 1.5, w / 2.0 - TILE * 1.5)
		if _near_door("N", x, TILE * 1.5):
			continue
		var sp := _anim(EnvArt.torch_frames(), "burn", Vector2(x, wall_y - 2.0))
		sp.frame = rng.randi() % 4
		sp.speed_scale = rng.randf_range(0.85, 1.15)
		_add_light(Vector2(x, -h / 2.0 + 14.0), Biome.torch_color(), 0.95 * Biome.light_boost(), 200.0, true, 0.16)
		used.append(x)
	# Banners / shackles / sconces in free wall slots between the torches.
	var fixtures: Array
	match rtype:
		0, 3, 4: fixtures = ["banner", "banner", "shield", "shackle"] # START, TREASURE, EXIT
		2: fixtures = ["shackle", "shackle_long", "sconce"] # HAZARD
		_: fixtures = ["shackle", "banner", "shackle_long", "sconce"]
	if not Biome.current()["banners"]: # banners are the Crypt's heraldry; other biomes get sconces
		fixtures = fixtures.map(func(f): return "sconce" if f == "banner" else f)
	var want := clampi(int(w / 300.0), 1, 3)
	var slots := _tile_slots_x()
	var tries := 0
	while want > 0 and tries < 40:
		tries += 1
		var x: float = slots[rng.randi() % slots.size()]
		if absf(x) > w / 2.0 - TILE * 1.2 or _near_door("N", x, TILE * 1.5):
			continue
		var clash := false
		for u in used:
			if absf(u - x) < TILE * 1.9:
				clash = true
		if clash:
			continue
		used.append(x)
		want -= 1
		var kind: String = fixtures[rng.randi() % fixtures.size()]
		var pos := Vector2(x, wall_y)
		match kind:
			"banner":
				var b := _anim(EnvArt.banner_frames(), "wave", pos)
				b.frame = rng.randi() % 4
				b.speed_scale = rng.randf_range(0.7, 1.0)
			"shield": _sprite(EnvArt.tile(EnvArt.T_SHIELD), pos, self)
			"shackle": _sprite(EnvArt.tile(EnvArt.T_SHACKLE), pos, self)
			"shackle_long": _sprite(EnvArt.tile(EnvArt.T_SHACKLE_LONG), pos, self)
			"sconce":
				_sprite(EnvArt.tile(EnvArt.T_SCONCE), pos + Vector2(0, 4), self)
				_add_light(Vector2(x, -h / 2.0 + 6.0), Biome.candle_color(), 0.6 * Biome.light_boost(), 90.0, true, 0.1)

## Side-mounted torches on the west/east walls of taller rooms (flame faces into the room).
func _build_side_walls() -> void:
	if h < 470.0:
		return
	for side in ["W", "E"]:
		if rng.randf() < 0.25:
			continue
		var y: float = round((h / 4.0 * (1.0 if rng.randf() < 0.5 else -1.0)) / TILE) * TILE
		y = clampf(y, -h / 2.0 + TILE * 2.0, h / 2.0 - TILE * 2.0)
		if _near_door(side, y, TILE * 1.5):
			continue
		var sx := -1.0 if side == "W" else 1.0
		# The art hugs the left edge of its cell: on the west wall it sits against the wall's inner
		# face as drawn, on the east wall it is mirrored.
		var sp := _anim(EnvArt.side_torch_frames(), "burn", Vector2(sx * (w / 2.0 - 12.0), y))
		sp.flip_h = side == "E"
		sp.frame = rng.randi() % 4
		# Keep floor props out of the torch's cell (and the ones above/below it).
		var ci := 0 if side == "W" else int(round(w / TILE)) - 1
		var cj := int(floor((y + h / 2.0) / TILE))
		for dj in range(-1, 2):
			_taken[Vector2i(ci, cj + dj)] = true
		_add_light(Vector2(sx * (w / 2.0 - 14.0), y - 6.0), Biome.torch_color(), 0.8 * Biome.light_boost(), 160.0, true, 0.16)

# --- Floor props ----------------------------------------------------------------------------------------

## Interior cell (i,j) -> centre position.
func _cell_pos(c: Vector2i) -> Vector2:
	return Vector2(-w / 2.0 + TILE * (c.x + 0.5), -h / 2.0 + TILE * (c.y + 0.5))

## Outer-ring cells that are safe for props: not in front of a door gap (with margin), not taken.
func _ring_cells() -> Array:
	var nx := int(round(w / TILE))
	var ny := int(round(h / TILE))
	var out: Array = []
	for j in range(ny):
		for i in range(nx):
			if i != 0 and j != 0 and i != nx - 1 and j != ny - 1:
				continue
			var p := _cell_pos(Vector2i(i, j))
			var m := TILE * 1.6
			if j == 0 and _near_door("N", p.x, m): continue
			if j == ny - 1 and _near_door("S", p.x, m): continue
			if i == 0 and _near_door("W", p.y, m): continue
			if i == nx - 1 and _near_door("E", p.y, m): continue
			out.append(Vector2i(i, j))
	return out

func _is_corner(c: Vector2i) -> bool:
	var nx := int(round(w / TILE))
	var ny := int(round(h / TILE))
	return (c.x == 0 or c.x == nx - 1) and (c.y == 0 or c.y == ny - 1)

func _build_floor_props() -> void:
	var nx := int(round(w / TILE))
	var ny := int(round(h / TILE))
	# Cobwebs in some corners (flat, drawn under everything).
	var corners := [[Vector2i(0, 0), false, false], [Vector2i(nx - 1, 0), true, false],
		[Vector2i(0, ny - 1), false, true], [Vector2i(nx - 1, ny - 1), true, true]]
	var web_chance := 0.75 if rtype == 2 else 0.45
	for cdef in corners:
		if rng.randf() < web_chance:
			var s := _sprite(EnvArt.tile(EnvArt.T_COBWEB_CORNER), _cell_pos(cdef[0]), floor_layer)
			s.flip_h = cdef[1]
			s.flip_v = cdef[2]

	var cells := _ring_cells()
	# Shuffle deterministically.
	for k in range(cells.size() - 1, 0, -1):
		var r := rng.randi() % (k + 1)
		var tmp = cells[k]
		cells[k] = cells[r]
		cells[r] = tmp
	# Weighted prop tables per room type: [kind, weight]
	var table: Array
	match rtype:
		0: table = [["candle", 3], ["crate", 2], ["barrel", 2], ["box", 1]] # START
		2: table = [["bones", 4], ["skull", 3], ["rubble", 3], ["barrel", 1]] # HAZARD
		3: table = [["crate", 4], ["box", 3], ["barrel", 3], ["candle", 2]] # TREASURE
		4: table = [["candle", 3], ["skull", 2], ["bones", 2], ["rubble", 1]] # EXIT
		_: table = [["crate", 3], ["barrel", 3], ["bones", 2], ["rubble", 2], ["skull", 1], ["box", 1]]
	var count := clampi(int(w * h / 70000.0), 3, 9)
	var candles := 0
	var biome_props: Array = Biome.textures("props")
	var biome_chance: float = float(Biome.current()["prop_chance"])
	for c in cells:
		if count <= 0:
			break
		if _taken.has(c):
			continue
		# Some slots get the biome's own prop (mangroves, statues, broken columns) instead.
		if not biome_props.is_empty() and rng.randf() < biome_chance:
			_taken[c] = true
			_solid(biome_props[rng.randi() % biome_props.size()], _cell_pos(c) + Vector2(0, -6), Vector2(24, 18), 1.0)
			count -= 1
			continue
		var kind := _weighted(table)
		if kind == "candle":
			if candles >= 2:
				kind = "barrel"
			else:
				candles += 1
		_place_prop(kind, c)
		count -= 1

	# Flat clutter (bones, rubble) scattered a bit further in; never near the centre (spawn/portal).
	var clutter := clampi(int(w * h / 120000.0), 2, 6)
	var tries := 0
	while clutter > 0 and tries < 60:
		tries += 1
		var c := Vector2i(rng.randi_range(1, nx - 2), rng.randi_range(1, ny - 2))
		var p := _cell_pos(c)
		if p.length() < 140.0 or _taken.has(c):
			continue
		_taken[c] = true
		clutter -= 1
		var tc: Vector2i = [EnvArt.T_BONES, EnvArt.T_RUBBLE_SMALL, EnvArt.T_RUBBLE_BIG, EnvArt.T_BONES][rng.randi() % 4]
		var s := _sprite(EnvArt.tile(tc), p + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)).round(), floor_layer)
		s.flip_h = rng.randf() < 0.5
		s.modulate = Color(1, 1, 1, 0.85)

func _weighted(table: Array) -> String:
	var total := 0
	for e in table:
		total += int(e[1])
	var r := rng.randi() % total
	for e in table:
		r -= int(e[1])
		if r < 0:
			return e[0]
	return table[0][0]

func _place_prop(kind: String, c: Vector2i) -> void:
	_taken[c] = true
	var p := _cell_pos(c)
	match kind:
		"crate":
			var tc: Vector2i = [EnvArt.T_CRATE_BROWN, EnvArt.T_CRATE_METAL][rng.randi() % 2]
			_solid(EnvArt.tile(tc), p, Vector2(26, 22))
			# Corner crates get a small box stacked beside them when there is room.
			if _is_corner(c) and rng.randf() < 0.6:
				var nb := c + (Vector2i(1, 0) if c.x == 0 else Vector2i(-1, 0))
				if not _taken.has(nb):
					_taken[nb] = true
					_solid(EnvArt.tile(EnvArt.T_BOX_SMALL), _cell_pos(nb) + Vector2(0, 2), Vector2(22, 16))
		"box":
			_solid(EnvArt.tile(EnvArt.T_BOX_METAL), p, Vector2(24, 20))
		"barrel":
			_solid(EnvArt.barrel(), p, Vector2(20, 18))
		"bones":
			var s := _sprite(EnvArt.tile(EnvArt.T_BONES), p, floor_layer)
			s.flip_h = rng.randf() < 0.5
		"skull":
			var s2 := _sprite(EnvArt.tile(EnvArt.T_SKULL), p, floor_layer)
			s2.flip_h = rng.randf() < 0.5
		"rubble":
			_sprite(EnvArt.tile(EnvArt.T_RUBBLE_BIG if rng.randf() < 0.5 else EnvArt.T_RUBBLE_SMALL), p, floor_layer)
		"candle":
			var cs := _anim(EnvArt.candle_frames(), "burn", p + Vector2(0, -4), floor_layer)
			cs.frame = rng.randi() % 4
			_add_light(p + Vector2(0, -10), Biome.candle_color(), 0.7 * Biome.light_boost(), 110.0, true, 0.12)

## Sprite + a small StaticBody2D (wall layer) so the player does not walk through it. Only used in
## the outer ring, against a wall and away from doors, so it can never block a route.
## `px_scale` 2 for 16 px tileset art, 1 for the biomes' 32 px tiles.
func _solid(tex: Texture2D, pos: Vector2, col_size: Vector2, px_scale: float = 2.0) -> void:
	var s := _sprite(tex, pos, floor_layer)
	s.scale = Vector2(px_scale, px_scale)
	# Ground contact shadow
	floor_layer.shadows.append(pos + Vector2(0, 12))
	var body := StaticBody2D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	body.position = pos + Vector2(0, 4)
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = col_size
	cs.shape = rect
	body.add_child(cs)
	floor_layer.add_child(body)
	s.set_meta("body", body)

func _sprite(tex: Texture2D, pos: Vector2, parent: Node) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.scale = Vector2(2, 2)
	s.position = pos
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(s)
	return s

func _anim(frames: SpriteFrames, anim: String, pos: Vector2, parent: Node = null) -> AnimatedSprite2D:
	var sp := AnimatedSprite2D.new()
	sp.sprite_frames = frames
	sp.animation = anim
	sp.scale = Vector2(2, 2)
	sp.position = pos
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	(parent if parent != null else self).add_child(sp)
	sp.play(anim)
	return sp

# --- Ambient effects ------------------------------------------------------------------------------------

func _build_ambient_fx() -> void:
	# Water drips from the north wall (with a puddle drawn below by FloorLayer).
	var drip_range: Array = Biome.current()["drips"]
	var drips := rng.randi_range(int(drip_range[0]), int(drip_range[1]))
	for k in range(drips):
		var x := rng.randf_range(-w / 2.0 + 48.0, w / 2.0 - 48.0)
		if _near_door("N", x, 24.0):
			continue
		x = round(x / 2.0) * 2.0
		var d := CPUParticles2D.new()
		d.amount = 1
		d.lifetime = 1.6 + rng.randf() * 0.8
		d.gravity = Vector2(0, 46)
		d.initial_velocity_min = 0.0
		d.initial_velocity_max = 0.0
		d.scale_amount_min = 2.0
		d.scale_amount_max = 2.0
		d.color = Color(0.6, 0.75, 1.0, 0.8)
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
		ramp.offsets = PackedFloat32Array([0.0, 0.8, 1.0])
		d.color_ramp = ramp
		d.position = Vector2(x, -h / 2.0 + 1.0)
		d.preprocess = rng.randf() * 2.0
		add_child(d)
		floor_layer.puddles.append(Vector2(x, -h / 2.0 + 46.0 + rng.randf_range(0, 10)))

	add_child(_biome_particles(String(Biome.current()["particles"])))

	# Glowing fungus in hazard rooms (faint green light, pulsing).
	if rtype == 2:
		for k in range(2):
			var cells := _ring_cells()
			if cells.is_empty():
				break
			var c: Vector2i = cells[rng.randi() % cells.size()]
			if _taken.has(c):
				continue
			_taken[c] = true
			var p := _cell_pos(c)
			floor_layer.fungus.append(p)
			var l := _add_light(p, Color(0.45, 1.0, 0.5), 0.55, 70.0, true, 0.0)
			if l:
				_flicker.append([l, 0.55, rng.randf() * TAU, 1.6, 0.25])
			var sp := EnvArt.sparkles(Color(0.6, 1.0, 0.55), 4, 2.2, 10.0)
			sp.position = p
			add_child(sp)

## The room's ambient particle layer (pixel squares, CPUParticles2D so it also runs headless):
##   dust   - Crypt: slow motes catching the torchlight
##   spores - Mire: green specks rising from the water
##   pollen - Ruins: yellow-green seeds drifting sideways
##   snow   - Frozen Vault: flakes falling and swaying
##   embers - Ember Forge: sparks rising fast and fading orange to red
## Amount scales with the floor's intensity (Biome.particle_scale()).
func _biome_particles(kind: String) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	var base := clampi(int(w * h / 30000.0), 8, 22)
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(w / 2.0 - 40.0, h / 2.0 - 40.0)
	p.spread = 180.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 2.0
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	match kind:
		"spores":
			base = int(base * 1.2)
			p.lifetime = 6.0
			p.gravity = Vector2(0.0, -4.0)
			p.direction = Vector2(0, -1)
			p.spread = 40.0
			p.initial_velocity_min = 2.0
			p.initial_velocity_max = 6.0
			p.color = Color(0.6, 1.0, 0.55, 0.45)
		"pollen":
			p.lifetime = 8.0
			p.gravity = Vector2(4.0, 1.0)
			p.direction = Vector2(1, 0.2)
			p.spread = 60.0
			p.initial_velocity_min = 3.0
			p.initial_velocity_max = 8.0
			p.color = Color(0.95, 0.95, 0.5, 0.5)
		"snow":
			base = int(base * 1.6)
			p.lifetime = 7.0
			p.emission_rect_extents = Vector2(w / 2.0 - 20.0, h / 2.0 - 20.0)
			p.gravity = Vector2(3.0, 10.0)
			p.direction = Vector2(0.2, 1)
			p.spread = 30.0
			p.initial_velocity_min = 4.0
			p.initial_velocity_max = 10.0
			p.scale_amount_max = 3.0
			p.color = Color(0.92, 0.97, 1.0, 0.7)
		"embers":
			base = int(base * 1.5)
			p.lifetime = 3.5
			p.gravity = Vector2(0.0, -18.0)
			p.direction = Vector2(0, -1)
			p.spread = 35.0
			p.initial_velocity_min = 8.0
			p.initial_velocity_max = 22.0
			p.color = Color(1, 1, 1, 0.9)
			ramp.colors = PackedColorArray([Color(1.0, 0.85, 0.4, 0.0), Color(1.0, 0.6, 0.2, 1.0), Color(0.8, 0.15, 0.05, 0.0)])
		_: # dust
			p.lifetime = 7.0
			p.gravity = Vector2(2.0, -3.0)
			p.direction = Vector2(1, -0.3)
			p.initial_velocity_min = 1.0
			p.initial_velocity_max = 5.0
			p.color = Color(1.0, 0.92, 0.75, 0.35)
	p.amount = maxi(4, int(round(base * Biome.particle_scale())))
	p.preprocess = p.lifetime
	p.color_ramp = ramp
	p.z_index = 4
	return p

func _process(delta: float) -> void:
	_t += delta
	for f in _flicker:
		var l: PointLight2D = f[0]
		var ph: float = f[2]
		var sp: float = f[3]
		var amp: float = f[4]
		var n := sin(_t * sp + ph) * 0.6 + sin(_t * sp * 2.3 + ph * 1.7) * 0.4
		l.energy = f[1] * (1.0 + n * amp)

# --- Floor layer --------------------------------------------------------------------------------------

## Drawn right after the room's tiles and before its entities: procedural floor/wall detail
## (cracks, moss, stains, puddles, fungus), soft contact shadows under props and stepped shadow
## bands along the walls (darker corners). Floor tiles themselves are never recoloured.
class FloorLayer extends Node2D:
	var decor: RoomDecor
	var shadows: Array = []
	var puddles: Array = []
	var fungus: Array = []
	var _cracks: Array = [] # Array of PackedVector2Array
	var _moss: Array = [] # PackedVector2Array of 2 px moss pixels per patch
	var _stains: Array = [] # [pos, radius]
	var _wall_cracks: Array = []
	var _tile_shade: Array = [] # [Rect2, Color] per-tile value jitter (breaks the flat purple field)
	var _patches: Array = [] # [centre, radius, Color] dithered grime / worn-stone patches

	func prepare(seed_v: int) -> void:
		var r := RandomNumberGenerator.new()
		r.seed = seed_v
		var w := decor.w
		var h := decor.h
		# Cracks: short jagged 2 px lines.
		for k in range(r.randi_range(3, 6)):
			var p := Vector2(r.randf_range(-w / 2 + 40, w / 2 - 40), r.randf_range(-h / 2 + 40, h / 2 - 40)).snapped(Vector2(2, 2))
			var line := PackedVector2Array([p])
			var dir := Vector2.from_angle(r.randf() * TAU)
			for s in range(r.randi_range(3, 6)):
				dir = dir.rotated(r.randf_range(-0.9, 0.9))
				p = (p + dir * r.randf_range(4.0, 9.0)).snapped(Vector2(2, 2))
				line.append(p)
			_cracks.append(line)
		# Moss hugging the walls (top and side bands), a few stains in the open floor.
		var moss_n := int(round(r.randi_range(2, 5) * float(Biome.current()["moss"])))
		for k in range(moss_n):
			var side := r.randi() % 3
			var p2: Vector2
			match side:
				0: p2 = Vector2(r.randf_range(-w / 2 + 20, w / 2 - 20), -h / 2 + r.randf_range(2, 16))
				1: p2 = Vector2(-w / 2 + r.randf_range(2, 16), r.randf_range(-h / 2 + 20, h / 2 - 20))
				_: p2 = Vector2(w / 2 - r.randf_range(2, 16), r.randf_range(-h / 2 + 20, h / 2 - 20))
			if decor._near_door(["N", "W", "E"][side], p2.x if side == 0 else p2.y, 20.0):
				continue
			var pix := PackedVector2Array()
			for q in range(r.randi_range(8, 18)):
				var o := Vector2(r.randfn(0.0, 5.0), r.randfn(0.0, 3.0)).snapped(Vector2(2, 2))
				pix.append(p2.snapped(Vector2(2, 2)) + o)
			_moss.append(pix)
		for k in range(r.randi_range(1, 3)):
			var p3 := Vector2(r.randf_range(-w / 2 + 60, w / 2 - 60), r.randf_range(-h / 2 + 60, h / 2 - 60))
			if p3.length() > 120.0:
				_stains.append([p3.snapped(Vector2(2, 2)), r.randf_range(10.0, 18.0)])
		# Per-tile value jitter: a few slabs a shade darker (grime) or lighter (worn), never a hue
		# change, so the tileset palette stays intact but the floor stops reading as one flat field.
		var tl := 32.0
		var nx := int(round(w / tl))
		var ny := int(round(h / tl))
		# (Crypt only: the biomes' 32 px tiles carry their own variation, and the extra shade made
		# them read as a checkerboard.)
		for j in range(1, ny - 1 if not Biome.uses_own_tiles() else 1):
			for i in range(1, nx - 1):
				var roll := r.randf()
				var rect := Rect2(-w / 2 + i * tl, -h / 2 + j * tl, tl, tl)
				if roll < 0.16:
					_tile_shade.append([rect, Color(0.04, 0.01, 0.06, r.randf_range(0.035, 0.065))])
				elif roll < 0.22:
					_tile_shade.append([rect, Color(0.95, 0.85, 0.78, r.randf_range(0.015, 0.03))])
		# Large dithered patches: dark grime pools and a lighter worn path, 2-unit checkerboard so
		# they stay pixel-crisp and let the tile detail show through.
		for k in range(r.randi_range(3, 5)):
			var pc := Vector2(r.randf_range(-w / 2 + 60, w / 2 - 60), r.randf_range(-h / 2 + 60, h / 2 - 60)).snapped(Vector2(2, 2))
			var light := k == 0
			_patches.append([pc, r.randf_range(44.0, 78.0) if not light else r.randf_range(60.0, 90.0),
				Color(0.9, 0.8, 0.72, 0.03) if light else Color(0.03, 0.0, 0.05, 0.06)])
		for k in range(r.randi_range(1, 3)):
			_wall_cracks.append(Vector2(r.randf_range(-w / 2 + 16, w / 2 - 16), -h / 2 - r.randf_range(8, 24)).snapped(Vector2(2, 2)))
		queue_redraw()

	func _px(p: Vector2, c: Color) -> void:
		draw_rect(Rect2(p, Vector2(2, 2)), c)

	func _draw() -> void:
		if decor == null:
			return
		var w := decor.w
		var h := decor.h
		var hd := decor.hd
		# Floor value variation (under every other decal)
		for ts in _tile_shade:
			draw_rect(ts[0], ts[1])
		for pt in _patches:
			_dither_blob(pt[0], pt[1], pt[2])
		# Stains (dark, dithered blotches)
		for s in _stains:
			var c: Vector2 = s[0]
			var rad: float = s[1]
			var y := -rad
			while y <= rad:
				var x := -rad
				while x <= rad:
					var d := Vector2(x, y).length() / rad
					if d < 1.0 and (int(x + y) / 2) % 2 == 0 or d < 0.55:
						_px(c + Vector2(x, y), Color(0.05, 0.02, 0.06, 0.18))
					x += 2.0
				y += 2.0
		# Puddles under drips
		for p in puddles:
			for k in range(-4, 5):
				var hw := 7 - absi(k)
				for q in range(-hw, hw + 1):
					_px(p + Vector2(q * 2, k), Color(0.35, 0.5, 0.75, 0.28))
			_px(p + Vector2(-4, -2), Color(0.8, 0.9, 1.0, 0.5))
		# Cracks
		for line in _cracks:
			for i in range(line.size() - 1):
				var a: Vector2 = line[i]
				var b: Vector2 = line[i + 1]
				var steps := int(a.distance_to(b) / 2.0) + 1
				for s in range(steps):
					_px(a.lerp(b, float(s) / steps).snapped(Vector2(2, 2)), Color(0.07, 0.04, 0.08, 0.55))
		for p in _wall_cracks:
			for s in range(4):
				_px(p + Vector2((s % 2) * 2, s * 2), Color(0.08, 0.04, 0.07, 0.6))
		# Moss
		for pix in _moss:
			for k in range(pix.size()):
				var col := Color(0.26, 0.4, 0.2, 0.6) if k % 3 else Color(0.42, 0.58, 0.3, 0.7)
				_px(pix[k], col)
		# Glowing fungus caps
		for f in fungus:
			for o in [Vector2(-4, 2), Vector2(2, 0), Vector2(6, 4), Vector2(-2, -4)]:
				_px(f + o, Color(0.5, 1.0, 0.55, 0.95))
				_px(f + o + Vector2(0, 2), Color(0.2, 0.45, 0.25, 0.9))
		# Contact shadows under solid props (stepped, same style as the characters' shadows)
		for s in shadows:
			PixelDraw.shadow(self, s, 15.0, 0.5)
		# Stepped shadow bands along the walls (skipped in door gaps). Corners overlap -> darker.
		var bands := [[0.0, 6.0, 0.30], [6.0, 14.0, 0.18], [14.0, 26.0, 0.09], [26.0, 44.0, 0.04]]
		for b in bands:
			var a0: float = b[0]
			var a1: float = b[1]
			var col := Color(0.02, 0.0, 0.04, b[2])
			_band_h(-h / 2 + a0, a1 - a0, w, "N", hd, col)
			_band_h(h / 2 - a1, a1 - a0, w, "S", hd, col)
			_band_v(-w / 2 + a0, a1 - a0, h, "W", hd, col)
			_band_v(w / 2 - a1, a1 - a0, h, "E", hd, col)

	## Checkerboard-dithered blob whose density falls off toward the edge (2-unit pixels).
	func _dither_blob(c: Vector2, rad: float, col: Color) -> void:
		var n := int(rad / 2.0)
		for yi in range(-n, n):
			for xi in range(-n, n):
				var d := Vector2(xi, yi).length() * 2.0 / rad
				if d >= 1.0:
					continue
				# core: full checker; rim: sparser (every 4th pixel) -> soft pixel falloff
				if d < 0.6:
					if (xi + yi) & 1:
						continue
				elif (xi & 1) or (yi & 1):
					continue
				_px(c + Vector2(xi * 2, yi * 2), col)

	func _band_h(y: float, th: float, w: float, side: String, hd: float, col: Color) -> void:
		if decor._door(side):
			draw_rect(Rect2(-w / 2, y, w / 2 - hd, th), col)
			draw_rect(Rect2(hd, y, w / 2 - hd, th), col)
		else:
			draw_rect(Rect2(-w / 2, y, w, th), col)

	func _band_v(x: float, th: float, h: float, side: String, hd: float, col: Color) -> void:
		if decor._door(side):
			draw_rect(Rect2(x, -h / 2, th, h / 2 - hd), col)
			draw_rect(Rect2(x, hd, th, h / 2 - hd), col)
		else:
			draw_rect(Rect2(x, -h / 2, th, h), col)
