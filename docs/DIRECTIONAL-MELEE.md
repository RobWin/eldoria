# Directional melee (prototype)

Studio-only trial of a three-direction sword attack (`left`, `right`, `middle`) for one-handed swords, with a guard-only
fourth value `front`. Off by default; it cannot be turned on in a live server.
Status: rules, server attack, server guard, client input, marker,
swing animation and guard poses exist and pass Lune tests with fakes. Nothing here has run in Studio.

## Turn it on

In Studio, before Play, set the attribute on `ServerStorage` (command bar or Properties):

```lua
game:GetService("ServerStorage"):SetAttribute("EldoriaDirectionalMelee", true)
```

Only the boolean `true` counts. The server reads it once, in `Port.startCombat`. Remove the attribute to go back; without
it there is no `MeleeIntent` and no `ComboIntent` remote and combat is unchanged.

## Directions

| Value | Attack | Guard | The sword guard stops |
| --- | --- | --- | --- |
| `left` | yes | yes | attack `right`, fully |
| `right` | yes | yes | attack `left`, fully |
| `middle` | yes | yes | attack `middle`, fully |
| `front` | never | yes | half of every melee hit, also of mobs, with or without a direction |

These are the only values on the wire and in the attributes. The pose data keeps its four keys `left`, `right`, `overhead`
and `thrust`: `DirectionalMeleeRules.clipFor(direction, weaponType)` turns `middle` into `thrust` for a spear and into
`overhead` for every other weapon; `guardClipFor` does the same for a guard and shows `front` with the pose of `middle`.
Only one-handed swords use the mode so far, so no direction reaches the `thrust` poses in play; the tests still cover them.
Below, `overhead` and `thrust` name poses, not directions.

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
   time left, 10 s since the start of the last combo, 15 Energy, and last the attack gate, which ends a healing use. Then
   it takes the Energy once. A refusal costs nothing.
3. Every blow checks life, Tool, worn piece and gate again. The first target hit is the target of the rest, with 2 studs of
   extra range and the same front cone. A blow that misses or is guarded does not end the combo. Guard and dodge of the
   target count for each blow with its direction. Each blow resolves damage and weapon wear like a swing, so a
   combo wears the sword up to three times.
4. The combo ends early with the death of the target, a block press, a raised guard, a dodge, a healing use, a stagger (a
   heavy hit on the attacker), death, another Tool, respawn and leaving. The Energy and the 10 s stay spent, and the normal swing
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
rules of the guard below apply unchanged: the matching sword guard stops the blow fully, `front` lets half through, a shield
stops every direction.

- `EnemyMoves` lists the `directions` of each move: a charge comes from the `middle`, a sweep from `left` or `right`, all
  others from anywhere. `EnemyTactics` draws one for every blow, also for each blow of a combo.
- A feint shows a direction like a strike. The real blow after it draws again and may come from another side.
- `Mobs` sets the model attributes `AttackDirection` and then `AttackDirectionStamp` (server time) before the wind-up, and
  passes the direction to `IncomingDamage` when the blow lands.
- **Arrow** (`EldoriaAttackDirection`): a red chevron over the enemy, left, right or top, until the blow is decided. It shows
  the side to **guard**, `DirectionalMeleeRules.mirror` of the attack, not the side the enemy strikes from. Everybody within
  70 studs sees it, whoever is the target and whatever they hold.
- The switch goes from the Port through `setEnemyMind` and `EnemyHost.new(mobs, directional)` to the mind. While it is off no
  direction is drawn (the random numbers of the enemies are the same as before), no attribute is set and no arrow appears.

## Server guard

`BlockIntent(held, direction)`. The client may repeat `true` while the button is held, to change the direction. A new
press with a missing or unknown direction starts with `front` (a gamepad sends none); a repeat with one keeps the last.
`front` is accepted here only, never by `MeleeIntent`. `false` always lowers the guard.

- **Worn shield:** the shield block as without the prototype. It stops every direction from the front; the direction is
  ignored. A broken shield does not block, and the sword does not guard in its place.
- **No shield, one-handed sword in the hand (a worn piece):** the sword guard. It stops a hit only if the attack comes from
  the front (120 degrees) and its direction matches: guard `left` stops attack `right`, `right` stops `left`, `middle`
  stops itself. Any other hit does its full damage after armor and costs no Energy.
