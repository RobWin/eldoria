# Zone mood and weather (phase 1.1)

Maps to FR-002 (explore connected regions) and QR-006 (performance), building blocks BB-017, BB-010, BB-066, BB-067, BB-068; ADR-0006 (data-driven content), ADR-0008 (engine scheduling, cancellable work).

## Reuse decision

- Content validation uses the merged `DefinitionRegistry` (BB-042), injected into `WeatherDefs.build` and `ZoneMoodDefs.build`; no second validator.
- The existing `EldoriaDayNight`/`EldoriaWeatherFX` owners were extended, not duplicated. Native Roblox services only (Heartbeat, attributes, `GetServerTimeNow`, `Random`, `task.delay`); no new dependency.

## Ownership (one writer per property)

| Property | Writer |
| --- | --- |
| `Lighting.ClockTime` | server `WeatherService` |
| weather state (attributes on `ReplicatedStorage.Eldoria.WeatherState`) | server `WeatherService` |
| `Clouds` instance creation | server `EldoriaDayNight` (no property values) |
| Atmosphere Density/Haze/Glare, Clouds Cover/Density, `Lighting.Brightness` | client `WeatherApplier` only |
| Atmosphere instance | authored in Studio |
| `Workspace.GlobalWind`, `EldoriaRegionBloom`, `EldoriaRegionSunRays` (combined place "four" only) | client `EldoriaAtmosphere` only |
| `Lighting.ExposureCompensation`, `OutdoorAmbient`, `Ambient` (combined place "four" only) | client `EldoriaAtmosphere` only: a night lift (`AtmosphereDefs.nightLift`, 0 until 16:30, 1 from 18:00 to 6:00, 0 from 7:30) blends them from the values captured at start towards exposure 0.6, outdoor 120/125/145 and ambient 95/95/110, per channel never below the base, independent of region; restored on stop. Look UNVERIFIED in Studio. |

Attributes: `WeatherState`, `WeatherPrev`, `WeatherSeq`, `WeatherStart` (server time), `WeatherDuration`. `WeatherPrev` extends the design so a late joiner reproduces the transition. The `WeatherChanged` remote was removed in the commit that switched the client over.

## Parity with the old behaviour

End values equal the old table (tested field by field, plus the Brightness formula at every 0.1 h). Differences, stated explicitly: the first state snaps to Clear instead of tweening from the Studio-authored values over 10 s; the applier writes at 10 Hz instead of every frame; weather selection uses a per-server seeded `Random` (the seed is logged) instead of unseeded `math.random`; the rotation delay keeps the 150..300 s range.

## Evidence (2026-12-21)

Lune tests (`tests/shared/WeatherDefsCases`, `MoodBlendCases`, `WeatherServiceCases`, `WeatherApplierCases`), stylua, selene, compile-source, luau-lsp analyze, both `rojo build` commands and the source inventory. See the delivery report for output.

## Rotating skies

Each server picks a skybox from a weighted pool and publishes it as the attribute `SkyId` on the same `WeatherState` instance, so every client of that server shows the same sky. Content: `src/shared/Eldoria/SkyDefs.luau` (validated by the injected `DefinitionRegistry`; invalid content only skips the sky, weather keeps running on server and client). Texture ids, creators and licences: "Rotating skies" in `assets/catalog/roblox-asset-ids.md`. Only the six `Skybox*` textures are used; no sun, moon or CelestialBodies values.

| Pool | Place | Base sky weights | Rain sky |
| --- | --- | --- | --- |
| Humans | human realm, sandbox/unknown place | Morning 50, Original 25, Sunset 25 | Gloomy |
| Hub | hub | Morning 50, Original 25, Sunset 25 | Gloomy |
| Elves | elf realm | Sunset 50, Morning 50 | none (base stays) |
| Dwarves | dwarf realm | Morning 60, Gloomy 40 | none |
| Orcs | orc realm | Gloomy 1 | none |

`Original` has no faces: the client restores the place's own Sky. `Epoch` is defined but in no pool and never a rain sky (build rejects it).

