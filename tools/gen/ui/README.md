# Fantasy UI frame art (issue #2)

Generators for the nine-slice frames in `assets/ui/frames/` (window, panel, parchment, button, slot, tab, banner, divider).
`assets.py` paints them with numpy inside Blender's Python; `engine.py` is its painter; `contact.py` renders a
contact sheet (set `EL_UI_CONTACT_DIR`, default: the temp folder) from the PNGs and `slices.json`.
`slices.json` holds the slice margins; `src/client/UiFrames.luau` repeats them (a test pins the two against each other).

    blender --background --factory-startup --disable-autoexec --python tools/gen/ui/assets.py -- [window panel ...]

It needs `tools/gen/icons/icon_studio.py` (sibling folder). Output goes to `assets/ui/frames/`. Divider is generated
but not uploaded or used yet. Uploaded ids: `assets/catalog/roblox-asset-ids.md`, section "UI frame images".
Licence: Eldoria Source-Available License; AI-assisted own work, not legally reviewed.
