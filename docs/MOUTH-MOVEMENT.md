# Mouth movement

The own character moves its mouth while it speaks. Maps to FR-002 and FR-001, building blocks BB-014 (figures) and BB-074 (client
audio), ADR-0006, ADR-0010, ADR-0012. Presentation only: no remote, no server decision. The packs are uploaded (2026-12-29). In
a small Studio place with the real modules the mouths sat right on all four figures and followed a prepared line; not yet run in the whole game.

## Reuse decision

Roblox has `FaceControls` for Dynamic Heads. The Robelior heads are none: they have no jaw and no facial rig, only a flat mouth plate on
the front of the head, and `CharacterKitWear` wears them as rigid meshes. So one mouth mesh is swapped for another. No new dependency.

## Parts

| File | Task |
|---|---|
| `tools/gen/characters/export_robelior_mouths.py --pack` | Blender: one mouth pack (GLB + JSON) per people |
| `tools/gen/characters/export_mouth_manifest.py` | JSONs -> `src/server/MouthManifest.luau` |
| `tools/audio/mouth_tracks.py` | recordings + texts -> `src/shared/Eldoria/MouthTracks.luau` |
| `src/server/MouthLibrary.luau` | loads the packs, puts the mouths on a dressed player figure |
| `src/client/MouthView.luau` | shows one of the mouths, on this client only |
| `src/shared/Eldoria/MouthMotion.luau` | pure: which shape at which moment |

`SoundBackend` hands every started one-shot sound to `MouthMotion.driver`; cues whose id starts with `hero` move the mouth.

## What moves the mouth

1. **Prepared line** (`MouthTracks`): the shapes follow the sounds of the text, read at `AudioPlayer.TimePosition`, so mouth and voice
   stay together even when the clip loads late or plays at another speed. espeak-ng gives the sounds of the text, dynamic time warping
   puts them on the recording. The times are estimates, nobody marked them by hand.
2. **Everything else** (laugh, jump, grunt): the loudness from an `AudioAnalyzer`. The loudest moment of the clip so
   far opens it fully, because the laughs are quiet (peaks of -25 to -16 dB). It does not know sounds such as m, b and p.

`MouthTracks.CLIPS` maps an uploaded clip to its line. A spoken clip that is missing there falls back to the loudness.

## Mouth packs

Shapes: `rest`, `closed`, `small`, `mid`, `wide`, `round`. A pack replaces the one worn mesh that holds the mouth by the same mesh without
it, plus the mouth at rest and the five others, hidden. The other meshes of the figure stay. `MouthLibrary` compares the size of the worn
mesh with the manifest; a figure of another version keeps its fixed mouth.

| Figure (`EldoriaFigure`) | Pack | Fits the uploaded figure |
|---|---|---|
| `kit_human_m_robelior` | `robelior_mouths_human.glb` | by the offsets and sizes of the kit manifest |
| `robelior_elf_m_v1` | `robelior_mouthpack_elf.glb` | yes, same size and place |
| `robelior_orc_v1` | `robelior_mouthpack_orc.glb` | yes, same size and place |
| `kit_robelior_orc` | `robelior_mouths_orc-v1-20261229.glb`, three faces | by the offsets and sizes of the kit manifest; uploaded 2026-12-29 |
| `robelior_dwarf_v1` | `robelior_mouthpack_dwarf.glb` | yes, with the reshaped beard (figure v2) |

## A new pack or voice (upload needs the owner's yes)

1. Catalog rows in `assets/catalog/roblox-asset-ids.md`, ids into `MouthLibrary.ASSETS`; for a race kit into
   `assets/characters/race-figures/kit-releases.json` with `export_race_kit_manifest.py` (`FigureLibrary.KIT_MOUTHS`). An id of 0 loads nothing.
2. A changed head needs a new figure and a new pack together: id in `FigureLibrary.RACES`, sizes in `RobeliorRaceFigureManifest`.
3. Voices: ids into `MouthTracks.CLIPS`, for example `["rbxassetid://123"] = "elf_de_1"`.
4. Studio: check the fit from the front and three-quarter. `TimePosition` moves in steps of about 21 ms and stays 0 while the clip loads.

## Known gaps

- Only the own player hears the own character, so only this client moves the mouth; others see a closed one.
- The camera is usually behind the character. The movement shows mostly when the player turns the camera to the face.
- Elf women, the female human kit, bandits and other enemies have no mouth pack.
