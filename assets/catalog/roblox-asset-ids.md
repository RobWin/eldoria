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
| `ember_rune.png` (512) | 104382067859695 | rune circles (first version) | superseded by ember_rune_v2 |
| `ember_rune_v2.png` (512) | 89916287911667 | rune circles (Beam discs at the feet, staff tip, scorch); cleaner candidate, uploaded 2026-12-26 with the owner's yes | in use |

SHA-256 of the files in the repository: ember_flame_flipbook `d44676e7f354e33ff1c53449026002ce0e02ca2bcb189552081765157dcd44f7`,
ember_fireball_flipbook `08b601d2ebf9f138da05dbc4b48cd36dc175d41eafd5ee508c0be154891c68a0`, ember_smoke_flipbook `c210c7c4301bb07f6ecfa59f3d3d02b7bf23337ce624f6e8006a75c7904eb015`,
ember_glow `7dcc8eb84180de85c060576b73d188acc8a37ac2ff0d1308b813afefc61c41a4`, ember_spark `e7fcd0818a98c1e8a6e7130ddb711990efb3e8de59ddc9af4c05c29a3897eb8c`,
ember_ring `b95625fc5b7a2190264330d847d57dd21f12300ca9eb13585ce0500aae8b237b`, ember_rune `ece9e416de795a38dbc86799e78ce2c5ce8d935d975e149de22df1ef6168b4c8`.
ember_rune_v2 `9d90218ab94c3b14478b120feb8cff0fec9ed8341365446e1735feeeca683084` (`py -I tools/gen/fx_spell_textures.py --only ember_rune_v2` reproduces it byte for byte).
(The hashes are of the files as they are in the repository; whether the uploaded bytes are identical was not checked here.)
Moderation and in-game look: not checked.

## Shared spell textures (images, uploaded 2026-12-26 with the owner's yes)

Own work, generated by `tools/gen/fx_spell_textures.py` (seed 7, tintable white sprites); sources `assets/textures/fx/spell_*.png`. Used only by
`src/shared/Eldoria/SpellTextureDefs.luau` (the shared map of all non-ember spells). Flipbooks are Grid4x4. Moderation and in-game look: not checked.

