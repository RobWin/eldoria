# Human sorcerer kit (end-boss candidate): dark, gaunt old sorcerer

Kit id `characters-human-mage-v1`. Draft art from a generator, **nothing verified in Studio**. It is a clothing kit for the modular human body (`tools/gen/characters/human_body.py`), built like the bandit kit (`human_bandit.py`): 28 closed pieces (cloth and hair; 21 of the dark sorcerer plus the seven wizard pieces of slices 2a and 2b, see `docs/CASTER-KIT.md`), each an addon of one R15 host part, wrapped round the body mesh by ray casts. No Neon, no particles, no external mesh. The design is original: a soft draped cowl that slumps back (no battlements, no flat top, no point), charcoal robe, ash-grey cloak with wine-red lining, tarnished bone and dark iron trim, cold sickly glow accents, heavy angled white brows, a long narrow beard.

Files: generator `tools/gen/characters/human_mage.py`, source `assets/source/eldoria-characters-human-mage-v1.blend`, spec `assets/specs/characters-human-mage-v1.json`, previews `assets/previews/characters-human-mage-v1/` (ignored), FBX `assets/export/characters-human-mage-v1/` (ignored).

## Pieces (triangles)

Everything is fitted, measured and QA'd on body type `tall` (12,940 body tris with the plain head since the rounder #261 body; it was 11,068). The other male body types run the same gates since the caster kit slice (see `docs/CASTER-KIT.md`): thin passes, reference, lean, strong and short fail. Round 5 replaced the battlemented hood with a soft cowl and added one loose ash over-sleeve per arm.

| Piece | Host | Tris |
| --- | --- | --- |
| Robe_Torso | UpperTorso | 808 |
| Cloak | UpperTorso | 1,176 |
| Robe_Skirt | LowerTorso | 912 |
| Belt_Sash | LowerTorso | 312 |
| Cowl_Hood | Head | 830 |
| Beard_Long | Head | 508 |
| Moustache | Head | 60 |
| Brows_White | Head | 72 |
| Hair_Sides | Head | 88 |
| Sleeve_Upper_Left | LeftUpperArm | 408 |
| Sleeve_Over_Left | LeftUpperArm | 316 |
| Sleeve_Drape_Left | LeftLowerArm | 544 |
| Robe_Under_Upper_Left | LeftUpperLeg | 288 |
| Robe_Under_Lower_Left | LeftLowerLeg | 312 |
| Slipper_Left | LeftFoot | 100 |
| Sleeve_Upper_Right | RightUpperArm | 408 |
| Sleeve_Over_Right | RightUpperArm | 316 |
| Sleeve_Drape_Right | RightLowerArm | 544 |
| Robe_Under_Upper_Right | RightUpperLeg | 288 |
| Robe_Under_Lower_Right | RightLowerLeg | 312 |
| Slipper_Right | RightFoot | 100 |
| Hat_Wizard (2b) | Head | 1,248 |
| Robe_Plain_Torso (2b) | UpperTorso | 1,280 |
| Robe_Plain_Skirt (2b, 2d) | LowerTorso | 1,736 |
| Sleeve_Bell_Left / Right (2b) | LeftLowerArm / RightLowerArm | 800 each |
| Under_Plain_Left / Right (2b) | LeftLowerLeg / RightLowerLeg | 336 each |

The 28 meshes sum to 15,238 triangles, but no loadout wears them all. Slice 2b raised the mage budget from 8,800 to 9,200; the deeper folds ("Falten vertiefen") raised it to 9,700, and slice 2d (narrower and lower front opening, +156 skirt triangles) raises it to **9,800** (4,000 per piece, character 24,000, assembled 22,732): the heaviest valid WORN loadout is simple-long, pointed hat, sash at 9,792 (robe-long with cloak, pointed hat, sash 9,120; with the cowl 8,702); the simple-robe loadouts are 8,232 to 9,792. The QA runs the assembled gates for every valid loadout (24) instead of wearing all pieces at once.

