# Roblox asset catalog (character kits and Orc body trial)

Mesh assets uploaded 2026-12-20 under the owner's own account via the Studio 3D Importer
(preset `Eldoria-CM`, creator "Ich"). Source: Blender generators in `tools/gen/characters/`
and `assets/source/`. Uploads are permanent and moderated; no moderation result is recorded
here yet. Review status in Studio is `Approved` for "usable in the playtest", not production
quality.

- **Kit pieces (74)**: MeshId of the Accessory `Handle` in `ServerStorage.EldoriaAssets.<folder>`.
  The meshes were **re-uploaded on 2026-12-20 with the fixed vertex-colour exporter**
  (`tools/gen/export_vertex_colors.py`); the template attribute `ColorFixed=true` marks them and
  `PreviousMeshId` keeps the first upload's id. The first uploads carried double-encoded
  (too light) colours and are unused; their ids are in the last column.
- **Orc body (15, draft)**: MeshId of the MeshParts in `ServerStorage.EldoriaAssets.BodyMeshes.Orc`.
  A first grey upload of the same parts also exists, unused, ids not recorded.
- How Roblox itself reads FBX vertex colours is only checked by eye (colours appear), not by a
  numeric swatch test.
- Studio-side backup of the templates: `assets/studio/eldoria-assets.rbxm` (refreshed after the
  re-upload).

## Kit pieces

