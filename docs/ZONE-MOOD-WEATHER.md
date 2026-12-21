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

Attributes: `WeatherState`, `WeatherPrev`, `WeatherSeq`, `WeatherStart` (server time), `WeatherDuration`. `WeatherPrev` extends the design so a late joiner reproduces the transition. The `WeatherChanged` remote was removed in the commit that switched the client over.

## Parity with the old behaviour

End values equal the old table (tested field by field, plus the Brightness formula at every 0.1 h). Differences, stated explicitly: the first state snaps to Clear instead of tweening from the Studio-authored values over 10 s; the applier writes at 10 Hz instead of every frame; weather selection uses a per-server seeded `Random` (the seed is logged) instead of unseeded `math.random`; the rotation delay keeps the 150..300 s range.

## Evidence (2026-12-21)

Lune tests (`tests/shared/WeatherDefsCases`, `MoodBlendCases`, `WeatherServiceCases`, `WeatherApplierCases`), stylua, selene, compile-source, luau-lsp analyze, both `rojo build` commands and the source inventory. See the delivery report for output.

## Known gaps

- No native Studio test of the applier or of the composition roots (no harness); no manual check in a disposable place, no screenshots or frame times.
- No zone region data: every client uses the neutral mood; `greenvale` values are [assumed] tuning values.
- A `WeatherChanged` RemoteEvent already in the Studio place is unused and was not removed.
- The implementation-plan comment on the GitHub issue was not updated (no push/network in this slice).
