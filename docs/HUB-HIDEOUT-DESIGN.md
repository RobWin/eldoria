# Hub and hideout design

**Status: design draft for owner review, 2026-12-22. Nothing here is implemented except the visual starter scene in the Hub place (section 11). Purchases stay disabled (ADR 0018) and all save writes stay OFF until #12 and the recovery/authority tests pass. Every purchase, persistence and teleport flow below is "design only".**

Scope: the Hub place (139294693100935 since 2026-12-25; the old Zentrum place 88476492267325 also stays role "hub"; experience 10791440766) as lobby plus a personal hideout. Realm places (Humans, Elves, Dwarves, Orcs) and the sandbox are out of scope. Related: [GAME-DESIGN](GAME-DESIGN.md), [EXPEDITION-DESIGN](EXPEDITION-DESIGN.md) (settlement, party, deploy), [INVENTORY-DESIGN](INVENTORY-DESIGN.md) (stash, `Settlement.luau`), [OBSERVABILITY-AND-MONETIZATION](OBSERVABILITY-AND-MONETIZATION.md), [ADR 0018](adr/0018-monetization-policy.md), [ADR 0019](adr/0019-profilestore-adopted-as-eldoria-code.md), [ADR 0022](adr/0022-grid-inventory-with-footprints-and-capacity-gate.md), [ADR 0023](adr/0023-observability-and-live-ops.md).

Terminology: the hideout is the owner's word for what the PRD calls the "personal settlement" (FR-004/FR-036/FR-037). This document uses "hideout" for the 3D space and "settlement section" for the profile data (`Settlement.luau`). Note: the task brief names ADR 0020 for observability; in the repo ADR 0020 is "survival is hardcore-only" and observability is ADR 0023.

---

## 1. Principles

1. **One Hub place, two modes.** The same place file runs as (a) a public **lobby server** (plaza, realm gates, party meeting spot) and (b) a **private hideout server** (reserved server per player or party, built from saved data). No place per player.
2. **Server owns everything durable.** Clients send intent (move item X to slot Y, place decor D at slot S, buy upgrade U). The server validates, plans, commits, then replicates a snapshot.
3. **Hideout is the reason to come home.** Raids are risk; the hideout is the safe, cosy, personal reward: show loot, show history, show taste.
4. **Fair.** Paid items are cosmetic or convenience; raid power is earned (FR-007, QR-019); the exception is bought gold, an owner-accepted pay-to-win element that may pay upgrades, trade and combat gear but not random items; relics stay required and everything stays earnable (ADR 0018, amendment 2026-12-25). No paid random items in v1 (ADR 0018 point 3).
5. **Light.** The scene is built from few instances and streams items in per visitor (section 9). Hideout is PC-first (see memory: max detail on PC), but instance counts stay bounded by per-room caps.
6. **Incremental.** Slice 0 is the visual scene (done, section 11). Persistence and purchases come after #12.

---

## 2. Player journey

