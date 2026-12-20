---
id: "QR-013"
type: "quality-requirement"
title: "Adopt dependencies with reproducible evidence"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-004-reuse-research-and-automated-verification-evidence]]"]
related: ["[[FR-118-evaluate-official-roblox-feature-packages-and-reusable-economy-components]]","[[FR-139-establish-reproducible-automated-roblox-verification]]","[[FR-140-evaluate-pinned-survivorcore-with-an-isolated-vertical-slice]]"]
tags: ["quality-requirement"]
dimensions: ["maintainable","secure"]
priority: "must"
testable: true
---

# Adopt dependencies with reproducible evidence

**Scenario (Q42 quality scenario).**

- **Source / stimulus.** Contributor proposes an upstream library or version change
- **Environment.** Clean checkout and isolated candidate PoC
- **Response.** Review source, license, maintenance, dependencies and API/test coverage; pin approved versions and lockfiles; test integration and fallback
- **Measure.** 100% of adopted runtime dependencies have a reviewed decision, immutable version/lock and passing applicable integration tests; no competing authority

**Applies to.** [[FR-118-evaluate-official-roblox-feature-packages-and-reusable-economy-components]], [[FR-139-establish-reproducible-automated-roblox-verification]], [[FR-140-evaluate-pinned-survivorcore-with-an-isolated-vertical-slice]].
