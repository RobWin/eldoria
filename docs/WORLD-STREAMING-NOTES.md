# World streaming, SLIM, terrain, tags: notes from the Roblox docs

Status: **research notes, nothing implemented or verified in Studio.** Source: Roblox Creator Hub pages read on 2026-12-21 (English pages for streaming, SLIM, techniques, attributes, CollectionService, terrain, custom terrain materials; German machine translations for workspace, collisions, network ownership, performance). `[V]` = stated on a page, `[I]` = inferred by us, unverified. Every setting below must be checked in the Eldoria place before it is relied on. Rojo manages code only, so none of the Workspace settings here are in Git.

Related: [WORLD-DESIGN.md](WORLD-DESIGN.md) (worlds and kits), [CREATURE-DESIGN.md](CREATURE-DESIGN.md) (client-animated creatures).

Landscape design lives in `WORLD-SCALE-DESIGN.md` (topology, map size, world variety) and `LANDSCAPE-SOLUTION-DESIGN.md` (landscape layers, moods, phased plan). Both are owned by the landscape session and may not be on `main` yet, so they are referenced by name, not linked. This note is the streaming source note and is not duplicated there. Lighting, clouds and weather already have runtime owners (`src/server/EldoriaDayNight.server.luau`, `src/client/EldoriaWeatherFX.client.luau`): streaming or terrain work must not add another Lighting writer.

## 1. Workspace streaming settings (Studio only)

All of these are properties on Workspace that cannot be set from a script `[V]`, so they live in the place file and must be recorded here after being set.

| Property | Docs default | Docs recommendation | Eldoria status |
| --- | --- | --- | --- |
| StreamingEnabled | on for new places | on | **unchecked** |
| StreamingMinRadius | 64 | keep default | unchecked |
| StreamingTargetRadius | 1024 | keep default; must exceed MinRadius | unchecked |
| StreamOutBehavior | LowMemory | Opportunistic | unchecked |
| StreamingIntegrityMode | Default | PauseOutsideLoadedArea | unchecked |
| ModelStreamingBehavior | Legacy | Improved | unchecked |
| PredictiveStreamingMode | off | opt-in (extra foci at respawn and CFrame exits) | unchecked |

- Not documented on the pages read: what `Disabled` and `MinimumRadiusPause` do, and what the `Default` integrity mode does `[V]`. Test them in Studio.
- With a paused client, `Player.GameplayPaused` signals it; `GuiService:SetGameplayPausedNotificationEnabled(false)` hides the default modal `[V]`.
- Debug view: Shift+F3 (live) or Shift+Ctrl+F3 (Studio), then Shift+1 cycles to the streaming panel `[V]`.
- Replication focus is the character's PrimaryPart; `Player.ReplicationFocus` overrides it, `AddReplicationFocus` adds more at a server cost `[V]`. Server side `Player:RequestStreamAroundAsync(position)` pre-loads a teleport target `[V]`.
- Clients simulate physics only in streamed areas, even for Persistent models `[V]`.

## 2. ModelStreamingMode: which to use `[V]` for behaviour, `[I]` for the mapping to Eldoria

| Mode | Behaviour | Eldoria use |
| --- | --- | --- |
| Atomic | all initial descendants stream in together; the client only needs `WaitForChild` on the model | logical groups scripts touch: prop clusters, camps, loot spawners |
| Nonatomic / Default | children stream independently (docs name Nonatomic as the default; the meaning of `Default = 0` is unclear) | large static environment |
| Persistent | sent before `Workspace.PersistentLoaded`, never streams out, costs memory for the whole session | only what must always exist on a client; rare |
| PersistentPerPlayer | persistent only for players added with `Model:AddPersistentPlayer()`, else Atomic | player-owned things, if ever needed |

Atomic only guarantees the first replication; instances added later stream normally `[V]`.

## 3. Client scripts under streaming `[V]`

