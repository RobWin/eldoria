# FX kit: fire, smoke, water, lava and underwater (client presentation)

Status: built, Lune-tested and tried in a disposable Studio place. Not tried in a realm place, with streaming
or with reduced motion. The store fire was measured on four rebuilt burnt house meshes (EditableMeshes in a disposable place; not uploaded or imported), not on real imported burnt models.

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
| `FireAnchor_` | Fire | store fire (7 emitters, see "Store fire" below) or the built-in fallback (flames, embers, smoke), flickering PointLight |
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

## Store fire (FireAnchor_*)

- Look: seven emitters (smoke x2, flame ball, ground fire, torch flame, embers, glow), worst case 70 emitters
  at 10 active Large fires. The look and emitter settings come from Creator Store model `12136850996`; only the seven
  texture ids and the settings are copied as data (`FxDefs.fire.*.layers`, `textures.store*`). The model itself is not used.
- Size factor Small 0.5 / Medium 1 / Large 2 on sizes, speeds, acceleration, offsetY and volume; rates and lifetimes are equal.
  The root part `Fx_<key>` holds the PointLight; one child part per distinct (volume, offsetY) holds the emitters.
- Fallback: `FxDefs.fire.*.fallback` (flames, embers, smoke with built-in sprites). It is used while the preload is pending or
  failed and when the switch is off. Lights, `maxDistance`, smoke anchors and lava are unchanged.
- Switch: workspace attribute `EldoriaFxStoreFire` (unset = on, `false` = fallback). Changing it rebuilds active Fire effects.
- Preload: once, non-blocking, started by the first Fire marker while the attribute is not false (started later when turned
  on). `ContentProvider:PreloadAsync` with a per-asset callback does not raise on failed assets, so "ok" needs all seven ids
  to report `Success`; anything else (6 of 7, no callback, pcall error) is "failed" and keeps the fallback. Rules in `FxLogic`.
  Preload must be given instances, not id strings: strings report Failure even for good images. The client creates one
  unparented ParticleEmitter per texture id, preloads those and destroys them afterwards; ids are matched by their numeric
  part. Texture loading was checked only in one local test place and account. Texture 14025376080 (fast fire) is not
  approved for the requester and was removed.
- Source: texture origin and licence are unverifiable and RELEASE-BLOCKING. Product owner approved building it in only; not rights clearance, merge or release (2026-12-23, chat).
  Recorded in `assets/catalog/license-exceptions.json`, `assets/catalog/roblox-asset-ids.md`, `THIRD-PARTY-NOTICES.md`.
  The JSON is declarative: no release gate reads it yet (only the guard test in `SurvivorCoreGuardCases`).
- Cost limit: if 10 Large fires near the camera add more than 3 ms render GPU time (client `Stats.RenderGPUFrameTime`) over
  none, lower the Fire `maxActive` to 6. Measured once, see "Store fire: measured evidence" below.

## Store fire: measured evidence (2026-12-23)

Conditions: local Roblox Studio playtest (not a live client), PlaceId 0, one account, viewport 1593x762, graphics quality
Level21, FPS capped at 60. Scene: 4 burnt village house meshes (rebuilt from branch `claude/angry-einstein-b8455f` sources as
EditableMeshes) with 32 Fire and 4 Smoke markers; the kit budget keeps only 10 fires active.

- GPU frame time (`Stats.RenderGPUFrameTime`, 4 s average), close view (about 10 studs from a large fire): no fire 0.59 ms,
  built-in kit fire 1.21 ms, store fire 0.94 ms. Camera inside flames: 0.63 / 2.66 / 1.20 ms (none / kit / store).
- MicroProfiler `Id_Transparent` pass, close view: kit 0.60 ms, store 0.26 ms, none absent.
- Artificial 3x clone stress (30 fires) of store fire: 1.8 ms close, 2.5 ms inside, 55-60 FPS.
- Emitters counted: kit 34, store 74.
- Checked: all 7 textures load (instance preload); a broken texture id (`rbxassetid://1`) in a disposable copy gives the
  3-emitter fallback; the `EldoriaFxStoreFire=false` switch switches at runtime; far views at 100/140/175 studs reduce active
  effects (culling); rain and night look fine; rain does not dampen fire.
- Not measured: live client, low-end hardware, mobile, resolutions above this viewport, pop-in transition smoothness,
  Roblox moderation status beyond successful load in this account, real origin of the textures.
- Open findings (not fixed): (a) one house that looks "burning" needed about 10 Fire markers (spec anchors alone only look
  smouldering), which uses the whole Fire budget of 10, so a village of burning houses needs a budget change or a
  fewer-larger-flames house preset; (b) camera inside flames is blindingly bright.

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
  `assets/catalog/roblox-asset-ids.md`); fire uses the store textures (see "Store fire"); the remaining effects use the built-in `rbxasset://textures/particles/` sprites
  (`fire_main.dds`, `smoke_main.dds`, `sparkles_main.dds`) and the fire fallback. Sound ids in `FxDefs.sounds` are empty: only the hook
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
  reduced motion, a real Studio anchor placement. Water and lava use own uploaded textures; fire uses the store textures; the other effects and the fire fallback use built-in sprites.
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
the XZ plane, not from emitters, because a `Disc` emitter only renders camera-facing dots. Six element
variants share one palette each: `arcane` (default, also the fallback for any unknown name), `fire`, `frost`, `nature`, `moon`, `storm`.

**Nothing in the game calls these four yet** (the 13 catalogue spells below have a Studio-only preview). There is no damage, hit detection, mana, cooldown, remote or input binding here;
the ADR-0009 ability model does not exist yet, so FR-022 and BB-034 (ranged combat, magic and ability lifecycle) stay
open. A later ability slice calls these functions on the client from an accepted server activation.

| File | Role |
|---|---|
| `src/shared/Eldoria/SpellFxDefs.luau` | Pure data and `validate()`: palettes, per-element effect specs, budgets, lifetimes, flight, area, reduced-motion scales |
| `src/shared/Eldoria/SpellFxLogic.luau` | Pure rules: element fallback, sanitising, range clamp, flight time and position, rate scaling, cull hysteresis, pulse, budget eviction |
| `src/client/SpellFx.luau` | ModuleScript (no side effect on require): the four `play*` functions, `stopAll`, `tipPosition`; uses `SpellFxCore` (see "Spell set") |
| `tests/shared/SpellFxCases.luau` | Lune tests and source guards |

