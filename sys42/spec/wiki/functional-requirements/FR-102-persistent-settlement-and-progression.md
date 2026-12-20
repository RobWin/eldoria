---
id: "FR-102"
type: "functional-requirement"
title: "Persistent Settlement and Progression"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-004-build-a-persistent-settlement]]","[[FR-014-resume-saved-progression]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 2
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Persistent Settlement and Progression

## Player value
Players need a safe home where expedition rewards become lasting capability.

## Requirements
- Store secured loot, craft equipment, access quests and improve the settlement.
- Keep ownership and spending server-authoritative and persist player-specific state.
- Support desktop and mobile controls.

## Dependencies
- Extraction and secured-loot rules.
- Existing EldoriaPlayerData_v1 migration and session-safe persistence.

## Acceptance criteria
- Extracted materials can be stored and spent on a meaningful first upgrade.
- Duplicate requests cannot duplicate or double-spend items.
- Existing saves migrate without loss, and players can reconnect with settlement state intact.

## Tests
- Isolated migration, retry, duplicate request and recovery tests.
- Studio two-player, reconnect, full storage and insufficient-material scenarios.

## Definition of Done
Migration and rollback are documented. UI works on desktop and touch. Acceptance criteria pass in a development place.

## Delivery trace

- [GitHub issue #2](https://github.com/RobWin/eldoria/issues/2)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/2#issuecomment-7876050066)
- Product requirements: [[FR-004-build-a-persistent-settlement]], [[FR-014-resume-saved-progression]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-006-support-accessible-multiplayer-performance]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-001](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-001)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
