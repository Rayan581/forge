# FORGE: FYP-1 Final Presentation Pack

Companion to `FORGE_FYP1_Final_Presentation.pptx` (55 slides: 19 main, then Appendix A formulas, then Appendix B panel Q&A).
Final-1 evaluation: 10 Dec 2026. Group F26-012, supervisor Ms. Mehreen Javaid.

**Sources used (in priority order):** current code on the device (`godot_prototype/scripts/*.gd`, `ml/configs/pilot2.json`, `ml_spike/judge/benchmark/config.json`, `godot_prototype/ai/judge_ridge.json`), the Final-1 report (the `rewritten_voice` build of 6 Dec, with the 5 Dec build for cross-checks), `FORGE_Code_Map.md`, `TODO.md`, `CHANGES.md`, the proposal committee reply and the Mid-1 report. Where docs and code disagree, the deck follows the code and the disagreement is listed in section 9.

## Contents
1. How to use the pack, fonts and timing
2. Speaker script (main slides)
3. Requirement-by-requirement audit
4. Live demo plan
5. Backup demo video plan
6. Formula appendix (full text of Appendix A)
7. Expected panel questions and answers (full text of Appendix B)
8. Missing materials and information still needed
9. Inconsistencies found, to fix before the panel
10. How to build the demo build
11. Screenshots to take
12. Handbook clauses used (quoted from FYP-Handbook-2026.pdf)

---

## 1. How to use the pack

