# Weapon and item design: stats, rarity, condition, tooltips, visual states

Status: **Design proposal; slice 1 (data part only) is implemented, see docs/WEAPON-ITEMS.md. Nothing tested in Studio; all numbers are placeholders until playtests.** **Slice 2a-lite (session-only instances, before the carrier 2a) is implemented** with deviations from 4.2 and 4.4, noted there; records are now kept and carried between places, and melee hits wear them (no repair). Deviation from 9.1: chests and four enemy types now drop plain definition weapons (counts only; the instance record is derived later on the server) because 4.4 item 6 allows plain definitions; **slice 1b is implemented in part** (Lune only): per-weapon reach, cooldown and the class damage index are applied to player melee; minRange, the thrust arc, guard and bonusArmor are stored as data only and NOT applied (rest of 1b, 1c).
Date of the fact base: 2026-12-22. Design document only: no code, tests or assets were changed.

## 0. Status and how to read

Every statement carries a tag:

| Tag | Meaning |
| --- | --- |
| `[V path:line]` | VERIFIED by reading that line in this worktree (static reading only, no Studio run). |
| `[V doc]` | VERIFIED as written in a project document or an external page; the document may itself be a plan. |
| `[P]` | PROPOSAL: a design choice, not existing behaviour. |
| `[A]` | ASSUMPTION: believed, not checked. Needs evidence before use. |

Nothing here is implemented or tested unless a `[V]` line says so, and even then only the static source was read. "Verified" never means "ran in Studio". Cross-game numbers (section 7.1) are marked UNVERIFIED where the source could not be fetched. The 100-weapon arsenal document exists only in another worktree (`.claude/worktrees/weapon-export/docs/WEAPON-ARSENAL.md`) and is a **read-only external reference**; it is not on this branch or on `main`.

## 1. Goals and owner wishes

