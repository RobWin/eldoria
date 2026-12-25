# Navigation design: map screen, waypoint, compass bar, Normal vs Hardcore

Status: first testable version (2026-12-22). Presentation and pure rules only; no durable data, no purchases. Nothing of it has run in Studio; runtime behaviour is **unverified**. Evidence labels: **[repo]**, **[official]**, **[assumed]**, **[open]**.

## 1. Goals and constraints

- A key (default `M`, rebindable) opens a map; the player sets one personal waypoint and is helped to find it (beginners).
- A Battlefield-style compass bar at the top centre: heading degrees, N/E/S/W and intercardinals, a dot at the waypoint bearing, **no distance** on the bar.
- Normal (easy) and Hardcore differ in how much help the player gets.
- PC first (mouse and keyboard). Server owns the mode; clients get a snapshot **[repo AGENTS.md, ADR 0004/0005/0011, ADR 0020]**.
- Never reveal hidden extraction points, loot, enemies or other players on any map. Teammates later, only from server-authoritative party data.

## 2. Mode differences

Mode ids reuse `GameMode` (`normal`, `hardcore`, ADR 0020). Rules live in `Eldoria.NavigationRules` as data.

| Aspect | Normal (easy) | Hardcore |
|---|---|---|
| Map style | Full stylized terrain map | Paper-style map: parchment, no live player marker |
| Own position and heading on map | Yes, live arrow | **No** (never drawn, never computed for the UI) |
| POI labels | Known landmarks always; others once discovered (within radius) | Only discovered landmarks (within radius, this raid) |
| Waypoint on map | Marker | A personal **note** pin (drawn on paper, no guidance) |
| Compass bar | Heading, cardinals, ticks | Heading, cardinals, ticks (see options below) |
| Waypoint dot on compass | Yes | **No** |
| In-world beam | Optional setting (default off), only inside compass FOV | Never |
| Distance readout | **Yes, in both modes** (owner 2026-12-22, revised): small text next to the heading box under the compass and on the map panel, never on the bar itself; player can switch it off | Same; in Hardcore it is the only guidance a waypoint note gives |
| Persistence | Waypoint lives for the raid (client memory) | Same |

### Hardcore compass options

| Option | Effect | Cost |
|---|---|---|
| A. Heading-only compass always on (**recommended for v1**) | Player knows facing, must still locate themselves by landmarks and the paper map | None; simplest; keeps the compass useful for orienting the paper map |
| B. Compass gated behind a pickup item | Strongest hardcore feel, items create loot value | Needs inventory/item integration and a server-owned flag; later slice |
| C. No compass at all | Purest, but harsh with a paper map that has no position | Bad first-time experience |

Recommendation: A now; B as an owner decision later (the rules table has a `compass` field: `"off" | "heading" | "full"`, so B only adds a gate).

## 3. Compass bar

- Heading = camera look vector projected on XZ, `atan2` into degrees. Convention: **0 = North = world -Z**, 90 = East = +X (Roblox default forward is -Z; the map uses the same convention, documented in `NavigationMath`).
- Window of 180 degrees (±90) over the bar width; ticks every 15 degrees, a longer tick and label every 45 (N, NE, E, SE, S, SW, W, NW), degree numbers every 30, current heading boxed in the centre.
- Waypoint dot at the signed bearing difference mapped to the bar. Outside the visible window the dot is **clamped to the bar edge as a dimmed edge marker** (not hidden): the player learns which way to turn. No distance text.
- Update: one `RunService.RenderStepped` connection, only while the bar is visible, only when the heading changed by more than 0.1 degrees or the waypoint changed; the work is a fixed pool of N label/tick frames repositioned (no creation per frame, no table allocation per frame). Options considered: Heartbeat/throttled event (visible stutter when turning), property change signal on the camera CFrame (fires every frame anyway). Decision: gated RenderStepped. Bounded cost: about 25 frames, no raycasts.

## 4. Map screen