| Step | What happens | Server place / state |
| --- | --- | --- |
| 1. First join | Player spawns on the lobby plaza (Hub public server). Short onboarding: race selection (Humans, Elves, Dwarves, Orcs) at the **Race Hall** statues; selection is a profile command (FR-001/FR-026), not a client-side flag. | Lobby server |
| 2. Hideout intro | A signposted path leads to "Your hideout". First visit runs a starter hideout (level 1): one stash hall, a bed/hearth, an empty trophy wall. Starter gift grant is server-side, one-shot (like today's starter chest, A2 in EXPEDITION-DESIGN). | Hideout server (reserved) |
| 3. Prepare | In the hideout: open stash, equip at armory (mannequin + loadout), craft at workshop (FR-038), choose death mode (normal/Hardcore, EXPEDITION-DESIGN Q16). | Hideout server |
| 4. Party | Party of 1-3 forms at the **Party Meeting Spot** (lobby) or in the hideout (invites). Roblox Party API (`Player.PartyId`, `SocialService`) is used where present; otherwise an in-game invite. Leader picks realm and mode; everybody sets "ready". | Lobby or hideout |
| 5. Queue | Leader presses the realm gate. Server places the party into the matchmaking queue (section 8). Up to 4 teams (12 players) fill one realm server. | MemoryStore queue |
| 6. Deploy | `TeleportAsync` of the whole party to a realm place with the same reserved/match server id and teleport data (party id, run ids, mode). Run state `Preparing -> Deployed` (ExpeditionRun). | Realm place |
| 7. Return | Extracted: the player arrives directly at their hideout (one-time server move after the transit import, only when a hideout stage exists; without one they stay at the plaza and get a notice that a campfire gives a hideout; a player who walked away or waited longer than 60 s from the first character-ready is not moved; the window is a lasting per-player record, so a late import or gate retry cannot move someone who has long walked on, and a death or new character during streaming cancels the move). The extracted loot is in the backpack and the player stores it into the chest themselves; only what does not fit stays in the settlement chest (the former "arrival crate" idea). Nothing is saved yet. Died or aborted: the same arrival at the hideout, with the death-mode consequences, hideout intact (secured property is never lost, FR-033/FR-034). [Updated 2026-12-30: a death alone in a realm no longer returns the player; the character respawns in the same realm and starts a new run, and an abort keeps the worn gear. Timeout and manual return still arrive here. See EXPEDITION-DESIGN section 5a, "Death, abort and disconnect".] The arrival waits until the new character is parented and placed at its spawn (it is announced earlier); the engine's spawn order is still to be confirmed in Studio by logging the arrival origin against the SpawnLocation. | Hideout server |
| 8. Show off | New trophies unlock and the wall updates; friends can be invited (section 7). | Hideout server |

Disconnect rules follow FR-035 (EXPEDITION-DESIGN section 5a): the player rejoins into the Hub and the run state machine decides the recovery destination; the hideout is always the safe fallback.

---

## 3. Hideout structure and growth

### 3.1 Levels

Hideout level 1-5 (proposal; numbers are illustrative and belong in a definition table, not code). A level unlocks rooms and caps; it is earned with gold and materials plus a milestone, never Robux-only.

| Level | Unlocks | Earn gate (proposal) |
| --- | --- | --- |
| 1 Camp | Stash hall (1 tab), hearth, bed, 4 decor slots | Start |
| 2 Cabin | + Workshop corner, trophy wall (6 slots), 8 decor slots, stash tab 2 | First extraction + gold + wood/stone |
| 3 Lodge | + Armory (mannequins, weapon racks), 14 decor slots, stash tab 3 | Extract 10 raids, workshop level 2 |
| 4 Hall | + Trophy room (pedestals, display cases), pet corner, 20 decor slots, stash tab 4 | Boss or landmark milestones |
| 5 Stronghold | + Balcony/garden, race-themed facade, 28 decor slots, stash tab 5 | Long-term milestones |

Levels are the **free path** to the full hideout; paid options only add convenience or look (section 5).

### 3.2 Rooms and zones

The hideout is one interior (or cave) split into zones, each with a fixed set of **container slots** and **decor slots** (invisible marker parts tagged `HideoutSlot`, section 9):

- **Stash hall** (core, FR-036): shelves, crates, chests, weapon racks along the walls. Visual containers show the stored items.
- **Armory:** mannequins (equipped/spare armor sets, per-item visible armor, see memory "visible armor"), weapon racks, shield wall. Drives loadout selection.
- **Workshop / crafting** (FR-038): workbench, anvil, alchemy table; workbench level is the existing `workbenchLevel` 1..3 (`Settlement.luau`).
- **Trophy room:** wall plaques, pedestals, display cases, banners for earned milestones.
- **Living corner:** bed, hearth, table, pet bed, nameplate. Personality zone.
- **Race theming:** the whole hideout shell and default decor follow the player's race: Humans (timber, stone, banners), Elves (living wood, lanterns, leaves), Dwarves (carved stone, forge glow, rune slabs), Orcs (hide, bone, rough timber, fire pits). Themes reuse existing kits (GREENVALE/CROWNKEEP, ASHLANDS, mountain, vegetation) per ADR 0012.

### 3.3 Storage: tabs and slots

- Stash is a set of **tabs**; each tab is a grid reusing the grid-inventory rules of ADR 0022 (width x height footprints, stacks, rotation, FR-016/FR-018). One canonical rule set; the stash is another owned container, not a second inventory framework.
- Today `Settlement.luau` has a 20-stack capacity. Proposal: replace with `tabs[i] = { gridW, gridH }`; start 1 tab of 10x6 (about the run inventory size, owner wanted "multiples, expandable by purchase", EXPEDITION-DESIGN section 5a); max 5 tabs earnable, extra tabs via paid convenience (section 5).
- "Full stash = no deploy for what you carry back" (owner answer): intake from raids needs free space; otherwise the arrival crate holds the overflow until the player makes room. Nothing is deleted silently.

### 3.4 Visual containers (items shown as 3D or icons)

A **container** is a placed furniture with a defined list of **display slots**. Each display slot has a `SlotType` and a transform. A visual container never owns items; it *renders a view* of items that live in the stash grid.

| Container | Shows | Rendering |
| --- | --- | --- |
| Chest / crate | Closed: nothing. Opened by the player: UI grid of that tab. Lid shows a small icon plate of the tab's top item. | UI + 1 icon part |
| Shelf | Up to N small items per shelf (potions, scrolls, ore, bars) in fixed positions | Item prefab per shown stack, scaled to fit slot |
| Weapon rack | Up to N weapons by `weapon` slot type | Existing weapon prefabs |
| Mannequin | One armor set (head/chest/legs/feet) from a loadout preset or "showcase" assignment | Equipment visuals pipeline (EquipmentVisuals) on a dummy rig |
| Pedestal / display case | One showcased rare item or trophy | Item prefab, rotating slowly on client |
| Trophy plaque | A milestone plate (boss, realm clear) with text | Part + SurfaceGui |

Rules:
- **Assign, don't duplicate.** The player assigns an owned item (by `instanceId`) to a display slot; the slot stores only the reference and the item stays in the stash. If the item leaves the stash (deployed, sold), the slot shows empty. No duplicate state.
- **Automatic filling** is an option: shelves auto-show the most valuable matching items of a tab ("auto-display"), deterministic and server-computed.
- **Budget:** at most K shown items per room (proposal 60) and 3D models only inside a player's view radius; farther away shows nothing or an icon billboard. Items without a model fall back to an icon on a simple plate.
- **Clients render from a snapshot.** The server sends the display-slot list `{slotId, defId, quality, instanceId}`; the client spawns the cosmetic prefab. Presentation only (ADR 0011).

### 3.5 Decor placement on grid slots

- The hideout is a set of **decor slots**: fixed anchor points (marker parts) with `SlotType` (floor, wall, shelfTop, ceiling, outdoor, trophy, pet) and an `Index`. Free-form placement is deliberately out of scope (cheating, collisions, load). The "later modular construction" of FR-004 can extend to snap grids.
- Placing: client sends `PlaceDecor(slotId, decorDefId, rotationStep)`; server checks ownership, slot type compatibility, level cap, rotation in {0,90,180,270}, then commits. One decor per slot (tall items may reserve neighbours via a footprint list in the definition).
- Slots are *data*; the Hub place stores them as tagged marker parts so artists can move them in Studio, and the server snapshots them at boot (validated: unique `Index` per `SlotType`, stable `SlotId`). Moving a marker in a later version must not orphan placed decor (slot IDs are stable, positions are not).

### 3.6 Personality and cosmetics

| Feature | Notes |
| --- | --- |
| Themes | Whole-hideout material/colour sets per race plus extra themes (e.g. "autumn", "snowed in", "forge night"). Earnable or purchasable. |
| Lighting/mood presets | 4-6 presets (Dusk, Hearth, Moonlit, Bright, Forge). Presets set Lighting + a few lights through the server's `Mood` field, shared with the zone-mood system. |
| Banners and wall art | Cloth banners with race/clan emblems; paintings from the decor catalogue. No user-uploaded images (moderation/licence). |
| Trophies | Auto-granted for milestones (first extraction, boss kills, realm clears, rare finds). Shown on the trophy wall; unlocked by play only. |
| Pets | Small non-combat companions (cosmetic). Part of Slice 3+. |
| Nameplate | A sign at the door: player name (Roblox-filtered display name) plus a short chosen title from an unlocked list (titles are definitions, not free text). If free-text greetings are ever allowed, they must go through `TextService` filtering. |
| Music/ambience | Per-theme ambience via Audio API (`AudioPlayer`/`AudioEmitter`). |

---

## 4. Visiting other hideouts

- **Invite model:** the owner invites a friend or party member; the server sends a `TeleportAsync` into the owner's reserved hideout server (same access code/server id). Visitors are limited (default 6) and **read-only**: they can look, emote, view trophies; they cannot open the owner's stash grid or move items.
- **Teammate join:** party members teleported into a hideout for preparing together get the same view-only rights, plus (optional, owner decision) a "shared workshop" bench.
- **Access control:** owner sets visibility: Private / Party / Friends. Server checks `Player:IsFriendsWith`-equivalent via the Roblox friends API (server-side, pcall) and the party/invite list; there is no public listing.
- **Showcase privacy:** visitors see display slots only (the render snapshot), not the underlying grid; no item identity beyond what the display slot shows. Hidden items stay hidden.
- Telemetry: `HideoutVisit` event with counts only (ADR 0023: no player data in custom fields).

---

## 5. Incentives and monetization (design only; purchases disabled)

Policy base: FR-010/FR-011, ADR 0018, OBSERVABILITY-AND-MONETIZATION section 7, QR-019. All entries below need owner approval per product class before any sale (ADR 0018 point 4) and are blocked until #12 and #16 (receipts).

### 5.1 Categories

| Category | Examples | Earnable alternative | Pay-to-win risk |
| --- | --- | --- | --- |
| Cosmetic decor | Decor packs per race/season, banners, rugs, statues, pets, nameplate frames | Many decor items earnable by milestones/crafting | None |
| Themes and moods | Hideout themes, lighting presets | Basic themes free; premium themes paid or event | None |
| Convenience: storage | Extra stash tab, extra stash rows, extra loadout presets | Tabs 1-5 earnable by hideout level (3.1) | Low: more *storage* but no raid power; see open question O3 |
| Convenience: time | Extra crafting queue slot (not faster than earnable) | Earnable via workshop levels | Low; keep modest |
| Founder/season pass (later) | Cosmetic track, a few stash slots, soft-currency stipend | Tracks have free tier | Low if no power items |
| Bought gold (one-way Robux to gold, ADR 0018 amendment 2026-12-25) | Own upgrades, account-bound building material, cosmetics, trade, combat gear | Earned gold | Pace and gear advantage, also felt in PvP (owner-accepted); relics stay required |
| **Not allowed** | Gear, weapons, run-insurance that grants power, luck boosts, paid keys/boxes | n/a | Forbidden in v1 |

Earn-by-play unlocks (free): hideout levels, trophies for milestones, decor from crafting and bosses, titles, race-themed set pieces. Goal: Robux speeds up *taste*, and may also buy bought gold for upgrades, trade and combat gear (owner-accepted pay-to-win, ADR 0018 amendment 2026-12-25); no Robux-only item or gate (FR-007: no essential progression gated by Robux).

### 5.2 Paid random items

v1: none (ADR 0018 point 3). If ever approved, the Roblox best-practices rule applies: server-side `pcall(PolicyService:GetPolicyInfoForPlayerAsync)` per player, check `ArePaidRandomItemsRestricted` and enforce on the server, show every outcome's numeric % odds (sum 100) before purchase including boosts, give restricted players a direct-purchase or free alternative, trade paid items only if `IsPaidItemTradingAllowed`. `PolicyGate` already models this fail-closed. Preference: sell decor **directly**, not as blind boxes. Decor "daily rotation" shops are fine if every item is shown at a fixed price.

### 5.3 Purchase and entitlement flow (design only)

```
Client                      Server (Hub / hideout)                     Roblox
  | OpenShop(category)        |                                          |
  |-------------------------> | PolicyGate.canSellProduct(decision,      |
  |                           |   class, ownerApproved) per player       |
  |   <-- catalogue view -----| ProductCatalog.availability(key)         |
  | RequestPurchase(key)      |  (idempotency key = playerId+key+nonce)  |
  |-------------------------> | validate key in allowlist, not owned,    |
  |                           |  prerequisites (level, slot type)        |
  |                           | PromptProductPurchase / PromptGamePass --+-> receipt
  |                           |                                          |
  |                           | BindReceiptHandler(receipt):             |
  |                           |   ReceiptLedger.seen(receiptId)? -> done |
  |                           |   plan grant (entitlement + profile rev) |
  |                           |   commit via ProfileStore (durable)      |
  |                           |   return PurchaseGranted only AFTER      |
  |                           |   durable write confirmed                |
  |   <-- entitlement update -| replicate owner-scoped snapshot          |
```

- The **entitlement** is a profile row `{ entitlementId, productKey, grantedAt, receiptId }`; it unlocks a definition ID (decor, tab, theme), not an item instance. Cosmetic decor is a *definition entitlement* (owned forever, placeable freely); tradeable items stay out of this path (paid items must not be tradeable unless allowed, ADR 0018).
- Gamepasses/subscriptions: re-verify on join (`UserOwnsGamePassAsync`, pcall), cached in session, never trusted from the client.
- Refund/chargeback handling: not designed; open question O6.
- Telemetry per ADR 0023: Robux economy events only after the committed grant.

### 5.4 Why players come back (incentive loop)

Collect trophies -> unlock decor -> see the wall fill -> invite friends -> next raid. Weekly "hideout showcase" mood events, seasonal decor via ConfigService (FR-120), milestone titles. All of it is cosmetic.

---

## 6. Data model

Targets only; none of this exists in `src/`. Fits the existing Settlement section (`Settlement.luau`, SchemaVersion 1) as schema 2.

### 6.1 Definitions (content, stable IDs, ADR 0006)

`HideoutDefs` (data-driven, validated at boot, ids never reused):

```
HideoutLevelDef  { id = "hideout.level.2", rooms = {...}, decorSlotCap, stashTabsFree, earnGate }
RoomDef          { id = "room.stash_hall", zone, slotIds }
ContainerDef     { id = "cont.shelf_small", displaySlots = { {type="smallItem"}, ... }, capacity }
DecorDef         { id = "decor.human.banner_red", slotTypes = {"wall"}, footprint, race, source = "earn"|"shop"|"event", productKey? }
ThemeDef         { id = "theme.dwarf.forge", materials..., moodPreset }
TrophyDef        { id = "trophy.boss.crownkeep_01", criteria = {...} }
MoodDef          { id = "mood.hearth", lighting = {...} }
```

### 6.2 Profile fields (owner-scoped, private to the server)

```
profile.hideout = {
  SchemaVersion = 2, revision = 41,
  level = 3, theme = "theme.dwarf.forge", mood = "mood.hearth",
  access = "friends",                       -- private | party | friends
  tabs = { { id = "tab1", gridW = 10, gridH = 6, items = { <ownedItem...> } }, ... },
  displaySlots = { ["wall_03"] = { itemInstanceId = "it_9f2..." }, ... }, -- references only
  decor = { ["floor_02"] = { decorId = "decor.orc.skin_rug", rot = 1 }, ... },
  trophies = { ["trophy.boss.crownkeep_01"] = { earnedAt = 1766400000, runId = "..." } },
  titles = { "title.wolfbane" }, nameplateTitle = "title.wolfbane",
  entitlements = { { id = "ent.tab5", productKey = "stash_tab", receiptId = "..." } },
  pets = { ... },
  ledger = { last 32 operations with opId, kind, revisionBefore, revisionAfter },
}
```

### 6.3 Identities (ADR 0006, FR-005)

- **Definition ID** (`decor.human.banner_red`): content, public.
- **Owned decor instance**: decor is a *definition entitlement* by default (one owned, placeable once per slot). If limited editions/unique cosmetics are ever sold, they get an instance ID like items.
- **Item instance ID** (`it_...`): existing owned-item identity; a visual container only references it.
- **Slot ID**: stable string from the place's marker (`HideoutSlot` attributes `SlotType`+`Index`, e.g. `wall_03`).
- **Operation ID** (`opId`): client-generated UUID per command; the server stores recent opIds in `ledger` for replay safety.
- **Revision**: monotonically increasing integer per profile section; clients send `baseRevision`, server rejects stale ones.

### 6.4 Private vs replicated

Server only: entitlement receipts, other players' data, price/odds tables if private, item secrets. Replicated to owner: tab snapshot + revision. Replicated to visitors: display-slot render list and decor list only.

---

## 7. Server-authoritative operations

All commands are validated with a shared pipeline (ADR 0005): type, finite bounds, ownership, permission (owner vs visitor), range/zone, rate limit, revision, then **plan -> commit -> replicate**; a rejected command changes nothing. Names are proposals.

| Command | Checks | Effect |
| --- | --- | --- |
| `MoveItem(opId, baseRev, from, to, rot)` | owner; container/tab exists; footprint fits (ADR 0022 gate); not stale | One atomic grid change; ledger entry |
| `Transfer(opId, loadout <-> stash, itemInstanceIds)` | all items owned and secured status per FR-018; capacity plan for the **whole** batch | All or nothing |
| `AssignDisplay(opId, slotId, itemInstanceId)` | slot type matches item category; item is in stash; one item per slot | Writes reference only |
| `PlaceDecor(opId, slotId, decorId, rot)` | decor owned (entitlement or earned); slot type OK; level cap | Replaces any decor in that slot |
| `UpgradeHideout(opId, targetLevel)` | gate met (milestone, gold, materials); sequential level | Debits gold/materials via the single inventory authority, then level+1 in the same commit |
| `SetMood/SetTheme(opId, id)` | owned or free | Cosmetic write |
| `BuyEntitlement(key)` | see 5.3; owner approval flag; policy | Grant after receipt, durable first |
| `Invite/Visit(...)` | owner permissions; capacity; rate limit | Teleport request |

Critical multi-item mutations (transfer, craft, upgrade with materials) use the same plan-before-write pattern as `InventoryGate` and a scoped idempotency key; ADR 0010/#12 define durability. Local acceptance is distinguished from durable confirmation (UI shows "saving..." until the revision confirms; with saves OFF the UI must show that nothing persists).

---

## 8. Teleport, reserved servers, party and queue

Design only; no TeleportService, MemoryStoreService or MessagingService code exists yet. Verify current limits in docs before building (TeleportService retry guidance and reserved-server replacement is an open item in OBSERVABILITY-AND-MONETIZATION section 9).

### 8.1 Hideout as reserved server

- Public lobby servers: normal Hub instances, joined by default.
- **Hideout server:** a *reserved server* of the Hub place. The access code for each owner is created once (`TeleportService:ReserveServer(hubPlaceId)`) and stored in the profile (`hideout.reservedCode`, plus its private server id); later visits reuse it, so the world is persistent *as data*, rebuilt at start.
- **Start-up (server boot):** read `TeleportData` (owner userId, hideout key) -> load the owner's hideout section **read-only until the owner is in** (ProfileStore session lock belongs to the owner's current server; see 8.4) -> build room/decor/display from definitions -> signal ready -> allow join. A loading screen covers the build; budget in section 9.
- Party members: the owner (or a party leader) calls one `TeleportAsync(hubPlaceId, {members...}, options)` with `ReservedServerAccessCode`; visitors get a read-only view.
- Reserved server only holds the party; capacity limit (proposal 8). Empty reserved servers shut down automatically; nothing is stored in the instance.

### 8.2 Party and matchmaking