Ledger: before round 5 the mage was 8,588 of 8,800. The two over-sleeves cost 632; paid by the cloak (1,624 to 1,176: the shoulder window without cloth) and the hood (900 to 830). Mage pieces **8,702** (budget 8,800, 98 headroom, each <= 4,000), body 12,940 + pieces = **21,642** assembled. The character budget was raised from 20,000 to **24,000** (the human kit limit `maxTriangles` of the people manifest) because the #261 body grew by 1,872 triangles; the mage piece budget was 8,800 then (raised to 9,200 in slice 2b) and each piece 4,000. Right cuff: the right `Sleeve_Drape` now ends higher (`CUFF_Y` Right -0.46 instead of -0.54 forearm studs, its tail starts 0.04 above it) so the front view of the staff hand is not covered by cloth in the cast pose (it was 8 percent, gate 7); the mesh hash changed with it. Sleeve_Drape = loose forearm tube (elbow to wrist, hand free) plus a rigid cuff tail at the outer-back side below the hand. There is no pouch, tome or amulet. Slice 2a: `Sleeve_Bell` is the wide open bell sleeve of the simple robe (it is not worn with the drape sleeve), `Hat_Wizard` a pointed grey hat; both are options of the caster kit.

## Look and palette

Materials (all `Mage_*`, RGB in the spec): Charcoal robe (46,40,38), Soot under-robe and slippers, Ash cloak (108,108,104), Wine lining and hems (96,26,38), Bone trim (164,154,130), Iron circlet and buckle (metallic), Glow (168,238,196) and Rune (96,214,150) as cold glow accents (belt jewel, skirt runes), white and silver hair. Skin tone `aged` = RGB 150/134/122 (greyer and darker than before). The hood is a soft draped cowl: it hangs from the neck with generous cloth at the back, tapers gently into a rounded crown that slumps backwards (fold ridges and a crease across the back), with no battlements, flat plate or point; the face opening is a smooth arch cut node by node with a wine lining; a thin iron circlet with three small bone spikes sits over the brow. The shoulders are the cowl-cape yoke (open shoulder window without cloth) plus one loose ash over-sleeve per arm on the UpperArm host (open on the torso side, bell hem with torn tongues). The beard is long, narrow and pointed; the brows are heavy, white-grey and angled.

Silhouette numbers (standing, metres, in the spec `silhouette`): height 1.788 (hood top to soles), crown width 0.137 in the top 4 cm (gate: at least 0.12), hood width 0.276 at 10 cm below the top, hood maximum 0.311, hood outline step 0.036 m per 2 cm (gate 0.05), face opening edge slope 0.91 (gate 1.3; largest height change between edge vertices 0.053 m), shoulder block (cloak, robe, upper sleeves, over-sleeves) 0.881 wide, aspect height / shoulder width 2.03, skirt 0.521 wide, cloak shoulder step 0.027 m per 2 cm (gate 0.05). The over-sleeves widen the shoulders; the earlier 0.72 m / aspect 2.57 are obsolete.

## Staff poses (tall body, archmage staff v1 numbers, grip 0.68 m above the foot)

The staff is carried, not planted (floating foot is a listed weakness). Gates: foot not below ground, staff (shaft + orb) at least 0.02 m from head/hood/beard/hair, wrist <= 30 degrees.

| Pose | Foot height m | Tilt deg | Wrist deg | Head gap m |
| --- | --- | --- | --- | --- |
| neutral | 0.139 | 11.2 | 28 | 0.211 |
| hold | 0.271 | 0.0 | 10 | 0.234 |
| cast | 0.531 | 55.8 | -30 | 0.527 |

With the pointed hat in the nod the smallest staff gap to the head set (hat, hair, beard, brows) over all loadouts is 0.157 m on tall and 0.131 m on thin (0.211 m with the cowl alone, older measurement); the table above is the dark sorcerer loadout.

Mesh hash and QA numbers are in the spec (`meshSha256`, `clearance`, `handCoverByCloth`).

## Frames and staff attachment