- Never index `workspace` descendants with dot syntax. Use `WaitForChild` with a timeout, because it can wait forever.
- `FindFirstChild` returns nil for streamed-out children; `GetChildren` and `GetDescendants` return only what is streamed in; client raycasts, `GetPartBoundsInBox`, `GetBoundingBox` and pathfinding see only streamed content.
- `Touched`, `ProximityPrompt`, `ClickDetector`, `DragDetector` work only while the part is streamed in for that player. Sound stops, and BillboardGui, Beam and Highlight stop rendering, when their emitter or adornee streams out.
- Streaming out parents the instance to nil: local property changes can be lost, and `ChildRemoved`, `DescendantRemoving` and `CollectionService` removal signals also fire on stream-out. Do not treat them as real removal.
- A loading screen must not wait for a map object; before the character exists nothing is guaranteed to be near it.
- `Clone()` or `Destroy()` on the client of a server-owned object creates a client-only copy that stops receiving updates.
- Remotes that carry instance references can arrive before the instance exists on the client: send ids or names and `WaitForChild` on the client.

## 4. Server authority stays correct under streaming `[V]`

The server sees every instance at all times. Distance checks, loot pickup, aggro and line of sight belong on the server, which matches ADR direction. Keep spawn and state flags as server attributes (for example a `Spawned` attribute) so stream-in and stream-out signals do not replay effects.

## 5. SLIM (distant models) `[V]`

- What: cloud-generated composite meshes streamed from a CDN, shown in place of streamed-out models. Set `Model.LevelOfDetail = SLIM`. Enum values: Automatic 0, StreamingMesh 1 (legacy), Disabled 2, SLIM 4; the default is not stated.
- Requirements: StreamingEnabled on, the place saved to Roblox (not a local file), Team Create on. First transcoding takes about 1 to 2 minutes after publishing; rejoin. **A local-only test run will not show SLIM.**
- Supported: Part, MeshPart, Decal, TrussPart, SpecialMesh, PartOperation, with all descendants anchored.
- Not supported: models with animation, physics or a Humanoid, runtime-modified or runtime-generated models, ParticleEmitters (not rendered when streamed out). **Creatures and NPCs are out; landscape props are in.**
- Practices: group nearby models under one SLIM model; avoid thousands of separate SLIM objects; keep one model's extent under about 64 cubic studs. Trade-offs: the composite is baked at edit time, unions may render wrongly, z-fighting and UV shifts can appear on default materials.
- `Workspace.EnableSLIMAvatars` covers R15 standard and advanced avatars only; it excludes NPCs, custom proportions and avatar changes after `CharacterAppearanceLoaded`. Test with multi-client modes.
- The pages read give no terrain-specific LOD setting. Treat terrain LOD as unverified `[I]`.

## 6. Terrain `[V]`

- 4x4x4-stud voxels; 21 default materials plus Air and Water.
- Custom materials: up to 62 slots; the 21 defaults use 21 of them, so a new place has 41 free custom slots (free slots 23 to 63). They need `Workspace.ExpandedTerrain` per place (set in Properties, then restart); Expanded Terrain also reduces file size and improves streaming and load times.
- Scripting: `Terrain:SetMaterialSlot(slot, base, variantName, color)`; paint by writing `SolidMaterialIndex` with `WriteVoxelChannels`. Writing a never-set slot throws.
- Pitfalls: custom slots read back as Grass through `ReadVoxels` and `SolidMaterial`, so code that tests for Grass misreports them; `ReplaceMaterial` and `SetMaterialColor` ignore custom materials; setting a default slot (2 to 22) restyles that default material everywhere; custom physical properties on a MaterialVariant are not yet respected; Team Create can cause meshing bugs.
- With a small streaming radius, terrain thinner than 16 voxels can vanish on the client; thicken it.
- Terrain is a BasePart subclass and can have a CollisionGroup. The Generate tool offers biome, mix, caves, biome size and seed on a selected region; whether it suits the four-world layout is `[I]`.
- No performance figures are given on the pages read.

