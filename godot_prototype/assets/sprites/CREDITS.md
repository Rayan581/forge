# Character / item sprite sources

User-supplied asset packs (licence as supplied with the downloaded packs; not re-checked here):

| Used for | Source file(s) |
|---|---|
| Player (animated: idle, move, attack, hurt, death) | `Enemy_Animations_Set/enemies-skeleton1_{idle,movement,attack,take_damage,death}.png` -> `player/` |
| Crawler | `2D Pixel Dungeon Asset Pack/Character_animation/monsters_idle/skeleton1/v1` -> `crawler/` (red corner guide pixels removed) |
| Pyromancer | `.../priests_idle/priest2/v1` -> `pyromancer/` |
| Health pickup | `.../items and trap_animation/flasks/flasks_1_*` -> `items/` |
| Spike hazard | `.../items and trap_animation/peaks/peaks_*` -> `hazards/` |

Brute / skirmisher / swarmer art is documented in `enemies/CREDITS.md` (0x72, CC0).
`tools/build_sprite_frames.py` regenerates the strips and `*_frames.tres` from the source packs.

## Environment props (`props/`, scripts/env/)

Same user-supplied "2D Pixel Dungeon Asset Pack" (Pixel_Poem dungeon tileset, the pack that
`assets/tiles/Dungeon_Tileset.png` comes from; licence as supplied with the download, not re-checked here).
Frames copied unchanged from `assets/2D Pixel Dungeon Asset Pack/items and trap_animation/`:

| Used for | Source file(s) | Copied to |
|---|---|---|
| Chest (idle + opening), `scripts/env/Chest.gd` | `chest/chest_{1..4}.png`, `chest/chest_open_{1..4}.png` | `props/chest/` |
| Waving wall banner | `flag/flag_{1..4}.png` | `props/banner/banner_{1..4}.png` |
| West/east wall torches | `torch/side_torch_{1..4}.png` | `props/side_torch/` |
| Floor candlesticks | `torch/candlestick_1_{1..4}.png` | `props/candlestick/candlestick_{1..4}.png` |

Static props (crates, boxes, bones, skull, rubble, cobwebs, shield, shackles, sconce) are drawn
straight from regions of `assets/tiles/Dungeon_Tileset.png` (coordinates in `scripts/env/EnvArt.gd`).
Made in code for this project (no third-party source): the barrel (`EnvArt.barrel()`), the light
textures, floor cracks/moss/stains/puddles/fungus, and all particles.
No assets were downloaded from the internet for this module.

## Combat VFX (`vfx/`)

Downloaded from OpenGameArt; both pages state **CC0** (public domain, no attribution required; credited here anyway).

| File | Original file | Author | Source | Licence |
|---|---|---|---|---|
| vfx/slash_arc.png | `pixel_art_sword_slash_sprites.png` (3x3 frames, 64x47) | tbbk | https://opengameart.org/content/pixel-art-sword-slash-effect | CC0 1.0 |
| vfx/hit_spark.png | `spark_sprite_strip9.png` (9 frames, 32x32) | kurohina | https://opengameart.org/content/spark-effect | CC0 1.0 |

Unmodified copies (renamed only). Tinted at runtime by `scripts/vfx/SlashArc.gd` / `scripts/vfx/ImpactFX.gd`.