- `M` toggles (InputContext/InputAction, `Pressed` event, **[official]** guidance). While the map is open the mouse is freed: the backdrop is Modal and tagged `EldoriaCursorPanel`, and `EldoriaMovement`, the one owner of the mouse lock, releases it while a tagged GuiObject is visible. The map view has no mouse override of its own. Close with `M`, `Esc` (unverified in Studio: Roblox may consume Esc) or the X button. In Hardcore, landmark discovery on open is rate-limited to once per 30 s so repeated opening cannot be used as a position probe. The map root is a full-screen `Active` TextButton that sinks mouse input, so map clicks cannot trigger `Tool.Activated` swings (EldoriaCombat). No movement lock in v1.
- Left click sets/moves the single waypoint (clamped into realm bounds). Right click or the **Clear** button removes it. A party ping is future work and must be server-validated (type, finite, inside extents, rate limit).
- Terrain image: pre-baked 128 x 128 cell grid (class char + height char) per realm, drawn once into a 512 x 512 `EditableImage` via `WritePixelsBuffer` **[official, EditableImage docs]**, sampled bilinearly between cell centres with relief shading and written in bands of 64 rows (first band at once, one more per frame); fallback if `AssetService:CreateEditableImage` fails (permission/ID verification): pooled `Frame`s from the same grid: up to 128 x 128 cells with horizontal runs of equal colour merged into one Frame (`NavigationRealm.fallbackRuns`), height banded to 8 shades, isolated single-cell class specks removed once, at most 4096 Frames (else a 64 x 64 raster). Redraw only when the map opens the first time or the style changes, never per frame. Dynamic markers (player arrow, waypoint, POI pins) are pooled GUI objects updated at most 10 Hz while open.
- Why not ViewportFrame: not all Terrain renders, and `StreamingEnabled` means unloaded areas cannot be raycast on the client **[assumed, per owner brief]**. The grid is either baked offline in Studio edit mode or surveyed by the server at run time (section 6).
- **Extraction points ("Exit").** During a run the map draws every point of the player attribute `ExpeditionExtractPoints` as a ring labelled "Exit", in both modes (the points are public; owner request: exits should be on the 2D map so waypoints find them). A left click within 10 pixels of an exit takes the exit's exact x/z for the waypoint (and for the party ping). Without a run there are no markers.
- **Waypoint and run HUD.** The client writes the waypoint as the client-only attribute `EldoriaNavWaypoint` (Vector2); the server never reads it. When it lies within the extraction radius of an exit, the HUD arrow, distance and extraction marker (ring of neon segments on the terrain, posts, beam, label) show that exit, otherwise the nearest one, and the optional navigation beam is not drawn there. The run HUD's arrow to an exit is the same in both modes, so in Hardcore it too follows a waypoint set on an exit.
- Calibration: the map shows corner coordinates and a marker at world origin (0,0); `NavigationMath` has a round-trip transform test.

## 5. Mode ownership and trust

- One mode owner: `GameMode.CURRENT` (ADR 0020, also read by death loss and survival). `NavigationServer.server.luau` reads it once per player and publishes the player attribute `EldoriaNavMode`; no second source. A developer override (`Workspace` attribute `EldoriaNavModeOverride`) is honoured **only when `RunService:IsStudio()`** and is for navigation testing; it does not change survival or loss, so in Studio the two can diverge on purpose. To test fully, flip `GameMode.CURRENT`. The client never toggles the mode. Until the attribute arrives, or if it is not `normal`/`hardcore`, the client uses **hardcore** (fail closed; note `GameMode.rules` falls back to normal, so `NavigationRules.forMode` has its own fail-closed fallback).
- Waypoints are client-local; no remote exists, so there is nothing to validate server-side yet. `NavigationMath.validateWaypoint` (type, finite, inside extents) is the shared validator reserved for the future party ping.
- Honest limit: a modified client always knows its own position. Hardcore gating is a **presentation** and information-design rule, not anti-cheat. Nothing hidden (loot, enemies, camps) is sent for the map: the survey publishes terrain only, and the extraction points are the public list the run already publishes.

## 6. Data and generation

