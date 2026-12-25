---
id: BB-075
type: building-block
title: Camp definitions
status: draft
created: 2026-12-23
updated: 2026-12-25
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","camp","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-036-store-and-retrieve-property-at-a-personal-settlement]]", "[[FR-037-place-and-upgrade-owned-settlement-structures]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]"]
uses: []
location: "src/server/CampDefs.luau; src/server/EldoriaCampDefs.server.luau; tests/shared/CampDefsCases.luau"
state: current
superseded-by:
---

# Camp definitions

## Purpose / Responsibility

Camp content as validated data: stash tiers, camp upgrades (camp level, workbench) with cosmetic furniture, and land plots, with requirements; stash tiers, upgrades and plots carry earnable costs (furniture comes from upgrades). CampDefs itself is pure. The server script EldoriaCampDefs.server.luau validates the shipped content once at start-up (warn on problems, one info line on success); the result is not stored or handed on, so nothing consumes the definitions yet. Nothing is saved, there is no flags table. Lune tests cover the rules; the start-up info line was seen in one Studio play run of the code-only build (2026-12-25). Issue #130, plan in docs/CAMP-STASH-LAND-PLAN.md. All numbers are provisional until #20.

## Interfaces

`CampDefs.content()` returns the shipped envelope; `CampDefs.build(DR, getItem, content?)` returns a frozen set or nil with problems (stable codes). The injected DefinitionRegistry core checks ids, integers, ranges and unknown fields; CampDefs adds the cross-rules (contiguous growing tiers, material exists and is a Material, no material twice, cosmetic-only furniture, existing requirement and grant ids, no requirement cycle, paid options never tradable and only with an earnable cost). Shipped content has no paid option.

## Quality / Performance

Tests run the shipped set against the real ItemData and negative fixtures for the rules. Boot-time cost is linear in the content.

## Open issues

Validated at start-up but consumed by nothing. `costGold` is an amount of the gold item BanditCoin; a separate balance is still open (#10). The workbench rows equal the prices the settlement session charges (pinned by a test). The stash tier and land costs are not the prices of the hideout stages, which are cheaper test values in `Hideout.COSTS`. Prices, tier sizes and plot budgets await #20.
