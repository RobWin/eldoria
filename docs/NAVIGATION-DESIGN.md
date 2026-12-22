# Navigation design: map screen, waypoint, compass bar, Normal vs Hardcore

Status: first testable version (2026-12-22). Presentation and pure rules only; no durable data, no purchases. Runtime behaviour in Studio is **unverified** until the coordinator playtests it. Evidence labels: **[repo]**, **[official]**, **[assumed]**, **[open]**.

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

- `M` toggles (InputContext/InputAction, `Pressed` event, **[official]** guidance). While the map is open the mouse is freed (Modal backdrop plus a RenderStepped `MouseBehavior.Default` override that exists only while open, like SurvivorCore PanelManager), so first-person/shift-lock no longer swallows the cursor. Close with `M`, `Esc` (unverified in Studio: Roblox may consume Esc) or the X button. In Hardcore, landmark discovery on open is rate-limited to once per 30 s so repeated opening cannot be used as a position probe. The map root is a full-screen `Active` TextButton that sinks mouse input, so map clicks cannot trigger `Tool.Activated` swings (EldoriaCombat). No movement lock in v1.
- Left click sets/moves the single waypoint (clamped into realm bounds). Right click or the **Clear** button removes it. A party ping is future work and must be server-validated (type, finite, inside extents, rate limit).
- Terrain image: pre-baked 128 x 128 cell grid (class char + height char) per realm, drawn once into an `EditableImage` via `WritePixelsBuffer` **[official, EditableImage docs]**; fallback if `AssetService:CreateEditableImage` fails (permission/ID verification): a 32 x 32 pooled `Frame` mosaic from the same sampler. Redraw only when the map opens the first time or the style changes, never per frame. Dynamic markers (player arrow, waypoint, POI pins) are pooled GUI objects updated at most 10 Hz while open.
- Why not ViewportFrame: not all Terrain renders, and `StreamingEnabled` means unloaded areas cannot be raycast on the client **[assumed, per owner brief]**. The grid is baked offline in Studio edit mode.
- Calibration: the map shows corner coordinates and a marker at world origin (0,0); `NavigationMath` has a round-trip transform test.

## 5. Mode ownership and trust

- One mode owner: `GameMode.CURRENT` (ADR 0020, also read by death loss and survival). `NavigationServer.server.luau` reads it once per player and publishes the player attribute `EldoriaNavMode`; no second source. A developer override (`Workspace` attribute `EldoriaNavModeOverride`) is honoured **only when `RunService:IsStudio()`** and is for navigation testing; it does not change survival or loss, so in Studio the two can diverge on purpose. To test fully, flip `GameMode.CURRENT`. The client never toggles the mode. Until the attribute arrives, or if it is not `normal`/`hardcore`, the client uses **hardcore** (fail closed; note `GameMode.rules` falls back to normal, so `NavigationRules.forMode` has its own fail-closed fallback).
- Waypoints are client-local; no remote exists, so there is nothing to validate server-side yet. `NavigationMath.validateWaypoint` (type, finite, inside extents) is the shared validator reserved for the future party ping.
- Honest limit: a modified client always knows its own position. Hardcore gating is a **presentation** and information-design rule, not anti-cheat. Nothing hidden (loot, enemies, extraction) is ever sent to the navigation client.

## 6. Data and generation

- `Eldoria.NavRealmData` holds realms: `{ id, extents {minX,maxX,minZ,maxZ}, gridWidth, gridHeight, classes (rows of chars), heights (rows of chars), pois }`. The shipped file contains the current place (x/z -500..500) with an **empty grid** (flat parchment) and no POIs until the generator output is pasted in.
- POI: `{ id, name, x, z, discovery = "known" | "discover", radius }`. Discovery is computed on the client from the local position and kept for the raid. A live reveal would be a position fix, so in **Hardcore** discovery is evaluated only at the moment the map is opened (never while it is open, never as a visible event), the radius is capped at 40 studs, and the reveal is not announced. In Normal it is also evaluated while open (the arrow is shown anyway). Corner/origin calibration coordinates are shown only in a debug mode (`EldoriaNavDebug` attribute, Studio only), never in Hardcore.
- `scripts/studio/GenerateNavMap.luau` runs in Studio edit mode (command bar / `execute_luau`): raycasts down at each cell (Terrain only, water included) and collects parts tagged `MapPoi` (attributes `PoiId`, `DisplayName`, `Discovery`, `DiscoverRadius`), then writes a ModuleScript `NavRealmData_generated` into `ServerStorage` for review and copy into `src/shared/Eldoria/NavRealmData.luau`. It changes nothing else.

## 6a. Requirement mapping and reuse

