# World scale and landscape solution design (research draft)

Status: **Proposed, research only.** No code, no Studio changes, no ADR created. Date: 2026-12-21.
Relates to: FR-002 (regions), ADR-0012 (assets as prefabs), ADR-0014 (streaming and profiling, Proposed), docs/WORLD-DESIGN.md, docs/EXPEDITION-DESIGN.md, docs/WILDLIFE-DESIGN.md.
Question IDs prefixed WS- are local to this document; unprefixed Q numbers refer to docs/EXPEDITION-DESIGN.md. Spike IDs S1-S11 are local.
Evidence labels: **[press]** news/blog articles via search summaries, **[gap]** not found, **[open]** unresolved; **[official]** Roblox docs/DevForum announcement, **[community]** forum reports, **[repo]** read in this repository, **[assumed]** my inference. Everything not verified in an Eldoria test place is a hypothesis.

## 1. Questions answered

| Question | Answer |
|---|---|
| Can one Place be infinitely large? | No. No official hard extent was found, but positions are float32; jitter is reported from ~8,000-10,000 studs and worse beyond 50,000 [community]. Terrain is stored as its own asset with a 250 MB limit [official, 2026-10]. Plan gameplay within a few thousand studs of the origin. |
| Must several Places be linked? | Not to get a large *feeling* map. The standard extraction pattern is: hub/settlement place + one raid map per reserved server, entered with TeleportAsync [official docs for the mechanics; pattern is **[assumed]** common practice]. Separate places per realm are optional, not required. |
| Does Roblox load only the area around the player? | Yes: `Workspace.StreamingEnabled`. Defaults: MinRadius 64, TargetRadius 1024 [official]. This protects **client** memory. The **server keeps everything loaded**, so server memory/instance count is the real ceiling. |
| Blender needed for landscapes? | No for the ground. Roblox Terrain (voxel, 62 custom material slots since 2026-10) can look good. Blender/mesh kits are for hero objects: fortresses, tree houses, cliffs, volcano rims, trees, rocks. |
| Reusable libraries? | Tools exist (heightmap importers, Gaea/World Machine pipelines, noise libraries) but every candidate needs licence and test evidence (section 8). Native Terrain APIs cover most of what we need. |

## 2. Current state [repo]

- Five regions designed in docs/WORLD-DESIGN.md: Greenvale (humans), Silverwood (elves), Ironpeak (dwarves), Ashlands (orcs), Shadowmarsh (neutral). Greenvale is the built vertical slice; some Silverwood content already exists in code (Forest Guardians, Moon Temple in `src/server/EldoriaServer.server.luau` and `EldoriaLootChests.server.luau`). Asset specs exist for four kits, none for Shadowmarsh.
- Authored content spans roughly 715 x 1250 studs (about 200 x 350 m at 0.28 m/stud), derived from coordinates in `src/server/`; not verified in Studio.
- Studio place observed today: StreamingEnabled true, radii 64/1024, ~1,550 workspace descendants.
- **Undecided:** map size, streaming budget, place/server topology, player cap, session length, whether landscape is hand-built or procedural. Docs say "Mobile first" in WORLD-DESIGN.md while the owner decided PC-first (VISION.md); budgets must be restated for PC.
- Terrain is not synced by Rojo; Studio stays authoritative (AGENTS.md).

## 3. Topology options

| Option | Description | Pros | Cons |
|---|---|---|---|
| A. One huge persistent place | All five realms in one continuous world | Seamless travel | Server holds all instances; float32 limits; terrain 250 MB cap; PvP/extraction needs instancing anyway; one bug affects all |
| **B. Hub + one raid map per realm (recommended)** | Settlement place; each raid is a reserved server on a realm map (Greenvale, Ashlands...) | Plausibly fits the expedition model, but see section 7a (open owner question); bounded memory; realms authored and tested independently; fresh world each raid | Needs teleport/party flow; no seamless walking between realms |
| C. B plus multi-realm raid maps | One place with 2 adjacent realms joined by a border zone (e.g. Greenvale + Shadowmarsh) | Variety within a raid | More authoring risk; decide only after B works |