| Studio path | MeshId | Sets | First upload (unused) |
|---|---|---|---|
| Accessories/BeltPouch_Mage | `rbxassetid://83712435003883` | Magier | `137181887692433` |
| Accessories/Belt | `rbxassetid://107389500477756` | Krieger,Waldlaeufer | `121744443333212` |
| Accessories/Dwarf_Goggles | `rbxassetid://139080164092496` | Eisenwaechter | `123936007351205` |
| Accessories/Elf_Belt | `rbxassetid://103300168902207` | Silberwacht | `102992791878219` |
| Accessories/Elf_Circlet | `rbxassetid://108573152008548` | Silberwacht | `101696963430127` |
| Accessories/Elf_Quiver | `rbxassetid://77077923444182` | Silberwacht | `79741510860487` |
| Accessories/Goggles_Smith | `rbxassetid://138804877640372` | Schmied | `105644529460983` |
| Accessories/Orc_FurCollar | `rbxassetid://73539409571424` | Aschenkrieger | `110428645784585` |
| Accessories/Quiver | `rbxassetid://76198985993728` | Waldlaeufer | `120122442949838` |
| Accessories/ToolBelt_Builder | `rbxassetid://107742244052635` | Baumeister | `100353861313321` |
| Armor/Boot_L | `rbxassetid://94780422330653` | Krieger | `79755793068567` |
| Armor/Boot_R | `rbxassetid://113425882968098` | Krieger | `76065837060589` |
| Armor/Bracer_L | `rbxassetid://125198836139714` | Krieger | `74609079885345` |
| Armor/Bracer_R | `rbxassetid://73048935820289` | Krieger | `87739111731939` |
| Armor/ChestPlate | `rbxassetid://75808186846067` | Krieger | `119759786049139` |
| Armor/Dwarf_Boot_L | `rbxassetid://99113834172736` | Eisenwaechter | `74860911142866` |
| Armor/Dwarf_Boot_R | `rbxassetid://124340481149378` | Eisenwaechter | `106533522927741` |
| Armor/Dwarf_Bracer_L | `rbxassetid://72348423690746` | Eisenwaechter | `119058539552964` |
| Armor/Dwarf_Bracer_R | `rbxassetid://129335858385492` | Eisenwaechter | `104598400495591` |
| Armor/Dwarf_Chestplate | `rbxassetid://100158587769882` | Eisenwaechter | `108774905310903` |
| Armor/Dwarf_Pauldron_L | `rbxassetid://133035535689116` | Eisenwaechter | `123539883107234` |
| Armor/Dwarf_Pauldron_R | `rbxassetid://86559953017558` | Eisenwaechter | `135253561428500` |
| Armor/Elf_Boot_L | `rbxassetid://85380197844695` | Silberwacht | `90651148177765` |
| Armor/Elf_Boot_R | `rbxassetid://96409283222065` | Silberwacht | `131145445458097` |
| Armor/Elf_Bracer_L | `rbxassetid://76256051649287` | Silberwacht | `116462976287225` |
| Armor/Elf_Bracer_R | `rbxassetid://71252793370666` | Silberwacht | `133506569751154` |
| Armor/Elf_Pauldron_L | `rbxassetid://74507349919296` | Silberwacht | `97652436684250` |
| Armor/Elf_Pauldron_R | `rbxassetid://81193529284448` | Silberwacht | `138887408194609` |
| Armor/Orc_Boot_L | `rbxassetid://85810509926489` | Aschenkrieger | `106030146873374` |
| Armor/Orc_Boot_R | `rbxassetid://92286272983750` | Aschenkrieger | `79273933102250` |
| Armor/Orc_Bracer_L | `rbxassetid://118611325843169` | Aschenkrieger | `118249044498631` |
| Armor/Orc_Bracer_R | `rbxassetid://96158628665246` | Aschenkrieger | `129213110348599` |
| Armor/Orc_FurPauldron_L | `rbxassetid://129452228046510` | Aschenkrieger | `88902182498951` |
| Armor/Orc_FurPauldron_R | `rbxassetid://93199840291401` | Aschenkrieger | `137693955605403` |
| Armor/Orc_IronPauldron | `rbxassetid://75921940358388` | Aschenkrieger | `101471678005688` |
| Armor/ShoulderPlate_L | `rbxassetid://79455646005935` | Krieger | `72817793473110` |
| Armor/ShoulderPlate_R | `rbxassetid://92725524015155` | Krieger | `73565452161903` |
| Armor/Tassets | `rbxassetid://94862044245399` | Krieger | `78467302280492` |
| Clothing/Apron_Smith | `rbxassetid://128519934196514` | Schmied | `95642359087061` |
| Clothing/BootLeather_L | `rbxassetid://102003827370831` | Waldlaeufer,Schmied,Baumeister | `101730325418182` |
| Clothing/BootLeather_R | `rbxassetid://122829927197191` | Waldlaeufer,Schmied,Baumeister | `123155293274585` |
| Clothing/BracerLeather_L | `rbxassetid://83958774646293` | Waldlaeufer,Schmied,Baumeister | `100049097446521` |
| Clothing/BracerLeather_R | `rbxassetid://87061947721468` | Waldlaeufer,Schmied,Baumeister | `111151669610620` |
| Clothing/Cap_Builder | `rbxassetid://132573870220524` | Baumeister | `124793742406197` |
| Clothing/Cape | `rbxassetid://109220389076664` | Krieger,Magier | `92762982899707` |
| Clothing/Dwarf_Apron | `rbxassetid://70973528191147` | Eisenwaechter | `109857160185627` |
| Clothing/Dwarf_Belt | `rbxassetid://95593746876125` | Eisenwaechter | `132480547701889` |
| Clothing/Elf_Cloak | `rbxassetid://120440796714214` | Silberwacht | `85485209724226` |
| Clothing/Elf_Mantle | `rbxassetid://98450759918943` | Silberwacht | `132984814822351` |
| Clothing/Elf_Tunic | `rbxassetid://72769334549770` | Silberwacht | `128826710204417` |
| Clothing/Hat_Mage | `rbxassetid://92829045696876` | Magier | `81130754513402` |
| Clothing/Hood_Ranger | `rbxassetid://108427309793773` | Waldlaeufer | `114009806991618` |
| Clothing/Jerkin_Leather | `rbxassetid://90103126503282` | Waldlaeufer,Baumeister | `113921991513535` |
| Clothing/Mantle_Ranger | `rbxassetid://133016762374219` | Waldlaeufer | `104554299686017` |
| Clothing/Orc_Belt | `rbxassetid://83211609204452` | Aschenkrieger | `80144582787720` |
| Clothing/Orc_WarHarness | `rbxassetid://133554541419265` | Aschenkrieger | `136962419669357` |
| Clothing/Orc_WarKilt | `rbxassetid://88072309838839` | Aschenkrieger | `113749881562781` |
| Clothing/Robe_Mage | `rbxassetid://122334314830823` | Magier | `123844820134873` |
| Clothing/Scarf | `rbxassetid://113677854604821` | Krieger | `79663141559638` |
| Clothing/Tabard | `rbxassetid://124309627375353` | Krieger | `98631528122356` |
| Faces/Brows_Stern | `rbxassetid://111742998513928` | Krieger,Waldlaeufer,Schmied | `112352011434968` |
| Faces/Dwarf_BeardBraid_L | `rbxassetid://129136553514795` | Eisenwaechter | `76488620579380` |
| Faces/Dwarf_BeardBraid_R | `rbxassetid://111347661081904` | Eisenwaechter | `115965589658735` |
| Faces/Dwarf_Beard | `rbxassetid://78656875011880` | Eisenwaechter | `90000398017027` |
| Faces/Elf_Ears | `rbxassetid://133199228611921` | Silberwacht | `106832389604007` |
| Faces/Orc_BrowRidge | `rbxassetid://125810872550986` | Aschenkrieger | `98271860232383` |
| Faces/Orc_Tusks | `rbxassetid://98269794806091` | Aschenkrieger | `134849594186816` |
| Hair/Dwarf_Helmet | `rbxassetid://138797536960877` | Eisenwaechter | `97642386299530` |
| Hair/Elf_Hair_Long | `rbxassetid://78436366261939` | Silberwacht | `93300977558977` |
| Hair/Hair_Braid | `rbxassetid://131496602005557` | Magier,Baumeister | `117009238753570` |
| Hair/Hair_Short | `rbxassetid://104706858675503` | Schmied | `111102793652693` |
| Hair/Hair_Swept | `rbxassetid://100941009855925` | Krieger | `98439309745882` |
| Hair/Orc_Braid | `rbxassetid://84970897403458` | Aschenkrieger | `85350917185162` |
| Hair/Orc_Topknot | `rbxassetid://134189743782673` | Aschenkrieger | `116577392148780` |