```lua
local SpellFx = require(script.Parent:WaitForChild("SpellFx")) -- from a client script under StarterPlayerScripts

local tip = SpellFx.tipPosition(tool) -- Vector3?  SpellTip attachment, else -Z face of "Blade", else of "Handle"
local charge = SpellFx.playCharge(tool, "fire") -- follows the tip; stops when the tool is gone
charge.stop()
SpellFx.playProjectile(tool, targetPosition, "frost", function() end) -- onArrive runs once at the end of the flight
SpellFx.playImpact(position, "nature")
local aura = SpellFx.playAura(rootPart, 10, "arcane") -- Vector3, CFrame or BasePart (followed, bottom of the part)
SpellFx.stopAll() -- immediate: removes the SpellFx instances; the folder and frame connection go when no spell is left either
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
- Evidence: local Studio playtest 2026-12-23: all four effects visible and rings round after fixes; instances 0 after expiry and `stopAll`; 60 rapid impacts bounded (170 descendants); `tipPosition` tried with a fake tool. Still open: real staff with grip, reduced motion at runtime, frame cost, live client.

## Spell set (13 catalogue visuals, `SpellFxSpells`)

Client-only visuals of 13 spells, inspired by the genre only (own look, no copied names or visuals). **Visual only:**
no damage, mana, cooldown, targeting rule, remote or input lives in this code; the real spells belong to issue #34 /
FR-134 and the UI owns every display name (the catalogue holds stable English ids only).
The only caller is the Studio-only cast preview (section "Cast preview"); a live server has none.

Structure: `SpellFxCore` is the ONE owner of the registry of running effects, the folder `workspace.EldoriaSpellFxLocal`,
the single Heartbeat connection (alive only while something is active), budgets, cleanup and the part, beam, emitter, light
and trail helpers. `SpellFx` (charge, projectile, impact, aura; API unchanged) and `SpellFxSpells` use it and own no
connection and no instance. `SpellCatalog` (shared data: id, group mage/druid, category attack/defence/heal, element,
duration, phase timings, parameters, budget kind and cost), `SpellLayout` (pure timeline and layout maths) and
`SpellBudget` (pure admission rule) are loadable under Lune. The palette gained two elements, `moon` (silver-lavender,
pale gold accent) and `storm` (electric yellow, cyan-white sparks); there are now six elements.

```lua
local Spells = require(script.Parent:WaitForChild("SpellFxSpells"))
local h = Spells.playSpell("prism_ward", { owner = userId, target = character })
h.hit() -- shields and the pool only
h.finish() -- play the outro now (spells with a flexible hold phase)
h.stop() -- removes everything immediately
Spells.stopAll()
```

`playSpell(id, context)` returns `{ stop, isActive, hit?, finish? }`; unknown ids, NaN, an unusable anchor, a rejected
budget request, or a start beyond the camera distance clamp (130 studs; not for projectiles) return an inert handle.
Common context fields: `owner` (budget owner, default the local player), `duration` (shorter run, never above the
catalogue), `seed`. Anchors accept Vector3, CFrame, BasePart or a Model (PrimaryPart; followed), `from` also a Tool (tip). Ground anchors of a
Model sit at the soles: root Y minus the root-to-sole distance read once from `LeftFoot`/`RightFoot` (or `Left Leg`/`Right Leg`) when the
spell starts (lowest foot, never per frame, so rings do not bob with the walk); no feet: the bottom of the PrimaryPart. Ground
layers (rings, spikes, vine feet, pool discs) share one lift of 0.15 studs.

| id | group / category / element | context fields | look |
|---|---|---|---|
| `ember_lance` | mage attack fire | `from`, `to`, `onArrive?`, `groundY?` | own rig (`SpellFxEmber`): 0.55 s cast (core ball with overshoot, motes sucked in, two counter-rotating rune rings), release flash and recoil burst (no recoil shake), flight at 80 studs/s (long neon lance, dense flame, two spiral ribbons, embers with drag, smoke wake, moving light), impact within a 2.8 s burst phase (hot flash, small faint shells, a short thick shockwave ring, stretched sparks, 8 ballistic debris, fire about 1 s, smoke column, camera shake, warm colour pulse). Cost 8 of 24: at most 3 at once. See "ember_lance details" |
| `storm_thread` | mage attack storm | `from`, `points` (max 5) | jagged double beam hopping across the points, re-jittered every 0.07 s |
| `shard_rain` | mage attack frost | `center`, `radius?` | ground telegraph rings, pale blue pointed ice wedges (Ice material, 14 parts, point down) fall one by one, small impacts, melt |
| `moon_crescent` | druid attack moon | `from`, `to`, `onArrive?` | silver-blue crescent of 7 blocks + halo lying in the plane of the flight, convex edge leading, no spin, short wind-up, small burst |
| `thorn_grasp` | druid attack nature | `center`, `radius?` | thorned vines erupt around the point, hold, retreat |
| `prism_ward` | mage defence arcane | `target`, `radius?`, `from?` | own rig `SpellFxWards`: orbiting faceted panes with glowing rims, two tilted rings, motes, a faint breathing veil; `hit()` flashes the panes and sparks at the struck point (rate limited); shatter outro |
| `rime_ring` | mage defence frost | `center`, `radius?`, `from?` | own rig `SpellFxWards`: expanding frost disc and rings, 12 ice spikes with glowing cores and side shards (point up, lifted 0.15 off the floor), a burst at every base, one shake |
| `bark_mantle` | druid defence nature | `target`, `radius?`, `from?` | own rig `SpellFxWards`: 5 bark plates with sap between waist and shoulders, leaf flecks, fireflies, a faint green veil; `hit()` jolts and throws leaves and chips (rate limited); plates fall away |
| `leaf_wall` | druid defence nature | `center`, `radius?`, `from?` | own rig `SpellFxWards`: swirling wall of thin neon leaf blocks and flecks (no leaf sprite), stems at the rim, fireflies, a faint veil, a rising pulse ring |
| `light_thread` | mage heal arcane | `from`, `target` | own rig `SpellFxHeals`: a braided beam (soft halo, two crossing strands, a bright core) from the tip to the ally, motes riding it, twinkles, a landing ripple and a rising ring at the ally; both ends follow |
| `dew_blessing` | druid heal nature | `target`, `from?` | own rig `SpellFxHeals`: 10 glowing dew drops, a soft disc and rings at the feet, a rising ring, orbiting motes and slow leaves; optional cast build-up at the tip; follows the target |
| `silver_pool` | druid heal moon | `center`, `radius?`, `from?` | own rig `SpellFxHeals`: calm glassy silver-blue disc (Neon, low glare) with a bright core, a soft rim, ripples, floating moon petals and rising motes; `hit()` throws droplets and a ripple at a struck point (rate limited); drains at the end |
| `grove_bloom` | druid heal nature | `targets` (max 5), `radius?`, `from?` | own rig `SpellFxHeals`: a flower opens at every ally (two petal layers, pistil, leaves, ring, motes, pollen), one colour pulse per cast; a target that disappears closes only its own flower |

Rules: one spell is one registry entry with internal phases (no nested `SpellFx.play*` calls). Budget: at most 4 effects
and 24 cost points in total per owner/overall (`SpellCatalog.limits`); when full, the owner's oldest goes first, then the
oldest of the owner with the most; the local player's effects are never evicted for someone else's (the request is
rejected instead). An evicted or distance-culled projectile goes "virtual": no instances, `onArrive` still fires once
(capped by `SpellFxDefs.virtualCap` for evicted and distance-culled bolts alike, counting only unarrived ones; beyond it the oldest arrives early). The same fix applies to `SpellFx.playProjectile`:
an evicted bolt keeps its `onArrive`, and the arrival state is cleared before the callback runs, so a yielding callback
cannot cause a second impact. Reduced motion: lower rates and bursts, no flash spheres, slower orbit and swirl.

**Verified:** Lune tests run the real client modules against a fake world (`tests/shared/SpellFxWorld.luau`): every spell
through all phases (normal and reduced motion), stop at any time, no leaked instance, one connection only while active, no
write to destroyed instances, budget, virtual projectiles. **Not verified:** how any of it looks in Studio (silhouette,
readability at 15-40 studs at dusk, glare, the new colours and Ice/Glass materials, part orientation of crescent (convex edge forward), ice wedges, vines, panes and leaves, ring height on a real R15 character, plates reaching the shoulders), real
particle counts, frame cost, the client modules under the Roblox type checker (no definitions file available offline) and
any live client.

**Dusk Studio playtest (2026-12-23):** disposable place, `ClockTime` 18.2, fake R15-like dummies; all 13 spells rendered
and were adjusted afterwards (ground anchor at the soles, ice wedges, calm pool, bark, dew, crescent, lance).
**Not verified:** frame cost, a real R15 character, a real staff grip, the engine's reduced-motion setting at runtime, a
live client.

Anchor following: `rime_ring`, `shard_rain` and `thorn_grasp` do not follow a moving anchor (the point is read once);
they still end when the anchor is lost. The other anchored spells follow their anchor. An `onArrive` that is still owed
when a very long frame skips the step (expiry) is delivered once at expiry; a callback may `stop()` or recast safely
because it runs after the burst update.

### Cast preview (Studio only)

`EldoriaSpellCast.client.luau` calls `playSpell` for every cast the server broadcasts (keys, checks and pose:
[CASTING-ANIMATION.md](CASTING-ANIMATION.md), "Cast preview"). The pure table `SpellCastContexts` turns a broadcast
(caster, spell, aim point, seed) into the context; `owner` is always the caster's UserId and `seed` the server's.

| Spells | Aim | Context |
|---|---|---|
| `ember_lance`, `moon_crescent` | screen centre, 120 / 130 studs | `from` staff, `to` 3 studs to the range from the tip; the lance gets `groundY` when there is ground within 12 studs below the target and it is within 6 studs of the caster's ground, else rings at the tip and no scorch |
| `storm_thread` | screen centre, 120 studs | `points`: one per 24 studs, at most 5, inner ones swaying 3 studs, all inside the reach |
| `light_thread` | screen centre, 55 studs | `target`: a player within 8 studs of the aim point, else the aim point |
| `shard_rain`, `thorn_grasp`, `rime_ring`, `leaf_wall`, `silver_pool` | ground under the screen centre, 60 studs | `center` |
| `prism_ward`, `bark_mantle`, `dew_blessing` | the caster | `target` |
| `grove_bloom` | the caster | `targets`: the caster and up to 4 players within 20 studs |

Without a visible caster (streamed out) only the `center` spells are shown; without a Tool the effect starts at the
caster's root. The ground under a placed spell is found by the casting client; over a chasm it floats at the aim point.
Tests: `tests/shared/SpellCastCases.luau` plays all 13 through the real validators in the fake world. Not run on the live game; the 12 restyled spells (not ember_lance) were previewed 2026-12-28 in a local Studio test scene with dummy targets.

### ember_lance details

- Data: `SpellEmberDefs` (pure: emitter specs, timeline, caps, shake and colour numbers, validation). Rig: `SpellFxEmber` (no connection, no folder; everything registered in the entry). `moon_crescent` and the other elements keep `projectileRig`/`newBurst`/`buildImpact` unchanged.
- Optional context field `groundY` (finite number at or below the target; no raycast): with it the rune rings lie on the ground, debris stops at the floor and a flat scorch disc fades inside the burst phase; without it the rings are sigils at the muzzle and there is no scorch.
- Lance body: no block parts. Three layers of camera-facing tapered Beams on three attachments of `SpellBody` (tail, widest point, point), two beams per layer because Beam width is linear (about 0 at tail and tip); two untextured layers (shell, core) carry the look, a `glowTex` layer only adds softness. Small head and halo balls sit behind a point that reaches `EmberDefs.lance.tipExtend` beyond them. Charging, the tail grows from `minLength` to `chargeLength` (2 studs, shorter than the staff-tip-to-body gap); in flight it is `chargeLength` plus the distance travelled up to the catalogue length, so it is never farther behind the source than the charge length and continuous at the release (`EmberDefs.lanceLength`). Width and transparency flicker per frame; steady under reduced motion. Hidden at the impact with `Transparency = 1` (`Enabled` stays on, `setToggles` would revive it). Looked at in Studio frames.
- Caps per lance: 62 x cost = 496 particles (`SpellCatalog.limits.particlesPerCost`, active-only upper bound rate x life + bursts, tested; the data cap stays 500), 30 parts (about 22 used), 2 lights; particle life at most 2.4 s; debris, scorch, colour pulse and shake end within 2.6 s of the impact (burst phase 2.8 s). Reduced motion: no shake, colour pulse or flash, fewer particles.
- `ScreenFx` (src/client/ScreenFx.luau, pure rules in `ScreenFxLogic`): the one render-step owner (priority Camera + 2, after MouseAim at Camera + 1) for camera shake (translation only, strongest request wins, scaled by distance; never FieldOfView or CameraOffset) and a warm colour pulse on its own client-created ColorCorrection effect (`EldoriaScreenFxColor`; existing effects are never touched). Spell requests take a slot only when their strength at the camera is above a small minimum (`ScreenFxLogic.MIN_SHAKE`, `MIN_PULSE`), a shake at most once per 0.5 s and a pulse once per 1 s (no replace rule: a request inside the gap is dropped whatever its strength; `ScreenFxLogic.gapOpen`). `EldoriaHitFeedback` passes the explicit `exempt` argument: it skips minimum and rate limit and is never dropped by the 24-request limit (a full list drops the same key or the oldest spell request). The ember_lance shakes only at the impact (no recoil shake), disabled while `UnderwaterState` says the camera is submerged and removed when idle. `EldoriaHitFeedback` shakes through it with the same curve. `SpellFxCore` entries carry `cleanups` that run on release (expiry), eviction, destroy (stop, stopAll) and step failure, so shake and colour always reset.
- Engine textures (UNDOCUMENTED paths, a missing file fails silently, so the legacy sprites stay layered underneath): explosion01_core_main, explosion01_shockwave_main, explosion01_smoke_main, explosion01_implosion_main, fire_main, fire_sparks_main, forcefield_vortex_main, forcefield_glow_main, sparkles_main (all under rbxasset://textures/particles/). Explicit allowlist in `SpellEmberDefs.ENGINE_TEXTURES`, tested. `FxCommon` gained optional `drag`, `zOffset`, `direction` and `colorKeys`.
- Own textures (`SpellEmberDefs.ownTextures`, a SEPARATE map: `EmberDefs.textures` stays built-in only and is what the other spells use; only `SpellFxEmber` merges the own map into a copy and passes it to `emitterProblems`/`validate`). Own layers must carry `brightness` and an explicit `rotation`; the three flipbook sheets (`flameBook`, `fireBook`, `smokeBook`, 4x4) must carry a `flipbook` (`FlipbookLayout` Grid4x4, `FlipbookMode` OneShot: the 16 frames play once over the particle's life). Ids and SHA-256: `assets/catalog/roblox-asset-ids.md`; generator: `tools/gen/fx_spell_textures.py`. `src/client/SpellFxTextures.luau` preloads these images when the spell cast client starts, and textured beams stay hidden until their texture has loaded. A Beam whose texture is not loaded yet renders as a solid square, not as nothing, so it must never be shown early. A texture that never loads (or an emitter without it) still leaves nothing to see, so every key effect keeps an engine-sprite layer underneath (engine flame, glow, sparkle, shockwave, implosion, dust). Replacing layers kept the particle bound at about 450 of the 496.
- Phases of the look: (1) charge 0-0.55 s: a rune circle on the ground at the caster's feet (a smaller sigil at the muzzle without `groundY`) and a smaller one at the staff tip (`groundY` only), both flat textured Beam discs (`runeDiscs`, no Decal, not scene-lit), ember streaks drawn inward, a glow core that grows; (2) release: flash, spark burst and a ring at the tip; (3) flight: flame flipbook trail over the engine flames, spark streaks, glow, flipbook smoke wake; (4) impact: two fireball flipbook layers over the engine fireball, a fiery shock ring (flat Beam disc plus a ring sprite), spark streaks, the rune disc as a fading scorch on the ground (`groundY` only); (5) afterglow: rising embers, flipbook smoke, the scorch fades by 2.5 s. Reduced motion keeps its limits (no shake, colour pulse or flash; fewer particles; slower spin).
- Ground runes (`groundY`): the outer ring, inner ring and feet disc are latched at the ground point under the staff tip in the first cast step and never follow the tip afterwards (flight fade included); only the muzzle sigil without `groundY` follows the tip. The tip rune is hidden at the release and stays hidden. All textured Beam discs and the glow lance beams use `TextureSpeed = 0` (the default 1 scrolls the texture and cuts the circle). After the fade the rune rings and discs are fully transparent.
- The sparks are velocity-aligned (`Orientation = VelocityParallel`); `SpellEmberDefs.SPARK_ROTATION` (default 0) is the one number to change if a Studio check shows the vertical streak sideways. Beam discs (FaceCamera off): the ribbon length runs between the two attachments and its WIDTH runs along the attachments' Y axis (found in a Studio preview: with Y up the disc stood upright). So the ground discs give both attachments a horizontal Y axis (tests assert length and width axis are both horizontal; the tip rune keeps both in the plane across the shot). `Core.addRing` still uses Y up (thin ribbons). The flame trail uses velocity-aligned tongues emitted backward, two sizes, with the Trail pair and spiral ribbons as the continuous core.
- Known limit: one `groundY` serves caster and target (the rings and the scorch both use it), so on slopes or when caster and target stand at different heights the rings or the scorch can be misplaced.
- Studio status: not walk-tested. The ember_lance was previewed in a disposable Studio place (ClockTime 18.2, flat floor, with `groundY`, fake dummies): cast rings, flight ribbons and flames, impact, debris and scorch rendered and no script errors appeared. Still open: reduced motion, frame cost, shake under real camera scripts, a real R15 character and a live client.

## Bolt rigs: storm_thread and moon_crescent (`SpellFxBolts`)

Both spells have their own rig in `src/client/SpellFxBolts.luau` (data and validation in `src/shared/Eldoria/SpellBoltDefs.luau`). The prepare entry points stay in `SpellFxSpells` and hand the rig the Build and the resolved path or flight (like `ember_lance`); `SpellFxBolts` requires only `SpellFxCore`, `SpellFxKit`, `ScreenFx` and the two defs, never `SpellFxSpells` or `SpellFxEmber`. The sprites are the ember engine allowlist (`SpellEmberDefs.textures`, UNDOCUMENTED engine paths, legacy smoke underlay); `SpellBoltDefs.validate` checks them with the shared `SpellEmberDefs.emitterProblems`. Shared helpers moved into `SpellFxKit` (`buildEmitters`, `setRate`, `emitLate`, `screenImpact`) and are used by the ember rig too.

- Tip: a Tool source starts at `Core.tipPosition` (lookup order: `SpellTip` attachment anywhere in the tool, then the part `Blade`, then `Handle`); the flight direction is always target minus tip, never the tool orientation (tested with a tilted tool).
- `storm_thread` (catalogue phases `charge` 0.3 s, `strike` 0.12 s, `hold`, `fade` 0.35 s; the charge phase is new): gathering sparks, a swelling core, a halo and a light ramp at the tip; release flash and spark burst; per segment an outer and an inner beam, forked branches (two beams each, re-jittered with the bolt), crackle sparks at a random point of the path per jitter, a flash, sparks and a lingering afterglow at every hop, and at the final hit a flash, two faint expanding shells (start 0.8 transparency and above, never an opaque dome), a ring, stretched sparks, residue, one shake and one short colour pulse.
- `moon_crescent`: gathering sparks and a swelling core at the tip that turns into a large two-layer crescent (soft outer glow, bright inner edge, 1.7x the catalogue radius) facing the flight, silver-blue ribbons from both horns, orbiting motes, moonlit mist and glints, then the same soft impact (own host `MoonImpact`).
- Reduced motion: no shake, no colour pulse, no flash balls or flash sprites, fewer forks, orbiting motes and particles. All instances are registered in the entry; the shake and pulse are cancelled by a cleanup on stop, stopAll, expiry, failure and eviction. Caps: particle bound 220 (storm, cost 4: 248) and 170 (moon, cost 3: 186), two lights each; tests `SpellBoltCases` (Lune fake world). Previewed once in a disposable Studio place with an R15 wizard and a part-built staff; frame cost, a real animated character and reduced motion in the engine and the live client are unchecked; sprite look, bolt thickness, crescent size and screen effects are numbers to tune there.

**Restyle 2026-12-28 (Lune-tested, previewed 2026-12-28 in a local Studio test scene (no game caller, dummy targets; the lead watched recorded videos; the textures of the `spell_*` set loaded)):** Still open: not on the live game, frame cost measured only for one storm cast on one PC (see the upgrade below), reduced motion unchecked in the engine, pose and staff clearance unchecked; the thin, brief storm bolt was reworked in the upgrade below. both bolts use the shared spell textures (`SpellTextureDefs`: arc flipbook, crescent, star, spark, glow, rings, rune circles) over the engine sprites, gated by `Kit.gate` until preloaded. Phases: a charge (storm 0.3 s, moon the windup) with a flat rune sigil at the tip and, with `groundY`, a rune circle on the ground that is latched where the cast began and never follows the tip; the release (flash, spark burst, tip rune dies) at exactly the end of the first phase; then strike/flight and impact. Bolt bodies and ribbons are textured Beams (`Kit.addTaper`), no extra block parts.

**storm_thread upgrade 2026-12-28 (Lune-tested; previewed 2026-12-28 in a local Studio test scene (dummy targets, no game caller), tuned there; frame time on one PC for one cast: average unchanged at 16.7 ms (capped 60 fps), worst frame 23.0 ms vs 18.1 ms idle, measured before the width tuning with the beam count unchanged; not tried on the live game, reduced motion unchecked in engine):** the bolt was a hair-thin chain of pointed spindles and the impact vanished after about 0.3 s. Now:

- Continuous bolt: `SpellFxKit.placeTaper` takes an optional `shape.endWidth` (fraction of the width kept at tail and tip, default 0 = a point, so every other rig is unchanged) and an optional `lift` (less transparency for a moment). The storm segments use `endWidth` 0.55 (overlap 0.1) (it survives `BoltDefs.withTipExtend`), catalogue width 1.3 (was 0.6), a narrower glow layer (2.8) and shell (0.95) and core (0.42) tuned in Studio, an along-path floor of 0.7 (`BoltDefs.pathTaper`), and fork width 0.36 -> 0.6, a small brightness lift (0.05-0.13 transparency, decaying over one jitter interval) at each re-jitter; none under reduced motion.
- Sky strike (VISUAL ONLY, no targeting, no raycast): a jagged bolt from 24 studs above the final hit down to it (6 segments, 2 short branches, own amplitude), created once per cast and hidden (transparency 1, no per-frame work) while inactive. It shows 0.15 s at the final hit and again at 0.5 s and 1.0 s after it, only during the phase `hold` (the last one at most 1.15 s after the hit). The schedule is plain data in `BoltDefs.sky`, outside `timeline.storm` (which stays within `maxEnd` 0.9). Its own small emitters (`SkyFlash`, `SkyArc`, `SkySparks`, phase and host `sky`) fire per strike; `ImpactSparks` and the big impact flash are never re-fired. `SkyFlash` and `SkyArc` are in `BoltDefs.FLASHES`. The impact light re-pulses per strike. Still exactly one shake and one colour pulse. Reduced motion: a single strike, no re-strike, no flash. It can clip through a roof when the target is indoors (no occlusion test, by design).
- Caps: `limits.storm.maxBeams` 205 (worst case 5 legs x 4 segments x 6 beams + 8 forks x 4 + sky 36 + 8 + 2 rune discs + 4 shared arc beams = 202, `BoltDefs.stormBeamBudget`); particle bound stays 220 and now counts the three possible sky bursts (`fires` = 3 on the sky emitters, +24 particles); duration 2.3 s and the phases are unchanged. Tests: `SpellBoltCases` (non-zero end widths on real beams, schedule, hold-only, reduced motion, light pulses, beam count of a five-leg cast, hidden tapers untouched).
- Open: sky bolt height and flicker strength after the tuning, frame cost of about 200 beams, indoor clipping.

## Ground rigs: shard_rain and thorn_grasp (`SpellFxGround`)

Both area spells have their own rig in `src/client/SpellFxGround.luau` (data and validation in `src/shared/Eldoria/SpellGroundDefs.luau`), built like the bolt rigs: the prepare entry points stay in `SpellFxSpells` (`prepareGround`) and hand the rig the Build, the ground point, the radius and an optional caster tip; `SpellFxGround` requires only `SpellFxCore`, `SpellFxKit`, `ScreenFx` and the defs, never `SpellFxSpells`, `SpellFxEmber` or `SpellFxBolts`. Sprites are the ember engine allowlist (legacy smoke underlay), checked by `SpellGroundDefs.validate` with the shared `SpellEmberDefs.emitterProblems`. The soft impact shells and ring (`newImpact`) moved from `SpellFxBolts` into `SpellFxKit` and are shared. Public API, phases and budget costs are unchanged; the new optional context field `from` (Tool, CFrame or Vector3) only adds the cast build-up at the caster's tip (an unusable `from` is ignored, the spell still plays).

- `shard_rain` (phases `telegraph` 0.9 s, `fall` 1.7 s, `melt` 0.7 s): a flat telegraph disc and two rings on the ground; a swirling frost cloud forms overhead (vortex, soft mass, orbiting puffs, flakes, cold light). With a tip: sparks gather, a core swells, a thread of light climbs to the cloud, a flash releases it. Shards are frosted wedges with a glowing core and a trail; every landing bursts chips, frost, mist and a shock sprite from one moved host and leaves a frost mark; one shake and one colour pulse at the first landing; ground mist and glints; the melt shrinks shards and marks and leaves residue mist.
- `thorn_grasp` (phases `erupt` 0.7 s, `hold`, `retreat` 0.8 s): glowing cracks run to every vine foot, a green pulse at the centre (flash, shock sprite, leaf flecks, soft shells, ring) with one shake and one colour pulse; thick tapered vines (grass segments, wooden thorns, leaves) rise with overshoot; at every foot soil, a debris spray, leaves and a thrown clod; spores and haze while it stands; the retreat sags, shrinks and crumbles every vine into soil and leaf bits with residue dust.
- Caps: particle bound 280 (shard, cost 5: 310) and 260 (thorn, cost 5: 310), counted with overlapping landings (`SpellGroundDefs.worstBudget`: bursts of the moved host per shard or vine that can be alive together); parts at most 64 and 96; lights at most 2 and 1. Reduced motion: no shake, no colour pulse, no flash sprites, fewer cloud puffs, slower swirl. Tests `SpellGroundCases` (Lune fake world). Previewed once in a disposable Studio place with an R15 wizard and a part-built staff; frame cost, a real animated character and reduced motion in the engine and the live client are unchecked; sprite look, cloud size, vine thickness and screen effects are numbers to tune there.

**Restyle 2026-12-28 (Lune-tested, previewed 2026-12-28 in a local Studio test scene (no game caller, dummy targets; the lead watched recorded videos; the textures of the `spell_*` set loaded)):** Still open: not on the live game, frame cost unmeasured, reduced motion unchecked in the engine, pose and staff clearance unchecked. both ground spells use the shared textures (frost flipbook, shard, leaf, vine, spark, glow, star, nature and frost rune circles). Phases: charge (the whole first catalogue phase: a flat rune circle on the ground at the target area, latched and stays put, a small one under the caster, sparks, a swelling core, a tapered Beam thread from the tip), release at exactly the end of the first phase (flash, burst, thread and caster circle fade), fall or rise with impact, afterglow (rune circles fade). Vines and the thread are textured beams/tapers, no extra block parts.

## Ward rigs: prism_ward, rime_ring, bark_mantle and leaf_wall (`SpellFxWards`)

The four defence spells have their own rig in `src/client/SpellFxWards.luau` (data and validation in `src/shared/Eldoria/SpellWardDefs.luau`), built like the ground rigs: the prepare entry points stay in `SpellFxSpells` (`prepareWard`) and hand the rig `{ position, where, radius, tip?, tipCurrent? }`; `SpellFxWards` requires only `SpellFxCore`, `SpellFxKit`, `ScreenFx` and the defs, never another rig. Sprites are the ember engine allowlist, checked by `SpellWardDefs.validate` with the shared `SpellEmberDefs.emitterProblems`. Public API, phases and budget costs are unchanged. The new optional context field `from` (Tool, CFrame or Vector3; the caster tip) adds the cast build-up for all four (sparks sucked in at the tip, a swelling core and a thread of light to the ward; an unusable `from` is ignored; without it the sparks gather at the ward itself).

- Every ward: cast build-up, then ONE formation moment (flash, shock, bursts, soft shells and a flat ring, ONE gentle colour pulse; only `rime_ring` also ONE shake), sustained layers (parts that breathe and orbit, no opaque dome: the veils stay at transparency 0.85 or more), a shatter or fade ending with residue.
- `prism_ward` and `bark_mantle` take a `target`: their hosts, lights and motes follow it. They alone offer `hit()`: a visible reaction (panes or plates flash and jolt, a ripple ring runs, bursts at a random struck point) at most once per `SpellWardDefs.hit.<kind>.minInterval` (0.25 s); hits before the formation and during the ending are ignored. The hit bursts are counted in the particle bound as many copies as the interval allows alive together (`SpellWardDefs.worstBudget`), tested with a hit on every frame at the largest radius.
- `rime_ring` stays at its ground point (read once), `leaf_wall` follows its anchor like before; neither has `hit()`.
- Caps: particle bound 230, 230, 230 and 290 (costs 4, 4, 4 and 5: 248, 248, 248 and 310); parts at most 44, 64, 48 and 80; one light each. Reduced motion: no shake, no colour pulse, no flash sprites, fewer motes and flecks, slower orbits. Tests `SpellWardCases` (Lune fake world). Previewed once in a disposable Studio place with an R15 wizard and a part-built staff; frame cost, a real animated character and reduced motion in the engine and the live client are unchecked; sprite look, spike and plate sizes, veil strength and screen effects are numbers to tune there.

**Restyle 2026-12-28 (Lune-tested, previewed 2026-12-28 in a local Studio test scene (no game caller, dummy targets; the lead watched recorded videos; the textures of the `spell_*` set loaded)):** Still open: not on the live game, frame cost unmeasured, reduced motion unchecked in the engine, pose and staff clearance unchecked. the wards use the shared textures (arc is not used; frost flipbook, wisp flipbook, shard, bark, leaf, vine, star, ring, glow, frost/nature/arcane rune circles). Phases of every ward: charge (the whole first phase; sparks, core, a Beam thread to the ward, a tip rune, the ground rune circle fading in) -> release at exactly the end of the first phase (flash, formation, one colour pulse) -> hold/impact -> afterglow. The ground rune circle is a flat Beam disc on the caster's `groundY`, latched where the cast began; only the followed shields (prism, bark) carry it after the release.

## Heal rigs: light_thread, dew_blessing, silver_pool and grove_bloom (`SpellFxHeals`)

Richness pass (Lune-tested; the restyle below was previewed in a local Studio test scene 2026-12-28): every heal now has 2-3 helical ribbons (an invisible carrier Part with a Trail) spiralling up around each healed body, over the pool for silver_pool; a trail is switched off for one frame when the carrier wraps or the centre jumps more than 5 studs (teleport, respawn), so nothing streaks. An upward `FormFountain` burst of glints at the release, a soft tinted glow core on the body (a Neon ball at transparency 0.8 or more, bigger glow sprites at 0.55-0.6), a stronger point light (range 22-32, brightness 3.2-4.2) that tints the ground, more visible beam pillars and bigger motes; light_thread has a thicker braid. Reduced motion keeps one ribbon per heal and still has no flash or pulse. Caps are unchanged (grove_bloom paid for its per-ally fountain by fewer petals, leaves and pollen). Tests: `SpellHealCases` (ribbons, fountain, caps at five targets, cleanup). Unchecked: how it looks at 20-40 studs at dusk in Studio, frame cost, and the trail reset on a real teleport.

Look notes (visual polish after live screenshots): petals, leaves and flecks of the heals and of `leaf_wall`/`bark_mantle` are tinted oval cylinders (a flat ellipse, `FLAT` rotation) instead of flat white block quads; `dew_blessing` gets a light pillar of two Beams (`DewPillar`, no pillar particles any more), more and larger rising motes and bigger rings; `silver_pool` a faintly glowing, shimmering Neon water disc, a third ripple, a Beam light pillar (`PoolPillar`), shimmer and more motes; `grove_bloom` a Beam pillar per ally (`BloomPillar<n>`), more pollen and leaves. `moon_crescent` impact sprites, shells and light are smaller, dimmer and bluer, `shard_rain` has no cloud ball parts (particles only), `silver_pool` disc and core are 0.9+ transparent, petals use SmoothPlastic and saturated tints. These Beam pillars and tints are unverified in the engine, and `thorn_grasp` vines, leaves and debris are about 1.5x larger. Caps are unchanged. Staff sources: `Core.resolveAnchor` checks `Tool` before `Model` (a Tool is a Model in Roblox) and `toolAlive` excludes `Workspace`.

The four heals have their own rig in `src/client/SpellFxHeals.luau` (data and validation in `src/shared/Eldoria/SpellHealDefs.luau`), built like the ward rigs: the prepare entry points stay in `SpellFxSpells` and hand the rig plain data (`thread`: `{ position, target, a, c, maxRange }`; `dew`/`pool`: `{ position, where, radius, tip?, tipCurrent? }`; `bloom`: `{ allies, radius, tip?, tipCurrent? }`); `SpellFxHeals` requires only `SpellFxCore`, `SpellFxKit`, `ScreenFx` and the defs, never another rig. Sprites are the ember engine allowlist, checked by `SpellHealDefs.validate` with the shared `SpellEmberDefs.emitterProblems`. Public API, phases and budget costs are unchanged.

- Calm but rich: layered engine textures, rising motes, soft rings and ripples, blooming petals and leaves. One gentle colour pulse per cast (never one per target), never a shake, no opaque dome.
- Cast build-up at the caster tip (`from`: Tool, CFrame or Vector3): sparks sucked in, a swelling core and a thread of light to the target, released with one flash. `light_thread` requires `from` (the beam starts at the tip and both ends follow); for `dew_blessing`, `silver_pool` and `grove_bloom` it is optional, a missing or unusable one still plays (the sparks then gather at the target). Targets are followed.
- `silver_pool` keeps `hit()`: droplets, a flash and a ripple at a random struck point at most once per `SpellHealDefs.hit.pool.minInterval` (0.25 s), counted in the particle bound as many copies as the interval allows (`worstBudget`); hits before the formation and during the drain are ignored.
- `grove_bloom` builds one flower per ally (at most `Catalog.limits.maxTargets`); the emitters hosted on `ally` are counted once per ally. A target that disappears closes only its own flower (it stops following and fades in 0.5 s), the cast ends when every target is gone.
- Caps: particle bound 170, 170, 230 and 290 (costs 3, 3, 4 and 5: 186, 186, 248 and 310); parts at most 40, 48, 64 and 130 (five allies); one light each. Tests count the real instances (`tests/shared/SpellHealCases.luau`), at the largest radius, with five and more targets, and under reduced motion (no pulse, no flash sprites, fewer motes).

**Restyle 2026-12-28 (Lune-tested, previewed 2026-12-28 in a local Studio test scene (no game caller, dummy targets; the lead watched recorded videos; the textures of the `spell_*` set loaded)):** Still open: not on the live game, frame cost unmeasured, reduced motion unchecked in the engine, pose and staff clearance unchecked. the heals use the shared textures (wisp and splash flipbooks, petal, leaf, droplet, star, ring, glow, moon/nature/arcane rune circles), with textured Beams for the thread and pillars. Phases: cast build-up at the tip (`from`), release at exactly the end of the first catalogue phase (one flash and one gentle pulse), sustained layers, gentle fade; a ground rune circle (latched, flat Beam disc) under the healed area when `groundY` is usable.

## Staff rig: charge, projectile, impact and aura (`SpellFxStaff`)

The four mage-staff effects of `SpellFx` (public API unchanged) are built by `src/client/SpellFxStaff.luau`; their data and validation are in `src/shared/Eldoria/SpellStaffDefs.luau` (layered emitters per element built from the palette, lights, soft shells, rings, caps). `SpellFx` only delegates; `SpellFxStaff` requires `SpellFxCore`, `SpellFxKit`, `ScreenFx` and the defs, never `SpellFx`. Sprites are the ember engine allowlist (UNDOCUMENTED engine paths, legacy smoke underlay, checked by `SpellStaffDefs.validate` with the shared `SpellEmberDefs.emitterProblems`). The older single-layer `SpellFxDefs.effects` data stays for its validation tests and is no longer read by the rig (to be retired).

- `playCharge`: motes sucked in at the tip (re-resolved every frame: `SpellTip` attachment, then `Blade`, then `Handle`), a core ball swelling inside a faint halo, glow, rising embers, a slow vortex, three orbiting motes, a start flash, a light that ramps up.
- `playProjectile`: head ball with halo and two orbiting motes, six particle layers (core, glow, back-spraying sparks, sparkle, mist, swirl), three trails (glow, core, spark ribbon), a launch flash and spark spray. The direction is always target minus tip, never the tool orientation (tested with a tilted tool); the impact of an evicted or distance-culled (virtual) bolt gets the same direction.
- `playImpact(position, element)` is direction-neutral (the spray goes up); the projectile calls the rig with its flight direction and the spray host (`SprayHost`) then points back along the incoming path. Impact: flash, faint soft shells (from 0.8 transparency), one flat ring, stretched sparks, motes, dust, shock sprite, residue; ONE gentle shake and ONE colour pulse through `ScreenFx` (none under reduced motion; cancelled on every exit).
- `playAura`: two counter-rotating beam rings, a faint ground disc, rising motes, rim sparkle, embers and mist; rates scale with the radius or area like before (large auras are scaled to the account), sizes with the radius.
- Particle account: for legacy entries `Core.addEmitter(..., deferred)` reserves the full rate and the total of all bursts (`spec.fires` firings, default 1) at build time and returns the factor it had to apply; `Kit.buildEmitters`/`setRate`/`emitLate` apply the same factor (a burst scaled to 0 stays 0; the spell group is unchanged). Main layers are created first. Per-kind budgets at the reference radius: charge <= 300, projectile <= 300, impact <= 360, aura <= 360 (the caps of `SpellStaffDefs.limits`), so one cast sequence plus an aura (<= 1320 by cap) is never scaled; filling all budgets exceeds 1500 and is scaled.
- Caps: parts 6, 6, 7, 4; one light each. Reduced motion: no shake, no pulse, no flash balls or flash sprites, no orbiting, fewer and smaller particles, a short trail. Tests `tests/shared/SpellStaffCases.luau` (Lune fake world). Previewed once in a disposable Studio place with an R15 wizard and a part-built staff; frame cost, a real animated character and reduced motion in the engine and the live client are unchecked; sprite look, flash and shell sizes, shake and colour numbers are values to tune there.

**Restyle 2026-12-28 (Lune-tested, the four staff effects previewed 2026-12-28 in a local Studio test scene (no game caller, dummy targets; the lead watched recorded videos; the textures of the `spell_*` set loaded), called only by tests):** Still open: not on the live game, frame cost unmeasured, reduced motion unchecked in the engine, pose and staff clearance unchecked. per element `SpellStaffDefs.STYLE` picks a sprite set (shared `SpellTextureDefs` sprites, the ember set for fire) over the engine sprites, with flipbooks for impact and mist. Charge, impact plane and aura ground get a flat rune circle (Beam disc, glowing lines only), and the projectile a tapered flickering Beam body behind the head; textured beams stay invisible until preloaded. No extra parts. **The game does not call these four effects:** `playCharge`, `playProjectile`, `playImpact` and `playAura` are used by nothing outside `SpellFx` (the live spells go through `SpellFxSpells`), so the staff restyle is only exercised by tests.

## Particle caps and SpellFxKit

- Active-only upper bound = rate x longest particle life + bursts still alive (a model, not a frame measurement). Spell group: at most `particlesPerCost` (62) x the spell's budget cost, tested for every spell at its largest radius and with all slots full (ember_lance max 496). Spell bursts still emit at least one particle (`Core.addEmitter`, `max(1, ...)`), which the 62 x cost test covers.
- Legacy `SpellFx` effects (charge, projectile, impact, aura) share `SpellFxDefs.maxLegacyParticles` = 1500: `Core.addEmitter` scales rate and burst of a new legacy emitter so the sum over live legacy entries (released ones count until destroyed) never exceeds it; a burst that scales to 0 is not emitted. Late emitters of the Kit (bursts and rates fired or raised later) reserve their full rate and bursts at build time in the same way (see "Staff rig"). Entries of group "spell" are not part of this account.
- `src/client/SpellFxKit.luau` holds the helpers shared by the spell rigs (burst puffs and similar); it creates nothing on require and registers every instance in the entry.

## Shared spell textures and rig helpers (foundation for restyling the other 12 spells)

- `src/shared/Eldoria/SpellTextureDefs.luau` (pure data, no requires): `textures` (19 own sprites, keys = file stems `spell_glow`, `spell_arc_flipbook`, ..., uploaded 2026-12-26; ids and SHA-256 in `assets/catalog/roblox-asset-ids.md`), `FLIPBOOK_KEYS` (arc, frost, wisp, splash; Grid4x4), `RUNE_KEYS`, `ids()`. A third map next to `SpellEmberDefs.textures` and `ownTextures`; keys must not clash with either (`SpellEmberDefs.sharedProblems`). Textures are tintable white sprites; an emitter that uses one needs `brightness` and an explicit `rotation`, a flipbook key also a Grid4x4 `flipbook`.
- Validation: `SpellEmberDefs.emitterProblems(item, phases, hosts, limits, problems, own?, shared?, sharedFlipbooks?)` and `BoltDefs.validate(kind, spec, ember, hopNodes, shared?, sharedFlipbooks?)`, `GroundDefs/WardDefs.validate(kind, spec, ember, count, window, shared?, sharedFlipbooks?)`, `HealDefs.validate(kind, spec, ember, allies, shared?, sharedFlipbooks?)`, `StaffDefs.validate(elements, ember, shared?, sharedFlipbooks?)`. Pass `SpellTextureDefs.textures` and `.FLIPBOOK_KEYS`. Without them nothing changes. A rig builds its sprite map with `Kit.spriteMap(EmberDefs.textures)`.
- `SpellFxKit` helpers (instances are created in `SpellFxCore.addDisc` / `addTaper`): `spriteMap(base?)`, `preloadShared()`, `gate(textureId, transparency)` (1 until `SpellFxTextures.isReady`; "" never gated), `addDisc(entry, part, name, textureId, {color0, color1})` (flat Beam disc, `TextureSpeed 0`), `poseFlat(disc, half, angle, lift)`, `poseFacing(disc, half, angle, offset)`, `discAlpha(disc, transparency)` (gated), `newLatch()` / `latch(l, from)` (first position wins) and `groundFrame(at, groundY, spin)` for ground circles, `addTaper(entry, part, prefix, layers)` / `placeTaper(taper, shape, width, grow, length, now, calm)` / `hideTaper(taper)` (tapered flickering beam; shape = `{ midFrac, tipExtend, flickerWidth, flickerAlpha }`, e.g. `SpellEmberDefs.lance`). The ember rig uses them and is visually unchanged.
- `groundY` for every spell: `SpellFxLogic.groundHeight(ground, targetY, casterY?, step?, above?)` is the one rule (finite, at most `targetY + 2`, within `GROUND_STEP` of the caster's ground). `SpellCastContexts` sets `context.groundY` for all spells (aim-side spells from `groundY`, caster-side wards and heals from `feetY`); `SpellFxSpells` hands it to every rig as `d.groundY` (also `Heals.thread/dew/pool/bloom`, `Wards.*`, `Ground.*`, `Bolts.storm`, `Bolts.moon` via the flight record).
- `EldoriaSpellCast.client.luau` preloads the ember ids and all shared ids. Tests: `tests/shared/SpellTextureCases.luau`.
