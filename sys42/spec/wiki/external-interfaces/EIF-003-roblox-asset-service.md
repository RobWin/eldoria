---
id: "EIF-003"
type: "external-interface"
title: "Roblox asset service"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[CTX-001-eldoria-technical-context]]"]
tags: ["external-interface","assets","current-dependency"]
partner: "Roblox asset CDN and avatar service"
tier: "supply"
short-title: 
flows: [{"data":"Asset references and avatar descriptions","direction":"inbound","format":"Roblox asset IDs / HumanoidDescription","label":"assets"}]
---

# Roblox asset service

**Purpose.** Current source references FireImp texture rbxassetid://243098098; approval/ownership and full Studio mesh/animation IDs not audited. AssetLibrary consumes existing Studio templates. Upload via Studio/MCP is an optional authorized authoring action, not an automated production integration.

**Flows.** See the typed data-flow records. Current source/configuration relationship.

**Belongs to.** [[CTX-001-eldoria-technical-context]]

> [!note] Open points
> Enumerate actual Studio asset IDs and rights.
