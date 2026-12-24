# Orc druid and druid staff (Blender only)

Status: Blender only. The character has no GLB; a local git-ignored staff GLB exists (assets/export, from assets prepare). Both .blend files are saved uncompressed via a scanned temp file (tools/gen/druid_blend.py, fails on absolute personal paths or compressed files). Not exported, uploaded, imported, rig-fitted, animated or verified in Studio. Draft.

## Contents

| Asset | Generator | Spec | Source |
|---|---|---|---|
| Character `characters-orc-druid-v1` | `tools/gen/characters/orc_druid.py` | `assets/specs/characters-orc-druid-v1.json` | `assets/source/eldoria-characters-orc-druid-v1.blend` |
| Staff `eldoria-weapon-staff-orc-druid-v1` (arsenal O15 Totem staff) | `tools/gen/build_staff_orc_druid.py` | `assets/specs/eldoria-weapon-staff-orc-druid-v1.json` | `assets/source/eldoria-weapon-staff-orc-druid-v1.blend` |

Renders: `assets/previews/characters-orc-druid-v1/`, `assets/previews/eldoria-weapon-staff-orc-druid-v1/` (git-ignored; regenerate with the commands below, the render path must be absolute and inside `assets/previews/characters-orc-druid-v1`, e.g. `--render <repo>/assets/previews/characters-orc-druid-v1`).

## Run