| File | Asset id | SHA-256 | Status |
|---|---|---|---|
| `spell_glow.png` | 104261109070072 | `d1b82bf926b960c5e7ed7b77de22e66c394a7e72eb8b43f444e90e621613fd7d` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_arc_flipbook.png` | 117663143517098 | `a40bf1875a1f06c94664f878706c328e3368ca5565e2e8a73c88476aaa99b0e8` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_frost_flipbook.png` | 98250511985517 | `6ff63b24f83dfcd64c0048aaa62fba8402f3a6784258ffb4d341d2ebc88cbb6a` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_wisp_flipbook.png` | 130439470089137 | `7210afd31fc6b6aef28919c093f62c6a21e724181ac927f46baf4925af695742` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_splash_flipbook.png` | 70382506966022 | `069f861fccd4d8bb21f158bd24d112e6c46c9e57cd5a846a2b1bc5e164e44a7f` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_shard.png` | 92551373401512 | `6bbc8b0ca08aaaf35aeaf76bf788735c364679dcc3597016750cbb2b59be7a24` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_leaf.png` | 72023924449861 | `c615b15fd1cecb37eb9542a4db7b3313a8d51b1d8ce650bdb442fbd41cb7588c` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_petal.png` | 107704404242979 | `d95d034e269640a49d2ae8d0ff9340a0729bf14e59a48ff356137b16eafeaa68` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_droplet.png` | 139341518724764 | `fb50c6b94acbf6baf997846a2188ef2dd707184139ad5a909c9ed4a79bd9af8e` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_crescent.png` | 88475850071797 | `4a069a76de5f409c40dd2a0a3866836fd35a3ff1ecc28d1b2bbd0f34624de37c` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_star.png` | 89663575461649 | `ba387e427d78b5224ef61c4b6618ac832c7faf54cb524c5f2a412ded062155a8` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_spark.png` | 88619817988073 | `85325701a1c0edf32da3b23afa4d71c8e5ebdc32008e7314428267e693013cbe` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_ring.png` | 119412576234431 | `c3b278fca975fc9d84e2c0e8227678e2b82e1c5a3a049527de825584b00cffa5` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_vine.png` | 101498965267773 | `339114b57548b92dd7b2b3fe8d97e475b953937b8911f8d12915f541964d3da0` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_bark.png` | 74984069640230 | `49eb64a2e8be065937612e85ef6153f6181a0974f32735b938cb9e488c519d7b` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_rune_frost.png` | 135935489300307 | `3a7eaded97a33967e2c068e264d7bf8f7ac61e2b5376d9e581ce0653a8194e54` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_rune_nature.png` | 97279089847276 | `53eecd93a73ff1001d1e7c3962f1b22be9ec31df1859736318e1765c403b9a22` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_rune_moon.png` | 102087744933743 | `9c7a741237ea335dcc6478596cd3f7b2f31bf5e15ec28dbecdbcb49a29fb5026` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |
| `spell_rune_arcane.png` | 133528178697349 | `d3cd94294810f0e74d7038cb0318fc400a5205ae7107a34ef087d6854d772781` | in use (referenced by rig data; loaded and seen in a local Studio test scene 2026-12-28; not on the live game) |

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
In the game only roster_elf_f is still loaded: `src/server/FigureLibrary.luau` loads it at server start (sizes from
`src/server/RosterManifest.luau`) as the eight female figures that Elf players can choose; no enemy wears them.
roster_orc, roster_dwarf and roster_elf_m are replaced by the Robelior figures ("Robelior ready-made figures" below); their
uploads and manifest entries stay. `InsertService:LoadAsset` was verified in Studio only; a published place and the
runtime rigs are not verified. Studio UNVERIFIED for players.

| Upload | Asset id |
|---|---|
| roster_orc.glb (8 presets, superseded) | 109647793131260 |
| roster_orc.glb (8 presets, long hands, 2026-12-26, Approved) | 79877553203088 |
| roster_dwarf.glb (8 presets; miner cap with candle, superseded) | 103428955986135 |
| roster_dwarf_v2.glb (8 presets, plain miner cap, 2026-12-25, Approved, superseded) | 123326976255521 |
| roster_dwarf.glb (8 presets, long hands, 2026-12-26, Approved) | 88036136419175 |
| roster_elf_m.glb (8 presets, woodland, superseded) | 112943993004804 |
| roster_elf_m.glb (8 presets, woodland, long hands, 2026-12-26, Approved) | 118658669717351 |
| roster_elf_f.glb (8 presets, woodland, superseded) | 136130870064193 |
| roster_elf_f.glb (8 presets, woodland, long hands, 2026-12-26, Approved) | 100093920669602 |
| roster_kit_v1.rbxm (scripts, superseded) | 135508611434008 |
| roster_kit_v2.rbxm (scripts, all 4 races) | 125081306355326 |

Dwarf modular parts (no longer loaded by the game since Dwarf players wear the Robelior dwarf; `src/server/KitManifest.luau` stays):

| Upload | Asset id |
|---|---|
| kit_dwarf.glb (138 MeshParts `<slot>__<option>__<Part>__<channel>`, baked vertex colours, superseded) | 118775841628654 |
| kit_dwarf.glb (138 MeshParts `<slot>__<option>__<Part>__<channel>`, baked vertex colours, long hands, 2026-12-26, Approved) | 74918127671778 |

Studio UNVERIFIED in the game: loading, mesh names, sizes and colours after import.

Human modular parts (uploaded 2026-12-26; the look choice of Human players, loaded by `FigureLibrary.KITS`; own work,
`tools/gen/characters/export_human_kit.py`; `src/server/KitManifestHumanM.luau` and `KitManifestHumanF.luau`):

| Upload | Type | Asset id | Moderation | Operation |
|---|---|---|---|---|
| `kit_human_m` (105 MeshParts, baked vertex colours) | Model | 92413348831447 | Approved | `c21beb24-94d4-46ce-b022-0661279da537` |
| `kit_human_f` (103 MeshParts, baked vertex colours) | Model | 71970169358468 | Approved | `5a3053e6-6a8d-4749-9823-10b6841d9b05` |

Studio: `LoadAsset` showed all meshes of both. Not placed, not walk-tested; the figures in the game are UNVERIFIED.

Bandit modular parts (2026-12-26; no longer loaded since 2026-12-28: `Bandit` enemies and the Bandit Captain wear the six ready-made Robelior bandits or the Robelior human kit; own work,
`tools/gen/characters/export_bandit_kit.py`, local export `assets/export/bandit-kit-v1/kit_bandit.glb`; `src/server/KitManifestBandit.luau`):

| Upload | Type | Asset id | Moderation | SHA-256 |
|---|---|---|---|---|
| `kit-bandit-v1.glb` (110 MeshParts, baked vertex colours) | Model | 121604607545293 | Approved | `676717f66550d7a09668c726768bb98cb00b0d71f3c6ffd05dfe5a877dfd0548` |

Studio UNVERIFIED in the game, like the dwarf parts.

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

## Item icon images (2D, uploaded 2026-12-25; load check 98/98)

Source: `tools/gen/icons` (Blender), output `assets/ui/item-icons/<Item>.png` (256 px, transparent). Uploaded 2026-12-25 by the owner (user 12232298137, Open Cloud, Image). Status: a play-mode PreloadAsync check on 2026-12-25 returned Success for 98/98 ids. Licence: Eldoria Source-Available License; AI-assisted own work, ownership not legally reviewed, no commercial release before review (see `assets/specs/ui-icons.json`). Ids are set in `ItemIconImages.IMAGES`.

| Item | Asset id | Source PNG | Status |
|---|---|---|---|
| Arrow | `rbxassetid://101287820754948` | `assets/ui/item-icons/Arrow.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| AxeDwarfBearded | `rbxassetid://111313350830947` | `assets/ui/item-icons/AxeDwarfBearded.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| AxeHumanHatchet | `rbxassetid://81335876825512` | `assets/ui/item-icons/AxeHumanHatchet.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| AxeOrcCleaver | `rbxassetid://74151361159607` | `assets/ui/item-icons/AxeOrcCleaver.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| AxeOrcWar | `rbxassetid://74277189442612` | `assets/ui/item-icons/AxeOrcWar.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Bandage | `rbxassetid://136024929958636` | `assets/ui/item-icons/Bandage.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| BanditCoin | `rbxassetid://92405560219830` | `assets/ui/item-icons/BanditCoin.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| BoarHide | `rbxassetid://107683385022757` | `assets/ui/item-icons/BoarHide.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| BoneShard | `rbxassetid://130580216445331` | `assets/ui/item-icons/BoneShard.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Bread | `rbxassetid://92245492722838` | `assets/ui/item-icons/Bread.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| CopperRing | `rbxassetid://124118941612327` | `assets/ui/item-icons/CopperRing.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| CrossbowBolt | `rbxassetid://85188968284295` | `assets/ui/item-icons/CrossbowBolt.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerBandit | `rbxassetid://124080991467238` | `assets/ui/item-icons/DaggerBandit.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerBanditBoot | `rbxassetid://140126932461939` | `assets/ui/item-icons/DaggerBanditBoot.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerBanditShort | `rbxassetid://102096245750473` | `assets/ui/item-icons/DaggerBanditShort.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerBanditStiletto | `rbxassetid://107195643085355` | `assets/ui/item-icons/DaggerBanditStiletto.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerDwarf | `rbxassetid://106845675803729` | `assets/ui/item-icons/DaggerDwarf.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerDwarfChisel | `rbxassetid://84959512339009` | `assets/ui/item-icons/DaggerDwarfChisel.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerDwarfMining | `rbxassetid://121358799779836` | `assets/ui/item-icons/DaggerDwarfMining.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerElf | `rbxassetid://124478055240031` | `assets/ui/item-icons/DaggerElf.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerElfStiletto | `rbxassetid://75288959542080` | `assets/ui/item-icons/DaggerElfStiletto.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerElfThorn | `rbxassetid://92421936237325` | `assets/ui/item-icons/DaggerElfThorn.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerGoblin | `rbxassetid://96421683079331` | `assets/ui/item-icons/DaggerGoblin.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerGoblinHook | `rbxassetid://114831665241600` | `assets/ui/item-icons/DaggerGoblinHook.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerGoblinShiv | `rbxassetid://138087058245976` | `assets/ui/item-icons/DaggerGoblinShiv.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerHuman | `rbxassetid://115927085653109` | `assets/ui/item-icons/DaggerHuman.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerHumanHunting | `rbxassetid://123934068859635` | `assets/ui/item-icons/DaggerHumanHunting.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerHumanRondel | `rbxassetid://117806604089939` | `assets/ui/item-icons/DaggerHumanRondel.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerHumanShort | `rbxassetid://107040238981966` | `assets/ui/item-icons/DaggerHumanShort.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerHumanThrowing | `rbxassetid://91680989344809` | `assets/ui/item-icons/DaggerHumanThrowing.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerOrc | `rbxassetid://74873307938130` | `assets/ui/item-icons/DaggerOrc.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerOrcBone | `rbxassetid://119757236650032` | `assets/ui/item-icons/DaggerOrcBone.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerTusk | `rbxassetid://107541100767341` | `assets/ui/item-icons/DaggerTusk.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| DaggerUndead | `rbxassetid://77055769727641` | `assets/ui/item-icons/DaggerUndead.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| ElderStaff | `rbxassetid://103213074123716` | `assets/ui/item-icons/ElderStaff.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Elderwood | `rbxassetid://133030726015356` | `assets/ui/item-icons/Elderwood.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| FireArrow | `rbxassetid://84710373469493` | `assets/ui/item-icons/FireArrow.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Glowcap | `rbxassetid://123363461586984` | `assets/ui/item-icons/Glowcap.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| GoblinTrinket | `rbxassetid://122325294355212` | `assets/ui/item-icons/GoblinTrinket.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerBanditMace | `rbxassetid://95398689525050` | `assets/ui/item-icons/HammerBanditMace.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerDwarfGreathammer | `rbxassetid://135490287406162` | `assets/ui/item-icons/HammerDwarfGreathammer.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerElfOakmace | `rbxassetid://82828330382981` | `assets/ui/item-icons/HammerElfOakmace.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerGoblinClubhammer | `rbxassetid://130651271801968` | `assets/ui/item-icons/HammerGoblinClubhammer.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerHumanFlangedmace | `rbxassetid://132537261784015` | `assets/ui/item-icons/HammerHumanFlangedmace.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerHumanWarhammer | `rbxassetid://84602307190355` | `assets/ui/item-icons/HammerHumanWarhammer.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerOrcMaul | `rbxassetid://128496115523826` | `assets/ui/item-icons/HammerOrcMaul.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HammerUndeadGravemaul | `rbxassetid://73313650800962` | `assets/ui/item-icons/HammerUndeadGravemaul.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HealingSalve | `rbxassetid://80629444489525` | `assets/ui/item-icons/HealingSalve.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Herb | `rbxassetid://106400196287303` | `assets/ui/item-icons/Herb.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| HuntingCrossbow | `rbxassetid://123792279634169` | `assets/ui/item-icons/HuntingCrossbow.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| ImpAsh | `rbxassetid://117315873614134` | `assets/ui/item-icons/ImpAsh.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| IronHelm | `rbxassetid://110579517077140` | `assets/ui/item-icons/IronHelm.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| IronOre | `rbxassetid://96614939089549` | `assets/ui/item-icons/IronOre.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| IronSword | `rbxassetid://124144025130294` | `assets/ui/item-icons/IronSword.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| LeatherCap | `rbxassetid://114654324946316` | `assets/ui/item-icons/LeatherCap.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| LeatherGloves | `rbxassetid://119840345568824` | `assets/ui/item-icons/LeatherGloves.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| LeatherJerkin | `rbxassetid://137780963401338` | `assets/ui/item-icons/LeatherJerkin.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| MoonSalve | `rbxassetid://76410801201261` | `assets/ui/item-icons/MoonSalve.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Moonpetal | `rbxassetid://74949676330398` | `assets/ui/item-icons/Moonpetal.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| OldSword | `rbxassetid://117213247980446` | `assets/ui/item-icons/OldSword.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| PaddedTrousers | `rbxassetid://112920462805734` | `assets/ui/item-icons/PaddedTrousers.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| RatTail | `rbxassetid://101026323084145` | `assets/ui/item-icons/RatTail.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| RepairKit | `rbxassetid://87788309198822` | `assets/ui/item-icons/RepairKit.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Shortbow | `rbxassetid://99324336616805` | `assets/ui/item-icons/Shortbow.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SlimeGel | `rbxassetid://86334886501783` | `assets/ui/item-icons/SlimeGel.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearBandit | `rbxassetid://127830682058381` | `assets/ui/item-icons/SpearBandit.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearDwarf | `rbxassetid://92039325333627` | `assets/ui/item-icons/SpearDwarf.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearElf | `rbxassetid://82294483950490` | `assets/ui/item-icons/SpearElf.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearGoblin | `rbxassetid://104930196950037` | `assets/ui/item-icons/SpearGoblin.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearHalberd | `rbxassetid://104471064620404` | `assets/ui/item-icons/SpearHalberd.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearHuman | `rbxassetid://117524156610605` | `assets/ui/item-icons/SpearHuman.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearOrc | `rbxassetid://114820529356599` | `assets/ui/item-icons/SpearOrc.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpearWraith | `rbxassetid://127222438333790` | `assets/ui/item-icons/SpearWraith.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SpiderSilk | `rbxassetid://78662857695512` | `assets/ui/item-icons/SpiderSilk.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Stone | `rbxassetid://81335462239302` | `assets/ui/item-icons/Stone.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| StoneAxe | `rbxassetid://84936661262144` | `assets/ui/item-icons/StoneAxe.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| StonePickaxe | `rbxassetid://80182740036871` | `assets/ui/item-icons/StonePickaxe.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| StoneShard | `rbxassetid://95961637177099` | `assets/ui/item-icons/StoneShard.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordDwarfBroad | `rbxassetid://99638341773707` | `assets/ui/item-icons/SwordDwarfBroad.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordDwarfShort | `rbxassetid://76483017241129` | `assets/ui/item-icons/SwordDwarfShort.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordElfLeafBlade | `rbxassetid://119278367008335` | `assets/ui/item-icons/SwordElfLeafBlade.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordElfShort | `rbxassetid://137714719654575` | `assets/ui/item-icons/SwordElfShort.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordGoblinRusty | `rbxassetid://86879872160972` | `assets/ui/item-icons/SwordGoblinRusty.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordGoblinScrap | `rbxassetid://110206312576859` | `assets/ui/item-icons/SwordGoblinScrap.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordHumanArming | `rbxassetid://115367180694034` | `assets/ui/item-icons/SwordHumanArming.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordHumanBastard | `rbxassetid://87329013289794` | `assets/ui/item-icons/SwordHumanBastard.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordOrcSlab | `rbxassetid://85688653435259` | `assets/ui/item-icons/SwordOrcSlab.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| SwordUndeadGrave | `rbxassetid://78644674142321` | `assets/ui/item-icons/SwordUndeadGrave.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| TravelBoots | `rbxassetid://126804457331624` | `assets/ui/item-icons/TravelBoots.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WarArrow | `rbxassetid://81247520903753` | `assets/ui/item-icons/WarArrow.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WardAmulet | `rbxassetid://135128396480420` | `assets/ui/item-icons/WardAmulet.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WaterFlask | `rbxassetid://103193704555164` | `assets/ui/item-icons/WaterFlask.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Wildberries | `rbxassetid://136569752705786` | `assets/ui/item-icons/Wildberries.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WolfPelt | `rbxassetid://132500765011397` | `assets/ui/item-icons/WolfPelt.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| Wood | `rbxassetid://131664186365487` | `assets/ui/item-icons/Wood.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WoodenShield | `rbxassetid://96286492431911` | `assets/ui/item-icons/WoodenShield.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WoodenSword | `rbxassetid://98226454897875` | `assets/ui/item-icons/WoodenSword.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |
| WyvernScale | `rbxassetid://76265825311873` | `assets/ui/item-icons/WyvernScale.png` | Loaded in Studio (PreloadAsync 98/98, 2026-12-25); moderation checked: Arrow only |