## Orc body (draft)

| Studio path | MeshId |
|---|---|
| BodyMeshes/Orc/Head | `rbxassetid://106047546107722` |
| BodyMeshes/Orc/LeftFoot | `rbxassetid://124347056910409` |
| BodyMeshes/Orc/LeftHand | `rbxassetid://92022718923542` |
| BodyMeshes/Orc/LeftLowerArm | `rbxassetid://114834016786696` |
| BodyMeshes/Orc/LeftLowerLeg | `rbxassetid://116283990767599` |
| BodyMeshes/Orc/LeftUpperArm | `rbxassetid://81659691993014` |
| BodyMeshes/Orc/LeftUpperLeg | `rbxassetid://114355888998938` |
| BodyMeshes/Orc/LowerTorso | `rbxassetid://73049216488770` |
| BodyMeshes/Orc/RightFoot | `rbxassetid://93742765222189` |
| BodyMeshes/Orc/RightHand | `rbxassetid://81394397251548` |
| BodyMeshes/Orc/RightLowerArm | `rbxassetid://77286940749392` |
| BodyMeshes/Orc/RightLowerLeg | `rbxassetid://78846647129512` |
| BodyMeshes/Orc/RightUpperArm | `rbxassetid://115420251362110` |
| BodyMeshes/Orc/RightUpperLeg | `rbxassetid://112050645397484` |
| BodyMeshes/Orc/UpperTorso | `rbxassetid://82054028826244` |

## Navigation race icons (2D, uploaded 2026-12-23)

