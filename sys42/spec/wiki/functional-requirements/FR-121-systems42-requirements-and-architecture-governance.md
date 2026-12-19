---
id: "FR-121"
type: "functional-requirement"
title: "Systems42 Requirements and Architecture Governance"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[QR-007-reproduce-managed-source-and-builds]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Should"
lane: "platform"
order: 21
goal: []
delivery: 
delivery-checked: 
---

# Systems42 Requirements and Architecture Governance

## Motivation
Keep Eldoria's product requirements, quality scenarios, architecture and GitHub delivery traceable as gameplay and economy evolve. Learn from [Robotelos-Arc](https://github.com/robotelos/robotelos-arc), especially its [README](https://github.com/robotelos/robotelos-arc/blob/main/README.md), [method attribution](https://github.com/robotelos/robotelos-arc/blob/main/ABOUT-SYSTEMS42.md) and [authority conventions](https://github.com/robotelos/robotelos-arc/blob/main/custom/conventions.md).

## Proposed scope (review before adoption)
- Evaluate the official [Systems42](https://systems42.org/) starter/method and pinned dashboard version; do not copy Robotelos-specific requirements, architecture or workflows blindly.
- Prefer an in-repository Systems42 workspace under a dedicated documentation path (e.g. docs/systems42/) while Eldoria is small; preserve the existing partially managed Rojo source/world boundary. Compare a separate private eldoria-arc repository as an alternative.
- Establish one authority per artifact: accepted requirements and architecture, ADRs, source code and delivery status. Initially keep docs/VISION.md, docs/PRD.md and existing ADRs authoritative and the wiki a traceable projection; propose an explicit migration if typed wiki becomes authoritative. Avoid manually maintained duplicate prose.
- Capture source provenance, stable typed IDs, vision/objectives, stakeholders, context, constraints, functional requirement hierarchy, measurable quality scenarios, solution strategies, building blocks, runtime scenarios, deployment and crosscutting concepts as needed.
- Link functional requirements and acceptance criteria to GitHub issues #1–#20 and future delivery. GitHub issue comments remain the home of temporary implementation plans and checklists.
- Respect Systems42 method CC BY-SA 4.0 attribution and license boundaries; keep Eldoria's private game/IP and data private. No automatic public dashboard deployment.
- Keep the method lightweight: avoid architecture paperwork for routine asset tweaks or simple gameplay adjustments. Use drafts and reviewed acceptance.
## Acceptance criteria
- [ ] ADR compares in-repo vs separate private wiki, identifies the source of truth and resolves license/update implications.
- [ ] Pilot wiki created with upstream-supported tooling and pinned version; dashboard runs locally and schema/link validation is reproducible.
- [ ] Pilot includes vision, player/developer stakeholders, scope, one complete item lifecycle/trading requirement chain, quality scenarios for item conservation and recovery, native Roblox solution strategy and corresponding GitHub links.
- [ ] Demonstrate source-to-requirement-to-issue-to-test traceability; detect missing references and drift without automatically rewriting approved requirements.
- [ ] AGENTS.md documents the workflow, review gates, provenance, and ownership boundaries.
- [ ] CI validates documentation without disrupting Roblox build or exposing private content.
## Testing / DoD
Run upstream wiki checks and existing CI; review the pilot for actual usefulness before scaling. Record unavailable tools or checks. No change to production gameplay required.
## Priority
P1; pilot can run in parallel with #4–#7.

## Delivery trace

- [GitHub issue #21](https://github.com/RobWin/eldoria/issues/21)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/21#issuecomment-7876068056)
- Product requirements: Governance enabler
- Quality goals: [[QR-007-reproduce-managed-source-and-builds]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-006](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-006)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
