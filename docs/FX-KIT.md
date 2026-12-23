# FX kit: fire, smoke, water, lava and underwater (client presentation)

Status: built, Lune-tested and tried in a disposable Studio place. Not tried in a realm place, with streaming,
with reduced motion or on real burnt models.

Evidence (2026-12-23, playtest of `fx-demo-scene` in a disposable local place, not a realm):
[fire and smoke](evidence/fx-kit/fire-smoke.jpg), [waterfall](evidence/fx-kit/waterfall.jpg),
[lava and river](evidence/fx-kit/lava-river.jpg), [underwater](evidence/fx-kit/underwater.jpg).
Frame time at Studio's 60 FPS cap, 10 s each: with the effects 16.67 ms average / 18.87 ms worst, markers untagged
16.67 / 18.56 ms (5 lights, 51 beams of an earlier strip version, 20 emitters, 10 parts). The cap hides any headroom cost; uncapped CPU/GPU cost
is NOT measured. Underwater fog, tint, blur, reverb and the restore on switch-off were checked with an Atmosphere.

## Mapping

- Requirements: FR-002 (explore connected fantasy regions) and QR-006 (accessible multiplayer performance); see
  [REQUIREMENTS-TRACEABILITY](REQUIREMENTS-TRACEABILITY.md). Frame budget QR-017 is not measured for this kit.
- Decisions: DR-004 / ADR-0006 (data-driven content, stable IDs), DR-006 / ADR-0008 (engine scheduling, bounded work),
  ADR-0011 (presentation applier). No new framework and no new state owner: the kit adds presentation only and extends
  the existing weather applier through one optional dependency.
- Building blocks: BB-073 (this kit), BB-068 (WeatherApplier, gained `deps.overlay`), BB-010 (rain emitter, suppressed
  under water). Typed page: `sys42/spec/wiki/building-blocks/BB-073-client-fx-kit-fire-water-lava-underwater.md`.
