---
id: "DR-002"
type: "decision-record"
title: "Use a modular game monolith with explicit lifecycle"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[QR-022-release-gameplay-resources-deterministically]]"]
tags: ["decision-record","architecture"]
aliases: ["ADR-0004"]
kind: "architecture"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[QR-022-release-gameplay-resources-deterministically]]"]
---

# ADR 0004: Use a modular game monolith with explicit lifecycle

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Legacy gameplay is coupled in EldoriaServer; Roblox already supplies hosted game servers and scheduling.

## Decision drivers

FR-025; QR-007, QR-013, QR-014, QR-022. See linked delivery issues [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Use a small server bootstrap and client bootstrap for new modules, explicit dependencies and Init/Start/Destroy or equivalent lifecycle. Organize by gameplay capability, not a hierarchy of generic technical services. Server owns mutations; pure rules accept dependencies as parameters. Maintain one composition root per runtime; Studio-owned instances stay unmapped until reviewed. Extract one vertical slice at a time behind existing entry points; preserve behavior and saves. No new independent gameplay authority.

## Alternatives considered

Retain a growing monolithic script (fast now, expensive coupling); microservices or framework-wide service locator (unneeded distribution/hidden dependencies).

## Consequences and verification

Require deterministic startup, reverse dependency cleanup, no require cycles or implicit background work at import. Reuse an existing lifecycle library only if evaluated. Test repeated initialization/teardown and check new module dependencies; legacy cleanup is incremental.

## Migration and delivery

Apply in small verified slices within [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0004-use-a-modular-game-monolith-with-explicit-lifecycle.md)