## UI frame images (2D nine-slice art, uploaded 2026-12-26)

Source: `tools/gen/ui` (Blender), output `assets/ui/frames/<name>.png`, slice margins in `tools/gen/ui/slices.json`. Uploaded 2026-12-26 by the owner (user 12232298137, Open Cloud, Image); moderation Approved. Licence: Eldoria Source-Available License; AI-assisted own work, ownership not legally reviewed, no commercial release before review. Ids are set in `UiFrameImages.IMAGES`. Seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen.

| Frame | Asset id | Source PNG | Status |
|---|---|---|---|
| banner | `rbxassetid://94239398270585` | `assets/ui/frames/banner.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |
| button | `rbxassetid://92224905539033` | `assets/ui/frames/button.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |
| panel | `rbxassetid://118872566259929` | `assets/ui/frames/panel.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |
| parchment | `rbxassetid://123052281979457` | `assets/ui/frames/parchment.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |
| slot | `rbxassetid://94606523131904` | `assets/ui/frames/slot.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |
| tab | `rbxassetid://105275983457880` | `assets/ui/frames/tab.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |
| window | `rbxassetid://72702991762093` | `assets/ui/frames/window.png` | Approved (2026-12-26); seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen |

## Wildlife models v1 (2026-12-25)

Uploaded as Model assets through Open Cloud under user 12232298137 with the owner's approval. Own work, generated from
the project's Blender sources by `tools/gen/creatures/export_wildlife.py`. Only referenced by
`src/shared/Eldoria/WildlifeManifest.luau`. These uploads carry vertex colours and are superseded
(see the next tables; the current meshes are in "Wildlife models v1, toy style" below, the wolf's in "Toy-style wolf").

| Species | File | Asset ID | Moderation | SHA-256 |
|---|---|---|---|---|
| Deer | `creatures-deer-v1.glb` | 102685037446303 | Approved | `c65ed1d21ea94e9791c108830d4cd0dfc844ec9e597706ab59dd509e2e2b078d` |
| RoeDeer | `creatures-roedeer-v1.glb` | 111552405147288 | Approved | `77d6f624ad9b7751b28c1a3f0feb61dfe9ccd7c06c18f40d8e03343a9fcd34c3` |
| Rabbit | `creatures-rabbit-v1.glb` | 103674516194980 | Approved | `2a67511d0c31215e7841ed0c151aebea48ffcc73d5ebd322b86bbfbae40669b0` |
| Wolf | `creatures-wolf-v1.glb` | 81354793632023 | Approved | `739d3ee76d9adc247c6f4384a47f71d0aa34ee36e5bd0b7085a34c54a03da550` |

## Wildlife models v1, textured (2026-12-26, superseded: version 1 of the ids)

Uploaded as Model assets through Open Cloud under user 12232298137 with the owner's approval. Own work (project Blender
sources with fur and feather maps), exported by `tools/gen/creatures/export_wildlife.py`. These replace the vertex-colour
uploads above in `WildlifeManifest.luau`. Seen in a local Studio play test (2026-12-26): all twelve spawn with SurfaceAppearance and animate.

