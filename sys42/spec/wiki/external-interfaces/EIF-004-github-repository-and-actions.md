---
id: "EIF-004"
type: "external-interface"
title: "GitHub repository and Actions"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[CTX-001-eldoria-technical-context]]"]
tags: ["external-interface","engineering","current-dependency"]
partner: "GitHub hosted source and CI"
tier: "support"
short-title: 
flows: [{"data":"Source, reviewed changes and CI inputs","direction":"outbound","format":"Git / Actions","label":"source"},{"data":"Build results and artifacts","direction":"inbound","format":"GitHub Actions","label":"verification"}]
---

# GitHub repository and Actions

**Purpose.** Current development dependency: public RobWin/eldoria repository, code/asset tests, isolated demo and Systems42 workflow; no gameplay runtime network dependency on GitHub.

**Flows.** See the typed data-flow records. Current source/configuration relationship.

**Belongs to.** [[CTX-001-eldoria-technical-context]]

> [!note] Open points
> Runtime or environment-specific verification remains where not evidenced.