Piece frame: host reference part frame, studs, Roblox axes (front -Z), placement by the body kit's addon rule (see spec `placement`). Staff generators build Z-up in metres with the origin at the grip. In the showcase the staff is placed Blender-side with the grip frame `cf["RightHand"] * translate((RightGripAttachment - hand centre) * scale) * rotX(-90)`, converted by `orc.blender_matrix` (0.28 m per stud). Staff +Z then points along the hand's -Z; the arm must be raised about 90 degrees in total for it to stand upright (see the staff poses table; the neutral pose carries it with shoulder 6, elbow 45, wrist 28). In the neutral pose it points forward, which is what the rig frame gives. Staff geometry comes from `--staff`, e.g. `assets/source/eldoria-weapon-staff-human-archmage-v1.blend` (that file is on another branch, commit 52aaa5d; the previews here use it extracted from there; placeholder 1.82 m cylinder without it). The staff is a separate asset; in Studio it should be a Tool/weld at `RightGripAttachment`, not part of the kit.

## Regenerate

```
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/human_mage.py --
```
refuses to overwrite an existing `.blend` (move your own scratch copy away first). Previews only (never writes the kit; also the head close-ups `head-closeups.png`, `--heads` renders only those): add `--showcase --pieces-sheet --staff <archmage staff .blend> --render assets/previews/characters-human-mage-v1`. FBX (vertex colours from material colours, `tools/gen/export_vertex_colors.py`): `--export assets/export/characters-human-mage-v1`. `--hash-only` builds and prints the mesh hash. Determinism: two separate builds gave the same mesh hash `75fcdbfa0d9fc9e96357d3318a2fa5fb337f696ce8936d07b483d9da675a3ca8` (it was `fbe53d69967c584d20cdba81f35566d92bc69b0c855c6950f24245aa286d0415` before the five wizard pieces) (also in the spec); the hash covers geometry, material names and the RGB/metal/roughness of every material used, so a palette change changes it.

QA in the generator (`--hash-only` runs it without writing): per-piece mesh checks, tri budgets, materials only `Mage_*`; bare-skin ray coverage of torso, hips, arms and legs in six poses (standing, relaxed, bent, carry, hold, cast): 0 bare rays; vertex clearance (0 vertices inside other closed shells): the cloak against robe, sleeves, over-sleeves, skirt, belt and hood (neutral) and against the sleeves in carry, hold and cast, the beard against robe, hood, belt and cloak in neutral, a head nod of 8 degrees (Neck -8,0,0) and a turn of 20 degrees, the side hair against robe, cloak and hood, the drape sleeves against the under-robe, skirt, belt and cloak in five poses; the white brows against all 50 brown brow faces of the plain head: 0 uncovered; the staff (gap to head, hood, beard, hair at least 0.02 m, foot not below ground, wrist <= 30 degrees); hand visibility (front and front-outer views of both hands at most 7 percent hidden by cloth in carry, hold and cast); two-way contact proof (vertices inside the other shell in both directions plus BVHTree triangle overlap, 0 everywhere): each over-sleeve against Cloak, Cowl_Hood, Hair_Sides, Beard_Long, Robe_Torso and its Sleeve_Upper in neutral, relaxed, bent, carry, hold and cast; the hood against the cloak in neutral, nod and turn; face visibility (share of the eye and cheek band faces visible from the front, 30 degrees left and right and 15 degrees above, in neutral, nod and turn, hood/cloak/hair/beard as blockers: gates 80, 75, 75, 65 percent; measured 71 to 88 percent, the beard hides the lower cheeks); crown width (no point), hood outline step, face opening edge slope and cloak shoulder step; hem above the soles (0.0676 m). Previews: contact-sheet.png (neutral, hold, cast with staff and relaxed without; front, side, back, three-quarter; 16 views, written only when all four poses were rendered), head-closeups.png (front, side, three-quarter, nod, turn).

## Boss scale

Not built. `assemble` has no uniform scale. A boss is the assembled character plus the staff scaled uniformly in Studio (for example 1.4x). Hitbox, welds, joint offsets and animation rates at that scale are unverified.