- `Eldoria.NavRealmData` holds realms: `{ id, extents {minX,maxX,minZ,maxZ}, gridWidth, gridHeight, classes (rows of chars), heights (rows of chars), pois }`. `NavRealmData.forPlace(role, realmName)` picks one per place: the sandbox keeps `greenvale` (x/z -500..500), the Humans realm has `humans` (x/z -8000..8000, **[assumed]** from the realm size in HUB-HIDEOUT-DESIGN, not measured). The hub and the other realms have no data: there is no map and no compass there, and party pings are off. Both shipped grids are **empty** and there are no POIs.
- **Run-time survey.** When the grid of the place's realm is empty, `NavigationSurveyServer` casts one terrain-only ray (water included) per cell of a 128 x 128 grid, spread over frames with about 2 ms per frame, and publishes the rows once as the StringValue `ReplicatedStorage.NavigationTerrain` (about 33 KB). The map shows parchment until the client has received and validated it, then redraws once. A baked grid wins. A cell without terrain is drawn as water. The server logs one line with the number of cells with terrain and their X and Z span, and warns once for each published extraction point outside the extents. At 16000 studs one cell is 125 studs wide, so small features do not show.
- POI: `{ id, name, x, z, discovery = "known" | "discover", radius }`. Discovery is computed on the client from the local position and kept for the raid. A live reveal would be a position fix, so in **Hardcore** discovery is evaluated only at the moment the map is opened (never while it is open, never as a visible event), the radius is capped at 40 studs, and the reveal is not announced. In Normal it is also evaluated while open (the arrow is shown anyway). Corner/origin calibration coordinates are shown only in a debug mode (`EldoriaNavDebug` attribute, Studio only), never in Hardcore.
- `scripts/studio/GenerateNavMap.luau` runs in Studio edit mode (command bar / `execute_luau`): raycasts down at each cell (Terrain only, water included) and collects parts tagged `MapPoi` (attributes `PoiId`, `DisplayName`, `Discovery`, `DiscoverRadius`), then writes a ModuleScript `NavRealmData_generated` into `ServerStorage` for review and copy into `src/shared/Eldoria/NavRealmData.luau`. It changes nothing else. The class table and height alphabet come from `NavigationRealm`, the same as for the survey.

## 6a. Requirement mapping and reuse

Traceability: a row was added to REQUIREMENTS-TRACEABILITY.md with the issue/FR left as "to be assigned" (the sys42 wiki inbox needs owner approval, so no FR file was written). No GitHub issue number is known to this session; the coordinator maps it. Related: EXPEDITION-DESIGN Q10 (owner wants a map or compass to find extraction points, "so wie in ARC Raiders"). Extraction points are drawn from the server's list of public points of the running expedition (section 4); hidden points do not exist in that list and none are added by navigation. **Not in this slice:** exit countdowns or closed exits, exit dots on the compass other than the waypoint dot, map data for the Elves, Dwarves and Orcs realms, and a map in the hub. Reuse decision: native Roblox APIs only (InputAction, EditableImage, GuiObject, terrain raycasts in `GroundProbe`); UiKit/UiTheme palette reused; no new dependency, no new state owner (waypoint is client presentation state).

Realm extents are data: the sandbox default is x/z -500..500, but authored content spans roughly 715 x 1250 studs (WORLD-SCALE-DESIGN), so the generator takes the extents as parameters.

## 7. Files

Shared pure: `NavigationRules`, `NavigationMath`, `NavigationRealm` (validation, discovery, sampler/raster), `NavRealmData`. Client: `EldoriaNavigation.client.luau` (composition root, input, lifecycle), `NavigationCompass`, `NavigationMapView`. Server: `NavigationServer.server.luau`, `NavigationPartyServer.server.luau`, `NavigationSurveyServer.server.luau` (with `GroundProbe.surfaceAt`). The run HUD `EldoriaExpedition.client.luau` reads the waypoint hand-over. Tests: `tests/shared/NavigationCases.luau`.

## 8. Test harness for the coordinator