| Species | File | Asset ID | Moderation | SHA-256 |
|---|---|---|---|---|
| Deer | `creatures-deer-v1-fur.glb` | 108215826874491 | Approved | `514110482bb8ef29fde2c304466590431a892c32813ebfd98361c4fdd4ce898c` |
| RoeDeer | `creatures-roedeer-v1-fur.glb` | 116036412937194 | Approved | `e789741de84e64f80ea530d40b318af23c5e0ecc6250bf5196bbe95794741be3` |
| Rabbit | `creatures-rabbit-v1-fur.glb` | 102309597400893 | Approved | `1439886b6a9ce0ff08f0b64eea7742096aed53a483ff1b8ae7f1b27a110495c6` |
| Wolf | `creatures-wolf-v1-fur.glb` | 112105981467244 | Approved | `72d09ccfc85edf3797ea2395abfdc7f191e009a34ed02ffee5b6b21fcb5c956a` |
| Pig | `creatures-pig-v1-fur.glb` | 130821780693431 | Approved | `884fbfec95bd25d6c631a2e51c5c048f0025e9b1c18af4867ea6a3a427ec0881` |
| Sheep | `creatures-sheep-v1-fur.glb` | 128274815488680 | Approved | `6a97c5b9f447fd2c5be44904588142560368e870ff700046a0b1fd4cc07ca82c` |
| Goat | `creatures-goat-v1-fur.glb` | 103401732480307 | Approved | `296a089cda7eae0bfadbe3b97de9d0e8216e6bf8911dc3cb7ffb3b3b1d7c5fa1` |
| Cow | `creatures-cow-v1-fur.glb` | 119831940106163 | Approved | `d67c1e82a9be998cf8bdd95c69b9c759a97d169be986cc43a84a55a0f1e00c71` |
| Horse | `creatures-horse-v1-fur.glb` | 136532392423145 | Approved | `bc853ddbb7685cb215e9ca2ce2a6e41bf9ad7323a8b9b300c853cabadd5305b1` |
| Hen | `creatures-hen-v1-fur.glb` | 87614297042913 | Approved | `5336560c4b9d6501b08e91c574cb277d67cf2e87b9ba03b94b48fbe170283ad5` |
| Rooster | `creatures-rooster-v1-fur.glb` | 71255485119926 | Approved | `9306c35d933fccf9502392c0f385bfdb44872bd1009c370410eeb5404a43e631` |
| Goose | `creatures-goose-v1-fur.glb` | 123707382048571 | Approved | `38186d4bce4c7152d53ef66ef68ec55b953d7442fc7e8fdc4134ac7964a5c524` |

## Wildlife models v1, reshaped (2026-12-26, version 1 of these ids)

Same pipeline and approval, new shapes for seven species. These replace their textured ids above. Since 2026-12-29 the ids of these seven (and the other five of the textured table) hold toy meshes as version 2 (the wolf id 133244102577103 is superseded, see the next section); the SHA-256 values here are those of the fur files.

| Species | File | Asset ID | Moderation | SHA-256 |
|---|---|---|---|---|
| Deer | `creatures-deer-v1-fur2.glb` | 131860023049659 | Approved | `892f176057a855a477b78517dd1a33d1167e410bc8c857725937ff6888c549fd` |
| RoeDeer | `creatures-roedeer-v1-fur2.glb` | 80060817170620 | Approved | `88afb95c0d1acb8250db5139bb9b30598ac7143e770e6c7ef0ce1c712010b460` |
| Rabbit | `creatures-rabbit-v1-fur2.glb` | 118744979473358 | Approved | `52ccdf8d745399613daffeefb67fe327904f81e7663fb64585548e9b93f3f6d2` |
| Wolf | `creatures-wolf-v1-fur2.glb` | 133244102577103 | Approved | `0e09d88e911a054b5329e102f11bcdc4ff43b63e7e9b5f98c55ed2a674c93450` |
| Pig | `creatures-pig-v1-fur2.glb` | 89776767392487 | Approved | `444423c6ee60941d86e71d1e70e972a117402fcd1f88d06e93c02b7c3e79381f` |
| Cow | `creatures-cow-v1-fur2.glb` | 136164507191009 | Approved | `d672c4e18e1ceb957e8d9d0747e39c3e7221f170e26f85e587f7855e255075c9` |
| Horse | `creatures-horse-v1-fur2.glb` | 95734697232570 | Approved | `74c36b670b5d67671c4fd85ad5f02333140487e97874db3b3065f5d93b9c113a` |

## Toy-style wolf (2026-12-27, current)

Uploaded as a Model asset through Open Cloud under user 12232298137 with the owner's approval. Own work, exported by
`tools/gen/creatures/export_wildlife.py` from `assets/source/creatures-wolf-v1-fur.blend`, before the palette export of
2026-12-29. The current exporter reads `assets/source/eldoria-creatures-wolf-v1.blend` and embeds palette maps, so it does not
reproduce this GLB byte for byte. This id replaces 133244102577103 in `WildlifeManifest.luau`; no playtest with a spawned enemy.

| Species | File | Asset ID | Moderation | SHA-256 |
|---|---|---|---|---|
| Wolf | `creatures-wolf-v1-toy1.glb` | 114032406348678 | Approved | `6abeb234bb92298cdcc55abae679acec56451cde6c73696d942483daec3a3832` |

## Wildlife models v1, toy style (2026-12-29, current except the wolf)

The faceted toy meshes were uploaded on 2026-12-29 **over the 12 existing asset ids** (same ids as the rows
above that name them as current; the asset now has version/revision 2, moderation Approved). Version 1 of each id is the
fur mesh of the tables above. **The wolf row is superseded**: the owner chose the toy wolf 114032406348678 (section above), and
the source of the wolf uploaded here was removed. Source of the other eleven: the toy blends
`assets/source/eldoria-creatures-<species>-toy-v1.blend`, exported
by `tools/gen/creatures/export_wildlife.py` (PR 572, merge commit 530401ce); upload files
`%USERPROFILE%\Documents\EldoriaUpload\creatures-<species>-v1-toy2.glb`. Checked: all 12 built from main code in a
throwaway local Studio place and animate; lie/rest poses seen for deer, roe deer, goat and wolf. No real place (hub,
Vier Reiche) is synced yet.

**Rollback needs both** (the eleven species, not the wolf): asset version 1 of the ids and their `WildlifeManifest.luau`
entries from before commit c996a68e (manifest and mesh must come from the same mesh; otherwise the animal is missing or
misplaced). For the wolf see docs/WILDLIFE-DESIGN.md.

