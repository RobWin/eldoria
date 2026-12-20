# ADR 0012: Treat assets as replaceable prefabs with reviewed provenance

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Existing procedural models and Studio-owned assets must coexist with authored Blender meshes.

## Decision drivers

FR-020, FR-027, FR-045; QR-007, QR-011, QR-023. See linked delivery issues [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32), [#37](https://github.com/RobWin/eldoria/issues/37).

## Decision

Separate asset keys, typed gameplay definitions, runtime identity and visual prefabs. Keep approved Mesh/Tool/Accessory/rig templates in the reviewed asset library; validate attachment and collision contracts, clone per entity, reconcile on respawn/unequip. Preserve original Studio snapshot and editable sources, license, creator, stable IDs, import review and screenshots. Fallback models are explicitly prototypes. Use Roblox packages where appropriate only after reviewing ownership/sync boundary.

## Alternatives considered

Hardwire mesh geometry to gameplay logic (coupling); treat unreviewed uploads as production (rights and quality risk); rewrite Studio world with Rojo (loss).

## Consequences and verification

Verify four-race fit, teardown, two-client visuals and asset metadata. A visual replacement must not change gameplay definition or owned instance ID. Use current asset workflow and explicit authorization for upload.

## Migration and delivery

Apply in small verified slices within [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32), [#37](https://github.com/RobWin/eldoria/issues/37). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.
