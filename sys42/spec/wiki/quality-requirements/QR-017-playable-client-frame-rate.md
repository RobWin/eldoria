---
id: "QR-017"
type: "quality-requirement"
title: "Playable client frame rate"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-029-discover-optional-landmarks-and-rewards]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[FR-049-manage-inventory-without-drag-only-controls]]"]
tags: ["quality-requirement","performance"]
dimensions: ["efficient","usable"]
priority: "should"
testable: true
---

# Playable client frame rate

**Scenario (Q42 quality scenario).**

- **Source.** Player
- **Stimulus.** Explores and fights in representative Greenvale encounter
- **Environment.** Named low-end supported mobile test device, 10-minute reproducible scenario; device specification to be selected before test
- **Response.** Maintain responsive rendering without sustained stalls
- **Measure.** Proposed: at least 30 FPS for 95% of sampled one-second intervals; record memory and device model

**Applies to.** [[FR-029-discover-optional-landmarks-and-rewards]], [[FR-032-communicate-hostile-attacks-and-combat-outcomes]], [[FR-045-render-equipped-items-on-all-four-races]], [[FR-049-manage-inventory-without-drag-only-controls]]

**Delivery:** [#7](https://github.com/RobWin/eldoria/issues/7), [#32](https://github.com/RobWin/eldoria/issues/32), [#39](https://github.com/RobWin/eldoria/issues/39).

Thresholds described as proposed are not measured baselines or release guarantees.