From the repository root (both refuse to overwrite without `--force`):

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/build_staff_orc_druid.py -- --only eldoria-weapon-staff-orc-druid-v1 [--force] [--hash-only]
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/orc_druid.py -- [--force] [--no-render] [--quick] [--report-only] [--write-caps] [--scar none|cheek|claw|temple]
```

`--report-only` prints every QA finding and writes nothing (no renders, blend or spec). `--write-caps` rewrites `orc_druid_caps.json` and
`orc_druid_cross_ok.json` from the measured values (review the diff). Output is deterministic (same spec hash on two runs).

## Design

- Character: the shared hero orc body, head and hands (`hero_body.py`, `heroes.py`, `hands.py`, used as a library, unchanged).
  Druid garments are styles registered in `orc_druid.py`: a rope band hugging the skull with antlers growing from burrs on it
  (irregular moss clumps and leaves), a beard of 12 tapered locks (7 on the chin and jaw front, 5 shorter ones on the underside of the jaw) plus three plaited braids of different length with two barrel-shaped bone beads each. `druid_beard` is in `FIT_SKIP` (the displacement fit crumpled the locks into blunt stumps), so the locks keep their tapered points. Every lock and braid is rooted in the head: its root ring centre lies 0.05 studs inside the jaw skin, and it sweeps forward only as far as the chest needs. The braids start at x -0.30, 0.02 and 0.30, lie on the fur collar, the leaf row and the tunic. `druid_braid_gap_qa` fails the build when a braid ring below the free span between chin and collar is more than 0.09 studs from the nearest of tunic, collar and mantle, or when the free span is longer than 0.65 studs (standing and hold; measured: gap at most 0.078, mean 0.054 to 0.061, free span 0.52 to 0.61). `druid_seat_qa` checks every one of the 28 wrap tabs and 26 mantle leaves separately: its root half must cut into the surface it hangs on, and a missing piece is an error. `druid_beard_qa` fails the build when the strand count is not 12 locks, 3 braids, 6 beads and 9 tassels, when a strand root does not intersect the head, or when a bead or tassel does not touch its braid; a root without head surface stops the build (before, such locks were skipped silently and only 10 of the documented 16 existed). Measured per strand in the spec (`qa.beardStrands`, triangle pairs, maximum of the four poses): locks 10 to 19 and braids 12 each against the head; torso skin, collar and leaf row 0 for every strand. Bead visibility from the front in standing and hold is a fail-closed check at 60 percent, measured 93.3 percent (56 of 60); it cannot prove that each braid reads, the renders were looked at. Mouth, tusks
  and eyes stay free, face and arm paint (ochre, teal), a separate grey fur collar (`druid_collar`) and a leaf mantle (`druid_mantle`), three-tier shaggy fur shoulder caps (rows 5, 3 and 3: umber fur with light tips, dark under-layer, jagged hem tufts, and 9 tufts on the left and 8 on the right standing on the dome, none on the side facing the body) with
  leaves, a hide chest tunic with strap and bone toggles, spiral cloth wraps with straps, toggles and tabs on the arms and
  shins, a split hide skirt (long front panel with tongue hem to below the knee plus a dark under-layer, shorter back panel,
  open over the hips so bending works), hip yoke, belt with pouches, small skull and fetishes.
- Battle scar (`--scar`): V grooves cut into the skull skin of the head itself (owner feedback: the earlier raised strips looked like paint). `orc_druid.py` wraps the `elder` head builder at runtime; only the touched skull quads are re-triangulated, the floor is pushed inward, both ends taper to zero and there is no raised lip. The groove walls use one material (`OrcV_Scar`, dark red-brown, the head's sixth); mouth and floor edges are sharp and the surrounding skin keeps the smooth normals of the uncut skull as custom normals. Location: free skin on the character's left (-X) face, clear of eyes, tusks, rope band and paint. Depth is measured on the built head against the uncut skull and fails the build outside 0.02 to 0.035 studs (`qa.scarQa`; the variant is also in `recipes[0].scar`). Variants: `claw` (default, three lines, depth 0.029, 0.032 and 0.027, mouth 0.044, 0.049 and 0.043, at least 0.043 of skin between them), `cheek` (one diagonal, depth 0.032, mouth 0.053), `temple` (one line, depth 0.032, mouth 0.050) and `none` (head untouched). Another `--scar` value than the default is a preview only: full QA, head views to `assets/previews/characters-orc-druid-v1/scar-<variant>/`, then it returns before the .blend, spec or caps are touched; it does not need `--force`, and `--write-caps` with it is refused. With `--report-only` nothing is rendered. Triangles (head / character): none 1920 / 29786, claw 2000 / 29866, cheek 1962 / 29828, temple 1958 / 29824.
- Poses: standing, bent, hold and cast. In hold the right elbow is solved so the staff stands 6 degrees forward of vertical;
  the staff transform comes from the right-hand grip frame and the foot touches the ground.
- Staff: bark shaft with knots, root claws at the foot, five thick roots cradling the amber seed, orc skull, crossed bones,
  charm ring with feathers. Grip zone (|z| <= 0.13 m) is plain shaft with wraps; radius measured from the handle axis including
  wraps is 0.0214 m = 0.0765 studs, below the 0.108 stud grip channel of the hand.

## Refit to the changed orc body (2026-12-24)

- Body: hero_body.py orc row now has longer legs, a shorter torso (Y 0.838) and a higher shoulder joint; the body files are unchanged by the druid.
- Garments: the tunic has armholes (torso-local y above -0.20, 30 degrees either side of the arm azimuth); mantle leaf rows stay 20 degrees from the arc ends; forearm paint bands are mirrored onto the outer half of both arms and sit at y -0.36 and -0.18 (rings of the forearm, clear of the wrist ring); arm strap toggles sit on the outer side; the beard is unfitted and rooted in the jaw (see Design). The third forearm paint band was removed: before the refit the forearm had three bands (y -0.42, -0.30, -0.18, teal, ochre, teal), now two (y -0.36 teal, -0.18 ochre) because the forearm is shorter. Not every poke was fixed in geometry: caps remain (see Caps below), among them the pre-existing finding that head skull patches poke through the rope band (22 vertices, cap 22, unchanged since before the refit; the skull is not fitted to the band).
- Staff: gripZ 0.154 -> 0.194 (zBottom -0.974, zTop 0.567, same length 5.5 studs); skull group zs_sk 0.393, feathers 0.10 to 0.108 m. The hand span now lies inside the grip zone.
- Caps: the stale torso shoulder half-ball rows were removed. Of the 13 cross caps that the refit had raised against the caps before it (commit dec7ccce), 12 are back at or below the old value, by moving geometry and not by loosening or by dropping mesh rows (before the refit, after it, now): belt+robe 197, 213, 194; belt+wraps 8, 18, no contact; collar+wraps 42, 64, 24; collar+skin 34, 40, 32; robe+tunic 52, 78, 40; robe+wraps 89, 90, 77; robe+yoke 138, 152, 137; robe+skin 114, 122, 94; shoulders+skin 172, 178, 172; wraps 616, 642, 592; tunic+yoke 88, 90, 86; wraps+skin 196, 213, 194. One stays raised: belt+skin 76 to 77. The rows wraps+yoke (new in the refit), mantle+shoulders and mantle+skin are gone as well. All other caps are at or below the refit value; five layer caps were lowered to the measured value. Two layer rows in `orc_druid_caps.json` stay new, raised from 0: 5 jaw skin vertices inside the strand roots (the intended anchoring) and 16 vertices of the teal chin paint inside the front lock roots. Acceptance by the owner is pending.
- What was moved: collar and leaf row are flat on the chest and thinner and lower at the arc ends; skirt waist up to 0.22 studs lower at the front with the yoke front 0.055 studs longer over it (no thigh skin shows between them in standing, hold and cast, checked once with rays, not part of the build QA), hem 0.02 shorter; upper arm wrap ends at y -0.65 (was -0.70), wraps flatter on the side facing the body; lower fur tiers flatter towards the body and slightly wider outside; belt pouches and skull closer to the middle; shin tabs hang from the strap at half height; leaf rows 20 degrees (was 14) from the arc ends.

## Limits

- Character 29866 of 30000 triangles with the default claw scar (29786 without a scar; cheek 29828, temple 29824); shells at most 1500 (largest 1494, the beard, so no further lock fits; antlers 1472; each shoulder cap shell now has 956 plus its tufts), body parts at most 2000 (largest 2000: the head with the claw grooves, no reserve left), at most 6 materials per mesh.
- Staff 4892 triangles (maxTris 5000). This exceeds the 3000 per weapon and 4000 accessory limits in
  `docs/WEAPON-ARSENAL.md`: the staff is not accessory-ready until it is reduced or the owner accepts the exception.
- QA: strict and druid specific; findings not in the capped tables fail the build. Accepted findings are listed in the spec
  under `qa` (cross overlaps, kit pokes, orc wrist half ball). The caps are measured,
  every reason is specific to its row and a raised cap must say why (checked by the build and by the test; 1 cross cap is raised against dec7ccce, by 1 triangle pair, see the refit section). Same-style
  overlaps on different parts are capped too. The staff is checked against every piece except the gripping right hand in
  the hold and cast pose (fail-closed; currently no staff overlap).
- Weak: the tunic armholes leave torso side skin visible in raised-arm poses; the grip window is tight: hand span -0.368..0.458 against the zone +-0.464 studs (0.006 margin at the top); the scar grooves have straight low-poly outlines and one flat colour; a slight shading step remains where the middle claw and the temple line cross a skull edge; at game distance the depth is hard to see and the colour does most of the work; whether the custom normals survive a Roblox import is unchecked;
  faceted low-poly look of the moss tufts, leaves and fur tiers; the beard braids are thin and hang free for 0.52 to 0.61 studs between chin and collar; below it the braid axis runs about 0.08 to 0.17 studs in front of the tunic (0.3 before), no closer because the 0.082 stud beads must not touch collar and leaves; the lower ends of the chin paint disappear in the beard; the cap tufts are stiff triangular spikes on a still smooth dome, not fur;  the skirt and tunic are rigid shells (no cloth), so bent and cast poses show capped overlaps; blocky hero body; vertex colours only.
- Model catalog: `docs/MODEL-CATALOG.md` is generated from the specs and sidecars and `tests/model-catalog.test.mjs` fails when it is not current on this branch; run `node tools/model-catalog.mjs generate` after every spec or sidecar change and keep the regenerated file with that change.
