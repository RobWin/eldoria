---
id: "BB-069"
type: "building-block"
title: "Mouse-aim movement and cursor panels"
status: "draft"
created: "2026-12-21"
updated: "2026-12-24"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-046-combat-hit-feedback]]"]
tags: ["building-block","client","movement","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-017-playable-client-frame-rate]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: []
location: "src/client/EldoriaMovement.client.luau; src/shared/Eldoria/MouseAim.luau; tests/shared/MouseAimCases.luau; src/client/EldoriaStrafe.client.luau; src/shared/Eldoria/StrafeYaw.luau; tests/shared/StrafeYawCases.luau"
state: "current"
superseded-by: 
---

# Mouse-aim movement and cursor panels

## Purpose / Responsibility

Client presentation only (no remote, no server authority). The mouse turns the camera with the cursor locked to the screen centre and the character faces the camera direction (`Humanoid.AutoRotate = false` plus a flat facing), so A and D strafe and W and S walk relative to the aim. The cursor is released while any visible GuiObject tagged `EldoriaCursorPanel` exists or LeftAlt is held; while the cursor is locked the mouse delta is scaled by 0.5 (`UserInputService.MouseDeltaSensitivity`, issue #200; restored to 1 on release; the player's own Roblox sensitivity setting is never written); gamepad and touch keep the default controls. Speed and sprint stay server-owned. The pure rules (cursor-lock decision from plain booleans, flat facing from look X/Z with zero and non-finite input rejected) live in `MouseAim.luau` with tests; the script applies them to Roblox objects.

Strafe hips: `EldoriaStrafe.client.luau` turns the hips and legs of every player's character toward the travel (at most 55 degrees, backward 0) and keeps the chest on the aim, as one layer on the shared CharacterJointWriter (BB-050). The pure rules are in `StrafeYaw.luau`.

## Reuse decision

Native Roblox `UserInputService.MouseBehavior` (LockCenter) and `Humanoid.AutoRotate` are used directly; the module wraps no native call. Only the decision logic is extracted so it can be tested without Studio. Roblox's own shift lock was not used because it offsets the camera and does not free the cursor for panels.

## Evidence and location

Runtime UNVERIFIED in Studio. Static checks and pure-rule tests only. Location: src/client/EldoriaMovement.client.luau; src/shared/Eldoria/MouseAim.luau; tests/shared/MouseAimCases.luau; src/client/EldoriaStrafe.client.luau; src/shared/Eldoria/StrafeYaw.luau; tests/shared/StrafeYawCases.luau.

## Quality / Performance

One render-step callback per frame, no allocation beyond a small flag list; no network or persistence wait. The callback is unbound and the cursor released if the script is destroyed.
