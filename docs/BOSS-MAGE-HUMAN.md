# Human sorcerer kit (end-boss candidate): dark, gaunt old sorcerer

Kit id `characters-human-mage-v1`. Draft art from a generator, **nothing verified in Studio**. It is a clothing kit for the modular human body (`tools/gen/characters/human_body.py`), built like the bandit kit (`human_bandit.py`): 19 closed pieces (cloth and hair), each an addon of one R15 host part, wrapped round the body mesh by ray casts. No Neon, no particles, no external mesh. The design is original: a tall dark hood with a notched crown (no point), charcoal robe, ash-grey cloak with wine-red lining, tarnished bone and dark iron trim, cold sickly glow accents, heavy angled white brows, a long narrow beard.

Files: generator `tools/gen/characters/human_mage.py`, source `assets/source/eldoria-characters-human-mage-v1.blend`, spec `assets/specs/characters-human-mage-v1.json`, previews `assets/previews/characters-human-mage-v1/` (ignored), FBX `assets/export/characters-human-mage-v1/` (ignored).

## Pieces (triangles)

Everything is fitted, measured and QA'd on body type `tall` (11,068 body tris with the plain head). Worker A fitted the kit (narrow cut, drape sleeves, front cloth panels); worker B made the sorcerer look (hood, palette, face, shoulders, skirt).

| Piece | Host | Tris |
| --- | --- | --- |
| Robe_Torso | UpperTorso | 808 |
| Cloak | UpperTorso | 1,624 |
| Robe_Skirt | LowerTorso | 912 |
| Belt_Sash | LowerTorso | 312 |
| Cowl_Hood | Head | 900 |
| Beard_Long | Head | 508 |
| Moustache | Head | 60 |
| Brows_White | Head | 72 |
| Hair_Sides | Head | 88 |
| Sleeve_Upper_Left | LeftUpperArm | 408 |
| Sleeve_Drape_Left | LeftLowerArm | 544 |
| Robe_Under_Upper_Left | LeftUpperLeg | 288 |
| Robe_Under_Lower_Left | LeftLowerLeg | 312 |
| Slipper_Left | LeftFoot | 100 |
| Sleeve_Upper_Right | RightUpperArm | 408 |
| Sleeve_Drape_Right | RightLowerArm | 544 |
| Robe_Under_Upper_Right | RightUpperLeg | 288 |
| Robe_Under_Lower_Right | RightLowerLeg | 312 |
| Slipper_Right | RightFoot | 100 |

Mage pieces **8,588** (budget 8,800, each <= 4,000), body 11,068 + pieces = **19,656** assembled (budget 20,000; both limits unchanged). Sleeve_Drape = loose forearm tube (elbow to wrist, hand free) plus a rigid cuff tail at the outer-back side below the hand. There is no pouch, tome, amulet or bell sleeve.

## Look and palette

Materials (all `Mage_*`, RGB in the spec): Charcoal robe (46,40,38), Soot under-robe and slippers, Ash cloak (108,108,104), Wine lining and hems (96,26,38), Bone trim (164,154,130), Iron circlet and buckle (metallic), Glow (168,238,196) and Rune (96,214,150) as cold glow accents (belt jewel, skirt runes), white and silver hair. Skin tone `aged` = RGB 150/134/122 (greyer and darker than before). The hood is a straight-walled cowl that narrows by about a third towards the top, with a five-tooth notched crown, a flat top plate and a wine lining; a thin iron circlet with three small bone spikes sits over the brow. The face opening is a stepped arch; the beard is long, narrow and pointed; the brows are heavy, white-grey and angled (inner end low).

Silhouette numbers (standing, metres, in the spec `silhouette`): height 1.858 (hood top to soles), crown width 0.205 in the top 3 cm (gate: at least 0.12; a point would be a few cm), hood width 0.200 at 10 cm below the top, hood maximum 0.308, shoulder block (cloak, robe, upper sleeves) 0.723 wide, aspect height / shoulder width 2.57, skirt 0.521 wide (was 0.603), cloak shoulder step at most 0.027 m per 2 cm (gate 0.05). The shoulder block cannot get narrower than the body's own arms.

## Staff poses (tall body, archmage staff v1 numbers, grip 0.68 m above the foot)

The staff is carried, not planted (floating foot is a listed weakness). Gates: foot not below ground, staff (shaft + orb) at least 0.02 m from head/hood/beard/hair, wrist <= 30 degrees.

| Pose | Foot height m | Tilt deg | Wrist deg | Head gap m |
| --- | --- | --- | --- | --- |
| neutral | 0.139 | 11.2 | 28 | 0.211 |
| hold | 0.271 | 0.0 | 10 | 0.234 |
| cast | 0.531 | 55.8 | -30 | 0.527 |

Mesh hash and QA numbers are in the spec (`meshSha256`, `clearance`, `handCoverByCloth`).

## Frames and staff attachment

Piece frame: host reference part frame, studs, Roblox axes (front -Z), placement by the body kit's addon rule (see spec `placement`). Staff generators build Z-up in metres with the origin at the grip. In the showcase the staff is placed Blender-side with the grip frame `cf["RightHand"] * translate((RightGripAttachment - hand centre) * scale) * rotX(-90)`, converted by `orc.blender_matrix` (0.28 m per stud). Staff +Z then points along the hand's -Z; the arm must be raised about 90 degrees in total for it to stand upright (see the staff poses table; the neutral pose carries it with shoulder 6, elbow 45, wrist 28). In the neutral pose it points forward, which is what the rig frame gives. Staff geometry comes from `--staff`, e.g. `assets/source/eldoria-weapon-staff-human-archmage-v1.blend` (that file is on another branch, commit 52aaa5d; the previews here use it extracted from there; placeholder 1.7 m cylinder without it). The staff is a separate asset; in Studio it should be a Tool/weld at `RightGripAttachment`, not part of the kit.

