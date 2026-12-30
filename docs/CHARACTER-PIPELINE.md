# Character pipeline (races, classes, NPCs)

Scope: how Eldoria player and NPC characters get their look. Read with [CHARACTER-DESIGN.md](CHARACTER-DESIGN.md), [WORLD-DESIGN.md](WORLD-DESIGN.md) and [ASSET-PIPELINE.md](ASSET-PIPELINE.md).

## Decisions

1. **Player races get their own full bodies (owner decision 2026-12-20, replaces "standard R15 plus accessories only").** The rig stays R15-compatible (same part names, Motor6Ds and attachments) so Roblox animations, the Humanoid and the accessory kits keep working; only the body-part visuals change. The accessory kits remain the armour layer on top. The standard-body plus accessories setup described below is the working fallback.
2. **Trial first with the Orc body** (15 rigid mesh parts fitted to the R15 part boxes in `assets/specs/r15-reference-rig.json`, applied at runtime with `MeshPart:ApplyMesh`, which keeps the part Size). Elf, Dwarf and Human follow only after the Orc trial is verified in Studio (seams in motion, hitbox, respawn).
3. **Non-humanoid enemies** (wolves, spiders, golems, dragons, ...) use their own rigs in a separate work package.

## Strategy: standard R15 + rigid accessories

Worn armor (equipment S5b, docs/INVENTORY-DESIGN.md) is shown by `src/server/EquipmentVisuals.luau` as placeholder parts in a character Folder `EldoriaArmor`; it hides matching outfit pieces only by Transparency (never destroys them) and rebuilds when `applyRace` bumps the character attribute `EldoriaAppearanceRev` as its last statement. Studio UNVERIFIED.

`EldoriaRaceSystem.server.luau` applies a race by calling `Humanoid:ApplyDescriptionResetAsync` with an approved `HumanoidDescription` from `ServerStorage.EldoriaAssets.Bodies` (see `AssetLibrary.GetBody`). Gear and looks are `Accessory` instances attached by the Humanoid (`AssetLibrary.SetAccessory`, slots Hair/Face/Clothing/Armor/Accessory). This keeps the standard R15 rig, animations, emotes and Roblox avatar tooling.

**When the look is applied.** Roblox adds the avatar's clothes after `CharacterAdded`, then fires `CharacterAppearanceLoaded`, resets the body colors and parents the character (measured in Studio, 3-6 ms in total). A look applied at `CharacterAdded` is overwritten by that, on every respawn. `applyRace` therefore sets health, speed and the race attributes at once, but waits with the look until `CharacterAppearanceLoaded` was seen for this character and it is in the workspace.
- The wait has one budget of 5 s per character (`APPEARANCE_TIMEOUT`). After it the look is applied anyway; if the avatar arrives later, the look alone is applied once more (no health refill), and the body remembered before the avatar arrived is discarded.
- Death, respawn, leaving and a newer race end the wait. `applyRace` runs once at a time per character; the latest race wins. While it runs, `SelectRace` answers "Please wait a moment."
- First join, respawn and `EldoriaSetRace` use the same path. The record per player is dropped on respawn and leave.
- Evidence: `tests/shared/RaceRespawnCases.luau` runs the real script on Lune against fakes with that event order. The fakes are not the engine: this code still needs a Studio respawn test.