Source: `tools/gen/nav_icons.py` (Blender 5.3, original shapes, no external reference), output `assets/ui/nav-icons/nav-{human,elf,orc,dwarf}.png` (256x256, transparent) and `nav-race-icons.blend`; preview `assets/previews/nav-icons-sheet.png`. License: project-owned. Uploaded with the owner's explicit yes (Open Cloud, Image, owner user account, moderation Approved). Ids are set in `NavigationIcons.ASSETS`.

| Race | Asset id |
|---|---|
| Human (eagle on shield) | `rbxassetid://112726368403657` |
| Elf (leaf) | `rbxassetid://89609658122449` |
| Orc (double axe) | `rbxassetid://100663803934310` |
| Dwarf (hammer on hexagon) | `rbxassetid://103642693639453` |

## Rotating skies

Skybox textures (six faces each) taken from Creator Store sky models and used by `src/shared/Eldoria/SkyDefs.luau`
(client `SkyApplier`, pools in `docs/ZONE-MOOD-WEATHER.md`). Only the six `Skybox*` textures are used; no sun, moon
or CelestialBodies values. Licence for all four: Creator Store free model; the origin of the images themselves is
not verifiable. `Original` has no texture ids (the place's own Sky is restored). `Epoch` is catalogued but in no
pool. A test (`tests/shared/SkyCases.luau`) checks that every model id in SkyDefs has a row here with all six faces.

| Name | Model id | Creator | Faces (Bk, Dn, Ft, Lf, Rt, Up) | Source | Licence |
|---|---|---|---|---|---|
| Morning | `15536039403` | The Gangster Group (with cheese gaming), group 8691824 | `15535934988`, `15535938129`, `15535947049`, `15535940609`, `15535950697`, `15535948838` | https://create.roblox.com/store/asset/15536039403 | Creator Store free model, image origin not verifiable |
| Sunset ("Sunset Sky 2") | `15502909197` | The Gangster Group (with cheese gaming), group 8691824 | `15502892381`, `15502893468`, `15502891255`, `15502892833`, `15502891930`, `15502893103` | https://create.roblox.com/store/asset/15502909197 | Creator Store free model, image origin not verifiable |
| Gloomy ("Stormy Cloudy Sky") | `18703352112` | kazuxai, user 2212880511 | `18703245834`, `18703243349`, `18703240532`, `18703237556`, `18703235430`, `18703232671` | https://create.roblox.com/store/asset/18703352112 | Creator Store free model, image origin not verifiable |
| Epoch | `75444278559944` | Spetument, user 30447238 | `84484851579895`, `94870482217003`, `105801051497873`, `121839593485448`, `88521201497458`, `96144369779261` | https://create.roblox.com/store/asset/75444278559944 | Creator Store free model, image origin not verifiable |

## FX kit textures (images, uploaded 2026-12-23)

Own work, generated by `tools/gen/fx_textures.py`; sources in `assets/textures/fx/`. Used by `FxDefs.textures`.

| File | Asset id | Use | Status |
|---|---|---|---|
| `water_streaks.png` (vertical streaks) | 130784236609312 | waterfall and river beams | in use |
| `foam.png` | 107732567271508 | none (a tile without a soft border, shows square edges on particles) | unused |
| `lava_flow.png` | 124667894175275 | lava surface and lava fall beams | in use |
| `water_streaks.png` (first version, streaks across) | 121643519869177 | none | superseded |

SHA-256 of the uploaded files: water_streaks `1fe73db272efd48283de8cb03a6dbdaff952ea7950c2705be2e25d509dc1cc57`,
foam `c508f8e384b41e9a45b3088631bc43d027a22c9ca2b1de5d4df34a1b40136487`, lava_flow `5b8341b2c0572727cfbe1c5a528f9aa4f5a0860483bb9e5bf09cc34e3e70ac69`.
Moderation: the water and lava ids (and the unused foam id) loaded in a Studio playtest on 2026-12-23; the moderation result itself was not queried.

## Ember lance spell textures (images, uploaded with the owner's approval)

Own work, generated by `tools/gen/fx_spell_textures.py` (seed 7); sources in `assets/textures/fx/`. Used only by
`SpellEmberDefs.ownTextures` (ember_lance), see `docs/FX-KIT.md`.

| File | Asset id | Use | Status |
|---|---|---|---|
| `ember_flame_flipbook.png` (1024, 4x4) | 90638186830010 | flame trail and lingering fire (flipbook) | in use |
| `ember_fireball_flipbook.png` (1024, 4x4) | 97887309341318 | impact fireball (flipbook) | in use |
| `ember_smoke_flipbook.png` (1024, 4x4) | 128878440204294 | smoke wake and column (flipbook) | in use |
| `ember_glow.png` (256) | 108504562238966 | glow sprites | in use |
| `ember_spark.png` (256) | 103036689939279 | velocity-aligned spark streaks | in use |
| `ember_ring.png` (512) | 81489707657787 | release ring, shock ring (particle and flat Beam disc) | in use |
| `ember_rune.png` (512) | 104382067859695 | rune circles (Beam discs at the feet, staff tip, scorch) | in use |

SHA-256 of the files in the repository: ember_flame_flipbook `d44676e7f354e33ff1c53449026002ce0e02ca2bcb189552081765157dcd44f7`,
ember_fireball_flipbook `08b601d2ebf9f138da05dbc4b48cd36dc175d41eafd5ee508c0be154891c68a0`, ember_smoke_flipbook `c210c7c4301bb07f6ecfa59f3d3d02b7bf23337ce624f6e8006a75c7904eb015`,
ember_glow `7dcc8eb84180de85c060576b73d188acc8a37ac2ff0d1308b813afefc61c41a4`, ember_spark `e7fcd0818a98c1e8a6e7130ddb711990efb3e8de59ddc9af4c05c29a3897eb8c`,
ember_ring `b95625fc5b7a2190264330d847d57dd21f12300ca9eb13585ce0500aae8b237b`, ember_rune `ece9e416de795a38dbc86799e78ce2c5ce8d935d975e149de22df1ef6168b4c8`.
(The hashes are of the files as they are in the repository; whether the uploaded bytes are identical was not checked here.)
Moderation and in-game look: not checked.

## Orc hero draft (2026-12-24, Open Cloud upload)

| Asset | Type | Id | Moderation |
|---|---|---|---|
| hero_orc_v1 (15 meshes, vertex colours) | Model | 133746248013975 (superseded, too dark) | Approved |
| hero_orc_v1 (sRGB colours) | Model | 118555624790828 (superseded: old proportions; reworked version not uploaded) | Approved |

Inserted and walk-tested in a local test place (scale x3.5714); colours import too dark (linear vertex colours).

## Dwarf and elf hero drafts (2026-12-24, Open Cloud upload)

| Asset | Type | Id | Moderation |
|---|---|---|---|
| hero_dwarf_v1 | Model | 133142309539235 | Approved, superseded (old proportions) |
| hero_elf_m_v1 | Model | 122467941474376 (superseded: old proportions; reworked version not uploaded) | Approved |
| hero_elf_f_v1 | Model | 139438365208573 | Approved, superseded (old proportions) |

Walk-tested in a local test place only.

## Race roster for the disposable test place (2026-12-24, all Approved)

Supersedes the four single hero uploads above. Scripts: `tools/roblox/test-roster/`.
In the game since the figure enemies: `src/server/FigureLibrary.luau` loads roster_orc, roster_dwarf_v2, roster_elf_m and
roster_elf_f at server start (sizes from `src/server/RosterManifest.luau`). `InsertService:LoadAsset` was verified in Studio
only; a published place and the runtime rigs are not verified.
The elf and orc assets are also the player figures of those races (`CharacterKitWear`, loaded in every place, also the
hub); Dwarf players wear the modular parts below. Studio UNVERIFIED for players.

| Upload | Asset id |
|---|---|
| roster_orc.glb (8 presets) | 109647793131260 |
| roster_dwarf.glb (8 presets; miner cap with candle, superseded) | 103428955986135 |
| roster_dwarf_v2.glb (8 presets, plain miner cap, 2026-12-25, Approved) | 123326976255521 |
| roster_elf_m.glb (8 presets, woodland) | 112943993004804 |
| roster_elf_f.glb (8 presets, woodland) | 136130870064193 |
| roster_kit_v1.rbxm (scripts, superseded) | 135508611434008 |
| roster_kit_v2.rbxm (scripts, all 4 races) | 125081306355326 |

Dwarf modular parts (the look choice of Dwarf players, loaded by `FigureLibrary.KITS`; `src/server/KitManifest.luau`):

| Upload | Asset id |
|---|---|
| kit_dwarf.glb (138 MeshParts `<slot>__<option>__<Part>__<channel>`, baked vertex colours) | 118775841628654 |

Studio UNVERIFIED in the game: loading, mesh names, sizes and colours after import.

roster_kit_v2 still holds the dwarf Head mesh size of the candle cap. To rebuild the roster from it with roster_dwarf_v2, take the Head entry
of `dwarf_prospector_v1` from a freshly exported `RosterManifest.luau` (done in the local test place on 2026-12-25: 32 presets built, 0 with problems).

## Store fire textures (third-party, origin unverifiable, RELEASE-BLOCKING)

Look and emitter settings of Creator Store model `12136850996` (uploader o_oYouSussy; the model itself is a source only and is not used).
Only the seven texture ids and the emitter settings are copied, as data in `FxDefs` (`textures.store*`, `fire.*.layers`). The texture
origin and licence cannot be verified; no file is in this repository. Product owner approval of 2026-12-23 (chat) covers building it in only; it is not rights clearance, merge or release. Recorded in `assets/catalog/license-exceptions.json`; this must be resolved (replace the textures or verify the
rights) before any public release. Switch: workspace attribute `EldoriaFxStoreFire` = false falls back to the built-in sprites.

| Layer | Asset id | Uploader | Use |
|---|---|---|---|
| `smokeThick` | `rbxassetid://11414939890` | science6uru | FireAnchor_* store fire layer 1 |
| `smokeFaint` | `rbxassetid://11414936089` | science6uru | FireAnchor_* store fire layer 2 |
| `flameBall` | `rbxassetid://11489199156` | science6uru | FireAnchor_* store fire layer 3 |
| `groundFire` | `rbxassetid://11490546802` | science6uru | FireAnchor_* store fire layer 4 |
| `fastFire` | `rbxassetid://14025376080` | science6uru | NOT USABLE: not approved for the requester; removed from the store fire |
| `torchFlame` | `rbxassetid://14202464705` | science6uru | FireAnchor_* store fire layer 5 |
| `embers` | `rbxassetid://18856103258` | o_oYouSussy | FireAnchor_* store fire layer 6 |
| `glow` | `rbxassetid://251657030` | SnipzTheAmazing | FireAnchor_* store fire layer 7 |

## Human test knight v1 (2026-12-24)

Uploaded through Open Cloud under user 12232298137 with the owner's approval; test place only. Export:
`tools/gen/characters/export_human_glb.py` (GLB, 16 MeshParts, scale x1/0.28 in Studio).

| Asset | Type | ID | Moderation |
|---|---|---|---|
| human_test_knight_v1.glb | Model | 79773720681166 | Approved |
| steel_new.png (armour look) | Image | 107627654980814 | Approved |
| steel_battered.png (armour look) | Image | 77651051374654 | Approved |

Checked by eye in the local place `Eldoria-Figuren-Test`: weathered face renders, and swapping `TextureID` on the
`Helmet` MeshPart changes the look. Not checked: rig joints, animation, mobile, game distance.

Own work, generated from the project's own Blender sources. SHA-256 of the uploaded files:
GLB `ca50933eb5b4e50604b72ca094241fe1e9e093b80719ba98e7ad934f3ffa3846`, steel_new
`848ec74a2ddf052b1323072e8ca5b2f293f2e22aa701488cbc42cb9be256aa79`, steel_battered
`d9968f779433b034cbacc305e4d929068aee8ec553bd7ad8bb6ea06e92e1e7ab`.
