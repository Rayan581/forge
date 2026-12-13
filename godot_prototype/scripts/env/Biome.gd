## Visual biomes: the dungeon's look changes as the player goes deeper, so the floors do not all look
## the same (supervisor feedback). Purely cosmetic: no biome changes collision, enemies or numbers.
##
## The biome follows how hard the floor is AND how deep it is. The biomes are ranked from calm to
## brutal (MENACE_ORDER); a floor's menace = DIFFICULTY_WEIGHT x the Judge's predicted difficulty
## (0..1) + the rest x depth progress (0 on Floor 1, 1 from Floor DEPTH_FULL on), and the menace picks
## the biome (equal bands). Hysteresis keeps the previous biome while the menace is within
## HYSTERESIS of its band, so an adaptive difficulty that wobbles does not flip the look every floor.
## The difficulty also sets INTENSITY (0..1) inside the biome: darker, hotter lights, denser
## particles. The Final Boss floor is always the Ember Forge.
##
## Main calls Biome.set_floor(level, difficulty01) before building a floor's rooms; Room, RoomDecor
## and Atmosphere read Biome.current() / Biome.intensity. The Crypt uses the original tileset
## (assets/tiles/Dungeon_Tileset.png); the other biomes use 32x32 CC0 tiles from Dungeon Crawl Stone
## Soup (assets/tiles/biomes/CREDITS.md).
class_name Biome
extends RefCounted

const CRYPT := &"crypt"
const MIRE := &"mire"
const RUINS := &"ruins"
const FROZEN := &"frozen"
const FORGE := &"forge"

## Calm -> brutal.
const MENACE_ORDER: Array = [CRYPT, RUINS, MIRE, FROZEN, FORGE]
const DIFFICULTY_WEIGHT := 0.7
const DEPTH_FULL := 12
const HYSTERESIS := 0.03

const DIR := "res://assets/tiles/biomes/"

