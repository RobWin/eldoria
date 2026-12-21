# ADR 0021: Eldoria-owned ground bags replace adapting vendor LootBags

**Status:** Accepted (owner decision, 2026-12-21). L7b-1 implements the pure core only.

## Context
SurvivorCore Layer 7a planned to adapt the vendored `LootBags` system for the death drop. Reading it again, little of it survives Eldoria's rules: `clearAll`/equipment handling, `restoreEquip`, all `Remotes.*` uses, the bag template, the `Progression.map('player:died')` mapping and the `Enabled == false` branch would each have to be cut or rewritten. The owner also wants thrown-out items and rewards that do not fit to land on the ground, so one mechanism must serve three sources.

## Decision
- Eldoria owns ground bags. The pure core is `Eldoria.GroundBagCore` (`src/shared/Eldoria/GroundBagCore.luau`, no Roblox types). `LootBags` stays never booted (guard unchanged).
- One mechanism for death drop, thrown-out items (G3 drop operation) and spill of rewards that do not fit.
- A full bag REFUSES: pickup grants what fits, the remainder stays in the bag, the bag disappears only when empty or expired. No hidden overflow: no bag path calls `Port.add`.
- Caps and TTLs: `MAX_BAGS = 40` (the oldest bag is evicted first, ties by id), `MAX_ENTRIES = 64`, `TTL_DEATH = 300`, `TTL_DROP = 120`, `TTL_SPILL = 120` seconds.
- Bags are session-only and lost when the server ends. No persistence.
- The starter kit is excluded from death drops (`Adapter.deathDrop` keeps `min(held, 1)` of each starter tool).
- Eldoria does not use the vendor equipment slots. A Tool materialized into Backpack or Character (EldoriaServer `makeToolInstance`) keeps its ledger entry, so it is in the projection and WOULD be drained. `Port.drainForDeath(player, starters, equippedIds)` therefore keeps min(held, 1) of every id in the union of `starters` (nil defaults to `Adapter.STARTER_TOOLS`; an explicit `{}` stays empty) and `equippedIds` (ItemIds of materialized Tools, supplied by the L7b-2 death hook from Tool `ItemId` attributes). Only ids passing `Adapter.isValidId` are accepted, at most 32; an id that is both starter and materialized keeps one, not two. A bag holds at most 64 distinct ids: further ids stay with the player (`drainWithRemove`, and `buildDeathBasket` returns the cap remainder as a second result). `Port.addUpTo` refuses invalid ids and, if the vendor call errors after units were placed, returns the measured `getQty` delta (0..n) instead of 0.
- The Port gets `Port.addUpTo(player, itemId, n)` (count actually granted, 0 unless started and a ledger exists, never writes the overflow ledger) and `Port.drainForDeath(player, starters, equippedIds)` (all-or-nothing `Port.remove` per entry, returns the basket really removed).
- Inventory, damage, loot and bag decisions stay server-authoritative.

## Consequences
- L7b-1 spawns nothing, has no death hook, no prompt and no UI. Planned order: L7b-2 server module and death hook, G2b, spill wiring, G3 drop operation, G4 UI.
- Known interim breach: enemy loot, chests and pickups still reach the hidden overflow ledger through `Port.add` until G2b replaces that path with refuse-and-spill.
- The cap eviction and the entry cap can discard items; callers of `normalize`/`merge` receive the cut entries as a second result and must route them (for example into a second bag).
- Runtime behaviour is not verified in Studio.
