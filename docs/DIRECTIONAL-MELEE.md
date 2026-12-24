# Directional melee (prototype)

Studio-only trial of a four-direction sword attack (`left`, `right`, `overhead`, `thrust`) for one-handed swords. Off by
default; it cannot be turned on in a live server. Status: rules, server attack, server guard, client input, marker and
animation exist and pass Lune tests with fakes. Nothing here has run in Studio.

## Turn it on

In Studio, before Play, set the attribute on `ServerStorage` (command bar or Properties):

```lua
game:GetService("ServerStorage"):SetAttribute("EldoriaDirectionalMelee", true)
```

Only the boolean `true` counts. The server reads it once, in `Port.startCombat`. Remove the attribute to go back; without
it there is no `MeleeIntent` remote and combat is unchanged.

## Server attack

1. The client sends `MeleeIntent(direction)`, nothing else.
2. The server checks the direction, that the player lives, holds a one-handed sword (`ItemData`: `weaponType == "sword"`,
   not `twoHanded`) that is a worn piece (slot and stack id of the Tool), has no swing pending and no swing time left. The
   attack gate comes last, because an allowing gate ends a healing use.
3. The swing time (the weapon's cooldown, at least 0.95 s) starts at once and is shared with the other melee weapons and
   thrown spears.
4. During the wind-up (0.6 s) the character attribute `EldoriaDirSwing` holds `sequence|direction|start|windup`
   (`DirectionalMeleeRules.unpack`, server time). `EldoriaSwingSeq` is not raised.
5. At the end everything is checked again, then the nearest target in range inside the 120 degree front cone is hit. Damage
   and weapon wear are resolved only here, also for a miss.

A dodge, the start of a healing use, pressing the block button (with or without a shield), a guard that goes up, death,
unequipping and leaving cancel the swing. The swing time stays spent.

`IncomingDamage` passes the direction to its hook as the fifth argument.

## Server guard

`BlockIntent(held, direction)`. The client may repeat `true` while the button is held, to change the direction. A missing
or unknown direction keeps the last one (`left` at first). `false` always lowers the guard.

- **Worn shield:** the shield block as without the prototype. It stops every direction from the front; the direction is
  ignored. A broken shield does not block, and the sword does not guard in its place.
- **No shield, one-handed sword in the hand (a worn piece):** the sword guard. It stops a hit only if the attack comes from
  the front (120 degrees) and its direction matches: guard `left` stops attack `right`, `right` stops `left`, `overhead`
  and `thrust` stop themselves. Any other hit does its full damage after armor and costs no Energy.

Sword guard timing: it protects 0.05 s after it goes up and 0.05 s after each change of direction. At most one change per
0.1 s; a faster one waits, and the old direction protects until then.

The rest is shared with the shield: 20 Energy to raise, one attempt per 0.25 s, Energy cost per blocked hit, guard break,
half walk speed, no sprint, no attack, no healing and no Energy regeneration. A sword block wears nothing.

A guard belongs to the exact worn piece it was raised with. Release, dodge, guard break, death, respawn, unequipping and a
changed Tool or shield lower it. If the button is still held and another piece can guard, that one is raised with its own
raise time. This is checked on every hit and every 0.1 s.

While the sword guard is up, the character attribute `EldoriaGuardDir` holds its direction, otherwise nil. It is set on the
intent and on the tick. `EldoriaBlocking` stays false: it means the shield.

`EldoriaBlockSeq` and `EldoriaGuardBreakSeq` rise for sword blocks too. They also drive the shield feedback in
`EldoriaHitFeedback`, so a sword block shows the shield's sparks and sound for now. The attacker hears `weaponClash` instead and his
swing bounces back ([COMBAT-FEEDBACK](COMBAT-FEEDBACK.md#outcome-of-a-hit-attacker-and-victim)).

## Client

The client looks for the `MeleeIntent` remote at every use and never waits for it. Without it, attack and block work as
before and `BlockIntent` carries one argument.

**Direction.** `DirectionInput` sums the mouse movement of the last 0.15 s (`DirectionIntent`): left, right, up =
`overhead`, down = `thrust`. Without new movement the last direction stays; it starts with `right`. It works only while the
mouse is locked for aiming, and forgets the direction on a free cursor, an open panel, focus loss, death and respawn. Four
outlined chevrons around the screen centre show the direction while a one-handed sword is held: the chosen one gold and
larger, the others 65 % transparent. The ring radius is 11 % of the window height, between 70 and 130 pixels, so that it
stays clear of the own character. It hides while the block button is held with a worn shield, because a shield stops every
direction.

**Attack.** A click with a one-handed sword sends `MeleeIntent(direction)` and never `CombatSwing`. With a free cursor or
inside the swing time the click does nothing and is not buffered.

**Guard.** The direction goes out when the block button is pressed and again when it changes, at most every 0.1 s. The last
change is always sent; releasing the button drops a waiting one.

**Animation** (`DirectionalPoseData`, `DirectionalSwing`, `MeleeAnimator:playDirectional`). Each direction has a clip of its
own, played 1:1 from the click under the pose type `swordDirectional`; the combo clips `sword_1` to `sword_3` are not used.

| Time | Part of the clip |
| --- | --- |
| 0 - 0.20 s | About 70 % of the way back, linear, torso ahead of the arm |
| 0.20 - 0.48 s | The rest, linear and slower: the sword never stops |
| 0.48 - 0.60 s | Strike (`TrailOn` to `Hit`), at least 3 times as fast as the wind-up; the swing sound (own swing only) starts it |
| 0.60 - 0.72 s | Follow-through (`TrailOff`) |
| 0.72 - 0.87 s | Back to the guard (`End`); the fade-out ends at 0.95 s, the shortest swing interval |

Wind-ups: `right` sword out to the right beside the shoulder, `left` arm across the chest and sword out to the left,
`overhead` blade tilted back behind the head, `thrust` fist beside the hip and point forward. In the offline R15 model the
sword tips are at least 4 studs apart at 0.48 s and at least 2 at 0.25 s.

If `EldoriaDirSwing` goes away more than 0.05 s before the end of the wind-up, the swing was cancelled and the pose fades out
over 0.1 s; later than that the follow-through finishes. A raised guard, unequipping and an action lock fade it too.

The clips have their own `POSE_REV` and checksum (`DirectionalPoseCases`); the ones of `MeleePoseData` do not cover them.

Other players see the swing through `EldoriaSwingObserver`, which starts it at the server time that has already passed. A
swing that was already running when a character is first seen is not shown.

## Known limits

- The four clips and the chevron ring were checked in Lune only (offline body model), not in Studio.
- The sword guard shows the raised left arm of the shield block, the same for every direction.
- Gamepad and touch cannot attack with a one-handed sword in this mode. They can block; the server then keeps the last
  direction.
- The animation starts before the server answers. If the server refuses the swing, it still plays to the end.
- The mode turns `FriendlyFire` on for everything, so bows, spears, axes and hammers hit players too.
- Spell casts during the wind-up or behind the sword guard are not gated.
- Only one-handed sword swings have a direction, so the sword guard stops nothing else: no mob hits, no axes, hammers,
  spears or two-handed swords of other players, no arrows and no thrown spears.
- A broken sword still guards.

## Code

`src/shared/Eldoria/DirectionalMeleeConfig.luau` (switch), `DirectionalMeleeRules.luau` (rules), `DirectionIntent.luau`
(mouse direction), `DirectionalSwing.luau` (clip per direction, attribute), `DirectionalPoseData.luau` (the clips), `src/client/DirectionInput.luau` (sampler and marker),
`EldoriaCombat`, `EldoriaBlock`, `EldoriaSwingObserver`, `EldoriaMovementPose` and `MeleeAnimator` in the same folder,
`src/shared/SurvivorCore/systems/Combat.luau` (attack), `Movement.luau` and `BlockProvider.luau` in the same folder (guard), `src/server/EldoriaSurvivorCorePort.luau` (wiring),
`src/server/EldoriaServer.server.luau` (a raised guard ends a healing use). Tests: `DirectionalMeleeCases`,
`DirectionalClientCases`, `DirectionalPoseCases`, `SwingObserverCases`, `MovementPoseCases`, `DirectionalSwingCases`, `MovementBehaviourCases`,
`PortMovementCases`, `BlockRulesCases` and `HealingCases` in `tests/shared`.
