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
  (irregular moss clumps and leaves), a beard of 16 tapered locks (9 plus 7) plus three plaited braids of different length with two barrel-shaped bone beads each: the middle braid hangs straight and is the longest, the outer two start at x +-0.36 and swing out and forward so they hang over the leaf rows beside it (60 percent or more of the bead faces visible from the front in standing and hold is a fail-closed check, it cannot prove that each braid reads; measured 68.3 percent, 41 of 60; the renders were looked at). Mouth, tusks
  and eyes stay free, face and arm paint (ochre, teal), a separate grey fur collar (`druid_collar`) and a leaf mantle (`druid_mantle`), three-tier shaggy fur shoulder caps (rows 5, 3 and 3: umber fur with light tips, dark under-layer, jagged hem tufts, and 9 tufts on the left and 8 on the right standing on the dome, none on the side facing the body) with
  leaves, a hide chest tunic with strap and bone toggles, spiral cloth wraps with straps, toggles and tabs on the arms and
  shins, a split hide skirt (long front panel with tongue hem to below the knee plus a dark under-layer, shorter back panel,
  open over the hips so bending works), hip yoke, belt with pouches, small skull and fetishes.
- Battle scar (`--scar`, owner-approved): a druid-local accessory style `druid_scar_<variant>` in its own slot `scar` (rank just above `facemark`, so it coexists with the face paint; it is not a shell, so it skips the shell poke checks), low tapered strips (material `OrcV_Scar`, one muted dusky red-brown tone that contrasts with the grey-green skin; width tapers to a thin point at both ends with slight wobble, 0.012 high; every probe ray lands on smooth skin, clear of the cheek bump) on free skin on the character's left (-X) face, clear of eyes, nose, mouth, tusks, rope band, paint bars and braids. Variants: `cheek` (diagonal slash on the side cheek, peak width 0.034, 8 rays), `claw` (three diagonal tapered lines of different length, peak width 0.03, 4 rays each), `temple` (cut at the temple below the rope band, peak width 0.03, 8 rays) and `none`. The default, `claw`, is the only variant in the committed .blend and spec (it was the most readable in the head close-ups). Another `--scar` value is a preview only: it runs the full QA, renders head views (front, three-quarter, side) to `assets/previews/characters-orc-druid-v1/scar-<variant>/` and returns before the .blend, spec or caps are touched; it does not need `--force`, and `--write-caps` with it is refused. With `--report-only` nothing is rendered. Triangles: none 29886, claw 29982, cheek 29950, temple 29950 (a strip costs 8n-4 for n rays; the rear-most leaf of the lowest mantle row was dropped to pay for them). A strip must stay thin and low (emb 0.012): a deep embedded body counts as invisible inner faces in the 25% visibility QA.
- Poses: standing, bent, hold and cast. In hold the right elbow is solved so the staff stands 6 degrees forward of vertical;
  the staff transform comes from the right-hand grip frame and the foot touches the ground.
- Staff: bark shaft with knots, root claws at the foot, five thick roots cradling the amber seed, orc skull, crossed bones,
  charm ring with feathers. Grip zone (|z| <= 0.13 m) is plain shaft with wraps; radius measured from the handle axis including
  wraps is 0.0214 m = 0.0765 studs, below the 0.108 stud grip channel of the hand.

## Limits

- Character 29982 of 30000 triangles with the default claw scar (29886 without a scar; cheek 29950, temple 29950); shells at most 1500 (largest 1472, the antlers; each shoulder cap shell now has 956 plus its tufts), body parts at most 2000 (largest 1920), at most 6 materials per mesh.
- Staff 4892 triangles (maxTris 5000). This exceeds the 3000 per weapon and 4000 accessory limits in
  `docs/WEAPON-ARSENAL.md`: the staff is not accessory-ready until it is reduced or the owner accepts the exception.
- QA: strict and druid specific; findings not in the capped tables fail the build. Accepted findings are listed in the spec
  under `qa` (cross overlaps, kit pokes, orc wrist half ball, inherited torso shoulder half ball). The caps are measured,
  every reason is specific to its row and a raised cap must say why (checked by the build and by the test). Same-style
  overlaps on different parts are capped too. The staff is checked against every piece except the gripping right hand in
  the hold and cast pose (fail-closed; currently no staff overlap).
- Weak: faceted low-poly look of the moss tufts, leaves and fur tiers; beard braids are thin and in the front view the outer two are partly hidden behind the beard locks and the collar rim, so only their lower part with the beads reads over the leaves (clear in the three-quarter view); the cap tufts are stiff triangular spikes on a still smooth dome, not fur;  the skirt and tunic are rigid shells (no cloth), so bent and cast poses show capped overlaps; blocky hero body; vertex colours only.
- Model catalog: `docs/MODEL-CATALOG.md` is generated from the specs and sidecars and `tests/model-catalog.test.mjs` fails when it is not current on this branch; run `node tools/model-catalog.mjs generate` after every spec or sidecar change and keep the regenerated file with that change.
