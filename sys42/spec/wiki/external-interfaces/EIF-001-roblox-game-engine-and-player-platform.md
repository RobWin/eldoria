---
id: "EIF-001"
type: "external-interface"
title: "Roblox game engine and player platform"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[CTX-001-eldoria-technical-context]]"]
tags: ["external-interface","runtime","current-dependency"]
partner: "Roblox client/server runtime"
tier: "core-operations"
short-title: 
flows: [{"data":"Player input and session lifecycle","direction":"inbound","format":"Roblox engine APIs","label":"sessions"},{"data":"Replicated gameplay state and presentation","direction":"outbound","format":"Roblox replication","label":"state"}]
---

# Roblox game engine and player platform

**Purpose.** Current runtime dependency: Players, ReplicatedStorage, ServerStorage, CollectionService, Lighting, TweenService, RunService, UserInputService, Workspace/Terrain and Roblox object APIs. Engine version is platform-managed, not pinned in Git.

**Flows.** See the typed data-flow records. Current source/configuration relationship.

**Belongs to.** [[CTX-001-eldoria-technical-context]]

> [!note] Open points
> Runtime or environment-specific verification remains where not evidenced.