| Species | File | Asset ID | Version | Moderation | SHA-256 |
|---|---|---|---|---|---|
| Deer | `creatures-deer-v1-toy2.glb` | 131860023049659 | 2 | Approved | `9f91e6e1697595958ce2e1029c911779a3693309ae2b37b4d7cba5025d4671b3` |
| RoeDeer | `creatures-roedeer-v1-toy2.glb` | 80060817170620 | 2 | Approved | `b60f091ab8b8c46adbd7ff65e7fcc5ed8c27dd22b543eb291f0bac211b46ca2b` |
| Rabbit | `creatures-rabbit-v1-toy2.glb` | 118744979473358 | 2 | Approved | `e145feaff2b4242273caa4aa8532e9f695d950920cff42d526337b2913e16f27` |
| Wolf (superseded) | `creatures-wolf-v1-toy2.glb` | 133244102577103 | 2 | Approved | `f1bd28b2b2761ebf96dfd95b40051f54a83617e5bd7ed4b3280e9b246ce293eb` |
| Pig | `creatures-pig-v1-toy2.glb` | 89776767392487 | 2 | Approved | `ade9ecb921e8128032faff08f99b509b8f6f0a3eda2257390aa9197498a8fb1a` |
| Sheep | `creatures-sheep-v1-toy2.glb` | 128274815488680 | 2 | Approved | `8e7e89c56294317b07ee692c1a40b237e4416fd6d6ae23649d6f1e7808062f93` |
| Goat | `creatures-goat-v1-toy2.glb` | 103401732480307 | 2 | Approved | `35598cb2b68a805f44ca861bb66c06af54e7500f26393b649282ce41afe35592` |
| Cow | `creatures-cow-v1-toy2.glb` | 136164507191009 | 2 | Approved | `7bec95fd1406033055e757a76b93a7787c773ba623f0125c43c4484956a122b7` |
| Horse | `creatures-horse-v1-toy2.glb` | 95734697232570 | 2 | Approved | `eb8af835b152dc98cf0b0629b5d019bdf3a752bc86b1333247db4cff7e380f18` |
| Hen | `creatures-hen-v1-toy2.glb` | 87614297042913 | 2 | Approved | `0ef6e5bd30da02fafbfeb917cec07ac7c0e6fa013a406fe867db9175764b780f` |
| Rooster | `creatures-rooster-v1-toy2.glb` | 71255485119926 | 2 | Approved | `42ee840f3e4ac2dcd3dcef7a413dfb26f5dafab9ae122ff6362ed3294cabf2ea` |
| Goose | `creatures-goose-v1-toy2.glb` | 123707382048571 | 2 | Approved | `bacd9ca1e42b504bddd301169fa9291a2cc93a31019d32fe2d058125a806a16c` |

## Low-poly race concept figures (2026-12-26)

Uploaded as Model assets (owner approved, moderation Approved). Concept drafts, not wired into the game. Imported in a local Studio place at 1/3.57 of stud size; part colour must be set to white.

| File | Asset id | SHA-256 |
|---|---|---|
| lowpoly-human-v1.glb | 79570587825184 | 99d86b3df1ba638f245f55407c8b73fddc41b387d7950cc20e01cd9be33f9fac |
| lowpoly-orc-v1.glb | 81139346325041 | 623bc636ddba216250d31922d7d30a488d42a3151bf8bd3b9a02e45084cd57d3 |
| lowpoly-elf-v1.glb | 82381522235668 | 45f4931ae8ed9573f22df5db135083f7d85167a3f54a8bf257b6332b0c4997ac |
| lowpoly-dwarf-v1.glb | 93733323796289 | 346bf9f99ee62f4f3c599361a6b24e7e6d3d2b801137631c92f1672ad06ad777 |

## Race selection preview figure (2026-12-27)

No longer used: since 2026-12-28 the race selection screen shows, for all four races, the figures the players wear
(`FigureLibrary.previewModel`, published by `src/server/PreviewFigurePublisher.luau`; ids under "Robelior human kit" and
"Robelior ready-made figures"). Before that, this comic-style figure was the Human preview only. Last version: v4, source `robelior_figure_human_m-v4-20261227.glb`, creator user Rbrtwnklr (userId 12232298137). v2 (source
`robelior_figure_human_m-v2-20261227.glb`, uploaded 2026-12-27) was superseded by v4. Neither is referenced in `src`.

| Upload | Type | Asset id | Moderation |
|---|---|---|---|
| `robelior_figure_human_m v4` (name "RobelioR human figure v4", 16 MeshParts: 15 R15-named plus `Head__2`, grey MeshParts without TextureID, imported at 0.28 scale, 1.786 studs imported = 6.38 after factor 1/0.28) | Model | 74985343308308 | Not recorded |
| `robelior_figure_human_m v2` (15 R15-named MeshParts, vertex colours, imported at 0.28 scale) | Model | 138255623344970 | Approved |

Studio: v4 `LoadAsset` probe in a local disposable place on 2026-12-28 (name, creator, 16 MeshParts, imported height). v2 `LoadAsset` and part names checked on 2026-12-27. The look on the selection screen is UNVERIFIED.

## Robelior human kit (male, modular)

Two asset generations. `FigureLibrary` (`ROBELIOR_BASE_ASSET_ID`, `ROBELIOR_KNIGHT_ASSET_ID`) loads the v4 pair; the male Human wears them, falling back to `kit_human_m`. `Bandit` enemies and the Bandit Captain wear the same loaded kit with a dark brown outfit tint only while none of the six ready-made bandit figures is built, falling back to the `CreatureFactory` figure.

| Upload | Type | Asset id | Moderation | sha256 | Status |
|---|---|---|---|---|---|
| Robelior human m base v4 (`kit_robelior_human_m_base-v4-20261227.glb`) | Model | 125711025222852 | Reported by another session, not verified | `18cb49047f4985791b37802297d6ceb2a8cad2b645304d237287faadcf84fa82` | Current (used in game) |
| Robelior human m knight v4 (`kit_robelior_human_m_knight-v4-20261227.glb`) | Model | 101360452151432 | Reported by another session, not verified | `94eb5382300ec0f1b95a50eda159c7c627821d854e2707d98647e44a453cc09f` | Current (used in game) |
| Robelior human m figure v4 (`robelior_figure_human_m-v4-20261227.glb`) | Model | 74985343308308 | Reported by another session, not verified | `c71d790bea7eb7ddf96877b955c0a5536ae9f14fce4b7d7a0d60b5c3996a648e` | Not used in game |
| Robelior human m base v3 (35 MeshParts) | Model | 121531509350423 | Approved | `49f78e3ca92dfd9fb843ba2cd16b29f84c5aaeb59891c37d452026a1f0915dfd` | Superseded by v4 |
| Robelior human m knight v3 (29 MeshParts) | Model | 120238810024187 | Approved | `b5d9398fb70a6cafe811fefb0d938c4238fcc8a7e76ecfe75e0cb587e7d5f8a9` | Superseded by v4 |

v3 was uploaded 2026-12-27 and verified (names and sizes against the manifests) in the Vier Reiche Studio draft. The v4 file-to-id match and
moderation are reported by another session and are NOT yet verified here; nothing was tested in Studio with v4. Not yet verified in game.

## Robelior ready-made figures, elf, dwarf, orc and six bandits (2026-12-28)

Own work (`tools/gen/characters/export_robelior_race_figure.py`, `export_robelior_bandit_figure.py`; the bandit clothing generators come from commit 290972c2 of branch feat/clothing-kits and are not in this tree). Account uploads by creator user id 12232298137 for Studio tests, type Model; moderation Approved as returned by the Open Cloud upload operation response. Inserted and viewed in Studio on 2026-12-28; The six bandits are wired in code, not walk-tested: every `Bandit` enemy, the Bandit Captain included, wears one of them per spawn (`FigureLibrary.RACES`, `src/server/BanditFigureManifest.luau`). Elf, dwarf and orc are wired in code, not walk-tested: `ElfRogue`, `DwarfOutlaw` and `OrcRaider` enemies and Elf (male, the default), Dwarf and Orc players wear them (`FigureLibrary.RACES`, `src/server/RobeliorRaceFigureManifest.luau`). Front, side and rear renders not reviewed for this export; owner acceptance pending (Model Definition of Done still open).