**Player figures (Studio UNVERIFIED).** Elf, Dwarf and Orc players (the Orc only while his modular kit is not built, see CHARACTER-VARIANTS.md) wear a ready-made figure (`FigureLibrary`, `CharacterKitWear`) on their own R15 rig instead of the race look. The look panel then offers only the figure slot (Elf: the Robelior man and eight women; Dwarf and Orc: one Robelior figure each); Human players wear a male or female modular kit in underwear and choose body, skin, face, hairstyle, hair colour and beard (session only, #12; the choice for the selected race crosses realm gates). Details: [CHARACTER-VARIANTS.md](CHARACTER-VARIANTS.md) "Player figures". `InsertService:LoadAsset` was verified in Studio only, not in a published place. The figure choice travels across realm gates, and worn armour is invisible on figures (the shield stays).

**Chosen look (issue #338, slice 1; Studio UNVERIFIED).** Per race a player picks hair, face/beard and skin tone in the character sheet (K, then Look), at any time, also inside realms. Equipment, inventory, health, speed and tools are not touched.
- `src/shared/Eldoria/LookData.luau` is the catalogue (pure, frozen). Only already uploaded kit pieces, named by folder and name, never by folder alone. The first option of a slot is the look without a choice; an unchosen slot is never touched (so a dwarf keeps the randomly rolled hair colour until one is chosen). Elves have only long hair (the other fits are unverified) and no face slot. No skin tone channel is brighter than the default.
- `src/server/PlayerLooks.luau` holds the choices per player and race. The remote `Eldoria/LookRemotes/SelectLook` (created at runtime) refuses: faster than 0.3 s, strings over 32 characters, profile not `Ready`, another race than the selected one, dead, unknown option, missing kit piece.
- `EldoriaRaceSystem` `refreshLook` swaps only this race's catalogue pieces and the slot's procedural parts (new pieces first; if one cannot be attached, nothing changes) and tints the skin. `applyRace` calls it after the outfit; the remote calls it directly and bumps `EldoriaAppearanceRev`, so worn armour is rebuilt and a helmet hides the new hair. `applyRace` is not run again for a look change.
- The accepted choice is published as player attributes `EldoriaLookHair`, `EldoriaLookFace`, `EldoriaLookSkin`.
- **Not persisted** (#12): it resets when the player leaves. Across a realm gate the choice for the selected race travels in the transit record ([ADR 0024](adr/0024-temporary-transit-store-between-places.md)).

So a race or class look consists of three parts:
- body colours and scale on the standard R15 body, set through the HumanoidDescription;
- rigid accessories: one MeshPart `Handle` per accessory, welded at a standard attachment;
- later, optionally, layered clothing. This needs caging, which cannot be done or verified headless.

Risks of custom bodies: rigid parts can open seams at elbows and knees, attachments are placed for the default part sizes, and uploaded meshes go through Roblox moderation. Keeping the R15 part names, joint pivots (`*RigAttachment`) and attachment names is what preserves animation and accessory compatibility.

## Accessory conventions

- Generator per race under `tools/gen/characters/` (Stage 1: `human.py`), with shared helpers in `chars_common.py`. Run them with Blender's bundled Python only: `blender --background --factory-startup --disable-autoexec --python tools/gen/characters/human.py -- [--render DIR] [--export DIR] [--report FILE]`. The generator refuses to overwrite an existing `.blend`. It is deterministic and uses no randomness.
- Source file `assets/source/eldoria-characters-<race>-v2.blend` contains:
  - collection `Eldoria | <Volk>`;
  - one collection per accessory, `ACC | <Name>`, holding the empty `ROOT | <Name>` and exactly one mesh `<Name>` parented to it with an identity local transform;
  - the reference dummy `REF | R15 Dummy (APPROXIMATE, not exported)`, which is never exported.
- Units and axes: 1 Blender unit = 1 m, Z up, 1 stud = 0.28 m. The character faces **-Y** in Blender, so the character's left is +X.
- **One mesh per accessory**, because a Roblox Accessory has one Handle. Each accessory's origin is its standard R15 attachment: `HairAttachment`, `HatAttachment`, `FaceFrontAttachment`, `NeckAttachment`, `BodyFrontAttachment`, `BodyBackAttachment`, `Left/RightShoulderAttachment`, `WaistFrontAttachment`, `Left/RightGripAttachment` or `Left/RightFootAttachment`.
- Bracers use the `*GripAttachment` on the hand. That attachment name is unique, whereas the wrist/elbow rig attachments exist on two parts. Wrist rotation will move the bracer slightly; check this in Studio.
- Flat colours, at most 6 materials per accessory, and emissive parts named `*_Neon` (for example the mage hat gem). Studio does not import emission, so Neon is set there. Each material's faces are mapped into a cell of a `PaletteUV` layer so a small palette atlas can be baked later. Roblox shows one colour or texture per MeshPart, so multi-material accessories need that atlas, or a split, before they look right in Studio. Not verified yet.
- Kit spec: `assets/specs/<kit>.json` (ids, attachments, sets, triangles, dimensions). Sidecar: `assets/specs/<kit>-attachments.json`, which gives each accessory's Handle attachment position relative to the mesh bounding-box centre, in studs and Roblox axes, plus the approximate body attachment position.
- FBX export: one file per accessory with apply_unit_scale, forward -Z, up Y, no leaf bones, `path_mode=STRIP`, mesh only, ROOT moved to the origin. Output goes to the ignored `assets/export/characters-<race>-v2/`; previews go to the ignored `assets/previews/characters-<race>-v2/`.

## Budgets (project targets, not verified Roblox limits)

Decision by the owner on 2026-12-20: Eldoria is optimised for PC, not for phones, and should use as much geometric detail as Roblox allows. The earlier mobile-first targets (800 triangles per accessory, 6,000 per class set) are replaced.

| Item | Target |
| --- | --- |
| Triangles per accessory | <= 4,000 (ceiling; spend them on visible shape, not on invisible detail) |
| Full class set | <= 20,000 |
| Materials per accessory | <= 6 |

Notes:

- These are Eldoria's own targets. Roblox's own mesh, accessory and validation limits (the per-mesh triangle cap in particular) have not been checked in this repository and must be verified before anything is pushed to the cap.
- The ceiling is not a goal in itself: the procedural generators use flat vertex colours, so extra triangles only help where they add silhouette (rounder pauldrons, fur, trim). Detail also costs in a crowd: every player carries a full set.
- Current kits are within the new budget: Human (Krieger) 5,252, Elf 5,932, Orc 6,732, Dwarf 7,768 triangles. The old 800/6,000 limits were exceeded by the Dwarf and Orc workers, who raised the limits in `dwarf.py` and `orc.py` themselves (also the per-piece limits `MAX_SMALL_TRIS` 900 and `MAX_LARGE_TRIS` 2,500 in `elf.py`, `dwarf.py` and `orc.py`; three Dwarf pieces at 844, 1,092 and 1,132 were over the old 800). The generators' own limits (`MAX_SET_TRIS` 9,000 and 12,000) stay until the generators are updated to the new budget.
- The PC-first decision conflicts with older statements elsewhere (`docs/QUALITY-GOALS.md` QR-017 low-end phone frame rate, `docs/VISION.md`, `docs/ASSET-PIPELINE.md`, `ART-DIRECTION.md`). Those documents are not updated yet; recording it in the sys42 wiki needs the owner's approval of the text first.

## Static QA (generator)

The generator checks triangles after modifiers, ngons, non-manifold edges, islands with inward normals (signed volume), degenerate faces, identity local transforms, material count, absolute paths, and the set budget. It fails before saving if any check fails. These checks do not judge art quality, fit in motion, rigging or Studio behaviour. Renders (front, side, rear, three-quarter, plus a class lineup and a hair lineup) must be looked at.

## Still to verify in Studio (nothing here has been done)

1. Import one FBX per accessory with the 3D Importer and **Mesh Scale Unit = Meter**. Check that the front faces Roblox -Z; if the import is rotated 180 degrees, negate x/z in the sidecar or rotate on import.
2. Build `Accessory` > `Handle` (MeshPart) with an Attachment named after the body attachment, at the sidecar position. Check whether the importer re-centres the mesh. Then CanCollide/CanTouch/CanQuery off, Massless, unanchored.
3. Compare the **APPROXIMATE dummy** (part sizes and attachment positions in `chars_common.R15_PARTS` / `R15_ATTACHMENTS`) with a real block R15 rig from the Rig Builder, and correct the offsets.
4. Fitting: clipping while walking and running (tabard, robe and cape against the legs; the scarf against head rotation), head scale, and BodyColors/scale per race in the HumanoidDescription.
5. Multi-material appearance: palette atlas or split per colour. Moderation, asset IDs and provenance go into the asset catalog.
6. Use only a disposable test place. Do not upload without the owner's approval, and never publish the live game.

## Provenance of the old sources

Five owner `.blend` files were copied to the ignored `.local/sources/` (they are not committed). They are reference material for shapes only; the Stage 1 kit was modelled anew by the generator. Origin: the owner's AI-assisted Codex/Blender work of 2026-12-19. The **rights chain has not been reviewed yet**.

| File | SHA-256 |
| --- | --- |
| Eldoria-Modellatelier.blend | `e06648a99a313f6ad02a4418a169385ff7bc6b7990d3fc972f26c8d518315541` |
| Eldoria-Figurenbibliothek.blend | `6e254e151e795b7ee91b6ad3d0e6016bbbfc80094b223596b8368a211a3d8758` |
| Eldoria-Figurenstudie.blend | `226a28fec3e0c50ae2c0264413bd14fabb7abb7402e96b74e09da623e3baa1a3` |
| Eldoria-Figuren-und-Gegenstaende.blend | `ce06f03721455f970a28596154fe55c2d9ff18b6b4a9877cb45e1c30bdd20b99` |
| Eldoria-Detailpass.blend | `11f4dfd4fcc4d95894656ade69eed92c8dbeb1d4c7e015d8343592756980955b` |

The concept boards in `.local/concept/` are visual targets only (see WORLD-DESIGN.md).

## Status

| Stage | Scope | Status |
| --- | --- | --- |
| 1 Human | 31 accessories (sets Krieger, Waldlaeufer, Magier, Schmied, Baumeister; 3 hairstyles), source, spec, sidecar, renders, FBX | done headless, **unverified in Studio** |
| 2 Elf | Silverwood accessory kit | planned |
| 2 Dwarf | Ironpeak accessory kit (beards as face/neck accessories) | planned |
| 2 Orc | Ashlands accessory kit (tusks/face, fur, spiked pauldrons) | planned |
| 2 NPCs | villagers and traders built from the race kits | planned |
| 3 Trial | custom Orc/Troll body meshes on R15 (see Decisions) | Orc body draft exists (`tools/gen/characters/orc_body.py`, 15 R15-named parts, 11,664 tris), imported with vertex colours and wired into `EldoriaRaceSystem` (`applyBodyMeshes`, meshes in Studio-only `ServerStorage.EldoriaAssets.BodyMeshes.Orc`); Studio playtest shows it worn under the Orc outfit; respawn tested; Orc proportions come from fixed Humanoid scales (`BODY_SCALES`, width 1.25, depth 1.15, height 1.1, head 0.92; first try, judged by eye only); race switching on a living character, hitbox and motion seams untested; look is still rough (blocky limbs, flat hands, shoulders/neck seams partly open) |

## Vertex-colour export

Roblox's importer ignores material colours, so kit colours travel as vertex colours.
Use `tools/gen/export_vertex_colors.py` (headless Blender, never saves the .blend;
`-- --self-test` runs a round-trip check). All 74 kit pieces were re-exported with the fixed tool and re-uploaded on 2026-12-20 (ids in `assets/catalog/roblox-asset-ids.md`, templates marked `ColorFixed`; a playtest of the Human set shows the darker, more saturated colours). The first kits (Human, Elf, Dwarf, Orc) were
exported with a scratchpad script that encoded the colour twice (linear 0.2 became 0.7255
instead of 0.4845), so they look too light in-game. The fixed tool writes the linear base
colour once. Verified in Blender only; how Roblox reads FBX vertex colours is not verified
yet, so run a swatch test in Studio (cube vs. Part with the same Color3) before re-exporting
and re-uploading the kits (uploads need the owner's approval).