1. Rojo/sync or paste the files into place: shared modules into `ReplicatedStorage/Eldoria`, `NavigationCompass`/`NavigationMapView`/`EldoriaNavigation.client` into `StarterPlayerScripts`, `NavigationServer.server` into `ServerScriptService`.
2. Optional: run `GenerateNavMap.luau` in edit mode (with the shared modules in place) and copy the output into `NavRealmData`; without it the server surveys the terrain at run time.
3. Play. `M` opens the map. Flip the mode: set `Workspace` attribute `EldoriaNavModeOverride` to `hardcore` or `normal` (Studio only) **before players join** (the server reads it when each player is added), or change `GameMode.CURRENT` to flip the whole game. Optional: player attributes `EldoriaNavMapKey` (KeyCode name), `EldoriaNavDistance`, `EldoriaNavBeam`, `EldoriaNavDebug` (Studio, Normal only).
4. Check: Hardcore never shows the player arrow or compass dot; Normal does; exits during a run are covered by [RUN-SLICE-PLAYTEST](RUN-SLICE-PLAYTEST.md); respawn keeps the waypoint; no errors on reset.

## 9. Owner questions

1. Hardcore compass: option A (heading), B (item) or C (none)?
2. ~~Distance~~ Decided: distance in both modes.
3. Is "discover by proximity" right for POI names, or should some landmarks be known from the start (e.g. the hub)?
4. Mode choice UI in the lobby: per raid, per party, per player?
5. Party pings: wanted at all, and visible on the compass in Hardcore?

## 10. Owner decisions (2026-12-22)

- Hardcore compass: option A (heading only), as recommended.
- Distance: shown in BOTH modes (first answer was "leave out", then revised the same day: "I need a distance marker in every mode so I know how far to walk"). In Hardcore this is the only help a waypoint gives; there is still no dot, no arrow, no beam.
- Landmarks: a few major landmarks are visible from the start in both modes (POI flag `landmark = true`, shown even in Hardcore); other POIs follow the discovery rules.
- The party leader chooses the mode when the group forms (lobby flow, not built yet; the server keeps owning the mode).
- Party pings: important to the owner; **built in section 11** (server-validated remote, rate limit, party data from `EldoriaPartyId`). Hardcore shows pings on the map but not on the compass (rule `partyPingOnCompass`, flip if wanted).

## 11. Party pings and teammate identity (built, advisor-reviewed)

Owner: party pings are wanted; every ping and every player needs its own colour or symbol.

- **Identity:** slots 1..3 (party size 3, owner decision 2026-12-22; the appearance table keeps a fourth entry), **lowest free slot, kept until the member leaves** (no recolouring when others join or leave). Appearance = colour AND symbol (red circle, blue triangle, green square, yellow diamond; `NavigationParty.APPEARANCES`). The same appearance marks that player's ping and teammate marker on the map and the ping dot on the compass.
- **Pure core:** `Eldoria.NavigationParty` owns slots, validation (injected `NavigationMath.validateWaypoint`), the per-user rate limit (2 s, shared by ping and clear, a rejected message still counts), one live ping per slot (a new ping replaces the old), 60 s expiry, recipients, and the Hardcore gate for teammate positions (`teamSnapshot` returns nil unless `rules.mapShowsTeammates == true`; unknown rules fail closed). Tested with a fake clock.
- **Party source:** no party system exists yet. `NavigationPartyServer.server.luau` reads the player attribute `EldoriaPartyId` (string, max 64) that the future lobby/leader flow sets; without it the player is solo, except in Studio where everyone shares a test party. `partyOf()` is the seam to replace. A changed attribute moves the player; leaving clears their ping for the party.
- **Remotes:** `NavigationPing` (client to server, intent only: `{x,z}` or `{clear=true}`), `NavigationPingEvent` and `NavigationTeam` (server to client). The handler is connected before parenting and wrapped in pcall. Clients never address other clients; the sender slot comes from the server.
- **Teammate positions:** the server sends them at 1 Hz **only to receivers whose mode rules allow it (Normal)**; the 1 Hz loop runs only while parties have members. Hardcore receives the roster without positions. Honest limit: characters replicate anyway, so this is information design, not anti-cheat. The client also ignores positions when its rules forbid them.
- **Where pings show:** map in both modes; compass dot only in Normal (`partyPingOnCompass`). No ping distance.
- **Input:** Ctrl+left click on the open map pings, Ctrl+right click clears your ping (Shift is not used because it triggers sprint). Plain click stays the personal waypoint.
- **Not done:** world ping by key, party names next to symbols, teammate dots on the compass, a real party/lobby source.
- **Existing guards:** `WorldGrantRulesCases` and `InventoryCommandsCases` count remote creations in `src` (4); they now skip `NavigationPartyServer`, whose three remotes are counted by `NavigationCases`.