## Per biome:
##   name / tagline   splash banner text when the player enters it
##   accent           banner colour
##   floors / variants / walls / props   tile files in DIR/<id>/ (empty for the Crypt = old tileset)
##   plain            share of floor cells that use `floors` (the rest use `variants`)
##   floor_tint / wall_tint   modulate on the tiles, to sit the CC0 art in FORGE's darker palette
##   ambient          CanvasModulate colour at intensity 0 (Atmosphere); darker toward intensity 1
##   torch / candle   light colours; fill = colour mixed into each room's centre fill light
##   particles        ambient particle kind (RoomDecor): dust | spores | snow | embers | pollen
##   drips            [min, max] water drips per room
##   banners          wall banners allowed (Crypt only: they are its heraldry)
##   moss             multiplier on wall moss patches
##   prop_chance      chance that a floor prop slot uses one of the biome's own props
##   ambience_pitch   pitch of the ambience bed (lower = deeper, colder)
const DEFS := {
	CRYPT: {
		"name": "The Crypt", "tagline": "Where every descent begins",
		"accent": Color("c9a24a"),
		"floors": [], "variants": [], "walls": [], "props": [], "plain": 0.62,
		"ambient": Color(0.62, 0.59, 0.70),
		"torch": Color(1.0, 0.68, 0.36), "candle": Color(1.0, 0.8, 0.5), "fill": Color(1, 1, 1),
		"particles": "dust", "drips": [0, 2], "banners": true, "moss": 1.0, "prop_chance": 0.0,
		"ambience_pitch": 1.0,
	},
	MIRE: {
		"name": "The Sunken Mire", "tagline": "Black water seeps through the stones",
		"accent": Color("6fae5a"),
		"floors": ["floor_0", "floor_1", "floor_2", "floor_3"], "variants": ["floor_var_0", "floor_var_1"],
		"walls": ["wall_0", "wall_1", "wall_2", "wall_3"],
		"props": ["prop_mangrove_1", "prop_mangrove_2", "prop_mangrove_3"], "plain": 0.88,
		"floor_tint": Color(0.85, 0.95, 0.8), "wall_tint": Color(0.4, 0.5, 0.42),
		"ambient": Color(0.50, 0.62, 0.52),
		"torch": Color(0.85, 0.95, 0.55), "candle": Color(0.8, 1.0, 0.6), "fill": Color(0.6, 1.0, 0.65),
		"particles": "spores", "drips": [2, 4], "banners": false, "moss": 2.5, "prop_chance": 0.45,
		"ambience_pitch": 0.9,
	},
	RUINS: {
		"name": "The Overgrown Ruins", "tagline": "Roots have broken the old halls open",
		"accent": Color("a3b84a"),
		"floors": ["floor_0", "floor_1", "floor_2", "floor_3"], "variants": [],
		"walls": ["wall_1", "wall_2", "wall_3", "wall_4"],
		"props": ["prop_column_1", "prop_column_2", "prop_column_3", "prop_column_4", "prop_column_5", "prop_column_6", "prop_tree_1"],
		"plain": 0.92,
		"floor_tint": Color(0.92, 0.96, 0.85), "wall_tint": Color(0.72, 0.72, 0.62),
		"ambient": Color(0.66, 0.66, 0.54),
		"torch": Color(1.0, 0.82, 0.45), "candle": Color(1.0, 0.88, 0.55), "fill": Color(0.9, 1.0, 0.7),
		"particles": "pollen", "drips": [0, 1], "banners": false, "moss": 3.0, "prop_chance": 0.5,
		"ambience_pitch": 1.05,
	},
	FROZEN: {
		"name": "The Frozen Vault", "tagline": "The cold here never lifts",
		"accent": Color("7fc4e8"),
		"floors": ["floor_0", "floor_1", "floor_2", "floor_3", "floor_4", "floor_5", "floor_6"],
		"variants": ["floor_var_0", "floor_var_1", "floor_var_2", "floor_var_3"],
		"walls": ["wall_0", "wall_1", "wall_2", "wall_3"],
		"props": ["prop_statue_hero", "prop_statue_sword", "prop_statue_angel"], "plain": 0.9,
		"floor_tint": Color(0.7, 0.78, 0.9), "wall_tint": Color(0.7, 0.76, 0.86),
		"ambient": Color(0.56, 0.64, 0.80),
		"torch": Color(0.6, 0.85, 1.0), "candle": Color(0.75, 0.9, 1.0), "fill": Color(0.6, 0.8, 1.0),
		"particles": "snow", "drips": [0, 0], "banners": false, "moss": 0.0, "prop_chance": 0.4,
		"ambience_pitch": 0.82,
	},
	FORGE: {
		"name": "The Ember Forge", "tagline": "The heart of FORGE burns below",
		"accent": Color("e0603a"),
		"floors": ["floor_0", "floor_1", "floor_2", "floor_3", "floor_4", "floor_5", "floor_6"],
		"variants": ["floor_var_01", "floor_var_02", "floor_var_03", "floor_var_04"],
		"walls": ["wall_01", "wall_02", "wall_03", "wall_04", "wall_05", "wall_06"],
		"props": ["prop_statue_iron", "prop_statue_bust", "prop_statue_imp"], "plain": 0.85,
		"floor_tint": Color(1.0, 0.95, 0.9), "wall_tint": Color(0.6, 0.48, 0.46),
		"ambient": Color(0.82, 0.62, 0.55),
		"torch": Color(1.0, 0.5, 0.22), "candle": Color(1.0, 0.62, 0.3), "fill": Color(1.0, 0.55, 0.35),
		"particles": "embers", "drips": [0, 0], "banners": false, "moss": 0.0, "prop_chance": 0.35,
		"ambience_pitch": 0.95,
	},
}

## The biome of the floor being built, and how intense it is (0 calm .. 1 brutal).
static var current_id: StringName = CRYPT
static var intensity: float = 0.0
## The biome of the previous floor (the splash banner announces a biome only when it changes).
static var previous_id: StringName = &""

## Tests / screenshots only: when set, every floor uses this biome.
static var debug_force: StringName = &""

static var _tex_cache: Dictionary = {}
## True after reset(): the next floor is the run's first, so its biome is announced as new.
static var _fresh: bool = true