- Issues: [#138](https://github.com/RobWin/eldoria/issues/138), [#140](https://github.com/RobWin/eldoria/issues/140),
  [#144](https://github.com/RobWin/eldoria/issues/144). They are not yet rows in the traceability table; add them with
  the implementation-plan comment links when those comments exist.
- Reuse decision: native Roblox only (ParticleEmitter, Beam with `TextureSpeed`, PointLight, CollectionService,
  ColorCorrection/Blur, `Terrain:ReadVoxelChannels`). No dependency was added.

## Files

| File | Role |
|---|---|
| `src/shared/Eldoria/FxDefs.luau` | Pure data and `validate()`: presets, tints, underwater looks, budgets, texture ids, sound hooks |
| `src/shared/Eldoria/FxLogic.luau` | Pure rules: marker names, sizes, selection with hysteresis, flicker, underwater depth test, alpha stepping, anchor conversion |
| `src/client/EldoriaFx.client.luau` | Client composition root: tag discovery, the 4 Hz selection loop, the folder, the flicker connection |
| `src/client/Fx/FireSmoke.luau`, `FlowSheet.luau`, `Underwater.luau`, `FxCommon.luau` | Effect factories, underwater look, shared part/emitter factories |
| `src/client/UnderwaterState.luau` | Alpha and fog shared by the underwater module, the applier root and the rain emitter |
| `tools/studio/fx-anchor-place.luau`, `fx-demo-scene.luau`, `fx-measure.luau` | Studio helpers (not shipped, not mapped by Rojo) |
| `tools/gen/fx_textures.py`, `assets/textures/fx/` | Procedural tileable textures (uploaded, ids in `assets/catalog/roblox-asset-ids.md`) |
| `tests/shared/FxCases.luau`, `tests/shared/WeatherApplierCases.luau` | Lune tests |

## Using it in a realm session

1. Put the code into the place with Rojo as usual (client scripts land in StarterPlayerScripts, shared modules in
   `ReplicatedStorage.Eldoria`). The kit starts on its own; without markers it creates nothing and runs nothing per frame.
2. Place invisible marker parts (or Attachments) and tag them `EldoriaFx` (CollectionService tag editor, or
   `tools/studio/fx-anchor-place.luau`). The name decides the category (see below). Mark them non-collidable.
3. The realm comes from `PlaceConfig.realmOf(game.PlaceId)` (Humans, Elves, Dwarves, Orcs). The hub and every unknown
   place (an unsaved Studio file) use the Humans look.
4. To try the underwater look set the workspace attribute `EldoriaFxUnderwater = true` (it is not set anywhere by
   default). To switch it off set it to false or remove it: everything is restored at once.
5. Disposable-place check: run `tools/studio/fx-demo-scene.luau` (refuses unless `game.PlaceId == 0`), press Play,
   use the camera positions listed in that file, run `tools/studio/fx-measure.luau` in the client command bar.

## Marker convention

Only these six prefixes make a tagged part an FX marker (`LootAnchor_*` and everything else is ignored; a tagged part
with another name logs one warning and is ignored):

| Prefix | Category | Effect |
|---|---|---|
| `FireAnchor_` | Fire | flames, embers, rising smoke, flickering PointLight |
| `SmokeAnchor_` | Smoke | rising smoke only |
| `WaterfallAnchor_` | Waterfall | vertical sheet (3 beam layers), foam, mist and splash at the base |
| `RiverAnchor_` | River | flat flowing sheet (2 beam layers) |
| `LavaAnchor_` | LavaSurface | flat glowing sheet, glow light, embers, smoke |
| `LavaFallAnchor_` | LavaFall | vertical lava sheet, glow light, embers, smoke, splash |

Size: attribute `FxSize` (`Small`, `Medium`, `Large`, or `S`, `M`, `L`) wins; else a whole name segment `_S_`, `_M_` or
`_L_` after the prefix (`FireAnchor_L_03`, `SmokeAnchor_barn_S`); else Medium. Size selects the Fire and Smoke preset
(rates, light range and brightness, distance). Flow categories ignore it.

Markers are static: to change the name, size or position of one at runtime, remove and re-add the tag. A marker may be
an Attachment (position and orientation from `WorldCFrame`, a default 8 x 8 x 16 extent) or a BasePart.

### Flow markers: CFrame and Size define length, width and direction

- River and LavaAnchor: width = `Size.X`, length = `Size.Z`, flow direction = the part's `LookVector` (-Z). The ribbon
  lies on the top face (`Size.Y / 2` above the centre). A pitched part gives a sloped river.
- Waterfall and LavaFall: width = `Size.X`, height = `Size.Y`; the fall always runs straight down. Only the yaw of the
  CFrame counts (the sheet faces the horizontal `LookVector`). The CFrame position is the centre of the fall; foam,
  mist, splash and glow sit `Size.Y / 2` below it.
- Flow speed and texture tile length are data per layer in `FxDefs` (`textureSpeed`, `textureLength`). A negative
  speed reverses the flow. Which sign points downstream was not judged (stills only).

## Presets per realm (values live in `FxDefs`)

| Realm | Water | Lava | Underwater |
|---|---|---|---|
| Humans (and hub) | clear blue-green | orange | blue-green fog, density 0.62 |
| Elves | silver-teal, lighter | orange | pale teal, density 0.55 |
| Dwarves | cold glacial, mineral blue | orange | cold blue-grey, density 0.66 |
| Orcs | ash-black, near opaque | orange-red, darker edges | murky grey-black, density 0.78 |

Terrain water colours per realm (`FxDefs.terrainWater`: WaterColor, WaterTransparency, WaterReflectance) are documented
values only. Nothing in the client kit writes any Terrain property; apply them in the realm Studio place if wanted.

## Budgets and performance

| Category | Max active | Max distance (studs) | Hysteresis |
|---|---|---|---|
| Fire | 10 | 90 / 140 / 200 (S / M / L) | 15 |
| Smoke | 8 | 140 / 200 / 280 (S / M / L) | 20 |
| Waterfall | 4 | 420 | 40 |
| River | 6 | 260 | 30 |
| LavaSurface | 4 | 260 | 30 |
| LavaFall | 3 | 360 | 40 |

- One shared selection loop at 4 Hz picks the nearest markers per category inside their maximum distance. A new effect
  is created inside the distance; an existing one is kept until distance plus hysteresis and ranks that much nearer, so
  two similar distances do not swap every tick. Ties break by marker key (deterministic).
- An effect is one anchored invisible part (plus attachments) with its emitters, light or beams, parented to one local
  folder `workspace.EldoriaFxLocal` (not replicated). It is destroyed when culled; the folder goes with the last one.
- Flow motion is the Beam's native `TextureSpeed`: no per-frame UV or CFrame work. Sheets fade at both ends.
- A single Heartbeat connection flickers lights (fires and lava glow) and exists only while lit effects exist and
  reduced motion is off. The loop thread ends when the last marker is removed.
- Reduced motion (`GuiService.ReducedMotionEnabled`, read under pcall): no flicker, particle rates x 0.4, flow speed
  x 0.35. A change rebuilds the active effects.
- Measure with `fx-measure.luau` (average and worst frame time, counts of parts, emitters, lights, beams). See the evidence above.

## Underwater (OFF by default)

- Active only while the workspace attribute `EldoriaFxUnderwater` is true; the module otherwise only watches that
  attribute. A Humans-realm playtest runs without it, so default behaviour is unchanged.
- At 10 Hz it reads `Terrain:ReadVoxelChannels(Region3 around the camera, ExpandToGrid(4), 4, {"LiquidOccupancy"})` at
  the camera voxel. Under water means the camera Y is below the voxel bottom plus `LiquidOccupancy * 4` studs.
- The blend alpha steps toward 0 or 1 (fade in 0.35 s, out 0.5 s). A per-frame hook exists only while alpha changes or
  the camera is submerged. It drives a client-created ColorCorrectionEffect and BlurEffect in Lighting (destroyed at
  alpha 0), bubbles and drifting specks around the camera, `SoundService.AmbientReverb = UnderWater` (previous value
  restored) and the Atmosphere Color and Decay (saved and restored).
- Fog: `WeatherApplier` stays the only writer of Atmosphere Density, Haze and Glare. The applier root passes
  `UnderwaterState.overlay` as `deps.overlay`; the applier lerps toward it on a copy of the planned values. No overlay,
  alpha 0, a malformed result or an error gives exactly today's output.
- The rain emitter (`EldoriaWeatherFX`) is suppressed while submerged.
- Possible conflict: issue #144 mentions an `OrcsRegionMood` Lighting override. It is NOT in repository source; it
  comes from Studio or unmerged work. If it writes the same Lighting or Atmosphere properties it may fight the
  underwater blend or the weather applier. Check it in the Orcs realm place before turning the switch on there.
- "Muffled audio" is only the reverb type; a real AudioPlayer/AudioFader chain is not done.

## Walkability and damage

Every FX instance is Anchored, invisible, `CanCollide`, `CanQuery` and `CanTouch` false, `CastShadow` false. Water you can
wade or swim in is Terrain water; a river or lava ribbon is a picture on top of a backing part or terrain, and that
backing decides whether a player stands on it. Lava damage stays in the server-validated TrapZone markers; this kit never
damages, pushes or blocks anyone and the server does not read it. Place visual lava over a TrapZone yourself.

## Tools

- `fx-anchor-place.luau` (command bar, Edit mode): mode `place` turns a pasted `village.effectAnchors` list (`{ id,
  sizeClass S|M|L, pos {x,y,z} }`, asset-local Blender Z-up studs) into tagged invisible markers under the selected
  model; mode `tag` only tags existing parts whose names match the six prefixes. `DRY_RUN` is the default (prints, and
  shows temporary visible markers). Imported models have different import yaws (180 degrees in one case, 22.29 in
  another), so the yaw is a per-model parameter; verify it against an asymmetric feature before leaving the dry run.
  Dependency: the real `effectAnchors` specs exist only on the unmerged branch `claude/angry-einstein-b8455f`; the script
  carries a small example fixture.
- `fx-demo-scene.luau`: disposable place only; ground, a 15-stud deep terrain pool, fire and smoke in three sizes, a
  waterfall, a river, a lava surface and a lava fall with plain backing parts, the underwater attribute set, and the fixed
  camera positions in its header comment.
- `fx-measure.luau`: client snippet, frame time and instance counts.
- `tools/gen/fx_textures.py`: `py -I tools/gen/fx_textures.py` writes tileable `water_streaks.png`, `foam.png` and
  `lava_flow.png` into `assets/textures/fx/` (own work). Water and lava are used (ids in `FxDefs.textures` and
  `assets/catalog/roblox-asset-ids.md`); the other effects use the built-in `rbxasset://textures/particles/` sprites
  (`fire_main.dds`, `smoke_main.dds`, `sparkles_main.dds`). Sound ids in `FxDefs.sounds` are empty: only the hook
  exists, no audio is created.

## Tests and evidence

Lune: `FxCases` (data, marker parsing, selection and hysteresis, flicker, voxel depth test, stepping, anchor conversion,
`UnderwaterState`, source guards) and the overlay cases in `WeatherApplierCases`. Static gates and the Rojo builds are
code-only evidence; the look and the capped frame time are in the evidence above.

## Beam cost and culling

One effect has 3 (waterfall) or 2 (river, lava surface, lava fall) Beams; with every budget full that is at most 38.
Culling measures the distance to the marker centre: a very long river or a very large lava lake can vanish near its
edges (river and lava surface limit 260 studs), so split it into several markers.

## Not yet done

- Not checked: the direction of `TextureSpeed`, motion in general (stills only), uncapped frame cost, streaming,
  reduced motion, a real Studio anchor placement. Water and lava use own uploaded textures; the other effects use built-in sprites.
- Caustics and light shafts underwater; heat haze above lava; lava crust cracks; a calm pond variant; spline rivers
  (rivers are straight ribbons per marker); shore and wall proxies; real audio muffling (AudioPlayer/AudioFader);
  own sounds; realm Terrain water colours (values only documented); eye-height screenshots in a
  real realm; per-marker attribute watching (markers are static).

## Spell visuals (mage staff, `ElderStaff`)

Client presentation of the first four staff spell visuals: **charge** (a pulsing neon core ball that grows over the
charge, three orbiting neon motes, motes gathering at the tip, core flare, halo, rising wisps, strong pulsing light),
**projectile** (neon ball at the head, core, glow and spark emitters, a two-layer `Trail` and a light; an impact plays
where it ends), **impact** (a 0.2 s neon flash sphere, a bright light spike that dims in 0.5 s, an expanding flat
shock ring, stretched `VelocityParallel` sparks, spark burst, smoke puff) and **aura** (two flat `Beam` rings turning
in opposite directions, rising motes, ground glow and a light, scaled by the radius). Rings are built from four
`Beam` quarter arcs (`FaceCamera = false`, `LightEmission = 1`, curve size +0.5523 x radius on both ends) between `Attachment`s in
the XZ plane, not from emitters, because a `Disc` emitter only renders camera-facing dots. Four element
variants share one palette each: `arcane` (default, also the fallback for any unknown name), `fire`, `frost`, `nature`.

**Nothing in the game calls it yet.** There is no damage, hit detection, mana, cooldown, remote or input binding here;
the ADR-0009 ability model does not exist yet, so FR-022 and BB-034 (ranged combat, magic and ability lifecycle) stay
open. A later ability slice calls these functions on the client from an accepted server activation.

| File | Role |
|---|---|
| `src/shared/Eldoria/SpellFxDefs.luau` | Pure data and `validate()`: palettes, per-element effect specs, budgets, lifetimes, flight, area, reduced-motion scales |
| `src/shared/Eldoria/SpellFxLogic.luau` | Pure rules: element fallback, sanitising, range clamp, flight time and position, rate scaling, cull hysteresis, pulse, budget eviction |
| `src/client/SpellFx.luau` | ModuleScript (no side effect on require): the four `play*` functions, `stopAll`, `tipPosition` |
| `tests/shared/SpellFxCases.luau` | Lune tests and source guards |

```lua
local SpellFx = require(script.Parent:WaitForChild("SpellFx")) -- from a client script under StarterPlayerScripts

local tip = SpellFx.tipPosition(tool) -- Vector3?  SpellTip attachment, else -Z face of "Blade", else of "Handle"
local charge = SpellFx.playCharge(tool, "fire") -- follows the tip; stops when the tool is gone
charge.stop()
SpellFx.playProjectile(tool, targetPosition, "frost", function() end) -- onArrive runs once at the end of the flight
SpellFx.playImpact(position, "nature")
local aura = SpellFx.playAura(rootPart, 10, "arcane") -- Vector3, CFrame or BasePart (followed, bottom of the part)
SpellFx.stopAll() -- immediate: instances, folder and the frame connection are gone
```

`source` is a `Tool`, a `CFrame` or a `Vector3`. For a `Tool` the tip is resolved again on every update and the effect
stops when the tool is destroyed or is no longer under a `Model` in the workspace. Every call returns a handle
`{ stop: () -> (), isActive: () -> boolean }`; a rejected input (NaN, wrong type, culled charge/impact/aura) returns an
inert handle and creates nothing. A projectile target beyond `flight.maxRange` (150 studs) is pulled back to the range and
the bolt ends there. A projectile that starts beyond the cull distance has no instances but keeps its timing, so
`onArrive` still runs. `onArrive` does not run after `stop()` or `stopAll()`.

- Rules: all parts come from `FxCommon.newPart` (anchored, invisible, no collide/query/touch, no shadow) and live in
  their own folder `workspace.EldoriaSpellFxLocal`, which `EldoriaFx` never touches (it destroys only its own
  `EldoriaFxLocal`). The folder is created on the first play and removed when the last effect is gone.
- Per frame: one `Heartbeat` connection exists only while an effect is active (moves bolts, follows tools and parts,
  pulses lights, culls, expires). There are no tasks, threads or polling loops. `stop()` and expiry switch emitters and
  the trail off and destroy the instances after `budgets[kind].fade` (at least the longest particle life).
- Budgets (`SpellFxDefs.budgets`): at most charge 2, projectile 8, impact 10, aura 3 at once; a new effect evicts the
  oldest of its kind. Camera cull distance 160 / 220 / 200 / 150 studs (+ hysteresis once running). Hard expiry 3 / 6 /
  1.6 / 5 s. Projectile speed 60 studs/s.
- Neon balls and rings are ordinary parts/beams inside the effect's own container, made by `FxCommon.newPart`
  (anchored, `CanCollide`/`CanQuery`/`CanTouch` false, no shadow); balls are visible `Ball` parts with `Neon`
  material. They are driven by the one Heartbeat step (no tweens, no tasks) and are destroyed by budget eviction,
  `stop` (hidden at once, destroyed after `fade`), `stopAll` and expiry. The flash sphere and the ring end within
  `impact.lightFade`; `validate()` checks this.
- Reduced motion (`GuiService.ReducedMotionEnabled`): rates x0.4, burst counts x0.5, no light pulse, trail lifetime
  x0.5; additionally no core flicker, no orbiting, the aura rings stand still and the impact flash sphere is skipped.
- Textures: only the built-in `rbxasset://textures/particles/` sprites the FX kit already uses; no new asset ids.
- Evidence so far: Lune tests (defs validation incl. negative cases, pure rules, source guards) and static gates only.
  NOT checked: the look in Studio after the ring/ball rework (the earlier dusk preview showed the emitter ring
  invisible, which caused it), whether the beam ribbon lies flat with attachment X = tangent and Y = up (if it shows
  edge-on, only `ringAttachmentCFrame` in `SpellFx.luau` needs changing), the direction of `Squash` on the stretched
  sparks, motion, frame cost, a real `Tool` in hand with the real grip, reduced
  motion, evicted handles under load. Screenshots and a capped/uncapped measurement are still to do.