## Not verified

Studio import and welding of every piece, body-type scaling in Studio, fit in real animations (walk, run, jump, attack), the boss scale, how Roblox reads the FBX vertex colours (glow is only a bright colour), staff attachment in a real Tool, Roblox limits and moderation.

## Weaknesses

- Wizard pieces (slice 2b, still weak: folds visible as soft shading on the back skirt, the front apron still smoother (less so since 2e), a small low arch-topped opening, a dark strip in it, 24 degree profile bend at the waist; see the generator KNOWN_WEAKNESSES). Older 2a text: the hat is a rigid shell with a single dent and a smooth bend (no felt folds, no drooping tip fabric), the simple robe is the long robe's cut without trim and so reads as a plain tube, the bell sleeve is a faceted funnel (12 columns) that does not fold, and the brim is rigid on the Head part (clear only in the checked nod 8 and turn 20 degrees). The brim sits above the white brows, so the hat adds no shadow on the face in the model; the Studio look under lighting is unchecked.
- Contact-proof note: the over-sleeve/hood contact checks use a 3-ray 2-of-3 majority vote (`inside_vote`) plus BVH face overlap; the older clearance checks still use the single-ray inside test.

- Rigid cloth on rigid parts: robe skirt, cloak and sleeve tails do not deform. Runs, jumps and arm raises beyond the checked poses (neutral carry, hold, cast, bent, relaxed) clip; the cloak clears the sleeves only in those poses.
- The staff is carried, never planted: its foot floats 0.14 m (neutral), 0.27 m (hold) and 0.53 m (cast) above the ground, because the grip is 0.68 m above the foot and a straight tall-body arm holds it at 0.64 m. A grip about 0.85 m above the foot is a follow-up on the staff asset (not done). The wrist is bent up to 30 degrees. The staff metrics (foot, orb) use the measured numbers of the archmage staff v1, whose .blend is on another branch (commit 52aaa5d), not on this one; the previews use that staff extracted from the commit.
- The sleeve cuff tails are rigid on the forearm: they hang below the wrist only with the arm down; with a raised arm they point away along the forearm and read as a flat paddle-like flap. The outer view of the hand is partly hidden by the tail (about 20 to 40 percent of visible hand vertices); front and front-outer views are gated.
- Fitted on 'tall'; thin passes the same gates, reference/lean (beard vertices inside the cloak or the raised sleeve cap in neutral, nod or turn; reference also a cloak vertex in carry), strong (beard and over-sleeve against the cloak, cloak ledge) and short (staff foot below the ground, one beard vertex in the sleeve cap) fail; the simple robe adds Sleeve_Bell errors on reference (sash, carry), strong (skirt, sash) and short (skirt, sash), and a hem failure on short (0.0186 m, all 6 simple loadouts; strong 0.0188 m on robe-long only); the raised shoulder cap (pinched apex) and the still rigid, collar-like cloak are the weakest looks, see the weaknesses in the spec; see `characters-human-casters-v1` `qa`. The shoulder block (about 0.88 m with the over-sleeves) is wider than the body alone: a narrower shoulder line needs a narrower body type or smaller over-sleeves, so the tall narrow read comes from the cowl, the narrow skirt and the long beard; the torso is not really hollow and 'imposing' still depends on the Studio boss scale.
- Shoulders: the over-sleeves are a petal on the outer shoulder and upper arm, not a full sleeve. Part of the charcoal sleeve still shows from the front, because a wider reach swings into the robe in cast and bent (face-overlap gate). They read as a winged shoulder cape. The charcoal Sleeve_Upper itself overlaps Robe_Torso at the shoulder (not gated; tall standing, left sleeve: 7 sleeve vertices inside the robe, 12 robe vertices inside the sleeve, 121 crossing triangle pairs; before the seam fix 10, 11 and 115). The torn hem is a faceted column sawtooth.
- The hood is a soft cowl with a slumped crown; from the side it can still read as a tall cap, and from the back it is a straight-walled column with a rounded top (helmet-like), and its top cap is a faceted lens. Contact sheet and head close-ups were judged by eye only.
- No fat-body variants (belly pokes through the robe); slippers are plain closed shells (skin may poke through the toes; the skin-coverage QA does not test feet).
- The beard, moustache, brows and side hair are rigid pieces on the Head part: clear of the robe only up to a head nod of 8 degrees and a turn of 20 degrees (checked). The face is the plain body head (no wrinkles, no sunken cheeks); age and gauntness come from the brows, the grey skin tone and the beard only.
- Faceted shells (12 to 36 columns): smooth shading only softens it. Colours are by material only; the exported FBX carries them as vertex colours, which are not verified in Studio.
- The staff gold rings and blue orb of the PR #255 staff clash with the dark palette of this kit (staff recolour not done); the staff foot floats above the ground in every pose.

