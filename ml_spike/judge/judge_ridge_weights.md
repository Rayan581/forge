# Shipped Judge: ridge regression on player ratings

Trained 2026-11-30T06:05:28Z on 165 rated floors from 6 players (forge_merged_v2.db, forge_telemetry.db). alpha = 3.16.

Prediction (0-1, stars = 1 + 4 x value) = intercept + sum(weight x standardised feature), intercept 0.4667 (= mean rating 2.87 stars).

Leave-one-player-out MAE: ridge 0.112 (0.45 stars), calibrated old formula 0.118 (0.47 stars); ridge better for 3 of 6 players. Spearman ridge 0.78, old formula 0.79.

Caveat: Chosen from a 6-player benchmark. LOPO MAE ridge 0.112 vs calibrated old formula 0.120 (0.03 stars), 95 % intervals overlap; the old formula ranks floors about as well (Spearman 0.79 vs 0.77). Retrain when more players are recorded.

| feature | weight (per SD) | stars per SD | weight (raw units) | mean abs contribution |
|---|---|---|---|---|
| the share of swarmers | +0.0947 | +0.379 | +0.71693 | 0.0750 |
| the share of melee crawlers | -0.0903 | -0.361 | -0.45844 | 0.0688 |
| the share of agile skirmishers | +0.0739 | +0.296 | +0.66385 | 0.0560 |
| enemy health | +0.0725 | +0.290 | +0.00275 | 0.0584 |
| enemy aggro range | +0.0598 | +0.239 | +0.00147 | 0.0375 |
| enemy speed | +0.0481 | +0.192 | +0.00223 | 0.0345 |
| enemy damage | +0.0435 | +0.174 | +0.00530 | 0.0338 |
| hazard density | -0.0385 | -0.154 | -0.19483 | 0.0309 |
| archetype complexity | +0.0355 | +0.142 | +0.18257 | 0.0285 |
| deaths on the previous floor | +0.0342 | +0.137 | +0.05143 | 0.0212 |
| the enemy count scale | -0.0131 | -0.052 | -0.09880 | 0.0076 |
| the share of heavy brutes | -0.0121 | -0.048 | -0.12886 | 0.0085 |
| damage taken on the previous floor | -0.0118 | -0.047 | -0.01209 | 0.0075 |
| the previous floor's pace (s/room) missing | +0.0117 | +0.047 | +0.04209 | nan |
| deaths on the previous floor missing | +0.0117 | +0.047 | +0.04209 | nan |
| damage taken on the previous floor missing | +0.0117 | +0.047 | +0.04209 | nan |
| the previous floor's settings missing | +0.0117 | +0.047 | +0.04209 | nan |
| the previous floor's pace (s/room) | -0.0108 | -0.043 | -0.00038 | 0.0036 |
| the share of ranged pyromancers | -0.0103 | -0.041 | -0.05798 | 0.0077 |
| resource scarcity | +0.0103 | +0.041 | +0.06762 | 0.0078 |
| the number of rooms | -0.0037 | -0.015 | -0.00247 | 0.0029 |
| the previous floor's settings | +0.0033 | +0.013 | +0.00023 | 0.0025 |

Fallback (no model file): clip(a * difficulty_score_v1 / 100 + b, 0, 1), a = 1.3008, b = -0.0546.
