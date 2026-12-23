---
id: BB-073
type: building-block
title: Client FX kit (fire, smoke, water, lava, underwater)
status: draft
created: 2026-12-23
updated: 2026-12-23
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-068-client-weather-and-mood-applier]]", "[[BB-010-client-weather-effects]]"]
tags: ["building-block","world","client-presentation","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]", "[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]", "[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]"]
uses: ["[[BB-005-studio-owned-world-and-runtime-objects]]", "[[BB-068-client-weather-and-mood-applier]]", "[[BB-071-place-roles-and-realm-run-entry]]"]
location: "src/shared/Eldoria/FxDefs.luau; src/shared/Eldoria/FxLogic.luau; src/client/EldoriaFx.client.luau; src/client/Fx/FxCommon.luau; src/client/Fx/FireSmoke.luau; src/client/Fx/FlowSheet.luau; src/client/Fx/Underwater.luau; src/client/UnderwaterState.luau; tools/studio/fx-anchor-place.luau; tools/studio/fx-demo-scene.luau; tools/studio/fx-measure.luau; tools/gen/fx_textures.py; tests/shared/FxCases.luau; src/shared/Eldoria/SpellFxDefs.luau; src/shared/Eldoria/SpellFxLogic.luau; src/client/SpellFx.luau; tests/shared/SpellFxCases.luau; docs/FX-KIT.md"
state: current
superseded-by:
---

# Client FX kit (fire, smoke, water, lava, underwater)

## Purpose / Responsibility

Client-only presentation of fire, smoke, waterfalls, rivers, lava and an optional underwater look ([[FR-002-explore-connected-fantasy-regions]], [[QR-006-support-accessible-multiplayer-performance]]; issues #138, #140, #144 in docs/FX-KIT.md). The world carries invisible markers tagged `EldoriaFx` whose names start with one of six prefixes (`FireAnchor_`, `SmokeAnchor_`, `WaterfallAnchor_`, `RiverAnchor_`, `LavaAnchor_`, `LavaFallAnchor_`); size comes from the attribute `FxSize`, a name segment `_S_`/`_M_`/`_L_` or defaults to Medium. One shared 4 Hz loop selects the nearest markers per category inside a budget with enter/exit hysteresis; effect instances (one anchored invisible part each, with emitters, a PointLight or Beams with native `TextureSpeed`) exist only for selected markers, live under one local folder and are destroyed when culled. One Heartbeat connection flickers lights only while lit effects exist. Reduced motion (`GuiService.ReducedMotionEnabled`) removes the flicker and lowers rates and flow speed. All data (presets, per-realm tints, underwater looks, budgets, texture ids, sound hooks) is in `FxDefs`; the rules (marker names, selection, flicker, underwater depth test, blend stepping, spec-anchor conversion) are pure in `FxLogic`. Everything is non-collidable, so walkability is decided by the backing part or terrain, and lava damage stays in server TrapZone markers. The server never reads or writes any of it.

The underwater module is OFF by default: it only watches the workspace attribute `EldoriaFxUnderwater` and, when it is true, reads `Terrain:ReadVoxelChannels` at the camera voxel at 10 Hz and blends client-made ColorCorrection and Blur effects, bubbles, `SoundService.AmbientReverb` and the Atmosphere Color/Decay (all saved and restored) plus a fog overlay that [[BB-068-client-weather-and-mood-applier]] lerps in through the optional `deps.overlay`. The small module `UnderwaterState` carries alpha and fog between the underwater module, the applier root and the rain emitter, which is suppressed while submerged.

## Interfaces

Staff spell visuals (not marker driven): `SpellFx` (client ModuleScript, nothing runs on require) offers `playCharge(source, element)`, `playProjectile(from, to, element, onArrive?)`, `playImpact(position, element)`, `playAura(center, radius, element)`, `stopAll()` and `tipPosition(tool)`; each play returns `{ stop, isActive }`. Data (four elements arcane/fire/frost/nature, budgets, lifetimes, cull distances, reduced-motion scales; built-in sprites only) is in `SpellFxDefs`, the rules (element fallback, sanitising, flight, cull hysteresis, oldest-eviction budget) are pure in `SpellFxLogic`. Effects live in their own folder `EldoriaSpellFxLocal` with one Heartbeat connection only while active. Presentation only: no damage, hit detection, mana, cooldown, remote or input; no gameplay caller exists yet, so [[FR-022-learn-select-and-cast-spells]] and [[BB-034-ranged-combat-magic-and-ability-lifecycle]] stay open.

Discovery only through the CollectionService tag (`GetTagged` plus added/removed signals, so streaming works); a marker is a BasePart or an Attachment. Flow markers define length, width and direction by their CFrame and Size (see docs/FX-KIT.md). `EldoriaFx.client.luau` is the client composition root; `FireSmoke` and `FlowSheet` are effect factories (`create(ctx, info)` returning a handle with `destroy`), `Underwater.start(ctx)` returns `{ stop }`. Studio tools (not shipped): `fx-anchor-place` (marker placement from spec anchors with a per-model yaw, dry run first), `fx-demo-scene` (disposable place only), `fx-measure` (frame time and instance counts). `fx_textures.py` generates tileable textures (water and lava ids are used in FxDefs).

## Quality / Performance

Lune tests (`FxCases`): data validation including negative cases, marker parsing and sizes, nearest-N selection with hysteresis and deterministic ties, bounded smooth flicker, voxel depth test, alpha stepping, anchor conversion with yaw, the UnderwaterState singleton and source guards (pure modules, one Heartbeat site in the root, part flags, tag-only discovery, attribute gate). `WeatherApplierCases` cover the overlay (absent, nil, alpha 0, malformed, mutate-then-throw = identical output; alpha 1 = overlay values). Budgets per category cap active effects and distance; no markers means nothing is created and nothing runs per frame. One playtest in a disposable place gave screenshots and a capped frame time (docs/FX-KIT.md); uncapped cost and streaming are not measured.

## Open issues

Tried only in a disposable place. Water and lava sheets use own uploaded textures (assets/catalog/roblox-asset-ids.md). Not checked: direction of `TextureSpeed`, streaming, reduced motion, real anchor placement; the other effects use built-in sprites. Not yet done: caustics, light shafts, heat haze, lava crust cracks, a pond variant, spline rivers, shore proxies, real audio muffling, own sounds, realm Terrain water colours (values only documented). A Lighting override named `OrcsRegionMood` (issue #144) is not in repository source and may overlap with the underwater and weather writers; check it in Studio before enabling the underwater switch in the Orcs realm.
