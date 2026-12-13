# FORGE FYP-1 Final: speaker script (Arcade deck)

Main talk = slides 1-38, about 750 words: 5 to 6 minutes at 130-150 words per minute, plus time to click. Slides 39-79 are Appendix A (one formula per slide), 80-110 are Appendix B (30 panel questions; each answer is also in that slide's notes).

**Slide 1: FORGE**

> We are Rayan Ahmed, Rana Raza Ahmed and Uwaid Munir, supervised by Ms. Mehreen Javaid. FORGE is a dungeon game that uses reinforcement learning to set each new floor's difficulty for the player.

**Slide 2: STAGE SELECT**

> We follow the committee's list, then the live demo. Formulas and expected questions are after Thank You.

**Slide 3: PROJECT POSTER**

> Our updated poster. One message: a dungeon generator that learns each player from live telemetry. Its results strip now carries the Final-1 numbers you will see on our slides.

**Slide 4: THE PROBLEM**

> Generators build for an average player, and most adaptive systems turn one knob. Our question: can a learned policy set many settings per floor, for this player, and explain why?

**Slide 5: OUR ANSWER: FORGE**

> FORGE adapts after every floor, sets eight settings at once, explains itself through a Judge, and runs inside the game.

**Slide 6: THE CLOSED LOOP**

> Play a floor, measure time, deaths and damage, turn them into eight numbers, the policy picks eight settings, the generator builds the next floor. Floors one to five calibrate.

**Slide 7: WHAT THE POLICY SEES AND SETS**

> Eight inputs about the last floor and current settings; eight outputs: enemy stats, hazards, healing, room count, and the enemy-mix dial.

**Slide 8: FINAL-1 ARCHITECTURE**

> Final-1 added four learned parts. Ratings and telemetry train MLP1 and the Judge; together they form a simulator where PPO trains. A policy ships only if it passes the exploit check.

**Slide 9: PLAYER MODEL MLP1**

> MLP1 predicts how a player will do on a floor. It wins on damage only, so we call it a pilot calibration on six players.

**Slide 10: THE JUDGE: LEARNED FROM PLAYERS**

> The committee asked for an empirical Judge. Across 17 models, leaving each player out, ridge scores 0.112, about half a star. The calibrated old formula is close, at 0.120, and we say so.

**Slide 11: WHAT DRIVES FELT DIFFICULTY**

> What players felt as hard: more Swarmers, Skirmishers, enemy health and aggro. More Crawlers felt easier.

**Slide 12: THE REWARD**

> The Mid-1 comment asked for a better reward. The Judge term leads, deaths cost one each, and pace is measured per room.

**Slide 13: THE EXPLOIT CHECK**

> A learned Judge can be gamed. One retrain did exactly that, and the exploit check rejected it. Pilot 2 passed and ships.

**Slide 14: THE POLICY RUNS IN THE GAME**

> The policy runs in our own GDScript at 0.258 milliseconds and matches Stable-Baselines3. Without the weights file, a fallback keeps the game playable.

**Slide 15: MID-1 FEEDBACK**

> Mid-1 feedback from our supervisor: recent literature, a better reward, understanding the final function, hyperparameter tuning, and outdated references.

**Slide 16: ACTIONS TAKEN ON MID-1 FEEDBACK**

> Each comment is closed with evidence: new literature, the Judge-led reward, a term-by-term explanation, a PPO sweep, and updated references.

**Slide 17: PROPOSAL DIRECTIVES**

> Of the ten proposal directives, seven are done; three need FYP-2's shop or user study.

**Slide 18: SUPERVISOR REQUESTS**

> Supervisor requests: four done, two open for FYP-2, and the formulas and questions are in this deck.

**Slide 19: FORM 10: PANEL ACTION REGISTER**

> Form 10 holds 23 actions: 17 done, 4 partly, 2 open. The panel-status column is for you to complete today.

**Slide 20: ITERATION PLAN**

> Five gates over two semesters. We are closing Gate 3.

**Slide 21: FINAL-1 PLAN VS ACTUAL**

> All Final-1 items landed except the shop, about four weeks late, because the new ML architecture was the critical path.

**Slide 22: CURRENT ITERATION: SCOPE**

> 13 of 16 items are implemented, which means code, in the demo build, with an automated test. That is 81 percent, above the 60 percent gate.

**Slide 23: WHAT IS PLAYABLE TODAY**

> Consent every run, a tutorial, five calibration floors, then the policy builds every floor, with an optional rating after each.

**Slide 24: FIVE ENEMY ARCHETYPES**

> The policy's richest lever is this enemy mix of five types.

**Slide 25: APEX TRIAL AND FINAL BOSS**

> A clean Floor 5 unlocks the Apex Trial; two hard floors in a row summon the boss. The boss floor writes no data.

**Slide 26: TESTING**

> 22 of 23 Godot scripts and 199 of 204 Python tests pass. The failures are stale assertions, logged as DEF-20.

**Slide 27: PERFORMANCE AND VALIDITY**

> 0.258 milliseconds per decision, 9.2 millisecond p95 frame time, and every generated layout solvable.

**Slide 28: RESULTS AGAINST BASELINES**

> In simulation FORGE beats BSP on fit and pace error. These are simulated players, so the human study stays in FYP-2.

**Slide 29: LAYOUT VARIETY**

> FORGE layouts are more varied than BSP, and all are solvable.

**Slide 30: HONEST LIMITS**

> Six players means pilots only, and our main open problem is adapting strongly without gaming a weak Judge.

**Slide 31: FYP-2 PLAN**

> FYP-2: shop, more players, retraining, the visual change, then a ten-person study against both baselines.

**Slide 32: TEAM AND OWNERSHIP**

> Rayan owns engine and gameplay, Rana Raza the ML and generation, Uwaid telemetry, CI and evaluation. Any of us can explain any module.

**Slide 33: FORM 13: TOOLS AND LIBRARIES**

> Form 13: these are support tools, each with what we added and how we checked it.

**Slide 34: FORM 13: GENAI USE**

> We used generative AI as core-assist and disclose it. The team made every decision, and the declaration is signed.

**Slide 35: FORM 4: WHERE IS THE EVIDENCE**

> This deck maps to every Form 4 criterion. Form 5 is covered by the report.

**Slide 36: LIVE DEMO**

> Now the live demo, in five beats.

**Slide 37: BACKUP DEMO VIDEO**

> If the live build fails, we switch to the recorded backup of the same beats.

**Slide 38: THANK YOU**

> Thank you. We are happy to take questions.