## 0 calm .. 1 brutal, from the floor's predicted difficulty (0..1) and its depth (Floor 1 = 1).
static func menace(level: int, difficulty01: float) -> float:
	var depth01 := clampf(float(level - 1) / float(DEPTH_FULL - 1), 0.0, 1.0)
	return clampf(DIFFICULTY_WEIGHT * clampf(difficulty01, 0.0, 1.0) + (1.0 - DIFFICULTY_WEIGHT) * depth01, 0.0, 1.0)

## Menace -> biome id. `prev` (optional) is kept while the menace is within HYSTERESIS of its band.
static func for_menace(m: float, prev: StringName = &"") -> StringName:
	var n := MENACE_ORDER.size()
	var band := 1.0 / float(n)
	var prev_i := MENACE_ORDER.find(prev)
	if prev_i >= 0 and m >= band * prev_i - HYSTERESIS and m <= band * (prev_i + 1) + HYSTERESIS:
		return prev
	return MENACE_ORDER[clampi(floori(m * n), 0, n - 1)]

## Called by Main before a floor's rooms are built. `difficulty01` = the Judge's prediction (0..1).
## `rebuild` = the same floor rebuilt (Defense Panel): the biome follows the new difficulty, but the
## floor before it stays the reference for the banner and the hysteresis.
static func set_floor(level: int, difficulty01: float, final_boss: bool = false, rebuild: bool = false) -> void:
	if not rebuild:
		previous_id = &"" if _fresh else current_id
	_fresh = false
	current_id = FORGE if final_boss else for_menace(menace(level, difficulty01), previous_id)
	if debug_force != &"":
		current_id = debug_force
	intensity = clampf(difficulty01, 0.0, 1.0)

## Tutorial / menus: back to the Crypt at rest.
static func reset() -> void:
	previous_id = &""
	current_id = CRYPT
	intensity = 0.0
	_fresh = true

## True when the floor just set is the first floor of a new biome (or the first floor of the run).
static func is_new_biome() -> bool:
	return current_id != previous_id

static func current() -> Dictionary:
	return DEFS[current_id]

static func def(id: StringName) -> Dictionary:
	return DEFS.get(id, DEFS[CRYPT])

## True when the current biome draws its own tiles instead of the original Crypt tileset.
static func uses_own_tiles() -> bool:
	return not (current()["floors"] as Array).is_empty()

## Textures for one list of the current biome ("floors", "variants", "walls", "props"). Cached.
static func textures(key: String) -> Array:
	var ck := "%s/%s" % [current_id, key]
	if _tex_cache.has(ck):
		return _tex_cache[ck]
	var out: Array = []
	for f in current()[key]:
		var t := _load_png("%s%s/%s.png" % [DIR, current_id, f])
		if t != null:
			out.append(t)
	_tex_cache[ck] = out
	return out

## Imported resource when the editor has imported it; otherwise reads the PNG straight from disk
## (a fresh checkout run before the editor has imported the new files still shows the biome).
static func _load_png(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.is_empty():
		push_warning("Biome: missing tile %s" % path)
		return null
	return ImageTexture.create_from_image(img)

## Ambient colour for Atmosphere: the biome's base, darkened with depth and with intensity.
static func ambient(level: int) -> Color:
	var base: Color = current()["ambient"]
	var depth_f := maxf(0.85, 1.0 - 0.02 * float(maxi(level - 1, 0)))
	var f := depth_f * lerpf(1.08, 0.80, intensity)
	return Color(base.r * f, base.g * f, base.b * f, 1.0)

static func torch_color() -> Color:
	return current()["torch"]

static func candle_color() -> Color:
	return current()["candle"]

## Light energy multiplier: hotter, brighter flames on harder floors.
static func light_boost() -> float:
	return lerpf(0.92, 1.18, intensity)

## Particle amount multiplier: calm floors are sparse, hard floors are thick with embers/snow/spores.
static func particle_scale() -> float:
	return lerpf(0.6, 1.6, intensity)
