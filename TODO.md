# FORGE Project — Action Items & Status

## Completed Items
- [x] Replace all placeholders in `FORGE_Proposal.md` (team members, supervisor, date, WBS assignments)
- [x] Harmonize reward function in §5.5.2 with `train_ppo_difficulty.py` code
- [x] Align action space dimensions (Gate 1: 7-dim POC vs Gate 3: 8-dim committed deliverable)
- [x] Remove `gym-pcgrl` fork references across document and classify custom `DungeonDifficultyEnv`
- [x] Remove FastAPI / REST microservice references and reflect embedded GDScript neural runtime
- [x] Reframe player profile narrative (rolling observation deltas at Gate 1, EMA profile vector at Gate 3)
- [x] Add honest framing for SHAP feature attribution (Gate 1 weighted linear proxy vs Gate 4 regressor SHAP)
- [x] Correct telemetry format (§5.7 JSON prototype, SQLite at Gate 3)
- [x] Add exploration percentage metric to telemetry specifications
- [x] Add formal functional requirements (FR-01 to FR-07 in §4.3.2)
- [x] Add measurable non-functional requirements (NFR-01 to NFR-06 in §4.3.3 and §5.6)
- [x] Add AI-resilience diagnostic and Prior FYP structural overlap audit in §4.1
- [x] Standardize UAT protocol to 10 participants, single-blind counterbalanced within-subjects design
- [x] Fix gate numbering in §6.1 and Gantt schedule
- [x] Cite Reference [9] in §2.1
- [x] Add Professional, Societal & Ethical Compliance section (§8.4)
- [x] Create `CHANGES.md` change control register
- [x] Add fixed set of 3–5 placement calibration maps in Godot prototype (`godot_prototype/`)
- [x] Migrate `TelemetryLogger.gd` from JSON to embedded SQLite
- [x] Implement remaining 4 enemy archetypes and activate 8th action dimension (`archetype_complexity`)
- [x] Enemy types
- [x] sqlite migration
- [x] - No need to set all the tiles of a room with an item with the corresponding matching tile, i.e., healing type tile with a healing item. Currently if there is an item (let's say healing item) in a room, all the tiles in that room are healing type tiles. We don't need to set the tiles for each that specific item. Similarly with the finish portal room, all the tiles are purple, no need to do that. 
- [x] The finish room shouldn't be placed closer to the starting room.
- [x] The sizes of the rooms should be dynamic, not static so that there is more diversity in the map generation.
- [x] I have downloaded assets for the game. See the assets and use the appropriate for everything including the characters, rooms, tiles, walls, items, etc. The character sprite have animations, so make sure to incorporate them. I want to use enemy-skeleton1 sprites from the Enemy_Animations_Set/ for the main character. Use one of the skeletons from the 2D Pixel Dungeon Asset Pack/Character_animation/monsters_idle for the crawlers and maybe priests for the pyromancer.
- [x] For the enemy types that you'll be adding now, search and download appropriate pixel art sprites for them from the internet. 

## Upcoming Implementation Milestones (Gate 2 & 3)
- [x] Calculating difficulty and skill level

## To implement for final FYP 1
- [x] Fix the simulator and retrain PPO

# Supervisor Meeting
- 16/10/2026 - Planning out the next milestones for the final evaluation.
- 18/11/2026 - [x] Show a consent screen after the user clicks on the Play button. If the user wants to record this session, show the level difficulty screen only then. 
- 25/11/2026 - [x] Train the judge and improved ppo model and show on Friday.
- 30/11/2026 - [x] Have a goal (if the player achieves a set number of difficulty, the final boss arrives), generate a file with paths to everything, every formula or thing in which file.
    - [x] change the environment of the game visually,  
    - [x] Include every formula, expected questions by the panel at the end after the thankyou slide. 

# Off the Head
- [x] Show controls while playing the game on the level like tutorial controls. 
- [ ] Have doors between some rooms and the key should be in one of the rooms in chest. That chest can also contain credits once we implement the credits and items system. 
- [x] Don't show the map overlay, as it helps the player a little too much. 
- [x] The difficulty isn't very well tuned and trained. 
- [x] Sometimes the enemies from the final room may wander and go outside the room. As it is necessary to kill all the enemies in the final room to open the finish portal, it might be hectic and confusing. 
- [x] Even though the apex has high health and damage, it is very easy to beat him. Just dodge his attacks and attack him afterwards.
- [x] Add sound to the game. 

# ChatGPT's suggestions
- Improve the gameplay first
    - Better melee combat
        - Directional attack animations.
        - Hit-stop on successful hits.
        - Impact particles.
        - Knockback and enemy hit reactions.
    - Better dodge mechanics
        - Visible dodge trail.
        - Clear invincibility feedback.
        - Enemy attacks that can be dodged.
        - More deliberate cooldown and timing.
    - Combat feedback
        - Damage flashes.
        - Screen shake.
        - Floating damage numbers.
        - Death animations and sound effects.
    - Enemy attack patterns
        - Telegraph before attacks.
        - Different attack ranges.
        - Recovery windows.
        - More distinct archetype behaviors.
- Make enemy composition depend on dungeon difficulty and room type, not just enemy count.
- Your random-walk generator creates connected rooms, but connectivity alone doesn't guarantee interesting level design. I'd add a room-generation system with reusable templates.
    - Room types I'd introduce:
        - Combat arena: waves of enemies, limited escape routes.
        - Treasure room: rewards, optional risk.
        - Trap room: environmental hazards and movement challenges.
        - Elite room: stronger enemies with better rewards.
        - Rest room: healing or resource recovery.
        - Challenge room: optional encounter with a special condition.
- Guarantee a minimum path length.
- Introduce optional branches.
- Add loops so the dungeon isn't always a simple branching tree.
- Control how frequently special rooms appear.
- Make room placement respect difficulty and pacing.
- Currently, your documented observations include completion time, deaths, damage taken, enemy stats, hazard density, room count and floor depth. Consider adding:
    - New metric	What it reveals
    - Dodge success rate	Whether the player understands enemy attacks
    - Attack accuracy	Whether the player is landing attacks
    - Damage dealt per minute	Combat effectiveness
    - Health remaining at floor end	How much pressure the player experienced
    - Healing utilization	Whether resource scarcity is appropriate
    - Damage avoided	Defensive skill
    - Exploration percentage	Whether the player explores optional areas
- Research caution: distinguish a player's mechanical skill from their playstyle. A player who takes their time exploring shouldn't automatically be classified as less skilled.

- Give FORGE a proper visual identity
Your assets are already pixel-art oriented, so I'd lean into that rather than introducing realistic 3D assets or a completely different art direction.
Specific improvements:
    Environment
        - Multiple wall and floor variants.
        - Decorative props like barrels, bones, chains and torches.
        - Animated environmental objects.
        - More deliberate room-specific color palettes.
    Lighting and atmosphere
        - Animated torch lights.
        - Subtle ambient lighting.
        - Glowing portals.
        - Particles around magical objects.
        - Darker corners and environmental shadows.
    Animations
        - Idle, walking and attack animations for all enemies.
        - Enemy hit and death animations.
        - Chest-opening animations.
        - Portal activation animations.
    Audio
        - Different sounds for each weapon and enemy.
        - Footsteps.
        - Ambient dungeon sounds.
        - Room-clear feedback.
        - Floor transition effects.
- Improve the UI and player experience

## FORGE improvement roadmap
1. Phase 1: Combat polish
   - Hit-stop, knockback and screen shake.
   - Enemy attack telegraphs.
   - Better attack and dodge animations.
   - Sound effects and combat feedback.
   Start here
2. Phase 2: Dungeon variety
   - Room templates and modifiers.
   - Branching paths and loops.
   - Better room placement.
   - More interesting enemy compositions.
3. Phase 3: Progression
   - Credits and inventory.
   - Chests, keys and locked doors.
   - Equipment and upgrades.
   - Meaningful rewards for optional rooms.
4. Phase 4: Visual and audio polish
   - Consistent lighting and color palettes.
   - Environmental animations.
   - Better menus and HUD.
   - Music and ambient audio.
5. Phase 5: RL improvements
   - Additional telemetry metrics.
   - Player skill and playstyle profiling.
   - Smoother difficulty transitions.
   - More rigorous policy evaluation.
6. Phase 6: Research-ready release
   - Consent and recording workflow.
   - Playtesting with actual participants.
   - PPO vs baseline comparisons.
   - Final performance and usability testing.

# Useful github repos
- https://github.com/bgrenat/godot-game-dev-studio.git
- https://github.com/Coding-Solo/godot-mcp.git
- https://github.com/setcodes/gamedev-skills.git
- https://github.com/grndctrl/godot-skills.git

# Gemini suggestions to improvements
## PPO
### How to Improve the Implementation

Because your policy must infer hidden latent traits (`skill`, `reflex`, `tactics`) from partial observations while adapting to a learned `sim-v4` environment, several targeted upgrades can significantly improve generalization and stability:

#### 1. Add Temporal Memory to Solve Partial Observability

* **The Bottleneck:** A feedforward `MLP [64, 64]` only sees the current step's 8 observations. Inferring a player's `reflex` or `tactics` from a single frame is noisy and ambiguous.
* **The Fix:**
* **Option A (Recurrent Policy):** Replace or augment the MLP with a small **GRU or LSTM layer** (e.g., `MLP [64] -> GRU [64]`) so the hidden state acts as an online belief state (latent embedding) of the player's playstyle across rooms.
* **Option B (Frame Stacking):** If you want to keep a pure MLP for fast inference, stack the last $k$ (e.g., $k = 4$ or $8$) observation vectors plus the previous actions taken ($8 \times k$ inputs).



#### 2. Use Asymmetric Actor-Critic During Training (Sim v1–v3)

* **The Bottleneck:** In standard PPO, if the Critic (Value network) also only sees the 8 observations, value estimation suffers from high variance because it doesn't know the hidden player traits driving the reward.
* **The Fix:** In `make_model`, decouple the Actor and Critic architectures (`share_features_extractor=False` in Stable-Baselines3, or separate networks in custom PyTorch):
* **Actor ($\pi_\theta$):** Takes only the **8 deployable observations**.
* **Critic ($V_\phi$):** Takes the **8 observations + the 3 hidden traits** (`skill`, `reflex`, `tactics`) during simulation training. Since the Critic is discarded at deployment, this gives cleaner advantage estimates without leaking privileged info at test time.



#### 3. Fix Exploration & Horizon Hyperparameters

* **Prevent Premature Convergence (`ent_coef`):** Setting `entropy coefficient = 0` from step 0 often causes PPO to collapse onto a narrow, safe level-generation template early in training. Use a small positive coefficient (e.g., `0.01`) or anneal it from `0.01` to `0.0` alongside the learning rate.
* **Tune $\gamma$ to Match Episode Length:** With $\gamma = 0.9$, rewards 15–20 rooms into the future are discounted by $0.9^{20} \approx 0.12$ (almost ignored). If a run/dungeon spans 15–30 rooms and pacing matters across the whole run, raise $\gamma$ to `0.95`–`0.98`. Keep `0.9` only if each room is treated as a nearly independent bandit/short-horizon decision.
* **Normalize Observations & Rewards:** Ensure running mean/std normalization (`VecNormalize`) is active, especially when transitioning from hand-crafted reward scales to the `sim-v4` Judge reward, whose output magnitude may shift gradient norms.

#### 4. Harden `sim-v4` & The Judge Against Reward Hacking

* **Prevent Out-of-Distribution (OOD) Exploitation:** When a learned neural "Judge" replaces explicit rules in `sim-v4`, the RL policy will inevitably find adversarial level configurations (e.g., impossible geometry or degenerate enemy spam) that exploit blind spots in the Judge.
* **The Fix:**
* **Judge Ensemble:** Train 3–5 Judge models on different bootstraps of your human dataset. Use the **mean minus standard deviation** ($\mu - \beta \sigma$) of their predictions as the reward so the policy is penalized for generating OOD levels where the Judges disagree.
* **Hard Structural Constraints / Action Masking:** Keep deterministic validity checks (reachability, minimum cover, valid spawn bounds) as hard action masks or strict penalties outside the learned Judge.
* **Domain Randomization:** Even in `sim-v4`, inject slight noise or temperature scaling into the learned player model's action sampling so the generator adapts to noisy human execution rather than overfitting to the deterministic mode of the player model.



#### 5. Upgrade Model Selection (Beyond 3 Seeds)

* Selecting the best of 3 seeds by raw validation reward can pick a lucky seed that overfit the validation distribution.
* **The Fix:** Train across **5+ seeds** and evaluate the validation set across **stratified player archetypes** (e.g., low-skill/cautious vs. high-skill/aggressive) to ensure the shipped policy maximizes *worst-case* or *balanced* personalization rather than just average reward.

## Hyperparameter Sweep
Based directly on your findings in Section 8.4.4, here are four concrete engineering improvements for your `FYP-2` retrain:

1. **Adopt $\gamma = 0.8$ + 2M Steps (and Add Cosine LR Decay):**
* Use `gamma=0.8` and `total_timesteps=2_000_000` as your new baseline in `make_model`.
* Because `ent_coef=0.01` hurt slightly at 1M steps (`-0.353`)—likely because constant entropy prevented fine-tuning near convergence—use a **linearly decaying `ent_coef**` (e.g., `0.005` $\rightarrow$ `0.0`) or keep `ent_coef=0.0` while decaying the learning rate to `1e-5` over the 2M steps to stabilize late-stage training.


2. **Prevent Action Saturation Directly in the Policy / Loss:**
* Instead of just checking post-hoc whether saturation crosses `30%`, penalize extreme action magnitudes directly or bound the action distribution cleanly:
* If using SB3's `DiagGaussianDistribution` (`MLP [64, 64]` with `tanh`), actions near $\pm 1.0$ happen when the policy mean $\mu$ grows huge or `log_std` shrinks too fast.
* **Fix:** Add a small **action-magnitude regularization penalty** ($-\alpha \Vert{}a\Vert{}^2$, e.g., $\alpha = 0.005$) to the reward or policy loss, or clamp `log_std` (`log_std_init=-0.5` with a minimum floor) so the generator preserves smooth, graduated difficulty adjustments even at 2M+ steps.




3. **Pair the New `time-per-room` Input (Chapter 10) with Frame Stacking or GRU:**
* You noted that `FYP-2` will add a **`time-per-room` input** (a strong behavioral proxy for player `skill` and `reflex`).
* Because single-floor room times fluctuate randomly, feed a **short history window (e.g., `VecFrameStack(n_stack=3)` or `4`)** of observations into your `[64, 64]` MLP. With $\gamma = 0.8$, a 3-floor history window matches the policy's effective planning horizon without needing heavy recurrent tuning.


4. **Test Interactions via Multi-Seed Grid / Bayesian Search (Fixing the OFAT Limit):**
* One-factor-at-a-time (OFAT) sweeps miss interactions—for instance, `gamma=0.8` + `n_epochs=15` + `action_penalty` might outperform changing `gamma` alone.
* For your final `FYP-2` model, run **3–5 seeds** (up from 2) on your top 2–3 combined candidates and select the checkpoint using a **composite score** (Validation Reward minus an Action Saturation penalty) so you don't accidentally pick a seed sitting at `29%` saturation.
