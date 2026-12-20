# ADR 0005: Validate commands at the authoritative server boundary

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Clients and network-owned physics can be manipulated; a typed remote alone is not trust.

## Decision drivers

FR-030, FR-031, FR-038, FR-041, FR-044, FR-048, FR-050; QR-005, QR-010, QR-021. See linked delivery issues [#9](https://github.com/RobWin/eldoria/issues/9), [#12](https://github.com/RobWin/eldoria/issues/12), [#28](https://github.com/RobWin/eldoria/issues/28), [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#34](https://github.com/RobWin/eldoria/issues/34).

## Decision

Remote handlers accept intent, not damage, balances, ownership or final position. Validate types, bounded lengths/counts, finite numbers, identity, authorization, authoritative spatial/temporal conditions and rate limits. Derive damage, loot and prices on server. For critical mutations use scoped operation IDs, expected revisions when appropriate, bounded deduplication and a plan-then-commit non-yielding local mutation or explicit durable transaction. Publish outcomes only after acceptance. Never trust a client-supplied player ID or physics contact alone.

## Alternatives considered

Trust client values (exploitable); duplicate validations in unrelated handlers (inconsistent); send all operations through a universal bus (unnecessary).

## Consequences and verification

Use typed command contracts, rejection codes and targeted telemetry without player secrets. Test forged/stale/repeated requests and conflicting mutations. Server-side semantic validation remains required even if Roblox engine authority is enabled.

## Migration and delivery

Apply in small verified slices within [#9](https://github.com/RobWin/eldoria/issues/9), [#12](https://github.com/RobWin/eldoria/issues/12), [#28](https://github.com/RobWin/eldoria/issues/28), [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#34](https://github.com/RobWin/eldoria/issues/34). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.
