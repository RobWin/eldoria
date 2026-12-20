# Melee animation (BB-045)

Client presentation for sword and axe swings, PC first (mouse click via `Tool.Activated`; no touch, gamepad
or Input Action System yet). SurvivorCore Combat stays the single damage authority and no remote is added.
Status: code exists, no real animation exists, nothing was run in Studio.

## Pieces

- `src/shared/Eldoria/MeleeCombo.luau`: pure combo state machine (tested in `tests/shared/MeleeComboCases.luau`).
- `src/shared/Eldoria/MeleeAnimations.luau`: per `weaponType` and combo step `{animationId, hitDelay, duration}`.
- `src/client/MeleeAnimator.luau`: plays the track, schedules the send, optional blade trail.
- `src/client/EldoriaCombat.client.luau`: the one `Tool.Activated` listener; unchanged behaviour when no id is set.
- `ItemData.weaponType` (`sword` or `axe`) selects the config; pickaxe, staff and others have none and keep `toolslash`.

## Authority: hitDelay, not the marker

`hitDelay` in `MeleeAnimations` is the single authority for WHEN `CombatSwing` is sent (swing start plus
`hitDelay`). The `Hit` KeyframeMarker is only a presentation signal (weapon trail on) and `End` switches the
trail off. Marker timing never triggers a send. Keep `hitDelay` at or below about 0.15 s and place the `Hit`
marker at the same time in the animation so look and send agree.

## Cooldown rules

The server drops a swing silently when it arrives less than 0.6 s after the previous accepted one (no
`CombatResult`). `MeleeCombo` therefore gates on SEND time: a swing is sendable only when
`sendAt >= lastSendAt + 0.6 + 0.05`. A step with a shorter `hitDelay` than the previous one cannot undercut
this. A click up to 0.15 s early is buffered and fires when ready; further early clicks are ignored; unequip,
death or character removal cancels the buffer and a pending send. The combo advances only on accepted swings
and restarts after `resetAfter` (1.2 s) idle. A track longer than `min(duration, 0.6)` is sped up so it never
outlasts the cooldown (`MeleeCombo.playbackSpeed`; track length is used only once loaded, else `duration`).

## Authoring

- R15 rig, priority `Action`, not looped. Names: `SwordCombo1..3`, `AxeCombo1..2`.
- Markers: `Hit` at the strike frame, `End` at the end of the follow-through.
- Length at most about 0.5 s at speed 1 (server cooldown is 0.6 s).
- Register ids by editing `animationId` of the step in `MeleeAnimations.weapons` (read per swing).
  An empty id means default `toolslash`, `hitDelay` 0 and immediate send. A non-empty id keeps its `hitDelay`. If `LoadAnimation` throws, that swing falls back to the default slash but still uses the configured `hitDelay`. `LoadAnimation` does not throw for a bad or unauthorized id: the track then plays nothing, no slash is shown and the send is still delayed by `hitDelay` (not detected, known limitation).
- Every `CombatSwing` the client sends (also non-animated tools such as the pickaxe) is recorded in the shared gate, because the server cooldown is per player across all tools.
- Placeholders for a Studio session: `tools/studio/melee-animation-harness.luau` (not shipped, not mapped).
- Uploads only to the disposable test place and only with explicit user approval; record id, creator,
  license and test evidence in [model inventory](MODEL-INVENTORY.md).

## Unverified

Marker firing and track behaviour, `RegisterKeyframeSequence` ids from the harness
(`AnimationClipProvider:RegisterAnimationClip` may supersede it), Trail attachment placement, feel of the
send delay, and the two-client view. No real animations exist.
