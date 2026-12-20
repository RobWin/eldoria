---
id: "DR-004"
type: "decision-record"
title: "Separate data driven content from runtime identity"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]"]
tags: ["decision-record","content"]
aliases: ["ADR-0006"]
kind: "architecture"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]"]
---

# ADR 0006: Separate data driven content from runtime identity

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Items, races and creatures already have catalogs but definitions, behavior and visual generation are mixed.

## Decision drivers

FR-005, FR-015, FR-020, FR-026, FR-038, FR-045; QR-008, QR-011, QR-023. See linked delivery issues [#8](https://github.com/RobWin/eldoria/issues/8), [#20](https://github.com/RobWin/eldoria/issues/20), [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32).

## Decision

Use stable typed definition IDs, unique runtime IDs only where identity matters, explicit versioned schemas, and validated references among items, recipes, loot tables, creature archetypes, abilities and asset keys. Definitions are immutable per loaded version; state holds references plus mutable fields. Keep server-only loot probabilities/authorization in server storage; replicate only required public data. Separate definition, owned item instance, runtime entity and visual Instance. Preserve old IDs and migrate explicitly; never rely on Instance.Name or array position as durable identity.

## Alternatives considered

Hard-coded class per item (duplication); use Roblox Instance as persisted domain object (lifecycle/serialization coupling); unconstrained dynamic tables (invalid content).

## Consequences and verification

Validate schema, uniqueness, bounds and reference integrity; reject invalid content safely before activation. Content-only change for an ordinary weapon must not require combat/inventory algorithm changes. Version compatibility and rollback tests required.

## Migration and delivery

Apply in small verified slices within [#8](https://github.com/RobWin/eldoria/issues/8), [#20](https://github.com/RobWin/eldoria/issues/20), [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0006-separate-data-driven-content-from-runtime-identity.md)
