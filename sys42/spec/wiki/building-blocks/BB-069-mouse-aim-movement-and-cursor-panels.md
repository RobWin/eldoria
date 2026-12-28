---
id: "BB-069"
type: "building-block"
title: "Mouse-aim movement and cursor panels"
status: "draft"
created: "2026-12-21"
updated: "2026-12-28"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-046-combat-hit-feedback]]","[[BB-083-client-input-layer]]"]
tags: ["building-block","client","movement","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-017-playable-client-frame-rate]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-050-melee-animation-controller]]"]
location: "src/client/EldoriaMovement.client.luau; src/shared/Eldoria/MouseAim.luau; tests/shared/MouseAimCases.luau; src/client/EldoriaStrafe.client.luau; src/shared/Eldoria/StrafeYaw.luau; tests/shared/StrafeYawCases.luau"
state: "current"
superseded-by: 
---

# Mouse-aim movement and cursor panels

## Purpose / Responsibility

Client presentation only (no remote, no server authority). The mouse turns the camera with the cursor locked to the screen centre and the character faces the camera direction (`Humanoid.AutoRotate = false` plus a flat facing), so A and D strafe and W and S walk relative to the aim. The cursor is released while any visible GuiObject tagged `EldoriaCursorPanel` exists or LeftAlt is held; while the cursor is locked the mouse delta is scaled by 0.5 (`UserInputService.MouseDeltaSensitivity`, issue #200; restored to 1 on release; the player's own Roblox sensitivity setting is never written); gamepad and touch keep the default controls. Speed and sprint stay server-owned. The input device and the open panels come from [[BB-083-client-input-layer]]. The pure rules (cursor-lock decision from plain booleans, input mode, when an aimed action may start, flat facing from look X/Z with zero and non-finite input rejected) live in `MouseAim.luau` with tests; the script applies them to Roblox objects.

Strafe hips: `EldoriaStrafe.client.luau` turns the hips and legs of every player's character toward the travel (at most 55 degrees, and at most 75 from the chest once settled) and keeps the chest on the aim, as one layer on the shared CharacterJointWriter ([[BB-050-melee-animation-controller]]). In a backpedal it plays the walk and run tracks of the own character backward (the engine replicates the track speed) and mirrors the hips on back-diagonals of every character whose cycle plays backward. The pure rules are in `StrafeYaw.luau`.

## Reuse decision

Native Roblox `UserInputService.MouseBehavior` (LockCenter) and `Humanoid.AutoRotate` are used directly; the module wraps no native call. Only the decision logic is extracted so it can be tested without Studio. Roblox's own shift lock was not used because it offsets the camera and does not free the cursor for panels.

## Evidence and location

Strafe hips measured in Studio on the own character: forward diagonals good, pure sideways foot slip 0.6. UNVERIFIED in Studio: remote players, backpedal, mirrored back-diagonals, twist limit, and the mouse-aim movement. These have static checks and Lune tests only. Details: docs/MELEE-ANIMATION.md, Strafe hips. Location: src/client/EldoriaMovement.client.luau; src/shared/Eldoria/MouseAim.luau; tests/shared/MouseAimCases.luau; src/client/EldoriaStrafe.client.luau; src/shared/Eldoria/StrafeYaw.luau; tests/shared/StrafeYawCases.luau.

## Quality / Performance

Mouse aim: one render-step callback per frame, no allocation beyond a small flag list. It is unbound and the cursor released if the script is destroyed.

Strafe hips: no render-step callback. Per living character one layer step in the PreSimulation connection of the joint writer, and for the own character one PreAnimation connection. Animation tracks are listed only in a backpedal. Layers and connections end with the character or the script, and reversed tracks play forward again.

No network or persistence wait in any of them.
