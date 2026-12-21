# Magic staff presentation: scope and design note (BB-045 extension)

Status: DESIGN NOTE ONLY. No code, data or test was changed for the staff. Nothing here is verified in Studio; all
numbers below are targets or constraints read from the current source, not measurements. Real spell casting
(costs, cooldowns, effects) belongs to BB-034 and ADR-0009 (#9, #34, #40) and is out of scope.

## What exists on main (da7aca3)

- `ElderStaff` (`src/shared/Eldoria/ItemData.luau`): Tool, Damage 26, `twoHanded = true`, NO `weaponType`. It is
  a melee item today and plays the default toolslash with an immediate send (`MeleeAnimations.hasAnimation(nil)`
  is false). `makeToolInstance` (`EldoriaServer.server.luau`) builds it through the generic branch (1x1x4 handle,
  0.6x0.6x2 blade) with Roblox's default `Tool.Grip` (no pitch): the server writes a grip only when `weaponType ~= nil` (`EldoriaServer.server.luau:428-430`). The -50 deg value is only what `WeaponGrips.get("staff")` returns, and the server never calls it for the staff.
- `weaponType` is only `sword` or `axe`. The allowlist is spread over `MeleeAnimations.weapons`,
  `MeleePoseData.animations`, `WeaponGrips.byType` and the tests (`CatalogCases` allows only sword/axe and pins
  `ElderStaff.weaponType == nil`).
- No mage, spell, mana, cast or ability-cooldown code exists. Magic is docs only (FR-022, FR-047, FR-048,
  BB-034 target, ADR-0009). No issue covers staff animation; #25 (epic) and #34 (learned spells) are the nearest.
- The pose driver has no persistent "held stance" layer. The ready pose exists only as the neutral first/last
  keys of a swing (`MeleePoseData.NEUTRAL`); between swings the default toolnone hold plays.

## Smallest correct design

1. **Staff is a one-step weapon on the existing driver.** `MeleeAnimations.weapons.staff = { steps = { cast } }`,
   `procedural = true`, `MeleePoseData.animations.staff = { staff_cast }`. The cast is: raise (staff head up and
   slightly forward), a short hold, then a thrust/point forward on release.
2. **The release is the Hit marker, and `hitDelay` stays the single send authority.** `Hit == hitDelay`
   (enforced by `MeleePoseData.validate`); markers are trail-only; the server is unchanged and keeps validating
   the cooldown. A future spell system plugs into the same accepted activation (BB-034): one accepted activation
   consumes costs once, a replayed or invalid intent mutates nothing. Presentation never decides cost or effect.
3. **Timing constraints already enforced by tests** (a staff must fit them, or the tests change deliberately):
   `hitDelay <= 0.15` (`MeleeDriverCases`), TrailOn 0.06-0.09 and strike (Hit - TrailOn) 0.04-0.06
   (`MeleePoseDataCases`), last key < 0.6 and <= duration, neutral first/last key; the pop guard (60 deg/frame/field) is in `MeleeDriverCases`.
   With `hitDelay = 0.15` the raise plus hold therefore ends by about 0.09 s: a "channel" longer than that does
   not fit this driver.
4. **Grip rule.** `Handle = Hand * Rx(-90) * Grip^-1` with `Grip = CFrame.new(x, y, z) * Rx(gripPitchDeg)`. The
   shaft is vertical at `gripPitchDeg = -90` (planted, upright). Blender-authored models have the working end
   (staff head) at part-local -Z; the grip pitch and `gripPosZ` must be chosen from that axis, not copied from
   the sword. The generic 1x1x4 prototype shaft leaves about 2 studs behind the hand and clipped the body for
   the axe (see Held-weapon grip in `MELEE-ANIMATION.md`); the head must clear face, torso, thigh and terrain
   at every key. Check with the offline FK model first, then Studio.
5. **Left arm.** One-handed like the axe (balance keys, no IK), or two-handed with explicit left-hand keys on the
   shaft. Owner decision (below).

## Why no data was added in this change

Plan check (advisor) found that adding the staff data is not small and safe yet:

- It touches pins in four test files that sibling weapon branches (dagger, hammer, spear, bow) also edit:
  `MeleePoseDataCases` count 5, `MeleeDriverCases` count 5 and grip-write counts, `WeaponGripCases` (`staff` is
  asserted to return the legacy grip; STEPS/hold-shift/count assertions), `CatalogCases` allowlist. Expect
  one-line merge conflicts there; they are resolved by whichever branch lands second.
- The generic staff prototype geometry is not verified in Studio and tuned keys without a Studio run would be
  a self-frozen baseline.
- Hooking `ElderStaff` (`weaponType = "staff"`) changes live behaviour: the melee `CombatSwing` send is delayed by
  `hitDelay` and the animation changes. Server unchanged, but it is a gameplay-feel decision.

If clearance of the prototype shaft fails, stop; do not change server code to fix presentation.

## Owner decisions (open)

1. Who owns mana, costs and cooldown of a cast? Proposed: the shared ability model (ADR-0009, #9/#34, BB-034),
   never the animation data.
2. Cast channel time. A channel above about 0.09 s needs either `hitDelay > 0.15` (changes the test convention)
   or a new non-combo "channel then release" path in `MeleeAnimator` plus server cooldown alignment.
3. Persistent held stance (walking/idle with the staff upright): not expressible in the swing-based driver;
   needs a new idle layer, also relevant for #68 (per-race joint writer; the stance must use the same writer).
4. Hook `ElderStaff` to `weaponType = "staff"` now (melee item with a delayed send) or only when a real cast
   ability exists?
5. One-handed or two-handed presentation (`twoHanded = true` in the item).
6. Optional melee bash as a second step.
7. Spell effects, VFX, projectiles: out of scope; the first-party candidate Arcane_amethyst_staff (GEAR-007, `ENVIRONMENT-SLICE-CATALOG.md`) is not wired.

## Next slice (once the decisions are made)

Data only: `WeaponGrips.byType.staff`, `MeleeAnimations.weapons.staff`, `staff_cast` pose data tuned by offline
FK (staff-head direction and clearance, pop guard), new model-intent tests (not appended to the sword/axe
STEPS), then one Studio round in a scratch place. Verification limits stay stated: offline FK is not Studio.
