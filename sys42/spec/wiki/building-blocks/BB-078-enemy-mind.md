---
id: BB-078
type: building-block
title: Enemy mind
status: draft
created: 2026-12-25
updated: 2026-12-26
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-040-component-simulation-and-npc-state-machines]]","[[BB-071-place-roles-and-realm-run-entry]]","[[BB-012-combat-and-enemy-spawning]]"]
tags: ["building-block","ai","combat","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-020-give-enemies-a-personality-with-utility-decisions-and-small]]","[[DR-011-use-state-machines-before-complex-npc-planners]]"]
uses: ["[[BB-045-adopted-melee-and-mob-simulation]]"]
location: "src/server/EnemyBrain.luau; src/server/EnemyHost.luau; src/server/EnemyPersonalities.luau; src/server/EnemySenses.luau; src/server/EnemyUtility.luau; src/server/EnemyTactics.luau; src/server/EnemySquad.luau; src/server/EnemyMoves.luau; src/server/EnemyNavigator.luau; src/server/EnemyGeometry.luau; src/server/BehaviorTree.luau; src/server/KnockbackRules.luau; src/client/EldoriaEnemyBarks.client.luau; src/client/EldoriaAttackDirection.client.luau; tests/shared/EnemyMindCases.luau; tests/shared/EnemyWorld.luau"
state: current
superseded-by:
---

# Enemy mind

## Purpose / Responsibility

Decides what every hostile enemy does: whom it notices, which goal it follows, with which blow it attacks, where it stands in its group, which area it defends and which way it patrols. The character of a type or boss is data. It also decides whether and how far a hit pushes an enemy back (knockback). It owns no health, hit or damage; it asks [[BB-045-adopted-melee-and-mob-simulation]] for every blow. The fairness rules of [[DR-020-give-enemies-a-personality-with-utility-decisions-and-small]] bind it.

## Interfaces

`EnemyHost.new(mobs)` returns the brain that the port installs with `Mobs.setBrain`: `adopt(body, mind)`, `step(body)`, `struck(body, player)`, `push(body, from, studs)`, `forget(body, died)`. `push` is the knockback: it slides the body away from the point `from`, at most once a second, never a boss, not during a begun blow, only onto free and even ground in its area. With the Studio-only switch `EldoriaDirectionalMelee` a combo hit can also call `interrupt` (ends the coming blow and holds a hostile enemy for a short timed moment) and force a push within the second; bosses stay immune. The post of an enemy (group, area, round, way) comes from the run layout ([[BB-071-place-roles-and-realm-run-entry]]). Everything but `EnemyHost` is pure and gets its ports injected. The model attributes `Voice`, `Bark` and `BarkStamp` carry what an enemy says to the client, which shows it as a speech bubble.

## Quality / Performance

One step per enemy every 0.2 s, only while its camp exists; at most four path requests at once and 24 waiting. Lune tests simulate whole fights with a fixed seed. Cover from shots (EnemyTactics.cover, port `hides`) is tested with Lune and in Studio with hits by a test script, not arrows. Studio runs (2026-12-25, docs/ENEMY-AI.md) on flat test ground, with obstacles, on real terrain and in a house with three floors; the faults found are corrected. Knockback is Lune-tested only and was not run in Studio. Server cost at full size, large bodies and fun are open.

## Open issues

No ranged enemies, no groups in the sandbox place. All numbers are placeholders until playtests.