## Shoulder-top seam (found and fixed 2026-12-23)

Top-down rays (`shoulder_top_sample`, step 0.02 studs, window = skin within 0.6 studs of the top of UpperTorso and both UpperArms, neck column excluded) showed a bare-skin slit of about 1.4 x 5.6 cm per side at the shoulder tops (|x| 0.78 to 0.84 studs, y about 4.6), on every body and every outer, hat and belt variant: standing 70, relaxed 11, bent 19, carry 35, hold 36, cast 3 bare rays on tall. Cause: the upper arm skin dome peaks about 0.12 studs off the arm axis, towards the torso, but the Sleeve_Upper cap closed on the axis below it, and the Robe_Torso yoke ends at x about 0.83. Fix (geometry only, `DomeWrap` and `fit_dome` in `human_mage.py`): the three top rows of Sleeve_Upper are raised until the inner surface clears the skin below by 0.006 studs (5 x 5 samples per cell, rows only go up) and are offset along the profile normal, so the cap keeps its thickness. Same grid, so the triangle count is unchanged (pieces 8,702 of 8,800, character 21,642). Result: 0 bare rays in all six poses on tall and thin (and on reference, lean, strong, short, which still fail other gates); the lowest cloth above the skin over the dome is 0.022 studs, so the cloth is not just grazing. A 0.02 lift also closed the seam but put a nodding beard vertex inside the right sleeve, so it was not used. Robe_Torso and Sleeve_Upper overlap as before (see the shoulders note above), the cap just moved up. PR #253's branch has the older geometry and this defect.

## Caster kit

`human_mage.py` also writes `assets/specs/characters-human-casters-v1.json` and has `--recipes FILE --render DIR`; the pieces are reused as options of a seeded composer, see `docs/CASTER-KIT.md`. The one extra mesh is `Mage_Beard_LongMoustache` (beard and moustache merged, exported to `casters/`, not part of the 28 pieces).

## Wizard pieces (slice 2b, reworked from 2a)

