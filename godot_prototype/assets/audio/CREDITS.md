# Audio credits and licences

Every sound effect and music track in this folder is **original work made for FORGE**. Nothing was
sampled, downloaded or produced with an AI music or voice generator.

| What | Made by | Licence |
| --- | --- | --- |
| `sfx/*.wav` (49 sounds, 71 files) | Synthesised by `tools/generate_audio.py` (numpy/scipy, no samples) | CC0 1.0, same as the project's own assets |
| `music/*.ogg` (5 loops, 4 stings) | Composed as note data in `tools/generate_audio.py` and rendered by its synthesiser | CC0 1.0 |
| `music/ambience_crypt.wav` (24 s ambience loop) | Synthesised by `tools/generate_audio.py --only ambience` (filtered noise, no samples) | CC0 1.0 |

Re-create every file, bit for bit, with:

```
python tools/generate_audio.py          # needs numpy, scipy and ffmpeg on PATH
```

## Swapping in other audio

* Replace a file with one of the **same name** (`.wav` or `.ogg`, AudioManager tries both). No code
  change is needed. Keep the floor stems (`floor_calm`, `floor_tension`, `floor_combat`) the same
  length and tempo, because they are played together in sync.
* To change how loud a sound is, how much its pitch varies, or add variants, edit its row in
  `SFX` at the top of `scripts/audio/AudioManager.gd`.
* If you bring in third-party audio, add a row to the table above with the author, source URL and
  licence (CC0 or CC-BY are safe for the FYP; CC-BY needs the author's name here and in the game's
  About page).

## Music map

| File | When it plays |
| --- | --- |
| `menu.ogg` | Title screen, and after the victory fanfare |
| `floor_calm.ogg` | Every floor (and the tutorial), always on |
| `floor_tension.ogg` | Mixed in by the Judge's predicted difficulty of the floor: silent on easy floors, full from about 4.4 stars |
| `floor_combat.ogg` | Fades in while an enemy near the player is chasing or attacking, out about 3 s after the fight |
| `boss.ogg` | The Final Boss floor, and whenever an Apex champion (Floor 5 exit room, Apex Trial) is engaged |
| `sting_boss.ogg` | Final Boss floor banner |
| `sting_ppo.ogg` | "Calibration complete" banner, when the PPO policy takes over |
| `sting_defeat.ogg` | The player dies |
| `sting_victory.ogg` | The Final Boss is beaten (the run is won) |
| `ambience_crypt.wav` | Under every floor and boss fight (Ambience bus, follows the SFX slider), with random `amb_drip` / `amb_chain` one-shots; off in menus |
