# Human archmage kit (boss candidate): old, wise man

Kit id `characters-human-mage-v1`. Draft art from a generator, **nothing verified in Studio**. It is a clothing kit for the modular human body (`tools/gen/characters/human_body.py`), built like the bandit kit (`human_bandit.py`): 21 closed shells (cloth and hair), each an addon of one R15 host part, wrapped round the body mesh by ray casts. No Neon, no particles, no external mesh.

Files: generator `tools/gen/characters/human_mage.py`, source `assets/source/eldoria-characters-human-mage-v1.blend`, spec `assets/specs/characters-human-mage-v1.json`, previews `assets/previews/characters-human-mage-v1/` (ignored), FBX `assets/export/characters-human-mage-v1/` (ignored).

## Pieces (triangles)

Look: an old wise man. The plain (bald) body head wears the skin tone `aged` (added by this kit, `Human_Skin_Aged`, sRGB 214/172/146), long white beard, moustache, bushy white brows (they fully cover the plain head's brown ones, QA-checked) and white hair at the temples under a hood cut back at the sides. One flowing cloak (with a soft standing collar) replaced the old mantle, cape, collar and amulet. Palette: midnight blue and deep violet cloth, gold trim, ivory under-layer, bright cyan-white vertex colours only for the gems and rune trim.

| Piece | Host | Tris |
| --- | --- | --- |
| Robe_Torso (ivory V placket) | UpperTorso | 808 |
| Cloak (30 columns, 8 fold ridges, soft standing collar tallest behind the head, rounded shoulders over the torso and the shoulder joint, falls behind and outside the arms to the ankles, uneven wavy hem, front open with edges sweeping back, one colour, no trim) | UpperTorso | 1,360 |
| Robe_Skirt (outer robe, front slit from the belt down) | LowerTorso | 912 |
| Belt_Sash (buckle, two tails) | LowerTorso | 472 |
| Pouch_Right | LowerTorso | 136 |
| Tome_Left (hanging on a chain, glowing rune) | LowerTorso | 106 |
| Cowl_Hood (hood up, pointed, brow gem and gold circlet, arched face opening with a thin violet cloth edge, shows jaw and beard) | Head | 890 |
| Beard_Long (white/silver, to the upper chest, hangs forward of it) | Head | 508 |
| Moustache | Head | 60 |
| Brows_White | Head | 60 |
| Hair_Sides (temples and ears) | Head | 88 |
| Sleeve_Upper_L/R | Upper arms | 408 each |
| Sleeve_Bell_L/R (wide bell, ivory lining) | Lower arms | 592 each |
| Robe_Under_Upper_L/R, Robe_Under_Lower_L/R (inner robe) | Legs | 288 / 312 each |
| Slipper_L/R | Feet | 100 each |

Total mage pieces **8,800** (budget 8,800 = at the limit, each piece <= 4,000). Body 11,172 (plain head) + pieces = **19,972** assembled (budget 20,000). The old Collar_High (358 tris) went into the cloak's fold columns. The robe covers the legs with the inner-robe tubes (they bend with the legs); the outer skirt is open at the front so the legs can bend (checked in `orc.BENT_POSE`: hips 45, knees -80).

## Frames and staff attachment

Piece frame: host reference part frame, studs, Roblox axes (front -Z), placement by the body kit's addon rule (see spec `placement`). Staff generators build Z-up in metres with the origin at the grip. In the showcase the staff is placed Blender-side with the grip frame `cf["RightHand"] * translate((RightGripAttachment - hand centre) * scale) * rotX(-90)`, converted by `orc.blender_matrix` (0.28 m per stud). Staff +Z then points along the hand's -Z; the arm must be raised about 90 degrees in total for it to stand upright (pose `hold`: shoulder 25, elbow 55, wrist 10). In the neutral pose it points forward, which is what the rig frame gives. Staff geometry comes from `--staff`, e.g. `assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend` (placeholder 1.7 m cylinder without it). The staff is a separate asset; in Studio it should be a Tool/weld at `RightGripAttachment`, not part of the kit.

## Regenerate

```
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/human_mage.py --
```
refuses to overwrite an existing `.blend`. Previews only (never writes the kit; also the head close-ups `head-closeups.png`, `--heads` renders only those): add `--showcase --pieces-sheet --staff assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend --render assets/previews/characters-human-mage-v1`. FBX (vertex colours from material colours, `tools/gen/export_vertex_colors.py`): `--export assets/export/characters-human-mage-v1`. `--hash-only` builds and prints the mesh hash. Determinism: two builds gave the same mesh hash `3c3e1b8f92c447bd0c12d07bea068ab05ea55ae9e4b01cd7d8edba4374016d25` (also in the spec).

QA in the generator: per-piece mesh checks, tri budgets, materials only `Mage_*`, bare-skin ray coverage of torso, hips, arms, legs (standing and bent): 0 bare rays; vertex clearance (0 vertices inside other closed shells): the cloak against the robe, sleeves, skirt, belt, tome, pouch and hood (neutral) and against the sleeves in the `hold` pose, the beard against robe, hood, belt and cloak in the neutral pose, a head nod of 8 degrees (Neck -8,0,0) and a turn of 20 degrees; the white brows against all 50 brown brow faces of the plain head: 0 uncovered. Previews: full body neutral/bent/hold in `contact-sheet.png`, head close-ups (front, side, three-quarter, nod, turn) in `head-closeups.png`.

## Boss scale

Not built. `assemble` has no uniform scale. A boss is the assembled character plus the staff scaled uniformly in Studio (for example 1.4x). Hitbox, welds, joint offsets and animation rates at that scale are unverified.

## Not verified

Studio import and welding of every piece, body-type scaling in Studio, fit in real animations (walk, run, jump, attack), the boss scale, how Roblox reads the FBX vertex colours (glow is only a bright colour), staff attachment in a real Tool, Roblox limits and moderation.

## Weaknesses

- Rigid cloth: skirt and cloak do not deform. The cloak clears the sleeves in the neutral and `hold` poses (QA); an arm raised further (more than the hold pose) or swung backward goes through it; shins swinging back more than in the bent pose touch the back of the skirt.
- Under-robe leg tubes are separate parts: in a wide stride they show between the skirt edges (intended open-robe look).
- No fat-body variants (belly pokes through); slippers are plain shells.
- Low-poly faceted shells (12 to 24 columns); the proportions are the stubby R15 body, so "imposing" depends on the 1.4x boss scale and the hood point.
- Ivory chest placket is stair-stepped, and the beard hides it and the V trim.
- The beard (and hair, brows) are rigid on the Head: clear of the robe only up to a nod of 8 and a turn of 20 degrees; it hangs forward of the chest so it reads as a swinging beard in side view. The face is the plain head (no wrinkles).
- The cloak (30 columns, 8 fold ridges, one colour, no trim) reads as flowing cloth from the back and side. It is still the stiffest from the front and three-quarter: the sleeve caps (x to 1.8, y to 0.76 against a neck ring of r 0.8) force a gentle shoulder line, so the shoulders look like a rounded capelet or soft pauldron rather than a slope over the arms. Below the shoulders it falls only behind and outside the arms (the bell sleeves occupy the front sides), so the front is open to the hem. Folds are faceted at 30 columns. Judged by render only; not seen in Studio.
- The hood's face opening is a stepped arch (cells, 5 per side) with a thin violet cloth edge; with the gold circlet it still reads somewhat like a cap or helmet from the front. The beard hides the chest trim.

## Open follow-ups

Studio import test and boss-scale test; fat variants; animated cape (separate parts); a dedicated boss staff with spell origin; recolours (dye remap like the bandits) for adept/apprentice variants.
