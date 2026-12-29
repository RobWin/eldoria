# Combat test corner

A Studio-only corner of the place "Vier Reiche" (four realms) for fighting only: pick a race, pick weapons, spawn the
existing enemies. It lies there because the uploaded models and the figure libraries exist only in the Studio places; a
local file showed fallback looks. **Runtime is not yet verified in Studio.**

## Switch on

In the Studio draft of Vier Reiche (with this code synced), before Play, in the command bar:

```lua
local storage = game:GetService("ServerStorage")
storage:SetAttribute("EldoriaArena", true)
storage:SetAttribute("EldoriaDirectionalMelee", true)
storage:SetAttribute("EldoriaEnemyRigs", true)
```

All three are off by default. They are saved with the draft, so set them back to `nil` before others use or publish it.
Without `EldoriaArena`, outside Studio, or in a place that is no realm place (`RealmWorld.mapBounds()` is nil) there is no
remote, no part and no panel.

## What it does

- At server start `EldoriaArenaServer` builds a walled platform (200 x 200 studs, walls 30 high). It exists only while
  playing and is never saved. It lies 600 studs beside the map border, more than 500 studs from every camp, patrol, start
  and loot marker, 150 studs above the highest terrain sample below it. If no side of the map is free, it warns and
  builds nothing.
- The client sends a kind and an id through one remote (`EldoriaArenaRequest`); the server checks both against
  `ArenaRules`, at most one request per 0.4 s.

## Controls

| Key | Effect |
| --- | --- |
| Home (Pos1) | Show or hide the panel. It starts hidden; the hint "Pos1: Testecke" stands at the left edge. While the panel is visible, gameplay input is off |
| "Zur Testecke" | Teleport to the platform; the place you came from is remembered |
| "Zurück" | Back to that place, or to a spawn zone when none is known. Works only on the platform |
| Volk | Elf, Mensch, Ork, Zwerg; no respawn and no teleport |
| Gegner, Trainingspuppe, Alle entfernen | Enemies appear 12 studs in front of you, at most 5 at a time |
| U | The existing weapon picker (weapons, shields, ammunition) |

Directional attacks work only with one-handed swords ([DIRECTIONAL-MELEE](DIRECTIONAL-MELEE.md)).

## Limits

- After a death you start at a normal spawn zone; use "Zur Testecke" again.
- A teleport is refused while something else holds the character (realm entry, seat).
- The realm run goes on while you are on the platform.
- Do not spawn an enemy while facing a wall closer than 12 studs: it can end up on the terrain far below, or be refused.
  "Alle entfernen" removes it.
- The goblin is procedural (no rig). An enemy is refused while its figure or rig library is still loading.
- Tested: the pure rules and the order of the guards (`tests/shared/ArenaCases.luau`). Not tested: teleport, streaming,
  panel layout and fights in Studio.
