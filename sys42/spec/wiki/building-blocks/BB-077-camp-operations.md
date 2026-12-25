---
id: BB-077
type: building-block
title: Camp operations
status: draft
created: 2026-12-23
updated: 2026-12-25
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-076-camp-record-and-settlement-migration]]"]
tags: ["building-block","camp","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-036-store-and-retrieve-property-at-a-personal-settlement]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]"]
uses: []
location: "src/server/CampOps.luau; tests/shared/CampOpsCases.luau"
state: current
superseded-by:
---

# Camp operations

## Purpose / Responsibility

Deposit and withdraw on the camp record, applied once or rejected with no change. Pure, unwired, Lune only: nothing calls it at runtime and nothing is saved. Part of issue #132, plan in docs/CAMP-STASH-LAND-PLAN.md. Once wired it replaces the SettlementSession stash path and never runs beside it.

## Interfaces

The module has no requires; CampRecord, Settlement, CooldownGate, the item lookup, the clock, the config and the inventory ports are injected. `open(deps, ownerId, camp)` checks and copies the camp and returns a session. Hideout is an optional dependency, used only for this check. A camp with a hideout stage other than `none` is refused with `hideout-stage-unsupported`, because deposits here know no grid. `session.submit(actorId, intent)` never throws and answers a result with a stable code; `session.camp()` returns a copy. The checks run in this order: enabled (default off), owner, re-entrancy, rate limit, bounded intent, locked session, inventory readable, the Settlement rules on a schema-1 view, camp invariant. Only instances, overflow, ledger and revision change in the camp. A deposit needs an explicit yes from the deposit rule; items with their own state stay denied until #28 and #30.

## Quality / Performance

The inventory port call is the only fallible step and is judged by the counts before and after it. A partial or unreadable outcome is `unverified`: a deposit is not credited, a withdraw stays debited, and the session is locked, so a loss is possible but not a duplicate. A repeated request returns the first result for the last 32 successes; an older one is `stale-revision` with no effect. Tests cover both ports with faults, forged intents, the rate window, a comparison with direct Settlement calls and a seeded conservation fuzz.

## Open issues

Not wired and not run in Studio. Grid mode for a camp with a hideout stage, move, unlock, upgrade, furniture and plot operations, remotes and telemetry are missing (#132). There is no durability and no guarantee across a server crash (#12). In the profile envelope the stash items live in the item ledger ([[BB-080-item-ledger]]) and the camp stash is empty, so this path must move onto the ledger (slice 4 of [[DR-021-keep-every-owned-item-in-one-ledger]]) before it works on a profile. Before wiring: an unverified outcome must be recorded as such (today a reopened session reports an unverified withdraw as withdrawn and repeats the removal of an unverified deposit); the caller must keep one session per camp, and the counts port must see every delivery of grant.