## 12. Enemy marks for the party (#345)

Built and tested in Lune. A Studio run with two clients (before the see-through sight fix) verified mark, remove, move, wall, range, death and map ping. **Not run in Studio:** the physical mouse wheel, streaming, expiry, the Elf/Dwarf icons, the new see-through rule and the new badge height.

- **Input:** middle mouse marks the living enemy under the cursor (screen centre while the mouse is locked), else the nearest one within 40 pixels that no world block hides from the camera. Invisible parts without collision (harvested nodes, taken pickups) are seen through, see the server check. The same enemy again removes the mark, another enemy replaces it. Ignored while the map is open.
- **Server check:** the client sends `{ kind = "mark", enemy = Model }` over the existing `NavigationPing` remote. `NavigationParty.mark` rejects: no party, faster than `markIntervalSeconds` (0.5 s, own timer, a rejected message counts), not a living direct child of `Workspace.Enemies`, farther than `markRangeStuds` (120), or a world block between the player's head and the enemy's body and head. Characters and enemies never block (`EnemyMarkProbe`). Invisible non-colliding parts (CanCollide false, Transparency 0.9 or more) are stepped through by re-casting with the part excluded (`SightRay`, at most 16 casts, fail closed, shared by the server ray and both client rays; the see-through rule of `EnemyHost`, which keeps its own 4-step loop). The camera can look over a wall that the character cannot; the server then rejects the mark without a message.
- **Lifetime:** one mark per player, several players may mark one enemy. A mark ends when the enemy dies or despawns, when its owner removes it or leaves or changes the party, and after a safety cap of 10 minutes (`markLifetimeSeconds`). An attack by anyone does not end it.
- **Snapshots:** `NavigationPingEvent` `{ kind = "marks", marks }` carries all marks of the party on every change and once a second, also when empty. An enemy that is not streamed in arrives as nil; its badge returns with the first snapshot after it streams in.
- **Badge:** `EnemyMarkBadges` draws one small badge per marking player side by side: the race icon (the server reads `RaceId` at the moment of marking; the slot symbol when there is no icon) in a ring of the slot colour, no names. The row hangs 0.5 stud over the top of the enemy (the higher of root part and Head; without a Head from the health bar height; never higher than 1.4 studs under the health bar), `NavigationParty.badgeOffsetY`. The enemy nameplate sits above the health bar, so the row has a fixed pixel size and can reach the health bar from a distance. Then (about 10 Hz, only while marks exist) the row moves to the right of the visible bar, vertically centred on it (`NavigationParty.badgeBeside`, with a 6 px hysteresis; the low spot again when the bar is hidden or beyond its MaxDistance). Not yet run in Studio. An enemy's spoken line can briefly cover the same area. Badges are shown in both modes and through walls: a mark is a deliberate act of a teammate, like a ping. The client cannot remove a mark that is hidden behind a wall; it can only remove one it can see again, and marking another enemy replaces it.
- **Limits:** live servers without `EldoriaPartyId` have no party, so every mark is rejected there until the party flow exists (#162); in Studio all players share one test party. Places without realm map data (hub, Elves, Dwarves, Orcs) start neither the party server nor the navigation client, so there are no marks. A leader's mark and automatic attack on it wait for #162 to #166.
