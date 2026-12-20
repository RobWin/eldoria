---
id: "EIF-002"
type: "external-interface"
title: "Roblox DataStoreService"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[CTX-001-eldoria-technical-context]]"]
tags: ["external-interface","persistence","current-dependency"]
partner: "Roblox managed persistence"
tier: "core-operations"
short-title: 
flows: [{"data":"Player profile record","direction":"outbound","format":"DataStore API SetAsync","label":"save"},{"data":"Stored profile","direction":"inbound","format":"DataStore API GetAsync","label":"load"}]
---

# Roblox DataStoreService

**Purpose.** Current direct dependency from EldoriaPersistence; store name EldoriaPlayerData_v1. Studio API access required for real persistence tests. No external database, ProfileStore or Lyra currently declared.

**Flows.** See the typed data-flow records. Current source/configuration relationship.

**Belongs to.** [[CTX-001-eldoria-technical-context]]

> [!note] Open points
> Runtime or environment-specific verification remains where not evidenced.
