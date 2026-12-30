---
id: BB-071
type: building-block
title: Place roles and realm run entry
status: draft
created: 2026-12-22
updated: 2026-12-30
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[BB-031-expedition-and-settlement-progression]]", "[[BB-015-loot-chests-and-resource-pickups]]", "[[BB-072-stash-transit-between-places]]"]
tags: ["building-block","extraction","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-101-expedition-and-extraction-loop]]", "[[FR-103-expedition-loot-state-and-extraction-resolution]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]"]
uses: ["[[BB-005-studio-owned-world-and-runtime-objects]]", "[[BB-062-player-profile-load-gate]]"]
location: "src/shared/Eldoria/PlaceConfig.luau; src/server/RealmRules.luau; src/server/RealmEntry.luau; src/server/RealmWorld.luau; src/server/GroundProbe.luau; src/server/RealmExit.luau; src/server/ExpeditionWorld.luau; src/server/RealmPlan.luau; src/server/RealmLayout.luau; src/server/RealmEnemies.luau; src/server/CampDirector.luau; src/server/CampGuards.luau; src/shared/Eldoria/ExpeditionNav.luau; src/client/EldoriaRealmExit.client.luau; src/client/EldoriaExpedition.client.luau; tools/studio/realm-layout-bake.luau; tests/shared/RealmPlanCases.luau; tests/shared/RealmLayoutCases.luau; tests/shared/CampDirectorCases.luau; tests/shared/CampGuardsCases.luau; tests/shared/ExpeditionNavCases.luau; tests/shared/PlaceConfigCases.luau; tests/shared/RealmRulesCases.luau; tests/shared/RealmEntryCases.luau; tests/shared/RealmExitCases.luau"
state: current
superseded-by:
---

# Place roles and realm run entry

## Purpose / Responsibility

`PlaceConfig` (pure) maps the place id and universe id to a role, hub, realm or sandbox, and says which systems that role boots. Unknown places are the sandbox. In a realm place the server computes a run layout once (starts, loot camps with bosses, extraction points; authored markers win), puts every new character on terrain at a random start (without one, near a random SpawnZone marker) and starts the gated extraction run once the player's load state is Ready. Without a usable marker the character is lifted to the terrain at its own position and no run starts. Extraction prompts exist at the extraction points of the layout (authored free ExtractionPoint markers and computed points). Camp enemies exist only while a player is near; the layout gives each camp the area it defends and a round, and adds patrols and road guards from `EnemyPatrol` markers ([[BB-078-enemy-mind]]). An authored camp marker with the attribute `GuardSite` is a guard camp: it is added to the other camps, and the loot of its site stays locked until all its enemies were killed ([[BB-015-loot-chests-and-resource-pickups]]). The lock returns when they respawn. During a run the HUD shows the nearest extraction point, or the one the player's map waypoint sits on, with a client-side ring marker (neon segments on the terrain, posts, beam, label). Worn equipment is extracted with the loot, and after a finished run that ends in a teleport (extraction, timeout, abort) the inventory takes nothing new until the teleport. A death alone in a realm no longer ends in a teleport (owner decision 2026-12-30): the character respawns at a start point and a new run begins in the same realm, so the inventory is not frozen after a death. A player can abort the run through a channel that damage ends, or go home when no run is active; both keep the worn gear (owner decision 2026-12-30). A run timeout still returns the player. The target expedition domain stays [[BB-031-expedition-and-settlement-progression]].

## Interfaces

Offers `PlaceConfig.role`, `boot`, `realmOf`, `gateDestination`, `gateLabel` (prompt text: the gate's DisplayName attribute, else the realm name) and `runSliceEnabled`. The hub offers one gate, into the combined place "Vier Reiche" (realm `four`, place 76842038277632; owner decision 2026-12-25), the four single realm places have none for now; the server scripts and the expedition and settlement clients read them at start. `RealmRules` (pure) chooses spawn points and samples; `RealmEntry` (injected ports) owns the order hold, stream, place, wait for load, start; `RealmWorld` reads the Studio markers and moves characters; `GroundProbe` holds the downward raycasts shared with the loot chests. `RealmPlan` (pure) computes the layout and `RealmLayout` reads the markers and memoises it for the run controller, the loot chests and the enemies. `RealmEnemies` (no services) says who stands in a camp, which player positions count and whether a camp body may be destroyed; `CampDirector` (injected ports) spawns and removes them and says whether a guarded site is cleared; `CampGuards` hands that answer to the loot chests and answers "locked" until the server has registered it. `RealmLayout` links a container to its site once, by its own `GuardSite` or the first ancestor named like one, before and outside the plan build: a failed build leaves no camps but keeps the links (guarded loot stays locked); unreadable links set `unknownGuards`, and `RealmLayout.guardOf` then reports every container as guarded. The player attribute `ExpeditionExtractPoints` carries the extraction points; `ExpeditionNav` (pure) picks the shown one and its arrow; the client-only attribute `EldoriaNavWaypoint` hands the map waypoint to the HUD. `tools/studio/realm-layout-bake.luau` writes the layout into a place as markers. `RealmExit` (pure) handles the one client intent, `start` or `cancel`, of the RemoteEvent `RealmExitRequest`; the abort rules are in the run controller. `ExpeditionWorld` composes them with the run controller.

## Quality / Performance

A respawn, death or leave during a yield abandons the old attempt and frees the held character. Spawn attempts and chest placement are bounded. At most 2 camps spawn per 1 s step. All distances and counts are placeholders. Lune tests cover the pure modules with fakes and pin the wiring as source text. Nothing was executed in Studio.

## Open issues

The abort lock covers damage taken, not damage dealt. The way to a realm and back is [[BB-072-stash-transit-between-places]]. Extracted loot stays in server memory until the return; after a disconnect it goes through the recovery record of BB-072. Extraction points are on the 2D map of the Humans realm ([[BB-002-roblox-client-presentation]]). The layout was never computed on a real realm terrain.
