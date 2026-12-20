# ADR 0004: Use a modular game monolith with explicit lifecycle

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Legacy gameplay is coupled in EldoriaServer; Roblox already supplies hosted game servers and scheduling.

## Decision drivers

FR-025; QR-007, QR-013, QR-014, QR-022. See linked delivery issues [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Use a small server bootstrap and client bootstrap for new modules, explicit dependencies and Init/Start/Destroy or equivalent lifecycle. Organize by gameplay capability, not a hierarchy of generic technical services. Server owns mutations; pure rules accept dependencies as parameters. Maintain one composition root per runtime; Studio-owned instances stay unmapped until reviewed. Extract one vertical slice at a time behind existing entry points; preserve behavior and saves. No new independent gameplay authority.

## Alternatives considered

Retain a growing monolithic script (fast now, expensive coupling); microservices or framework-wide service locator (unneeded distribution/hidden dependencies).

## Consequences and verification

Require deterministic startup, reverse dependency cleanup, no require cycles or implicit background work at import. Reuse an existing lifecycle library only if evaluated. Test repeated initialization/teardown and check new module dependencies; legacy cleanup is incremental.

## Migration and delivery

Apply in small verified slices within [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.