Recommendation: **B, with C as a later experiment.** Realms are separate maps in separate raid places (or separate maps inside one raid place selected at runtime from server-side config keyed by the reserved server, never from client-visible TeleportData; see open question WS-Q1). The hub teleports parties. "Largest possible map" is then a per-realm size decision, not a global one.

## 4. Map size and budgets (hypotheses to be measured)

- Target per raid map: **2,500-4,000 studs square** (700-1,100 m), all gameplay within about +/-2,000 studs of the origin. Comparable extraction maps are on the order of 1 km. [assumed]
- Player cap per raid: 8-24 [assumed; Q2]. Extra replication foci multiply server cost (one player with nine moving foci costs about as much as ten players) [official]; avoid extra foci.
- Terrain: 4x4x4-stud voxels; heightmap import up to 4096x4096 per the terrain docs [official], but whether the importer is currently usable is disputed [community]; spike S4. Avoid needlessly solid terrain mass (interior voxels are still data) [community], yet terrain thinner than 16 voxels can vanish on clients with a small streaming radius [official known issue]. Resolution: keep a surface shell of at least 16 voxels (64 studs) thick where terrain must stay visible; verify in S2.
- Streaming starting values for spike testing: TargetRadius 1,024-1,536 (PC) [assumed]; `ModelStreamingBehavior = Improved`, `StreamingIntegrityMode = PauseOutsideLoadedArea`, `StreamOutBehavior = Opportunistic` [official recommendations]; MinRadius at 96 or above [community: terrain loading reported broken below 96]. Final numbers come from profiling (ADR-0014).
- QR-006 has no numbers yet; QR-017 proposes at least 30 FPS for 95% of intervals (docs/QUALITY-GOALS.md) [repo]. Propose PC targets after spike S1.
- Source note: [official] Roblox claims here (250 MB terrain asset, 62 slots, custom-terrain launch and 2026-12-15 rollback, MemoryStore quotas, replication-focus cost, streaming defaults) come from research subagents reading Creator Hub and DevForum: create.roblox.com/docs/workspace/streaming, /docs/parts/terrain, /docs/parts/custom-terrain-materials, /docs/projects/teleporting, /docs/cloud-services/memory-stores, and DevForum "Full Launch: custom terrain materials" (2026-10-22). Accessed 2026-12-21, not yet re-verified by hand.

## 5. Landscape strategy: Terrain for ground, meshes for landmarks

**Ground = Roblox Terrain**, painted with up to 62 material slots (`Terrain:SetMaterialSlot`, `WriteVoxelChannels`) [official]. Known gaps: custom physical properties and custom water not supported; client performance rollout was rolled back and re-targeted for January 2027 [official, 2026-12-15], so re-verify before committing.

**Landmarks and clutter = MeshParts** from the existing Blender pipeline (docs/ASSET-PIPELINE.md): fortress, tree houses, volcano rim, giant trees, rocks, ruins. Grouped in Models for streaming and for SLIM (below). Cliffs that need overhangs or sharp silhouettes are meshes, since voxel terrain looks soft at 4-stud resolution [assumed].

**Distance:** SLIM (BETA) gives static models cloud-built LODs when streamed out, so distant fortresses, giant trees and the volcano stay visible without raising TargetRadius [official]. Constraints: needs StreamingEnabled, Team Create and a published place; static meshes only; no Humanoid/animated models; clients without support do not show them; impostors not yet available. Treat as optional until spike S3 proves it.

### Realm recipes (art direction to be approved by owner)