- Party identity: `Player.PartyId` (server-side only) via `SocialService:GetPlayersByPartyId`; otherwise our own party record (leader, members <= 3, mode, realm, ready flags) held in the hideout/lobby server and mirrored in MemoryStore.
- **Queue:** a MemoryStore sorted map per `(realm, mode)` ordered by enqueue time, each entry `{ partyId, size, members, enqueuedAt }`. A matchmaker (any lobby server, guarded by a MemoryStore lock/lease) packs parties into **groups of up to 4 teams / 12 players**, never splitting a party. When a group is complete or a wait timeout hits (proposal 60-90 s, minimum viable size 1 team), it reserves a realm server and teleports every member in one call per party with teleport data `{ runId per player, partyId, mode, realm }`.
- Expiry: queue entries have a TTL and are removed on leave, disconnect, or deploy; stale entries cannot start a run.
- Cancel: leader can leave the queue until teleport begins; once `TeleportAsync` is called, the run state machine (ExpeditionRun) owns the outcome.
- Failure handling: `TeleportInitFailed`/`TeleportAsync` failure returns the party to the Hub, re-queues once with a clear message, and never changes the run state until the teleport succeeded (QR-002, QR-018).

### 8.3 Return path

Realm server ends the run (extract/death/timeout), commits results to the profile through the single authority, then teleports the player back to **their hideout reserved server** (access code from profile) with `{runResult}` teleport data. The hideout server re-reads the committed profile; it never trusts teleport data for value.

### 8.4 What must wait for #12

| Item | Reason |
| --- | --- |
| Any durable stash/hideout write | ProfileStore not wired, saves OFF (ADR 0019) |
| Cross-server consistency (realm commit vs hideout read) | session lock handover, multi-profile transactions, crash-at-each-transition tests (ADR 0010) |
| Purchases and entitlements | receipt ledger needs durable store (QR-003) |
| Visiting friends' hideouts with *their* data | read-only cross-profile reads need a decision: snapshot in MemoryStore, or owner server publishes a render snapshot |
| Reserved-server codes in profile | needs durable profile |

What can be built before #12: the scene, slot markers, definitions, pure rules (placement validation, tab/grid, level gates), the render snapshot protocol and fake-driven tests, queue/party logic against fakes, UI.

---

## 9. Hub place implementation notes

### 9.1 Scene structure (Slice 0, built visually)

```
Workspace
  Hub (Folder)
    Plaza            -- lobby plaza, gates, party spot, spawns
    RealmGates       -- one gate into the combined realm "Vier Reiche" (realm id four, place 76842038277632; owner decision 2026-12-25; the four single realm places have no hub gate for now), attributes Realm, RealmPlaceId, DisplayName. Earlier plan: Gate_Humans/Elves/Dwarves/Orcs
    PartySpot        -- meeting circle, tag PartyMeetingSpot
    Hideout          -- stash hall, trophy wall, workshop, armory, living corner
      Stash / Armory / Trophy / Workshop / Living (Folders)
    Slots            -- invisible HideoutSlot parts (attributes SlotType, Index)
    Spawns           -- SpawnLocation parts (lobby and hideout)
    Scenery          -- terrain props, trees (VegKit)
```

Tags (CollectionService): `HideoutSlot`, `HideoutContainer`, `RealmGate`, `PartyMeetingSpot`, `TrophyWall`, `HideoutSpawn`. Attributes on slots: `SlotType`, `Index`, and later `SlotId` (derived).

### 9.2 Lobby vs hideout mode

A server decides its mode from TeleportData at boot: `mode = "lobby"` hides/locks the hideout interior (or shows a generic "model home"); `mode = "hideout"` builds the owner's data and removes the plaza gates' queue UI as needed. The same map serves both so the Hub stays one place. Because of ADR 0004 (composition roots, no import side effects) mode selection is an explicit boot step, not an `if` spread across scripts.

### 9.3 Performance

- Static scenery in the place; items/decor spawned only for a hideout's data, capped per room.
- No per-frame loops for display; item models spawn on snapshot arrival and are anchored.
- StreamingEnabled stays as in the baseline place; the hideout interior is small enough to stay resident.
- Profile the hideout before adding pooling (ADR 0008).

### 9.4 Reuse

Per REUSE-STRATEGY: native Instances, CollectionService tags, TeleportService/MemoryStoreService/SocialService/PolicyService natively; existing kits for visuals (GREENVALE/CROWNKEEP, ASHLANDS, mountain, vegetation); `PolicyGate`/`ProductCatalog`/`ReceiptLedger` for shop logic; `Settlement.luau` and ADR 0022 grid code for stash. **No new external dependency.** Candidates (e.g. a placement library) need the reuse gate.

---

## 10. Mapping to requirements, quality goals and ADRs

| Topic | FR | QR | ADR / doc |
| --- | --- | --- | --- |
| Hideout as protected personal settlement, storage, crafting, upgrades | FR-004, FR-036, FR-037, FR-038, FR-102 | QR-001, QR-002, QR-005 | EXPEDITION-DESIGN, INVENTORY-DESIGN "Settlement stash" |
| Stash grids, move/transfer between owned containers | FR-016, FR-018, FR-023, FR-041, FR-042 | QR-010, QR-012 | ADR 0022 |
| Item identity and definitions | FR-005 | QR-001 | ADR 0006 |
| Server validation of every command | all of 7 | QR-005 | ADR 0005 |
| Persistence and return recovery | FR-014, FR-035 | QR-002, QR-018 | ADR 0010, ADR 0019, #12 |
| Replicated snapshots/revisions, predicted presentation | FR-023 | QR-006 | ADR 0011 |
| Visible armor on mannequins, race themes | FR-020, FR-045, FR-026, FR-027 | QR-011 | ADR 0012 |
| Party and cooperative play, queue | FR-013, FR-003 | QR-004 | EXPEDITION-DESIGN Q3/Q8/Q16 |
| Monetization and policy | FR-010, FR-011, FR-052, FR-053 | QR-003, QR-019 | ADR 0018 |
| Telemetry of hideout and shop events | FR-012, FR-054 | QR-008, QR-009 | ADR 0023 |
| Engine scheduling, bounded work | - | QR-017 | ADR 0008 |
| Modular monolith, composition roots | FR-025 | QR-013, QR-014 | ADR 0004, 0007 |
| Tests and isolated engine verification | FR-025 | QR-014 | ADR 0015, TEST-STRATEGY |

Proposed (not created here): a new ADR "Hub, hideout and reserved-server topology" (provisional number 0024, decided with the owner), and new FR entries for visual containers, decor slots, hideout levels, visiting, and the hideout shop. IDs come from sys42; building blocks (BB) for the hideout builder, display snapshot and queue stay `target` until evidence. Implementation-plan comment (per AGENTS.md) goes on issue #2 (FR-102) and the new issues; nothing is checked off by this document.

Test plan (per slice, before or with code): pure Lune tests with fake clock/RNG for slot validation, level gates, grid transfer all-or-nothing, replay of `opId`, stale revision rejection, entitlement idempotency, queue packing (4 teams x 3, no party split), party leave/timeout; engine tests in a disposable place for the scene tags/attributes. Limitation: none of this is executed yet.

---

## 11. Delivery slices

| Slice | Content | Blocked by |
| --- | --- | --- |
| 0 | Visual Hub scene: plaza, gates, hideout shell, containers, trophy wall, decor slot markers, spawns (built, see the Hub place) | - |
| 1 | Definitions + pure rules + tests; slot marker validator; render snapshot protocol (fake data) | - |
| 2 | Lobby/hideout mode boot, teleport shell and party UI against fakes | - |
| 3 | Display containers showing real stash items (read from the in-memory session inventory) | ADR 0022 grid, UI G4 |
| 4 | Persistence of hideout section, levels, upgrade operations | #12 |
| 5 | Queue/matchmaking live with realm places | realm places, #1 |
| 6 | Shop, entitlements | #12, #16, owner approval, ADR 0018 change |
| 7 | Visiting, pets, themes/moods content | 4 |

---

## 12. Open questions for the owner

