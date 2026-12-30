---
id: "DR-020"
type: "decision-record"
title: "Give enemies a personality with utility decisions and small behaviour trees"
status: "draft"
created: "2026-12-25"
updated: "2026-12-25"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[DR-011-use-state-machines-before-complex-npc-planners]]","[[BB-078-enemy-mind]]","[[FR-002-explore-connected-fantasy-regions]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
tags: ["decision-record","ai"]
aliases: ["ADR-0026"]
kind: "architecture"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
---

# ADR 0026: Give enemies a personality with utility decisions and small behaviour trees

**Status:** Proposed, implemented in the same change. The direction (utility decisions, behaviour trees, a group coordinator, no GOAP), and personality and fairness as its two principles, are the owner's choice (chat, 2026-12-25). Tested with Lune, and once in Studio on flat test ground (2026-12-25, results in ENEMY-AI.md); three faults found there are corrected, the corrections are tested with Lune only. All numbers are placeholders until playtests.

## Context

Every hostile enemy did the same: walk straight at the nearest player in range, hit on cooldown, run home. It had no way around an obstacle, no area to defend, no patrol, no comrades. The owner wants fights that are exciting and not scripted, enemies that differ in character, bosses that differ from ordinary enemies, groups that attack in formation, bandits that patrol and guard roads, and he wants it to stay fair.

[ADR 0013](https://github.com/RobWin/eldoria/blob/main/docs/adr/0013-use-state-machines-before-complex-npc-planners.md) asks for state machines first and for behaviour trees only with evidence. The evidence is the number of combinations: ten goals, six ways to hit, four formations, three phases per boss and 14 enemy types. As one table of legal transitions that is a rule for almost every pair; and one fixed priority order is exactly what makes all enemies act alike.

## Decision drivers

FR-002, FR-032; QR-014 (reproducible tests), QR-017, QR-022 (release resources), QR-024 (bounded simulation work). Issues [#1](https://github.com/RobWin/eldoria/issues/1), [#40](https://github.com/RobWin/eldoria/issues/40), playtest [#184](https://github.com/RobWin/eldoria/issues/184).

## Principles

These two bind every later change to enemies.

1. **Personality.** Enemies in the same situation do not all act alike. The character of a type is data (`EnemyPersonalities`), never a branch in the code. A new type needs a personality, not a new mind.
2. **Fairness.** An enemy wins through behaviour, not through knowledge or numbers the player cannot see:
   - It acts only on what it has seen, heard, been told or been hit by. It never reads health, inventory or input of a player.
   - It needs time to react. Seen from afar, from the side or while sneaking, a player has longer. A crouched player the enemy does not know yet is seen only within a fraction of its sight and near ranges (docs/ENEMY-AI.md, Sneaking).
   - Every blow is announced at least 0.3 s ahead and leaves the enemy open afterwards. This holds for bosses too.
   - Of ordinary enemies at most two attack the same player at a time, three while a boss rallies them. A boss may always attack.
   - A blow hits only what is in front of the enemy: 60 degrees to each side, a sweep the half circle. It turns with its target during the wind-up, so getting behind it takes speed.
   - A charge runs at a fixed spot and does not turn, so stepping aside avoids it.
   - The alarm is a shout of 1.1 s. Whoever kills the scout before it ends has not been noticed by the camp.
   - What an enemy says is true: it calls out what it is about to do.

## Decision

| Layer | Module in `src/server` | Job |
| --- | --- | --- |
| Senses | `EnemySenses` | What this enemy believes about each player, and how sure it is |
| Decision | `EnemyUtility` | Scores each goal from the situation and the personality; some persistence, some whim |
| Execution | `EnemyTactics` on `BehaviorTree` | One small tree per goal, cancelled cleanly at any time |
| Group | `EnemySquad` | Turns to attack, places in the formation, column of a patrol |
| Movement | `EnemyNavigator` | Straight on if the way is clear, else a path; notices being stuck, waits longer after each failure |
| Mind | `EnemyBrain` | Joins the above per enemy; alarm, area, boss phases |
| Engine | `EnemyHost` | The only module that touches Roblox: rays, `PathfindingService` (at most 4 at once), `MoveTo` |

- Everything except `EnemyHost` is pure and gets clock and random numbers injected ([ADR 0015](https://github.com/RobWin/eldoria/blob/main/docs/adr/0015-use-deterministic-gameplay-tests-and-isolated-engine-verification.md)). `EnemyWorld` in the tests plays whole fights with a fixed seed.
- `SurvivorCore/systems/Mobs.luau` stays the only owner of body, wind-up, hit, damage and death ([ADR 0017](https://github.com/RobWin/eldoria/blob/main/docs/adr/0017-survivorcore-adopted-as-eldoria-code.md)). The mind asks for a blow through `Mobs.strike`; range, cooldown and hit are still decided there. Its own chase-and-hit loop for hostile mobs is removed, so there is one enemy AI, not two. Passive and neutral mobs are unchanged.
- If the mind cannot be installed, the server start stops, as with a failing combat start.

ADR 0013 stays valid for expedition outcomes and for everything that a state machine covers. For hostile enemies this ADR answers its open question about behaviour trees; its ban on GOAP, LLM and general planners stands.

## Alternatives considered

- **[Arbor](https://github.com/Axp3cter/Arbor) 2.1.0** (behaviour trees, MIT): not adopted. Checked at commit `dd760ff` on 2026-12-25 by running its own test suite with Lune: 175 of 181 passed; the other 6 are the event leaves, which need `Instance.new`, missing in the small Roblox stand-in used for the run. The code is typed and cancels cleanly. Against it: `os.clock` and `math.random` are fixed inside cooldown, timeout and random, so a fight cannot be replayed in a test; all 25 commits date from 18 to 23 March 2026 by one author, with none since; its CI does not run its tests; there is no licence file, only a mention in README and manifests; and it would be the project's first runtime package. The part needed here is about 120 lines.
- **BTreesV5**: tied to its editor plugin, last release 2022.
- **SimplePath, NoobPath**: wrap one path of one character. The straight way first, the shared limit on path requests and the tests with a fake clock would still be ours.
- **State machine only (ADR 0013)**: see context.
- **GOAP or a planner**: plans over many steps, which a fight of a few seconds does not need; hard to predict, hard to test and hard to keep fair. Not now, by the owner's decision.
- **LLM-driven enemies**: too slow for a fight, costs per request, not testable.

## Consequences

- An enemy type or boss is changed by editing data; a new goal needs a score and a tree.
- Enemies think five times a second while their camp exists; camps exist only near players. The cost on a live server is not measured yet.
- Scores are harder to read than a transition table. `brain.agentOf(body)` shows goal and beliefs of one enemy; the tests describe behaviour rather than scores.
- Goals: duty, investigate, search, hold, strike, circle, flank, withdraw, flee and cover. Cover applies when a player hits an enemy from where it cannot fight back (a place without a way, or beyond its area): the group looks for a place the shooter cannot see and waits there; the host answers `hides` with rays. Every enemy type does it, also those that never retreat.
- Not built: enemies that shoot, enemies that fight each other, groups in the Greenvale sandbox (each enemy there is on its own).

## Verification

`tests/shared/EnemyMindCases.luau` covers trees, senses, decisions, groups, way finding, patrol, alarm, guarded area and boss phases, and the fairness rules above in simulated fights. `RealmPlanCases` and `RealmLayoutCases` cover areas, rounds and patrol markers. Open until seen in Studio: animations with the new moves, turning while circling, quality of real paths, server cost, and whether it is fun. Steps: [ENEMY-AI.md](https://github.com/RobWin/eldoria/blob/main/docs/ENEMY-AI.md#check-in-studio).

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0026-give-enemies-a-personality-with-utility-decisions-and-small-behaviour-trees.md)