| File | Figure | Type | Asset id | Moderation | SHA-256 |
|---|---|---|---|---|---|
| `robelior_figure_elf-v1-20261228.glb` | Elf man, green ranger | Model | 93100436695017 (superseded by 129003685619999) | Approved | `aad580e1f28741ddc4e48f893b3246be260cb6db5e71d7e9642285c50e064244` |
| `robelior_figure_dwarf-v1-20261228.glb` | Dwarf man, rune leather and steel plate (superseded by v2: closed beard) | Model | 82233702386294 | Approved | `2d3ad4ab882ca9707cad24222af4bb7f066b1cdd6e8cc8b13e4f8ca6f8001f80` |
| `robelior_figure_orc-v1-20261228.glb` | Orc man, spiked fur harness | Model | 88132176182433 | Approved | `4aebd3dfdf7def34b6f138d4be05b24d57befc5328909acd4c5e3e2bafb32233` |
| `robelior_bandit_a-v1-20261228.glb` | Bandit a, hooded enforcer | Model | 88602491481972 | Approved | `6a1ce91a5638fe5ed9032970282ab452e6984468337ced59eb86c7ec685e7057` |
| `robelior_bandit_b-v1-20261228.glb` | Bandit b, raider with dreadlocks | Model | 127684222239556 | Approved | `12ff37bdaf9eace0ec65a102b350c067b1a443626d6ea76331850a168944ecf8` |
| `robelior_bandit_c-v1-20261228.glb` | Bandit c, masked thief | Model | 78838652016443 | Approved | `4e1ac4375b1719d4f84a8681bc0ed36239eba62ce9d37565551efab89af8a81c` |
| `robelior_bandit_d-v1-20261228.glb` | Bandit d, one-eyed smuggler | Model | 120217995772565 | Approved | `2c2b91d7ac4c1e6686f174158ea95bb74b37937e9bdc742af4ad070897bef8d9` |
| `robelior_bandit_e-v1-20261228.glb` | Bandit e, scarred cutthroat | Model | 130698752641485 | Approved | `ed1f435fb9c10a8ced8a1a10789df8e538429a92ceababb4ba4ae60d733328e2` |
| `robelior_bandit_f-v1-20261228.glb` | Bandit f, old wolf | Model | 109278802390473 | Approved | `b226224fa943ff4ff04c9a586991dfb80b580ccd44090c1c417fc439074f8a35` |
| `robelior_figure_dwarf-v2-20261228.glb` | Dwarf man, beard reshaped so that the mouth is visible (2026-12-29, current) | Model | 72825286555710 | Approved | `b4fc4eac2d0c1e18f1f4844e4b27dfd8fb7e41e0ed4be8df8caeb32dec28ffa4` |

### Mouth packs (2026-12-29)

Own work (`tools/gen/characters/export_robelior_mouths.py --pack`), uploaded by creator user id 12232298137, loaded by `src/server/MouthLibrary.luau`
([MOUTH-MOVEMENT](../../docs/MOUTH-MOVEMENT.md)). In a disposable Studio place on 2026-12-29 all meshes loaded with their vertex colours, and names, sizes
and triangle counts matched the files. Seen on a figure there: only the dwarf, at rest and wide open, from the front. Not run in the game.

| File | Pack | Type | Asset id | Moderation | SHA-256 |
|---|---|---|---|---|---|
| `robelior_mouths_human.glb` | Human man, 5 faces, 15 meshes | Model | 109627192944807 | Approved | `ef2389dc5d3a436f400191e1db5d25067802f696f0abefafafdd1821fb473d9b` |
| `robelior_mouthpack_elf.glb` | Elf man, 7 meshes | Model | 78595629256002 | Approved | `0bb525f794a1ac9ab78db1546658531773b07785cb3e89428bf6b44ca87fbf2c` |
| `robelior_mouthpack_dwarf.glb` | Dwarf man v2, 7 meshes | Model | 117780680219008 | Approved | `6b8216b1e3a5cc026f07167091380f5f9d556e90f9f424ad5bfc129335c8fc0c` |
| `robelior_mouthpack_orc.glb` | Orc man, 7 meshes | Model | 99368682887136 | Approved | `db82383e705fac31f6aea78346fbf167c05c30047e20590e3cf67123a62546e6` |

### Orc as a modular kit (2026-12-29)

Own work (`tools/gen/characters/export_robelior_race_kit.py --race orc`, `export_robelior_mouths.py --race orc --tag v1-20261229`). Uploaded 2026-12-29, creator 12232298137.
The ids are in `assets/characters/race-figures/kit-releases.json` (written by `export_race_kit_manifest.py`).
Runtime test 2026-12-29 (Play session of Vier Reiche, one client, code loaded at runtime, nothing saved): default look worn and equal by eye to the figure, mouth meshes exchanged, a second face/hair/beard without shoulders worn (the fur cuffs then float). Walking, attacks, a synced boot and race selection not tested; owner acceptance pending.

| File | Content | Type | Asset id | Moderation | SHA-256 |
|---|---|---|---|---|---|
| `kit_robelior_orc-v1-20261229.glb` | Orc man in parts: body, 3 faces, 3 hairstyles, 3 beards, 6 garments; 53 meshes, 198,034 triangles, largest 17,568 | Model | 105746221831927 | Approved | `df0d5f95b9477b74289ec0db551f63be89bdb32a24bb3015232a75b9ead13337` |
| `robelior_mouths_orc-v1-20261229.glb` | Mouths for its 3 faces; 11 meshes, 9,134 triangles, largest 3,442 | Model | 71893974077487 | Approved | `c29b26ace634fea8c43b43a24436af45203a15d0352122d3290acf2424615411` |

## Enemy models v1 (2026-12-28)

Superseded by "Enemy models v3 (2026-12-29)" below; kept for provenance.

Static multi-mesh Models with vertex colours (Open Cloud upload, all moderation Approved). Exporter: `tools/gen/characters/export_enemy_glb.py` at commit 99e17bc6. No joints or animation yet.

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| orc_warrior_common | 101740304507239 | 33cca745b533b77e |
| orc_warrior_rare | 97349662982492 | 49ffb3d9653a0016 |
| orc_raider_light | 138826422996702 | ee5b0e23ba6526e2 |
| skeleton_warrior_common | 71987929023874 | 62a92c83d1176732 |
| skeleton_warrior_uncommon | 132746075766364 | a0a05fde5f495890 |
| skeleton_warrior_rare | 130906289356708 | 99a3a47be0db87f9 |
| skeleton_warrior_legendary | 94095695732453 | 3cb6f9e08e8697ed |
| minotaur_brute_uncommon | 100216422187464 | f9d1c7042fb1dcb5 |
| cave_troll_common | 72747322969387 | 39becd3e44affd30 |

## Test assets: one-piece torso garment (spike, 2026-12-29)

Own work, not loaded by the game; only for comparing a rigid one-piece torso garment. Source:
`tools/gen/characters/spike_one_piece_torso.py` (generators of the race figures; file stems carry their
date 20261228, built 2026-12-29). Creator 12232298137, moderation Approved. Studio: built temporarily in
edit mode in the Orc realm place (waist turned 55 degrees, bent 30 degrees), nothing saved or published;
walking, attacks and player avatars not tested.

| Asset | Id | GLB SHA-256 |
|---|---|---|
| spike_onepiece_dwarf-20261228 | 87911089267847 | 9b0880ae883ab24debd0a74e03a0063f42d049072940b1dde97c7a9ba63da0cb |
| spike_onepiece_orc-20261228 | 83638846928674 | 0da50910d089a0ffed10d7046dd45e7b8c09cb9d63e839604917ff874c456a50 |
| spike_onepiece_elf-20261228 | 70556196268545 | e292598ea77d23b8b3e8036c668edaba00a3c8b3fb0202da4cfa76d58e68ae16 |

## Test assets: flexible elf cloak (spike, 2026-12-29)