- [P] Weapons and items behave in the spirit of Diablo and WoW: collect, test, trade, sell. Each weapon is data-driven, has rarity, per-instance condition, a hover tooltip and visible wear and rarity states.
- [V brief] The arsenal has 100 weapons (S27 D18 A20 H15 P9 B5 T6) with Blender models produced by other sessions. [V external WEAPON-ARSENAL.md:11-14,63 (other worktree)] The arsenal gives each model a visual "Look" tier, not stats.
- Owner wishes relayed by the parent session (2026-12-22): per-instance rarity shown by glow or tint; per-weapon speed and reach; Diablo-like prefix/suffix affixes; special names for Rare and better; every weapon has an attack and a defence value that clearly improve the player; reach balance is a known risk (spear out-reaching dagger).
- Non-goals: no UI build (issue #93 team), no Blender work, no Robux products, no persistence, no code in this slice.

## 2. Owner decisions

### 2.1 Taken (2026-12-22)

| ID | Decision | Consequence in this doc |
| --- | --- | --- |
| a | Rarity is rolled per instance for normal weapons and shown by edge glow or tint; named and Legendary weapons are fixed. | Sections 4, 5, 8. |
| b | Per-weapon speed and reach; final values come from playtests. | Section 7; all numbers are placeholders. |
| c | Diablo-like random affixes (prefix/suffix). | Section 5. |
| new 1 | Rare and better weapons get special names (generated or authored); Common and Uncommon need none. | Section 5.4. |
| new 2 | Every weapon carries an attack AND a defence value that clearly improves the player. | Section 6. |
| new 3 | Reach balance is a risk; short comparison plus a concrete balancing proposal. | Section 7. |

### 2.2 Still open

| ID | Question | Recommendation [P] |
| --- | --- | --- |
| d | Registry: standalone `DefinitionRegistry` core vs wrapper over vendored `foundation/Registry.luau`. | Keep the standalone validated core as the definition layer and feed the vendored Registry one way through the port, as already proposed in `docs/DEFINITION-REGISTRY.md` (open owner decision there too). Reason: SurvivorCore guard tests forbid other src files from requiring the vendored tree, and the vendored Registry asserts on bad content, so it cannot validate 100 weapon rows with problem lists. See 11. |
| e | File an ADR for owned weapon instances. | Yes; title and outline in section 14. Not filed, number unassigned. |

[V docs/DEFINITION-REGISTRY.md:20-34] states the standalone-vs-wrapper decision is open. [V docs/DEFINITION-REGISTRY.md:90-101,105] field types string/boolean/number/integer/enum/table/list/ref, depth max 4.

## 3. Current state (verified, static reading only)

### 3.1 Item definitions: `ItemData`

| Fact | Evidence |
| --- | --- |
| Schema comment: Type is Material, Tool, Consumable, Armor or Ammo; Tool field `weaponType` is "sword" or "axe" (only picks the client melee animation) or the ranged "bow" / "crossbow" (both register `weaponKind = "bow"`; placeholder values, granted only by the Studio test kit: docs/RANGED-ANIMATION.md section 9, slice 3b); `twoHanded` blocks the offhand. | [V src/shared/Eldoria/ItemData.luau:8-15] |
| Tools: OldSword (Damage 10), WoodenSword (12), StoneAxe (8, axe), StonePickaxe (7), IronSword (22), ElderStaff (26, twoHanded), Shortbow (10, bow, twoHanded, 2x4 placeholder footprint), HuntingCrossbow (18, crossbow, twoHanded, 3x2 placeholder footprint); both only through the Studio test kit. Eight hand-made tool definitions in total. Ammunition (placeholders, stack 99): Arrow, WarArrow, FireArrow, CrossbowBolt; no bow fires WarArrow or FireArrow yet. | [V src/shared/Eldoria/ItemData.luau:133,166,175,187], [V sys42 BB-018:24 "8 hand-made"] |
| Armor includes WoodenShield (offhand, armor 8). | [V src/shared/Eldoria/ItemData.luau:291-298] |
| `rarity` is a label only; only "Uncommon" and "Rare" are assigned to some definitions; default is "Common", `tradeable` true, `maxStack` 20, tools stack 1. | [V src/shared/Eldoria/ItemData.luau:50,57,64,113,120,162,171,183,191,233,274,283,314-322] |
| No durability, condition or instance fields exist on definitions. | [V src/shared/Eldoria/ItemData.luau:312-323 defaults; no such field] |

### 3.2 `ItemRules` (pure rules, unwired)

- [V src/server/ItemRules.luau:1-17 header] "PROPOSED; not wired". [V grep src] Nothing under `src/` requires `ItemRules`; only tests and `scripts/validate-source-inventory.luau` reference it.
- [V src/server/ItemRules.luau:40-67] Five rarities Common, Uncommon, Rare, Epic, Legendary with dropWeight 60/25/11/3.5/0.5, statMult 1.0/1.15/1.35/1.6/2.0, durabilityMult 1.0/1.3/1.7/2.2/3.0, valueMult 1/2/5/12/30, maxCharges 0/6/10/15/20. Labelled hypothesis in `docs/ITEM-SYSTEM.md:14,16-22`.
- [V src/server/ItemRules.luau:69-75] ELEMENTS = Fire, Frost, Storm, Venom, Holy, Shadow; WEAR hit 1, blocked 2, harvest 1, struck 1; MAX_WEAR 100; BROKEN_STAT_MULT 0.5; REPAIR_COST_FRAC 0.5; OPS_CAP 16.
- [V src/server/ItemRules.luau:108-154] `rollRarity(u, weights?)` falls back to the default weights, **including Legendary**, when the weights table is not exactly five entries, has a non-finite or negative entry, or sums to zero. `u` outside [0,1) returns "Common".
- [V src/server/ItemRules.luau:172,191,258,263,271,357,376,428,465,505,534] `newCondition`, `validate`, `isBroken`, `effectiveStatMult`, `value`, `applyWear`, `repairQuote`, `applyRepair`, `enchant`, `spendCharge`, `recharge`.
- [V docs/ITEM-SYSTEM.md:26-33] Condition = `{rarity, durability, maxDurability, enchant?, rev, ops}`; it has **no item id**; instance rarity is authoritative.
- [V docs/ITEM-SYSTEM.md:38] "Broken gear is never destroyed", broken = 0.5 stat multiplier. [V docs/ITEM-SYSTEM.md:11] FR-109 "disappears at zero" is NOT covered.
- [V docs/ITEM-SYSTEM.md:5] Its cases run in Lune only, not in `tests.project.json`.

### 3.3 Combat path

- [V src/shared/Eldoria/SurvivorCoreAdapter.luau:102-104] `MELEE_RANGE` 9, `MELEE_COOLDOWN` 0.6, `DEFAULT_TOOL_DAMAGE` 5.
- [V src/shared/Eldoria/SurvivorCoreAdapter.luau:115-129] `weaponFields(def)` gives **every** Tool `weaponDamage = def.Damage`, `weaponRange = 9`, `weaponCooldown = 0.6`; `toItemDefs` (426-458) attaches them (`weaponFields` call at 448).
- [V src/shared/SurvivorCore/systems/Combat.luau:76-92] `equippedWeapon` reads the held Tool's `_ItemId` attribute (`tostring(tool:GetAttribute("_ItemId") or tool.Name)`) and looks up the **definition** in `Registries.Items`; there is no per-instance path.
- [V src/shared/SurvivorCore/systems/Combat.luau:201-227] `onMeleeSwing`: cooldown = `def.weaponCooldown` (fallbacks config, 0.6), compared with `lastSwing[player]` (`:43`, set at `:216`); range = `def.weaponRange` (fallback 8, `:218`); damage = `def.weaponDamage` (fallback 10, `:219`). So the vendor already reads per-definition range, cooldown and damage; the field name is `weaponCooldown`.
- [V src/shared/SurvivorCore/systems/Combat.luau:161-199] `findMeleeTarget` picks the nearest living mob (and players only if `FriendlyFire`, `:191`) within `range`, with optional line of sight. There is no minimum range. Since 2026-12-29 the target must also be in the 120 degree front arc (docs/DIRECTIONAL-MELEE.md, step 5).
- [V src/shared/SurvivorCore/shared/CombatConfig.luau:22] `FriendlyFire = false` by default.
- [V src/shared/SurvivorCore/systems/Combat.luau:134-149] `applyDamage`: mobs via `Mobs.damage`; a player victim gets `IncomingDamage.apply(victim, damage, source)` (`:148`).
- [V src/server/EldoriaServer.server.luau:349-353] `makeToolInstance` sets attributes `ItemId`, `_ItemId`, `Damage`, `HarvestBonus`. [V grep src] No code reads the `Damage` attribute.
- [V src/server/EldoriaServer.server.luau:1818-1820] weapon use is gated by `SurvivorCorePort.weaponAllowed` ([V src/server/EldoriaSurvivorCorePort.luau:1564]).
- Outdated since the shield block (docs/GAME-DESIGN.md, Combat): a frontal shield block exists; parry and weapon guards do not. Original finding: No block, parry or guard mechanic exists. [V grep src] None found; the doc claims only a negative result of a text search.
- [V docs/MELEE-ANIMATION.md:326-327] "Keep `hitDelay` at or below about 0.15 s"; the `Hit` marker equals `hitDelay` (enforced by `MeleePoseData.validate`). [V docs/MELEE-ANIMATION.md:332-334] The server drops swings closer than 0.6 s; the client send gate is `sendAt >= lastSendAt + 0.6 + 0.05`. [V docs/COMBAT-FEEDBACK.md:43,59] damage is sent `hitDelay` seconds after the swing starts.

### 3.4 Inventory and instances

- [V src/server/EldoriaSurvivorCorePort.luau:600-603] Authority is the vendored SurvivorCore inventory; Eldoria sees only an `itemId -> count` projection.
- [V src/shared/Eldoria/GridInventory.luau:8-11,64] entries `{instanceId, itemId, quantity, secured}` plus opaque extras. [V docs/INVENTORY-DESIGN.md:71] ids like "g"..n are **stack** ids and a rebuild creates new ids, so they are not a durable per-item identity.
- [V docs/INVENTORY-DESIGN.md:107-108] stack identity includes extras; an item with per-item Condition should have `maxStack` 1.
- [V docs/INVENTORY-DESIGN.md:175, docs/INVENTORY-PROTOCOL.md:102] ground drops refuse stacks with extras (`not_allowed`). [V docs/INVENTORY-DESIGN.md:243-244] stash deposit merges by `itemId`.
- [V src/server/EquipmentOwner.luau:460-485] `deathBody` builds a basket `itemId -> count` and only reports "death drop strips the extras of ... (bags store counts only)" when `hasExtras(entry)`. **Extras do not survive a death drop.**
- [V src/shared/Eldoria/InventorySchema.luau:3] schema v2 instances are pure and UNWIRED. [V src/shared/SurvivorCore/systems/Inventory.luau:23-24] vendor durability is DEFERRED.
- [V src/shared/SurvivorCore/systems/Trade.luau exists, file listing] The vendor has a Trade system; it is not wired by Eldoria. [V docs/adr/0022-...md:22] Tools materialized in Backpack/Character take grid cells.

### 3.5 Tooltip and UI

- [V src/client/UiKit.luau:836-930] `UiKit.tooltip` renders a rarity-coloured name, "`<rarity> <Type>`", description and Damage / HarvestBonus / HealAmount. It is used only by the hotbar ([V src/client/EldoriaHotbar.client.luau:126-127,286]).
- This **corrects the earlier belief that no tooltip exists**: a hotbar tooltip exists in source; [V docs/INVENTORY-DESIGN.md:196] the inventory-grid tooltip is "not done".
- [V src/shared/Eldoria/UiTheme.luau:29-36,60-67] rarity colours exist for Common..Epic only; no Legendary. [V docs/UI-DESIGN.md:23-25] "Rarity is display-only; no server logic reads it".
- [V docs/UI-DESIGN.md:3] Studio rendering is unverified for these slices.

### 3.6 Loot, trade, equipment, persistence

- [V src/server/EldoriaServer.server.luau:792-813] kill loot is credited via `LastDamagerUserId` and granted with `addUpTo` / `queueOrSpill`; loot entries have no rarity. [V src/server/EldoriaLootChests.server.luau:27-40] chests use a weighted table without rarity.
- [V src/server/PolicyGate.luau:28,32] PolicyGate exists but is used by tests only; [V docs/adr/0018-monetization-policy.md:34-36] all sales stay disabled, PolicyGate fail-closed, no paid random loot. No trade wiring exists in Eldoria.
- [V src/shared/Eldoria/EquipmentCore.luau:37] armor entry `{instanceId, itemId, extras}`. [V src/shared/Eldoria/EquipmentCore.luau:442-456] `mitigate(raw, armorTotal)`: reduction = `maxReduction * a / (a + halfPoint)` from the bound config (docs state 0.8 max). [V src/server/EquipmentOwner.luau:451] `totalArmor(player)` applies no rarity or wear multiplier.
- [V src/server/EldoriaSurvivorCorePort.luau:1490-1497] the armor hook is installed with `IncomingDamage.set(function(p, raw) ... core.mitigate(raw, owned.totalArmor(p)) end)`: **the hook receives only `(p, raw)`; `source` is dropped**.
- [V AGENTS.md "Current migration release gate"] all save writes are OFF; production gameplay, purchases and durable trading stay blocked until #12 and the recovery/authority tests pass; SC-01..08 open.

## 4. Target model [P]

Three layers (ADR-0006 separation [V docs/adr/0006-...md:15,23]). [P] Nothing in this section exists.

### 4.1 Layer 1: Definition (immutable data row)

| Field | Type | Notes |
| --- | --- | --- |
| `id` | string | Stable definition id; the arsenal has no ids yet ([V external WEAPON-ARSENAL.md:20]); dagger session uses `eldoria-weapon-dagger-<people>-v1` as asset ids. |
| `kind`, `weaponClass` | enum | sword, axe, mace/hammer, dagger, spear, staff, bow ... (arsenal types S D A H P B T; mapping owned by the arsenal owner). |
| `hands` | 1 or 2 | Existing `twoHanded` flag generalised. |
| `damageMin`, `damageMax` | number | Roll range; replaces scalar `Damage`. |
| `cooldown`, `reach`, `minRange` | number | Section 7. |
| `element` | enum or nil | Native element if any; arsenal L02 "Water" is not in `ItemRules.ELEMENTS` (section 16). |
| `guard` | table | `blockMitigation`, `parryWindow`, optional `staminaCost`; section 6. |
| `bonusArmor` | number | Passive defence of a held weapon. **Does not feed `EquipmentCore.totalArmor` today**: it counts only `Type == "Armor"` definitions in equipment slots ([V src/shared/Eldoria/EquipmentCore.luau:113-121,418]); a weapon term must be added (section 6.2). |
| `baseDurability`, `baseValue` | integer | Inputs to `ItemRules.newCondition` / `value`. |
| `people`, `faction` | string | For drop tables. |
| `modelId` | ref | Prefab reference (ADR-0012 [V docs/adr/0012-...md:15,23]); visual replacement must not change the definition id. |
| `fixedRarity` | enum or nil | Only named and Legendary definitions. |
| `affixPoolTags`, `nameTemplate` | list, string | Section 5. |
| `tradeable`, `maxStack` | boolean, int | Weapons: maxStack 1. |

Validation at load through `DefinitionRegistry` (field specs, cross-registry refs) [V src/shared/Eldoria/DefinitionRegistry.luau:518,708,805]. [V docs/DEFINITION-REGISTRY.md:139-144] There is no ItemRegistry yet.

### 4.2 Layer 2: Owned instance (server-only)

Implemented so far (session only): `src/server/WeaponInstances.luau` holds `uid`, `itemId`, `rarity`, `damageRoll`, `condition`, `rev`, `schemaVersion`. A record is rolled once (random server salt, running number per player) and then kept through drop, stash and place changes; melee hits wear it. It is not durable. `damageRoll` uses the interim range 0.85 to 1.15 of the definition damage, not `damageMin..damageMax`. Details: docs/WEAPON-ITEMS.md.

| Field | Notes |
| --- | --- |
| `uid` | Durable per-unit id. **Distinct from GridInventory stack ids** ("g"..n, rebuilt on rebuild [V docs/INVENTORY-DESIGN.md:71]) **and from the definition id**. Server-generated, never client-supplied. |
| `itemId` | Definition id. |
| `rarity` | Rolled once at creation (ordinary) or taken from `fixedRarity`. |
| `damageRoll` | Value within `damageMin..damageMax`, rolled once. |
| `affixes[]` | Stable affix ids plus rolled values. |
| `nameSeed` | Seed for the generated name (Rare+). |
| `condition` | `ItemRules.Condition` plus `uid`. |
| `provenance` | Source (drop table id, vendor, craft), created-at revision; no player data in logs. |
| `secured`, `tradeable` | State flags. |
| `schemaVersion`, `rev` | Version stamp; each accepted change bumps `rev` ([V docs/ITEM-SYSTEM.md:37]). |

Rule [P]: the owned instance must live as a **per-unit record**, never as `itemId -> count`, because the live projection is count-only ([V src/server/EldoriaSurvivorCorePort.luau:600-603]). Until #12, instances are **session-only** (lost on leave); this must be stated in the carrier slice (12, slice 2a).

### 4.3 Layer 3: Presentation

Tooltip fields, rarity colour, visual states derived from server state (section 8). Presentation never holds identity and never decides outcomes.

### 4.4 Server-side instance resolver [P]

Implemented so far (slice 2a-lite): the resolver maps by **itemId to the best owned record**, not by a Tool to uid table (item 2), because only one Tool per itemId is materialised. It covers melee damage only (`Combat.setWeaponResolver`, installed through the port); affixes, range, cooldown, `minRange` and guard are open. The Tool to uid map comes with the carrier.

Problem [V Combat.luau:76-92,219]: the vendor combat code resolves damage, range and cooldown only from the per-definition entry in `Registries.Items`. A rolled damage or an affix has no path into combat today.

Proposal [P]:

1. New server module `WeaponInstanceResolver` (name placeholder), pure core plus a thin Roblox shell.
2. Keeps a server table `Tool Instance -> uid` (weak keys), filled when the server materializes the Tool (`makeToolInstance`, [V src/server/EldoriaServer.server.luau:319-443]). **The resolver maps Tool to uid from server state only**, never from a client-writable or replicated attribute; the existing `_ItemId` attribute stays a definition lookup.
3. API: `resolve(player, tool, def) -> { weaponDamage, weaponRange, weaponCooldown, minRange, guard, ... }`, computed from definition, rolled `damageRoll`, affixes, rarity scaling and wear. [V src/server/ItemRules.luau:263-269] `effectiveStatMult` returns only 1 or `BROKEN_STAT_MULT` 0.5; it does **not** scale by rarity. Rarity scaling comes from `ItemRules.scaledStat(base, rarity)` ([V src/server/ItemRules.luau:156]) / the `Rarities` `statMult` ([V src/server/ItemRules.luau:40-67]). [P] The resolver must combine them in explicit steps, for **damage** (and armor-like integer stats such as `bonusArmor`): (1) base roll (`damageRoll`, or the definition value); (2) affix terms applied to the base as a separate step (additive/percent per affix row, within the budget of 5.5); (3) rarity `statMult` through `scaledStat(...)`, which rounds to an integer; (4) wear: `x effectiveStatMult(condition)` (broken gear halves the value). [V src/server/ItemRules.luau:156-162] `scaledStat` rounds to integers, so it must **never** be applied to `guard.blockMitigation`, `cooldown`, `reach` or `minRange`: guard 0.50 would round to 1 (full immunity) and 0.15 to 0. These are definition values; guard may scale with rarity only through a separate float multiplier (proposal, clamped below a documented maximum, for example 0.80), and cooldown/reach/minRange are never scaled by rarity or `statMult`.
4. Hook in the vendor Combat module: `equippedWeapon` (`:76-92`) and the reads at `:211`, `:218`, `:219` call the resolver when installed, same set-hook shape as `IncomingDamage.set` ([V src/shared/SurvivorCore/systems/IncomingDamage.luau:10-30]). The vendor is Eldoria code and freely editable (ADR-0017 [V docs/adr/0017-survivorcore-adopted-as-eldoria-code.md exists]; owner memory), but changes stay small and tested.
5. [P] The resolver (and any instance index) must include the instance `damageRoll`; a definition-only key ignores the roll.
6. Falls back to the plain definition when no instance is known (starter kit, pre-slice-2a items), so slice 1 works without instances.

## 5. Rarity, affixes, names [P]

### 5.1 Ordinary rolls cap at Epic

- [V src/server/ItemRules.luau:108-154] `rollRarity` can return Legendary with the default weights and falls back to those defaults when a custom table is invalid. A cap implemented as "pass a custom table" would **fail open** on a bad table.
- [P] Ordinary weapon rolls use an explicit five-entry weight table with `Legendary = 0`, derived from the hypothesis weights: `{60, 25, 11, 3.5, 0}` (Common, Uncommon, Rare, Epic, Legendary). The table is validated **at load** (exactly five finite non-negative entries, sum > 0, Legendary weight == 0 for ordinary tables); a failing table rejects the content pack instead of reaching the roller.
- [P] Defence in depth: the caller checks the returned rarity; an ordinary roll that returns Legendary is rejected (reroll once, then Epic) and logged. A shell change to `rollRarity` itself (explicit "max tier" argument) is an option for the ADR; not required.
- [P] Legendary only comes from fixed named definitions (`fixedRarity = "Legendary"`).
- [P] Rolls use an injected RNG (a `u` in [0,1) supplied by the caller), so tests use a fake RNG.

### 5.2 Affix counts per rarity

| Rarity | Affixes | Source |
| --- | --- | --- |
| Common | 0 | rolled |
| Uncommon | 1 (prefix or suffix) | rolled |
| Rare | 2 (1 prefix + 1 suffix) | rolled |
| Epic | 3 (2 prefix + 1 suffix, or 1 + 2) | rolled |
| Legendary | authored, fixed, plus one signature effect | definition only |

### 5.3 Affix pools

- [P] Prefix = offence-leaning (damage %, element, speed, crit); suffix = utility or defence (guard, bonus armor, durability, life steal later). A definition lists `affixPoolTags`; an affix lists the tags it may attach to.
- [P] Affix rows are data: stable `affixId`, `slot` (prefix or suffix), `tags`, `stat`, `min`, `max`, `power` (cost against the budget), `nameWord`. The roll stores `affixId` and the rolled value; display text derives from data, never from the stored name.
- [P] Exclusion groups prevent two affixes on the same stat. Affixes stay on the server; the client sees the resolved tooltip lines only (loot probabilities are server-only per ADR-0006 [V docs/adr/0006-...md:15]).

### 5.4 Names

- Common and Uncommon use the base definition name (owner decision new 1).
- Rare and better get a special name: generated `"<Prefix word> <Base name> of <Suffix word>"` from the affix `nameWord`s, seeded by `nameSeed` so it is reproducible, or an authored unique name for named weapons. [P]
- The generated name is **presentation derived from the instance**, not durable identity and never stored in `Instance.Name`; two instances may share a name.

### 5.5 Rarity x affix power budget

[P] Without a cap, stacked affixes could exceed the Legendary baseline. Rule:

- Effective power index = `ItemRules` rarity `statMult` x (1 + affixPower), where `affixPower` is the sum of the `power` of the rolled affixes.
- Per-rarity affix budget (placeholders): Common 0, Uncommon 0.05, Rare 0.10, Epic 0.15. Roll fails or rerolls if the sum exceeds the budget.
- Arithmetic check [V src/server/ItemRules.luau:40-67 values]: Epic 1.6 x 1.15 = 1.84, which is below the Legendary `statMult` of 2.0, so no ordinary Epic reaches the Legendary baseline. Legendary affixes are authored inside their own budget and checked by a content test.
- [P] Content test: for every affix combination reachable under the pools, the power index of every ordinary instance stays strictly below the weakest Legendary definition's power index.

### 5.6 Arsenal "Look" tier

[V external WEAPON-ARSENAL.md:11-14,20,63] The arsenal assigns each model a fixed Look tier C/U/R/E/L (E unused; L only L01-L05) and says rarity is rolled per instance. [P] Reinterpretation: the Look tier becomes the **visual ceiling** of the model (the finest overlay it supports) for ordinary weapons, and the **fixed tier** of named weapons. A Common roll on an "R-look" model uses the plain look; a roll above the model's ceiling clamps the visuals (not the stats) to the ceiling. This resolves conflict 2 of section 16.

## 6. Offence and defence values [P]

Owner decision new 2: every weapon has attack AND defence value.

### 6.1 What exists

| Item | Exists | Evidence |
| --- | --- | --- |
| Damage on weapons | yes, scalar per definition | [V ItemData.luau:128-177] |
| Armor on armour pieces | yes, scalar per item | [V ItemData.luau:224-298] |
| Armor mitigation formula | yes | [V EquipmentCore.luau:442-456] |
| Shield as armor item | WoodenShield armor 8 | [V ItemData.luau:291-298] |
| Block, parry, guard | shield block only (`canBlock`, BlockRules); no parry, no weapon guard | docs/GAME-DESIGN.md, Combat |
| Defence stat gameplay use | none beyond armor total | [V docs/UI-DESIGN.md:23-25] |

### 6.2 New values

| Carrier | Attack | Defence |
| --- | --- | --- |
| Weapon | `damageMin/Max`, `cooldown`, `reach`, affix offence | `guard.blockMitigation` (fraction of damage removed while blocking), `guard.parryWindow` (seconds), `bonusArmor` (passive, feeds `totalArmor`) |
| Shield (offhand) | optional bash damage later | `armor` (existing scalar) + `blockMitigation` (higher than any weapon) |
| Armour | none | `armor` (existing) |

- [P] Passive part: weapon `bonusArmor` must be **added** to the armor total. **Required change:** [V src/shared/Eldoria/EquipmentCore.luau:113-121,418] `totalArmor` counts only `Type == "Armor"` in equipment slots, so a held weapon's `bonusArmor` adds 0 today. A weapon term must be added, for example in the Port hook ([V src/server/EldoriaSurvivorCorePort.luau:1490-1497]) or in `EquipmentOwner.totalArmor` ([V src/server/EquipmentOwner.luau:451]), taking the resolved value of the currently held weapon from the resolver. Rarity scales it through `ItemRules.scaledStat`, wear through `effectiveStatMult` (0.5 when broken, 1 otherwise; it has no rarity part); neither applies in `totalArmor` today ([V src/server/EquipmentOwner.luau:451]). This is part of slice 1c.
- [P] Active part: a hold-to-guard state. Server tracks `guarding[player] = { startedAt }`; damage received while guarding is multiplied by `(1 - blockMitigation)`, a hit inside `parryWindow` after guard start is a parry (mitigation higher, attacker staggered, later slice). Guard drains stamina (the stamina bar exists in the HUD [V docs/UI-DESIGN.md:3]; server stamina cost is a new rule, [A]).
- [P] Shields use `blockMitigation` from the definition, one-handed weapons use theirs; both through the same shared guard component (ADR-0009 shared ability/effect/cost/cooldown model [V docs/adr/0009-...md:15]). Cost consumed once per accepted guard activation.

### 6.3 Directional guard needs attacker data

- [V src/shared/SurvivorCore/systems/IncomingDamage.luau:30] `IncomingDamage.apply(player, raw, source)` has **no attacker argument**; `source` is a string ("mob", "melee").
- [V src/shared/SurvivorCore/systems/Mobs.luau:214] the mob hit calls `IncomingDamage.apply(target, s.attackDamage, "mob")`.
- [V src/shared/SurvivorCore/systems/Combat.luau:148] PvP/other hits call `IncomingDamage.apply(victim, damage, source)`.
- [V src/server/EldoriaSurvivorCorePort.luau:1492] the installed hook takes `(p, raw)` only.
- [P] Required changes for a directional guard (block only hits from the front arc): pass an `attacker` context (Model or position) as a fourth argument at Mobs.luau:214 and Combat.luau:148, extend the hook signature and the Port hook at EldoriaSurvivorCorePort.luau:1492, extend `IncomingDamage` tests. A non-directional guard (all hits) needs none of this; recommended for slice 1c, directional as a follow-up.

## 7. Reach and speed balance [P]

### 7.1 Cross-game comparison

Source data comes from the fact base (section D); none was re-fetched here. Numbers vary by patch. **No source gives a numeric dagger : sword : spear reach ratio, and none is invented here.**

| Game | Pattern | Data | Status |
| --- | --- | --- | --- |
| Mordhau | Longest weapon (spear, 180 cm; 135 cm alt grip) pays with timing; alt grip trades reach for speed | spear windup 625 ms, release 475 ms, recovery 800 ms; stamina drained on miss, bigger weapons cost more. [wiki](https://mordhau.fandom.com/wiki/Spear), [tier list](https://www.pcgamer.com/mordhau-tier-list/), [stats guide](https://magicgameworld.com/mordhau-detailed-weapon-stats-guide) | UNVERIFIED (page fetch failed; search summary) |
| Chivalry 2 | Longer weapon, longer windup at similar damage | longsword windup 0.225/0.275/0.2 s; spear 0.35/0.35/0.25; halberd 0.35/0.4/0.35. [wiki](https://chivalry.wiki.gg/wiki/Category:Weapons_(Chivalry_II)), [guide](https://www.gameskinny.com/tips/chivalry-2-best-weapons-for-each-class/) | wiki data dated 2022-08-29 per notes; no reach numbers; guide undated |
| For Honor | Timing patches only | no official reach table found. [patch notes](https://www.ubisoft.com/en-gb/game/for-honor/news-updates/6FCaZsAi2Jvp2Eu6XKjxoE/patch-notes-2110-to-2122) | Per-hero reach UNVERIFIED |
| Elden Ring | Daggers: very short range, fast, high crit; spears: safe distance, attack with shield raised | numbers only in images. [daggers](https://eldenring.wiki.fextralife.com/Daggers), [spears](https://eldenring.wiki.fextralife.com/Spears) | qualitative only |
| Diablo 4 | Speed differs per class, no reach | base attack speed dagger 1.2, 1h 1.1, 2h sword 1.0, 2h axe/mace 0.9. [Maxroll](https://maxroll.gg/d4/resources/attack-speed-mechanics), [D2](https://maxroll.gg/d2/resources/attack-speed) | secondary source |
| WoW | Slow weapons hit harder per swing; abilities normalised so no ability edge | swing dagger 1.8 s, 1h ~2.6 s, 2h 3.6 s; normalisation 1.7/2.4/3.3 s. [forum](https://us.forums.blizzard.com/en/wow/t/weapon-speed-normalization/1834441) | secondary source, melee range per class UNVERIFIED |
| Roblox | Anecdotes only | [Esealia devlog](https://devforum.roblox.com/t/the-esealia-project-devlog-2/2017796) | not authoritative |

Patterns the sources support (qualitatively): longer reach is paid with longer windup/recovery; short weapons get speed, crit or interrupt; slower weapons deal more per hit; spears get safety (attack from behind a shield, thrust bonus). A minimum-range blind spot for long weapons is plausible but **has no source** [A].

### 7.2 Constraints that shape the proposal

- [V Combat.luau / Adapter.luau:102-103,126-127] Server range is a single 9 studs today and cooldown 0.6 for every tool.
- [V docs/MELEE-ANIMATION.md:326-327] `hitDelay` at or below about 0.15 s. Windup therefore cannot be lengthened to pay for reach without breaking the animation timing rule. Compensation goes into **cooldown/recovery, minRange and guard**, not windup. [P]
- [V docs/MELEE-ANIMATION.md:334] The client send spacing is `0.6 + 0.05` and is coupled to the server cooldown; a per-weapon cooldown must also change the client gate.
- [V Combat.luau:211-216] The cooldown of the **currently equipped** weapon is applied against the last swing time, so switching from a slow to a fast weapon skips the slow weapon's recovery.

### 7.3 Proposal per weapon class (all placeholders)

DPS index = `damageMult / cooldown` (damageMult relative to a sword with the same rarity roll). Sword baseline `1.00 / 0.60 = 1.667`.

| Class | Reach (studs) | Cooldown (s) | minRange (PvP only) | Target DPS vs sword | damageMult = target index x cooldown | Guard (blockMitigation) | bonusArmor (flat, placeholder) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Dagger | 7 | 0.45 | 0 | +10% (1.833) | 0.825 | low 0.20 | 2 |
| Sword / mace-light | 9 | 0.60 | 0 | 0% (1.667) | 1.000 | high 0.50 | 5 |
| Axe | 9 | 0.70 | 0 | 0% | 1.167 | medium 0.35 | 4 |
| Hammer / mace / club | 9.5 | 0.95 | 0 | 0% | 1.583 | medium 0.30 | 4 |
| Spear / polearm | 11 | 0.85 | 2 (PvP only) | -10% (1.500) | 1.275 | low 0.15 | 3 |
| Staff (melee use) | 10 | 0.80 | 0 | 0% | 1.333 | medium 0.30 | 3 |
| Bow | separate ranged path ([V Combat.luau:299-365]) | own `weaponCooldown` | n/a | out of scope here | n/a | evade-style value 0.10 (damage taken while drawing; placeholder, no block) | 2 |

All guard and `bonusArmor` values are [P] placeholders so that every class carries both an attack and a defence value (owner decision new 2); none is tuned. Bow and staff get a small flat `bonusArmor` instead of a strong guard.

Maths: `damageMult = targetDPS x cooldown`. Dagger: 1.833 x 0.45 = 0.825. Axe: 1.667 x 0.70 = 1.167. Hammer: 1.667 x 0.95 = 1.583. Spear: 1.500 x 0.85 = 1.275 (target 0.90 x 1.667 = 1.500). Staff: 1.667 x 0.80 = 1.333. Per-hit damage rises with slowness, DPS is within +10% (dagger) and -10% (spear) of the sword. Time-to-kill is the inverse of DPS: dagger 1/1.10 = 0.909 (-9.1%), spear 1/0.90 = 1.111 (+11.1%), both inside the +-15% TTK criterion of 7.6 (ignoring hit-count quantisation, which the playtest measures).

Why:
- Dagger gets a **DPS premium** (+10%) in addition to speed, because it must close inside the spear's reach and has low guard (0.20, only slightly above the spear's 0.15, which is the lowest); speed alone leaves the dagger with the same DPS but more risk. [P]
- Spear pays for +2 reach with -10% DPS (per-hit damage is actually higher, damageMult 1.275, because the cooldown is longer; the price is the cooldown and the DPS, not per-hit damage), a longer cooldown/recovery (0.85 s), a lower guard (0.15) and, for PvP, a 2-stud blind spot (`minRange`). [P]
- `minRange` is **only meaningful for PvP/players**: in PvE mobs stop closing at their attack range of about 5 studs ([V src/shared/SurvivorCore/systems/Mobs.luau:338], [V src/shared/Eldoria/SurvivorCoreAdapter.luau:108]), so a mob never stands inside a 2-stud blind spot and `minRange` 2 does almost nothing against it. PvE compensation therefore rests on cooldown/recovery (and the resulting -10% DPS), low guard and a narrow thrust-only arc (no sweep) [P]. The arc needs a facing check that does not exist: targeting in [V src/shared/SurvivorCore/systems/Combat.luau:161-199] has no facing test, so the arc is a required vendor change (row 10 of 7.4, slice 1b); without it, drop the arc from the compensation. Option: tie `minRange` to a mob-stop distance (for example 4 studs, just under the 5-stud hold) so it bites in PvE; note that even 4 studs barely bites when mobs hold at about 5 studs (a 1-stud margin, within normal positioning jitter), so a PvE blind spot needs a value at or above the hold distance, which would make the spear unusable against mobs. This is a playtest question, not a decision.
- Hammer gets +0.5 reach and the slowest cooldown, so its per-hit burst is highest.
- Other values fall out of the existing 9-stud baseline; ranges are placeholders for the playtests.

### 7.4 Required code changes (full list)

| # | Change | Where | Why |
| --- | --- | --- | --- |
| 1 | Add per-definition fields and read them in `weaponFields`: range, cooldown, minRange, guard, damage range. | [V Adapter.luau:115-129] | Today every Tool gets 9 / 0.6. |
| 2 | Extend `DefinitionRegistry` specs and tests for the new fields (bounds, finite numbers, enum class). | [V DefinitionRegistry.luau:518,805] | Content validation at load. |
| 3 | Per-player **last swing end** rule: store `nextReadyAt = now + cooldown(weapon used)`; a swing is accepted when `now >= nextReadyAt`; share the table with the bow path. | [V Combat.luau:43,211-216,316-317,414] | Prevents hammer-to-dagger swap skipping recovery. |
| 4 | `minRange` (PvP-only) in targeting: skip player candidates closer than `minRange` (a spear cannot hit a player hugging the wielder); not applied to mobs. | [V Combat.luau:161-199] | Blind-spot compensation. |
| 5 | Resolver hook for instance-resolved damage/range/cooldown/guard (4.4). | [V Combat.luau:76-92,211,218,219] | Rolled values. |
| 6 | Guard mechanic and shared component (6.2); directional extension (6.3). | [V IncomingDamage.luau:30], [V Mobs.luau:214], [V Combat.luau:148], [V Port.luau:1492] | Defence value. |
| 7 | Client timing: replace the fixed 0.6 + 0.05 gate with the per-weapon cooldown delivered in the server-owned weapon snapshot (ADR-0011 owner-scoped snapshots, prediction presentation only [V docs/adr/0011-...md:15]); update `MeleeCombo`, tests and MELEE-ANIMATION.md:332-334. | [V docs/MELEE-ANIMATION.md:332-334] | Client spacing coupled to cooldown. |
| 8 | Animation `hitDelay` per weapon stays <= 0.15 s (validated by `MeleePoseData.validate`). | [V docs/MELEE-ANIMATION.md:326-327] | Rule already enforced. |
| 9 | Vendor fallbacks 0.6/8/10 differ from adapter range 9 ([V Combat.luau:211,218,219]); remove or document so a missing field cannot silently give range 8. | Combat.luau | Conflict 11. |
| 10 | Thrust-only narrow arc for the spear: add a facing check (angle between wielder look vector and target direction within the arc) to targeting. Since 2026-12-29 every melee weapon has the common 120 degree front arc; the narrower arc for the spear is not built. Drop it if not built. | [V Combat.luau:161-199] | Spear PvE compensation (7.3). |

### 7.5 Server tolerance for latency

- [A] Roblox default walk speed is 16 studs/s; at 100 ms one-way latency a target can move about 1.6 studs.
- [P] The server may add a slack `slack = min(HARD_CAP, walkSpeed x rttEstimate / 2)` to the **range check only**, with `HARD_CAP` a constant (placeholder 2 studs). `rttEstimate` is measured by the server (ping round trips it already controls), **never client-reported**; unmeasured or failing measurement means slack 0. The slack never applies to `minRange` or damage.
- [P] Pass criterion is therefore a statement, not an exact figure: accepted range error stays inside `reach + HARD_CAP` at any RTT, and a swing at reach + HARD_CAP + 1 is rejected at every RTT in the test.

### 7.6 PvE criteria (primary)

`FriendlyFire` is false by default ([V CombatConfig.luau:22]), so players do not duel in the live place; PvE is primary. Criteria (placeholders to be replaced after the first data run):

| Criterion | Pass |
| --- | --- |
| Hits-to-kill on each reference mob (same rarity, same gear tier) | Within +-15% of the sword's time-to-kill (`hits x cooldown`) for every class. |
| Damage taken while killing a reference mob | Within +-20% of the sword; spear and dagger measured separately. |
| Per-class pick rate in human tests | No class below 10%. |
| Spear kiting: share of kills with zero damage taken | Not above 25% more than the sword. |
| Dagger survivability | Dagger kill streaks with damage taken within +-20% of sword; dagger must not need bonus rarity to compete. |
| Range acceptance under RTT 100 and 200 ms | Inside `reach + HARD_CAP`, rejects beyond (7.5). |
| Swap exploit | Hammer-to-dagger swap does not shorten the total time between swings below the hammer cooldown. |

### 7.7 Duel matrix (secondary)

Needs `FriendlyFire` on, **in the disposable test place only**, never the live place. Scripted bots with recorded server telemetry. Pairwise class win rate 40-60% at equal rarity and gear; spear vs dagger no more than 60% either way; time-to-kill ratio between 0.8 and 1.25; share of hits landed from outside the opponent's reach at most 25%. Duel results alone never change numbers; they must agree with the PvE criteria.

### 7.8 Playtest plan

1. Build the numbers into definitions in a disposable Studio place; no live-place change.
2. Scripted run: N=200 PvE fights per class per reference mob, record hits, damage dealt/taken, kill time (server telemetry, [A] telemetry scaffolding must be built).
3. Human run: at least 5 playtesters, 20 minutes each, free class choice, record pick rate and a survey.
4. Latency run with simulated RTT 100/200 ms.
5. Decision: adjust cooldown/damageMult/reach by <= 0.05 per iteration, rerun; freeze numbers only when all 7.6 criteria pass twice in a row.
6. Record the results with date, build and place id in the plan comment; only then mark values as tuned.

Test limits: static or Lune tests cannot prove feel, hit registration or latency behaviour; a bot cannot judge fun; the duel matrix is a diagnostic. See section 13.

## 8. Visual states and Blender-session requirements

### 8.1 Wear stage

[P] `WearStage` derived server-side from `durability / maxDurability`:

| Stage | Fraction | Look |
| --- | --- | --- |
| clean | > 0.60 | original |
| scuffed | 0.30 to 0.60 | light scratches |
| rusty | 0.01 to 0.30 | rust mask |
| broken | 0 | rust + damage; stats x0.5 ([V ItemRules.luau:72]) |

Thresholds are placeholders.

### 8.2 State transport

- [P] The server stamps the attributes `Rarity` and `WearStage` on the materialized Tool/Model. They are **display attributes derived from server state**; identity stays with the definition id and the uid. **Never `Instance.Name`** (ADR-0006 [V docs/adr/0006-...md:15] forbids Instance.Name as identity; ADR-0012 [V docs/adr/0012-...md:23] visual replacement must not change definition or instance ID).
- [P] The client reads the attributes and applies tint/overlay. The client never decides rarity or wear.

### 8.3 Blender requirements

| Requirement | Source |
| --- | --- |
| One Model `Handle`, one UV layer, 1024 maps (512 small) | [V external WEAPON-ARSENAL.md:27-37 (other worktree)] |
| UVs inside 0..1, single UV set, overlaps allowed, no UV tiling | [V docs/TRIM-SHEET-CONVENTION.md:13] |
| One material per mesh object | [V docs/TRIM-SHEET-CONVENTION.md:14] |
| SurfaceAppearance maps: ColorMap, NormalMap, RoughnessMap, MetalnessMap, EmissiveMask; up to 1024; maps not scriptable at runtime | [V docs/TRIM-SHEET-CONVENTION.md:11-12] |
| Triangle cap 3000 for hero modules; arsenal "up to 3000 (owner to confirm)" | [V docs/TRIM-SHEET-CONVENTION.md:31], [V external WEAPON-ARSENAL.md:27-37] |
| Rust mask: an extra grayscale mask inside the same 0..1 UV set | [P] |
| Emissive mask only for Epic/Legendary Look tiers and named weapons | [V external WEAPON-ARSENAL.md:27-37] |
| Optional child parts named `*_Gem` for rarity gem sockets | [P] |
| Pivot at grip, collision simplified, scale 1 stud = 0.28 m | [V external WEAPON-ARSENAL.md:27-37], pivot [P] |
| Emissive via `EmissiveStrength` / `EmissiveTint` script-changeable; `EmissiveMaskContent` only at edit time | [V docs/ASHLANDS-KIT.md:132-134] |
| Wear/rust overlay recommended but not implemented in the arsenal | [V external WEAPON-ARSENAL.md:239-241] |

### 8.4 State effects (mostly ASSUMPTION)

| State | Approach | Status |
| --- | --- | --- |
| Uncommon | subtle `SurfaceAppearance.Color` tint | [A] |
| Rare | edge highlight (a `Highlight` instance outline) | [A] unverified |
| Epic | edge glow | [A] |
| Legendary | emissive mask + `*_Gem` parts + particles | [A] |
| Wear | tint, or swap to an alternate pre-uploaded ColorMap | [A] |
| Enchant | element particles | [A] |

**ASSUMPTION needing Studio proof in a disposable place**: whether a `SurfaceAppearance.Color` tint multiplies the ColorMap as expected, whether swapping ColorMaps at runtime is possible (maps need uploaded assets; upload needs owner approval [V docs/TRIM-SHEET-CONVENTION.md:11]), and how many `Highlight` instances are affordable in a crowd. Slice 4 proves one weapon before any scale-out. Vertex-colour multiplication into SurfaceAppearance is stated as unverified in the trim-sheet doc ([V docs/TRIM-SHEET-CONVENTION.md:15]).

## 9. Loot, collection, vendor, repair, trade

### 9.1 Loot

- [P] Per-faction server-side drop tables (weights, min/max, an optional per-enemy rarity bonus; named drops from specific bosses). Rarity roll via an injected RNG with the ordinary table of 5.1. Probabilities never replicate ([V docs/adr/0006-...md:15]).
- [P] A created instance enters the player's record; the loot grant must be one all-or-nothing operation (ADR-0005 [V docs/adr/0005-validate-commands-at-the-authoritative-server-boundary.md:15]: scoped op ids). Today loot grants are count-based ([V EldoriaServer.server.luau:806-813]).
- [P] Chest loot ([V EldoriaLootChests.server.luau:27-40]) stays unchanged until the instance carrier exists.
- Collection log/codex [P]: server-owned set of definition ids a player has obtained, keyed by definition id (not uid); a client view only. Needs persistence (#12) before it is more than session state.

### 9.2 Vendor sell and repair

- [V docs/ITEM-SYSTEM.md:39] `value(B, c) = floor(B x V x (max+dur) / (2 max))`. [P] NPC buyback uses this value. [V docs/ITEM-SYSTEM.md:40] Gold repair quote is a full repair; a repair kit restores `min(missing, ceil(max/2))`; the no-profit sweep is for gold only, kit price undefined.
- [V src/server/ItemRules.luau:271-280] `ItemRules.value(baseValue, c)` takes `baseValue` as an input and cannot see affixes. [P] A per-instance affix cannot be priced through the definition value alone: the instance computes `baseValue = definition baseValue + affix value terms` (each affix row carries a value term; fixed named weapons carry their own `baseValue`) and passes that to `ItemRules.value`, not a new formula. [V src/server/ItemRules.luau:376] `ItemRules.repairQuote(c, method, baseValue)` takes the same `baseValue`. [P] Rule: sell value and repair quote must use the **same integer instance base** (one computed `baseValue`, floored once, passed to both `value()` and `repairQuote()`); otherwise repair-then-sell can profit through rounding or a different base.

### 9.3 Disappearance rule (FR-109)

- [V sys42 FR-109:35] acceptance line "limited-use gear disappears at zero"; [V FR-109:36] "repairable gear follows documented broken-state rules"; [V docs/ITEM-SYSTEM.md:11,38] ItemRules never destroys gear and stops charges at 0.
- [P] Recommendation: weapons and armour become **broken at durability 0 and are never destroyed** (50% stats, ItemRules rule); **charges stop at 0 without removing the item**; only consumable, explicitly limited-use items (potions, scrolls) disappear when used up. Reason: gold-sink repair and trading value need the item to persist, and silent item loss feels unfair. FR-109 text needs an owner-approved wording change (do not edit FR pages here; section 16, conflict 3). FR-109's wording also says "limited-use weapons" (limited-use gear); it is unclear whether that means durability running out or charges. [A] Reading: weapons are limited by durability (broken, repairable), not removed; only consumables are limited-use in the disappearing sense. The owner must confirm.

### 9.4 Trading

- [P] Trade by `uid` through server-authoritative transactions: both sides' instance records are planned, validated and committed together (AGENTS.md: plan critical multi-item mutations before committing). Idempotency by op id.
- **Blocked** until #12 durable profile, SC-01 and ADR-0018 conditions: [V docs/ITEM-SYSTEM.md:48] "Trading of enchanted or rare gear is blocked until durable trading is allowed"; [V AGENTS.md] durable trading stays blocked until #12 and recovery tests pass; [V docs/adr/0010-...md:15] trade/ownership transitions must be durably committed or recoverable before confirmation.
- [V docs/adr/0018-monetization-policy.md:28,35,36] paid-item trading needs `IsPaidItemTradingAllowed` and owner approval; `PolicyGate` fail-closed; paid random loot never. [P] Gold-only trade first; no paid random outcomes.
- [V FR-008:25, FR-009:25, FR-050:25] trade eligible items, cross-server marketplace, confirm identical trade terms are draft requirements. FR-050 maps to the "both sides see identical terms" confirmation step.
- [V docs/adr/0021-eldoria-owned-ground-bags.md:13] ground bags are session-only, and [V docs/INVENTORY-DESIGN.md:175] dropping instances to the world is refused today; a safe design needs bag records, not count-only bags.

## 10. Anti-cheat and authority [P]

- Server rolls rarity, damage and affixes; the client sends intent only (equip, swing, guard, sell, trade offer).
- Server derives damage, range, cooldown and prices from definition + instance; never from a client-reported value or attribute. The resolver maps Tool to uid from server state only (4.4).
- Range, cooldown and `minRange` are checked server-side. Latency slack: capped constant; RTT measured by the server; never client-reported (7.5).
- No duplicate state on reject: a failed roll, sell or trade changes nothing. Idempotent op ids with expected `rev` (uses [V docs/ITEM-SYSTEM.md:42]).
- Instance uids are server-generated; any uid from a client is looked up in the sender's own records only; foreign or unknown uids fail.
- Loot tables, affix pools and roll weights stay on the server.
- Tooltip is a server snapshot; the client may show predicted stats for presentation only and reconciles stale or rejected revisions (ADR-0011).
- Rate limits and bounds for every new remote (sell, repair, equip).

## 11. Reuse decision

| Option | Assessment |
| --- | --- |
| SurvivorCore `Registry`/`Inventory` as the only owner | The vendor Inventory defers durability ([V Inventory.luau:23-24]), Registry has no schema/problem lists ([V docs/DEFINITION-REGISTRY.md:20-34]). |
| Own parallel inventory | Rejected: AGENTS.md demands one canonical inventory authority. |
| [P] Chosen | Standalone `DefinitionRegistry` core for validated definitions; the live inventory stays the vendored SurvivorCore authority behind the port; instances live in a new Eldoria-owned **instance store** behind the same port (one authority per concern, ADR-0017 [V docs/adr/0017-...md exists]). |

- [V AGENTS.md "Before changing code" 4] read `docs/REUSE-STRATEGY.md` and the issue reuse gate before implementation. This design does not replace that gate; slice work must record the reuse decision in the implementation-plan comment of the issue.
- ProfileStore is selected but unwired ([V ADR-0019 file name docs/adr/0019-profilestore-adopted-as-eldoria-code.md]); the instance store must plug into the profile of #12 rather than add a second framework.
- No new external dependency. Coordinate with #18/#40 and #12 (AGENTS.md).

## 12. Slice plan

| Slice | Content | Depends on | Blocked by | Evidence needed |
| --- | --- | --- | --- | --- |
| 1 | Schema fields + per-weapon stats + server damage from definition; registry/spec tests. No instances. | none | owner decisions d and g | Lune tests (DefinitionRegistry cases, adapter cases), the AGENTS.md verification commands (`stylua --check src tests scripts`; `selene src tests/shared tests/engine`; `lune run scripts/compile-source.luau`; `luau-lsp analyze --platform=standard tests/shared`; `lune run tests/run.luau`; `rojo build default.project.json --output builds/code-snapshot.rbxl`; `rojo build tests.project.json --output builds/engine-tests.rbxl`; `lune run scripts/validate-source-inventory.luau`), plan-comment update. `make check` and `scripts/check.ps1` do not exist in this repository. |
| 1b (part done, Lune only: reach, cooldown, damage index, last-swing rule, client timing; **open: `minRange`, thrust arc, Studio run**). Deviations: the class index is a table in `WeaponStats.luau`, not a row field, because it is one value per class (reach and cooldown do stay in the rows); bows do not share the swing table (7.4 row 3), pinned by `CombatBowGateCases`; the client reads `weaponCooldown` from the item definition, not from a snapshot (7.4 row 7) | Per-weapon reach/speed server change: `weaponFields` reads fields; last-swing-end rule; PvP-only `minRange` in targeting; spear thrust-arc facing check (7.4 row 10, required vendor change in Combat.luau targeting); client timing; tests. Ships with **placeholder values held in data** (definition rows), no code constants; the playtest (7.8) then tunes data only. | 1 | none (playtest tunes data after 1b) | Lune tests (cooldown swap, minRange, bounds), engine-test artifact built (build is not execution), Studio run in a disposable place. |
| 1c | Guard/block mechanic (non-directional first), shared guard component; **weapon `bonusArmor` term added to the armor total** (6.2; `totalArmor` ignores weapons today); directional follow-up needs attacker data (6.3). | 1 | design review of stamina cost | Lune tests with fake clock; disposable Studio run. |
| 2a-lite (done, Lune only) | Session-only derived instances: rarity, damage roll, condition, damage resolver, tooltip payload. Precedes the carrier; rolling is safe before it because the records are deterministic and cannot be rerolled by drop, stash or death. | 1 | none | `tests/shared/WeaponInstancesCases.luau`; Studio run open. |
| 2a | **Instance carrier** surviving drop/stash/death: per-unit records with `uid`, resolver hook. Must come **before rolling**, because [V EquipmentOwner.luau:460-485] strips extras on death and drops/stash count-only ([V docs/INVENTORY-DESIGN.md:175,243-244]). **Until #12, instances are session-only.** | 1 | ADR (e) accepted; design of ground-bag records | Lune tests: death drop, stash round trip, rebuild keeps uid; no duplicate on reject. |
| 2b | Roll + persistence. | 2a | #12, ADR-0019 wiring, save writes OFF | Roll golden tables, persistence recovery tests, migration. |
| 3 | Hover tooltip with the UI team (issue #93 [A] number from the brief, not re-checked here); do not build the UI in this slice. Data contract: server snapshot fields. | 2a | UI team | Contract tests (Lune); Studio check by the UI team. |
| 4 | Visual states proven on **one** weapon in a disposable Studio place (tint, overlay, glow, rust mask). | art assets | owner approval for uploads | Screenshots/notes; verification limits recorded. |
| 5 | Trade/sell: NPC sell first (gold), then player trade by uid. | 2b | #12, SC-01, ADR-0018, PolicyGate wiring | Recovery tests, idempotency tests, review. |
| 6 | Durability wiring: wear from hit/blocked/harvest/struck events, repair, broken state. | 2a | 1c for the blocked event | Lune tests with fake clock, wear caps. |

## 13. Test strategy and limits

- [V docs/TEST-STRATEGY.md:16,25-38] Lune is the fast suite; the engine artifact is "build passed, native execution not yet run"; disposable Studio only; never production data.
- Lune pure tests [P]: roll tables with fake RNG (golden outputs for fixed `u` values), ordinary-table validation (Legendary weight 0, fail-closed), affix budget invariants (5.5), name generation seeds, resolver output for definition + instance + wear, cooldown swap rule with a fake clock, `minRange`, guard mitigation, directional guard arcs, uid uniqueness and ownership checks, `ItemRules` condition cases (the runner loads `ItemRulesCases`: [V tests/run.luau:820-824]).
- Mutation check [P]: a test that **raises** the Legendary weight above zero in an ordinary table and confirms load validation rejects the table (Legendary weight must be 0), and that the caller check still never lets an ordinary roll return Legendary (lowering an already-zero weight would test nothing). Rarity upgrade / mutation mechanics [P]: ordinary mutation or upgrade rolls use the same ordinary table (Legendary weight 0) and **cannot produce Legendary**; the Legendary weight is raised only via fixed named definitions (`fixedRarity = "Legendary"`), never through a mutation path.
- Studio-only items (cannot be proved in Lune): hit registration under latency, animation timing, tooltip layout, SurfaceAppearance tint/glow/overlay, `Highlight` cost, crowd performance, feel of the balance.
- A `rojo build` artifact proves compilation only; it is never reported as execution (AGENTS.md).
- Fixtures: no production player data; chests and drops use synthetic tables.

## 14. ADR proposal (not filed, number unassigned)

Title: **ADR-00NN Owned weapon instances: server-rolled rarity, affixes and condition**

Outline:
1. Context: definitions are count-based; `ItemRules` has Condition but no id; rolled stats have no path into combat.
2. Decision: three layers (definition, owned instance with uid, presentation); resolver hook in combat; ordinary rolls capped at Epic with fixed Legendary; affix power budget; instance store behind the port; instances session-only until #12.
3. Alternatives: extras on GridInventory entries only (lost on death/stash); rewrite the vendored Inventory; client-side rolls.
4. Consequences: new instance store, vendor Combat changes, death/stash/ground-bag redesign, tooltip data contract.
5. Conflicts: ADR-0006 identity, ADR-0009 cost model, ADR-0010 recoverable transactions, ADR-0018 paid items, ADR-0022 grid cells; none bypassed.
6. Test plan and rollout: slices in section 12.

## 15. Traceability and decisions

### 15.1 FR/BB

| ID | Title (from the wiki page) | Status | This design |
| --- | --- | --- | --- |
| FR-008 | Trade eligible items [V FR-008:25] | draft | `tradeable` per definition and instance; section 9.4. |
| FR-009 | Buy and sell items across servers [V FR-009:25] | draft | out of scope; needs #12 and a marketplace design. |
| FR-039 | Show remaining durability and magical uses [V FR-039:25; acceptance :29-30] | draft | tooltip fields (slice 3) from server snapshot. |
| FR-050 | Confirm identical trade terms [V FR-050:25] | draft | trade step in slice 5. |
| FR-108 | Define item identity, rarity and trade eligibility [V FR-108:31; acceptance :34-36] | draft | definition id + uid + rarity; sections 4-5. |
| FR-109 | Equipment durability, limited use, magical charges [V FR-109:35-36] | draft | section 9.3; conflict 3. |
| FR-137 | Character preview, item tooltips, gear comparison [V FR-137:28] | draft | slice 3; compare compatible slots, damage/protection, rarity, durability. |
| BB-018 | Item and recipe model | current | "No persisted unique item instances, grid metadata, rarity schema or durability/charge fields yet" [V BB-018:24]; target model fills it. |
| BB-024 | Weapon tool and item visual prototypes | current | six tool defs; visual layer 8. |
| BB-036 | Responsive spatial inventory and equipment UI | target | tooltip slice 3. |

Rule [V AGENTS.md]: keep Systems42 IDs stable and update Markdown and typed building blocks together; this doc changes neither.

### 15.2 Owner decisions summary

| ID | Decision | State | Recommendation |
| --- | --- | --- | --- |
| a | per-instance rolled rarity, named fixed | taken | adopt as 4-5 |
| b | per-weapon speed/reach, values from playtests | taken | section 7 |
| c | prefix/suffix affixes | taken | section 5 |
| new 1 | Rare+ names | taken | 5.4 |
| new 2 | attack and defence on every weapon | taken | section 6 |
| new 3 | reach balance | taken | section 7 |
| d | registry standalone vs wrapper | open | standalone core + one-way feed |
| e | ADR | open | yes, section 14 |
| f (new) | FR-109 disappearance wording | open | broken at 0, never destroyed (9.3) |
| g (new) | Water as element (L02) | open (arsenal :266 per fact base) | decide before slice 1 so the schema enum is final |

## 16. Documentation conflicts (not edited here)

| # | Conflict | Evidence |
| --- | --- | --- |
| 1 | BB-018 "no rarity schema" vs `ItemData.rarity` labels and `ItemRules.Rarities`. | [V BB-018:24], [V ItemData.luau:50,314-322], [V ItemRules.luau:40-67] |
| 2 | Arsenal fixed Look tier vs per-instance rolled rarity. | [V external arsenal:11-14], [V docs/ITEM-SYSTEM.md:33]; resolved in 5.6 |
| 3 | FR-109 "disappears at zero" vs ITEM-SYSTEM "never destroyed". Also unclear whether "limited-use" means durability or charges. | [V FR-109:35], [V ITEM-SYSTEM.md:11,38] |
| 4 | UI-DESIGN says rarity display-only and four tiers vs ITEM-SYSTEM five tiers and server-side rarity. | [V UI-DESIGN.md:23-25], [V UiTheme.luau:29-36] |
| 5 | Earlier brief "no tooltip on main": hotbar tooltip exists, grid tooltip missing. | [V UiKit.luau:836-930], [V INVENTORY-DESIGN.md:196] |
| 6 | ITEM-SYSTEM "no per-instance home" vs GridInventory extras, which exist but are lost in drop/stash/rebuild. | [V ITEM-SYSTEM.md:12], [V INVENTORY-DESIGN.md:107-108,175,243-244] |
| 7 | INVENTORY-DESIGN equipped items occupy no cells vs ADR-0022 materialized Tools take cells. | [A] INVENTORY-DESIGN.md:14,97 not re-confirmed (line 14 lists slots, line 97 is a different rule), [V ADR-0022:22] |
| 8 | ITEM-SYSTEM "rare gear trade blocked" vs ItemData default `tradeable` true and no rarity-keyed code path. | [V ITEM-SYSTEM.md:48], [V ItemData.luau:314-322] |
| 9 | ITEM-SYSTEM cites ADR-0009 for "no refund API"; ADR-0009 requires an explicit refund/cancel policy. | [V ITEM-SYSTEM.md:41], [V adr/0009:15] |
| 10 | AGENTS.md says to read `sys42/method/AGENTS.md`; the folder is generated and git-ignored, so its absence in a worktree is expected (run `python scripts/setup-systems42.py` as AGENTS.md says; not run here). Not a doc defect. | [V .gitignore:29], [V sys42 directory listing] |
| 11 | Fixed `MELEE_COOLDOWN` 0.6 is coupled to the client send spacing; vendor fallbacks 0.6/8/10 differ from adapter range 9. | [V MELEE-ANIMATION.md:334], [V Combat.luau:211,218,219], [V Adapter.luau:102] |
| 12 | ADR-0020 survival hardcore-only vs inventory drain not mode-gated (adjacent, out of scope). | [A] fact base, EldoriaSurvivorCorePort.luau:1286-1326 not re-read |
| 13 | Arsenal has an extra row H16 (Baselard) outside the 100. | [V external arsenal:85] |
| 14 | Arsenal Legendary L02 uses element "Water", missing from `ItemRules.ELEMENTS`; arsenal itself notes Water is not an enchant element and asks the owner. | [V external arsenal:208,213-214,266], [V ItemRules.luau:69] |

## 17. Sources

Project (this worktree): `AGENTS.md`; `docs/ITEM-SYSTEM.md`; `docs/INVENTORY-DESIGN.md`; `docs/INVENTORY-PROTOCOL.md`; `docs/MELEE-ANIMATION.md`; `docs/COMBAT-FEEDBACK.md`; `docs/DEFINITION-REGISTRY.md`; `docs/UI-DESIGN.md`; `docs/TRIM-SHEET-CONVENTION.md`; `docs/ASHLANDS-KIT.md`; `docs/TEST-STRATEGY.md`; ADR-0005, 0006, 0009, 0010, 0011, 0012, 0017, 0018, 0019, 0022 under `docs/adr/`; sys42 wiki pages FR-008, 009, 039, 050, 108, 109, 137 and BB-018, 024, 036 under `sys42/spec/wiki/`.
Code read: `src/shared/Eldoria/{ItemData,SurvivorCoreAdapter,EquipmentCore,InventorySchema,DefinitionRegistry,UiTheme}.luau`; `src/server/{ItemRules,EquipmentOwner,EldoriaServer.server,EldoriaLootChests.server,EldoriaSurvivorCorePort,PolicyGate}.luau`; `src/shared/SurvivorCore/systems/{Combat,Mobs,IncomingDamage,Inventory}.luau`; `src/shared/SurvivorCore/shared/CombatConfig.luau`; `src/client/{UiKit,EldoriaHotbar.client}.luau`.
External reference (read-only, other worktree): `.claude/worktrees/weapon-export/docs/WEAPON-ARSENAL.md`.
Web (cross-game, section 7.1): links listed in that table; none re-fetched in this task.

## Weapon picker (Studio only)

Status: implemented, Lune-tested with fakes, NOT run in Studio.

- **Use**: `U` opens a panel with a tab per weapon type, shields and ammunition. A click puts the item on: a weapon into
  `weapon2` and the hand, a shield into the offhand; ammunition is filled up to 99 and shot from then on
  by every weapon it is made for (`ItemData.ammoFor`: arrows for bows, bolts for crossbows); other weapons keep their own.
  The server alone writes the choice (player attributes `EldoriaTestArrow` and `EldoriaTestBolt`, one per ammunition class) and installs `Combat.setAmmoResolver` in Studio only.
- **It deletes items**: copies of the picked id in the backpack and, when there is no room, other weapons and shields
  there (in id order) go before the grant, also if the grant is then refused. The piece in the hand and the worn pieces
  stay until the new one is equipped (`Port.equip`, one atomic swap); only then is the replaced piece deleted (starter
  tools are kept). Test sessions only.
- **Enemies**: "Training dummy" (5000 health, no damage, anchored), "Attacker" (a bandit), "Remove enemies". At most 5 on
  the server (then the picker answers "enemy limit reached"), on any floor 12 studs in front of the player, so also in the hub.
- **Switch**: `TestPicker.isEnabled(RunService:IsStudio())` is the first statement after the requires of
  `EldoriaTestPicker.server.luau`; a live server creates neither the remote nor the enemy spawn function. The client sends only an
  id; the server checks the id, rate (0.3 s), load state, life and the grant gate.
- **Items without another source**: `BowElfYew`, `BowOrcHorn`, `CrossbowDwarfHeavy`, `StaffElfMoonwood`,
  `StaffHumanArchmage`, `ShieldHumanHeater`, `ShieldElfLeaf`, `ShieldDwarfIronbound` and `ShieldOrcScrapwood` copy the
  values of the existing bow, crossbow, staff and shield. They are placeholders: no recipe, loot or shop entry, no icon
  image. They show uploaded meshes (`CodeWeaponMeshes`), prototypes only as fallback; the look is unverified in Studio.
- **Precondition for #12**: remove `TestPicker.luau`, both `EldoriaTestPicker` scripts, the test enemy block of
  `EldoriaServer` and `Port.publishInventory` before save writes are enabled.
