# Human archmage kit (boss candidate)

Kit id `characters-human-mage-v1`. Draft art from a generator, **nothing verified in Studio**. It is a clothing kit for the modular human body (`tools/gen/characters/human_body.py`), built like the bandit kit (`human_bandit.py`): 20 closed cloth shells, each an addon of one R15 host part, wrapped round the body mesh by ray casts. No Neon, no particles, no external mesh.

Files: generator `tools/gen/characters/human_mage.py`, source `assets/source/eldoria-characters-human-mage-v1.blend`, spec `assets/specs/characters-human-mage-v1.json`, previews `assets/previews/characters-human-mage-v1/` (ignored), FBX `assets/export/characters-human-mage-v1/` (ignored).

## Pieces (triangles)

Palette: midnight blue and deep violet cloth, gold trim, ivory under-layer, bright cyan-white vertex colours only for the gems and rune trim.

| Piece | Host | Tris |
| --- | --- | --- |
| Robe_Torso (ivory V placket) | UpperTorso | 808 |
| Collar_High (stand-up, tallest behind the head) | UpperTorso | 358 |
| Mantle (flat shoulder cape, open front) | UpperTorso | 758 |
| Cape_Back (hangs to the hips) | UpperTorso | 712 |
| Amulet (chain, glow gem) | UpperTorso | 222 |
| Robe_Skirt (outer robe, front slit from the belt down) | LowerTorso | 912 |
| Belt_Sash (buckle, two tails) | LowerTorso | 472 |
| Pouch_Right | LowerTorso | 136 |
| Tome_Left (hanging on a chain, glowing rune) | LowerTorso | 106 |
| Cowl_Hood (hood up, pointed, brow gem) | Head | 866 |
| Sleeve_Upper_L/R | Upper arms | 408 each |
| Sleeve_Bell_L/R (wide bell, ivory lining) | Lower arms | 592 each |
| Robe_Under_Upper_L/R, Robe_Under_Lower_L/R (inner robe) | Legs | 288 / 312 each |
| Slipper_L/R | Feet | 100 each |

Total mage pieces **8,750** (budget 8,800, each piece <= 4,000). Body 11,172 (plain head) + pieces = **19,922** assembled (budget 20,000). The robe covers the legs with the inner-robe tubes (they bend with the legs); the outer skirt is open at the front so the legs can bend (checked in `orc.BENT_POSE`: hips 45, knees -80).

## Frames and staff attachment

Piece frame: host reference part frame, studs, Roblox axes (front -Z), placement by the body kit's addon rule (see spec `placement`). Staff generators build Z-up in metres with the origin at the grip. In the showcase the staff is placed Blender-side with the grip frame `cf["RightHand"] * translate((RightGripAttachment - hand centre) * scale) * rotX(-90)`, converted by `orc.blender_matrix` (0.28 m per stud). Staff +Z then points along the hand's -Z; the arm must be raised about 90 degrees in total for it to stand upright (pose `hold`: shoulder 25, elbow 55, wrist 10). In the neutral pose it points forward, which is what the rig frame gives. Staff geometry comes from `--staff`, e.g. `assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend` (placeholder 1.7 m cylinder without it). The staff is a separate asset; in Studio it should be a Tool/weld at `RightGripAttachment`, not part of the kit.

## Regenerate

```
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/human_mage.py --
```
refuses to overwrite an existing `.blend`. Previews only (never writes the kit): add `--showcase --pieces-sheet --staff assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend --render assets/previews/characters-human-mage-v1`. FBX (vertex colours from material colours, `tools/gen/export_vertex_colors.py`): `--export assets/export/characters-human-mage-v1`. `--hash-only` builds and prints the mesh hash. Determinism: two builds gave the same mesh hash `eaf691f254ee545a2e6ad8f3f439d90b38d5399c0329bae0d270bfe4e12805a6` (also in the spec).

QA in the generator: per-piece mesh checks, tri budgets, materials only `Mage_*`, and bare-skin ray coverage of torso, hips, arms, legs (standing and bent): 0 bare rays in both poses.

## Boss scale

Not built. `assemble` has no uniform scale. A boss is the assembled character plus the staff scaled uniformly in Studio (for example 1.4x). Hitbox, welds, joint offsets and animation rates at that scale are unverified.

## Not verified

Studio import and welding of every piece, body-type scaling in Studio, fit in real animations (walk, run, jump, attack), the boss scale, how Roblox reads the FBX vertex colours (glow is only a bright colour), staff attachment in a real Tool, Roblox limits and moderation.

## Weaknesses

- Rigid cloth: skirt, mantle and cape do not deform. A raised arm goes through the mantle; shins swinging back more than in the bent pose touch the back of the skirt.
- Under-robe leg tubes are separate parts: in a wide stride they show between the skirt edges (intended open-robe look).
- No fat-body variants (belly pokes through); no hair or beard piece; slippers are plain shells.
- Low-poly faceted shells (12 to 24 columns); the proportions are the stubby R15 body, so "imposing" depends on the 1.4x boss scale and the hood point.
- Ivory chest placket is stair-stepped.

## Open follow-ups

Studio import test and boss-scale test; hair/beard piece; fat variants; animated cape (separate parts); a dedicated boss staff with spell origin; recolours (dye remap like the bandits) for adept/apprentice variants.
