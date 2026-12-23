# FX kit brief: animated water, underwater and lava (draft, owner order 2026-12-22)

Status: brief only. The session start was refused because a scheduled job is active in the coordinator session. Start it from the desktop app, or ask the coordinator again once the review loop has ended.

## Owner orders
- Waterfalls need their own effect. The current ones are 100-190 translucent white foam slabs per fall and read as glass planks.
- Lava must flow, so everything needs animation.
- Diving: the view under water looks poor. Check what Roblox can do.

## Fire and smoke (owner question, 2026-12-23)
For the burnt villages: flames, embers, rising smoke and flickering light in small, medium and large sizes (`ParticleEmitter` with flipbook textures, `PointLight`, sound only from own or licensed sources). Attach to `FireAnchor_*` / `SmokeAnchor_*` markers on the burnt models. Client presentation only, distance culling and a cap on active emitters; fire damage is out of scope.

## Deliverables
1. **Waterfall prefab/module** (height, width, flow speed, tint): scrolling or flipbook water sheet, foam at the base, mist, splash particles, optional sound hook. Few parts per fall, one shared update loop, clients animate, server places once.
2. **River/stream surface helper** (flow direction along a spline for terrain-carved channels) and a calm pond variant. Prefer native Terrain water for the volume (Terrain.WaterColor, WaterTransparency, WaterReflectance, WaterWaveSize, WaterWaveSpeed) and add visual layers on top.
3. **Underwater experience** (client): detect that the camera is under water (Terrain voxel read at the camera position, throttled), then blend in underwater fog and tint (Atmosphere density/colour, ColorCorrection, light Blur), reduced visibility, light shafts/caustics via particles or a moving light texture, drifting particles/bubbles, muffled audio (AudioPlayer/AudioFader chain per the Roblox audio best practice), clean blend on entry/exit. Per-realm tint. Measure cost.
4. **Lava**: flowing surface (two emissive texture layers at different speeds, glow, point light, heat haze/embers/smoke), lava fall, pool/lake, crust cracks. Visual only; damage stays in server-validated TrapZone markers. Document the walkability decision.
5. **Per-realm presets**: Elves silver-teal moon water, Humans clear blue-green, Dwarves cold glacial/mineral, Orcs ash-black water and orange-red lava.
6. **Performance**: part/instance counts, frame cost before/after, distance-based enable/disable, streaming-friendly attributes.
7. **Collision**: all visuals non-collidable; hidden shore/wall proxies where needed.
8. **Docs and evidence**: `docs/FX-KIT.md` with usage per realm session, plus eye-height and bank-camera screenshots, and an underwater screenshot, from a disposable place.

## Rules
- Report in English, the owner is German. Read AGENTS.md, docs/maps/LORE-RULEBOOK.md, docs/maps/REALM-BUILD-NOTES-*.md first.
- Never publish. Uploads only with the owner's explicit yes in the session's own chat, test place only. Existing assets are updated in place (same id), new ones are registered in assets/catalog. Shared upload folder: `C:\Users\Anwender\Documents\EldoriaUpload` (new files only).
- Textures: generate procedurally or in Blender, no unlicensed images, record provenance.
- Realm Studio places belong to other sessions: do not click into their windows. Prototype in a disposable place and hand over via the coordinator.
- Lighting uses LightingStyle Realistic. Load list_roblox_skills and get_best_practices before building.
