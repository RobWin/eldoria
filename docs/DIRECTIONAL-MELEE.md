# Directional melee (prototype)

Studio-only trial of a three-direction sword attack (`left`, `right`, `middle`) for one-handed swords. The player does not
choose the direction: the server counts it ([Attack cycle](#attack-cycle)). Blocking is one
button without a direction, and fighting costs no Energy. Off by default; it cannot be turned on in a live server.
Status: rules, server attack, server guard, client input,
swing animation and guard poses exist and pass Lune tests with fakes. Nothing here has run in Studio.

## Turn it on

In Studio, before Play, set the attribute on `ServerStorage` (command bar or Properties):

```lua
game:GetService("ServerStorage"):SetAttribute("EldoriaDirectionalMelee", true)
```

Only the boolean `true` counts. The server reads it once, in `Port.startCombat`. Remove the attribute to go back; without
it there is no `MeleeIntent` and no `ComboIntent` remote and combat is unchanged.

## Directions

| Attack | Arrives at the defender's | Shown by the guard pose as |
| --- | --- | --- |
| `left` | right | `right` |
| `right` | left | `left` |
| `middle` | middle | `middle` |

These are the only directions of a swing. A guard has no direction. Its **pose** shows one, `front` or a mirrored
attack direction, for display only ([Guard pose](#guard-pose)). The pose data keeps its four keys `left`, `right`, `overhead`
and `thrust`: `DirectionalMeleeRules.clipFor(direction, weaponType)` turns `middle` into `thrust` for a spear and into
`overhead` for every other weapon; `guardClipFor` does the same for a guard and shows `front` with the pose of `middle`.
Only one-handed swords use the mode so far, so no direction reaches the `thrust` poses in play; the tests still cover them.
Below, `overhead` and `thrust` name poses, not directions.

## Attack cycle

Left mouse button, R2 or a tap attacks. The strikes come in the order `right`, `left`, `middle` (overhead) and then start again
at `right`. The rule is `DirectionalMeleeRules.nextAttack`; the order and the pause are `CYCLE` and `CYCLE_PAUSE`.

- The server counts, per player and character, and only accepted swings. A refused click does not count; a swing that was
  cancelled during its wind-up does.
- The cycle starts again at `right` when the attack comes more than 1.2 s after the earliest possible next swing (the swing
  time of the last accepted one), with a new character and after leaving.
- The three-hit combo has its own directions and does not change the cycle. A full combo and the swing time after it last
  longer than the pause, so `right` follows. After a combo that ended early enough the cycle goes on where it was.

## Energy

While the switch is on, fighting costs no Energy. Sprint, jump and swimming cost it as before, and so does everything while
the switch is off.

- The Port installs copies of `BlockRules.DEFAULTS` and `DodgeRules.DEFAULTS` without a cost (`energyPerDamage`,
  `minRaiseEnergy`, `energyCost` = 0). `ComboRules.ENERGY` is 0.
- A block can be raised at 0 Energy, and a blocked hit never breaks it (`BlockRules.absorb`). So there is no guard break.
- A block, a blocked hit, a roll and a combo are no exertion: they neither restart the regeneration delay nor pause the
  regeneration (`Movement`, `fightsForFree`). The delay after a sprint or jump still runs, and walking with the sprint key held
  still regenerates nothing.

## Server attack

1. The client sends `MeleeIntent` without an argument. Anything sent along is ignored.
2. The server checks that the player lives, holds a one-handed sword (`ItemData`: `weaponType == "sword"`,
   not `twoHanded`) that is a worn piece (slot and stack id of the Tool), has no swing pending and no swing time left. The
   attack gate comes last, because an allowing gate ends a healing use.
3. The server takes the next direction of the [attack cycle](#attack-cycle). The swing time (the weapon's cooldown, at least 0.95 s) starts at once and is shared with the other melee weapons and
   thrown spears.
4. During the wind-up (0.6 s) the character attribute `EldoriaDirSwing` holds `sequence|direction|start|windup`
   (`DirectionalMeleeRules.unpack`, server time). `EldoriaSwingSeq` is not raised.
5. At the end everything is checked again, then the nearest target in range inside the 120 degree front cone is hit. Damage
   and weapon wear are resolved only here, also for a miss. A target counts as in front when the centre of its root or the
   nearest horizontal point of its root box is in the cone, or when the attacker stands inside that box (an approximation,
   not a full overlap). Since 2026-12-29 the legacy swing (`CombatSwing`) of every melee weapon uses the same check, also
   in live servers and with the prototype off (`Combat.start`, option `inFrontCone`).

A dodge, the start of a healing use, pressing the block button (with or without a shield), a guard that goes up, death,
unequipping and leaving cancel the swing. The swing time stays spent.

`IncomingDamage` passes the source (`melee`, `bow`, `throw`, `mob`) to its hook as the third argument and the direction as
the fifth.

## Combo

Z or gamepad X (square) with a one-handed sword starts three blows. All numbers are placeholders in `ComboRules`.

| Blow | Time | Direction | Share of a normal swing | On the target |
| --- | --- | --- | --- | --- |
| 1 | 0.35 s | `right` | 0.4 | flinch, no push |
| 2 | 0.85 s | `left` | 0.4 | flinch, no push |
| 3 | 1.6 s | `middle` | 0.7 | enemy: pushed, also inside the 1 s immunity after a push; player: `heavy` stagger |

1. The client sends `ComboIntent` without an argument. The remote exists only with the switch; the Port refuses to start
   if remote and switch do not match.
2. The server checks at most every 0.2 s: life, loaded profile, one-handed sword as a worn piece, no swing, combo or swing
   time left, 10 s since the start of the last combo, and last the attack gate, which ends a healing use. The
   combo costs no Energy.
3. Every blow checks life, Tool, worn piece and gate again. The first target hit is the target of the rest, with 2 studs of
   extra range and the same front cone. A blow that misses or is guarded does not end the combo. Guard and dodge of the
   target count for each blow. Each blow resolves damage and weapon wear like a swing, so a
   combo wears the sword up to three times.
4. The combo ends early with the death of the target, a block press, a raised guard, a dodge, a healing use, a stagger (a
   heavy hit on the attacker), death, another Tool, respawn and leaving. The 10 s stay spent, and the normal swing
   time starts at the end, whatever ended it. No other melee swing or spear throw starts during the combo.
5. The attribute `EldoriaCombo` on the attacker holds `sequence|step|stamp` (server time). Step 1 to 3 is the blow that is
   on its way, 0 means ended.

**Enemies.** A blow of the combo interrupts the target before its damage: `Mobs.interrupt` asks the mind
(`EnemyBrain.interrupt`), which drops its plan and stands still until just after the next blow (0.6 s after the last one). The
begun blow never lands. `AttackWindup`, `AttackMove`, `AttackDirection` and `AttackDirectionStamp` are cleared and
`AttackCancelStamp` is set; the creature animation, the clips and the arrow drop every blow with a stamp up to it. `AttackStamp`
stays, because a change would play the attack sound again. Only hostile enemies are held or pushed, never bosses, animals
or neutral ones. Players are never pushed or held.

**Client.** `EldoriaCombo` sends the intent and moves the own character 1.5, 2 and 2.5 studs forward in 0.2 s, once per step. The server moves
no player and does not check this way. While the attribute shows a combo, `EldoriaCombat` neither sends nor plays a click, and
records the swing time at its end.

## Attacks of enemies

While the switch is on, every blow of an enemy has a direction too, `left`, `right` or `middle` as the enemy sees it. The
rules of the guard below apply whatever the direction is: the sword guard lets half through, a shield stops everything.

- `EnemyMoves` lists the `directions` of each move: a charge comes from the `middle`, a sweep from `left` or `right`, all
  others from anywhere. `EnemyTactics` draws one for every blow, also for each blow of a combo.
- A feint shows a direction like a strike. The real blow after it draws again and may come from another side.
- `Mobs` sets the model attributes `AttackDirection` and then `AttackDirectionStamp` (server time) before the wind-up, and
  passes the direction to `IncomingDamage` when the blow lands.
- **Arrow** (`EldoriaAttackDirection`): a red chevron over the enemy, left, right or top, until the blow is decided. It shows
  the side of the player the blow arrives at, `DirectionalMeleeRules.mirror` of the attack, not the side the enemy strikes
  from. It is hidden while the own guard is up (sword or shield) and comes back for the rest of a wind-up. Everybody within
  70 studs sees it, whoever is the target and whatever they hold.
- The switch goes from the Port through `setEnemyMind` and `EnemyHost.new(mobs, directional)` to the mind. While it is off no
  direction is drawn (the random numbers of the enemies are the same as before), no attribute is set and no arrow appears.

## Server guard

`BlockIntent(held)`: one boolean, as without the prototype. Anything sent along is ignored. `false` always lowers the guard.

- **Worn shield:** the shield block as without the prototype. It stops everything from the front (120 degrees). A broken
  shield does not block, and the sword does not guard in its place.
- **No shield, one-handed sword in the hand (a worn piece):** the sword guard. A melee hit from the front of a player or a mob
  does half its damage after armor and the tutorial factor (`FRONT_THROUGH` 0.5), whatever its direction. Arrows and thrown
  spears pass. The outcome is `blocked` with damage above 0, and the dealt damage slows the victim like any hit. It protects
  0.05 s after it goes up.

The rest is shared with the shield: one attempt to raise per 0.25 s, half walk speed, no sprint, no attack and no healing. It
costs no Energy ([Energy](#energy)). A sword block wears nothing.

A guard belongs to the exact worn piece it was raised with. Release, dodge, death, respawn, unequipping and a
changed Tool or shield lower it. If the button is still held and another piece can guard, that one is raised with its own
raise time. This is checked on every hit and every 0.1 s.

### Guard pose

While the sword guard is up, the character attribute `EldoriaGuardDir` holds the side its pose shows, otherwise nil.
`EldoriaBlocking` stays false: it means the shield. While a shield is up, `EldoriaBlockDir` holds the side in the same way and is
cleared together with `EldoriaBlocking`. The server chooses the side; no rule reads it, so it never changes the damage.

- **On the raise:** the mirrored direction of the nearest attacker within 20 studs in front whose wind-up still runs, else
  `front`. The Port looks (`incomingAttack`): enemies by `AttackDirection`, `AttackDirectionStamp` and `AttackWindup`, players by
  `EldoriaDirSwing` and `EldoriaCombo`. Attributes can outlive their blow, so the time since the stamp decides. An enemy that
  strikes at somebody else counts too.
- **On a blocked hit:** the mirrored direction of that hit, set before `EldoriaBlockSeq` rises. A hit without a direction (arrow
  at a shield) leaves the pose alone.
- It stays until the next blocked hit or until the guard is lowered.

`EldoriaBlockSeq` rises for sword blocks too. It also drives the shield feedback in
`EldoriaHitFeedback`, so a sword block shows the shield's sparks for now, but both sides hear its own cue `swordBlock`. The
attacker's swing bounces back ([COMBAT-FEEDBACK](COMBAT-FEEDBACK.md#outcome-of-a-hit-attacker-and-victim)).

**Partial block on the screen.** `HitFeedback` reads `blocked` with damage as `partialBlock`: spark and sound of the block,
"Partly blocked" for the victim (with kick and direction indicator; the number comes from the health drop) and "Enemy partly
blocked" with the damage number for the attacker, whose swing cuts through instead of bouncing back.

## Hit reactions

While the switch is on, the server writes the attribute `EldoriaReaction` on the model that was hit:
`sequence|kind|dirX|dirZ|stamp|seconds` (`HitReaction.unpack`). `dirX, dirZ` is the horizontal unit vector in world space
from the attacker to the victim (0, 0 when unknown), `stamp` the server time of the hit. While it is off the attribute does
not exist and nobody is staggered. All seconds are placeholders.

| Kind | On a player | On an enemy | Seconds |
| --- | --- | --- | --- |
| `flinch` | any hit that does damage | any hit that does damage | 0.25 |
| `heavy` | an unblocked blow with `tier = "heavy"` in `EnemyMoves` (`heavy`, `charge`) or the last blow of a combo | never | 0.5 |
| `knockback` | reserved: no attack sends this tier yet, and players are never pushed | the push was accepted | 0.6 / 0.3 |
| `guardbreak` | unused: no guard breaks while the switch is on | never | `BlockRules.breakSeconds` (1) |

- **Stagger of a player:** `heavy` and `knockback` refuse attacks for their seconds (`Movement.stagger`: `Movement.canAttack`
  and `EldoriaActionLockUntil`, which spells and clients read) and end a bow draw or a pending swing. Guarding and dodging stay
  allowed. A flinch takes nothing.
- **Immunity:** 2 s from the start of a stagger a strong blow is only a flinch. A new life starts without it.
- A dodged or blocked hit (also the half that the sword guard lets through), a killing hit and a ForceField show nothing.
- **Enemies:** `EnemyBrain.push` stays the only owner of holding and moving them, with its immunity and its rules for bosses
  and begun blows. Its answer comes back through `EnemyHost`, `Mobs.push` and `Port.pushEnemy` into `ctx.shoved` of the hook
  `combat:hit`; only `true` shows `knockback`. A flinch may appear while an enemy winds up: the blow goes on, so the client
  must not stop its animation; only `AttackCancelStamp` ([Combo](#combo)) does. Spells do not go through this path and show no reaction.
- A flinch never replaces a stronger reaction that still runs.

- **What an enemy shows:** `HitImpulse` (pure) turns kind and hit direction, seen from the facing of the enemy, into small
  rotations of torso and head: it leans away from the blow, a side hit also twists it, `knockback` is the strongest and it stays
  standing. 0.08 s in, 0.3 to 0.7 s in total, counted from the client's first sight of a new sequence; a reaction older than
  1 s is ignored; a new one starts from what is shown. `EldoriaCreatureAnim` adds it on top of walk, wind-up and swing and stops
  none of them: "Parts" rigs on `Waist` (Quad: `Root`, weaker) and `Neck`, "Body" rigs in their one `Root` write, faded out by
  death. It replaces the health-drop flinch of a "Body" rig for that hit; a hit without a reaction (spells) keeps that flinch.
  Strengths and times are placeholders.

Known: no client shows the reaction of a player, and R15 clip rigs (`EldoriaEnemyClips`, shipped off) show none either. The
last blow of a combo is the only `heavy` player attack, and nothing of this ran in Studio.

On the goblin figure the torso does not lean: its `Waist` joint moves the rags, so only head and loincloth jolt.

## Client

The client looks for the `MeleeIntent` remote at every use and never waits for it. Without it, attack and block work as
before.

**Attack.** A click with a one-handed sword sends `MeleeIntent` without an argument and never `CombatSwing`. Keys, stick and
swipes choose nothing (A, W and D only walk), and there is no direction marker on the screen. A touch attack fires on press. Inside the
swing time the click does nothing and is not buffered.

**Attack gate** (`EldoriaCombat`). A click does nothing without the focus of the window, while dead, with an open panel, with
the mouse also on a free cursor (Alt), and with gamepad and touch while gameplay input is off (for example a selected button).
Focus, life and the cursor lock are looked at once per frame, so the click that brings the focus or the lock back does not attack.

**Shown direction.** The click plays the clip at once. Its direction is predicted with the server's rule from the last swing
the server published in `EldoriaDirSwing` (direction, start and swing time are remembered, because the attribute goes at the
landing), in server time; the client keeps no counter. When the server publishes another direction,
`MeleeAnimator:correctDirectional` replaces the clip once, at the time already passed. It sends nothing, does not lengthen the
swing time and does not repeat a strike sound. It does nothing behind a guard or an action lock, without the sword, and for a swing that fades or is over.

**Guard.** Right mouse button, gamepad L2 and the touch block button send `BlockIntent(true)` on press and `BlockIntent(false)` on
release, nothing else.

**Animation** (`DirectionalPoseData`, `DirectionalSwing`, `MeleeAnimator:playDirectional`). Each pose key has a clip of its
own, played 1:1 from the click under the pose type `swordDirectional`; the combo clips `sword_1` to `sword_3` are not used.

**Library cuts.** Upright and without a shield, `right`, `left` and `overhead` play the three cuts of the Universal Animation
Library instead (variant `directionalLibrary`), for the own character and for other players. `Hit` is still at 0.60 s and `End`
at 0.87 s; the strike and its sound start at 0.533 s (`overhead` 0.50 s) and `TrailOff` is at 0.633 s. `thrust`, sneaking and a
worn shield keep the clips described below. Standing, the sword stays 0.3 studs off ground, body, head and left arm in the
offline model; walking is not proven, and does not carry the waist turn of the clip yet. Times, corrections and measurements:
[ANIMATION-PIPELINE](ANIMATION-PIPELINE.md#directional-library-cuts). The table is for the clips of `DirectionalPoseData`:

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

**Overhead with a shield.** While a shield is worn, `overhead` plays `DirectionalPoseData.shieldClips` instead: blade hanging
down behind the shoulder, hand first, blade second. Times, markers and the rules of the table above are the same, and its tip
keeps the same distances to the wind-ups of the other three directions. Not verified in Studio. Key poses, choice of the clip
and measurements: [MELEE-ANIMATION](MELEE-ANIMATION.md#overhead-strike-with-a-shield).

**Orc with sword and shield** (`OrcSwordPoses`, variant `orcShield` of `MeleePoseDriver`). An Orc who wears a shield and does
not sneak plays four clips of his own. They run from 0 to `End` 0.95 s with the same `TrailOn`, `Hit` and `TrailOff`; the
server's hit time does not change. Like every directional clip they need the ServerStorage attribute
`EldoriaDirectionalMelee = true` in Studio.

- The clips own the whole body. `run.ownArm` takes the left arm from the shield layer between 0.15 and 0.3 s and gives it back
  between `TrailOff` and `End`; `run.ownLegs` does the same for legs and pelvis over the combat stance. Walking eases the legs
  back to the walk cycle, sneaking all of it, a cancelled or blocked swing fades both. The race lean is skipped.
- Every neutral end is the pose below the swing, so a clip starts and ends in whatever stance the Orc has.
- **Shield block per direction** (`OrcSwordPoses.blocks`, `EldoriaMovementPose`, order 160). While `EldoriaBlocking` and
  `EldoriaBlockDir` are set, an Orc with a one-handed sword and a worn shield who does not sneak takes the approved
  whole-body pose of that direction, for the own and every other character. Every other race, axes and sneaking keep the one
  block pose. The chest is given in root space, so strafing turns the hips but not chest, shield and sword; legs and pelvis
  show the pose only while standing. A change of direction takes 0.12 s; the last direction stays while the block fades.
- **Human block without a shield** (`HumanSwordPoses.blocks`, the same layer). A Human with a one-handed sword, no worn shield
  and a raised guard (`EldoriaGuardDir`, which the server sets only while the directional prototype runs) takes the owner-approved
  whole-body pose of that guard direction (`solo_r` = right, `solo_l` = left, `solo_o` = overhead, `solo_t` = thrust; attack
  `left` shows guard `right`); sneaking and a worn shield keep today's blocks. The choice is the pure
  `RaceSwordPoses.blockChoice`. The poses were authored at sword pitch -50 but a Human holds at -70 (no grip entry), so
  their `RightHand` carries Rx(-20), baked and pinned by a blade test. Forearms are the twist-free plain values. Own bounds
  (`HumanSwordPoses.BOUNDS`) are the Orc's plus five wider values. Not yet seen in Studio.
  Template swords that keep their own `Grip` are untested with these blocks. The block shows by the sword arm of the guard
  (guard weight, `side`, Tool hold) times an eligibility slide of 0.12 s, not by a weight of its own, so it can not outlast
  or outrun the arm it was raised with (swap with a shield, another Tool in the hand).
  Known in the Human poses (not edited, pinned in `SwordGuardCases` with limits just beyond the measured values, offline model,
  all Human bodies): the held `overhead` cuts 0.05 studs into the head box (up to 0.07 blended with a swing); `thrust` cuts
  0.12 studs (0.13 on the tall avatar) into the left arm; the guards are closer than the 2.5 studs and 35 degrees of the
  arm guards: `overhead`/`left` 1.51 studs 21.5 deg, `thrust`/`left` 1.77 studs 19.0 deg, `overhead`/`thrust` 2.14 studs
  13.6 deg; the `right` block differs 15.5 deg (0.97 studs) from the plain stance (down to 1.0 studs, 18.7 deg while moving).
- Known in the block poses (offline model, worst of the four Orc bodies): the held `overhead` lets the sword cut 0.13 studs
  into the head box. The change between `left` and `overhead` cuts up to 0.51 studs into the head and, standing, 0.51 below
  the ground, between `left` and `right` up to 0.28 into the head; raising or lowering `left` goes up to 0.35 below the
  ground. Pinned in `OrcBlockPoseCases`.
- Orcs hold one-handed swords 20 degrees farther forward (`WeaponGrips.raceOverride`, `RaceToolGrip` on the server; the Tool
  attribute `EldoriaGripTurn` publishes the turn). Every other sword clip, the guard and the four sword blocks turn the wrist
  back by it, so their blade directions stay. Other authored template grips and enemies keep their grip.
- Known (the owner approved the poses from pictures and video, not these measured contacts): standing, the follow-through of the overhead cut lets the blade touch the ground (down to
  -0.76 studs on the offline model; walking at least 1.05). The left cut and the thrust pass the head of the unscaled
  bodies by -0.04 studs at worst. `OrcSwordPoseCases` fails when either gets worse.
- Not verified in Studio. `POSE_REV` and checksum: `OrcSwordPoseCases`.

**Swing from the raised stances.** Human and Elf hold a sword raised at rest ([MELEE-ANIMATION](MELEE-ANIMATION.md), Race guard).
In the offline model, on the block bodies and the measured ones, standing, running and strafing, that rest is at least 2.5
studs (tip) and 35 degrees (blade) from each of the four guards, and 2.5 studs or 35 degrees from each wind-up at 0.48 s.
The sword clears the head on the way into every swing and back. From both stances the wind-up never stops and the strike is
at least 3 times as fast, with one exception: the walking Elf thrust reaches only 2.46 times (2.42 with the low stance
before), because a walking thrust has no lunge and the side-on Elf turns the farthest.

If `EldoriaDirSwing` goes away more than 0.05 s before the end of the wind-up, the swing was cancelled and the pose fades out
over 0.1 s; later than that the follow-through finishes. A raised guard, unequipping and an action lock fade it too.

The clips have their own `POSE_REV` and checksum (`DirectionalPoseCases`); the ones of `MeleePoseData` do not cover them. The
shield clip has its own `SHIELD_REV` and checksum (`ShieldStrikeCases`).

**Guard poses** (`DirectionalPoseData.guards`, `EldoriaMovementPose`). While `EldoriaGuardDir` is set and a one-handed sword
is in the hand, the sword arm goes into the guard of that direction (`middle` and `front`: `overhead`),
for the own and every other character. The left arm,
torso and head stay in the race's stance. The sides are the defender's own: the attacker's `right` cut arrives at the
defender's left and shows guard `left`.

| Guard | Sword | Tip in the Human stance (right, up, forward of the root, studs) |
| --- | --- | --- |
| `left` | Blade up in front of the left shoulder, leaning outward | -1.8, 5.0, 1.2 |
| `right` | Blade up in front of the right shoulder, leaning outward | 2.9, 4.8, 2.4 |
| `overhead` | Blade across above the head, point to the left | -2.6, 2.7, 3.0 |
| `thrust` | Blade low across the front, point forward | -1.1, -0.2, 4.7 |

- The upper arm is given in root space and turned against the composed torso of the frame, like the shield block. So a
  race's stance, sneaking or strafing moves the shoulder but does not turn the blade. In the offline model the tips are at
  least 2.5 studs and the blades at least 35 degrees apart, on the block bodies and the five measured ones.
- It is the block layer (order 150) of the shield block. Raising and lowering fade with the 0.07 s time constant; the last
  direction stays while it fades. A change of direction and a swap between shield and sword take 0.12 s.
- Another Tool in the hand (or none) takes the arm out of the guard in 0.1 s, also before the server clears the attribute.
- A guard raised in the middle of a swing rises over the pose that fades out; a swing out of a guard starts under it.
- The guards have their own `GUARD_REV` and checksum (`SwordGuardCases`).

While the guard is up no spear can be thrown: `EldoriaSpearThrow` and `ThrowPoseView` treat `EldoriaGuardDir` like the
raised shield, and a running wind-up ends.

Other players see the swing through `EldoriaSwingObserver`, which starts it at the server time that has already passed. A
swing that was already running when a character is first seen is not shown.

## Known limits

- The combo has no animation of its own yet (next slice), no touch button, and was not seen in Studio. A click between the key press and
  the answer of the server still plays a swing that the server refuses. Spells are not gated during a combo.

- The sword guard, the partial block, the choice of the guard pose and the three directions were not seen in Studio either.
- The four clips, the overhead clip with a shield and the four guard poses were checked in Lune only (offline body model), not seen in
  Studio.
- The library cuts were not seen in the game in Studio. Cancelling a cut without a guard (action lock) is not tested; a measurement put the sword of a Dwarf 0.51 studs into the ground on a cancelled left cut. Pinned known gap (to be fixed later): a sword guard raised in the middle of
  a cut right, left or overhead makes the sword visibly jump in the first two frames of the 0.1 s fade (roll up to 68.9 degrees per
  frame, limit 45; ground down to -0.14 studs, limit 0.6; head -0.02, limit 0) and can push it into the ground. Not seen in Studio.
  `SwordGuardCases` pins the measured worst values per cut for those frames so they cannot get worse.
- The guard poses do not turn the torso or the head. On wide bodies the forearm of guard `left` touches the chest.
- A blocked hit only turns the guard to its side; there is no recoil.
- The guard pose is chosen once per raise and per blocked hit, so a blow that begins later turns it only when it lands.
- Attacking with gamepad and touch is unverified on real devices.
- The click shows the predicted direction. When the server counted another one (the pause ended on the way, an answer was
  lost), the clip changes once in the middle of the wind-up: it fades in anew, which can be seen as a small jump.
- The attack cycle and the correction ran in Lune with fakes only, not in Studio, not with real latency.
- The animation starts before the server answers. If the server refuses the swing, it still plays to the end.
- The mode turns `FriendlyFire` on for everything, so bows, spears, axes and hammers hit players too.
- Spell casts during the wind-up or behind the sword guard are not gated.
- Of the players' attacks only one-handed sword swings have a direction; a blocked axe, hammer, spear or two-handed sword
  leaves the guard pose as it is. No sword guard stops arrows or thrown spears.
- The attack animation of an enemy does not follow the direction; only the arrow tells it. The arrow was not seen in Studio.
- The arrow of an enemy that dies during its wind-up stays until the wind-up would have ended or the body is removed.
- `front` and `middle` look the same.
- A broken sword still guards.

## Code

`src/shared/Eldoria/DirectionalMeleeConfig.luau` (switch), `DirectionalMeleeRules.luau` (rules), `ComboRules.luau` and `src/client/EldoriaCombo.client.luau` (combo), `HitReaction.luau` and `HitImpulse.luau` (hit reactions), `DirectionalSwing.luau` (clip per direction, attribute), `OrcSwordPoses.luau` (the Orc's clips and shield blocks), `DirectionalPoseData.luau` (the clips and guards),
`EldoriaCombat` (attack gate, prediction and correction), `EldoriaBlock`, `EldoriaSwingObserver`, `EldoriaMovementPose` and `MeleeAnimator` in `src/client`,
`src/shared/SurvivorCore/systems/Combat.luau` (attack), `Movement.luau` and `BlockProvider.luau` in the same folder (guard), `src/server/EldoriaSurvivorCorePort.luau` (wiring),
`src/server/EldoriaServer.server.luau` (a raised guard ends a healing use). Enemies: `EnemyMoves`, `EnemyTactics`, `EnemyBrain` and
`EnemyHost` in `src/server`, `Mobs.luau` beside `Combat.luau`, `src/client/EldoriaAttackDirection.client.luau`. Tests: `DirectionalMeleeCases`, `ComboCases`, `HitReactionCases`, `HitImpulseCases`, `DirectionalMobCases`,
`OrcSwordPoseCases`, `OrcBlockPoseCases`, `DirectionalClientCases`, `DirectionalPoseCases`, `ShieldStrikeCases`, `SwordGuardCases`, `SwingObserverCases`, `MovementPoseCases`, `DirectionalSwingCases`, `MovementBehaviourCases`,
`PortMovementCases`, `BlockRulesCases` and `HealingCases` in `tests/shared`.

## Race sword pose table

`src/shared/Eldoria/RaceSwordPoses.luau` maps a race id to its own sword clips, shield blocks and grip override. `MeleePoseDriver`, `WeaponGrips.raceOverride` and the block gate in `EldoriaMovementPose` read it. The Orc (data in `OrcSwordPoses`) and the Human (blocks without a shield only, no grip entry, data in `HumanSwordPoses`) have an entry today.
