# FORGE Final-1: screenshots to take and how to record the backup demo video

Use the **dev build** (Defense Panel visible with Tab or backtick), not the Nov 8 `dist/FORGE.exe`. Run from the Godot 4.7.2 editor (F5 on `godot_prototype/project.godot`) if you have not exported a new build. Use a throwaway profile so test floors do not enter the study database. Windowed, 1920x1080, display scaling 100%, notifications off.

## A. Screenshots (PNG, save in `docs/final1/screens/`)

| # | Shot | Goes to slide (Arcade deck) |
|---|---|---|
| 1 | Consent screen | 23 (playable) |
| 2 | A calibration floor (floor 2 or 3) with the HUD | 23 |
| 3 | The 1-5 rating prompt after a floor | 11, 23 |
| 4 | **Floor 6 with the Defense Panel open**: 8 settings, enemy mix, Judge stars and drivers (most important) | 23, 36 |
| 5 | Same panel on floor 7 showing different settings | 36 |
| 6 | Apex Trial entry after a clean Floor 5 | 25 |
| 7 | Boss banner and the boss floor | 25 |
| 8 | Static +8% mode and BSP mode, one shot each | 28 |
| 9 | Terminal with the Godot tests and pytest summary | 26 |
| 10 | Latest green GitHub Actions run | 26 |
| 11 | Build version line (main menu or console) | 36, 37 |

Do not reuse screenshots from the Nov build. Only the three tutorial screenshots exist today.

## B. Recording the backup demo video (OBS Studio, free)

1. **Prepare.** Close chat apps, turn on Focus Assist. Use the Final-1 dev build. Delete the player profile so consent and tutorial appear. Set the desktop to 1920x1080.
2. **OBS setup.** One scene with Window Capture of the game. Audio: add your microphone (and Desktop Audio only if you want game sound; the game has none yet). Settings > Output: 1920x1080, 30 fps, x264, CBR 8000 kbps, AAC 160 kbps, record to MP4 or MKV.
3. **Rehearse once without recording** so you know the keys: WASD or arrows move, left click or J attack, Space or Shift dodge, Esc pause, Tab or backtick Defense Panel. In the panel: Auto-Kill Enemies, Reveal Exit, Regenerate, Static Baseline, BSP Baseline, Start Final Boss. Use the mouse only for toggles; do not press Space or Enter after clicking one (a dodge rebuilds the floor).
4. **Record one short take per beat.** Start each take with 3 seconds of stillness and say the beat title aloud, so cutting is easy.
   1. Consent screen, choose "Share my gameplay data", tutorial, skip portal (20 s). Show the version line.
   2. Floors 1 to 5 with Reveal Exit and Auto-Kill, answer one rating prompt (45 s; will be sped up).
   3. **Floor 6 with the Defense Panel open**: read the 8 settings, enemy mix, Judge stars and top drivers. Play 30 to 40 s. Then show the next floor's changed settings (75 s total). Do not speed this part up.
   4. Start Final Boss (dev cheat), show the banner and boss for about 10 s (30 s).
   5. Static Baseline: HP and damage rise by floor. Untick, tick BSP Baseline: regular layout (40 s).
   6. Show behaviour beyond the happy path (Form 4 asks for it): die once on a floor; if possible a low-skill and a high-skill run so settings visibly differ; the missing-weights fallback (close the game, rename `ai/policy_weights.json`, start a run, show the panel reporting the heuristic fallback, rename it back).
   7. Terminal: run `godot --headless --path godot_prototype --script res://tests/test_judge_model.gd` and `python -m pytest ml/tests -q`. Say which tests are stale (22/23 Godot, 199/204 pytest).
5. **Edit** in Clipchamp (built into Windows), DaVinci Resolve or Shotcut: cut dead air, speed up floors 1 to 5 (label "4x speed"), add burned-in captions for each beat so it works muted, add a title card with date and version. Target 4 to 5 minutes.
6. **Export** 1080p H.264 MP4 named `FORGE_Final1_Backup_Demo.mp4`. Play it end to end on the presenting PC with the default player, offline. Copy to laptop, USB stick and phone.
7. **Say only numbers that are on the slides** (0.258 ms, 4,000 of 4,000, MAE 0.112). Do not imply a real-player study; none has been run.

## C. If you need a fresh dev build
Install Godot 4.7.2 and its export templates. Run the tests first. Then:
`godot --headless --path godot_prototype --export-release "Windows Desktop (Dev)" dist_dev/FORGE_dev.exe`
Ship the exe, the `.pck` (unless embedded) and the godot-sqlite DLL together. If the preset name differs, use the one in `export_presets.cfg`. If export fails, run from the editor with F5.