- **Guard `front`:** a melee hit from the front of a player or a mob does half its damage after armor and the tutorial
  factor (`FRONT_THROUGH` 0.5). It costs Energy for the stopped half of the raw damage and can break the guard; the hit
  that breaks it still does only half. Arrows and thrown spears pass. The outcome is `blocked` (or `guardBreak`) with
  damage above 0, and the dealt damage slows the victim like any hit.

Sword guard timing (`front` included): it protects 0.05 s after it goes up and 0.05 s after each change of
direction. At most one change per
0.1 s; a faster one waits, and the old direction protects until then.

The rest is shared with the shield: 20 Energy to raise, one attempt per 0.25 s, Energy cost per blocked hit, guard break,
half walk speed, no sprint, no attack, no healing and no Energy regeneration. A sword block wears nothing.

A guard belongs to the exact worn piece it was raised with. Release, dodge, guard break, death, respawn, unequipping and a
changed Tool or shield lower it. If the button is still held and another piece can guard, that one is raised with its own
raise time. This is checked on every hit and every 0.1 s.

While the sword guard is up, the character attribute `EldoriaGuardDir` holds its direction, otherwise nil. It is set on the
intent and on the tick. `EldoriaBlocking` stays false: it means the shield.

While a shield is up, `EldoriaBlockDir` holds the direction in the same way (same throttle and latch, `front` before the first
one). It is for display only: the shield still stops every direction. It is cleared together with `EldoriaBlocking`.

`EldoriaBlockSeq` and `EldoriaGuardBreakSeq` rise for sword blocks too. They also drive the shield feedback in
`EldoriaHitFeedback`, so a sword block shows the shield's sparks for now, but both sides hear its own cue `swordBlock`. The
attacker's swing bounces back ([COMBAT-FEEDBACK](COMBAT-FEEDBACK.md#outcome-of-a-hit-attacker-and-victim)).

**Partial block on the screen.** `HitFeedback` reads `blocked` with damage as `partialBlock`: spark and sound of the block,
"Partly blocked" for the victim (with kick and direction indicator; the number comes from the health drop) and "Enemy partly
blocked" with the damage number for the attacker, whose swing cuts through instead of bouncing back. A `guardBreak` with
damage keeps its text and recoil and shows the number too.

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
| `guardbreak` | the hit broke the guard | never | `BlockRules.breakSeconds` (1) |

- **Stagger of a player:** `heavy` and `knockback` refuse attacks for their seconds (`Movement.stagger`: `Movement.canAttack`
  and `EldoriaActionLockUntil`, which spells and clients read) and end a bow draw or a pending swing. Guarding and dodging stay
  allowed. A guard break has its own lock in `Movement.tryBlock` and gets no second one. A flinch takes nothing.
- **Immunity:** 2 s from the start of a stagger or guard break a strong blow is only a flinch. A new life starts without it.
- A dodged or blocked hit (also the half that the guard `front` lets through), a killing hit and a ForceField show nothing.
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
before and `BlockIntent` carries one argument.

**Direction.** With keyboard and mouse the direction comes from the keys held when it is asked for (`DirectionInput`, rule in
`DirectionIntent.attackFromKeys`), not from mouse movement and not from the last frame: A = left, D = right, W = overhead
(`middle`), no key = `right`. W+A = left, W+D = right, A+D together = `middle` with W, else `right`. S is ignored. The keys
still move the character. It works only while the mouse is locked for aiming, gives no direction on a free cursor (Alt), an open
panel, focus loss, death and respawn, and no key counts while a TextBox has focus (attack `right`, guard `front`). Gamepad (stick) and touch (swipe) are unchanged. Three
outlined chevrons (left, right, top) around the screen centre show the direction while a one-handed sword is held: the chosen one gold and
larger, the others 65 % transparent. The ring radius is 11 % of the window height, between 70 and 130 pixels, so that it
stays clear of the own character. It hides while the block button is held with a worn shield, because a shield stops every
direction, except for an Orc who does not sneak: his shield block shows the direction.

**Attack.** A click with a one-handed sword sends `MeleeIntent(direction)` and never `CombatSwing`. With a free cursor or
inside the swing time the click does nothing and is not buffered.

**Guard.** With keyboard and mouse a press sends the direction of the keys held now (same keys, `DirectionIntent.guardFromKeys`),
else `front`: no direction key, A+D without W, a free cursor (Alt) or a focused TextBox, exactly as on the gamepad; releasing the
keys while blocking sends `front` again. The last attack direction does not carry over. While `front` is held no chevron is
highlighted; the ring follows the keys. The direction goes out again when the keys change it,
at most every 0.1 s. The last
change is always sent; releasing the button drops a waiting one.