Own work, loaded as the elf cloak by `RobeliorRaceFigureManifest.luau`. Skinned one-mesh cloak (10 bones) from `tools/gen/characters/spike_flex_cloak.py`, since then
`tools/gen/characters/export_robelior_cloak.py`. Its export `robelior_cloak_elf-v1-20261229.glb` is byte for byte the file of
132502298747002 (same SHA-256), so that asset can be used as it is. The figure for it, `robelior_figure_elf-v2-20261229.glb`
(without the rigid cape, SHA-256 `2020060faf4706e10ee52e4ce1b7d634b50e39e13da111787b37313190669cce`), is uploaded as **129003685619999** (2026-12-29, moderation Approved) and named in the figure manifest.
Creator 12232298137, moderation Approved. Open Cloud kept bones and skin weights (GLB and FBX). Resizing the
imported MeshPart does not move its bones, so export 1 unit = 1 stud. Tested in a Play session of the hub place
(cloak attached at runtime, client-side spring drive, one client; walk, jump, dodge, wind), nothing saved.

| Asset | Id | Note | SHA-256 |
|---|---|---|---|
| spike_flexcloak_elf glb | 98828734367975 | superseded (metre scale) | bb4ab4d685e9dbd40ee507d609f00291a423e7be1435c6b2288395be0de7bbb1 |
| spike_flexcloak_elf fbx | 98993388416342 | superseded (cm scale) | 35b2d6e2be687a9ce9dda3b17087365235c0e7a7f86e7b1c2be9e621c8614c18 |
| spike_flexcloak_elf_studs glb | 124875844856472 | superseded (still metre scale) | ede6b5432c4b93de9971b459dac278f522780a3f84ac9b3e030554eab9fb95ba |
| spike_flexcloak_elf_v3 glb | 132502298747002 | stud scale, tested | 616ecd0eb147f8aeee70321526efd340a973a00598f6210c35c08f349183a254 |

## Flexible cape of the Robelior human knight (2026-12-30)

Own work, `tools/gen/characters/export_robelior_cloak.py --figure human_m_knight`, named by `CAPE_CLOTH_ASSET_ID` in
`tools/gen/characters/export_robelior_kit.py`; the two rigid cape meshes stay as the fallback. Creator 12232298137, moderation Approved.
Play session of the Hub on 2026-12-30 with the code loaded at runtime (nothing saved, one client): worn by the player, one piece under a 55 degree waist twist with bend, while running, turning, jumping and dodging; the belt strap shows through at times while running; synced boot, enemies and many capes at once not tested.

| Asset | Id | GLB SHA-256 |
|---|---|---|
| robelior_cloak_human_m_knight-v1-20261230 | 114153927399013 | c4a5786ca5360102b68e57ca0e0bd81e748f115cc02f6056028b247d5ad5b543 |

## Leather armour of the Robelior human man (2026-12-30)

Own work, `tools/gen/characters/export_robelior_leather.py` and `export_robelior_cloak.py --figure human_m_leather`. Creator
12232298137, moderation Approved. Not the default outfit yet. Seen in a Play session of the Hub on 2026-12-30 with the code loaded at runtime (nothing saved, one client), worn by the player through an explicit choice: standing, running, turning, jumping, dodge roll; synced boot, strong waist twist and many wearers not tested.

| Asset | Id | GLB SHA-256 |
|---|---|---|
| kit_robelior_human_m_leather-v1-20261230 | 138253540225453 | bc7acc9b34a9e69558b91653cad99f7397d4c7e85812eb0b7a5b32c67504ad16 |
| robelior_cloak_human_m_leather-v1-20261230 | 90022314686970 | 00a480aa7009c12716c412315b906aec6518e9ad530de5a39f2aa68ed2635ffe |

## Enemy models v3 (2026-12-29)

Static multi-mesh Models with vertex colours (Open Cloud upload, all moderation Approved). Exporter: `tools/gen/characters/export_enemy_glb.py` at commit 5810872c. No joints or animation in the assets; not inserted or tested in Studio.

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| orc_warrior_common | 73949395468578 | 143b146a415954db |
| orc_warrior_rare | 137211204509314 | acd6040dc1c61e1e |
| orc_raider_light | 99857538161772 | b39aed82d70bb1ec |
| skeleton_warrior_common | 113034952722734 | 3d301d611aab7e47 |
| skeleton_warrior_uncommon | 115128357887852 | 5e15d4689930ef4a |
| skeleton_warrior_rare | 73386239428231 | edb0161092b56885 |
| skeleton_warrior_legendary | 88850982380041 | 9b1e6714649049d7 |
| minotaur_brute_uncommon | 118553456968865 | ebb32bdc0bfb5ddd |
| cave_troll_common | 86169978859342 | 91911970c77163d5 |

### Toy goblin and kobold (2026-12-30, GLB v4)

Part of this section because `enemy_rig_data.mjs` reads it; the exporter commit above does not apply. Exported with `export_enemy_glb.py --version 4` at commit 0d686934. All moderation Approved (creator 12232298137). Loaded in a Studio edit view (static, throwaway place; all meshes present, heights: goblin 5.00, kobold 5.06). Wired behind switch `EldoriaEnemyRigs` (default off). Not playtested; the playtest of 2026-12-29 was with the superseded v2 meshes (see below).

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| goblin_common | 131999231066908 | d0c0ce520dfcaed4 |
| goblin_uncommon | 77454392780989 | e565f2c5446c3717 |
| goblin_rare | 138751681852752 | ac4cda8a854672ea |
| goblin_legendary | 71887532369764 | ca48962714eb9be2 |
| kobold_common | 131752748331372 | d17952ad615579fc |
| kobold_uncommon | 87492535106177 | 2751d2edea2fbb6c |
| kobold_rare | 138932260110483 | 4cc3d152abda7f16 |
| kobold_legendary | 127945927297841 | 7dba9ac1e7531ac1 |

### Toy zombie and skeleton archer (2026-12-30, GLB v4)

Part of this section because `enemy_rig_data.mjs` reads it; the exporter commit above does not apply. Wired behind switch `EldoriaEnemyRigs` (default off), melee only. Static Models, all moderation Approved (creator 12232298137). Exported with `export_enemy_glb.py --version 4` at commit 0d686934. Loaded in a Studio edit view (static, throwaway place; all meshes present, heights: zombie 5.30, skeleton archer 5.74); not playtested.

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| skeleton_archer_common | 99190519061652 | 234cc61db85e023c |
| skeleton_archer_uncommon | 70541677870307 | 2ca52ef1a2c98a0d |
| skeleton_archer_rare | 132817438054678 | 06d645569f3ca51e |
| skeleton_archer_legendary | 72250951096988 | 45d0892304248875 |
| zombie_common | 98645334993940 | c5d1474072a4b12f |
| zombie_uncommon | 135058180360782 | c072daeeb96647d8 |
| zombie_rare | 120588061927013 | 69f84abedcb405ad |
| zombie_legendary | 95079413943927 | 6d6632fa0f1e4f89 |

### Toy bandit, orc shaman, shadow cultist and necromancer (2026-12-29)

Part of this section because `enemy_rig_data.mjs` reads it; the exporter commit above does not apply. Wired behind switch `EldoriaEnemyRigs` (default off), melee only. Static Models, all moderation Approved (creator 12232298137). Exported with `export_enemy_glb.py --version 1` (GLB v1) at commit 57c08a42. All 16 loaded and viewed in a Studio edit view (static, throwaway local place; front and back; all meshes present, heights 5.40-5.74); not playtested.

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| bandit_common | 79430215977619 | 9906c334968c2ab7 |
| bandit_uncommon | 131212014907459 | b6c478fd4c976d10 |
| bandit_rare | 84646406025020 | 4b13e1db294e6648 |
| bandit_legendary | 99274227483977 | 4f2edfdb31fa8729 |
| orc_shaman_common | 133341892865873 | e5ef096aba10d44b |
| orc_shaman_uncommon | 90597327001099 | f8fb0a5d692ae58f |
| orc_shaman_rare | 108784591223706 | 53813dc8770d9b26 |
| orc_shaman_legendary | 91463099352888 | 7f06996478e7a5c3 |
| shadow_cultist_common | 131622287473923 | c0fd4d120a846f6b |
| shadow_cultist_uncommon | 122755892021538 | cf6e9577517f21f8 |
| shadow_cultist_rare | 119295462064384 | ce8e595fc4a230de |
| shadow_cultist_legendary | 112781661470317 | 7ca428aad7d428d8 |
| necromancer_common | 134590592423220 | 36098b3f6f7e7abe |
| necromancer_uncommon | 101770844984882 | 716984d870500d21 |
| necromancer_rare | 83205744211544 | 85eb84432a95e73f |
| necromancer_legendary | 96190024148661 | 42b94154b925d70b |

