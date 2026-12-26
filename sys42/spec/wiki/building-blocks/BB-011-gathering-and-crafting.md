---
id: "BB-011"
type: "building-block"
title: "Gathering and crafting"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","crafting","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-007-earn-gold-and-craft-equipment]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
decisions: []
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-018-item-and-recipe-model]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/server/ResourceNodeService.luau; src/server/EldoriaServer.server.luau: resourceNodes wiring, CraftRequest, UseItemRequest"
state: "current"
superseded-by: 
---

# Gathering and crafting

## Purpose / Responsibility

Crafting and Harvesting are adopted systems invoked by the server port. Recipes originate in Eldoria ItemData; CraftRequest and world prompts remain Eldoria entry points. No upstream CraftRecipe or HarvestSwing handler remains active after boot. Atomic capacity checks and command guards remain open.

A recipe may name a `workbenchLevel` (2 or 3). `Port.craft` then asks for the crafter's settlement workbench level, which the settlement session injects (`Port.setWorkbenchLevel`), and refuses before anything is consumed when the level is too low or unknown. A realm has no settlement, so these recipes work in the hub and the sandbox only. The player attribute `EldoriaWorkbenchLevel` only drives the display in the crafting panel. Gated today: LeatherCap, LeatherJerkin and IronHelm (2), CopperRing and WardAmulet (3); costs are test values. Lune tests only.

`ResourceNodeService` handles the world prompts of ResourceNode models with injected effects. Before a harvest it requires a session inventory, a living character within the prompt range plus 4 studs of the prompt's parent (read at trigger time), and a node that is not depleted; each refusal gives the player a throttled notice. On depletion it records the transparency and collision of each part and the respawn restores exactly those values (issues #156 and #157; Lune tests only, not run in Studio). The service finds prompts nested under a part, which activates harvesting on all 252 authored nodes for the first time; a Studio check at the maximum prompt range is open.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/ResourceNodeService.luau; src/server/EldoriaServer.server.luau: resourceNodes wiring, CraftRequest, UseItemRequest.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Current audit: [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
