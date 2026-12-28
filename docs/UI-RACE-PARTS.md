# Race UI kit (humans first)

Flat UI art in `assets/ui-race/human/`: `kit/` (frames, rarity rings, crest pennant, `slices.json`) and `icons/`
(backpack, chest, lock, scroll, gear, play; 256x256, drawn with a fixed aspect ratio). The images were uploaded
2026-12-27 (ids in `assets/catalog/ui-race-asset-ids.md`); the kit is not wired into the game.

## Regenerate

From the repository root, with Blender 5.3.1 (the version used; `mise.toml` pins another one, not tried):

    blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/ui_race/build.py -- [--race human] [--only window,slot,gear] [--no-render]

It takes a few minutes. Previews (gitignored, not part of the kit) go to `assets/previews/ui-race/`:
`human-contact`, `human-phone-inventory`, `human-phone-menu` (852x393 UI units at about 2.17x) and
`human-desktop-inventory` (1280x720 at 1.5x). Rarity colours and pip counts are read from `UiTheme.luau`.

## Parts and slice margins (source px: left, top, right, bottom)

| Part | Size | Margins | Note |
| --- | --- | --- | --- |
| window | 256x256 | 60 all | gold corner brackets inside the margins |
| panel | 192x192 | 32 all | detail panel |
| header | 384x112 | 48, 40, 48, 40 | title plate |
| pennant | 128x192 | fixed | lion crest, lies over the header plate |
| tab, tab-active | 320x96 | 40, 36, 40, 36 | closed frame, overlaps the window's top rim |
| button, button-primary, button-menu-highlighted | 384x128 | 48, 44, 48, 44 | navy, orange-gold, highlighted |
| quest-card, quest-card-active | 512x128 | 40, 34, 208, 34 | accent bar left, picture area in the right margin |
| slot | 128x128 | 30 all | |
| slot-selected | 148x148 | 40 all | `glowPad` 10: draw it `glowPad * SliceScale` larger on every side |
| focus | 128x128 | 34 all | gamepad focus, transparent centre |
| ring-<rarity> | 128x128 | 38 all | transparent centre; one corner wedge per pip |
| close | 128x128 | fixed | |
| divider | 256x16 | 24, 0, 24, 0 | width only |
| bracket | 64x64 | fixed | top-left corner; rotate for the others |

Stretchable bands are made constant along their direction (vertical gradients of the blue and orange fills
excepted), and no grain or texture is baked in.

## Mapping to `UiFrameImages.luau`

`slices.json` uses its keys: part name without `.png`, `left/top/right/bottom/width/height`, `horizontalOnly`
(plus `glowPad`, which that module does not know). Same names: `button`, `panel`, `slot`, `tab`, `window`.
Its `banner` corresponds to `header`; its `parchment` has no counterpart (use `panel`). The sizes and margins
differ from that module's values, so both must be replaced together with the images.

`SliceScale = min(0.5, 0.4*w/(left+right), 0.4*h/(top+bottom))`, at least 0.05; width-only parts use
`min(h/height, 0.8*w/(left+right))`.

## Mock-up decisions

- Phone: the character placeholder is narrowed to 92 units so that the 10x6 grid keeps 36-unit cells.
- The equipment column (11 slots) scrolls; about four and a half are visible on the phone.
- Item icons come from `assets/ui/item-icons`. Character, quest pictures, backdrop and Roblox's top-left
  buttons are placeholders.
- Text is Blender text in bundled Inter, emboldened; the in-game font may differ.

## New race

Add a row with the same keys to `themes.py` and run with `--race <name>`. The lion emblem is human-specific.

## Provenance

Eldoria Source-Available License. AI-assisted own work, not legally reviewed; no commercial release before
review. Procedural geometry only, no external assets. The owner's concept images were inspiration only; they
are not copied or committed. The mock-ups show the existing item icons from `assets/ui/item-icons`.