**Animation** (`DirectionalPoseData`, `DirectionalSwing`, `MeleeAnimator:playDirectional`). Each pose key has a clip of its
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
  `left` is stopped by guard `right`); sneaking and a worn shield keep today's blocks. The choice is the pure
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
defender's left and is stopped by guard `left`.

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

- The guard `front`, the partial block and the three directions were not seen in Studio either.
- The four clips, the overhead clip with a shield, the four guard poses and the chevron ring were checked in Lune only (offline body model), not seen in
  Studio.
- The guard poses do not turn the torso or the head. On wide bodies the forearm of guard `left` touches the chest.
- A blocked hit does not move the guard.
- Gamepad and touch (only with this switch on, the whole path unverified on real devices): the left stick (deflection beyond
  0.5: left, right, up = `middle`; kept 0.4 s after centring, `DirectionInput` reads
  `GetGamepadState` every frame) and a swipe of 20 px on the touch attack
  and block buttons choose the direction (`DirectionIntent.stick`, `swipe`, `set`; independent of the cursor lock). Without
  one, the attack goes `middle` and the guard is `front`. Touch with a one-handed sword fires the attack on release or
  after 120 ms of holding; an interrupted release does not swing; world taps and other weapons fire on press. Attacks
  stay blocked while a panel is open.
- The animation starts before the server answers. If the server refuses the swing, it still plays to the end.
- The mode turns `FriendlyFire` on for everything, so bows, spears, axes and hammers hit players too.
- Spell casts during the wind-up or behind the sword guard are not gated.
- Of the players' attacks only one-handed sword swings have a direction, so against their axes, hammers, spears and
  two-handed swords only the guard `front` helps; `left`, `right` and `middle` let them through in full. No sword guard stops
  arrows or thrown spears.
- The attack animation of an enemy does not follow the direction; only the arrow tells it. The arrow was not seen in Studio.
- The arrow of an enemy that dies during its wind-up stays until the wind-up would have ended or the body is removed.
- `front` and `middle` look the same, so an attacker cannot tell them apart.
- A broken sword still guards.

## Code

`src/shared/Eldoria/DirectionalMeleeConfig.luau` (switch), `DirectionalMeleeRules.luau` (rules), `ComboRules.luau` and `src/client/EldoriaCombo.client.luau` (combo), `HitReaction.luau` and `HitImpulse.luau` (hit reactions), `DirectionIntent.luau`
(WASD, stick and swipe rules), `DirectionalSwing.luau` (clip per direction, attribute), `OrcSwordPoses.luau` (the Orc's clips and shield blocks), `DirectionalPoseData.luau` (the clips and guards), `src/client/DirectionInput.luau` (keys, stick, swipe and marker),
`EldoriaCombat`, `EldoriaBlock`, `EldoriaSwingObserver`, `EldoriaMovementPose` and `MeleeAnimator` in the same folder,
`src/shared/SurvivorCore/systems/Combat.luau` (attack), `Movement.luau` and `BlockProvider.luau` in the same folder (guard), `src/server/EldoriaSurvivorCorePort.luau` (wiring),
`src/server/EldoriaServer.server.luau` (a raised guard ends a healing use). Enemies: `EnemyMoves`, `EnemyTactics`, `EnemyBrain` and
`EnemyHost` in `src/server`, `Mobs.luau` beside `Combat.luau`, `src/client/EldoriaAttackDirection.client.luau`. Tests: `DirectionalMeleeCases`, `ComboCases`, `HitReactionCases`, `HitImpulseCases`, `DirectionalMobCases`,
`OrcSwordPoseCases`, `OrcBlockPoseCases`, `DirectionalClientCases`, `DirectionalPoseCases`, `ShieldStrikeCases`, `SwordGuardCases`, `SwingObserverCases`, `MovementPoseCases`, `DirectionalSwingCases`, `MovementBehaviourCases`,
`PortMovementCases`, `BlockRulesCases` and `HealingCases` in `tests/shared`.

## Race sword pose table

`src/shared/Eldoria/RaceSwordPoses.luau` maps a race id to its own sword clips, shield blocks and grip override. `MeleePoseDriver`, `WeaponGrips.raceOverride` and the block gate in `EldoriaMovementPose` read it. The Orc (data in `OrcSwordPoses`) and the Human (blocks without a shield only, no grip entry, data in `HumanSwordPoses`) have an entry today.
