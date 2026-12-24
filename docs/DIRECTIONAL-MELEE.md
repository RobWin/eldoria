# Directional melee (prototype)

Studio-only trial of a four-direction sword attack (`left`, `right`, `overhead`, `thrust`) for one-handed swords. Off by
default; it cannot be turned on in a live server. Status: the pure rules and the server attack exist and pass Lune tests.
The client input, the animation and the directional guard do not exist yet. Nothing here has run in Studio.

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

A dodge, the start of a healing use, the block button (with or without a shield), a shield that goes up, death,
unequipping and leaving cancel the swing. The swing time stays spent.

`IncomingDamage` passes the direction to its hook as the fifth argument. The Port's hook ignores it until the directional
guard exists; a raised shield blocks as before.

## Known limits

- One-handed swords deal no damage in this mode until the client sends `MeleeIntent`: their `CombatSwing` is refused.
- The mode turns `FriendlyFire` on for everything, so bows, spears, axes and hammers hit players too.
- Spell casts during the wind-up are not gated.

## Code

`src/shared/Eldoria/DirectionalMeleeConfig.luau` (switch), `DirectionalMeleeRules.luau` (rules), `DirectionIntent.luau`
(mouse direction, not used yet), `src/shared/SurvivorCore/systems/Combat.luau` (attack),
`src/server/EldoriaSurvivorCorePort.luau` (wiring). Tests: `DirectionalMeleeCases`, `DirectionalSwingCases`,
`MovementBehaviourCases` and `PortMovementCases` in `tests/shared`.