Slice 2b to 2e (flowing robe, bell sleeves, `Under_Plain` shin band, felt hat; 2c deeper folds; 2d shaded folds and a narrower, lower front opening; 2e arch-topped opening and front shading): tall and thin pass all 24 loadouts; mesh hash `75fcdbfa0d9fc9e96357d3318a2fa5fb337f696ce8936d07b483d9da675a3ca8` (includes the hand-set normals). New gates: waist seam radial step <= 2 mm (1.6 tall, 1.4 thin), hand-set normal angle at the seam <= 1 degree (0), seam profile angle recorded only (24.1 tall, 23.4 thin; the 2a robe is about 8 degrees; it does not discriminate, so it does not gate), skirt folds per band (Fourier amplitude upper >= 7.5 mm, mid >= 15 mm, lower >= 21.5 mm after "Falten vertiefen" on 40 columns; measured tall 10.3 / 21.3 / 28.6, thin 8.6 / 17.8 / 23.9; the slice-2b robe (4.3 / 7.5 / 9.3 tall, 4.1 / 6.9 / 8.5 thin) fails these; the fold count is recorded only), hem >= 0.0268 m (thin 0.026775 with the robe-long, passes by rounding; the simple robe's exact hem is 0.062614 tall and 0.045614 thin, not lowered by the deeper folds), bare pelvis and thigh rays from the front on a 5 mm grid = 0 (also over the long robe's loadouts), skirt vs legs/under-robe in the five straight-leg poses (bent recorded), sash vs skirt and torso, bell vs skirt in relaxed and carry. The 2a robe fails the seam step (9.6 mm) and the fold amplitude (3.4 mm in every band). Hand cover max 3.4 percent (tall), 3.9 (thin). Slice 2d: the front opening is 4 columns wide (PL_SLIT_K 2, was 10) and starts 8 closed rows under the seam (was 5), so the black thighs are covered; the skirt shading normals follow a surface with 5 times deeper folds below the sash (geometry unchanged; seam rows keep their normals, normal angle 0), gated as the RMS angle between adjacent-column normals at the three band heights: back upper >= 30, mid >= 48, lower >= 50, front mid >= 44, lower >= 48 degrees (measured 34.6 / 54.6 / 56.7 back, 49.3 / 54.1 front; the 2c robe measured 17.9 / 24.4 / 23.9 back, 21.7 / 25.7 front and fails; the metric is body-independent, it comes from the shared description). Only Robe_Plain_Skirt changed against 2c (1,580 to 1,736 triangles); the torso, bells, Under_Plain and all cowl and archmage pieces are bit-identical. The front apron folds stay damped (85 percent) down to 0.9 studs under the seam: with 35 percent the sash tails cut the skirt (26 face overlaps). Slice 2e (only Robe_Plain_Skirt changed again, still 1,736 triangles, same 4-column cut): the visible top edge of the opening (row 2) is an arch, centre at y -1.20, corners at -1.40 (2d: -1.30 to -1.42 uneven), rise of the centre over the corners 61.6 mm tall and 56.0 mm thin (gate >= 40 mm and a monotonic fall; 2d: 5.4 and 4.9 mm, red), 5 mm ray probe over the whole opening (standing) allows Under_Plain and the skirt inner back only: 0 forbidden, 0 missed on tall and thin (red on tall with the centre at -1.04, not on thin); the front shading uses up to 4 times the geometric fold amplitude from 0.24 studs under the seam, gated as `front_centre` (row 4) >= 50 degrees (2e 58.6, 2d 40.1, red). Geometry of the front folds is unchanged (damping 85 percent). Recorded weakness: the closed front can be pushed through by the legs when walking or bending the knee (only five straight-leg poses are gated).

Slice 2a text follows (superseded where it differs):

An original grey old wizard, not a copy of any film costume: a tall pointed hat with a wide soft brim, a plain long robe, wide bell sleeves, the existing white beard. Measured before the brim width was fixed: the nearest cloth to the brim is the cloak collar, 4.1 cm away on tall and 5.2 cm on thin in neutral and turn (8.2 and 7.9 cm in the nod), the hair 1.5 cm, so the brim (0.576 m wide with the 2a hat, 0.61 m with the 2b hat on tall, gate 0.70 m) is limited by the face-visibility gates rather than by the shoulders. A first hat (flat front brim, fuller back brim) clipped the cloak by 2 vertices and failed the face gates (62 percent from 15 degrees above in the nod, 75 percent from the left in the turn); the back brim is narrower and higher and the front brim turned up. The crown-width gate (no point) is cowl-only. Bell sleeves (2b): hand cover at most 3.4 percent in the gated front and front-outer views on tall and 3.9 on thin (gate 7; 2a measured 0); skirt errors occur in all 6 simple loadouts on strong (also without a sash) and the sash adds errors on strong and short; lean has no bell errors; reference has 6 (Sleeve_Bell_Right against Belt_Sash, carry); short has bell errors in the skirt (relaxed) and the sash (carry); see the spec. Look limits are in the weaknesses below and in `docs/CASTER-KIT.md`.

## Open follow-ups

Studio import test and boss-scale test; fat variants; animated cape (separate parts); a dedicated boss staff with spell origin; recolours (dye remap like the bandits) for adept/apprentice variants.