## 7. Parts, collisions, rendering `[V]`

- `CanTouch = false` where no touch events are needed; `CanCollide` controls physics only; `CanQuery` controls queries and raycasts. For parts that need none of these set all three off; geometry stays in memory regardless, so prefer Box fidelity.
- `CollisionFidelity` cost order: Box, Hull, Default, PreciseConvexDecomposition. Box suits small anchored parts. Explorer filter `CollisionFidelity=PreciseConvexDecomposition` lists the expensive ones.
- Rendering: `MeshPart.RenderFidelity` Automatic or Performance; `CastShadow` off for small or distant parts; fewer lights; avoid layered transparency.
- Identical meshes share memory only with the same asset ID: upload each mesh once and duplicate it in Studio. Texture memory scales with pixels: about 512x512 for large on-screen images, under 256 for small ones.
- Large models and audio belong in ServerStorage, not ReplicatedStorage, which replicates to every client.
- Many parts in one Model plus frequent property changes cause FastCluster rebuilds.

## 8. Network ownership, creatures, loot `[V]` unless marked

- The server is the default owner, but the engine hands **unanchored** parts to a nearby client automatically. Anchored parts are always server-owned. Clients can then move owned parts and fire `Touched` the server cannot verify, and `Touched` is tied to ownership. **Keep enemy roots and hitboxes anchored (or set ownership explicitly) and never take damage from a client-fired `Touched`.** We have not re-audited `CreatureFactory` against this.
- `Touched` does not fire when a part is moved by setting `CFrame` or `Position`, so script-placed loot bags will not fire it. Use a server spatial query (for example `GetPartBoundsInRadius`) for pickup. Keep `CanQuery` on for anything a player clicks or hovers.
- A Model has no `Touched` event; connect each child part.
- NPCs without a Humanoid use an `AnimationController`; play NPC animations on the client; pool NPC models and spawn only when players are near; disable unused Humanoid states. For procedural animation update `Motor6D.Transform`, not `C0` or `C1`. Whether client-written `Transform` is seen by other clients is not stated `[I]`: test with two clients (our design assumes each client animates its own view).
- Moving skinned MeshParts without a Humanoid causes FastCluster churn; embedding a Humanoid fixes clustering but costs memory. Profile before choosing `[V]`.
- Server-side `TweenService` replicates the property every frame: tween on the client.
- Orthographic projection is a Studio beta and cannot be used in published games.
- `StarterPlayer.AvatarJointUpgrade` replaces R15 Motor6D with AnimationConstraint on player characters: code that writes joints on players will behave differently when it is on `[V]`. Creature rigs are not affected.

## 9. Attributes and tags `[V]`

- Attribute types: string, boolean, number, UDim, UDim2, BrickColor, Color3, Vector2, Vector3, CFrame, NumberSequence, ColorSequence, NumberRange, Rect, Font. No tables, no instance references; setting nil deletes. Limits on count, name length and total size are not stated. They replicate; ordering against remotes and property changes is not guaranteed.
- Tags (`CollectionService`): replicated server to client and saved with the place. `GetInstanceAddedSignal` and `GetInstanceRemovedSignal` replace the deprecated collection APIs, and they also fire on stream-in and stream-out. Tags classify (Loot, NpcSpawn, Biome_Swamp, Interactable); values go into attributes `[I]`. Tag name limits are not stated.

## 10. Open items (all need the Eldoria place in Studio)

1. Read the current Workspace streaming properties and record them in section 1.
2. Decide the integrity mode and the stream-out behaviour; test with a low target radius and with several clients.
3. Pilot SLIM on one landscape kit (Greenvale props) in a place saved to Roblox, with Team Create on.
4. Check ExpandedTerrain and the custom-material slot plan for the four worlds with the landscape owner.
5. Audit creature rigs and loot bags against section 8.
6. Check whether Eldoria already blocks players' own avatars before the race choice and at respawn (separate note, not from these pages).
