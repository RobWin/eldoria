---
id: "QR-010"
type: "quality-requirement"
title: "Preserve inventory invariants and atomic swaps"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-124-spatial-inventory-containers-and-persistent-storage]]","[[FR-127-extend-item-definitions-and-migrate-existing-inventories]]","[[FR-128-implement-deterministic-grid-placement-rotation-and-stack-operations]]","[[FR-129-implement-backpack-capacity-and-safe-container-replacement]]","[[FR-130-unify-loot-stash-and-inventory-transfers-with-durable-ownership]]","[[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]]","[[FR-135-prepare-expedition-loadouts-and-preserve-secured-loot-semantics]]","[[FR-136-build-responsive-grid-inventory-and-loot-stash-interaction-ui]]"]
tags: ["quality-requirement"]
dimensions: ["reliable","secure"]
priority: "must"
testable: true
---

# Preserve inventory invariants and atomic swaps

**Scenario (Q42 quality scenario).**

- **Source.** Player or retrying command
- **Stimulus.** Move, rotate, split, claim or replace equipment/container
- **Environment.** Full and fragmented grids, concurrent/stale commands and migration fixtures
- **Response.** Validate before commit; reject without mutation; retain ownership and quantities
- **Measure.** Zero overlap, out-of-bounds, duplicate identity, unintended loss or partial swap across deterministic and seeded tests

**Applies to.** [[FR-124-spatial-inventory-containers-and-persistent-storage]], [[FR-127-extend-item-definitions-and-migrate-existing-inventories]], [[FR-128-implement-deterministic-grid-placement-rotation-and-stack-operations]], [[FR-129-implement-backpack-capacity-and-safe-container-replacement]], [[FR-130-unify-loot-stash-and-inventory-transfers-with-durable-ownership]], [[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]], [[FR-135-prepare-expedition-loadouts-and-preserve-secured-loot-semantics]], [[FR-136-build-responsive-grid-inventory-and-loot-stash-interaction-ui]]