### Axe knight (2026-12-30)

Part of this section because `enemy_rig_data.mjs` reads it; the exporter commit above does not apply. Owner design (cardboard figure), uploaded on the owner's request. Exported with `robelior_axe_knight.py --out` (GLB v4, commit c43d802f). Static Model of 16 meshes in studs, moderation Approved (creator 12232298137). Rig built with `EnemyRigBuilder.build` in a throwaway Studio place on 2026-12-30: stands upright, idle, walk, attack and hit clips play, the axe stays in the hand. Spawning, AI, damage and loot not playtested. Superseded, do not use: v1 88575880000513 (exported in metres, too small), v2 136896636988517 and v3 134899594669870 (cloth cut through the armour at bent joints). Wired behind switch `EldoriaEnemyRigs` (default off).

Loot pieces, uploaded only, not wired and without item definitions; exported in metres like the Robelior human kit: armour kit v3 120995112256925 (v1 110053764868463 and v2 78756778472176 superseded), axe v1 85942232282503.

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| axe_knight_common | 122709265305489 | dc4c53d95921a092 |

## Toy goblin and kobold v2 (2026-12-29, superseded)

Superseded by "Toy goblin and kobold (2026-12-30, GLB v4)" above; kept for provenance. Exported with `export_enemy_glb.py` from the branch state of commit 5b05aea0. All moderation Approved (creator 12232298137). Loaded in a Studio edit view (static). Studio playtest of these meshes in a throwaway place 2026-12-29: 4 goblins and 2 kobolds spawned rigged with weapons, walked and attacked (not all presets, not the Warlord).

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| goblin_common | 95744244694459 | c68c77c3d2122929 |
| goblin_uncommon | 130083377113143 | 411e699c9319385e |
| goblin_rare | 131669437214177 | 543ecfe814e135fb |
| goblin_legendary | 74377981577928 | febb5a0d4ba8a0d2 |
| kobold_common | 123646921859503 | 8c5cf8a1c005f1d3 |
| kobold_uncommon | 133165049341989 | 8340c82bc73adac3 |
| kobold_rare | 78124868527148 | 628c006ab0019188 |
| kobold_legendary | 114753523716323 | eaf106f2a8cd33ab |

## Toy zombie and skeleton archer (2026-12-29, superseded)

Superseded by "Toy zombie and skeleton archer (2026-12-30, GLB v4)" above; kept for provenance.

Uploaded only, not wired into the game. Static Models, all moderation Approved (creator 12232298137). Exported with `export_enemy_glb.py`: skeleton archer (GLB v2) from the branch state of commit 5b05aea0, loaded in a Studio edit view (static); zombie (GLB v3) from the branch state of commit eb858129, not loaded or tested in Studio.

| Preset | Model id | GLB sha256 (first 16) |
| --- | --- | --- |
| skeleton_archer_common | 113753272991524 | 53c6d737650b6002 |
| skeleton_archer_uncommon | 72113063888670 | c2fb0d674baa1cb1 |
| skeleton_archer_rare | 74963091481333 | 7cf1c7bb41ccb8be |
| skeleton_archer_legendary | 93374587583771 | 976096cffe76986f |
| zombie_common | 81716981538091 | 6a17c9616978184c |
| zombie_uncommon | 97816003284733 | b06b885b358f36a3 |
| zombie_rare | 105811620024786 | 83f92fdd21bd9a44 |
| zombie_legendary | 92004651791255 | 66dbeffb0879087d |

## Toy demon, treant, giant spider, basilisk and dragon (2026-12-30)

Own work, static multi-mesh Models with vertex colours, uploaded 2026-12-30 with the owner's approval, all moderation Approved. Exporters:
`tools/gen/characters/export_enemy_glb.py` (demon, treant) and `tools/gen/creatures/toy/export_enemy_beasts.py` (the three beasts) at commit 0f0bcaeb
(merged to main in a5d4417f). All 20 loaded through InsertService in a disposable Studio edit view (mesh counts and sizes matched, coloured).
No rig, animation, collision or walk test; nothing is wired into the game. `*_glow` meshes get no Neon material automatically: whoever wires a model has to set it.

| Preset | Model id | GLB SHA-256 |
| --- | --- | --- |
| demon_common | 76578074467724 | 54d7c03451c3cc0fe7c888df93581484c0743ee2e7dc745666e4e94e045d7d8a |
| demon_uncommon | 77594136653214 | 357605ea4e17168c5546a295f9a13fc40938bd495ddc361a76b82e8680800059 |
| demon_rare | 92641184215855 | 9f96dbf3eeebc527f4453328cc3c3b8d735f86492a77cfd65aa46aafa8bc3648 |
| demon_legendary | 75584797726843 | 494908cd8747d89960da803d162b89f178fc5c3594f945262cc0f00431eed366 |
| treant_common | 70660110269512 | 80472221cad6fd9a84a98dcf98fc28f49f4b907b648a03ef59bd25c719bc52ca |
| treant_uncommon | 77996458096496 | 1f273027c010d6e6f9b1e975e9ffd52fe828cead072c729ef0c77618f47364c6 |
| treant_rare | 108802631489857 | a6bfae44dbfdbc3b7a6fc1ba31d4d420531123ba7fd167b74d5a5c1eb1238eb4 |
| treant_legendary | 72882144495741 | 8c9b88478d2977d4dbc95caf114f8a95ba48273871e8f13983606e615422b6c7 |
| giant_spider_common | 112550743942074 | 867e6c23b87f2c4e66f2a2b9b715c9d000fa52faea5fb4e1ca743477975471c0 |
| giant_spider_uncommon | 70887303293481 | 653a6f851b56b6a468d6c3fa9bd144fbd5a7bd259183bd9c37d5b951df7a09b0 |
| giant_spider_rare | 91847307076316 | 7603d0d2bd11ba171fe6a21b78ea501f37ca27c330a3c6936bcabbabc9b1ea32 |
| giant_spider_legendary | 87208225993169 | 1ece61d6f579224944288271be996976466d0230f786f31cdc6172f59fba75f4 |
| basilisk_common | 134373281930380 | 903eb940c5f576125ecb219bb85aff31631e256e11270343c6e0c30b2729bc47 |
| basilisk_uncommon | 112293470758257 | 9b82c2de9b518b182498f63cb298f8eca250654a38f78b61b7ec55123c55d230 |
| basilisk_rare | 112787949039449 | a6ee1ff65fd63b561b065e324433bac9e056753fbfdff353d0e45c801d9c5872 |
| basilisk_legendary | 91249350689394 | b155c210253bced7fe942e2997f97367e6ddef721047e900ff1ff8ebad629c58 |
| dragon_common | 117169183426499 | 2c1c00a27586fabab2f17d0484d59fc31e34a8c69b662084cab0f39386ceff67 |
| dragon_uncommon | 77569432044009 | 8d0a5b7e4a506c37ed3bc770e6653447101b2a2e996a680162d5967d3eacc19d |
| dragon_rare | 115166751526623 | 349a4210ac3157798f14272508cba312dbafd4555e4e3d09ce77bdf6fa3c6e0f |
| dragon_legendary | 106428391939275 | 7ee329e2606730a658c9857efc910032d24e3dbbfe826df1e9ad5db5bf2f0034 |
