# Biome tile credits

All files in `mire/`, `ruins/`, `frozen/` and `forge/` are 32x32 tiles from the
**Dungeon Crawl Stone Soup** tile set, taken from the CC0-only export maintained at
https://github.com/crawl/tiles (folder `releases/Nov-2015/dngn/`). That export contains only the
tiles whose artists released them under **CC0 1.0** (public domain dedication); tiles with unclear
licensing are listed in the repo's `TILES_UNDER_UNKNOWN_LICENSE.md` and are left out of it.

- Licence: CC0 1.0 Universal, https://creativecommons.org/publicdomain/zero/1.0/
- Attribution is not required. Optional credit line used by FORGE:
  "Biome tiles: Dungeon Crawl Stone Soup tile artists (CC0), via github.com/crawl/tiles".
- Artists: see https://github.com/crawl/tiles/blob/master/ARTISTS.md

| Biome folder | Files in this repo | Source files (`releases/Nov-2015/dngn/...`) |
|---|---|---|
| `mire/` | floor_0-3, floor_var_0-1, wall_0-3, prop_mangrove_1-3 | floor/swamp0-3, floor/mud0-1, wall/slime_stone0-3, trees/mangrove1-3 |
| `ruins/` | floor_0-3, wall_1-4, prop_column_1-6, prop_tree_1 | floor/moss0-3, wall/brick_brown-vines1-4, statues/crumbled_column_1-6, trees/tree1_yellow |
| `frozen/` | floor_0-6, floor_var_0-3, wall_0-3, prop_statue_hero/sword/angel | floor/frozen0-6, floor/ice0-3, wall/stone2_gray0-3, statues/statue_ancient_hero, statue_sword, statue_angel |
| `forge/` | floor_0-6, floor_var_01-04, wall_01-06, prop_statue_iron/bust/imp | floor/volcanic_floor0-6, floor/infernal01-04, wall/hell01-06, statues/statue_iron, statue_demonic_bust, statue_imp |

The Crypt biome keeps the original `assets/tiles/Dungeon_Tileset.png`.
Files are unmodified; the game draws them at 1:1 (32 px world tiles) with a per-biome colour tint
(`floor_tint` / `wall_tint` in `scripts/env/Biome.gd`).
