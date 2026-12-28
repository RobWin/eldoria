# Magic staff presentation: cast pose (BB-045 extension)

Status: IMPLEMENTED AS DATA, TUNED OFFLINE, NOT STUDIO-VERIFIED. The numbers come from an offline forward-kinematics
(FK) model in `tests/shared/WeaponGripCases.luau` (STAFF BLOCK), not from Studio. The repo owner tests the feel in
game. Real spell casting (costs, cooldowns, effects) belongs to BB-034 and ADR-0009 (#9, #34, #40) and is not built; a
Studio-only, visual-only cast preview exists (section "Cast preview").

## What exists

- `ElderStaff` (`src/shared/Eldoria/ItemData.luau`): Tool, `twoHanded = true`, `weaponType = "staff"`. The
  `weaponType` is presentation only: it selects the generic staff cast pose, the staff grip and the 0.15 s send delay.
- `WeaponGrips.byType.staff`: `gripPitchDeg = -84`, `gripPosX = 0`, `gripPosY = 0`, `gripPosZ = 1.5`. The server writes
  this grip for the prototype build (`makeToolInstance`, `EldoriaServer.server.luau` around lines 783-785, any item with a
  `weaponType`). Grip rule: `Handle = Hand * Rx(-90) * Grip^-1`; the shaft is vertical at -90 deg, -84 leans the
  head slightly forward.
- `MeleeAnimations.weapons.staff`: one step, `hitDelay = 0.15`, `duration = 0.5`, `procedural = true`,
  `resetAfter = 1.2`. `hitDelay == Hit` stays the single send authority; the server only validates the cooldown.
- `MeleePoseData.animations.staff = { staff_cast }`. Markers: TrailOn 0.09, Hit 0.15, TrailOff 0.3, End 0.5.
  Keyframes: neutral (0), raise (0.04), channel hold (0.09), release (0.15), settle (0.3), neutral (0.5). Keys used:
  LowerTorso, UpperTorso, Head, RightUpperArm, RightLowerArm, RightHand, LeftUpperArm, LeftLowerArm. Legs are not keyed.
  The pose is generic per `weaponType`; it is one-handed in the sense of the axe (left arm only keys balance poses,
  no IK on the shaft).
- `POSE_REV` is 3 and the staff is part of the pinned checksum (`tests/shared/MeleePathReportCases.luau`).

## Offline thresholds (declared before tuning, in the STAFF BLOCK)

- Ground: every shaft sample at least `0.3 + E` above the ground for a butt up to 2.25 studs behind the fist, and at least
  `0.1 + E` for a longer butt (two-step floor). The repo owner approved "a smaller ground margin for long butts"; the
  value 0.1 and the 2.25 limit are the agent's choice and still need owner confirmation. Ceiling: about butt 2.45 in the
  neutral hold; a longer butt needs another grip or neutral pose. The archmage (2.43 / 4.07) is the tightest shape, slack 0.031.
- Torso and thigh boxes at least `0.2 + E`, head box at least 0.5, arm boxes at least -0.3 (uncalibrated boxes).
- Cast intent: head elevation at least 75 deg from the raise key to TrailOn; at Hit elevation 20..45 deg and azimuth within
  25 deg of forward; head tip travel TrailOn to Hit at least 2 studs.
- Checked shapes (butt / head, studs from the fist): elder 2.21 / 3.79, elf 2.03 / 3.57, dwarf 2.35 / 2.65, archmage
  2.43 / 4.07, the prototype and generic lengths. The values hold at model scale 1 only.

## Not built and not verified

- Not verified in Studio at all (offline FK only). Lower legs and the left upper arm are not modelled in the FK model.
- A channel longer than 0.09 s (raise plus hold ends at TrailOn 0.09 because `hitDelay` is 0.15) and a persistent held
  stance are not built.
- No spell damage, mana, cost, cooldown or learning; the cast preview below only shows effects. If the clearance fails, change
  the pose or grip data, never the server.
- The code-mesh path for a staff model is unbuilt (see `WEAPON-ITEMS.md`).

## Cast preview (Studio only, visual only)

Status: implemented, Lune-tested with fakes, NOT run in Studio. It exists to look at the 13 spell visuals in the game.

- **Use**: the Studio test kit grants one `ElderStaff`. Equip it (it is two-handed: take a worn shield off first, the
  offhand blocks it), draw it, close all panels. `Q` casts the selected spell, `T` selects the next one and shows its
  name for 1.5 s. The first spell is `ember_lance`. The keys do nothing while a text box has the focus, a panel tagged
  `EldoriaCursorPanel` is visible, Alt is held or another item is in hand. Gamepad: D-pad up and right ([CONTROLS](CONTROLS.md)).
- **Switch**: `SpellCastConfig` (its own, not `BowConfig`), read by the server only and false outside Studio. A live
  server creates no remote folder, and the client script stays inert without it.
- **Server** (`EldoriaSpellCast.server.luau`, rules in `SpellCastRules`): remotes in their own folder
  `ReplicatedStorage.EldoriaSpellCast`, because the Port destroys unknown remotes in `SurvivorCoreRemotes`. A cast needs
  a catalogue id, a finite aim point inside the range of the spell (plus 10 studs for a moving caster), a loaded and
  living player, a staff of `SpellCastRules.STAFFS` in hand, no raised shield and no action lock, and 1.5 s since the last accepted
  cast. Then the players within 250 studs of the caster or the aim point (`Port.shotRecipients`) get caster, spell, aim
  point and a seed. The 1.5 s is a flood limit, not a cooldown decision. No damage, mana or item use.
- **Pose**: every client plays `staff_cast` through `MeleeAnimator:playRemote` on the shared joint writer; no
  `CombatSwing`, no sound. It ends when the Tool goes, on block, action lock, death, or when the character is removed.
  A spell with a clip of its own (below) plays that clip instead of `staff_cast`; every other spell keeps `staff_cast`.
- **Swing against cast**: the melee swing wins. A cast shown during a swing gets the effect but no pose. A left click
  during a cast pose lays the swing over it at once, and the server's swing counter then removes the cast pose. The cast
  pose never uses the weapon trail, so it cannot cut the trail of the swing.
- What each spell is aimed at: [FX-KIT.md](FX-KIT.md), "Cast preview".
- Tests: `tests/shared/SpellCastCases.luau`, `spell cast client` cases in `tests/shared/BowClientCases.luau`.
- Open in Studio: key handling, aim feel, effect start at the real staff tip, pose timing against the build-up of the
  effects, a second player. FR-022 and BB-034 stay open.

## Spell cast poses (per spell, procedural)

Status: implemented as data, tuned on the offline FK model, NOT seen in Studio. No Animation asset is uploaded.

- `SpellPoseData` (`src/shared/Eldoria/SpellPoseData.luau`): pure pose data in the format of `MeleePoseData`, played by
  `MeleePoseDriver` as weapon type `spellCast` (step = place of the spell in `SpellPoseData.ids`; `stepFor(spellId)`).
  `MeleePoseDriver.animation()` and `poseRev()` dispatch to it like to `DirectionalPoseData`. `MeleeAnimations.staff`,
  `MeleePoseData.staff`, `MeleeAnimator`, hit timing, server, remotes and cooldowns are not touched.
- `EldoriaSpellCast.client` passes the spell id of the broadcast to `playPose`; a spell without a clip would keep `staff_cast` (none of the 13 catalogue spells is left without one).
- `ember_lance` (1.2 s, `POSE_REV` 1; markers TrailOn 0.43, Hit 0.55 = the spell's windup, TrailOff 0.85, End 1.2):
  0 - 0.43 s the caster crouches a little, turns the torso back to the right (head keeps the target), draws the staff
  up behind the shoulder (head leans back past the vertical) and reaches out with the off hand; 0.43 - 0.55 s the torso
  drives forward in a step-like lunge, the arm thrusts and the staff head comes to point forward and up (about 25 deg)
  at the target, fastest at the release; 0.55 - 0.7 s recoil (body rocks back, the staff head kicks up), then a hold
  and a smooth recovery to the ready pose. Legs are not keyed; `LowerTorso` is skipped while walking (the torso, arm and
  head keys still read).
- The other 12 spells (`POSE_REV` 2, steps 2-13 in `SpellPoseData.ids`) are built from six family templates, each with a
  wind-up key (TrailOn = 0.6 x Hit) and a release key; Hit is exactly the end of the spell's first `SpellCatalog` phase,
  End = Hit + 0.6 s (at most 1.42 s; `grove_bloom` ends at 1.25 s so End plus fade-out fits 1.33 s). Families: thrust
  (`storm_thread` Hit 0.3, `light_thread` 0.4), sweep (`moon_crescent` 0.3), raise, both hands overhead (`shard_rain` 0.9,
  `leaf_wall` 0.9), plant, crouch and staff driven down (`thorn_grasp` 0.7, `rime_ring` 0.7), ward, off hand pushes out
  palm forward (`prism_ward` 0.6, `bark_mantle` 0.7), offering, arms opened and lifted (`dew_blessing` 0.5, `silver_pool`
  0.9, `grove_bloom` 0.8). Retimed and scaled per spell by an amplitude. Elbows and wrists bend on one axis only. Only the
  ember_lance pose has an offline FK check of the staff; the others are NOT checked against the staff or seen in Studio.
- Tests: `tests/shared/SpellPoseCases.luau` (clip rules, dispatch, staff direction and clearance on the offline model,
  per-frame pop guard, checksum pinned to `POSE_REV`), the `ember_lance` case in `tests/shared/BowClientCases.luau`.
- Open: how it looks and feels in Studio (crouch with unkeyed legs, lunge distance, wrist angle at the release, other
  race bodies, timing against the effect build-up at the staff tip).

## Owner decisions

1. Who owns mana, costs and cooldown of a cast? OPEN. Proposed: the shared ability model (ADR-0009, #9/#34, BB-034),
   never the animation data.
2. Cast channel time longer than about 0.09 s (needs `hitDelay > 0.15` or a new non-combo channel-then-release path
   plus server cooldown alignment). OPEN. Not built.
3. Persistent held stance (idle/walking with the staff upright; needs an idle layer, also relevant for #68). OPEN. Not built.
4. Hook `ElderStaff` to `weaponType = "staff"`: DECIDED by the repo owner (relayed by the coordinating session), together
   with the 0.15 s send delay. The 6.0-stud elder staff length is also an owner statement, as is a smaller ground margin
   for long butts (the value 0.1 is not).
5. One-handed or two-handed presentation: implemented one-handed although `ElderStaff` is `twoHanded`; implemented,
   owner confirmation open.
6. Optional melee bash as a second step: OPEN, not built (one step only).
7. Spell effects of real casts: OPEN (the visuals exist, see the preview above); the first-party candidate Arcane_amethyst_staff (GEAR-007,
   `ENVIRONMENT-SLICE-CATALOG.md`) is not wired.

## Next

Studio round in a scratch place by the owner; then the decisions above. The thresholds were fixed before the final tuning;
change the pose or the grip, not the thresholds, unless the owner says so.
