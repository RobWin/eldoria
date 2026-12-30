# Four realms, 2x2 layout (planning only, nothing built)

A rearrangement of the masterplan into four quadrants with a war zone in the middle. No terrain or
heightmap exists for it and nothing was changed in Studio.

## Files

| File | Content |
|---|---|
| `world.json` | The layout: realms, sites, starts, exits, missions, zones, rivers, lava, roads, bridges, checks and open findings |
| `world_map.svg`, `world_map.png` | The drawn map, made from `world.json` |
| `start_points.json` | The 16 starts with their pixel positions on the map and the SHA-256 of the `world.json` used |

## Regenerate and test

From the repository root (standard library only; the PNG needs a local Microsoft Edge):

```
py -I -B tools/design/layout_2x2.py            # writes world.json; --check only checks
py -I -B tools/design/render_world_map.py      # writes the map and start_points.json; --no-png skips the PNG
py -I -B tools/design/test_layout_2x2.py
py -I -B tools/design/test_render_world_map.py
py -I -B tools/design/test_masterplan.py
```

Run the renderer after every change of `world.json`; a test fails when `start_points.json` is stale.

## Relation to the masterplan

`layout_2x2.py` reads the plan in `docs/maps/masterplan/` (base plus overlay) and never changes it. Sites, missions
and zones keep their ids and names, sites move, and starts, exits and roads are placed anew for this layout.

## The `build` flag

Every road and every bridge has `build: true` or `false`. **A terrain builder builds only what is `true`.**
The full road graph contains camp-to-camp trails that would form a spider web.

- Selected: main and side roads, paths outside the orc and war lands (two local path webs are thinned), every
  start and exit stub, the road route of every start-exit pair 1200 to 2500 studs apart, and the trails needed to
  keep all of that one network.
- A road with any selected edge is built as a whole. A bridge is built exactly when its road is.
- The generator checks network and routes again on the built roads alone.
- Some camps, burnt villages and surprise sites have no built trail. They are listed in
  `meta.open_findings.sites_without_build_trail`.

## Open points

- Three zone conflicts (`meta.open_findings.zone_conflicts`): `z_elf_baum1` lies on water, lava or a planned wall
  and overlaps `tree_silberrast`; `z_elf_baum2` overlaps `tree_wisperkron`.
- No heightmap: dry-footpath and slope checks were not run, and all `padY` values are invalid.
- Whether sites without a built trail should get one is not decided.
