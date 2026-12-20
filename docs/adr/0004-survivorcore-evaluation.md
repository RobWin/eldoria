# ADR 0004: SurvivorCore evaluation and migration

**Status:** Accepted (owner decision, 2026-12-20); the vendoring part is superseded by [ADR 0005](0005-survivorcore-adopted-as-eldoria-code.md). Supersedes this ADR's earlier decision "reference only, no vendored code" (same date, static review only).

## Decision
The owner decided on 2026-12-20 to migrate all SurvivorCore features into Eldoria; copying the code and adapting it is wanted. SurvivorCore is vendored byte-identically under `vendor/SurvivorCore/` (pin `a0133473e3ce93fc805c9faf872cb750df1e11f5`, MIT, v0.10.0 pre-release), unbooted and unmapped (Layer 0). Adaptation happens in adapter layers outside `vendor/`, or as recorded patches in `vendor/SurvivorCore/PATCHES.md`. The staged plan is in [the migration plan](../evaluation/SURVIVORCORE-MIGRATION-PLAN.md).

Plan-check constraints, recorded:
- Layer 1 is one atomic inventory flip (SurvivorCore inventory wins; Eldoria's itemId->count table becomes a v1 projection) with its own boot script, because systems require `systems/Inventory` and `start()` boots all.
- Critical risk: SurvivorCore's 5-slot default and the LootBags death clear versus `EldoriaPersistence` SetAsync. The persistence write path is now deleted (saves OFF) until persistence v2 (#12). Real saves are never touched.
- Remotes naming, Studio-only Template models and the fate of Eldoria's hotbar/QuickSelect/GridInventory/InventorySchema are decided at L1.
- #12 (single persistence authority) and the #28 GridPack gate stay open.

### Layer 1 note (2026-12-20)
Owner decision: SurvivorCore inventory is the authority. The plan check deviated from the "own boot script" constraint above to avoid racing `EldoriaServer`, so there is no boot Script. Instead `EldoriaServer` requires the ModuleScript port `src/server/EldoriaSurvivorCorePort.luau`. The port boots ONLY `systems/Inventory` (`Config.override` -> `Items.register` -> `Inventory.start()`) and, for Layer 2, `systems/Mobs` + `systems/Combat`, and never the root `start()`. Only `src/shared/SurvivorCore` is mapped, without `client/`, `ToolEquip` or Templates.

Owner decision (2026-12-20, after the accepted playtest with the flags ON): the feature flags `ENABLE_SURVIVORCORE_INVENTORY` and `ENABLE_SURVIVORCORE_COMBAT` and `SurvivorCoreConfig.luau` are removed. SurvivorCore Inventory + Mobs + Combat are the permanent path; the flag-off Eldoria code (table inventory, own melee handler, own enemy AI) is deleted, and a failed `Port.start()`/`Port.startCombat()` halts the server with `error()` (no fallback). Reverting is only possible via git. Persistence is read-only: saves are OFF until persistence v2 (#12), and the build must not be released before that. The flag removal is verified by static checks and Lune tests only; it has not run in Studio. Details are in [the migration plan](../evaluation/SURVIVORCORE-MIGRATION-PLAN.md).

## Context
Issue #40 asked whether SurvivorCore should replace or inform Eldoria's melee, weapons, quick selection, inventory and character selection. Source findings are in [the evaluation](../evaluation/SURVIVORCORE-COMBAT-SLICE.md). Constraints from the [reuse strategy](../REUSE-STRATEGY.md): one inventory authority, pin and tests.

## Options
1. Full adoption of SurvivorCore (chosen, via vendored copy and adaptation).
2. Partial reuse of patterns, Eldoria as inventory authority (earlier decision, superseded).
3. Reject.

## Evidence so far
Source-confirmed only: server-validated melee, attribute-based slot inventory keyed by item type id, no persistence, no per-instance identity, no character selection, no upstream tests beyond lint/analyze/build. Layer 0 is verified statically only (byte-identical copy, Luau compile, guard test). NOT executed: T02 (Studio playtest of the pinned demo) and T04 (adapter spike). Runtime behavior is unverified.

## Consequences
The existing interim Eldoria hotbar slice (`QuickSelect.luau`, `CooldownGate.luau`, `EldoriaHotbar.*`) and pure modules stay untouched until L1. A new MIT third-party notice applies ([security and licensing](../SECURITY-AND-LICENSING.md)). Reconsider if T02 or the spike contradict the static findings.

## Amendment 2026-12-20: vendor no longer frozen
The owner decided that the vendored SurvivorCore code does not have to stay as upstream ships it: it may be changed, refactored and improved. The "byte-identical copy" statements above describe the import (Layer 0). Every change since then is recorded in `vendor/SurvivorCore/PATCHES.md` and covered by a guard test. The first change is one line in `systems/Movement.luau` (per-player race speed factor, Layer 6). The MIT `LICENSE` and attribution stay unchanged.

## Remaining open items
- **T02**: Studio playtest of the pinned demo in a disposable place.
- **T04**: adapter spike mapping `ItemData` and race `DamageMult` onto SurvivorCore definitions.
- **T05**: Eldoria-specific contract and failure tests for each migrated slice.
- **T06**: single inventory/persistence authority with #12/#18, including migration and rollback.
