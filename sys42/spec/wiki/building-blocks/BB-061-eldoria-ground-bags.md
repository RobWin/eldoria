---
id: "BB-061"
type: "building-block"
title: "Eldoria-owned ground bags"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-003-roblox-server-gameplay]]"]
tags: ["building-block","inventory","loot","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: []
uses: []
location: "src/shared/Eldoria/GroundBagCore.luau; src/server/GroundBagService.luau; tests/shared/GroundBagCoreCases.luau; tests/shared/GroundBagServiceCases.luau"
state: "current"
superseded-by: 
---

# Eldoria-owned ground bags

## Purpose / Responsibility

One Eldoria-owned container mechanism for death drops, thrown-out items and spilled rewards (ADR 0021, `docs/adr/0021-eldoria-owned-ground-bags.md`). `GroundBagCore` holds the pure rules (caps, TTL, eviction, take-one and take-all planning); `GroundBagService` is the server service with injected effects, wired in `EldoriaServer.server.luau` (one ProximityPrompt, death hook). Items are taken one by one; take-all only into an empty inventory. No own remote (since G3c-2 the loot ops arrive through the `InventoryCommand` remote of [[BB-059-grid-inventory-and-capacity-gate]]) and no persistence.

## Evidence and location

Current source responsibility, covered by Lune tests only. Studio runtime behaviour is unverified. Enemy/NPC containers (after G2b) and the G4 two-inventory UI are later work. Bags are session-only; durable handling depends on #12.

## G3c loot window (Studio smoke test passed; Escape and take-all unverified)

G3c-1 adds a per-bag viewer set to `GroundBagService` (`openViewer`, `closeViewer`, `forgetViewer`, a range sweep while windows are open) and `takeEntry`/`takeAll`, which take one whole entry (or every entry, empty inventory only) through the injected all-or-nothing `addBasket`; a raising `addBasket` removes the entries, warns `UNKNOWN grant` and answers `unavailable` (no duplicate). G3c-2 wires them to the `InventoryCommand` ops `lootTake`, `lootTakeAll` and `lootClose` through `src/server/InventoryCommands.luau` and `EldoriaServer` (addBasket, footprint, send, gridRev; `BAG_OPEN_VIA_PROMPT = true` since 2d044a2: the prompt opens the loot window; Studio smoke test on the disposable copy: open, take one entry, emptied bag closes the window, Close answers lootClosed; Escape and take-all are NOT verified). `lootClose` is answered with `lootClosed` by `InventoryCommands` (once per empty-bucket period while the rate bucket is empty). Lune tests (`tests/shared/GroundBagServiceCases.luau`, `tests/shared/InventoryCommandsCases.luau`) and text guards, plus the Studio smoke test noted above.

Single take (Lune tests only, Studio UNVERIFIED): `takeEntry(player, bagId, itemId, n?)` takes the whole entry when `n` is absent, otherwise exactly `n` units through the same all-or-nothing `addBasket`; the entry is decremented by `n` (removed at 0, also on the `UNKNOWN grant` path) and `n` above the entry answers `not_found`. The loot window sends `n = 1` on Shift+click, right-click and a `[1]` button (ADR 0021 amendment note, `docs/INVENTORY-PROTOCOL.md`). Not idempotent by design; no new idempotency owner.

## Quality / Performance

See [[QR-021-prevent-unsafe-inventory-and-trade-commands]] and the [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