1. **Hideout per party or per player?** Proposal: per player; party members visit read-only. Alternative: shared party hideout (fun, but whose stash?).
2. **Visitor rights:** view-only always, or allow a shared workshop/chest for friends?
3. **Stash expansion currency:** earlier answer was "only Robux" but marked unresolved/conflicting (EXPEDITION-DESIGN, #80). Proposal here: tabs 1-5 earnable, extra capacity paid-convenience. Is extra storage acceptable as paid at all?
4. **Is hunger/thirst hardcore-only** (ADR 0020), so does the hideout need food/hearth gameplay? Proposal: purely cosmetic hearth.
5. **Free-text greeting/sign:** allowed (needs TextService filter) or titles only?
6. **Pets:** cosmetic only, or small passive bonuses? (Proposal: cosmetic only.)
7. **Decor shop style:** direct sale only (recommended) vs. rotating shop; any blind boxes are out unless you want them with odds disclosure (needs ADR 0018 change).
8. **Race-locked decor:** can a player place other races' decor? (Proposal: yes, with race themes as defaults.)
9. **Level gates:** which milestones (bosses, realm clears) count? Needs content lists from the realm sessions.
10. **Lobby population:** public lobby servers shared by all races, or a lobby per region/language?
11. **Death-mode choice location:** at the hideout door or realm gate? (EXPEDITION-DESIGN Q16 says in the settlement.)
12. **Player housing exterior:** is the hideout a house, a cave, or race-specific? The Slice 0 scene builds a shared timber lodge/cave hybrid that can be re-themed.

---

## 13. Alternative concept: "Homeland" (persistent plot world)

Owner idea (2026-12-22, relayed): the Hub is a huge standalone persistent world; each player buys a plot of land at the start and later buys more land for a house, a castle, more storage; land is sold as Robux packages. Sections 1-12 remain the baseline ("Private Hideout"). Everything here is design only; purchases and saves stay off until #12 and the receipt work (#16).

### 13.1 How plots work on Roblox

One place cannot be one shared world for all players: a server holds a bounded number of players (place setting), memory and replication are per server, and StreamingEnabled only helps one server's view. So "one huge world" is really **many identical district servers** that look like one world.

- **District (shard) = one server instance** of the Hub place with a fixed plot grid (proposal 5x5 = 25 plots, 12-25 online at a time). A server only loads plots whose owners are present; the rest show an **offline preview**: a cheap low-detail silhouette (or a baked snapshot of the house shell) read from a small render snapshot, not the full build.
- **Placement of players:** a joining player is routed to their own district via `TeleportAsync` with a reserved server per district or via a MemoryStore district directory `district -> {serverId, freePlots, members}`. Friends/guild/party are placed in the same district through that directory (join-by-friend, guild district key); a new player goes to the least-full open district or a fresh one.
- **Plot assignment:** each player owns `plotId = {districtId, cell}`. Plots must be persistent while owned: the district is a *reserved server per district* (stable access code in a district registry), so a district keeps its identity and neighbours. If a district is empty, no server runs; data stays in profiles. Registry in MemoryStore is only a cache; the durable registry needs a DataStore (#12).
- **Load/unload:** when the owner joins, the server builds their plot from the profile (same builder as section 8.1). On leave, it removes the live build and keeps only the preview snapshot (published by the owner's last server).
- **Rights:** owner-only build and storage; visitors walk, look, emote. Optional per-plot visitor list (friends, party). No cross-plot item moves.
- **Visiting:** teleport to the owner's district if online (directory lookup), or view the offline preview in a "showroom" instance. Cross-district visits cost a teleport; hence friends are co-located by default.
- **Raid teleport** works as in section 8.2 from a district's gate area; the lobby plaza can be the district's shared central square.
- **Hard limits to verify before building:** player cap per server, `ReserveServer` and MemoryStore quotas, teleport rate limits (open item in OBSERVABILITY section 9).

### 13.2 Build system limits

- **Grid snapping only:** a plot is a grid of cells (proposal 4x4 m); pieces snap to cells and 90 degree rotation. No client-created Parts: the client sends `PlacePiece(opId, plotId, pieceDefId, cell, rot)`; the server validates definition, cell inside plot, no overlap, ownership, budget, rate limit and revision, then spawns the prefab (like decor slots, section 3.5, but free cells instead of fixed markers).
- **Budgets per plot:** instance budget (sum of `cost` in piece definitions, not raw Part counts), a piece count cap, a height cap, and a light/particle cap. Budget grows with plot level (sold/earned, see 13.3). Pieces are prefabs from a reviewed catalogue (ADR 0012), never uploaded meshes.
- **Per-district budget** too: total live instances per server stays below a bounded value; if exceeded, far plots drop to preview.
- **Structural rules:** pieces are data (`PieceDef { id, footprint, cost, category }`); a plot is a list `{pieceId, cell, rot}` plus revision, persisted as compact data (chunks per plot to stay within DataStore size limits).
- **Cost of the model:** collisions, pathing (NPCs), streaming and cheating surface are larger than the hideout; needs profiling (ADR 0008/0014) before choosing sizes.

### 13.3 Land tiers and what is sold (fair)

| Tier | Land | Includes (proposal) | Free path |
| --- | --- | --- | --- |
| Starter plot | 1 plot | Cabin shell, stash tab 1, 40 budget | Free for everyone |
| Garden | +1 adjacent plot | Outdoor decor slots, +budget | Earnable (gold, materials, milestone) |
| Estate | 2x2 plots | Hall/trophy room kit, +tabs | Earnable late; paid shortcut |
| Castle | 3x3 plots | Castle kit, armory, many displays | Earnable via long milestones; paid shortcut |

- **Sold:** land size, storage tabs/rows, build budget, decor and castle kits (all as direct sale, no random boxes; PolicyService rules of 5.2 apply if ever randomised). **Never sold:** anything that raises raid power, extra loot, or faster gear (QR-019, FR-007); the exception is bought gold, which may pay upgrades, trade and combat gear (owner-accepted pay-to-win, ADR 0018 amendment 2026-12-25); relics stay required.
- **Free path must reach the same endpoints:** every paid land/budget step has a gold + materials + milestone equivalent; Robux only shortens time. State this on the shop card (FR-052).
- **No fake scarcity:** do not sell "limited land" if plots are unlimited (districts can be added). If a district is full, the player is placed in a new one. Any limit (e.g. adjacent plots taken) must be real and shown: adjacency is a real constraint, so reserve expansion room at plot assignment (each starter plot gets guaranteed adjacent cells) so a purchase never fails because a neighbour moved in.
- **Refunds/abuse:** receipts idempotent (5.3); chargeback/refund handling is an open question (revoke cosmetic kits, never revoke earned items); a purchase made while storage would be lost is blocked, not charged; mismatch between receipt and entitlement is retried, never double-granted.
- **Inactive plots:** after a long inactivity (proposal 12 months) the build is archived to the profile and the plot cell is released; the owner keeps the entitlement and gets a new cell in a district on return. Never delete purchased entitlements; stash content is never freed by inactivity (needs owner decision and legal check for data retention).

### 13.4 Fairness and moderation

- No user-authored meshes, textures, decals or free text signs; names/greeting only through `TextService` filtering; titles from a list. This limits offensive builds to arrangements of reviewed pieces.
- Still possible: offensive arrangement (shapes, symbols). Mitigations: report button on plots, server-side rate-limited `Report(plotId)`, hide-plot action for moderators (ConfigService kill switch), pre-defined layout validators (no giant text-like shapes is hard; accept manual moderation).
- Griefing: owner-only build rights, visitors cannot affect plot or neighbours; plot borders are walls/hedges; no free-form terrain edits.
- Safety for minors and policy: no chat-based plot trading; paid items obey `IsPaidItemTradingAllowed`; land is not tradable.

### 13.5 Comparison and recommendation

| Criterion | Private Hideout (baseline) | Homeland |
| --- | --- | --- |
| Feel | Cosy, personal, instanced | Social, visible progress, "my land" |
| Complexity | Medium: one interior, fixed slots | High: districts, directory, free grid builder, budgets |
| Servers | Reserved server per owner, small | Persistent district servers, directory, plot streaming |
| Performance | Easy: one small interior | Hard: many builds, offline previews, per-district budget |
| Exploits/moderation | Small surface (slots) | Large (placement, griefing, offensive builds) |
| Monetization | Cosmetics, tabs; limited | Strong (land, kits), but pay-to-expand pressure and fairness risk |
| Fit to extraction loop | Good: prepare, stash, leave | Medium: risk of building overshadowing raids |
| #12 dependency | Hideout profile section | Same plus district registry, plot persistence, larger data |
| Time to first playable | Short (slice 0-3) | Long |

**Recommendation:** ship the **Private Hideout** first and design its data and slot model so that it grows into plots later: hideout levels map to plot tiers, decor slots are the fixed-cell predecessor of the free grid, `PieceDef` reuses `DecorDef`. Add a **district lobby** as a second step: a shared plaza (the lobby) where hideout entrances are visible, with friend/guild co-location through the MemoryStore directory. Postpone free-grid building and sold land until profiling and moderation capacity exist. Reason: the loop is extraction; the Hub must stay light and cheap, and the plot world multiplies exploit, moderation and server cost without improving the raid loop. If the owner still wants Homeland, build it in the order: districts and directory with fake data -> plot grid with fixed starter cabin -> piece catalogue with server validation -> expansion tiers (earnable first) -> paid packs (after #12/#16).

### 13.6 What stays design-only until #12

Plot ownership and registry persistence, plot/piece persistence, all land and kit purchases and entitlements, refunds, inactivity archiving, cross-district visits with real data. Buildable earlier: the Hub scene (works for either concept: lobby plaza plus a starter plot/hideout shell), grid and budget validation as pure rules with Lune tests, directory/queue logic against fakes.

### 13.7 Added open questions

13. Homeland or Hideout first (recommended: Hideout, with plot-ready data)?
14. If Homeland: district size (plots, players), and whether neighbours matter socially (guild districts)?
15. Is paid land acceptable if the same land is earnable? What inactivity period and what happens to purchased land on a refund?
16. Is manual moderation capacity available for offensive builds, or must builds be limited to pre-composed kit layouts?

---

## 14. Hard rules: the Hub is a safe social space (applies to both concepts)

Owner clarification (2026-12-22, relayed). These are rules, not options.

1. **No combat in the Hub.** No enemies, no PvP, no damage between players. The Hub place enables no hit detection, no damage remotes and no weapon activation; the server rejects combat commands when `mode` is lobby/hideout/district (composition-root decision, ADR 0004; pure rule `HubRules.combatAllowed() == false`). Characters are not damageable (ForceField-equivalent state set by the server, not a client flag).
2. **Owner-only storage.** Every open/move/take/edit request names a container and is checked server-side against `container.ownerUserId == player.UserId`; there is no client-side trust and no "unlocked for visitors" state. Visitors cannot open loot boxes, take items, or edit pieces and decor.
3. **Showcase snapshot, not stash.** A visitor receives a read-only render list built by the server from the owner's **showcase set**: items the owner explicitly selected (`AssignDisplay`, section 3.4) plus trophies. The list carries only `{slotId, defId, quality/rarity, displayName}`; no instance IDs, counts, stash coordinates, tab names, history or provenance. Hidden items are never sent, so a modified client cannot reveal them. Display items inside a showcase are references; if the owner removes/sells the item the slot empties on the next snapshot.
4. **No griefing by collision.** Player-to-player collision is off (collision group `Players` does not collide with itself), doors and gates are non-blocking for others (open per player locally or phase through), plot borders are visual with server-side build-rights checks. Visitors cannot push, carry or block.
5. **Visibility switch:** `public | friends | private` per hideout/plot, default `friends`; visitor cap (default 6, range 1-12); owner can kick/mute a visitor for the session; every visitor has Report (rate-limited, no free text beyond a reason enum); chat uses Roblox chat filtering, and mute is per Roblox's own block/mute controls.
6. **Interaction ownership table:** every interactable (`ProximityPrompt`, display, container, door) carries a server-side policy: `ownerOnly`, `anyone` (read-only inspect) or `party`. Default is `ownerOnly`.
7. **Telemetry:** only counts (ADR 0023); no item names in analytics.

### 14.1 Showcase incentives (pull to keep expanding)

- **Visit count and likes:** server-side counters per showcase (unique visitors per day, bounded; a like is one per visitor per showcase per day, rate-limited, not purchasable).
- **Featured bases:** a rotating "featured showcase" board at the plaza, picked from public bases by a server-side score (likes, unique visits, completeness, moderation clean) with a human/ConfigService veto; the same base cannot be featured twice in a row.
- **Trophy rarity display:** trophies show rarity and an earned date, not the underlying run data. Rarity tiers come from `TrophyDef`; no paid trophies (earned-by-play only, section 5.1).
- **Showcase slots as the motivator:** more shelves/pedestals/rooms (levels, section 3.1; or plots, section 13) mean more to show. Cosmetic purchases are allowed, but ranking never reads purchases.
- **No leaks:** the showcase list is the only data a visitor ever receives; scores are computed from counters, not from stash.

---

## 15. Layout, marketplace and trade (design only; durable trading stays DISABLED until #12)

### 15.1 Layout: start plaza plus four districts

```
              North district  (Humans market + plots)
                    |
West district --- START PLAZA --- East district
(Dwarves)        (arrival, party,    (Elves)
                  queue boards,
                  realm gates)
                    |
              South district  (Orcs market + plots)
```

- **Centre = start plaza:** arrival spawns, race hall, party formation circle, queue boards (realm status, party ready list), four realm gates, mailbox/notice board, showcase "featured" board.
- **N/S/E/W districts:** one per race (proposal) or by function (Market, Crafting, Showcase, Residential). Each has a **market hall** (stalls, signs, listing boards) and a plot area (starter plots or hideout entrances). The race theme follows the kits: Humans (Greenvale/Crownkeep), Elves (vegetation kit), Dwarves (mountain kit), Orcs (ashlands kit).
- **Mapping to shards (13.1):** a server instance = one shard of the whole layout (plaza + 4 districts with a smaller plot count) for the Homeland concept, or just the plaza (lobby) with hideout entrances for the Hideout concept. Markets are *global*, not per shard (15.2): a stall in any shard shows the same listings.
- **Walk distances:** plaza to each district about 120-200 studs; no loading between them. PC-first (memory: PC max detail).

### 15.2 Marketplace (design only; refers FR-008, FR-009)

Currency: **earned gold and bought gold** (in-game, FR-007; owner 2026-12-25, ADR 0018 amendment: separate balances, proceeds keep their origin, both players need `IsPaidItemTradingAllowed` for paid gold or items, fail closed; relics not listable for bought gold: proposals). No Robux, no real-money listings, no Robux-priced offers; paid items (including items bought with bought gold) follow `IsPaidItemTradingAllowed` (ADR 0018) and need the owner's approval; trading stays disabled until #12, #16 and per-class approval.

**Listing flow with escrow (exactly one state at a time):**

```
OWNED --List(opId)--> ESCROWED(listingId) --Buy--> SOLD (item to buyer, gold to seller, fee burned)
                              |--Cancel/Expire--> OWNED (returned to seller stash)
```

1. `List(opId, itemInstanceId, price, ttl)`: validates ownership, tradability (secured, non-quest, not paid-untradable), price/volume limits, listing slot cap; **plan, then one durable transaction** moves the item from the stash grid to escrow (`listing.state = Active`, item reference removed from the stash in the same commit). The item instance is never in two places.
2. `Buy(opId, listingId, expectedPrice, expectedRevision)`: buyer needs gold and free stash/inventory space (plan for both); transaction: listing `Active -> Sold`, debit buyer, credit seller (minus fee), grant item to buyer or to the buyer's **mailbox** if full. Stale revision or price change rejects with no mutation.
3. `Cancel/Expire`: `Active -> Returned`, item back to the seller (stash or mailbox). Offline settlement: seller proceeds go to a mailbox ledger claimed idempotently.
4. **Cross-server consistency:** listings live in a durable store (DataStore with `UpdateAsync` as the single serialized writer per listing key; `ProfileStore` session lock for each party's profile) and are *indexed* in MemoryStore (sorted map by item category/price, short TTL) for search. The durable record is authoritative; MemoryStore is a cache and may be stale (a Buy always re-reads the durable listing). Idempotency via `opId` stored on the listing/transaction journal (`TransactionJournal` exists as a pure module; wiring is #12). Crash recovery: a journal entry in `Pending` state is rolled forward or back by a recovery sweep; test each failure point (QR-001, QR-002, QR-018).
5. **Fees/sinks:** listing fee (small, returned on sale? proposal: non-refundable) plus sale tax (proposal 5%), burned as a gold sink; higher listing slots earned by hideout level (cosmetic/convenience slots may be sold, never price advantages).
6. **Limits:** min/max price per item definition (config bands from ConfigService), daily listing and purchase caps, max active listings, price-change rate limit; new accounts or low playtime cannot sell high-value items for a period (anti-RMT).
7. **Anti-RMT/anti-dupe/anti-scam:** gold-only prices with bands; flagging of repeated transfers between the same two accounts (one-sided prices far from median); item identity is an instance ID with provenance (FR-005), duplicates detected by the integrity check; listings display the actual item (server-rendered stats), no swap after listing (item is escrowed, immutable); two-step confirm on high values; report path; `Buy` shows final price including tax.
8. **Audit log:** append-only ledger per transaction `{txId, kind, listingId, actor, itemInstanceId, price, fee, revisionBefore/After, time}` stored durably (bounded retention) and emitted as economy events (ADR 0023, FR-054) after commit.
9. **Search/browse UI:** category tree, text search by definition name, filters (rarity, level, price), sort (price, time left), paging; all server-evaluated against the index; stalls in each district are filtered views (e.g. weapon stalls) of the same global book.

### 15.3 Direct 1:1 trade (FR-008)

- Initiate: players in range and both in a Hub mode that allows it; `TradeRequest(target)`; the target accepts or declines. Rate limits and block/ignore lists apply.
- Session: server-owned trade session `{tradeId, offers[A], offers[B], goldA, goldB, confirmA, confirmB, revision}`. Each side adds items/gold from their own stash; items are **locked** (not escrowed in another container, just marked `lockedBy = tradeId` in the plan; a crash must release it, so the lock has a TTL and a recovery sweep).
- **Two-sided confirmation:** any change to either offer resets both confirmations (revision bump); both press Confirm on the same revision; a short cooldown (3 s) prevents bait-and-switch; final summary screen shows both sides.
- Commit: one transaction swaps items and gold atomically (plan both sides first; reject if either would not fit). Result is committed or nothing; both get the result with a ledger entry; disconnect or timeout cancels and unlocks.
- Safety: trade value limits for new accounts, same audit log, paid items non-tradable if policy says so.

### 15.4 What stays design-only until #12

All of 15.2 and 15.3 (durable trading is DISABLED per AGENTS.md: purchases, durable trading and marketplace stay off until #12 and recovery/authority tests pass). Buildable earlier: pure listing/trade state machines and tests with a fake clock and fake durable store (fault injected at every transition), index/search with fake data, UI mockups, and the visual market stalls.

### 15.5 Added open questions

17. Districts by race or by function (market, crafting, showcase, residential)?
18. Sale tax and listing fee levels; is the fee refundable on a sale?
19. Are there price bands per item, or free pricing with limits only on new accounts?
20. Is a mailbox (async settlement) acceptable as the delivery path for sold items and proceeds?
21. Showcase likes and "featured": human curation or automated score only?

---

## 16. Large Hub map: plot grid, district shards, streaming budget (owner decision 2026-12-22)

The Hub place is as large as the realms: map bounds +-8000 studs (16000 x 16000). The visual scene exists in the Hub place (Task B, draft saves only; see "Built state" below). Section 15.1's compact layout is superseded for dimensions; its topology (start plaza in the centre, four districts N/S/E/W) stays. The safe-space rules of section 14 apply to the whole map: no enemies, no combat, no player damage, owner-only containers.

### 16.1 World layout

| Element | Position / size |
| --- | --- |
| Start plaza, realm gates, party spot, race hall, hideout lodge | At the origin (flat zone, radius 200, ground level 0) |
| Districts (market quarter) | 1700 studs from the centre on N (Humans), E (Elves), S (Orcs), W (Dwarves) axes; flat zone radius 300 |
| Plot grids | Centre 2500 studs out on each axis; 6 columns x 7 rows of 128-stud cells = 768 x 896 studs, one flat terrace per district |
| Roads | Cobblestone, 28 wide, from the plaza to market and plot grid of each district; 22-wide connector roads between neighbouring markets; Mud shoulders; plot-grid lanes painted as Cobblestone |
| Water | 2 rivers (about 26 wide, deep enough to be continuous), 9 lakes, sea on the E and S edges (sea level -18, sand beaches) |
| Backdrop | Mountain wall (up to roughly 500 studs, rock and snow) on the N and W edges, sea on the E and S edges, so the map edge is hidden from ground level |

Plot platforms are Parts tagged `HomePlot` with attributes `District`, `PlotId` (e.g. `N01`), `SizeTier`, `Size`, `Row`, `Col`, `DesignOnly`. Tiers: 1 = 64x64 (rows 1-3, nearest the market), 2 = 96x96 (rows 4-6), 3 = 112x112 (row 7). 42 plots per district, 168 plots in the four districts.

### 16.2 District shards

A shard is one Hub server instance. Two ways to use the same map (design decision open, see O22):
- **Per-district shard:** one server hosts one district grid (42 plots, 30-50 target) plus the plaza; the other three districts are loaded as non-interactive scenery. Players are routed to a shard by district; friends/guild share a district key via the MemoryStore directory (section 13.1).
- **Whole-map shard:** the server hosts all four districts, and plots are loaded only for owners present (offline preview otherwise). Heavier; only with a player cap high enough to fill 168 plots.

Recommendation: per-district shards. Plot ownership is data (profile), not geometry: any server can bind `PlotId -> ownerUserId` from a registry at boot. All plots in the place are placeholders; no ownership or build logic exists. More districts or tiers are added by extending the generator and the registry, not by editing plots by hand.

### 16.3 Load and streaming budget

- StreamingEnabled stays on. Terrain is voxel data and streams by itself. Vegetation is grouped in region folders `Hub/Scenery/Veg/<cx>_<cz>` (256 studs), Anchored, CanCollide false, CanTouch false (small plants also CastShadow false), so the engine streams them by region.
- Current instance count under Workspace: about 37,000 (8,524 plants in 1,536 region folders, 168 plots with billboard labels, 4 market quarters with 9 stalls each, plaza, gates, hideout lodge). Terrain: 3,969 chunks of 256 studs.
- Vegetation is scattered sparsely (about 8.5k plants over a 6000-stud radius) on purpose; add density near plots later per tier (garden decor belongs to the plot's own build budget, section 13.2).
- Per-plot live content budget and per-shard budget are defined in 13.2; the map budget leaves room because plots are empty platforms until built. Needs profiling in a playtest before choosing the build budget (not measured).
- Teleport/spawn: lobby spawns at the plaza; the player's plot is reached by walking, a "go home" teleport inside the shard, or a district teleport board (not built).

### 16.4 Generator and reproducibility

The terrain generator is kept in the Hub place (`ServerStorage/_HubGen`, `_HubVeg`), not in git, following the realm sessions: deterministic layered `math.noise` heightmap, written chunk by chunk with `Terrain:WriteVoxels` (4-stud voxels, 256-stud chunks, about 160 s for the whole map), flat zones with smooth blending, roads graded along the low-frequency height, river/lake carving, sea level, mountain and coast edge shaping, materials by slope/height/noise (Grass, LeafyGrass, Ground, Rock, Snow, Sand, Mud, Cobblestone, Slate) with jittered thresholds. Note: Roblox caches `require` per ModuleScript instance; clone the module to run an edited version.

### 16.5 Built state and limits (honest status)

Built (draft saves, not published): the terrain, plaza (unchanged from Task B stage 1-4), four district market quarters (placeholder stalls, boards, lamps), 168 plot platforms, roads, rivers, lakes, sea, mountain backdrop, biome vegetation.
Not built or not verified: waterfalls; bridges (roads do not cross rivers on purpose; no crossings exist); no playtest, no walkability or collision check, no streaming or performance measurement, no mobile check (game is PC-first); no plot ownership, build system, persistence or purchases. Edit-mode screenshots only.

### 16.6 Added open questions

22. Per-district shard (recommended) or whole-map shard?
23. How many plots per district should be reserved for the free starter tier vs paid larger tiers (current rows: 3 / 3 / 1)?
24. Should districts be per race (current placeholders) or neutral, given plot owners of any race?

---

## 17. Decisions recorded (owner, 2026-12-22)

Owner answer "follow your recommendation" for the open questions, relayed through the coordinating session (not typed into this session by the owner). Recorded as decided; every other numbered question keeps the proposal given at its place in this document unless it appears here.

| Question | Decision |
| --- | --- |
| 1, 13 Hideout or Homeland first | **Private Hideout first.** Homeland (land purchase, free-grid plots) is a later phase; data model stays plot-ready (section 13.5). |
| 2 Visitor rights | View-only always, no shared chests (sections 4 and 14). |
| 3 Stash expansion | Tabs 1-5 earnable by hideout level; extra capacity may be a paid convenience, never raid power (section 5.1). Conflict with the earlier "only Robux" remark (EXPEDITION-DESIGN, #80) stays open there. |
| 4 Hunger/thirst in the hideout | Hearth is purely cosmetic. |
| 5 Free-text greeting | None; nameplate titles come from an unlocked list. |
| 22 Shard model | Per-district shards (section 16.2). |

Consequences: slices 0-4 of section 11 proceed as written; section 13 (Homeland) and the marketplace (15) stay design only, behind #12 and the receipt work. Purchases, persistence and durable trading remain disabled.

---

## 18. Several run entry points and exploration content (owner order 2026-12-22)

### 18.1 Entry points into extraction runs

With a 16000-stud Hub a single gate at the plaza is not enough. Every entry point is only a *door*: all of them feed the same global queue per realm and use the same teleport flow (section 8.2). A player or party queued at one station is the same queue entry as at any other; stations differ only in convenience and look.

| Station | Where | Gates | Count |
| --- | --- | --- | --- |
| Start plaza | Origin | One gate, the combined realm "Vier Reiche" (owner decision 2026-12-25; the four single realm gates below are the earlier plan, not offered for now) | 1 |
| District Departure Hall | Each market quarter, 190 studs outward of the stalls | The district's own realm (Humans N, Elves E, Orcs S, Dwarves W) | 4 |
| Expedition Camp | NE (3000,-3000), NW (-3000,-3000), SE (3000,3000), SW (-1700,2900) | All four realms in an arc around a campfire, tents, queue boards | 4 |

Each gate has a `RealmGate` tag with `Realm`, `RealmPlaceId`, `Station` (`Plaza`, `District`, `Camp`) and a disabled `ProximityPrompt`; each queue board carries `QueueBoard` and the realm. Rules for the real implementation:
- A party must be complete and ready (leader at the gate) before the leader can queue; members within 80 studs or in the party UI only; a stale or duplicate request is rejected (idempotent queue entry keyed by party id and realm).
- Leaving the area does not cancel the queue; the leader can cancel from the queue board at any station. Teleport happens once, from wherever the party stands.
- Camps and halls are safe-zone entry points, not spawn points: they do not change where players respawn in the Hub.
- Stations are data (tag + attributes), so more camps (e.g. coast, mountain pass) can be added without code.

### 18.2 Exploration content (all safe zone, no combat, nothing functional)

Landmarks in the district market quarters (one per race, design placeholders): Humans clock tower, Elves lumen grove (giant tree plus lantern ring), Dwarves great forge with chimney and fire, Orcs warband totem with bonfire. Each district also has a **showcase row** of five pedestals (`ShowcaseSpot`, for owner-picked items, section 14) and a **secret garden** (hedge ring with a gap, bench, glowing flower, `EasterEgg`).
Plaza secrets: wishing well with a coin, a golden acorn on the Race Hall post, a harmless goblin statue behind the Featured board, a humming rune stone.
Outskirts: whispering stone circle (NE), observation tower on a high point (NW), southeast lighthouse, shipwreck with a half-buried chest on the south beach, hermit hut with dock and boat on the western river, heart-tree clearing with a swing, Whitewater Falls on the NW slope (a water ribbon on a slope, not a sheer cliff).
Easter eggs carry `EasterEgg` with `EggId` and `Hint` attributes; there is no discovery tracking, reward or persistence (design: discovery badges are cosmetic/trophy-only, no power, after #12).

### 18.3 Verification limits

Edit-mode screenshots only; no playtest, no walkability or streaming check of the new props. Camps sit on uneven terrain on a Part platform with a mud skirt; their positions were chosen by coordinates and probe heights, not tuned in play.

---

## 19. Streaming and performance (owner requirement, all places)

Goal: the Hub loads fast at +-8000 studs with many players. State below is what is set in the draft place (version 14); nothing is measured yet.

### 19.1 Applied in the place

| Item | Setting |
| --- | --- |
| StreamingEnabled | on; `StreamingMinRadius` 128, `StreamingTargetRadius` 1536 (PC first), `StreamingIntegrityMode` PauseOutsideLoadedArea |
| Spatial chunking | vegetation in 1,536 region folders (`Scenery/Veg/<cx>_<cz>`, 256-stud cells); districts, stations, landmarks and outskirts are separate top-level folders, so each district streams as its own unit |
| Atomic | 48 buildings/props (departure halls, camps, gates, market quarters, landmarks, outskirts sites, lodge parts): they appear whole or not at all |
| Persistent | only the plaza realm gate(s) (4 in the earlier plan, 1 now) (critical, always loaded) |
| LOD | `LevelOfDetail = SLIM` on 8,530 static models (all vegetation, stations, landmarks, outskirts). SLIM is BETA and needs a published place with Team Create; the property accepts the value in Edit, but its effect is NOT verified. `Workspace.EnableSLIMAvatars` is not exposed in this Studio build |
| Decor parts | 8,766 non-collidable parts set `CanQuery=false`, `CanTouch=false`, `CastShadow=false`; neon parts no shadows |
| Lights | 112 point lights, all `Shadows=false`; fire 8, smoke 2, particle emitter 1 |
| Billboard GUIs | `MaxDistance` capped at 300 studs (400 GUIs; plot labels) |

### 19.2 Instance counts (Edit mode, Workspace)

38,104 descendants; 17,237 models; 9,792 parts of which 1,026 collide/queryable and 967 cast shadows; 112 lights. Terrain is voxel data, not instances. About 8,500 vegetation models dominate the model count.

### 19.3 Not done / to measure

- No playtest, no MicroProfiler, no memory or load-time numbers; the radii are starting values to tune under load with many players.
- Plots (168 `HomePlot` parts) and market stalls are not yet merged into fewer parts; if streaming cost shows up, merge static plot labels into one SurfaceGui atlas or stream plot content per shard.
- Per-shard server separation (section 16.2) is the main scale lever; one server holds one district shard, not all +-8000 studs of players.
- Rules for new content: group static decor in Models (not Folders), make decor non-collidable/non-queryable/no shadow, keep light and particle counts low, add critical items as Persistent only when needed.

---

## 20. Walking distances: gate plazas in every district and Hub fast travel (owner feedback 2026-12-22)

The Hub is +-8000 studs; walking to the centre for every run is too far. Two measures: more gate plazas, and server-authoritative fast travel inside the Hub.

### 20.1 Gate plazas (built in the draft place, version 16)

Note (owner decision 2026-12-25): the hub offers one gate only, into the combined realm "Vier Reiche" (realm id `four`, place 76842038277632); the four single realm places get no hub gate for now. The gate counts in this section and in section 18 describe the earlier plan.

| Station | Count | Gates | Queue boards | Party spot |
| --- | --- | --- | --- | --- |
| Central plaza | 1 | 4 (all realms) | 4 | 1 |
| District gate plaza (N/E/S/W, formerly "Departure Hall") | 4 | 4 each = 16 | 16 | 4 |
| Expedition camp (NE/NW/SE/SW) | 4 | 4 each = 16 | 16 | 4 (campfire) |
| Total | 9 | 36 | 36 | 9 |

All gates carry the tag `RealmGate` with `Realm`, `RealmPlaceId`, `Station` (`Plaza`, `District`, `Camp`), `DesignOnly=true` and a disabled prompt; every station feeds the same per-realm queue (section 18.1). Landing anchors: 36 `PortalAnchor` parts in `Hub/PortalAnchors` (one in front of each gate, same attributes), used as the arrival point for returns from a realm. Party spots carry `PartyMeetingSpot` (with `Station`, and `District` where applicable).

Streaming: the four central gates are Persistent. District plazas and camps are Atomic models, not Persistent: persistence everywhere would load 36 gates for every player; the streaming radius already loads a plaza when the player is near. If a gate must be addressable from afar (queue state), keep that in server data, not in loaded parts.

### 20.2 Fast travel inside the Hub (design, not built)

Anchors exist as 10 parts tagged `FastTravelAnchor` in `Hub/FastTravel` with `AnchorId`, `Kind` (`Plaza`, `District`, `Camp`, `Hideout`), `Label`, `DesignOnly`: central plaza, 4 district gate plazas, 4 camps, and "My Camp" (`OwnerOnly`; the real camp location follows the player's private hideout, #129). Own plot/camp and plots are targets once ownership exists (#135).

The map UI is NOT designed here. The navigation session owns the map (`docs/NAVIGATION-DESIGN.md`, branch `claude/laughing-elbakyan-418f8d`): the Hub only supplies data. Needed from it: Hub realm extents (+-8000) in `NavRealmData`, and the `FastTravelAnchor` parts exposed as POIs (that design's generator reads parts tagged `MapPoi`; either also tag anchors `MapPoi` or have the generator read `FastTravelAnchor`). Per that design, hidden extraction points are never drawn; Hub anchors are public.

Server-authoritative flow (same intent -> validate -> plan -> commit shape as section 7):
1. Client sends `{opId, anchorId}` only (never coordinates).
2. Server validates: `anchorId` exists in server-side anchor data; player is in the Hub place; character alive; not in a party queue, not in a run, not being teleported; target is a safe-zone anchor; `OwnerOnly` anchors only for the owner; cooldown (proposal 20 s, short for plaza-to-plaza); rate limit; idempotent `opId`; one travel at a time.
3. Server moves the character itself (`PivotTo` to the anchor landing point, streaming-safe via `StreamingEnabled` request or `Player:RequestStreamAroundAsync` first), then replicates the result. No client-driven teleport.
4. Travel is blocked while the party is queued or in a run; a party leader's queue is cancelled explicitly, never implicitly.
Hub is a safe zone (section 14), so there is no combat-escape concern here. Paid fast travel is not proposed (convenience only; owner decision if ever).

### 20.3 Open question for the owner (Q25): opening the map "in a place" and teleporting to the neutral area

The owner also wished to open the map while in a realm and teleport to the neutral area. Implications:
- Teleporting out of a realm during a raid is an early leave: it bypasses extraction rules, lets players abandon a losing fight, and breaks risk/reward (loot at risk, ADR 0020 hardcore loss rules, FR extraction loop #1/#3).
- Teleport commands are exploit targets (combat logging, escape from ambush, duplicating loot across servers).
Options: (a) Hub-only fast travel, realms only left via extraction points (strict); (b) realm abort with a clear penalty (lose all raid loot, brief lockout, maybe a death-equivalent state), available only outside combat and after a delay; (c) free teleport out (not recommended).
**Recommendation: (a) now, (b) later as an explicit "abort run" action with full loss of raid inventory, a channel time that cancels on damage or movement, and cooldown; never (c).** The map in a realm stays navigation help only, in line with the navigation design (no teleport button in realms).

### 20.4 Not done / unverified
Edit-mode screenshot of one gate plaza only; no walkability or playtest. Fast travel, queue, party and map integration are not implemented. District gate plazas sit on a widened slab and may need terrain flattening checks per district. Counts come from tag queries in Edit mode.



---

## 21. Decided: abort run, Hub-only map fast travel (owner, 2026-12-22, relayed through the coordinating session)

History: an earlier relay said "decided", a later one said "unconfirmed (possible misunderstanding)", the latest says **owner confirmed (final)**. This section records the latest relay; it is not typed by the owner into this session. If it changes again, update here.

Decided:
- **Map fast travel is Hub-internal only** (place to place: plazas, districts, own plot/camp; section 20.2). No map teleport in realms.
- **Realms get an abort option**: a player who no longer wants to play the raid aborts via the menu and returns to the neutral Hub, **at his own camp**. He loses everything he wanted to extract (carried loot and gear of the run); the secured stash and camp stay untouched. [Updated 2026-12-30, owner decision: an abort now keeps the worn gear, which comes home; only what is carried beyond the starter kit and the loot of the run are lost. See EXPEDITION-DESIGN section 5a, "Death, abort and disconnect".]

### 21.1 Flow (server-authoritative; proposal, numbers open)
1. Menu "Abort run" opens a confirmation that lists what is lost (carried raid inventory, unsecured gear, raid loot) and kept (secured stash, camp, profile, banked currency).
2. Client sends `{opId, kind="AbortRun"}` only. Server validates: player is in a realm run; run state is `InRun` (not extracting, aborting, ended, teleporting); abort cooldown free; rate limit; idempotent `opId`; combat lock (below).
3. Short channel (proposal 10 s): countdown shown; cancels on taking or dealing damage, death, or leaving the run; no invulnerability; the player may keep moving.
4. On completion the server plans the loss first (pure planner), commits it as one transaction through the same journal as extraction and death (#12), clears the run's raid state and party/queue entry for that player, then teleports the player to the Hub.
5. Replicate result; telemetry after commit (ADR 0023).

### 21.2 Combat: recommendation
**Block the abort in combat.** Abort is unavailable while the player dealt or took damage within the last `combatLockSeconds` (proposal 10 s), and the channel cancels on damage. Reason: otherwise it is a free escape from an ambush and combat logging by menu. The penalty (full raid loss) is meant for players who give up, not for dodging a lost fight. A dying player is not helped by abort; death rules apply as before.

### 21.3 Return to camp (Hub anchor)
Arrival uses the player's own camp: anchor `hideout.own` (`FastTravelAnchor`, `OwnerOnly`, tag `HideoutSpawn` in the lodge, section 20.2) once the private hideout exists (#129); until then, fallback to the central plaza `PortalAnchor`. The arrival is a server-side move of the character, with streaming around the target requested first, and `Player:RequestStreamAroundAsync` before releasing control. The camp is a safe zone (section 14). A party member's abort does not move the party.

### 21.4 Hooks for the Extraction code (session "Eldoria issue #1" owns run start/extraction)
- Run FSM state `Aborting` between `InRun` and `Ended(aborted)`; guards: not `Extracting`, not in combat, cooldown free.
- One server entry `RunAbort.request(player, opId)` and a pure `planAbort(runState, inventory, rules)` returning the loss/keep sets, tested with fake clock/RNG; commit through the same transaction core as death/extraction.
- `combatLock` and the channel use the injected clock; cancel events come from the existing damage and death paths (no polling).
- `RunEnded{reason="aborted"}` reuses the Hub return flow with the camp arrival anchor; queue and party state cleared with the run.
- Flag default OFF with the other run flags; no durable write before #12.

### 21.5 Open numbers
Channel length (10 s), combat lock (10 s), cooldown after abort (5 min), whether secure-container or safe-pocket items survive (the secured stash does), extra lockout (none or short), free abort right after spawn (anti-grief for bad spawns), Hardcore differences (ADR 0020), party rules (leader vs member abort).

---

## 22. Collision policy (owner bug "player walks through models", 2026-12-22)

Finding in the Hub place: hand-built structures (lodge, gates, stalls, plot pads, landmarks, outskirts props) were already `CanCollide=true` and `CanQuery=true` (0 collidable parts without query). The walk-through came from the vegetation kit: every plant is one `MeshPart` whose collision is off (it had been set off for decor/streaming), so tree trunks were passable.

Policy and what was done:
- Solid structures and large props: `CanCollide=true`, `CanQuery=true`, default Box fidelity for simple shapes; Hull only for rounded props; PreciseConvexDecomposition only for a few landmarks where an opening matters (none needed yet).
- Gates and doorways stay passable: only pillars and lintel collide; the portal plane (`RealmGate`) is `CanCollide=false`.
- Trees: the canopy mesh stays non-collidable; each tree gets one invisible `TrunkCollider` cylinder (Transparency 1, `CanCollide` and `CanQuery` true, no shadow, no touch) sized from the model bounds (diameter 6% of width, 1.2 to 4.5 studs; height half the model, 6 to 16 studs). 3,363 colliders on 15 tree kinds in the scatter plus the hand-placed heart and lumen trees. Bushes, flowers, grass, reeds and litter stay non-collidable.
- Non-collidable by design: markers (`PortalAnchor`, `FastTravelAnchor`), glass showcase covers, water ribbons, particles, labels, banners.
- Streaming cost: one cheap cylinder per tree; no precise fidelity anywhere. Re-check the budget under load.

Verification (Studio playtest, single player, server-side `MoveTo` scripts): walking into a tree trunk collider is blocked; walking into a gate pillar along the gate's own axis is blocked; walking through the gate opening passes. Not verified: entering the lodge through its door, rocks (the kit has none), stalls, walls elsewhere, collision at district plazas and camps, mouse/raycast side effects of invisible colliders, performance with many players.

### 22.1 Follow-up checks (district plazas, stalls, camps, spawns)
- District gate plaza (North): pillar blocks, gate opening passes (playtest, `MoveTo` scripts). Camp platform walkable to the campfire edge.
- Market stalls: counter, posts, awning and sign are `CanCollide=true`/`CanQuery=true` and a raycast hits the counter; the **walk-through test is inconclusive**: far from the origin the server-side teleport of the test character was unstable (the character did not stay at the stall), so a stall block/pass result could not be established. Re-test with a real client walking to the stall.
- Raycasts and mouse: the invisible `TrunkCollider` cylinders are hit by default raycasts (verified). Scripts that use `Mouse.Hit`/raycasts for interaction should use `RaycastParams` with a filter or a `CollectionService` tag check; the colliders carry the name `TrunkCollider`.
- Lobby spawns: the four `LobbySpawn` pads sat about 0.8 studs inside the terrain (pad top 1.0, terrain 1.8); they were raised to the terrain surface and `Duration` set to 0 (no ForceField flicker; the Hub is a safe zone). `HideoutSpawn` stays disabled until the private hideout exists. A player's first spawn is on the plaza pads (verified in one playtest: spawned at plaza, state Running). Spawn pads are 6 studs apart, not overlapping.

### 22.2 Market stall test result and a placement defect
- Deterministic test (client-side playtest: character anchored while streaming, then released, `MoveTo` along the counter's look axis, auto-jump off): the character stopped in front of the counter face (about 0.25 studs outside it) and stayed there for 6 s. Result: **the stall blocks**.
- Defect found by the same check: all 36 market stalls sat 2.0 to 2.4 studs **inside the terrain** (stall base 2.6, terrain 4.6 to 4.8). The stalls were raised to the terrain surface (residual sink 0.00, measured by raycast).
- Same check, **not fixed yet**: the four gate plazas (`DepartureHall_*`) sit 1.4 to 2.9 studs into the terrain (the invisible-looking floor slab is under the surface, pillars still stand), and the four landmark groups sink 2.3 to 2.5 studs (East reports 14.5, probably the large tree's bounding box). Their `PortalAnchor`/`FastTravelAnchor` landing parts share the same offset. Fix proposal: raise each hall/landmark model and its anchors by the measured sink, then re-measure.

### 22.3 Placement defects fixed (draft place version 23)
The district gate plazas were raised by 1.6 to 3.6 studs, the landmark groups (clock tower, lumen grove, great forge, totem), their showcase rows and secret gardens by about 2.0 to 2.5 studs, so each base sits on the terrain surface (measured by raycast against terrain); the plazas' `PortalAnchor` and `FastTravelAnchor` landing parts were raised with them. The 14.5-stud reading for the East landmark was a bounding-box artifact of the tall tree; the mound was sunk about 2.5 studs and was set onto the terrain. Checked by screenshots of the East grove and the South plaza only; camps and outskirts sites were not re-measured, and no walk test was repeated after the move.

---

## 23. Round report: collision proofs, spawns, frame time, plaza dressing (draft place versions 24-26)

### 23.1 Deterministic playtest results (server-side physics: `SetNetworkOwner(nil)`, character anchored while placed, released, `Humanoid:MoveTo`, auto-jump off)
- **Market stalls:** all four districts: the character walking at the counter's front stopped about 0.55 studs from the counter face (character radius) and stayed -> **blocked**. (Earlier "passed through" readings were a sign error in my test: object-space +Z is the counter front.)
- **Gate plazas N/E/S/W:** a pillar blocks (10.5 of 16 studs left); the gate opening passes (0.4 to 0.8 studs from the goal). **Camps NE/NW/SE/SW:** gate pillar blocks.
- **Lobby spawns:** 8 respawns landed on three of the four pads (-9/22, 9/22, 9/28; the fourth is random-unlucky, not disabled), floor Slate, state Running, no ForceField (`Duration` 0), pad tops 2.85 above terrain contact. `HideoutSpawn` stays disabled.
- Not tested: the lodge from the door after the move (tested earlier, passes), outskirts props, many players, client prediction (server physics only).

### 23.2 Frame time Realistic vs Soft (indicative only)
Client `RenderStepped` over 8 s at the plaza spawn in a Studio playtest on a machine the owner said was heavily loaded: **Realistic** avg 29.7 ms (34 fps), p50 18.8 ms, p95 73.3 ms; **Soft** avg 25.7 ms (39 fps), p50 20.0 ms, p95 57.0 ms. The difference is within noise given the load and Studio overhead; no MicroProfiler capture. Conclusion: no clear evidence of a large cost for Realistic, but this must be re-measured on a quiet machine with the MicroProfiler before relying on it.

### 23.3 Eye-height checks and plaza dressing
Ground-level views of the four district gate plazas showed identical flat slabs. Added `Hub/PlazaDecor`: per district a lamp-post row (9 posts, 5 warm point lights without shadows, 4 race-colour banners), a direction signpost to the central plaza, three boulders, and a district flora mix (Humans oak/birch, Elves willow/blossom, Orcs dead/thorn trees, Dwarves spruce/hazel; 56 plants). Models are SLIM; lights add 20 point lights (total about 132). Not re-checked for walkability around the lamp row.

### 23.4 Status of fast travel (Hub-internal)
Design only (section 20.2): anchors exist (10 `FastTravelAnchor`), no server script, no map integration. The navigation design (`docs/NAVIGATION-DESIGN.md`, branch `claude/laughing-elbakyan-418f8d`) owns the map UI and has no teleport action yet; first step is an issue-level agreement (#146) on the contract: server `FastTravel.request(player, opId, anchorId)` with the validation list of section 20.2, and the map sending only `anchorId`. Not started in code here.

### 22.4 Camp correction (draft place version 24)
Measured by raycast against terrain: all four expedition camp platforms sat about 1.0 stud below the highest terrain point under them (on the uphill side). Each camp model, its gate landing parts (`PortalAnchor`) and its `FastTravelAnchor` were raised by 1.1 to 1.2 studs so the platform top is 0.15 above the highest sampled terrain. The camp gate pillars block in a server-physics playtest (section 23.1); a walk across the raised platform was not repeated after the move, and the outside places (stone circle, tower, lighthouse, wreck, hut, heart tree, waterfall) have only been measured, not re-checked by screenshot. The measured gaps of 1.9 to 5.4 studs for them come from comparing the model's lowest point with the terrain at its centre on slopes, and are not treated as defects until a screenshot shows one.

### 22.5 Camp walk test and outskirts screenshots (after the Rojo sync, draft place version 28)
- Camps (server-physics playtest, character released at 40 studs from the centre, `MoveTo` the campfire edge): all four reached the fire (0.7 to 0.8 studs left). Northeast stood on the platform top; Northwest, Southeast and Southwest stood about 2 studs above the platform top, i.e. terrain pokes through the platform on that side (the platform was only raised to the highest of nine samples within 50 studs). Walkable, but visually uneven; a flatter bed (terrain flatten under the platform) is the proper fix and was not done.
- Outskirts by screenshot: observation tower and hermit hut sit on the ground and the hut stands at the river bank (fine). **Waterfall is poor:** a flat glass ribbon cuts through the terrain slope and does not read as a waterfall; it needs rework (several staggered ribbons or a terrain cliff with a mist pool) before it counts as a landmark. Stone circle, lighthouse, wreck and heart-tree clearing were not re-screenshotted this round.
- 36 `RealmGate` prompts are activated at runtime by the synced scripts (reported by the run owner); not verified here.

## 24. Placement rules: water and bridges (owner, 2026-12-22)

Rule: towers, trees, buildings, stalls, plots and spawn/anchor parts must not stand in rivers, lakes or the sea; bridges must connect two real banks, never end in the air or inside a hill. Every generator and manual placement checks this.

Check used (Edit mode, Luau): a downward raycast against `Terrain` with `IgnoreWater=false`; a point is "in water" when the first hit material is `Water`. Applied to the whole place: 4 of 8,511 scattered vegetation models (2 oaks, 1 spruce, 1 bramble) were in water and were removed together with their trunk colliders; no hand-placed station, landmark, outskirts site (apart from the deliberate pool and boat at the waterfall and hermit hut), plot, market stall, spawn or anchor stands in water. Footprints were sampled at the model pivot only, not at every corner.

Bridges: none exist yet (roads deliberately stop at rivers). When bridges are added: both end points must raycast onto non-water terrain at the bridge's deck height +-1.5 studs with a walkable approach path, the deck must clear the water by at least 2 studs, and no end may be inside terrain (raycast from deck end downwards and sideways). Implementation should place bridges from river geometry (crossing points of the road graph with the river), not by hand, and verify with a walk test across.

Corner check (3x3 footprint grid per model, 227 footprints: stations, landmarks, outskirts, plaza decor, market stalls, all 168 plots, lodge floor): only the waterfall model touches water, by design.

Waterfall rework (draft place version 31): the first block-built version looked wrong in screenshots and was replaced by a terrain-carved drop. A plateau about 17 studs high was raised behind the river (`WriteVoxels`, rock under grass, soft sides), giving a cliff step of about 11 studs between the stream lip (water level 10.5) and the river pool (-0.3). A stream channel (8 wide, Terrain water) runs back along the plateau; the falling water is two thin translucent sheets on the cliff face, with a mist emitter, boulders around the pool and a billboard label. Server-physics walk test: from the pool side the character stops at the cliff foot (2.2 studs short, swimming), along the stream bank to the lip and across the stream on the plateau both succeed (0.7 studs short). Not verified: the look. The Edit-view capture camera did not reach the requested positions (it sat inside water or behind the plateau), so no screenshot shows the falls convincingly; check it in a playtest from the pool side. Terrain voxels are 4 studs, so the stream is blocky; water sheets are Parts, not a Terrain water fall.

## 25. Area names: banner and map labels (owner idea, 2026-12-22)

Owner idea: when the player enters a named area, show its name (as in Red Dead Redemption or GTA) and let it fade out after a while; the same names appear on the in-game 2D map. Floating world labels (billboards) are not used for this because they disappear inside hills (seen at the waterfall). The banner is fixed at the top of the screen, directly **below the compass** (`NavigationCompass`, on main).

**Data (built in the Hub, draft version 32):** 21 invisible `AreaZone` parts under `Workspace.Hub.AreaZones` (CanCollide/CanQuery/CanTouch off, 400 studs tall, axis-aligned boxes around the area): 4 districts, Elderon Plaza, Your Hideout, 4 gate plazas, 4 expedition camps, 7 outskirts landmarks. Attributes: `AreaId` (stable, e.g. `district.north`), `DisplayName`, `Kind` (district, hub, hideout, gateplaza, camp, landmark), `Priority` (higher wins when zones overlap: landmark 50, camp/gate plaza 40, hideout 30, plaza 20, district 10), `Subtitle`, `DesignOnly`. Boxes are rough AABBs from model extents and not yet playtested for edge feel; display names are working names.

**Client behaviour (proposed, not built):**
- Detect the current area with a cheap check at about 4 Hz (point-in-box against the tagged parts, or `GetPartBoundsInBox` at the character), never per frame; no Touched events. Highest `Priority` wins. Banner fires only when the area id changes and not again for about 20 s in the same area.
- Banner: name large, `Subtitle` small, fade in 0.4 s, hold 3.5 s, fade out 1 s; queue at most one pending banner; ignore while the map or a full-screen UI is open; respect reduced-motion and a settings toggle.
- Landmarks (`Kind=landmark`) use "Discovered" the first time, which later can feed the exploration/achievement track and map fog; discovery state is a player-owned client-visible snapshot, server-validated if it ever grants anything (it grants nothing now).
- Map: the same `AreaZone` list drives text labels on the 2D map (`NavigationMapView`), shown by zoom level (districts always, camps and landmarks when zoomed in, undiscovered landmarks hidden or greyed). One data source for banner and map; the Hub and the realm places each carry their own zones.

**Ownership:** the compass and map code belong to the navigation work (`docs/NAVIGATION-DESIGN.md`, #146); this section is the data contract and behaviour proposal. Open for that session: attach point under the compass, map label API, and whether discovery state is persisted. No script was written or changed here.

### 25.1 All places, not only the Hub (owner, 2026-12-22)

Owner: the same applies to the landscapes of the Humans, Dwarves, Orcs and Elves. Zones should be named on the 2D map there too, and the player should notice when crossing from one zone into the next; together with the compass this tells whether one is walking in the right direction.

**One zone source for every place.** Each place (Hub and the four realms) carries `AreaZone` parts with the same attributes as section 25, plus a `ParentAreaId` (hierarchy: realm region > district or town > site). The repository already has zone moods (`ZoneMoodDefs`, `docs/ZONE-MOOD-WEATHER.md`) with a known gap "no zone region data"; the area zones should be that missing region data, so mood, banner and map labels read the same ids (`greenvale`, ...). That is a reuse decision, not a second zone system. Each realm session authors its own zones in its own place (not done here: the realm places are not mine to edit).

**Hierarchy and banner rule (proposal).** Region names are large on entry, towns/sites smaller; crossing into a new region shows the region name, crossing into a site inside the same region shows only the site. Same-level neighbours: the new zone's banner fires on change, with hysteresis (about 8 studs inside the new box before firing, so walking along a border does not flicker) and the 20 s per-area cooldown from section 25.

**Orientation.** Besides the banner, the compass bar may show the current zone name quietly, and the map labels are readable at the default zoom for regions. Zone borders should follow visible terrain (ridge, river, road) where possible so the change of name matches what the player sees.

**What the research showed (honest status).** A web check found only general facts: Red Dead Redemption 2 organises its world as states > regions > towns/camps/landmarks, its map starts covered and clears as you travel, and not every place is named. It did **not** find a source for banner timing, first-time versus repeat rules, or nested/overlapping zones. The commonly remembered patterns (WoW: zone title at the top centre on every zone change plus a subzone line; Skyrim and Elden Ring: first-discovery title; RDR2: small name near the minimap that fades; large curved region labels at low zoom, small labels at high zoom) are unverified recollection. Before fixing the numbers, watch gameplay of RDR2, WoW and Elden Ring entering zones and decide by feel; the numbers in section 25 stay proposals.

**Tests (owner rule: backend code is always tested automatically).** The decision logic is a pure module, for example `AreaResolver` with `resolve(zones, position, previousAreaId, now)`, with Lune cases in `tests/shared` before any client UI: highest priority wins in overlaps; parent/child ordering; hysteresis at borders; cooldown per area; first-entry versus repeat; no banner on spawn into the same area twice; unknown/empty zone sets; invalid zone data rejected by the validator (missing `AreaId`, duplicate ids, non-finite sizes, unknown `ParentAreaId`, parent cycles). The banner and map rendering are client presentation and get a manual checklist in a disposable Studio place plus the pure-state tests; the Hub zone parts are validated by the same validator in CI once exported.

### 25.2 Map fog of war (owner decision, 2026-12-22)

Owner: the 2D map starts black and the area the player has seen becomes bright, at least in **hardcore mode**. In **normal mode** the whole map may be visible from the start.

Design consequences (proposal, not built):
- Two map reveal modes, chosen by game mode: `Full` (normal) and `Fog` (hardcore). The mode comes from the mode setting that owns hardcore rules (hunger/thirst hardcore-only is still undecided, see game focus notes); the map only reads it.
- Fog state is per player and per place: a coarse grid (for example 32 or 64 studs per cell, a bitset per realm) of revealed cells. The client reveals cells within a sight radius around the character at a low rate (about 2 Hz, no per-frame work) and draws the fog as a mask over the map; area labels (section 25) follow the same rule: in `Fog` mode a name shows once its zone has been entered or its centre revealed.
- Persistence: revealed cells are durable progress, so they belong to the profile and the recovery model (ADR 0019); until save writes are enabled the fog resets each session and this is stated in the UI. Whether fog resets per extraction run or is permanent per account is open; a run map in `Fog` mode probably starts black every run, the Hub and realm hubs stay revealed.
- The server owns the authoritative revealed set only if it ever grants something (it grants nothing now); presentation-only fog can stay client-side and be uploaded as a compact snapshot.
- Tests (backend rule): a pure `MapReveal` module (cell indexing, reveal within radius, merge of snapshots, bitset encode/decode round trip, size cap, mode `Full` ignoring fog) with Lune cases before any UI.

### 25.3 Owner decisions: fog per run, varying run starts (2026-12-22)

1. **Fog resets every run.** In hardcore (`Fog` mode) the run map starts black in each extraction run. Hub and realm hubs stay revealed. This closes the open point in 25.2; fog is therefore run state, not profile progress, and needs no durable storage (it can live in the run state next to the run lifecycle). Normal mode shows the whole map.
2. **Run start points vary.** A run does not always begin at the same spot. Proposal:
   - Each realm defines a validated list of start candidates (data, stable ids, e.g. `start.humans.03`) with tags: biome/zone, distance to the extraction points, exposure, and a minimum spacing from other starts.
   - The server picks the start at run creation from a seeded RNG (the seed is stored in the run record so the choice is reproducible for support and tests). The client never chooses it.
   - Rules: not the same candidate twice in a row for one player when more than one exists; a party always starts together at the same candidate (owner decision, 2026-12-22: not spread over the map), and the spacing rule against other players applies between parties, not inside one; never inside a hostile zone or too close to another player's start in a shared run; fall back to a safe default if the list is empty or invalid.
   - Interaction with fog: a different start with a black map makes orientation by compass and area names (25) matter; the start area name banner fires on spawn.
   - Interaction with the Hub: the 36 `PortalAnchor` landings in the Hub are departure points, not run starts; the run start is decided by the run owner (#1, #147) after the gate request.
3. **Tests (backend, automatic):** a pure `RunStartPicker` module with fake RNG and Lune cases: determinism per seed, no immediate repeat, spacing rule, same-start-for-the-whole-party rule, empty or invalid candidate list falls back, tag filtering, distribution sanity (every candidate reachable over many seeds). `MapReveal` (25.2) is tested as stated there; run-scoped reset is a case ("new run starts with an empty revealed set").

## 26. Outskirts density and sightlines (owner order via coordination, 2026-12-22)

Order: the Hub surroundings and district outskirts were bare; add vegetation, relief and structures so the outer areas have atmosphere and sightlines are broken. The Hub is a safe zone, so this is about mood, not hiding enemies. Frame budget first. Draft place version 35.

**Before (measured):** ring 0 to 300 studs: 0.0 plants per 128x128 cell; 300 to 600: 0.7; 600 to 900: 2.2; 900 to 1,400: 1.8 (98 percent of cells under 6 plants). 8,507 plant models (11,817 parts), 42,158 Hub instances. Client frame time (loaded machine, indicative, not MicroProfiler): plaza 19.1 ms avg (52 fps), stone circle 27.4 ms (37 fps).

**Added (all in `Scenery`, outside the plots, market quarters, gate plazas, camps, lodge and gate roads; nothing in water, nothing on cobble/rock/sand/mud/lane surfaces):**
- 22 terrain mounds (radius 20 to 32, 9 to 16 studs high, a third with rock) at 260 to 1,000 studs from the centre, at least 140 studs apart.
- 70 groves: 638 trees, 372 bushes and 262 flowers/ferns (`Veg/Density`, 42 region folders), cloned from the existing plant models, so mesh and texture assets are shared; all 1,272 models are `SLIM`, 758 trunk colliders.
- 8 ruins (broken walls and pillars), 6 standing-stone rows and 14 rock outcrops (`Scenery/Relief`, tag `HubRelief`), plain parts; no textures.
- Water check on every new object: 0 in water (checked again after the build).

**After (counted):** Hub instances 42,158 to 48,160 (+6,002, +14 percent); plant models 8,507 to 9,779 (+15 percent). Frame time after: stone circle 18.8 ms avg (53 fps) and plaza 21.1 ms avg (47 fps) in one run; a second plaza run gave 56 ms with a 1.8 s spike, and the first run right after starting play gave 392 ms. The machine was under load and streaming spikes dominate, so **no reliable frame-time comparison exists**; the honest statement is that no regression is visible in the stable runs and that the added instance count is modest. Measure again on a quiet machine with the MicroProfiler (`rbx-perf-profiling`) before the number is quoted.

**Eye-height captures:** the playtest client capture works (Client datamodel, scriptable camera at eye height). Two shots show a ruin wall and trees breaking the horizon at about 900 studs out, and a standing stone with a tree line behind it; both were taken at dusk in heavy weather fog, so distant relief is only a silhouette. No shot was taken of the mounds or of the districts' own edges.

**Limits:** ruins and standing stones are primitive parts, not art-reviewed assets; groves are random clusters and not yet checked for a path through every grove; the standing-stone site at (-510, -80) appears to stand on a cobble-looking surface, not checked; day shots and district-edge shots are still missing.

### 26.1 Second pass: district rims and approach ring, daylight captures (draft place version 37)

Correction: the districts lie 1,430 to 2,940 studs out (each box about 1,514 x 752 studs, centres at 2,183 studs), so the first pass (200 to 1,050 studs) covered the Hub surroundings only. Second pass:
- 45 groves in the approach ring 1,050 to 1,420 studs and 60 groves on the rims of the four districts (60 to 260 studs outside the district boxes), plus 12 rim mounds and 4 rim ruins. Added 1,092 trees, 694 bushes and 513 flowers; `Veg/Density` now holds 3,571 models, all SLIM; Hub instances 58,756 (from 42,158 before the whole density order, +39 percent). Nothing in water (checked per model).
- Frame time after the second pass was **not re-measured**: the machine is loaded and the earlier numbers were noise-dominated. Required before sign-off: MicroProfiler on a quiet machine at the plaza, a rim grove and a district interior (`rbx-perf-profiling`).
- Standing-stone site check (-510,-80): the stones stand on grass, buried 1 stud; the pavement-looking ground in the earlier shot was the lane beside the site. All ruin and stone sites sit 0.5 to 1.5 studs in the ground by design. Two rows (`StandingStones_4`, `_5`) overlapped mud/cobble and were moved to all-grass ground.

**Daylight eye-height captures** (playtest client, `ClockTime` about 14, ScreenGuis hidden, scriptable camera; the day/night script moves the clock on, so set it right before the shot):
1. Ruin and grove: camera (-436.5, 9.2, -289.4) looking at (-402.5, 8.9, -269.4): mound, conifers, broken walls and a standing stone break the horizon.
2. Waterfall from the south-west bank: camera (-3806.3, 6.8, -4940.4) looking at (-3780, 8, -4934): the terrain-carved cliff with mist reads as a waterfall base; the thin water sheet is barely visible and still weak.
3. East district rim: camera (2967, 6.7, -8) looking at (3012, 2, 12): a grove next to the district's lane at midday.
Not shot: the mounds from a distance, the north, south and west rims, the standing-stone rows in daylight.