Traceability: a row was added to REQUIREMENTS-TRACEABILITY.md with the issue/FR left as "to be assigned" (the sys42 wiki inbox needs owner approval, so no FR file was written). No GitHub issue number is known to this session; the coordinator maps it. Related: EXPEDITION-DESIGN Q10 (owner wants a map or compass to find extraction points, "so wie in ARC Raiders"). **Not in this slice:** extraction points are never drawn here. A later slice may add them from a server-authoritative list of *currently open public* points (never hidden ones); the POI list and the compass dot code accept further marker kinds without change. Reuse decision: native Roblox APIs only (InputAction, EditableImage, GuiObject); UiKit/UiTheme palette reused; no new dependency, no new state owner (waypoint is client presentation state).

Realm extents are data: the shipped default is x/z -500..500, but authored content spans roughly 715 x 1250 studs (WORLD-SCALE-DESIGN), so the generator takes the extents as parameters.

## 7. Files

Shared pure: `NavigationRules`, `NavigationMath`, `NavigationRealm` (validation, discovery, sampler/raster), `NavRealmData`. Client: `EldoriaNavigation.client.luau` (composition root, input, lifecycle), `NavigationCompass`, `NavigationMapView`. Server: `NavigationServer.server.luau`. Tests: `tests/shared/NavigationCases.luau`.

## 8. Test harness for the coordinator

1. Rojo/sync or paste the files into place: shared modules into `ReplicatedStorage/Eldoria`, `NavigationCompass`/`NavigationMapView`/`EldoriaNavigation.client` into `StarterPlayerScripts`, `NavigationServer.server` into `ServerScriptService`.
2. Run `GenerateNavMap.luau` in edit mode, copy output into `NavRealmData` (optional for the first look).
3. Play. `M` opens the map. Flip the mode: set `Workspace` attribute `EldoriaNavModeOverride` to `hardcore` or `normal` (Studio only) **before players join** (the server reads it when each player is added), or change `GameMode.CURRENT` to flip the whole game. Optional: player attributes `EldoriaNavMapKey` (KeyCode name), `EldoriaNavDistance`, `EldoriaNavBeam`, `EldoriaNavDebug` (Studio, Normal only).
4. Check: Hardcore never shows the player arrow or compass dot; Normal does; respawn keeps the waypoint; no errors on reset.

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
- Party pings: important to the owner; **not built in this slice**. They need a server-validated remote (type, finite, inside realm extents via `NavigationMath.validateWaypoint`, rate limit, party membership from server party data) and a decision whether Hardcore shows them on the compass. Proposed as the next task.

## 11. Party pings and teammate identity (plan, owner request 2026-12-22)

Owner: party pings are wanted; every ping and every player needs its own colour or symbol.

- **Identity:** each party member gets a stable slot 1..4 (members sorted by UserId within the party, server-computed) and an appearance `{ colour, symbol }` from a fixed table of four (for example red circle, blue triangle, green square, yellow diamond; colour AND symbol so it is readable for colour-blind players). The same appearance marks that player's pings, their teammate marker on the map and their dot on the compass. Pure module `Eldoria.NavigationParty` (slot assignment, appearance table, message validation); no Instances.
- **Party source:** there is no party system yet. The server reads the player attribute `EldoriaPartyId` (string, set by the future lobby/leader flow). Without it a player is solo; only in Studio, players without an id share one test party so a two-player test works. A single `partyOf(player)` function is the seam to replace.
- **Ping flow:** client sends intent only, one RemoteEvent `NavigationPing` (ReplicatedStorage, created by the server, handler connected before parenting): `{ x, z }`. The server validates: argument is a table with number fields, finite, inside the realm extents (`NavigationMath.validateWaypoint`), per-player rate limit (`CooldownGate`, 1 ping per 2 s, plus a cap of 3 live pings per player: the oldest is replaced), sender has a party. It then fires `NavigationPingEvent` to each party member (including the sender) with `{ senderUserId, slot, x, z, id }`. Clients never address other clients. A client can also clear its own ping (`{ clear = true }`).
- **Teammate positions (map only):** the server sends party members' X/Z at 1 Hz in a `NavigationTeam` event, **only when the raid mode is normal**. In Hardcore the server sends no teammate positions at all, so a modified client cannot show them. Pings (a deliberate act by a teammate) are allowed in both modes.
- **Where pings show:** map: both modes, as the sender's symbol. Compass: only in Normal (rule `partyPingOnCompass`; Hardcore keeps the compass dot-free, flip the rule if the owner wants it). Ping distance is shown like the waypoint distance only where the compass dot is shown.
- **Input:** `P`-less design: a ping is placed from the open map with Shift+Left click (plain left click stays the personal waypoint). A world ping by key is a later slice.
- **Cleanup:** pings expire after 60 s on the client and are removed when the sender leaves (server broadcasts a clear). Connections and pooled markers are destroyed with the session as before.
- **Tests:** slot assignment stable and capped at 4, appearance uniqueness, ping validation (type, NaN, inf, out of bounds, missing party, rate limit with a fake clock, live-ping cap), Hardcore sends no teammate positions, source guards.