| Realm | Terrain materials (slots) | Landmark meshes | Atmosphere |
|---|---|---|---|
| Ashlands (orcs) | dark basalt/slate, ash, glowing Lava material, cracked rock variants | volcano cone and rim (mesh), obsidian spires, orc forts | dark red/orange ambient, heavy Atmosphere haze, ash ParticleEmitters, low sun |
| Greenvale (humans) | grass, mud paths, farmland variants | oaks, villages, mills, stone bridges | bright, soft bloom, warm sun |
| Silverwood (elves) | moss, leaf litter, dark soil | giant silver trees (mesh, SLIM candidate), tree-house clusters, rope bridges | green/silver fog, god-ray feel, fireflies |
| Ironpeak (dwarves) | snow, rock, ice, ground slate | fortress in the mountain face, gates, mines | cold blue grade, snow particles, wind |
| Shadowmarsh (neutral) | mud, swamp, dead grass | dead trees, ruins | low visibility fog, green-grey grade |

Per-region Lighting/Atmosphere tweening between zones: no verified guidance found; spike S6. [open]

## 6. Production pipeline (reproducible, Rojo-compatible)

Because Rojo does not sync terrain, store **sources in Git, generate in Studio**:

1. **Layout** per realm: region polygons, POIs, extraction points, spawns (data, validated, stable IDs per ADR-0006).
2. **Heightmap + splat map** (PNG): authored with a licence-cleared tool or our own Luau/Blender noise; stored under `assets/` with provenance.
3. **Terrain generator script** (Studio plugin or command-bar module): reads heightmap and splat map, writes voxels in grid-aligned chunks, assigns material slots. Same input gives same terrain; diffable in review.
4. **Hand polish in Studio** (Terrain Editor) kept to a minimum and recorded; manual edits are not reproducible, so keep a snapshot per milestone.
5. **Scatter**: trees, rocks, grass via chunked server/edit-time placement with CollectionService tags; seeded RNG for determinism; streamed models, not millions of single parts.
6. **Hero meshes**: Blender asset workflow, validation, test-place-only upload (AGENTS.md); no live place modified automatically.
7. **Collision**: simplified collision proxies; avoid per-leaf collision (ENV catalog notes missing proxies [repo]).

## 7. Server-side concerns (large maps)

- Server never assumes clients have the full world (ADR-0014). Raycasts for AI/loot placement against Terrain must tolerate unloaded areas; use server-side data, not client geometry.
- Simulation is bounded near players: wildlife density 8-12 per player, despawn beyond 200-300 studs [repo WILDLIFE-DESIGN].
- Reserved server per raid; party ID travels via validated server-side state, not trusted TeleportData (TeleportData is client-visible) [official].
- MemoryStore may index/queue matchmaking but is not durable authority (docs/ARCHITECTURE.md; ADR 0010 rules) [repo]; durable state stays in profile/DataStore flows. Quotas: 1000 + 120 per concurrent user requests/min, 32 KB values [official].
- Test teleports in a disposable place; Studio teleport testing is limited [official].

## 7a. Run lifecycle across servers (blocking for option B)

Option B splits one run across servers, so it depends on unfinished work. Required before B is accepted:

- **Who creates the run?** docs/EXPEDITION-DESIGN.md section 5a says party runs are created together on the same server, with party formation and normal/Hardcore mode chosen in the settlement. Under B the hub would create the run record and the raid server would execute it. Which server owns the party ID and where the mode is fixed is an **open owner/ADR question**, not a match.
- **State mapping:** map the states Preparing, Deployed, Extracting, Extracted, Dead, Suspended, Abandoned to hub or raid server. Persist the run record **before** teleporting.
- **Ambiguous teleport outcome:** a failed or unknown TeleportAsync means the player left the hub but may not have arrived. Treat as recoverable (retry, rejoin target, timeout to the outcome decided by EXPEDITION-DESIGN Q6/Q15(c), still open; arrival stays unconfirmed until the raid server acknowledges it), never as silent loss or duplicate grant.
- **Durable handoff:** profile session lock and writes across the teleport, extraction transfer back to the hub, and a reconnect target for Suspended runs (a reserved server closes once empty). All depends on #12; all save writes are currently OFF. S5 may only run as a mock until #12 passes.
- **Raid server crash:** recovery per QR-002; items at risk are settled by the receipt ledger flow, not by the raid server alone.
- **Migration:** the current single place holds the settlement (`GreenvalePOIs.HomeBase`) and regions together; DEPLOYMENT.md has PlaceId=0 and GameId=0 (no cloud experience). B needs a multi-place universe and a split of the existing place, done incrementally while preserving the playable game. TeleportService/ReserveServer (S5) and SLIM (S3) only work in a published place; a **disposable published test experience needs explicit owner approval** before creation. No production publish.
- **FR-002 (connected regions):** under B realms connect through hub travel, not walking. Whether that satisfies FR-002 is an owner decision (WS-Q3).
- **PvP:** a cap of 8-24 implies several parties per raid server, so matchmaking and filling reserved servers (MemoryStore queue as index only) are needed. PRD FR-013 rates PvP "could" while PvP is a stated goal; scope is open (EXPEDITION-DESIGN Q10).