Swap rule (`WeatherService`, own `Random`, so the weather sequence for a seed is unchanged): a base sky is picked at start. On each weather rotation, if at least 600 s passed since the last base roll and the previous or new state rains (`precipitationRate > 0`), the base is re-rolled. The wanted sky is the pool's rain sky while it rains, else the base. Leaving rain publishes the change at once; entering rain publishes it after the 10 s transition (clouds closed); a rotation with no rain on either side never swaps. The sky step runs under `pcall` after the next rotation is scheduled, so a failing sky step cannot stop the weather.

Ownership: server `WeatherService` writes `SkyId` only; client `SkyApplier` is the only writer of the `Skybox*` properties (a source-text test scans `src`). It captures the place Sky's six values once before its first write, preloads the six textures via `ContentProvider:PreloadAsync` (in `task.spawn`) before writing, lets the latest request win, and applies anyway after a preload error or 15 s. It creates a Sky only after 30 s without finding one and only for a non-Original sky; Original removes a Sky it created.

Limits: no crossfade (single write); day skies are also shown at night; painted suns may clash with the real sun. 

Studio visual check (2026-12-23, throwaway `rojo build` place with baseplate, default Sky and Atmosphere; sandbox role; SkyId and weather forced via attributes, one client, one camera spot):

- Morning, Sunset and Gloomy textures loaded and swapped; noon Clear is readable with each.
- Morning at midnight: the day sky is darkened to a near-black starry sky, not visibly a day sky.
- Rain with Gloomy: the sky is almost fully covered, so a swap at that moment would be hidden.
- The first Gloomy sky (model 342698420) showed thin dark seam lines where the cube faces meet (also in Rain), so it was replaced by "Stormy Cloudy Sky" (model 18703352112, a single Sky object, no scripts). The replacement showed no seams at noon towards all four side corners, straight up and straight east; at midnight it darkens to a starry sky and in Rain it is covered. The bottom face is hidden by the ground and was not inspected. Midnight and Rain were checked in one direction each. Morning and Sunset showed no seams in the view checked.
- Sunset has a painted sun near the horizon that does not match the real sun at noon.
- The coloured band at the horizon also appears with Original, so it comes from the empty test place, not the skies.

Not checked: Sunset at midnight, Morning and Sunset in Rain, the realm places' own lighting, the swap seen live, a late joiner, and Epoch (in no pool).

## Known gaps

- No native Studio test of the applier or of the composition roots (no harness). The manual check is only partial (see "Studio check result"): it ran in the shared draft place "Eldoria", not in a disposable copy (a deviation from AGENTS.md); step 5 (second client / late joiner) is still open; frame times were taken only in Studio (capped at 60 FPS) and QR-017 is not measured.
- No zone region data: every client uses the neutral mood; `greenvale` values are [assumed] tuning values.
- A `WeatherChanged` RemoteEvent already in the Studio place is unused and was not removed.
- The implementation-plan comment on the GitHub issue was not updated (no push/network in this slice).
- Emitters already placed by the old generators are not removed by code and must be disabled in Studio: `workspace.Ambiente_VierReiche` emitters fireflies, leaves, dust; `workspace.VR_Showcase` (folder `Stimmung`) Laub, Gluehwuermchen. The emitters mist (lake fog, `tools/studio/vr_ambience.luau`), embers and smoke stay.

## Manual check plan (disposable copy; partly done, see result below)

Run by the owner or a session with a disposable Studio place, never the published place "Eldoria". Prerequisite: the branch built with `rojo build default.project.json --output builds/code-snapshot.rbxl`, or served into a copy, with an Atmosphere in Lighting.

