---
id: "DR-007"
type: "decision-record"
title: "Use a shared lightweight ability and effect model"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-022-learn-select-and-cast-spells]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-047-select-a-bounded-loadout-of-learned-spells]]","[[FR-048-consume-spell-resources-only-on-accepted-casts]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-016-responsive-combat-feedback]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]"]
tags: ["decision-record","magic"]
aliases: ["ADR-0009"]
kind: "architecture"
drivers: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-022-learn-select-and-cast-spells]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-047-select-a-bounded-loadout-of-learned-spells]]","[[FR-048-consume-spell-resources-only-on-accepted-casts]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-016-responsive-combat-feedback]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]"]
---

# ADR 0009: Use a shared lightweight ability and effect model

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Melee, ranged, magic and NPC abilities share costs, eligibility, timing and effects.

## Decision drivers

FR-006, FR-022, FR-030, FR-031, FR-032, FR-047, FR-048; QR-005, QR-016, QR-021, QR-023. See linked delivery issues [#9](https://github.com/RobWin/eldoria/issues/9), [#31](https://github.com/RobWin/eldoria/issues/31), [#33](https://github.com/RobWin/eldoria/issues/33), [#34](https://github.com/RobWin/eldoria/issues/34), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Model attributes, ability definitions, activation intent, preconditions, costs, cooldowns, effects and tags as common concepts inspired by Unreal GAS, not an Unreal port. Distinguish accepted activation, active execution and resolved hit. Commit finite-use costs once at the documented acceptance boundary; rejection consumes nothing. Server validates targets and effects; visual feedback may be predicted. Explicit cancellation/refund policy for interrupted casts; projectiles resolve hits at most once per configured target policy. Start with one attack and one spell, reusing SurvivorCore if compatible.

## Alternatives considered

Separate ad hoc combat and spell scripts (duplicate lifecycle); clone full GAS (overengineering); trust client hit reports (unsafe).

## Consequences and verification

Shared tests for cooldown, resources, replay, interruption, target rejection and hit resolution. Keep item authority in inventory domain and effects in combat domain. More complex stacking/modifiers only when required.

## Migration and delivery

Apply in small verified slices within [#9](https://github.com/RobWin/eldoria/issues/9), [#31](https://github.com/RobWin/eldoria/issues/31), [#33](https://github.com/RobWin/eldoria/issues/33), [#34](https://github.com/RobWin/eldoria/issues/34), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0009-use-a-shared-lightweight-ability-and-effect-model.md)
