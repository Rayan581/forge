# FORGE Final-1 Report — References Summary (Sorted by Year)

All 38 references from [references.bib](latex/references/references.bib), sorted chronologically by publication year.

| # | Year | Key | Title & Authors | Purpose in Report |
| :-: | :-: | :--- | :--- | :--- |
| 1 | 1990 | `csikszentmihalyi1990flow` | *Flow: The Psychology of Optimal Experience* — Mihaly Csikszentmihalyi | Core psychological basis for FORGE's flow channel and difficulty–skill balance (Ch. 1). |
| 2 | 2009 | `booth2009l4d` | *The AI Systems of Left 4 Dead* — Michael Booth | Commercial Gen 1 pacing director ("AI Director") example in Ch. 1 & Ch. 2. |
| 3 | 2011 | `yannakakis2011experience` | *Experience-Driven Procedural Content Generation* — Georgios N. Yannakakis, Julian Togelius | Theoretical foundation of Experience-Driven PCG (EDPCG) cited in Ch. 1 & Ch. 2. |
| 4 | 2015 | `mnih2015human` | *Human-level Control Through Deep Reinforcement Learning* — Volodymyr Mnih et al. | Baseline **DQN** comparison in Ch. 2 (discrete-only limitation vs. FORGE's 8-D continuous action space). |
| 5 | 2016 | `denisova2016convergence` | *The Convergence of Player Experience Questionnaires* — Alena Denisova, A. Imran Nordin, Paul Cairns | Guides selection of player-experience instruments (IEQ/IMI/GEQ) for the FYP-2 user study. |
| 6 | 2017 | `lundberg2017unified` | *A Unified Approach to Interpreting Model Predictions* — Scott M. Lundberg, Su-In Lee | Defines **SHAP** (Shapley additive explanations), cited for Policy SHAP (Ch. 7). |
| 7 | 2017 | `schulman2017proximal` | *Proximal Policy Optimization Algorithms* — John Schulman et al. | Core RL algorithm (**PPO**) used for FORGE's difficulty/content policy; justified over DQN/SAC in Ch. 2. |
| 8 | 2018 | `haarnoja2018soft` | *Soft Actor-Critic: Off-Policy Maximum Entropy Deep RL with a Stochastic Actor* — Tuomas Haarnoja et al. | Baseline **SAC** comparison in Ch. 2 (off-policy continuous RL trade-offs vs. PPO). |
| 9 | 2018 | `michailidis2018flow` | *Flow and Immersion in Video Games: The Aftermath of a Conceptual Challenge* — Lazaros Michailidis, Emili Balaguer-Ballester, Xun He | Critical review of Flow & immersion concepts for game evaluation (Ch. 2). |
| 10 | 2018 | `yannakakis2018ai` | *Artificial Intelligence and Games* — Georgios N. Yannakakis, Julian Togelius | Core textbook reference for game AI, PCG, and player modeling. |
| 11 | 2019 | `holmgard2019procedural` | *Automated Playtesting with Procedural Personas through MCTS with Evolved Heuristics* — Christoffer Holmgård et al. | Automated playtesting with procedural player personas (reflex/tactics) in Ch. 2. |
| 12 | 2020 | `khalifa2020pcgrl` | *PCGRL: Procedural Content Generation via Reinforcement Learning* — Ahmed Khalifa et al. | Foundational `gym-pcgrl` framework; contrasted as Gen 3 open-loop tile editing vs. FORGE's closed-loop parameterization. |
| 13 | 2020 | `lundberg2020local` | *From Local Explanations to Global Understanding with Explainable AI for Trees* — Scott M. Lundberg et al. | Defines **TreeSHAP**, cited for the LightGBM Judge explanations (Ch. 7). |
| 14 | 2020 | `pfau2020enemy` | *The Enemy Within: Long-Term Motivation Effects of Deep Player Behavior Models for DDA* — Johannes Pfau, Jan David Smeddinck, Rainer Malaka | Studies long-term player motivation and deep player models in DDA (Ch. 2). |
| 15 | 2020 | `tyack2020sdt` | *Self-Determination Theory in HCI Games Research: Current Uses and Open Questions* — Florian Tyack, Elisa D. Mekler | Grounds competence/autonomy measures for the FYP-2 evaluation. |
| 16 | 2021 | `earle2021controllable` | *Learning Controllable Content Generators* — Sam Earle et al. | Controllable PCGRL (designer-specified targets); contrasted with FORGE's automatic player-adaptive targets. |
| 17 | 2021 | `earle2021illuminating` | *Illuminating Diverse Neural Cellular Automata for Level Generation* — Sam Earle et al. | Quality-diversity / diversity-preserving level generation literature in Ch. 2. |
| 18 | 2021 | `shu2021edrl` | *Experience-Driven PCG via Reinforcement Learning: A Super Mario Bros Study* — Tianye Shu, Jialin Liu, Georgios N. Yannakakis | Player-adaptive / experience-driven PCGRL (EDRL) benchmark in Ch. 2. |
| 19 | 2022 | `sestini2024automated` | *CCPT: Automatic Gameplay Testing and Validation with Curiosity-Conditioned Proximal Trajectories* — Alessandro Sestini et al. | Automated RL gameplay validation & CI solvability testing precedent in Ch. 2. |
| 20 | 2022 | `wang2022oparl` | *Online Game Level Generation from Music* — Ziqi Wang, Jialin Liu | Online adaptive PCGRL (OPARL) comparison in Ch. 2. |
| 21 | 2023 | `chrysafiadi2023fuzzy` | *Fuzzy-Based Dynamic Difficulty Adjustment of an Educational 3D-Game* — Konstantina Chrysafiadi, Margaritis Kamitsios, Maria Virvou | Gen 2 statistical/fuzzy-logic DDA baseline in Ch. 2. |
| 22 | 2023 | `rahim2023continuous` | *Continuous Reinforcement Learning-based DDA in a Visual Working Memory Game* — Masoud Rahim et al. | Continuous-action RL for DDA, compared in Ch. 2. |
| 23 | 2024 | `adkins2024sensitivity` | *A Method for Evaluating Hyperparameter Sensitivity in Reinforcement Learning* — Jacob Adkins, Michael Bowling, Adam White | Motivates the PPO hyperparameter sweep and sensitivity analysis (Ch. 2 & Ch. 8). |
| 24 | 2024 | `earle2024pcgrlplus` | *Scaling, Control and Generalization in Reinforcement Learning Level Generators* — Sam Earle, Zehua Jiang, Julian Togelius | Recent PCGRL+ scaling & generalization methods reviewed in Ch. 2. |
| 25 | 2024 | `fisher2024exploring` | *Exploring Dynamic Difficulty Adjustment Methods for Video Games* — Nicholas Fisher, Arun K. Kulshreshth | Compares heuristic, statistical, and ML/RL DDA methods in Ch. 2. |
| 26 | 2024 | `fuchs2024personalized` | *Personalized Dynamic Difficulty Adjustment — Imitation Learning Meets Reinforcement Learning* — Ronja Fuchs, Robin Gieseke, Alexander Dockhorn | Personalized imitation + RL DDA work reviewed in Ch. 2. |
| 27 | 2024 | `gallotta2024llmsurvey` | *Large Language Models and Games: A Survey and Roadmap* — Roberto Gallotta et al. | Broader game AI / PCG landscape survey in Ch. 2. |
| 28 | 2024 | `godotrl` | *Godot RL Agents (`godot-rl`): Deep RL for the Godot Game Engine* — Godot RL Agents contributors | Contrasts ONNX/external-runtime Godot RL setups with FORGE's zero-dependency GDScript JSON inference. |
| 29 | 2024 | `li2025measuring` | *Measuring Diversity of Game Scenarios* — Yuchen Li et al. | Defines diversity metrics used to evaluate dungeon layout variety (Ch. 8). |
| 30 | 2024 | `mortazavi2024dda` | *Dynamic Difficulty Adjustment Approaches in Video Games: A Systematic Literature Review* — Fatemeh Mortazavi, Hadi Moradi, Abdol-Hossein Vahabie | Modern systematic review framing DDA generations and gaps in Ch. 2 (and *Resident Evil 4* DDA). |
| 31 | 2024 | `rupp2024gpcgrl` | *G-PCGRL: Procedural Graph Data Generation via Reinforcement Learning* — Florian Rupp, Kai Eckert | Graph-based PCGRL comparison for dungeon/room-graph topology. |
| 32 | 2025 | `cafri2025eeg` | *Dynamic Difficulty Adjustment With Brain Waves as a Tool for Optimizing Engagement* — Nir Cafri | Physiological (EEG) DDA comparison — contrasted with FORGE's non-intrusive gameplay telemetry. |
| 33 | 2025 | `romeo2025ntrl` | *NTRL: Encounter Generation via RL for DDA in Dungeons & Dragons* — Carlo Romeo, Andrew D. Bagdanov | Closest RL encounter-generation DDA baseline (`NTRL`), compared against FORGE in Ch. 2. |
| 34 | 2025 | `yu2025rewardmodels` | *Reward Models in Deep Reinforcement Learning: A Survey* — Rui Yu et al. | Grounds the learned **Judge** reward model and reward-hacking / exploit checks in `sim-v4` (Ch. 2). |
| 35 | 2026 | `bazzaz2026imitation` | *Playing the Imitation Game: How Perceived Generated Content Shapes Player Experience* — Mahsa Bazzaz, Seth Cooper | Examines how player perception of generated content affects experience (supports FYP-2 user study framing). |
| 36 | 2026 | `bouftini2026ppo` | *Proximal Policy Optimization Suffices for On-Policy Reinforcement Learning* — Rayane Bouftini, Mohammed Benzaouia | Supports tuning interacting PPO hyperparameters (`learning_rate`, `clip_range`, `ent_coef`, `n_epochs`) in Ch. 2 & Ch. 8. |
| 37 | 2026 | `lopes2026affect` | *Closing the Loop in Affect-Driven Game Adaptation: A Systematic Review* — Phil Lopes, Nuno Fachada, Micaela Fonseca | Frames closed-loop adaptation and challenges of real-player feedback loops (Ch. 2). |
| 38 | 2026 | `yuan2026mopcgrl` | *MOPCGRL: Multi-Objective Procedural Content Generation via Reinforcement Learning* — Yi Yuan et al. | Multi-objective PCGRL background (balancing competing generation objectives). |