1. Play (Client and Server views). Output shows `[Eldoria] Weather seed N` and, on start, `Weather changing to Clear`.
2. `ReplicatedStorage.Eldoria.WeatherState` exists; attributes `WeatherState`, `WeatherPrev`, `WeatherSeq`, `WeatherStart`, `WeatherDuration` are set; `WeatherSeq` rises on each change (150..300 s; shorten temporarily only in the copy).
3. Client view: Atmosphere Density/Haze/Glare, Clouds Cover/Density and Lighting.Brightness change on a weather change (about 10 s Quad Out, Brightness steps at once). Server view: none of them change after the start.
4. Rain and Storm: rain particles follow the camera (not while the sunny sample mood is active: `SoundDirector.perceivedWeather` treats Rain and Storm as dry for this client, and the script refreshes when the player attribute `EldoriaSampleMood` changes; the server weather is unchanged); after a dry state the particles stop and RenderStepped is no longer connected.
5. Late joiner: a second client joining mid-transition starts at the right point; joining later shows the final values.
6. No `WeatherChanged` remote is created; no warnings from `WeatherApplier` about Atmosphere/Clouds.
7. Capture before/after screenshots and frame time on the reference PC (QR-017 is measured separately).

Record the result in the issue plan comment; tick nothing without this evidence.

## Studio check result (reported by the integration test session, 2026-12-21)

Reported by another session, not run by the author of this slice: Eldoria draft place (version 45, unpublished), integration build 6ebe468 synced via Rojo, one player, Studio play. That build predates the last applier commit (instance read-back and late-instance retry), which is therefore not covered.

| Step | Result |
| --- | --- |
| 1 seed and first weather log | pass |
| 2 `WeatherState` attributes, `WeatherSeq` 1 to 3 (Clear to Rain after 152 s, back after 140 s) | pass |
| 3 server never changes Atmosphere/Clouds/Brightness; client eases to the Rain targets in about 10 s and back | pass |
| 4 rain emitters on during Rain, gone after Clear; RenderStepped disconnect not inspectable | pass (partly) |
| 5 late joiner | not run (needs two clients) |
| 6 no `WeatherChanged`, no applier warnings | pass |
| 7 screenshots and frame time | partial (see below) |

Brightness readings of 0.875 and 2.41 on Clear are consistent with the day/night factor (2.5 x (0.35 + 0.65 x day factor)). Steps 5 and 7 stay open; do not tick them in the issue plan.

### Step 7 partial evidence (reported by the integration test session)

Draft place saved as version 57 (not published), code = the integration branch containing this weather branch. Single client in Studio, capped at 60 FPS: Clear 59.9 fps (avg 16.6 ms, worst 18.5 ms); Rain 60.0 fps (avg 16.6 ms, worst 18.6 ms). Rain was forced by setting the `WeatherState` attributes on the server (`state=Rain`, `prev=Clear`, `seq+1`, `start=now`), because two random runs (215 s and 280 s) rotated to Cloudy/Clear only. During the forced Rain: one active emitter, Atmosphere Density about 0.50, Haze about 3.5, Brightness 0.56, one screenshot at the village spawn (fog, darker sky).

Deviation: both Studio sessions (draft versions 45 and 57) ran in the shared draft place "Eldoria", not in a disposable copy, and saving those draft versions changed that shared place. AGENTS.md requires a disposable Studio place. The v57 session did not reach Rain by random rotation (215 s and 280 s runs), so Rain was forced via the `WeatherState` attributes at runtime; the earlier v45 session did reach Rain naturally at 152 s. Studio caps at 60 FPS, so headroom is hidden and QR-017 is not measured.

Limits: one client, no natural rotation into Rain in the v57 session (215 s and 280 s runs; v45 reached Rain naturally at 152 s), the 60 FPS cap hides headroom, no before/after pair and no reference-PC QR-017 measurement. Step 7 therefore stays open; step 5 (late joiner, two clients) is still not run.

## Region mood in the combined place "four"

Only in the combined place (`PlaceConfig` key `four`; role `realm`) the client mood follows the local player's position; every other place keeps the neutral zone mood and the server sky unchanged. Maps to FR-002; building blocks BB-066 and BB-068; ADR-0006 (data-driven content).

