# Starter camp, secure stash and land/upgrade expansion: research and implementation plan

Status: plan only (2026-12-22). No gameplay code. Not committed. Extends `docs/HUB-HIDEOUT-DESIGN.md` (sections 3-8, 13, 16). All save writes stay OFF and no purchase or durable trade is enabled until #12 and the recovery/authority tests pass (AGENTS.md release gate).

Labels: **[S]** = from a cited source, **[Y]** = my own synthesis or existing repo fact, **[?]** = unverified.

## 1. Research (sourced vs. synthesis)

Source quality is weak: primary wikis blocked fetches, so most facts come from third-party guides without visible dates. Verify before using any number in balance.

### 1.1 Escape from Tarkov
- **[S] Editions gate stash size.** Standard 10x28 / Prepare for Escape 10x48 / Edge of Darkness 10x68 (Gamepur, https://www.gamepur.com/guides/every-escape-from-tarkov-edition-and-what-they-include); another guide gives Standard 10x30, Left Behind 10x40 (https://widgets.sportskeeda.com/esports/how-upgrade-stash-space-escape-from-tarkov). The sources conflict; **[?]** exact sizes. Prices differ by page ($50 / $82 / $110 / $250 on https://tarkovforge.com/game-editions, undated).
- **[S] Stash upgrade made cheaper and barter trades added** (https://www.nme.com/news/escape-from-tarkov-adds-valuable-barter-trades-makes-stash-upgrade-cheaper-3008853). Costs not retrieved.
- **[S] Hideout:** about 26 modules / 68 levels; Generator first because crafts need power (https://www.ggrecon.com/guides/escape-from-tarkov-hideout-items-list/, https://blast.tv/gaming/news/tarkov-hideout-what-to-upgrade-first). Workbench has 3 levels; level 1 needs a few cheap items (https://tarkovforge.com/hideout/workbench). Requirements change between wipes.
- **[?]** Secure container, Gamma container, insurance rules, skill/trader-loyalty gates, monetisation criticism: no usable source retrieved. (Background knowledge only: stash and secure container are safe, raid inventory is at risk.)
- **[S] Exploits:** a duplication exploit resurfaced in 2022 (https://consolepcgaming.com/escape-from-tarkov-dupe-exploit-resurfaces); a vulnerability led to account deletions (https://news.instant-gaming.com/en/articles/16860-an-escape-from-tarkov-vulnerability-has-led-to-certain-accounts-being-deleted).

### 1.2 ARC Raiders
- **[S] Stash:** base 64 slots, +24 per upgrade bought with in-game coins, 5,000 coins at level 2 up to 1,500,000 at level 12 (328 slots); expeditions add +12 slots each (https://arcraiders.wiki/wiki/Stash). Cap reported as raised from 280 to 328 (https://www.theclick.gg/?p=89978). Upgrades are earned, not sold; no source found that sells stash slots.
- **[S] Workshop:** 7 stations, upgrades cost looted materials, and upgrades compete with expedition projects for stash space (https://allthings.how/arc-raiders-how-to-upgrade-workshop-stations-and-what-they-unlock/, https://gamingbolt.com/arc-raiders-guide-all-workbenches-and-how-to-upgrade-them).
- **[S] Death:** augments give a Safe Pocket whose items return to the stash; everything else is lost (https://allthings.how/arc-raiders-safe-pockets-increase-slots-and-keep-loot-on-death). Slot counts **[?]**.
- **[S] Monetisation:** premium game; cosmetics via tokens; playable without further purchases (https://store.epicgames.com/p/arc-raiders-faq-a05d87). Reward-pass state unsettled.
- **[S] Dupes:** repeated vault duplication exploits fixed in 2026 patches; bans and vault drains in July 2026 (https://www.gamesradar.com/games/third-person-shooter/embark-slaps-arc-raiders-dupers-with-bans-and-drains-their-vaults-suspensions-for-the-severe-cases-particularly-where-exploit-usage-had-a-significant-impact-on-the-in-game-economy/, https://www.pcgamer.com/games/third-person-shooter/arc-raiders-has-targeted-yet-another-duplication-exploit-just-a-couple-of-days-after-celebrating-a-drop-in-suspicious-player-accounts).

### 1.3 Synthesis for Eldoria **[Y]**
1. Stash growth earned with in-game gold/materials (ARC model); Robux only as small convenience tiers (owner decision, design doc section 17, and #80), never raid power.
2. Land is the new, Robux-eligible axis (cosmetic/space, no combat power), plus earnable plots.
3. A tiny guaranteed safe slot (ARC Safe Pocket idea) so death never feels total; already in design as the secured container.
4. Stations unlock from looted materials, tying hideout progress to raids.
5. Dupes recur for months in shipped games: idempotent operations, audit log, stash-wide invariant checks and rollback from day one.

## 2. Existing facts the plan must respect **[Y]** (from repo mapping)
- Shop and persistence are not wired at runtime: `PolicyGate`, `ProductCatalog`, `ReceiptLedger`, `ProfileStore`, `TransactionCore` are required by no runtime script. `Settlement` is wired session-only (nothing saved) through `src/server/EldoriaSettlement.server.luau`. Persistence is read-only; store `EldoriaPlayerData_v1` has no schema version.
- `Settlement` (SchemaVersion 1): `{revision, workbenchLevel 1..3, stash{capacity=20 stacks, instances[{instanceId,itemId,quantity,secured}]}, ledger<=32}`; deposit/withdraw/upgrade take `(inv, section, req, catalog, policy)`; deposit blocked unless `policy.securedItems`.
- Grid inventory (ADR 0022): 10x6, all-or-nothing gate; stash currently counts stacks, not footprints.
- Monetization: ADR 0018 nothing sellable, `PolicyGate` fail-closed, `ProductCatalog`, `ReceiptLedger` (pure). No MarketplaceService/ProcessReceipt code.
- Gaps to resolve in slices: stash 20 stacks vs design tabs; MAX_LEVEL 3 vs hideout levels 1-5; no Gold item; `withdraw` has no capacity check; name clash "StashChest" (Greenvale starter chest) vs hideout stash; no feature-flag framework (ConfigService is only planned, ADR 0023).
- Issues: parent shop epic is #6 (the owner's number is right); the shop story is #15, receipts #16, policy #17; durable gate #12; settlement #2; spatial inventory #24; stash monetization #80; identity #8; sources/sinks #10. No issue exists for hub, hideout, camp or plots.

## 3. Product rules
- Every player starts with a free **camp**: one fire pit (cosmetic) and one **secure stash box**. Owner-only; visitors never open it.
- Secure stash survives death and failed raids; only items placed in it are secured. Raid inventory is separate (#3).
- Expansion axes: (a) stash capacity (grid tabs/size), (b) camp upgrades (stations, furniture, cosmetics), (c) land plots (Homeland, design doc section 13).
- Earnable path for everything that touches capacity or power; Robux path only for convenience capacity tiers (#80 wording stays open), land packages and cosmetics. Paid items non-tradable (`ProductCatalog` rule).

## 4. Data model (definitions, versioned, stable IDs) **[Y]**

Definitions (data-driven, validated at boot, server-private costs):
- `StashTierDef { id="stash.t1".."stash.t3", gridW, gridH, tabs, source = "free"|"earn"|"robux", cost = {gold, materials{itemId=n}}, requires = {campLevel} }`
- `CampUpgradeDef { id="camp.workbench.1", kind, requires{campLevel, materials}, cost, grants{stationId|furnitureId|slotIds} }`
- `FurnitureDef { id, slotType, assetRef (prefab with provenance, ADR 0012), cosmeticOnly=true }`
- `LandPlotDef { id="plot.grid.<district>.<n>", district, tier (64|96|112), price{gold|robuxProductId}, buildBudget }`
- `ProductDef` extension in `ProductCatalog`: `productKind = "land"|"stashConvenience"|"cosmetic"`, `tradable=false`.

Owned state (profile section `camp`, schema version tracked separately from inventory v1/v2; migration is explicit):
```
camp = {
  schema = 1, revision = n,
  level = 1,
  stash = { tierId, capacity, overflow?, instances = { {instanceId, itemId, quantity, secured} } },  -- implemented (#131); grid tabs (w, h, x, y, rot) come later
  upgrades = { ["camp.workbench.1"] = { source = "settlement-v1" } },                                  -- implemented (#131); later upgrades record their opId
  placed = { [slotId] = { furnitureId } },
  land = { [plotId] = { acquiredBy = "earn"|"receipt", receiptId?, placedBuild = {...} } },
  ledger = { last N opIds -> outcome }   -- idempotency, bounded
  hideout = { stage, revision, ledger }  -- optional, implemented (#12, unwired): the purchased hideout; absent = Hideout.new()
  legacy = { section, stash }            -- unknown v1 fields, restored on the way back (#131)
}
```
Rules: definition IDs never double as instance IDs (ADR 0006); instance IDs `stash-<opId>-<n>`; no visual Instance is durable identity; `Settlement` is migrated into `camp.stash` (single stash authority, no second store - #2/#24).

Hideout in the camp record (pure, unwired, saves stay off):
- `Hideout.validate` is the one check of `camp.hideout`, live and stored. The ledger need not explain the stage, because an import raises the stage without an entry. Unknown fields are refused.
- Absent is the canonical form of a new hideout, so old records stay valid without a version bump. `CampRecord.fromSettlement` takes the hideout state as an optional input and `toSettlement` returns it next to the section.
- `camp.hideout.stage` is the only authority for the stage capacity: from the campfire on, `stash.capacity` must be the W*H of the stage (150, 240, 360). For `none` any legal capacity stays allowed.
- `stash.tierId` stays `stash.t1` at every stage. Mapping stages to `stash.t2` and `stash.t3` is open.
- `CampOps` has no grid mode and refuses a camp with a stage other than `none` (`hideout-stage-unsupported`).

## 5. Server-authoritative flow
Intent -> validate -> plan -> commit -> replicate (ADR 0005/0011):
1. **Client intent** (RemoteEvent, owner-scoped): `{opId, kind, ...}`; server checks types/bounds, rate limit (CooldownGate), session revision, ownership, and that the player is in their own camp (never a visitor).
2. **Validate** against definitions and the policy gate (flag + `PolicyGate` approved + `camp.revision` match).
3. **Plan**: build a pure plan (no mutation) - debit gold/materials, place items in grid, unlock upgrade, assign plot. Reject whole on any failure.
4. **Commit**: apply atomically on the in-memory profile through the same transaction core as inventory (TransactionCore/InventoryGate, #12); bump `revision`; record `opId` in the ledger; durable write only when saves are enabled.
5. **Replicate**: owner-scoped snapshot + revision; client predicts presentation only and reconciles stale/gapped revisions. Telemetry after commit (ADR 0023).
Status (#132, part): `src/server/CampOps.luau` covers part of steps 1-4, for deposit and withdraw only and in memory (no presence check, `PolicyGate` or `TransactionCore`): owner check, `CooldownGate` rate limit, bounded intent, revision, ledger replay (last 32 successes) and the `camp.enabled` switch (default off). It runs the existing `Settlement` rules on the camp record; an outcome that cannot be verified locks the session and may lose items but never duplicates them. Pure, unwired, Lune only; no remotes, replication, telemetry, saves or crash recovery. Once wired it replaces the `SettlementSession` stash path and never runs beside it.
Operations: `StashMove`, `StashDeposit/Withdraw` (reusing grid owner), `StashTierUnlock`, `CampUpgrade`, `FurniturePlace/Remove`, `PlotClaim` (earned), `PlotGrant` (from receipt).
Paid flows never grant from the client: `MarketplaceService.ProcessReceipt` -> `ReceiptLedger.process` -> idempotent `PlotGrant`/`StashTierUnlock(source=receipt)`; grant is recorded before returning `PurchaseGranted`; unprocessed receipts retry.

## 6. Persistence and recovery
- Profile (ProfileStore, ADR 0019/0010) holds `camp`; session lock gives single writer. Reserved server for the private camp loads profile first (ADR 0014).
- Every mutation is one transaction with a replayable journal entry (`TransactionCore`); on load, `checkInvariant` verifies: no instance duplicated, grid has no overlaps, capacity not exceeded, ledger consistent; on failure quarantine the camp read-only and alert (never auto-"fix" by granting).
- Crash between debit and credit converges to one outcome via journal replay (#12 acceptance).
- Rollback tooling: periodic profile snapshots (ProfileStore versions) and a support command to restore camp revision N.
- Anti-exploit: server-side only grid math, opId idempotency, per-operation rate limits, cross-server session lock, audit log with before/after hashes, anomaly flag on item-count jumps. Lessons from ARC dupes and Tarkov: assume duplication attempts through teleport/trade/queue races; keep trade and stash writes behind the same journal.

## 7. Gating and flags
- No runtime code is wired until the slices below pass tests. New config keys (kill switches, default OFF): `camp.enabled`, `camp.persist`, `camp.purchases`, `camp.land`. Implemented first as a pure injected config table (not a new framework); mapped to ConfigService later (ADR 0023, FR-120).
- `camp.persist` and `camp.purchases` stay hard-off until #12 slices pass and the AGENTS.md gate is lifted by the owner; `PolicyGate` must also approve (fail-closed).

## 8. Tests (pure Lune, injected fake clock/RNG; Studio engine tests only where Instances are involved)
- Definitions: validation (unique IDs, tier monotonic, costs non-negative, paid items non-tradable).
- Camp planner: golden cases for deposit/move/withdraw, grid collision, rotation, tab limits, capacity just-fits/just-over.
- Idempotency: same `opId` twice = one effect; stale revision rejected; replay after simulated crash at every step converges.
- Purchase: receipt processed once; duplicate receipt idempotent; failed grant retried; policy-off blocks.
- Migration: v1 `Settlement`/inventory -> `camp` v1 round-trip, no item loss, unknown fields preserved.
- Property/fuzz: random op sequences keep invariants (item-count conservation, no overlaps).
- Source-text guards: no client-supplied price/quantity use; no DataStore calls in frame callbacks.
- Visitor/ownership: non-owner intents rejected.

## 9. Slices (small, each behind flags, each with tests)
0. **Definitions only** (`StashTierDef`, `CampUpgradeDef`, `LandPlotDef`, catalog validation, docs). No runtime.
1. **Camp state + migration** of `Settlement` into `camp` (pure), invariants, tests.
2. **Stash planner on grid** (footprints, tabs), pure; resolves 20-stack vs grid gap and level cap gap.
3. **Operations service** (intent->validate->plan->commit) with ledger/idempotency, flag-gated, fake clock/RNG. Partly done (#132): stack-based deposit and withdraw, pure and unwired (`CampOps`); open: move, unlock, upgrade, furniture, plots, telemetry, wiring, and crash recovery (#12).
4. **Earned upgrades** (tiers, station/furniture unlock) using gold/material sinks (#10).
5. **Hub camp presentation**: starter camp objects (fire pit + stash box), `HideoutSlot` binding, owner-only prompts (no persistence).
6. **Land plots, earned path** (`PlotClaim`), plot grid assignment per district shard.
7. **Paid paths** (`PlotGrant`, convenience stash tiers) via `ReceiptLedger`/`ProcessReceipt`; only after #12, #16, #17 and PolicyGate approval.
8. **Recovery drills**: crash/replay tests, snapshot restore, audit queries.

### Slice B1 status (session logic; wired session-only on the hub since the hideout slices B2/C)
- `Settlement.layout` packs on a flat occupancy board (same first-fit rules as `GridInventory.autoPlace`; a full 10x36 house no longer stalls). `stash.capacity` is set to W*H together with the stage. `port.grid(player, stage)` is per player.
- `SettlementSession.handle` takes the intent `{ kind = "purchase", opId, expectedRevision (hideout revision), toStage }`: plan (`Hideout.plan`) -> price check -> reserve a plot (`HideoutPlots`, first purchase only, one plot >= 96 per userId) -> build the next section -> pay the price in one commit -> take it over. Grant permission is the injected `port.canPurchase`; without it nothing changes ("purchases not available").
- The stage travels as an optional field through freeze/import, the transit record, `RealmReturn` and `ExpeditionWorld` (ADR 0024). Wired later: remotes, client, plots and buildings (`EldoriaSettlement.server.luau`, `HideoutBuilder`, decisions in `HideoutRules`). Not done: Studio run evidence, saves (#12).

## 10. Proposed issue structure
- Parent: "Starter camp, secure stash and land/upgrade expansion" as a slice under #2 (settlement) / #24 (containers), not a sibling epic; links #6/#15/#16/#17, #12, #80, #8, #10.
- Children: (A) definitions and catalog validation, (B) camp state and Settlement migration, (C) grid stash planner and tiers, (D) camp operations service with idempotency and invariants, (E) earned upgrades and station/furniture, (F) hub camp presentation, (G) land plots (earn and receipt paths), (H) recovery, audit and anti-dupe drills.
- #80 keeps the Robux stash wording; this plan does not reopen it.

## 11. Owner decisions (2026-12-22: "follow your recommendations")
1. Parent stays a slice under **#2** (settlement); #24 is related (container grid), not the parent.
2. Introduce a real **Gold** currency item first (sink for upgrades, #10), instead of reusing a loot coin.
3. Hideout levels **1-5** (design) win; the old workbench `MAX_LEVEL` 3 is migrated, not kept.
4. The free tier includes a **tiny always-safe pocket** (ARC style safe pocket idea), size tuned later.
5. **One free earned plot** per profile after a progression gate (level to be tuned); further plots earned or bought.
6. Robux only for convenience stash tiers, land packages and cosmetics; **never raid power** (matches #80 and design doc section 17). Amended 2026-12-25 (owner, second version, [ADR 0018](adr/0018-monetization-policy.md)): Robux may also buy one-way bought gold, usable for the player's own upgrades, in trade and for combat gear; some pay-to-win is accepted by the owner. Still never random items; everything stays earnable.
7. Recovery/anti-dupe drills belong to #12 (slice 8).

## 12. Verification limits
Research relies on undated third-party guides; Tarkov secure-container/insurance/skill-gate facts and ARC Safe Pocket slot counts are unverified. Repo facts come from a read-only code mapping (no tests run). Nothing here is implemented or tested.

## 13. Owner decision: paid stash expansion allowed (2026-12-22, relayed by the coordinating session)

Quoted as relayed, not typed into this session by the owner: paid expansion of the secured stash space is acceptable ("other games do it too"). This extends decision 6 of section 11 (Robux for convenience stash tiers, land packages and cosmetics) and settles the open wording conflict with #80 in favour of paid capacity.

Rules that stay (design, flag-gated; nothing is sold now):
- **Earnable path stays:** every stash tier is also unlockable by progression (gold, materials, camp level); paid tiers are a convenience, never the only route (FR-007: no essential progression gated by Robux).
- **Limits:** a cap on paid capacity (proposal: paid tiers only up to the free-progression maximum plus one tier, so a player who plays always catches up; exact numbers are tuning), paid capacity is account-bound and non-tradable (ADR 0018 `ProductCatalog` rule), disclosed with price, tier size and the earnable alternative (FR-052).
- **No power:** stash capacity must have no effect on raid power, loot odds, drop tables, damage, armour or matchmaking. The secured stash holds only items; capacity is checked on the server at deposit time.
- **No random paid loot** (v1), no purchase pressure at death or extraction screens.
- **Gate:** purchases and durable trading stay disabled until #12 and the recovery/authority tests pass; implementation slices must not enable real purchases. Paid grants are wired last (slice 7), through `ReceiptLedger`/`ProcessReceipt` (#16) and an approving `PolicyGate`, with flags default OFF.

### 13.1 Proposed requirement wording (for owner approval; NOT applied)
The Systems42 rule applies: no edit of the PRD or `sys42/spec` (and nothing in `sys42/spec/inbox/`) before the owner approves the text. Findings: the phrase "no paid competitive advantage" lives in **QR-004** (PRD row `QR-004`, `docs/QUALITY-GOALS.md`, `sys42/.../QR-004-...md`), not in FR-115 itself; FR-115 says "Start with cosmetic products ... no paid random loot or purchase pressure; core gameplay remains free". Proposed changes. Note 2026-12-25: the proposed QR-004 wording "zero paid advantages in combat or extraction power" is not adopted as written, because the owner accepts a pace and gear advantage from bought gold (ADR 0018 amendment):

**FR-115, Requirements paragraph (replace the first sentence block):**
> Evaluate native Roblox Shop, developer products, passes, regional pricing and Bundles/Core. Start with cosmetic products; later allow paid convenience that does not change combat or extraction power: secured-stash capacity, land plots and build budget, and decor. Each paid product documents price, duration, uses, its cap, and the earnable alternative. Keep products disabled until configured and approved.

**FR-115, add acceptance criteria:**
> - paid stash capacity, land and cosmetics have an earnable path and a documented cap
> - no product changes damage, armour, loot odds, drop tables or matchmaking.

**QR-004, Measure (and the PRD row):**
> Core loop completes without a purchase; zero paid advantages in combat or extraction power (damage, armour, loot odds, drop tables); paid convenience limited to stash capacity, land and cosmetics, each with an earnable path.

**FR-007** stays unchanged (no essential progression gate requiring Robux), which is why the earnable path is mandatory. **ADR 0018** needs a short addendum when approved: paid stash capacity and land are allowed product classes; random paid items and paid power remain forbidden. #80 ("optional Robux shortcuts for stash room and gear") should be reworded accordingly (gear that is power remains excluded).

## Update: hideout start slice (wired session-only on the hub)

- **Three stash tiers** replace the five: `stash.t1` 10x15 free (campfire), `stash.t2` 10x24 earned (tent), `stash.t3` 10x36 earned (house), one tab each. Stages: none -> campfire (the plot is bought) -> tent -> house; pure planner `src/shared/Eldoria/Hideout.luau` (idempotent by opId, bounded ledger, skip/duplicate/stale rejected). A test pins its grid sizes to the tiers in `CampDefs`.
- **Land plot** `plot.grid.hub.1` is tier 96 and has no `requirement` any more (land is bought before the campfire; the field is optional).
- **Grid mode** in `Settlement` (optional, injected `GridInventory`, classifier and caps): capacity is W*H cells, positions are re-derived by first-fit, an over-full stash keeps everything and only blocks new stacks, `Settlement.unplaced` lists what does not fit. Record caps in the stash: weapons 64 - 30 - 1 = 33, shields 32 - 7 - 1 = 24; import and the credit-back after a partial removal bypass every cap. The carried count 30 is provisional.
- **Status:** Lune tests plus server/client wiring on the hub (session-only; `HideoutRules.canPurchase` allows the hub and the sandbox, live and in Studio, see the next section). No Studio run evidence yet, no saves. The persisted shape exists but is unwired (section 4).

## Update: session-only progression loop (2026-12-25)

Issue #2, so that the owner can test a real loop in the published Hub and in "Vier Reiche". Nothing is saved, no DataStore is written, nothing costs Robux. All numbers are cheap test values, to be raised later (#20).

- **Owner decision 2026-12-25:** hideout stages are paid with session-only materials and gold, not with Robux. "Do not enable purchases" in AGENTS.md means real (Robux) purchases; those stay off.
- **Gold (reuse decision):** gold is the existing item `BanditCoin`, shown as "Gold". The id stays and there is no second coin and no wallet. This differs from decision 2 in section 11 (a separate Gold currency item instead of a loot coin); it applies to this session-only test, and the durable currency (#10, #12) is still open.
- **Sources:** Bandit 1-3; OrcRaider, ElfRogue and DwarfOutlaw 1-2 (DwarfOutlaw no longer drops IronOre); quest `goblin_trouble` 5. Quests restart on every server, so this reward repeats per server, also per realm server. That is accepted for the test.
- **Workbench:** level 2 costs 10 Wood, 5 Stone, 3 gold; level 3 costs 15 Stone, 5 Herb, 6 gold. `Settlement.UPGRADE_COSTS` and the workbench rows of `CampDefs` are equal (pinned by a test).
- **Hideout stages** (`Hideout.COSTS`): campfire 6 Wood, 3 Stone; tent 10 Wood, 1 WolfPelt, 4 gold; house 15 Wood, 10 Stone, 8 gold. The costs of `stash.t1` to `stash.t3` and `plot.grid.hub.1` in `CampDefs` are different on purpose: they are provisional camp values that nothing charges.
- **Payment:** replay check, price check, plot reservation, observed removal, then the stage. If a removal falls short or the stage cannot be applied, the materials go back and a newly reserved plot is freed. What cannot be given back is named to the player.
- **Recipes that need the workbench:**

| Level | Recipe | Cost |
| --- | --- | --- |
| 2 | LeatherCap | 1 WolfPelt, 1 gold |
| 2 | LeatherJerkin | 2 WolfPelt, 2 gold |
| 2 | IronHelm | 3 IronOre, 2 gold |
| 3 | CopperRing | 2 IronOre, 3 gold |
| 3 | WardAmulet | 1 IronOre, 3 Herb, 4 gold |

  All older recipes stay open everywhere. The server checks the level; a realm has no settlement, so there these recipes are refused and shown as hub-only.
- **Materials in "Vier Reiche":** Wood, Stone, Herb and IronOre come from loot chests, WolfPelt from the wolves in the default camp packs. Whether the published map has such a camp was not checked.
- **Plots:** a live hub without any part tagged `HomePlot` makes its own four plots, 110 studs apart on the +Z side of the settlement chest. As soon as one such part exists, only the tagged plots count. A live sandbox still has no fallback plots, so without a tagged plot the campfire is refused there and nothing is charged.
- **Status:** Lune tests only. Not run in Studio or on a live server.