* **Fonts.** The deck uses Press Start 2P (headlines) and VT323 (body), both SIL OFL. Install the two `.ttf` files in `fonts/` on the presenting PC **before opening the PPTX**; PowerPoint does not embed them. Fallback if you cannot install fonts: present the PDF export (`FORGE_FYP1_Final_Presentation.pdf`), which has the fonts baked in.
* **Theme.** Arcade palette (#0D0D1A, #FFD23F, #FF4365, #2DE2E6, #7CFC00, #FFFFFF); hard 5px pink headline shadow; HUD `1UP 4200` / `HI-SCORE 9999`; double borders (4px, 3px gap, 2px); 12px pixel blocks with 3px gaps; 5x4 pixel hearts; `PRESS START` footer. No gradients, rounded corners, blur or serif fonts.
* **Speaker notes** are in the PPTX notes pane for slides 1 to 19, plus the Q&A text for every Q&A slide.
* **Structure.** Slides 1 to 19 are the 5 to 7 minute talk and end on **Thank You (slide 19)**. a handbook Form 4 evidence map (slide 20), Appendix A (formulas, slides 21 to 41) and Appendix B (28 questions, slides 42 to 56) come after it, as the supervisor asked on 30 Nov (action A23 in Form 10).
* **Timing.** The script below is 958 words. At 140 words per minute that is 6.8 minutes; at 150 it is 6.4. If you run long, use the **5-minute cut**: skip slides 9 (proposal actions) and 17 (team and tools, mention Form 13 in one sentence on slide 8), and shorten slide 4. Rehearse with a timer; the estimates are arithmetic, not a measured rehearsal.
* **Speakers.** The deck does not assign speakers (no source says who presents what). Suggested split that matches the ownership table: Rayan slides 1, 3, 12, 18; Rana Raza slides 4 to 7, 14, 15; Uwaid slides 2, 8 to 11, 13, 16, 17. Each member should still be ready to answer on any slide (Mid-1 rubric: tool ownership and balanced defence).

---

## 2. Speaker script (main slides)

**Slide 1: Title**  (36 words, about 15 s, running 0:15)

> We are Rayan, Rana Raza and Uwaid, supervised by Ms. Mehreen Javaid. Our project is FORGE: a dungeon game that uses reinforcement learning to personalise its difficulty for each player. This is our FYP-1 final evaluation.

**Slide 2: Project poster**  (43 words, about 18 s, running 0:33)

> This is our poster. Its message: a dungeon generator that learns each player from live telemetry and builds the next floor for that player. It was finished in November, so where its numbers differ from the slides, the slides are the Final-1 numbers.

**Slide 3: Problem and motivation**  (53 words, about 23 s, running 0:56)

> Most level generators build for an average player, and most adaptive-difficulty systems only scale enemy health or damage. Neither fits the individual. We ask: can a learned policy choose many difficulty settings together, for every floor, and can we explain why? It adapts after every floor, explains itself, and runs inside the game.

**Slide 4: The closed loop**  (69 words, about 30 s, running 1:26)

> After each floor the game measures time, deaths and damage taken and builds an eight-number observation. A small PPO network, eight inputs, two hidden layers and eight outputs, chooses the next floor's enemy health, damage, speed, aggro, hazards, healing scarcity, room count and the mix of five enemy types. The generator builds that floor. The first five floors are fixed calibration floors that give the policy a starting picture.

**Slide 5: Four learned parts**  (75 words, about 32 s, running 1:58)

> Final-1 grew this into four learned parts. Real telemetry and the players' one-to-five ratings feed two models: MLP1 predicts how a player will do on a floor, and the Judge predicts how hard a floor will feel. Together they form a calibrated simulator where PPO trains. A policy ships only if it passes an exploit check. The game runs the policy and the Judge in GDScript, with no Python. Policy SHAP explains the policy offline.

**Slide 6: Reward and exploit check**  (66 words, about 28 s, running 2:26)

> The largest reward term, weight three, is the Judge: keep felt difficulty near three and a half stars for an average player, higher for stronger ones. Each death costs one. Pace is measured per room, so adding rooms cannot game it. One retrain found settings the Judge called hard but the simulated player found easy. The exploit check rejected it. The shipped policy, Pilot 2, passed.

**Slide 7: The Judge**  (69 words, about 30 s, running 2:56)

> At the proposal the Judge was a hand-weighted formula. The committee asked for empirical validation, so we collected 165 rated floors from six players and compared 17 models, leaving each player out in turn. Ridge scores 0.112 error on a zero-to-one scale, about half a star. The calibrated old formula scores 0.120, so the gain is small and we say so. Ridge is simple and its explanations are exact.

**Slide 8: Mid-1 feedback and actions**  (68 words, about 29 s, running 3:25)

> Mid-1 feedback: recent literature, a better reward, little understanding of the final reward function, hyperparameter tuning, and outdated references. We added 2024 to 2026 sources, rebuilt the reward around the learned Judge and explained it term by term, ran a 26-run PPO sweep, and updated the bibliography. We also swapped the Judge and SHAP into Final-1 and moved the shop to FYP-2. The full register is Form 10.

**Slide 9: Proposal actions**  (37 words, about 16 s, running 3:41)

> Of the ten proposal directives, seven are complete and three are partly complete, because they need real-player data. The supervisor's requests are done except one: changing the game's visual environment. That is open and planned for FYP-2.

**Slide 10: Iteration plan**  (60 words, about 26 s, running 4:06)

> Our plan has five gates over two semesters, and we are finishing gate three. The Final-1 items landed between 28 October and 2 December, about four weeks later than planned, because the revised ML architecture became the critical path. We added a tutorial, an Apex Trial, a final boss and a hyperparameter sweep, and moved the equipment shop to FYP-2.

**Slide 11: Current iteration status**  (38 words, about 16 s, running 4:23)

> Of sixteen Final-1 items, thirteen are implemented, one is partly done, and two moved to FYP-2: the user study and the visual environment change. Implemented means the code is in the demo build and has an automated test.

**Slide 12: What is playable**  (41 words, about 18 s, running 4:40)

> What you can play today: a tutorial, a consent screen before each run, five enemy types with different attacks, a rating after each floor, an Apex Trial for strong players, and a final boss after two high-difficulty floors in a row.

**Slide 13: Testing and validation**  (56 words, about 24 s, running 5:04)

> The shipped policy takes 0.258 milliseconds per decision. The 95th-percentile frame time over 179 recorded floors is 9.2 milliseconds. All 4,000 test layouts are solvable. All 23 Godot test scripts and all 204 Python tests pass; the stale assertions logged as DEF-20 have been fixed. Player-based numbers come from six players, so they are pilots.

**Slide 14: Results against baselines**  (62 words, about 27 s, running 5:31)

> In simulation, with the same simulated players, FORGE has the lowest fit and pace error: 22 percent lower fit error and 37 percent lower pace error than BSP. Static plus 8 percent kills players nearly once per floor. FORGE layouts are 96 percent unique, against 51 for BSP. This is simulated, so it motivates the user study; it does not replace it.

**Slide 15: Honest limits**  (59 words, about 25 s, running 5:56)

> The honest limits. Six players is small. MLP1 beats the base formulas only on damage. The Judge is only slightly better than the calibrated formula. No human has compared FORGE with the baselines. Three later retrains did not beat Pilot 2, so we did not ship them. Adapting without exploiting a weak Judge is the main open research problem.

**Slide 16: FYP-2 plan**  (43 words, about 18 s, running 6:15)

> Mid-2 adds the equipment shop and player powers, 25-plus players for retraining, a time-per-room input and the visual environment change. Final-2 is a 10-participant counterbalanced study of FORGE against BSP, the main comparison, and static plus 8 percent, once ethics requirements are confirmed.

**Slide 17: Team and tools (Form 13)**  (43 words, about 18 s, running 6:33)

> Roles: Rayan, engine and gameplay; Rana Raza, ML and procedural generation; Uwaid, telemetry, CI and evaluation. We disclose every tool and generative AI use in Form 13, including Claude as core-assist for code and drafting. Each of us can explain our own modules.

**Slide 18: Live demo**  (25 words, about 11 s, running 6:44)

> Now the live demo. We will play through calibration, show the policy's decisions and the Judge's explanation, trigger the boss, and switch to the baselines.

**Slide 19: Thank you**  (15 words, about 6 s, running 6:50)

> Thank you. The appendix after this slide holds every formula and the questions we expect.


---

## 3. Requirement-by-requirement audit

| # | Committee requirement | Where it is covered | Status |
|---|---|---|---|
| 1 | Project poster | Slide 2 shows `assets/poster/F26-012-FORGE.pdf` with its central message | **Partly.** Only the Nov 2026 poster exists; its numbers (0.42 ms, 500+ seeds, +/-8.8%) are older than the Final-1 numbers (0.258 ms, 4,000 layouts). Update or reprint, or say so aloud (the script does). |
| 2 | Feedback received at mid-evaluation | Slide 8 (supervisor's Mid-1 comments, verbatim) and slide 9 (proposal reply and supervisor meetings) | **Covered** from the report. The graded Mid-1 forms and any panel-written feedback are not in the folder (section 8). |
| 3 | Actions taken in response | Slides 8 and 9; report Appendix A, A1 to A23 | **Covered.** A17 (shop moved) and A22 (visual environment) are open and shown as such. |
| 4 | Iteration plan | Slide 10 (five gates, planned vs actual, deviation) | **Covered** (report Table 3.4, Table 10.2). |
| 5 | Current iteration and work completed | Slides 11, 12, 13 (status of 16 items, what is playable, test evidence) | **Covered.** Count is 13 implemented, 1 partly, 2 moved (the report text says 14 of 16; see section 9). |
| 6 | Forms 10 and 13 | **Form 10** = Panel Action Register, report Appendix A (slide 8). **Form 13** = tool/GenAI disclosure, report appendix (slide 17) | **Done.** Form 13 is signed (confirmed by raza). Form 10's panel-status column (handbook wording: Accepted / Carry forward; Status column: Open / Done / Partly / Rejected) is blank only because the panel has not met. Check Status uses the handbook words. No standalone files; print the appendices for the panel. |
| 7 | Live project demonstration | Slide 18 and section 4 of this pack | **Plan ready.** Needs a fresh export of the build (the `dist/FORGE.exe` is from 8 Nov). |
| 8 | Backup demonstration video | Section 5 of this pack | **Not recorded.** No video file exists in the folder. |
| 9 | Relevant clauses of Forms 4 and 5 of the FYP handbook | Slide 20 maps the Form 4 criteria to deck evidence; section 12 lists the clauses | **Done.** Taken from `docs/guidelines/FYP-Handbook-2026.pdf`. Form 5 is a report evaluation (reviewed outside presentation time), so only Form 4 is mapped on a slide. The report's 60% sentence now has a source: the handbook says at least 60% of committed scope should be implemented in a modular, readable, buildable way. |

Extra checks against the orientation notes for Final-1 (page 4): working core system (slides 11 to 13), built against approved design (slide 5), integration path proven (slide 5, 18), **comparison baseline measured** (simulated only; stated on slides 14 and 15), first deployment attempted (playtest build in `dist/`; rebuild needed), traceability matrix and test/rollback plans (report Ch 4, 10), timeline revised (slide 10), scope change control (`CHANGES.md`, shop moved).

Presentation rules from the brief: one clear purpose per slide (yes, 19 main slides, no forced merging); formulas and Q&A after Thank You (yes); no invented metrics (every number traces to a report table, a config file or the code map); implemented vs planned labelled (slides 11, 15, 16, A20 marked PROPOSED).

---

## 4. Live demo plan

**Build to use:** the **dev build** (Defense Panel visible, toggle Tab or backtick). The playtest build hides the panel, the Judge drivers and the baseline switches. Run from the Godot 4.7.2 editor (F5 on `godot_prototype/project.godot`) or export the "Windows Desktop (Dev)" preset to `dist_dev/`. The existing `dist/FORGE.exe` is the Nov 8 playtest export and predates the Final-1 features. Use a **throwaway profile** so test floors do not enter the study database.

**Pre-flight (do on the demo PC, 20 minutes before):**
1. Check out tag `v0.3-final1` (commit `1e86962`, per the report) and confirm `godot_prototype/ai/policy_weights.json` is Pilot 2 (8 outputs) and `judge_ridge.json` is present.
2. Launch once; confirm consent screen, tutorial, floor 1 loads, Tab opens the panel, no SCRIPT ERROR in the console.
3. Delete or move `forge_telemetry.db` from `%APPDATA%\Godot\app_userdata\FORGE - Adaptive Dungeon Prototype\` so the demo starts clean.
4. Open a terminal in the repo with two commands ready (do not run yet): `godot --headless --path godot_prototype --script res://tests/test_judge_model.gd` and `python -m pytest ml/tests -q`. Time both beforehand; keep them only if each is under about 30 seconds.
5. 1080p, display scaling 100%, notifications off, volume irrelevant (the game has no sound yet).
6. Backup video open in a second window; USB copy in your pocket.

**Controls:** WASD or arrows move, left click or J attack, Space or Shift dodge roll, Esc pause, Tab or backtick Defense Panel. In the panel: Auto-Kill Enemies, Reveal Exit, Novice/Intermediate/Expert presets, Regenerate, Static Baseline (+8% per floor), BSP Baseline (fixed Intermediate), Start Final Boss (dev cheat).

| # | Time (est.) | Action | What to say (technical talking point) |
|---|---|---|---|
| 1 | 0:00 to 0:45 | Main menu, **Play**. Consent screen appears: choose "Share my gameplay data". Tutorial opens; point at the on-screen controls; walk to the **skip portal** in the start room. | "Consent is asked every run; declining records nothing, and the tutorial is never recorded. Agreeing turns on the 1 to 5 rating after each floor." |
| 2 | 0:45 to 2:15 | Floor 1: play one room for real (attack, one dodge roll). Press Tab, tick **Reveal Exit** and **Auto-Kill Enemies**, clear floors 1 to 5 fast. On one floor, answer the rating prompt with a key 1 to 5. | "Floors 1 to 5 are fixed calibration floors. They give the policy its first observation: mean time, deaths, damage. Auto-kill is a dev tool; those floors are flagged `manual_override` and excluded from training data." |
| 3 | 2:15 to 4:00 | **Floor 6** (floor 7 if an Apex Trial appeared; say so). Open the panel and read: the 8 settings, rooms and enemy count scale, enemy mix text, Judge stars with top drivers, tier label. Play the floor for 30 to 40 seconds. | "Here the PPO network has run: 8 numbers in, 8 settings out, 0.258 ms. The Judge says how hard it expects this floor to feel, in stars, with its top drivers. Those numbers come from the weights file, not from a script." |
| 4 | 4:00 to 4:50 | Finish or leave the floor, then show the next floor's settings in the panel (they change with what you did). | "Time, deaths and damage on the last floor became the next observation. Adaptation happens between floors, never mid-fight." |
| 5 | 4:50 to 5:30 | Click **Start Final Boss (dev cheat)**. Banner appears; show the boss for about 10 seconds. | "The run goal: two adaptive floors in a row with score 65 or more summon this. The boss floor makes no PPO step and writes no data, so training data and the Judge are unaffected." |
| 6 | 5:30 to 6:30 | Back in a normal floor: tick **Static Baseline**, note HP and damage numbers rise by floor; untick, tick **BSP Baseline**, note the regular layout. Untick. **Use the mouse only; do not press Space or Enter after clicking a toggle** (a dodge rebuilds the floor). | "These are the two non-adaptive baselines for the user study: the same game with fixed +8% scaling, and a BSP layout generator at fixed Intermediate." |
| 7 | 6:30 to 7:00 | Switch to the terminal, run the Judge test (and pytest if fast). | "GDScript Judge output is checked against Python to 1e-6; tests run in CI on every push." |

Total about 7 minutes. If the slot is shorter, drop step 7 and shorten step 6; if only 5 minutes, do steps 1 (30 s), 3, 5, 6.

**Edge or failure case to show (the rubric asks for one):** with the game closed, rename `ai/policy_weights.json`, start a run, and show the Defense Panel mode indicator reporting the **heuristic fallback**; rename it back. Rehearse this once; if it is not 100% reliable on the day, show it only in the backup video.

**If something fails live:** (a) game crashes: relaunch, say "the video shows this segment", play the video from the matching beat; (b) panel will not open: press the backtick key, or run in the editor; (c) policy weights missing: say it is the designed fallback and continue; (d) frame-rate stutter during generation: the single worst frame averages 24.4 ms during floor generation (report Section 8.4), so a brief hitch is expected.

---

## 5. Backup demo video plan

* **Purpose:** same essential functionality as the live demo, usable with no game running.
* **Length:** 4 to 5 minutes, one continuous screen capture plus voice-over (or captions), 1920x1080, 30 or 60 fps, MP4 (H.264 plus AAC), under 500 MB.
* **Recording tool:** Xbox Game Bar (Win+G), OBS, or the Godot movie-writer; record the **same dev build and tag** as the live demo, on the demo PC, fresh profile. Show the build version on screen (Main menu or console line) so the panel can see it is the Final-1 build.
* **Scenes (same beats as section 4):**
  1. Consent screen and tutorial skip (20 s).
  2. Floors 1 to 5 sped up with Reveal Exit and Auto-Kill, one rating prompt shown (45 s).
  3. Floor 6 with the Defense Panel open: settings, mix, Judge stars and drivers; then the next floor's changed settings (75 s).
  4. Final boss shortcut and banner (30 s).
  5. Static and BSP baselines toggled (40 s).
  6. Heuristic-fallback edge case and the terminal tests (40 s).
* **Add:** burned-in captions for each beat (so it works muted) and a title card with the date and tag.
* **Checks:** play it end to end on the presenting PC offline; open it with the default player (no codec install); copy to the laptop, a USB stick and a phone; name it `FORGE_Final1_Backup_Demo.mp4`; keep a second copy with a different codec container (MKV) only if the venue PC is unknown.
* **Status:** not recorded (no video exists in the project folder).

**Step by step (recommended: OBS Studio, free):**

1. Prepare. Close chat apps and turn on Focus Assist. Use the exported Final-1 dev build (section 10), not the editor. Delete the player profile so consent and tutorial appear. Set the desktop to 1920x1080.
2. OBS: one scene with Window Capture of the game, Audio Output Capture plus your microphone. Output 1920x1080, 30 fps, MKV or MP4, x264, CBR 8000 kbps, AAC 160 kbps.
3. Rehearse the seven beats of section 4 once without recording, so you know the keys: Reveal Exit and Auto-Kill, the Defense Panel (backtick if the button fails), and the boss shortcut.
4. Record one short take per beat. Start each take with 3 seconds of stillness and say the beat title aloud, so cutting is easy.
5. Show proof it is real: the version line on take 1, and once the terminal running the tests (23/23 Godot scripts, 204/204 pytest), all passing.
6. Show behaviour beyond the happy path (Form 4 asks for it): one floor where you die, a low-skill and a high-skill run so the settings visibly differ, and the missing-weights fallback if you can.
7. Edit in Clipchamp, DaVinci Resolve or Shotcut: cut dead air, speed up floors 1 to 5 (label "4x speed"), add burned-in captions and a title card with date and tag, target 4 to 5 minutes. Do not speed up the Defense Panel beat.
8. Export 1080p H.264 MP4 named `FORGE_Final1_Backup_Demo.mp4`; test on the presenting PC with the default player; copy to laptop, USB stick and phone.
9. Only narrate numbers that are on the deck (0.258 ms, 4,000/4,000, MAE 0.112). Do not imply a real-player study; none has been run.

---

## 6. Formula appendix (full text of Appendix A)

Tags: **[LIT]** published method, **[STD]** textbook or library method, **[OURS]** our design (constants are our choices), **[ADAPT]** published idea with our constants. Everything here is implemented unless marked PROPOSED. Code locations are in `FORGE_Code_Map.md`.

### 6.1 Observation (8 numbers) [OURS]
```
o1 = clamp(T / 90, 0, 1)            T = floor completion time in seconds (90 = 2 x 45 s target pace)
o2 = clamp(deaths / 3, 0, 1)
o3 = clamp(damage_taken / maxHP, 0, 1)
o4..o7 = norm(enemy HP), norm(enemy damage), norm(hazard density), norm(room count)   (the settings just played)
o8 = clamp(floor / 10, 0, 1)
norm(v) = clamp((v - min) / (max - min), 0, 1)
```
Example: T = 60 s, 1 death, 30 damage, maxHP 100, enemy HP 70 (range 20 to 120), floor 7 gives o1 = 0.667, o2 = 0.333, o3 = 0.300, o4 = 0.50, o8 = 0.70.
Floor 6 seed observation: means over the calibration floors (time/90, round(mean deaths)/3, mean damage/maxHP). The CR0 score is a human-readable summary and is **not** a policy input. Known limit: `o1` is total floor time, so a 9-room floor looks slow; FYP-2 changes it to time per room.

### 6.2 Action and denormalisation [STD] with [OURS] ranges
```
t     = (clamp(a, -1, 1) + 1) / 2
value = min + t * (max - min)
rooms = round(denorm(a7, 5..9))
Ranges: HP 20-120, damage 5-50, speed 60-220, aggro 100-450, hazard 0.05-0.80, scarcity 0.10-0.90, rooms 5-9
Training uses a wide action box [-4, 4] with penalty 1.5 * sum max(0, |a| - 1)^2; the environment clips to [-1, 1].
```
Examples: HP, a = 0.5 gives t = 0.75, value = 20 + 0.75 x 100 = **95**. Damage, a = -0.2 gives t = 0.40, 5 + 0.40 x 45 = **23**. Rooms, a = 0.3 gives t = 0.65, 5 + 0.65 x 4 = 7.6, rounds to **8**.

### 6.3 Enemy mix and count [STD softmax, OURS constants]
```
c   = (clamp(a8, -1, 1) + 1) / 2
L   = [0, 0.5, 0.9, 0.7, 0.25]          Crawler, Pyromancer, Brute, Skirmisher, Swarmer
p_i = 0.85 * softmax_i( -|L_i - c| / 0.25 ) + 0.15 / 5
count_scale = 1 + 0.3 * clamp((score - 40) / 30, 0, 1)      (score = hand-weighted 0-100 score, section 6.11)
```
Example a8 = 0.2 gives c = 0.6 and p = [0.069, 0.318, 0.159, 0.318, 0.136] (sums to 1). Score 55 gives count x1.15. Stat multipliers [HP, damage, speed, aggro]: Crawler 1/1/1/1; Pyromancer 0.75/0.9/0.92/max(aggro, 420); Brute 2/1.4/0.55/0.8; Skirmisher 0.8/0.8/1.3/1.2; Swarmer 0.35/0.45/1.15/1. At Intermediate (HP 60, damage 20) a Brute has 120 HP and 28 damage.

### 6.4 Policy network and fallback [STD MLP]
```
h1 = tanh(W1 o + b1)      8 -> 64
h2 = tanh(W2 h1 + b2)     64 -> 64
a  = clip(W3 h2 + b3, -1, 1)    64 -> 8
parameters = (8*64+64) + (64*64+64) + (64*8+8) = 5,256
```
Mean inference 0.258 ms (p95 0.355, max 0.976), 1.6% of a 60 FPS frame; GDScript output matches Stable-Baselines3 `predict` to under 1e-5. Fallback heuristic if the weights file is missing [OURS]: `signal = clamp((0.5 - t)*1.4 - deaths*1.5 - dmg*0.8, -1, 1)`; HP, damage, hazard and rooms move by 0.12 x signal, speed and aggro by 0.5 x signal, scarcity by 0.3 x signal.

### 6.5 PPO objective [LIT: Schulman et al. 2017]
```
r_t   = pi_new(a|s) / pi_old(a|s)
L_clip = E[ min( r_t A_t , clip(r_t, 1-eps, 1+eps) A_t ) ]      eps = 0.2
loss  = -L_clip + c_v (V(s) - R)^2 - c_e H(pi)                  c_e = 0 in Pilot 2
delta_t = reward_t + gamma V(s_{t+1}) - V(s_t)
A_t   = sum_l (gamma * lambda)^l delta_{t+l}                    (GAE, Schulman et al. 2016)
```
Numbers: r = 1.3, A = +2 gives min(2.6, 1.2 x 2 = 2.4) = **2.4**; r = 0.7, A = -1 gives min(-0.7, 0.8 x -1) = **-0.8**; deltas 1.0 then 0.5 with gamma = lambda = 0.9 give A = 1.0 + 0.81 x 0.5 = 1.405.
Pilot 2 settings [OURS tuning around SB3 defaults]: network [64, 64] tanh; 8 environments x 512 steps; batch 512; 10 epochs; clip 0.2; gamma 0.9; lambda 0.9; entropy 0; learning rate 3e-4 x (0.1 + 0.9 f) with f the remaining training fraction; 1M steps x 2 seeds on CPU; best seed by a held-out validation set. PPO itself is the Stable-Baselines3 implementation, not ours.

### 6.6 Reward of the shipped policy (Pilot 2, Eq 7.1) [OURS; flow idea ADAPT]
```
R_t =   0.3 * ( 1 - min(2, |t_room - 7.5| / 7.5) )                 pace
      - 1.0 * deaths - 0.3 * [too easy] - 0.4 * [deaths >= 2]      deaths
      - 3.0 * max(0, |r_hat - r*(skill)| - 0.05)                   Judge (felt difficulty)
      - 0.5 * OOD - 0.05 * mean(a^2) - 0.25 * mean|a_t - a_{t-1}|  range, balance, smoothness
r*(skill) = 0.625 + 0.5 * (skill - 0.5)      on the 0..1 scale, stars = 1 + 4r
[too easy] = zero deaths and t_room < 3.75 s;   t_room = floor time / rooms
```
Weights are exactly `ml/configs/pilot2.json` (judge_w 3.0, tol 0.05, pace 0.3, deaths 1.0, balance 0.05, smooth 0.25, ood 0.5, slope 0.5; sev, cover, room, complexity and flow terms are 0). **Honest note:** `skill` is the simulator's hidden skill; it is used in the training reward and never as a policy input, so part of the personalisation is built into the reward.
Worked examples (6 rooms, skill 0.5): 48 s gives t_room 8; pace = 0.3 x (1 - 0.5/7.5) = 0.280; no deaths; Judge 3.3 stars gives r_hat 0.575 against r* 0.625, gap 0.05 inside the band so 0; balance 0.05 x 0.2 = 0.010; smoothness 0.25 x 0.08 = 0.020; **R = 0.25**. Two deaths: death term -2.4, **R = 0.28 - 2.4 - 0.03 = -2.15**. Judge says 4.5 stars (r_hat 0.875): gap 0.25, term -3.0 x 0.20 = -0.60, **R = -0.35**. (The first example is the report's; the other two apply the same equation.)

### 6.7 Simulated player, sim-v3 [OURS]
```
skill ~ U(0.05, 0.95); reflex = skill + b; tactics = skill - b; b ~ U(-0.12, 0.12)
skill drift per floor ~ N(0.004, 0.007); abrupt shift probability 0.05, size 0.15 to 0.30
mu0 = sigmoid(5.2 * gap),  gap = 0.55 (load_r - rho) + 0.45 (load_t - tau) + penalty;  mu grows 3.5% per room, clipped 0.03..0.97
t_room = 1.5 + (kill + evade + stagger) * caution + hazard_time ;  noise lognormal sigma 0.14 per room, 0.05 per floor
deaths = floor(net damage), +6 s per death ;  heal_use = 0.60 + 0.40 * tactics
```
Example: gap = +0.2 gives mu0 = 1/(1 + e^-1.04) = 0.74. Limits: pickup heals 0.18 of max HP in simulation (35 HP in game); apex champion and spike damage are not simulated.

### 6.8 Player model MLP1 and sim-v4 [OURS design, STD pieces]
```
mean(x) = base(y, skill) + 0.25 * tanh(MLP(f))
sigma   = 0.01 + softplus(MLP(f))
loss    = mean( log sigma + 0.5 * ((x - mean) / sigma)^2 )            Gaussian negative log-likelihood
penalty = mean( relu(-d res/d difficulty) + relu(d res/d skill) )     soft monotonicity
5 bootstrap members; a sample picks one member, then draws a Gaussian
skill estimate: est_k = 0.3 * competence_{k-1} + 0.7 * est_{k-1};  competence = 1 - (0.40 dmg + 0.35 deaths + 0.25 min(2 time, 1))
```
Held-out players (42 floors, MAE): time 18.2 s (base 16.4, mean 22.0), deaths 0.189 (base 0.075, mean 0.378), damage ratio 0.215 (base 0.304, mean 0.298). MLP1 wins on damage only (29%); intervals cover 76% (time), 86% (deaths), 67% (damage). With 6 players it is a pilot calibration.

### 6.9 Judge [STD ridge; LIT linear SHAP]
```
y       = (rating - 1) / 4 ;  stars = 1 + 4y
z       = (x - mean) / scale                       (median impute + missing-value flags; 18 features -> 22 columns)
w, b    = argmin  sum (y - w.z - b)^2 + alpha |w|^2      alpha = 3.16 (RidgeCV, logspace(-3, 3, 25))
y_hat   = clamp(0.4667 + sum_i coef_i z_i, 0, 1)
contribution_i = coef_i * z_i      (exact SHAP value for a linear model);  HUD: stars_i = 4 * contribution_i
```
Features: 14 settings (HP, damage, speed, aggro, hazard, scarcity, rooms, complexity, 5 mix shares, count scale) plus 4 previous-floor values (time per room, deaths, damage fraction, old score). Fallback if the file is missing: `clamp(1.3008 * S/100 - 0.0546, 0, 1)`; previous-floor deaths are capped at 3.5 (defect DEF-13). Without a rating the corpus uses a measured target: `D = 0.40 min(dmg/maxHP, 1) + 0.35 min(deaths, 3)/3 + 0.25 min((time/rooms)/15, 1)`; example dmg 0.5, 1 death, 9 s per room: 0.200 + 0.117 + 0.150 = 0.467, i.e. 2.9 stars. Weights were fixed before training.

### 6.10 Exploit check [OURS]
```
1. mean |D_judge - D_real|  <=  max(2 * MAE, MAE + 0.05)
2. share of settings outside the trained range (OOD)  <=  0.10
3. share of actions with |a| >= 0.98  <=  0.30
4. pacing regression in the old simulator  <=  0.15
```
Example: Judge MAE 0.1245 gives limit 0.249; Pilot 2 gap 0.129 passes; the plain 1 Dec retrain (gap 0.246 against a limit of about 0.23) fails; the grounded retrain passes (0.117) but is flat. Different limits (0.249, about 0.23) come from different Judge MAEs.

### 6.11 Hand-weighted difficulty score [OURS] (still used for game rules and the HUD label)
```
score = 100 * (0.28 n_dmg + 0.22 n_hp + 0.18 n_spd + 0.14 n_aggro + 0.10 n_haz + 0.08 n_scarcity)
n_x   = clamp((x - lo) / (hi - lo), 0, 1);  HP 20/100, damage 5/45, speed 60/160, aggro 100/350, hazard 0.05/0.75, scarcity 0.10/0.80
tiers: < 35 Easy, < 60 Moderate, < 80 Challenging, else Hardcore
```
Example: damage 30, HP 60, speed 110, aggro 250, hazard 0.4, scarcity 0.5 gives n = 0.625, 0.50, 0.50, 0.60, 0.50, 0.571 and score 55.5 (Moderate); as stars, 1.3008 x 0.555 - 0.0546 = 0.667, i.e. 3.67. Its "drivers %" are each term's share and are **not** SHAP.

### 6.12 Calibration, Apex Trial, champion, final boss [OURS]
```
pace = clamp(1 - (s_per_room - 5)/12, 0, 1);  survival = clamp(1 - 0.5 deaths, 0, 1);  defence = clamp(1 - dmg/120, 0, 1)
CR0  = clamp(40 survival + 35 defence + 25 pace, 10, 95);  floor weights [1, 1.5, 2, 2.5, 3];  tiers < 40 Novice, < 70 Intermediate, else Expert
```
Example: 8 s per room, 0 deaths, 30 damage: 40 + 26.25 + 18.75 = 85 (Expert). Apex Trial (floor 6) opens if deaths = 0 and damage < max HP on floor 5 (HP 110, damage 40, speed 200, aggro 400, hazard 0.75, scarcity 0.80, count x1.4, 6 rooms). Champion: exit-room Brute if enemy HP >= 85 or score >= 60 (HP x1.7, damage x1.25). Final boss: `streak += 1 if score >= 65 else 0`; at streak 2 the next floor is a 3-room boss floor (HP x2.5 on top of Brute x2, damage x1.25, size x1.6). 65 was chosen because 30 Nov playtest floors peaked at 63 to 68. The boss floor makes no PPO step, no floor row and no rating.

### 6.13 Baselines and layout generation [OURS; BSP is a standard PCG technique]
```
static +8%: HP and damage x (1 + 0.08 (floor - 1));  floor 6 -> x1.40;  other settings Intermediate
BSP: recursive split, ratio U(0.35, 0.65), depth <= 4, 5-9 leaves, one door between sibling subtrees, start = a dead end, exit = deepest room, fixed Intermediate difficulty
FORGE layout: random walk, new room joins the newest room with p = 0.5, else a random queued room; exit = room at maximum BFS door depth
hazard rooms = clamp(int(hazard * n), 1, n);  treasure rooms = clamp(int((1 - scarcity) * 2.5), 1, 3)
```
Example n = 7, hazard 0.4: int(2.8) = 2 hazard rooms; scarcity 0.3: int(1.75) = 1 treasure room. 300 layouts per generator: all 100% solvable; unique shapes FORGE 96.3%, static 76.0%, BSP 51.3%; mean path length 4.95, 3.72, 5.03; mean dead ends 3.09, 2.67, 2.48.

### 6.14 Policy SHAP [LIT: Lundberg and Lee 2017]
```
phi_i = sum over S subset of N\{i}:  |S|! (n - |S| - 1)! / n!  *  ( f(S + i) - f(S) )
n = 8 inputs -> 2^8 = 256 coalitions per output (exact); background 100 observations, 400 explained
```
Two-input example: f(none) = 0.2, f(1) = 0.5, f(2) = 0.3, f(1,2) = 0.8 gives phi_1 = 0.5 x 0.3 + 0.5 x 0.5 = 0.40, phi_2 = 0.5 x 0.1 + 0.5 x 0.3 = 0.20, sum 0.60 = 0.8 - 0.2. Implemented offline; not yet in the game UI.

### 6.15 Evaluation metrics
```
MAE = mean |y - y_hat|   (x4 = stars; 0.112 -> 0.45 stars; 93% within one star)
Spearman rho; leave-one-player-out; 95% CI by bootstrap over players (2000 resamples)
pace error  = min(2, |t_room - 7.5| / 7.5)           (9 s per room -> 0.20)
fit error   = mean |D_real - D_target(skill)|
recovery    = floors until pace error returns to its earlier level after a scripted skill shift
frame p95   = sorted_times[ceil(0.95 n) - 1]
```
Judge benchmark (leave-one-player-out, real ratings, 17 models in `config.json`): predict the mean 0.193; first Judge file 0.164; LightGBM first settings 0.150; LightGBM small-data 0.125; calibrated old formula 0.120; extra trees 0.115; **ridge 0.112** (95% CI 0.093 to 0.120, Spearman 0.77, within 1 star 93%); ordinal regression 0.111. The uncalibrated old formula is 0.141 (report abstract).

### 6.16 Hyperparameter sweep (report Table 8.6)
Validation reward per floor (higher is better; random policy -1.02): n_steps 256 -0.264; gamma 0.8 -0.269; n_epochs 20 -0.285; lr 1e-3 -0.302; clip 0.3 -0.318; lambda 0.95 -0.319; **baseline (Pilot 2) -0.328**; entropy 0.01 -0.353; n_steps 1024 -0.376; clip 0.1 -0.376; n_epochs 5 -0.387; lr 1e-4 -0.431; gamma 0.99 -0.451. At 2M steps: baseline -0.235, n_steps 256 -0.228, gamma 0.8 -0.204. One factor at a time, 2 seeds, curves still rising; Pilot 2 kept; gamma 0.8 with 2M steps is the FYP-2 candidate.

### 6.17 PROPOSED, not yet run (FYP-2 study)
Ten participants, three conditions (FORGE, BSP, static +8%) in counterbalanced order; outcomes: distance of the rating from 3.5 stars, share of floors rated 3 or 4, deaths per floor, session length, GEQ and PENS (licences to confirm); repeated-measures ANOVA or Friedman test with paired follow-ups and effect sizes. Power is about 29% for a medium effect at n = 10, so the study is exploratory. Ethics approval to be confirmed with the supervisor.

---

## 7. Expected panel questions and answers (full text of Appendix B)

Answer in your own words. Where a question is marked FOLLOW-UP it is the harder second question a panel member is likely to ask.


### Problem And Motivation

**Q1. Why not just scale enemy health up and down like normal DDA?**

That moves one axis and the player feels it. FORGE sets eight settings together, including the enemy mix and room count, and builds a new floor. Honest limit: we have not yet shown with humans that this is better; that is the FYP-2 study against BSP and static +8%.

**Q2. What exactly is novel here?**

Not PPO. It is the integrated closed loop in a playable game: policy-set multi-parameter generation, a Judge learned from player ratings inside the reward, an exploit check, GDScript deployment and exact explanations. We claim integration plus an honest small-data evaluation, not a new algorithm.

**Q3. How do you define difficulty, and why a 3.5-star target?**

Felt difficulty is the player's 1-5 rating mapped to 0-1. The target is 3.5 stars for an average player, 2.5 to 4.5 by skill. That target is our design prior from the flow idea; the user study checks whether players agree.


### System Architecture

**Q4. Why does the policy run in GDScript, not a Python server?**

A trained MLP is just matrix products, so we export weights to JSON and run them in the game: 0.258 ms mean, no network hop, no Python on the player's PC. We checked the output against Stable-Baselines3 to under 1e-5.

**Q5. Walk us through what happens between two floors.**

Telemetry gives time, deaths, damage. We normalise to an 8-vector, run the 8-64-64-8 network, clip to -1..1, denormalise to real ranges, derive the enemy mix and count scale, then the generator builds the next floor. The Judge also scores it and the overlay shows stars and drivers.

**Q6. Why two stages, layout then difficulty?**

The committee asked us to separate PCG from DDA. Stage 1 guarantees a connected, solvable layout (4,000 of 4,000 pass); Stage 2 only sets content parameters. That also lets BSP replace Stage 1 as a baseline.

**Q7. FOLLOW-UP: what if the policy file is missing or corrupt?**

The game falls back to a rule-based heuristic and the static +8% mode also runs without AI, so it stays playable. There is a test for the missing-weights path.


### Algorithms And Model Choice

**Q8. Why PPO and not DQN, SAC or bandits?**

The action is continuous and 8-dimensional, which rules out plain DQN. Bandits ignore state. SAC is a fair alternative; we argued PPO from stability and tooling, not by a head-to-head, because our simulator is cheap and PPO updates are stable. We did not run SAC.

**Q9. Why a ridge Judge rather than LightGBM or a neural net?**

With 165 floors from 6 players, simple wins. Under leave-one-player-out over 17 models ridge scored 0.112, tied with ordinal regression (0.111) and ahead of default LightGBM (0.150). Ridge also gives exact explanations and is easy to run in GDScript.

**Q10. FOLLOW-UP: the learned Judge is only 0.03 stars better. Why bother?**

We agree the gain is small and intervals overlap; we report it as at least as good. The old formula was itself fitted to ratings to be calibrated. The value is a data-driven pipeline that improves with more players and gives per-floor drivers.


### Mathematics

**Q11. Explain the PPO clipped objective.**

It multiplies the advantage by the probability ratio but clips the ratio to 0.8-1.2, so a single update cannot change the policy too much. Example: ratio 1.3 with advantage +2 is capped at 2.4, not 2.6; ratio 0.7 with advantage -1 gives -0.8.

**Q12. How do normalisation and denormalisation work?**

Observations use clamp((v-min)/(max-min),0,1). Actions use t=(clamp(a,-1,1)+1)/2 then min + t(max-min). Example: a=0.5 on enemy HP (20-120) gives 95; HP 70 normalises to 0.5.

**Q13. Explain the reward with numbers.**

Pace 0.3 around 7.5 s per room, deaths -1 each, Judge -3 beyond a 0.05 band, small range, balance and smoothness penalties. A clean 8 s per room floor with Judge 3.3 stars gives R = 0.25; two deaths give about -2.15.

**Q14. How are the explanations computed, and why exact?**

Ridge is linear, so coefficient times standardised value is the exact Shapley value. For the policy we have only 8 inputs, so we enumerate all 2^8 subsets. Neither needs sampling.

**Q15. What does an MAE of 0.112 mean in plain words?**

On the 0-1 rating scale it is 0.45 stars on a 1-5 scale; 93% of predictions are within one star. That is for players the model never saw, from a small sample.


### Training And Reward

**Q16. How did you train and pick the shipped policy?**

PPO from Stable-Baselines3 on the calibrated simulator, 2 seeds x 1M steps on CPU, best seed on held-out validation, then the four-part exploit check. The weights file in the game is byte-identical to the run export.

**Q17. What is reward hacking, and did you see it?**

Yes, twice. Early on the reward let the agent game the room count for pacing; we now measure pace per room. On 1 Dec a retrain found settings the Judge rated hard (0.65) that the simulated player found easy (0.27); the exploit check rejected it.

**Q18. FOLLOW-UP: your sweep improved reward by only 0.06. What was the point?**

It answers the Mid-1 request and tells us the Pilot 2 recipe is reasonable. Training longer helped more than any setting, and gamma 0.8 is the candidate for the FYP-2 retrain. Two seeds and one factor at a time are limits we state.


### Data And Telemetry

**Q19. What do you collect, and how is privacy handled?**

Per floor: time, deaths, damage, the settings played, the observation and action, frame times and an optional 1-5 rating, under a random install ID. Consent is asked every run; declining records nothing; files are transferred by hand and deleted on request. Ethics approval for the study is still to be confirmed.

**Q20. Six players: what can you actually claim?**

Pilots only. We split by player so a model is never tested on its own player, and we resample players for intervals. We make no claim that the Judge or MLP1 is validated; 25+ players are planned.


### Evaluation And Limits

**Q21. How do you know FORGE beats the baselines?**

We do not yet, for humans. In simulation with the same simulated players FORGE has 22% lower fit error and 37% lower pace error than BSP. The two simulators disagree on pace, so this is motivation for the user study.

**Q22. Is the simulator realistic enough to train on?**

It is fitted to 6 real players and MLP1 beats the physics base only on damage. That is why the exploit check exists and why we say the training environment is a limit. FYP-2 refits it on more players.

**Q23. Why does FORGE take more damage than the baselines?**

The reward targets felt difficulty of 3.5 stars, not a safe floor. FORGE averages 0.61 of max HP damage per floor against 0.47 for BSP in sim-v4. Whether players like that is a user-study question.

**Q24. What is your biggest weakness?**

The policies retrained on the ridge Judge either got exploited or became flat. Making PPO adapt strongly without exploiting a weak Judge is the main open problem, and needs more data.


### Process And Future Work

**Q25. How much of the code did AI write, and can you defend it?**

Form 13 discloses it: Claude was core-assist for code and tests, and drafted the report. The team decided architecture, experiments and what to ship or reject, ran and reviewed everything, and each member explains their own modules. Answer this plainly; do not minimise.

**Q26. What changes in FYP-2?**

Equipment shop and player powers, 25+ players for retraining, a time-per-room policy input, the visual environment change, a live explanation panel, then a 10-participant counterbalanced study of FORGE vs BSP vs static +8%.

**Q27. How will you measure engagement and satisfaction, as the committee asked?**

Per-floor ratings against the 3.5-star target, deaths, session length, and GEQ and PENS questionnaires (licences to confirm). With 10 participants power is about 29%, so the study is exploratory with effect sizes.

**Q28. Why a final boss and an Apex Trial in a research project?**

The boss is a run goal the supervisor asked for on 30 Nov; its floor makes no PPO step and writes no data. The Apex Trial gives calibration data at high difficulty, which Floor 5 alone never reached.


---

## 8. Missing materials and information still needed

| Needed | State | What to supply |
|---|---|---|
| **Handbook Forms 4 and 5** | **Resolved.** Found in `docs/guidelines/FYP-Handbook-2026.pdf`; slide 20 and section 12 | Nothing further. |
| **Form 10 panel status** | Blank only because the panel has not met (confirmed); expected | Print Appendix A for the panel; check Status uses Open / Done / Partly / Rejected. |
| **Form 13** | Signed (confirmed) | Check the Final-1 Claude sessions have entries in `AI Logs/AI logs.xlsx`, which the report says are to be added. |
| **Mid-evaluation feedback** | Only the supervisor's recorded comments exist (confirmed); slide 8 says so | Nothing; do not imply panel-written feedback. |
| **Final project poster** | **Updated:** `poster/FORGE_FYP_Poster_Pixel_v6.psd` plus JPEG, PDF, PNG. Results strip now 0.258 ms, 4,000 layouts solvable, Judge MAE 0.112 | Open the PSD in Photoshop, check the three rasterised number layers, print-check. Handbook asks for the PSD plus a JPEG, 22.5 x 34.5 in, portrait. |
| **Backup demo video** | Does not exist | Record per section 5. |
| **Gameplay screenshots of the Final-1 build** | Only 3 tutorial screenshots (1 Dec) | Capture: Defense Panel with Judge stars and drivers, a calibration floor, an adaptive floor, the Apex Trial, the boss floor, baseline toggles; drop into slides 12 and 18. |
| **Current demo build** | `dist/FORGE.exe` is from 8 Nov; no `dist_dev` build | Export the playtest and the dev presets from tag `v0.3-final1`; test both. |
| **CI evidence** | Not in the folder | A link or screenshot of the latest green GitHub Actions run (also listed in `Final1_Report_TODO.md`). |
| **Test fixes (DEF-20)** | **Done (9 Dec):** `benchmark_inference.gd` now checks 8 outputs; `test_sb3_parity` and `test_sim_v3` read the archived sim-v3 weights (`policy_weights_v3.json`). 23/23 Godot scripts and 204/204 pytest pass; slide 13 updated | Nothing. |
| **Ethics approval status** | Open question to the supervisor | Needed before the 10-participant study; say "to be confirmed" until answered. |
| **Slot logistics** | Unknown | Panel composition, demo time limit, presenting machine, who presents which slide. |
| **Real-player comparison of FORGE vs baselines** | Does not exist (simulation only) | Planned FYP-2 study; do not claim otherwise. |
| **Citations to add if you cite them** | Not in `references.bib` | Hoerl and Kennard 1970 (ridge), Ke et al. 2017 (LightGBM), Schulman et al. 2016 (GAE), Shaker et al. (PCG book, BSP), Csikszentmihalyi 1990 (flow), Hunicke 2005 (DDA). |

---

## 9. Inconsistencies found, to fix before the panel

1. **Status count.** Report Section 7.2 says "14 of 16 Final-1 items are implemented and one is partly done", but Table 7.1 has 13 Implemented, 1 Partly and 2 Moved. The deck uses 13 / 1 / 2. Fix the sentence in the report.
2. **Judge model count.** The 5 Dec report PDF says 16 models; the 6 Dec `rewritten_voice` report and `ml_spike/judge/benchmark/config.json` list 17. The deck uses 17.
3. **Old-formula error.** 0.141 (abstract, uncalibrated) vs 0.120 (Table 8.4, calibrated). The deck shows 0.120 in the chart and 0.141 in a footnote. Say which one you mean.
4. **Exploit-check limit.** 0.249 (Pilot 2 check) vs "about 0.23" (Table 7.2); different Judge MAEs. Say "the limit depends on the Judge's MAE".
5. **Pilot 2 Judge gap.** 0.129 at ship time vs 0.163 when re-checked against the later ridge Judge (report 7.5.9); both pass.
6. **Reward-hacking story.** `CHANGES.md` CR-03 says the agent collapsed to 4 rooms; the report and README say it added rooms. The deck says only that it "gamed the room count". Check git history of `train_ppo_difficulty.py` and correct CR-03. Also `CHANGES.md` (28 Nov) lists judge_w 2.0, pace_w 0.5, which differ from the shipped `pilot2.json` (judge_w 3.0, pace_w 0.3); the shipped values are on the slides.
7. **Roles.** Table 3.3 gives MLP1, Judge and Pilot 2 to Rana Raza; Section 9.3 gives the MLP1 corpus, Pilot 2 and the in-game ridge Judge to Rayan. Agree one version and rehearse who explains which module. Commit counts (48, 25, 22) are uneven, which the Mid-1 rubric treats as a trigger for individual-contribution questions (Form 11); each member must be able to defend any module.
8. **Poster numbers** are older than the report (see section 8).
9. **Stale artefacts:** `release.yml` pins Godot 4.3 (DEF-11); `ai/jh.py` is a 7-output tanh leftover; most UML figures in the report still show the Mid-1 system.
10. **Observation uses total floor time.** The policy was trained that way; the time-per-room fix is planned for FYP-2 (report 10.2.2). Be ready to say so.
11. **Final boss code.** The code map warned (1 Dec 14:11) that `Main.gd` had lost the boss code. The `Main.gd` on the device (modified 2 Dec) contains it (`note_floor_for_final_boss`, `_on_final_boss_requested`), so the demo can use it; run `test_final_boss.gd` before the panel to be sure.
12. **Sound.** The game has no audio yet (TODO.md); the demo plan does not rely on it.


---

## 10. How to build the demo build

Prerequisites: Godot 4.7.2 (the version in `project.godot`) with matching export templates installed (Editor, Manage Export Templates). Target: Windows.

1. Check out the commit you will present and tag it `v0.3-final1` once tests pass.
2. Bump `application/config/version` in `godot_prototype/project.godot` so the build is recognisable on screen.
3. Run the tests first (section 4, beat 7). All should pass (23/23 Godot, 204/204 pytest); DEF-20 is fixed.
4. Playtest build: `godot --headless --path godot_prototype --export-release "Windows Desktop" dist/FORGE.exe`.
5. Dev build (Reveal Exit, Auto-Kill, boss shortcut, `-- --mode=forge|static|bsp`): `godot --headless --path godot_prototype --export-release "Windows Desktop (Dev)" dist_dev/FORGE_dev.exe`.
6. Ship together: the exe, the `.pck` (unless embedded) and the godot-sqlite DLL beside it. Launch and open the Defense Panel; it should show Judge stars, which proves the weight files are inside the pack.
7. Test on a clean Windows account or another PC, offline, fresh profile. If export fails, fall back to the editor: open the project and press F5.
8. `dist/FORGE.exe` in the folder is from 8 Nov and is stale. If a preset name differs, use the one in `export_presets.cfg`.

## 11. Screenshots to take

Dev build, 1920x1080, windowed. Save PNGs in `docs/final1/screens/`.

| # | Shot | Goes to |
|---|---|---|
| 1 | Consent screen | slide 12 |
| 2 | Calibration floor (floor 2 or 3) with HUD | slide 12 |
| 3 | Rating prompt after a floor | slides 7, 12 |
| 4 | Floor 6 with the Defense Panel open: settings, enemy mix, Judge stars and drivers | slides 12, 18 (most important) |
| 5 | Same panel on floor 7 showing changed settings | slide 18 |
| 6 | Apex Trial entry after a clean Floor 5 | slide 12 |
| 7 | Boss announcement and boss floor | slide 12 |
| 8 | Static mode and BSP mode, one each | slide 14 |
| 9 | Terminal with the Godot tests and pytest summary | slide 13 |
| 10 | Latest green GitHub Actions run | slide 13 |
| 11 | Version line of the build | slide 18 and video |

Do not use screenshots from the old Nov build.

## 12. Handbook clauses used (from FYP-Handbook-2026.pdf)

* **Form 4 criteria and maxima:** Poster 10; previous actions 10; implementation, at least 60% of committed work, 25; live demo quality and robustness 15; testing on completed modules 10; design evolution 10; code quality and integration readiness 10; tool/GenAI ownership defence 5; presentation, Q&A and team 5. Timing 15 minutes per group. Decision: Continue as planned, or Continue with required FYP-2 corrections.
* **60% clause:** "At least 60% of committed scope is implemented in a way that is modular, readable, and buildable without the original developer present."
* **Ownership:** "Each member can explain their owned module ... without deferring to the AI tool that helped generate it. The panel may ask any member to show any part of the codebase."
* **Poster:** 22.5 x 34.5 inch, portrait; title and team top-left; goals top-right; plan and deliverables at the bottom; "The original Photoshop/ Corel file of the poster should be submitted along with a jpeg image of the poster."
* **Form 5 (report evaluation, outside presentation time):** report matches demonstrated system 5; requirements and traceability 15; design artefacts with rationale 20; implementation and reproducibility 20; testing evidence 20; R&D continuation and FYP-2 evaluation plan 10; tool/API/GenAI disclosure 10. Decision: Accepted, Corrections required, Major correction required before FYP-2 mid.
* Full extracted text: `handbook_extracted_text.txt`.
