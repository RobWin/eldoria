---
id: "DR-015"
type: "decision-record"
title: "SurvivorCore adopted as Eldoria code"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-029-survivorcore-isolated-evaluation]]","[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-045-adopted-melee-and-mob-simulation]]"]
tags: ["decision-record","engineering"]
aliases: ["ADR-0017"]
kind: "architecture"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
---

# ADR 0017: SurvivorCore adopted as Eldoria code

**Status:** Accepted (owner decision, 2026-12-20). Supersedes [ADR 0016](0016-survivorcore-evaluation.md) where it says the code is kept as a pinned, vendored copy and unpatched (ADR 0016 already allowed patches). The upstream icon and audio asset IDs of unverified origin were also removed (see THIRD-PARTY-NOTICES.md).

## Context
ADR 0016 chose to copy SurvivorCore (pin `a0133473e3ce93fc805c9faf872cb750df1e11f5`, MIT) byte-identically into `vendor/SurvivorCore/` and to record every change in `PATCHES.md`. The owner clarified that the code is only a head start: it is Eldoria's own and may be optimised, refactored and rewritten in any direction.

## Decision
- The code lives in `src/shared/SurvivorCore` (mapped as `ReplicatedStorage.SurvivorCore`). The `vendor/` folder (README, CHANGELOG, VENDORED.md, PATCHES.md, upstream docs, Studio asset models and its own project file) is removed. It stays in git history.
- MIT attribution is kept: the full licence text and the copyright line are the header comment of `src/shared/SurvivorCore/init.luau` (the published place ships this file to clients), plus `LICENSES/SurvivorCore-MIT.txt` and `THIRD-PARTY-NOTICES.md`. A guard test and `scripts/validate-source-inventory.luau` check them.
- Upstream client modules and `ToolEquip` were never adopted; they stay excluded in `default.project.json`.

## Consequences
- No pin, hash, file-count or "unchanged" guards. Authority and safety guards stay as tests (`tests/shared/SurvivorCoreGuardCases.luau`): remote allowlists, boot scope, never `SurvivorCore.start()`, never lethal, read-only persistence, one writer per concern.
- Upstream updates are no longer merged mechanically; they are ported by hand when worth it.
- Source stays excluded from stylua/selene until the format pass (slice S3).
- The published Studio asset models from upstream (`SurvivalHud.model.json` with image IDs of unknown origin) were never mapped and are not shipped.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0017-survivorcore-adopted-as-eldoria-code.md)
