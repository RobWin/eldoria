# ADR 0020: Survival is hardcore-mode only; normal mode has no hunger/thirst

**Status:** Accepted (owner decision, 2026-12-21).

## Context
SurvivorCore Layer 5A/5B added Hunger and Thirst (stat drain, bars, food and water items, slower regeneration). The owner wants the focus on extraction and combat. Hunger and Thirst would make the normal game more complex than intended. They may return as part of a later Hardcore mode.

## Decision
- A pure module `Eldoria.GameMode` (`src/shared/Eldoria/GameMode.luau`) defines `MODES = { normal = { survival = false }, hardcore = { survival = true } }`, `CURRENT = "normal"` and `rules(id)`, which falls back to normal for unknown ids.
- Nothing is deleted. Hunger/Thirst code, `SurvivalDefs`, the Bread/WaterFlask/Wildberries item data and the tests stay. They are gated by `GameMode.rules(GameMode.CURRENT).survival`.
- `Port.startSurvival` is NOT skipped in normal mode: it also registers Energy, and `Port.startMovement` needs it (sprint). In normal mode Hunger/Thirst are validated but not registered (the registered roster is Energy only; the roster check stays strict, `#registered == #defs + #movementDefs` with an empty survival def list). `survivalItem` and `restoreSurvival` do nothing (`nil` / `false`).
- Client: `EldoriaSurvival` creates no ScreenGui, the vitals panel has no Hunger/Thirst rows, and the character sheet has no Hunger/Thirst rows or attribute watchers (`UiLayout.hud/statLines/sheetRect` take a `survival` flag).
- The starter chest grants the food items only when survival is on. `EldoriaRegen` needs no change: missing attributes count as fed (`regenFactor(nil, nil) == 1`).

## Consequences
- Switching to hardcore later is a change of `GameMode.CURRENT` (or a per-server source of the mode); the mode must be known on server and client at boot.
- The mode is a code constant, not a persisted or per-player setting; a mode selector is future work.
- Runtime behaviour is not verified in Studio.
