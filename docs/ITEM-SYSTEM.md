# Item system: rarity, wear, repair and charged enchantments

Status: pure rule module with Lune tests. Wired only through the session-only weapon instances (`src/server/WeaponInstances.luau`, docs/WEAPON-ITEMS.md "Instances"): rarity roll, new condition, stat scaling, value, wear (melee hits, and blocks for shields: "Shields" there) and the kit repair ("Repair" there). No persistence, gold repair, enchantment or shop integration, and nothing has been run in Studio. All numbers below are balancing hypotheses, not tuned values.

Module: `src/server/ItemRules.luau` (server-side so drop weights never replicate to clients; `--!strict`, no requires, like `PolicyGate`). Cases: `tests/shared/ItemRulesCases.luau`, Lune only (not mapped into `tests.project.json`).

## Mapping and reuse decision

- Requirements: FR-108 (rarity), FR-109 (durability, limited use, magical charges; retries cannot restore charges), FR-040 (repair/recharge consumes its cost once), FR-111 (repair economy), DT-006 (item durability). Related: ADR-0006 (item identity), ADR-0009 (one activation consumes cost once), ADR-0018 (monetization policy).
- Reuse: no external dependency. `ItemData` (default `rarity`) and `InventorySchema` v2 are not edited. `ItemRules` owns no identity; the caller keeps the owned-item id and passes a `Condition` record.
- FR-109 "limited-use gear disappears at zero" is NOT covered: worn gear never disappears (it becomes broken) and charges stop at 0 without removing the item.
- SurvivorCore slots (`itemId` + `quantity` in Player Attributes; the vendor `Inventory.luau` lists durability as DEFERRED) have no per-instance home yet.

## Rarities (hypothesis)

| Rarity | dropWeight | statMult | durabilityMult | valueMult | maxCharges |
| --- | --- | --- | --- | --- | --- |
| Common | 60 | 1.0 | 1.0 | 1 | 0 (cannot be enchanted) |
| Uncommon | 25 | 1.15 | 1.3 | 2 | 6 |
| Rare | 11 | 1.35 | 1.7 | 5 | 10 |
| Epic | 3.5 | 1.6 | 2.2 | 12 | 15 |
| Legendary | 0.5 | 2.0 | 3.0 | 30 | 20 |

`rollRarity(u, weights?)` takes an injected number in [0, 1): strict `u * total < cumulative` per tier in order. A non-number, NaN, negative or >= 1 value returns "Common" (never clamped upward). Invalid weights fall back to the defaults.

## Condition record (PROPOSED `Instance.gear`)

```
Condition = { rarity: string, durability: int, maxDurability: int,
              enchant: nil | { element, charges, maxCharges }, rev: int, ops: { string } }
```

`Instance.gear` does not exist in `InventorySchema` today. It is the proposed home (the validator ignores extra fields; quantity must be 1). Wiring needs a separate reviewed slice. The record has no item id and no `broken` flag (`isBroken` is `durability <= 0`). The instance rarity is authoritative for rolled gear; `ItemData` `def.rarity` is only the default the caller passes in. All quantities are integers. `validate(c)` checks all of it, including `maxDurability >= 1`.

## Rules

- Mutators return `(Condition, ok, code?, effect?)`, never mutate their input, and return the input unchanged on failure. Each accepted change bumps `rev` by exactly 1.
- Wear: `applyWear(c, amount)` floors the amount and caps it at `MAX_WEAR` (100). Invalid amounts give `invalid-amount` with no rev bump. At durability 0 it returns ok with `already-broken` and changes nothing. Broken gear is never destroyed and has `BROKEN_STAT_MULT` 0.5. Wear has no op id (server-internal per hit) but bumps `rev`, so callers must re-read `rev` after wear before issuing a repair or recharge op. `WEAR` = hit 1, blocked 2, harvest 1, struck 1; wired are hit (weapons) and blocked (shields).
- Value: `value(B, c) = floor(B * V * (max + dur) / (2 * max))`, integer math, `B` an integer >= 0.
- Repair: gold repair is a full repair costing `max(1, ceil(B * V * (max - dur) / (2 * max)))`. A kit repair costs 1 kit and restores `min(missing, ceil(max / 2))`. `applyRepair` recomputes the quote and rejects `stale-quote` and `not-damaged`; durability never exceeds `maxDurability`. The FR-111 invariant (gold cost >= `value(full) - value(current)`, so repair-then-sell is no profit) is swept in the tests for GOLD only; the kit price is a placeholder recipe (docs/WEAPON-ITEMS.md "Repair").
- Enchantment: elements Fire, Frost, Storm, Venom, Holy, Shadow. `enchant` rejects `already-enchanted`, `rarity-cannot-enchant` and charges outside 1..maxCharges. `spendCharge` spends exactly one and rejects `no-enchant`, `no-charges`, `broken`. There is deliberately no refund API (ADR-0009). `recharge(c, gemElement, gemCharges, op)` rejects `element-mismatch`, `no-enchant`, `already-full`; the whole gem is consumed (`gemsConsumed = 1`) even when only part of it fits.
- Idempotency: `op = { id (1..64 chars), rev }`, stored as `"kind:id"`, `OPS_CAP` 16. Order: argument validation (`invalid-state`, `invalid-op`, `invalid-value`, `invalid-quote`, others), then replay (ok, code `replayed`, all-zero effect so nothing is consumed twice), then `op-id-conflict` (same id under another kind), then `stale-revision`, then operation-specific rejections. An evicted opId replays with an old rev and is rejected (tested with 17 ops).
- Known limits (acceptance minors): a replay is matched on kind and id only, the payload (for example another element) is not compared, so callers must derive the op id from the full request. Exact integer math is only guaranteed while `baseValue * valueMult * 2 * maxDurability` stays below 2^53 (about 9e15); realistic values are far below, but `validate` sets no upper bound on `maxDurability`. `Rarities` is a shared mutable table and must be treated as read-only.
- The caller applies the returned `effect` (removes gold, kits or the gem) only when `ok` is true and `code` is not `replayed`.

## Robux products: DESIGN ONLY

Fixed-outcome repair kits or recharge crystals could be sold later; never random outcomes. Blocked by ADR-0018 (PolicyGate keeps Robux and paid-random OFF), #12 and SC-01. Not implemented: no MarketplaceService, PolicyService or receipts. Trading of enchanted or rare gear is blocked until durable trading is allowed.

## Not implemented

No persistence, gold repair (there is no wallet; the kit method is wired through `WeaponInstances.repair`, its only caller, docs/WEAPON-ITEMS.md "Repair"), wiring of `ItemRules` into inventory or shop, Blender models, or Studio verification. Note: 52 plain weapon definitions (hammer, spear, dagger, sword, axe) now exist as ItemData items and drop from some enemies and chests (docs/WEAPON-ITEMS.md); the inventory still holds plain counts. Melee damage uses a derived session-only record per owned unit (rolled rarity, damage, full condition); a durable per-unit carrier, wear and affixes are open (slice 2a and later).