Reuse decision: no new framework or state owner. The existing seams are extended: `ZoneMoodDefs` (rows + optional grade fields, validated by the injected `DefinitionRegistry`), `MoodBlend` (weighted offsets, now also a weighted grade), `SkyDefs` (data table region + server sky -> sky), `WeatherApplier` (its `zoneWeights` dependency, previously a stub) and `SkyApplier` (its `readSkyId` dependency). WeatherApplier stays the only writer of Atmosphere/Clouds/Brightness and SkyApplier the only writer of the Sky. New code: `RealmRegions` (pure polygons and weights) and `RegionGrade` (a small applier with its own `ColorCorrectionEffect`; the Underwater FX and ScreenFx keep theirs). Native services only (Heartbeat, `ColorCorrectionEffect`).

- `src/shared/Eldoria/RealmRegions.luau`: four polygons (x, z) from the region design data of the place, precedence dwarves > elves > orcs > humans. `weights(x, z)` is normalised and never all zero; the weight falls linearly over +-500 studs around a border (signed distance to the polygon). Positions outside +-8000 are clamped to the map edge. `dominant(x, z, previous)` keeps the previous region until another leads by 0.1 weight.
- Region moods (`region_humans`, `region_elves`, `region_dwarves`, `region_orcs`) are [assumed] tuning values on top of the weather. Atmosphere offsets (density / haze): humans -0.11 / -0.6, elves -0.12 / -0.3, dwarves -0.10 / -0.3, orcs -0.10 / +0.2. Other character: humans warm gold (brightness x1.08); elves lightest (x1.18), mint tint, rich colours; dwarves bright snow light (x1.10), more cover (+0.12), ice-blue; orcs least bright (x1.0), ember-red tint. Tests check that every weather state stays in range and above half its brightness, and that Clear density is at most 0.25 in every region.
- Distant backdrop: the backdrop outside the map needs high graphics quality to show. Its visibility was checked only in Clear weather at about density 0.24 / haze 1.0. The other regions' density/haze pairs (notably orcs, whose Clear haze is 1.7) were not checked against the backdrop. Cloudy weather gives about the old Clear density, so the backdrop is expected to be less visible there; not checked.
- Sky: humans keep the server sky; elves Sunset unless the server sky is the rain sky (Humans pool rain sky, Gloomy); dwarves Morning, rain Gloomy; orcs Gloomy. The sky follows the dominant region (hysteresis), so a border does not flip it.
- Grade: `RegionGrade` blends the grades by the region weights, eases with a 1.5 s time constant, writes at 10 Hz, is disabled while submerged (as ScreenFx) and is destroyed with the script. The root computes the region state once per 0.1 s tick and shares it between the weather zone weights, the sky and the grade.
- Atmosphere: `EldoriaAtmosphere` + `RegionAtmosphere` (data `AtmosphereDefs`) add around the player at 5 Hz, blended by the same weights, only drifting fog (`AtmosphereDefs.ACTIVE_LAYERS` allow-list: ElvesMist, DwarvesMist, OrcsHaze) and the falling leaves (`LEAVES_ENABLED`, client leaf pool, humans and elves). Fireflies, dust, pollen, fluff, snow, ice glint, ash and embers stay OFF by owner decision (2026-12-29, after 2026-12-28); their layer data stays and is switched on by adding its key to the allow-list. Still running per region: `workspace.GlobalWind` (this script is its only writer, restored on stop) and its own `BloomEffect` and `SunRaysEffect`, each only if Lighting has none after loading. Budget with every layer on: at most 370 particles (emission ledger) + 30 leaf parts; rain has its own emitter outside this budget. Post effects (and the particles, if switched on) are off while `UnderwaterState` is submerged, which only happens while the underwater FX switch is on. Particles do not collide, so snow and ash also fall under roofs.

Evidence: Lune tests `tests/shared/AtmosphereCases.luau` (atmosphere) and `tests/shared/RegionMoodCases.luau` (weights, deep points, the four castle POIs of `NavRealmData` "four", border blend, bounds, hysteresis, mood rows, grade blend, sky mapping, applier lifecycle with fakes, root source guards).

Limits: no native engine test run; the only Studio visual check is the backdrop visibility above (Clear, about density 0.24 / haze 1.0); the other mood values are not tuned visually; the sky swap at a border is a single write (no crossfade) and re-preloads; polygons were not compared with the built terrain.
