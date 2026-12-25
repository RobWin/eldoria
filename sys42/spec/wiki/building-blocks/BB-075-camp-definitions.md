---
id: BB-075
type: building-block
title: Camp definitions
status: draft
created: 2026-12-23
updated: 2026-12-23
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","camp","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-036-store-and-retrieve-property-at-a-personal-settlement]]", "[[FR-037-place-and-upgrade-owned-settlement-structures]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]"]
uses: []
location: "src/server/CampDefs.luau; tests/shared/CampDefsCases.luau"
state: current
superseded-by:
---

# Camp definitions

## Purpose / Responsibility

Camp content as validated data: stash tiers, camp upgrades (camp level, workbench) with cosmetic furniture, and land plots, with requirements; stash tiers, upgrades and plots carry earnable costs (furniture comes from upgrades). Pure, unwired, Lune tests only: nothing reads it at runtime, nothing is saved, there is no flags table; the boot-time call comes with #132. Issue #130, plan in docs/CAMP-STASH-LAND-PLAN.md. All numbers are provisional until #20.

## Interfaces

`CampDefs.content()` returns the shipped envelope; `CampDefs.build(DR, getItem, content?)` returns a frozen set or nil with problems (stable codes). The injected DefinitionRegistry core checks ids, integers, ranges and unknown fields; CampDefs adds the cross-rules (contiguous growing tiers, material exists and is a Material, no material twice, cosmetic-only furniture, existing requirement and grant ids, no requirement cycle, paid options never tradable and only with an earnable cost). Shipped content has no paid option.

## Quality / Performance

Tests run the shipped set against the real ItemData and negative fixtures for the rules. Boot-time cost is linear in the content.

## Open issues

Not wired and not run in Studio. Gold is a future balance (#10); there is no Gold item. Prices, tier sizes and plot budgets await #20.