## Regenerate

```
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/human_mage.py --
```
refuses to overwrite an existing `.blend` (move your own scratch copy away first). Previews only (never writes the kit; also the head close-ups `head-closeups.png`, `--heads` renders only those): add `--showcase --pieces-sheet --staff <archmage staff .blend> --render assets/previews/characters-human-mage-v1`. FBX (vertex colours from material colours, `tools/gen/export_vertex_colors.py`): `--export assets/export/characters-human-mage-v1`. `--hash-only` builds and prints the mesh hash. Determinism: two separate builds gave the same mesh hash `15fe95d40edc5ee9a935987123368ceed8f89d2aea7fd2ead417fd5db39731fb` (also in the spec); the hash covers geometry, material names and the RGB/metal/roughness of every material used, so a palette change changes it.

QA in the generator (`--hash-only` runs it without writing): per-piece mesh checks, tri budgets, materials only `Mage_*`; bare-skin ray coverage of torso, hips, arms and legs in six poses (standing, relaxed, bent, carry, hold, cast): 0 bare rays; vertex clearance (0 vertices inside other closed shells): the cloak against robe, sleeves, skirt, belt and hood (neutral) and against the sleeves in carry, hold and cast, the beard against robe, hood, belt and cloak in neutral, a head nod of 8 degrees (Neck -8,0,0) and a turn of 20 degrees, the side hair against robe, cloak and hood, the drape sleeves against the under-robe, skirt, belt and cloak in five poses; the white brows against all 50 brown brow faces of the plain head: 0 uncovered; the staff (gap to head, hood, beard, hair at least 0.02 m, foot not below ground, wrist <= 30 degrees); hand visibility (front and front-outer views of both hands at most 7 percent hidden by cloth in carry, hold and cast); face visibility (share of the eye and cheek band faces visible from the front, 30 degrees left and right and 15 degrees above, in neutral, nod and turn, hood/cloak/hair/beard as blockers: gates 80, 75, 75, 65 percent; measured 71 to 88 percent, the beard hides the lower cheeks); crown width (no point) and cloak shoulder step; hem above the soles (0.0676 m). Previews: contact-sheet.png (neutral, hold, cast; front, side, back, three-quarter), head-closeups.png (front, side, three-quarter, nod, turn).

## Boss scale

Not built. `assemble` has no uniform scale. A boss is the assembled character plus the staff scaled uniformly in Studio (for example 1.4x). Hitbox, welds, joint offsets and animation rates at that scale are unverified.

## Not verified

Studio import and welding of every piece, body-type scaling in Studio, fit in real animations (walk, run, jump, attack), the boss scale, how Roblox reads the FBX vertex colours (glow is only a bright colour), staff attachment in a real Tool, Roblox limits and moderation.

## Weaknesses

- Rigid cloth on rigid parts: robe skirt, cloak and sleeve tails do not deform. Runs, jumps and arm raises beyond the checked poses (neutral carry, hold, cast, bent, relaxed) clip; the cloak clears the sleeves only in those poses.
- The staff is carried, never planted: its foot floats 0.14 m (neutral), 0.27 m (hold) and 0.53 m (cast) above the ground, because the grip is 0.68 m above the foot and a straight tall-body arm holds it at 0.64 m. A grip about 0.85 m above the foot is a follow-up on the staff asset (not done). The wrist is bent up to 30 degrees. The staff metrics (foot, orb) use the measured numbers of the archmage staff v1, whose .blend is on another branch (commit 52aaa5d), not on this one; the previews use that staff extracted from the commit.
- The sleeve cuff tails are rigid on the forearm: they hang below the wrist only with the arm down; with a raised arm they point away along the forearm and read as a flat paddle-like flap. The outer view of the hand is partly hidden by the tail (about 20 to 40 percent of visible hand vertices); front and front-outer views are gated.
- Only the body type 'tall' is fitted and measured. The shoulder block is as wide as the body's arms (about 0.72 m with the cloak): a narrower shoulder line needs a narrower body type, so the tall narrow read comes from the hood, the narrow skirt and the long beard; the torso is not really hollow and 'imposing' still depends on the Studio boss scale.
- The cloak shoulder is a thin cap with a torn edge over the sleeve top: no flat slab (steepest step 0.03 m per 2 cm is gated), but a short vertical cut remains where it ends over the upper arm, and it cannot hang lower because the arms move through it in the hold and cast poses. The torn hem is a column sawtooth (faceted).
- The hood is a straight-walled tall cowl with a notched crown: from the side it reads as a crown or a rook, not as a soft hood; its top plate and the wine lining show between the teeth. The face opening is a stepped visor-like arch (face gate: at least 80 percent of the eye and cheek band visible from the front, the beard hides the rest).
- No fat-body variants (belly pokes through the robe); slippers are plain closed shells (skin may poke through the toes; the skin-coverage QA does not test feet).
- The beard, moustache, brows and side hair are rigid pieces on the Head part: clear of the robe only up to a head nod of 8 degrees and a turn of 20 degrees (checked). The face is the plain body head (no wrinkles, no sunken cheeks); age and gauntness come from the brows, the grey skin tone and the beard only.
- Faceted shells (12 to 36 columns): smooth shading only softens it. Colours are by material only; the exported FBX carries them as vertex colours, which are not verified in Studio.
- The staff asset keeps its own gold rings and a blue orb; they do not match the bone/iron and cold-glow palette of the kit (staff recolour not done).

## Open follow-ups

Studio import test and boss-scale test; fat variants; animated cape (separate parts); a dedicated boss staff with spell origin; recolours (dye remap like the bandits) for adept/apprentice variants.
