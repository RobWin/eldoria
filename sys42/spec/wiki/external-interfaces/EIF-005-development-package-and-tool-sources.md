---
id: "EIF-005"
type: "external-interface"
title: "Development package and tool sources"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[CTX-001-eldoria-technical-context]]"]
tags: ["external-interface","engineering","current-dependency"]
partner: "Rokit tool repositories and pesde registries"
tier: "supply"
short-title: 
flows: [{"data":"Pinned development tool distributions and package metadata","direction":"inbound","format":"GitHub release / registry","label":"tools"}]
---

# Development package and tool sources

**Purpose.** Current tools resolved by Rokit; pesde and Wally indices configured, but no gameplay dependency declared. Third-party release availability and reviewed version pins are build-time concerns.

**Flows.** See the typed data-flow records. Current source/configuration relationship.

**Belongs to.** [[CTX-001-eldoria-technical-context]]

> [!note] Open points
> Runtime or environment-specific verification remains where not evidenced.
