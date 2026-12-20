---
id: "QR-014"
type: "quality-requirement"
title: "Verify gameplay changes with reproducible tests"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-004-reuse-research-and-automated-verification-evidence]]"]
related: ["[[FR-118-evaluate-official-roblox-feature-packages-and-reusable-economy-components]]","[[FR-139-establish-reproducible-automated-roblox-verification]]","[[FR-140-evaluate-pinned-survivorcore-with-an-isolated-vertical-slice]]"]
tags: ["quality-requirement"]
dimensions: ["maintainable","reliable"]
priority: "must"
testable: true
---

# Verify gameplay changes with reproducible tests

**Scenario (Q42 quality scenario).**

- **Source / stimulus.** Contributor submits a gameplay or infrastructure change
- **Environment.** GitHub Actions and disposable Studio place / authorized test universe
- **Response.** Run all mandatory checks; execute real source tests, build isolated test place and record engine/multiplayer evidence separately
- **Measure.** Zero failed mandatory checks and zero skipped baseline cases; failures cause nonzero exit; no claim of engine or multiplayer success without executed evidence

**Applies to.** [[FR-118-evaluate-official-roblox-feature-packages-and-reusable-economy-components]], [[FR-139-establish-reproducible-automated-roblox-verification]], [[FR-140-evaluate-pinned-survivorcore-with-an-isolated-vertical-slice]].