## 8. Reuse gate candidates (none adopted)

| Candidate | Use | Status |
|---|---|---|
| Roblox Terrain API, custom material slots, Terrain Editor Generate/Import | ground | native; preferred |
| Terrain Editor heightmap Import | heightmap to terrain | [community] conflicting reports whether available; spike S4 |
| Gaea / World Machine | heightmap authoring | external tools; licence, Community edition limits (reported 1k resolution) unverified |
| Open-source procedural terrain/noise libraries (several DevForum posts) | optional noise | licences unverified; MIT claimed for one non-Terrain generator; not adopted |
| SLIM | distant LOD | official BETA; spike S3 |
| EditableMesh/EditableImage | runtime meshes | restrictions and release status unclear; do not design around it |
| Assistant generative tools (mesh, procedural models, materials) | prototyping props/materials | cap ~10k triangles; moderation/provenance must be recorded |

No tool is installed automatically; each needs licence, pin, and test evidence (docs/REUSE-STRATEGY.md).

## 9. Spikes (disposable test place, evidence required)

| ID | Question | Pass criterion (proposed) |
|---|---|---|
| S1 | 3,000 x 3,000 studs terrain, one realm: server memory, terrain size, join time, client memory | PC target set after measurement; terrain well under 250 MB |
| S2 | Streaming radius / MinRadius vs terrain pop-in and vanishing of thin terrain | no visible holes at chosen radii |
| S3 | SLIM on 5-10 landmark models | distant model visible, memory delta recorded |
| S4 | Heightmap import and `WriteVoxelChannels` generator | reproducible terrain from PNG |
| S5 | Hub to reserved-server raid teleport with party, retry and failure handling (mock persistence until #12; needs approved published test experience) | all party members arrive; failure and ambiguous-arrival paths tested |
| S6 | Per-region Lighting/Atmosphere transition and its cost | smooth, FPS cost recorded |
| S7 | Far-from-origin test (e.g. 5,000 studs) | confirm jitter threshold for our content |

## 10. Risks

- Terrain performance evidence is contradictory [community]; custom terrain client performance rollout is not final. Mitigation: S1/S2, keep terrain thin, mesh landmarks.
- Server memory with five realms in one place: avoided by option B.
- SLIM and EditableMesh are beta/restricted; must not be on the critical path.
- Art scope: five realms vs "Greenvale vertical slice first" (PRD). Build one realm to production quality, with the pipeline, before the others.
- Manual terrain edits are not reproducible; pipeline step 3 limits this.

## 11. Open decisions for the owner

- WS-Q1: Separate Place per realm, or one raid place that loads a realm map by config?
- WS-Q2: Players per raid and target session length (QR-015 proposes 20 min median for first session only).
- WS-Q3: Is a seamless walkable border between realms wanted at all (option C)?
- WS-Q4: **Decided 2026-12-21 (owner):** Ashlands is built second after Greenvale (strongest contrast; see docs/LANDSCAPE-SOLUTION-DESIGN.md LS-1).
- WS-Q5: Approve a new ADR for world topology and map budgets after S1-S5.

## 12. Next steps

1. Owner decides WS-Q1 to WS-Q4, then WS-Q6 to WS-Q8.
2. Run S1, S2, S4 in a disposable place; S5, S3 and the separate-place variant of S10 additionally need an owner-approved published test experience, and S5 runs with mock persistence until #12 passes. S7-S9 and S11 follow after WS-Q6/WS-Q7 are answered. Record evidence in the implementation-plan comment of the relevant issue.
3. Draft ADR "World topology and streaming budget" (update ADR-0014 rather than overlap it).
4. Only then plan the Ashlands kit and generator.

## 13. World variety: fixed maps, procedural maps, battle-royale mode (research addendum)

Sources (accessed 2026-12-21 by research subagents, summaries only, not re-read by hand): techradar.com (Tarkov Ground Zero), thestar.com.my 2026-04-06 (extraction shooters), insider-gaming.com and gamesradar.com (Arc Raiders), arcraiders.com/en/news/new-map-conditions, finalboss.io and pcgamer.com (Hunt), pcgamer.com and ggrecon.com (DMZ end), devforum.roblox.com threads on terrain generation and parallel Luau, create.roblox.com/docs/workspace/streaming and the Terrain class reference.

Evidence is thin: design claims come from search-result summaries of press articles, not developer postmortems or measured data. No source compares authoring cost of variation levers; the ranking below is **[assumed]**.

### 13.1 What the evidence says

- Map knowledge is a durable skill and a durable skill in Tarkov and Hunt (that it also retains players is [assumed]), but also a newcomer barrier [press]. Tarkov added a newcomer map (Ground Zero); Arc Raiders is described as lowering the knowledge gap with readable maps and markers [press, 2026]. Hunt ships new hand-made maps and uses weather/conditions as variation [press]; a Crytek executive was reportedly unsure players accept condition-forced playstyle changes.
- Arc Raiders rotates map conditions (night raid, electromagnetic storm, locked gate, hidden bunker) on the same geometry [official news page; details contradict between outlets].
- Not verified: Dark and Darker's generation method (random module assembly is **unverified**), Marathon, Delta Force, The Cycle. No fatigue data found.
- Extraction plus battle royale: Warzone DMZ (PvPvE extraction inside a BR title) was discontinued after about a year; fans cited cheating and camping, no postmortem found [press]. A shrinking zone trades "leave when ready" tension for forced encounters and shortens looting/PvE time [assumed].
- Roblox: one listed experience (roblox.com/games/101761541378494, unnamed in the research) claims procedural maps with rotating layouts (quality and player count unknown); Dead Rails road generation is discussed on DevForum without developer confirmation. No verified Roblox case study of procedural terrain in a successful extraction game.

### 13.2 Technical feasibility on Roblox

- Terrain writes (`WriteVoxels`, `FillBlock`, `FillBall`, `PasteRegion`) have no "Write Parallel" tag; the common pattern is noise and arrays in Actors, writes on the main thread in small chunks [community]. Anecdotes: about 1,500 x 1,500 studs in roughly 30 s; large Actor gain reported by some, none by others [community]. Estimate for 2,000 x 2,000 studs: tens of seconds of server time [assumed], acceptable behind a loading screen, not in live play. Needs a benchmark.
- Replication cost of server-written terrain (join time, bandwidth) is **undocumented** [gap].
- Determinism: `math.noise` takes no seed (offset inputs); `Random.new(seed)` is reported consistent across platforms [community]; no official guarantee. Server is sole generator; clients never regenerate.
- No official runtime "load terrain from asset" API found; workarounds are `ReadVoxels` tables or a TerrainRegion stored in ServerStorage with `Clear` + `PasteRegion` [community]. DataStore is unsuitable for large voxel data.
- Open-source candidate: github.com/maddoxbouldin/roblox-runtime-terrain (DevForum post 2026-07-11, updated 2026-12-19; license and write method not stated). Reuse gate: not adopted.
- Prefab modules cloned from ServerStorage avoid voxel generation; cost grows with instance count; Atomic groups should stay small [official streaming docs]. No instance limit stated.
- Shrinking zone: server-owned centre and radius, shrunk on a timer, damage ticks about 1 per second from horizontal distance of the root part; clients render visuals only [assumed; no sources found]. Cheap compared with terrain.

### 13.3 Answer: random or learnable maps?

Neither pure option. Recommended **hybrid** (hypothesis for owner decision):

1. **Hand-authored macro layout per realm** (landmarks, chokepoints, volcano, fortress): learnable, builds mastery, one realm at production quality first.
2. **Cheap per-raid variation on the same geometry** (highest value for cost, [assumed]): time of day, weather, realm-specific hazards (ash storm, snowstorm, fog), seeded loot, spawn points, extraction-point subsets, boss/NPC placement, scheduled world events. All seeded on the server, server-authoritative.
3. **Few terrain variants per realm** (for example 2-4 pre-generated seeds of the same macro layout with different secondary features) only after spikes show cost is acceptable; not fully random terrain.
4. **More realms over time** as the main long-term variety lever (five realms are already designed), rather than infinite generation.
5. **Readability for newcomers**: in-game map, markers, safe-ish starter areas (Arc Raiders style), so the knowledge gap does not become a wall.
6. **Fully random runtime terrain**: not recommended for launch: unknown replication cost, estimated (not measured) tens-of-seconds generation, no balance guarantees for loot/extraction/PvP, QA cost per seed. Revisit only if spike S8 shows acceptable generation time and S9 shows balanced seeds.

### 13.4 Battle royale combination

- Keep extraction as the primary loop (loot, extract, keep items). A closing storm as **optional timer** (for example late-raid ash storm in Ashlands that shrinks the safe area and forces extraction) fits the extraction fantasy better than last-survivor wins [assumed]. **Caveat:** the storm is effectively a run timeout, which is still open as EXPEDITION-DESIGN Q15(a) ("Expired"), and it interacts with Suspended runs (Q6, FR-035: disconnect alone must not forfeit loot, and VISION says normal disconnections cause no arbitrary loss). The storm must not kill or strip a Suspended/disconnected character; rule to be decided together with Q15(a) and Q6.
- A pure BR mode (many players, last survivor, no extraction) is a different product: needs larger player counts per server (cap unknown, see WS-Q2), different matchmaking and no persistent loot stakes. Treat as a separate mode after the extraction core; DMZ's fate is a caution, not proof. A BR or PvP-centric mode has no functional requirement today (PRD FR-013 rates PvP "could"; VISION describes the game as cooperative), so it needs a PRD and VISION change approved by the owner first.
- Server authority, anti-cheat and "no duplicate state on reject" rules (AGENTS.md) apply equally; the storm is a server-only rule module.

### 13.5 Added spikes

| ID | Question | Pass criterion (proposed) |
|---|---|---|
| S8 | Runtime generation of a 2,000 x 2,000 stud seeded terrain (Actors compute, main-thread write in chunks): time, hitching, client join cost | generation under an owner-set loading budget (proposed 30 s, to be confirmed); no live-play hitches; client join cost recorded |
| S9 | Seeded raid variation (loot/spawn/extraction subsets, weather) on one fixed terrain | across 100 seeds with fake RNG, no extraction subset or loot table is dominant (balance metrics set before the run); real memorisation effects need playtests, not this spike |
| S10 | Terrain variant swap (`Clear` + `PasteRegion`, or separate reserved-server place) | swap time and memory recorded; the separate-place variant needs the owner-approved published test experience (as S5) |
| S11 | Storm module: server radius, tick damage, extraction pressure | no per-frame cost, deterministic with fake clock; Suspended/disconnected characters are never killed or stripped by the storm (FR-035), and the rule is reviewed against EXPEDITION-DESIGN Q15(a) |

### 13.6 Added owner questions

- WS-Q6: Hybrid (fixed macro layout, seeded variation) as the default, with no fully random terrain at launch?
- WS-Q7: Is a battle-royale mode wanted at all, or only an optional closing storm in extraction?
- WS-Q8: How strongly should new players be helped (visible map, markers) versus a Tarkov-style knowledge barrier?
