---
name: eldoria-asset-workflow
description: Create, refine, render, validate and hand off Eldoria game-ready Blender assets and playable R15 weapon animations to Roblox Studio, using headless tools and official Studio MCP.
---
# Eldoria asset workflow
Read root AGENTS.md. Run `mise run doctor`. Use a unique lowercase asset ID and create `assets/specs/<id>.json` with category, description, dimensions and triangle budgets. The sample generator supports only demo-crate; create a dedicated generator for new assets or save an editable .blend with the exact ID under assets/source. Use upstream Blender skills for modeling, UVs, materials, animation and QA. `mise run assets run <script.py> [args]` executes a trusted script with Blender's embedded Python; it has filesystem access. Do not run downloaded scripts without review.

For an existing source run `mise run assets prepare <id>` (export, basic GLB validation, four previews). Inspect actual rendered images, including profile and rear view. If the scene requires a different camera/lighting rig, use the Blender rendering skill. Check detailed technical requirements independently. For a character, apply Roblox-specific rigging and animation requirements; this generic GLB path is primarily a static prop starting point. Read docs/ART-DIRECTION.md, docs/CHARACTER-DESIGN.md or docs/CREATURE-DESIGN.md as applicable.

For Studio handoff: discover official Studio MCP tools, list connected instances, select and verify the test place, retrieve rbx-import-asset via the skill tool, confirm upload and approved folder/scopes. Import/insert asset, verify and capture Studio screenshot, report asset ID and moderation state. Do not upload if permission or approval is missing. Manual local alternative: import GLB/FBX in Studio's 3D Importer. Never equate saving a place with publishing the game. Keep Rojo mappings untouched; preserve Eldoria-original.rbxl and use a disposable Studio place. Record catalog fields from docs/ASSET-PIPELINE.md.

Before handing off a model, check the "Model Definition of Done" in root AGENTS.md (catalogue: docs/MODEL-CATALOG.md, `node tools/model-catalog.mjs`).

## R15 weapon animation

Use this path for Eldoria's playable weapon animations. Resolve the equipped
item, mesh, Tool grip and hand attachments from the game's definitions and
the real character assembly. Use the R15 rig of each supported playable
body. Start with Human, Elf, Dwarf and Orc. Include other playable body
variants when their joints, dimensions or grips differ, and review armour
and cloth variants that can change visible clearance.

**Loot is usable across races.** A weapon's people or drop source describes
its origin. For each lootable item, test the same equipped item, action and
playback rate across the supported bodies. Track each item ID against every
body in the review. Record pickup and ownership, equip and holster, animation
fit and combat as separate results. A locally assembled review fixture can
verify animation playback. Pickup, inventory and real use require a
game-enabled test place and the regular server flow. Keep ownership, hit,
block, damage and combo eligibility server-authoritative.

1. Read `docs/ANIMATION-PIPELINE.md` and the current weapon review in
   `docs/UAL2-SWORD-R15-PROOF.md`. Pick one action and keep the baseline.
   Record the source licence and use the registered weapon dimensions.
2. Block out the ready pose, wind-up, contact and recovery on the actual
   rig. Mark intentional hand and foot contacts and the blade path. For a
   two-handed grip, fit the hips, chest, weapon path and both arms together.
   Use the same move timings across bodies and solve the fit per body.
3. Preview at normal speed and inspect the side and three-quarter views.
   Check the exported motion for both grips, planted-foot drift, joint
   continuity, and weapon clearance through the whole move. Check between
   keys where fast motion can hide contact. Measure the blade or axe head
   separately from intentional contact at the grip. Keep every comparison
   on the same measurement basis. Reject regressions and keep the baseline
   when a candidate fails.
4. Use the existing Eldoria R15 exporter and Studio sequence builder.
   Preserve existing combat marker contracts. For a blade trail, use the
   actual weapon path and the existing per-hit trail windows. Verify native
   playback on the actual models with identical framing and timing. Run
   hit, block, miss, interruption and chains through the normal controls
   where supported. Record offline measurements and native evidence
   separately. Apply the Studio publication and upload rules above.

### R15 combat effects

Use the existing animation markers and confirmed combat outcome. Plan a
readable anticipation, a blade-attached cue during the strike, a confirmed
impact and a short decay. Assign one restrained colour family to the swipe
and reserve the strongest contrast for impact. Derive trail attachments
from the equipped blade. Keep block feedback distinct and show no hit spark
for a miss or rejected action. Let a finished trail decay, and clear it on
cancellation or removal. Use server-owned outcomes and existing approved
audio cues. Keep the effect profile and its source close to the animation.

Record the baseline and candidate at matching timings and cameras on the
real R15 rigs. Review at full speed and at the marked moments. Change one
specific parameter after review and rerun the same evidence. Track quality
and viewport checks separately from native gameplay and observer tests.
Use the [free Story Method](https://flare.klerbuilds.com/guides/story-method/)
for staging and the [blade-tracking reference](https://youtu.be/yKWhr8zvkQg?t=77)
for the sweep. Use Roblox's existing Trail and feedback systems.
