---
id: "QR-016"
type: "quality-requirement"
title: "Responsive combat feedback"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]"]
tags: ["quality-requirement","combat"]
dimensions: ["efficient","usable"]
priority: "should"
testable: true
---

# Responsive combat feedback

**Scenario (Q42 quality scenario).**

- **Source.** Player
- **Stimulus.** Performs melee or ranged action
- **Environment.** Representative supported devices, controlled network with round-trip latency at most 100 ms
- **Response.** Provide immediate local feedback and reconcile authoritative result
- **Measure.** Proposed: local feedback p95 at most 100 ms and authoritative result p95 at most 300 ms in the defined test; measure before setting release commitments

**Applies to.** [[FR-030-resolve-melee-attacks-on-the-server]], [[FR-031-resolve-ranged-attacks-with-ammunition]], [[FR-032-communicate-hostile-attacks-and-combat-outcomes]]

**Delivery:** [#9](https://github.com/RobWin/eldoria/issues/9), [#31](https://github.com/RobWin/eldoria/issues/31), [#40](https://github.com/RobWin/eldoria/issues/40).

Thresholds described as proposed are not measured baselines or release guarantees.
