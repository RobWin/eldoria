---
id: "CTX-001"
type: "context"
title: "Eldoria technical context"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[EIF-001-roblox-game-engine-and-player-platform]]","[[EIF-002-roblox-datastoreservice]]","[[EIF-003-roblox-asset-service]]","[[EIF-004-github-repository-and-actions]]","[[EIF-005-development-package-and-tool-sources]]","[[EIF-006-github-pages-and-systems42-upstream]]","[[STK-001-adventurers]]","[[STK-002-crafters-and-traders]]","[[STK-003-developers-and-operators]]"]
tags: ["context","architecture"]
kind: "technical"
diagram: "generated"
---

# Eldoria technical context

Current game runs on Roblox clients and hosted servers. Source and engineering infrastructure are managed in GitHub; world content is partly Studio-owned. Native Roblox services and engineering tools are dependencies, not separate gameplay modules. The context shows current external relationships; [[EIF-007-roblox-commerce-and-live-operations-apis]] describes planned integrations separately.

## Scope

Game runtime, shared catalogs, world, asset intake, authoring, tests and published requirements. No external payment backend, database, or custom hosting is currently evidenced.

## Boundary

Roblox Studio place and asset service may contain assets absent from Git. A complete live Studio instance/asset audit is still needed.
