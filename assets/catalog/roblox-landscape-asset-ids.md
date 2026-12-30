# Roblox asset catalog (landscape kits, weapon test uploads)

Models uploaded on 2026-12-21 to the owner's own account (userId 12232298137) through the
Open Cloud Assets API, using the Studio connection for the "Eldoria" experience
(universe 10791440766). Each upload needed the owner's explicit approval. Uploads are permanent
on the account. The Assets API only archives assets; it has no real delete (not verified here).
A file can be replaced by a new revision under the same ID (not tried here).

All entries have the moderation state `Approved`. That is not a quality statement.
The landscape models are **Blockout** quality with a trim-sheet texture of about 15 px per
stud, not production art. Nothing has been inserted into a place yet. Only the main
(LOD0) model was uploaded. LOD and collision files were not uploaded.

The "Source" column is the commit the exported GLB came from. Those commits are on local
branches that have not been merged into `main` (except the two test assets).

## Greenvale

| Model | Asset ID | Source |
|---|---|---|
| sunken-abbey | `71838423532512` | `claude/greenvale-trim-sheet-1fc567` at 77dded4 |
| crownkeep wall-straight | `86958951206109` | `claude/greenvale-crownkeep-a1c0f1` at 1f230da |
| crownkeep wall-breach | `119066397008418` | same |
| crownkeep corner-tower | `125852092821928` | same |
| crownkeep corner-tower-b | `122846032099132` | same |
| crownkeep keep | `84371481007917` | same |
| crownkeep gatehouse | `101375640285928` | same |
| crownkeep rampart-stair | `116409685471661` | same |
| crownkeep distant | `82262504518154` | same |

The Crownkeep commit was not re-checked by the advisor after its last two rebuilds. The
wall-breach has two side tips without collision.

## Ashlands

All from `claude/ashlands-kit-3fd736` at 9eac9eb.

| Model | Asset ID |
|---|---|
| ash-boulder | `126641173786148` |
| banner-post | `80716287951348` |
| basalt-columns | `74615613472070` |
| bone-spike-fence | `80862018296224` |
| dead-tree-a | `134863513797453` |
| dead-tree-b | `98206554930051` |
| hide-tent | `123181208002510` |
| lava-crust-rock | `99665057583736` |
| obsidian-shards | `79891925068933` |
| obsidian-spire | `96101913192648` |
| war-drum | `117056530582947` |
| war-gate | `134570997991751` |

The glow (emissive) layer is not built.

## Weapon test uploads

FBX files from the weapon export work, uploaded as models. Source commit not recorded for the two FBX models.

| Model | Asset ID |
|---|---|
| longsword v3 (untextured) | `124338075600887` |
| longsword v3 textured | `114076018418256` |

Further longsword uploads by the weapons session on the same day, with the owner's approval.
I checked the IDs via Open Cloud: all exist and are `Approved`. The weapons session reports the rest.

| Item | Asset ID | Note |
|---|---|---|
| longsword v3 vertex-coloured (Model) | `70744798453707` | Duplicate of `124338075600887` (same source FBX). Mesh id `rbxassetid://140629651417842`. |
| longsword v1 (Model) | `127547414040683` | Superseded, wrong orientation. |
| longsword v3 colour map (Image) | `125457486561526` | Procedural. Source commit cb24504 on `feat/weapon-export`. |
| longsword v3 normal map (Image) | `73738136587520` | same |
| longsword v3 roughness map (Image) | `122277018913106` | same |
| longsword v3 metalness map (Image) | `81224006258778` | same |

Reported by the weapons session (not checked by me): the v3 import is 28 times too big
(ScaleTo 1/28), the rendered tip lands on part-local -Z, and a SurfaceAppearance with these four
maps renders on the textured model `114076018418256`. Provenance: procedural, own design.

## Studio import test (2026-12-21)

Earlier test uploads, see `docs/GREENVALE-STUDIO-IMPORT-TEST.md`.

| Model | Asset ID |
|---|---|
| fence (flat colours) | `87116552935586` |
| Willowmill (textured) | `91419017468959` |

## Greenvale exterior trim sheet v2 textures (2026-12-21)

Images (`assetType` Image) uploaded with the owner's approval, source commit 93a37d1 on
`claude/greenvale-trim-sheet-1fc567` (files `assets/textures/greenvale/greenvale-trim-*.png`,
1024², procedural, own design). All three are `Approved` (checked via Open Cloud).

| Map | Asset ID |
|---|---|
| albedo (ColorMap) | `117501300553317` |
| normal (NormalMap) | `99032649933366` |
| roughness (RoughnessMap) | `83150570273483` |

Set on 29 SurfaceAppearances under `Workspace/_Landscape` in "Eldoria" (draft version 60,
MetalnessMap left empty). Screenshot of the abbey area shows stone, moss and red roofs.

The earlier Greenvale colour image `73125687217204` (v1, import test) did not load in
"Eldoria" although Open Cloud reported it `Approved`, so the models rendered grey. It is no
longer used; archive it in the Creator Dashboard if wanted. The v1 normal, roughness and
metalness images (`93359911737067`, `107685874264101`, `109487647026631`, `85129093695531`)
are also unused by the Greenvale parts now.

Not yet checked: whether every Greenvale part renders textured (only the abbey area was viewed).

## Walkable house prototype and new trim sheets (2026-12-21)

Uploaded with the owner's approval, all `Approved` (checked via Open Cloud). Sources:
house commit d7c76ae on `claude/angry-einstein-b8455f` (`tools/gen/greenvale_house.py`);
sheets commit aded925 (stone) and 93a37d1 (interior) on `claude/greenvale-trim-sheet-1fc567`.
Procedural, own design. Neither branch is merged yet at the time of writing.

| Asset | Type | Asset ID |
|---|---|---|
| env-greenvale-house-walkable (visual, 6 modules) | Model | `91473144723213` |
| env-greenvale-house-walkable-collision (77 parts) | Model | `73418810091816` |
| greenvale-interior-trim albedo | Image | `118960047193007` |
| greenvale-interior-trim normal | Image | `138323164432239` |
| greenvale-interior-trim roughness | Image | `126515453648647` |
| greenvale-stone-trim albedo | Image | `115240755785887` |
| greenvale-stone-trim normal | Image | `128938847288577` |
| greenvale-stone-trim roughness | Image | `109641077143506` |

Studio notes (draft "Eldoria", version 67, `Workspace/_Landscape/Dressing/HouseTest`):
- The house is 50 x 38 x 27 studs. The model upload re-uses the old exterior image
  `73125687217204` for exterior and roof (identical content gets the same ID), which does not
  load in "Eldoria" (grey). Set the exterior and roof SurfaceAppearances to the v2 images
  `117501300553317` / `99032649933366` / `83150570273483` after every import of this model.
- Interior SurfaceAppearances use the interior sheet images above. The model's own imported
  interior images (`77300789069254` and friends) were replaced.
- Visual parts are anchored with CanCollide off; the collision model is anchored, invisible and
  collidable. Not walk-tested with an R15 character (a playtest would start game scripts).
- The stone sheet is uploaded but not used by any uploaded model yet. Willowmill, Kingsbridge
  and the abbey need re-uploads to use it.

## Third-party test packs (Creator Store, 2026-12-21)

Free packs inserted only into the test folder `Workspace/_Test_PBRPacks` (no scripts inside,
MaterialVariants only). Licence terms not reviewed; not used in the game. Not an approved
dependency.

| Pack | Asset ID | Note |
|---|---|---|
| [ST] PBR Material/Texture MEGA Pack | `11143672263` | 168 variants. Grass, Ground, Mud and Gravel looked usable. |
| Realistic Materials (MaterialVariant) | `11000216412` | 12 variants. `bark` shows an unrelated cartoon image: do not use. |

A global `MaterialService:SetBaseMaterialOverride` for Grass darkens all tree crowns that use
the Grass material. Use terrain material slots (`Terrain:SetMaterialSlot`) instead. A 160 x 52
test strip (x -64..96, z 224..276) is painted with slots 23-26; the original slot indices are
stored in `Workspace/_Test_PBRPacks/TerrainBackup`.

## Enemy weapon meshes

Uploaded on 2026-12-23 with the owner's approval to the owner's own account (userId 12232298137).
Each is the vertex-colour FBX `<source folder>.fbx`. The mesh ids are set in `src/shared/Eldoria/WeaponDefs.luau`.
Raw MeshPart sizes were read in Studio; colour, grip, scale in hand and edge direction are UNVERIFIED in Studio.

Rows marked "superseded 2026-12-28" are no longer referenced by the code: the item uses the redrawn mesh listed in
`assets/catalog/roblox-weapon-toy-ids.md`.

| Item | Model asset ID | MeshPart mesh ID | Source | Moderation | Date |
|---|---|---|---|---|---|
| DaggerGoblin | `125642417276998` | `96535246178157` | `eldoria-weapon-dagger-goblin-v1` | Approved | 2026-12-23 |
| HammerGoblinClubhammer | `113009747709249` | `84173325393176` | `eldoria-weapon-hammer-goblin-clubhammer-v1` | Approved | 2026-12-23 |
| DaggerBandit | `128588013119381` | `113444349209013` | `eldoria-weapon-dagger-bandit-v1` | Approved | 2026-12-23 (superseded 2026-12-28) |
| SpearBandit | `122962721141812` | `130059234091322` | `eldoria-weapon-spear-bandit-v1` | Approved | 2026-12-23 (superseded 2026-12-28) |
| SwordUndeadGrave | `129300572612611` | `128180145116130` | `eldoria-weapon-undead-grave-sword-v3` | Approved | 2026-12-23 (superseded 2026-12-28) |
| HammerBanditMace | `119668406863516` | `76557391247461` | `eldoria-weapon-hammer-bandit-mace-v1` | Approved | 2026-12-23 (superseded 2026-12-28) |
| SpearGoblin | `114692217313751` | `109352758757285` | `eldoria-weapon-spear-goblin-v1` | Approved | 2026-12-23 (superseded 2026-12-28) |
| HammerUndeadGravemaul | `77816149344940` | `117655431926824` | `eldoria-weapon-hammer-undead-gravemaul-v1` | Approved | 2026-12-23 |

## Weapon model uploads (2026-12-25)

Vertex-colour FBX uploads, all moderation Approved. Item meshes are set in `src/shared/Eldoria/WeaponDefs.luau`.
Raw MeshPart sizes are pinned in `tests/shared/WeaponDefsCases.luau`; colour, grip, scale in hand and edge direction
are UNVERIFIED in Studio.

Rows marked "superseded 2026-12-28" are no longer referenced by the code: the item uses the redrawn mesh listed in
`assets/catalog/roblox-weapon-toy-ids.md`.

| Item | Model asset ID | MeshPart mesh ID | Source | Moderation | Date |
|---|---|---|---|---|---|
| Shortbow | `78728751057302` | `81862012182523` | `eldoria-weapon-bow-bandit-shortbow-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| BowElfYew | `132430305361208` | `79387176799266` | `eldoria-weapon-bow-elf-yewrecurve-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| HuntingCrossbow | `85439719682911` | `91762939093934` | `eldoria-weapon-crossbow-human-hunting-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| FireArrow | `97148988188529` | `97355501430310` | `eldoria-weapon-arrow-fire-v1` | Approved | 2026-12-25 |
| Arrow | `121833990677322` | `114388364841356` | `eldoria-weapon-arrow-plain-v1` | Approved | 2026-12-25 |
| WarArrow | `110225511997039` | `94655217487646` | `eldoria-weapon-arrow-war-v1` | Approved | 2026-12-25 |
| CrossbowBolt | `70807684824046` | `109647526589690` | `eldoria-weapon-bolt-crossbow-v1` | Approved | 2026-12-25 |
| - | `78327113737270` | `111066616764777` | `eldoria-accessory-quiver-human-empty-v1` | Approved | 2026-12-25 |
| - | `110748064612037` | `94355843891145` | `eldoria-accessory-quiver-human-few-v1` | Approved | 2026-12-25 |
| - | `90422254655156` | `139192126407252` | `eldoria-accessory-quiver-human-full-v1` | Approved | 2026-12-25 |
| AxeOrcCleaver | `107332693524813` | `125281566682909` | `eldoria-weapon-cleaver-v3` | Approved | 2026-12-25 |
| AxeDwarfBearded | `114147920461634` | `72749763678584` | `eldoria-weapon-dwarf-bearded-axe-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| AxeHumanHatchet | `95385594255434` | `97240490765732` | `eldoria-weapon-hatchet-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| AxeOrcWar | `108878918278316` | `121498115759447` | `eldoria-weapon-orc-war-axe-v3` | Approved | 2026-12-25 |
| SwordHumanArming | `80536858123251` | `107001409419394` | `eldoria-weapon-arming-sword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordHumanBastard | `77665839445222` | `111340888728017` | `eldoria-weapon-bastard-sword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordDwarfBroad | `128310541932506` | `73404849386313` | `eldoria-weapon-dwarf-broadsword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordDwarfShort | `118144803316148` | `82570600738878` | `eldoria-weapon-dwarf-shortsword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordElfShort | `100797936030895` | `108426108888962` | `eldoria-weapon-elven-shortsword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordGoblinRusty | `133863352118414` | `120059692235832` | `eldoria-weapon-goblin-rusty-shortsword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordGoblinScrap | `115863808941351` | `73966172129741` | `eldoria-weapon-goblin-scrap-sword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SwordElfLeafBlade | `80647344902830` | `102548132259423` | `eldoria-weapon-leaf-blade-sword-v3` | Approved | 2026-12-25 |
| SwordOrcSlab | `127294468009341` | `93098504223213` | `eldoria-weapon-orc-slab-sword-v3` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SpearDwarf | `123456628039742` | `94575508320927` | `eldoria-weapon-spear-dwarf-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SpearElf | `93233011257284` | `74567974019764` | `eldoria-weapon-spear-elf-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SpearHalberd | `138249608023886` | `135799784894921` | `eldoria-weapon-spear-halberd-v1` | Approved | 2026-12-25 |
| SpearHuman | `123000804627195` | `84420358714065` | `eldoria-weapon-spear-human-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SpearOrc | `122481039746837` | `103411409927536` | `eldoria-weapon-spear-orc-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| SpearWraith | `110779450214295` | `131782269465217` | `eldoria-weapon-spear-wraith-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| DaggerBanditBoot | `103441498479782` | `138454455223057` | `eldoria-weapon-dagger-bandit-boot-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| DaggerBanditShort | `130849030552994` | `70617290009443` | `eldoria-weapon-dagger-bandit-short-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| DaggerBanditStiletto | `81777843669566` | `78858571105033` | `eldoria-weapon-dagger-bandit-stiletto-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| DaggerDwarfChisel | `120182859561274` | `140685607858176` | `eldoria-weapon-dagger-dwarf-chisel-v1` | Approved | 2026-12-25 |
| DaggerDwarfMining | `93224388616401` | `102948741323038` | `eldoria-weapon-dagger-dwarf-mining-v1` | Approved | 2026-12-25 |
| DaggerDwarf | `75192179444665` | `80198156726567` | `eldoria-weapon-dagger-dwarf-v1` | Approved | 2026-12-25 |
| DaggerElfStiletto | `82835532841152` | `120562878987267` | `eldoria-weapon-dagger-elf-stiletto-v1` | Approved | 2026-12-25 |
| DaggerElfThorn | `81772038908886` | `109138116127092` | `eldoria-weapon-dagger-elf-thorn-v1` | Approved | 2026-12-25 |
| DaggerElf | `115028623450156` | `132325437854479` | `eldoria-weapon-dagger-elf-v1` | Approved | 2026-12-25 |
| DaggerGoblinHook | `119940210730314` | `79085659622661` | `eldoria-weapon-dagger-goblin-hook-v1` | Approved | 2026-12-25 |
| DaggerGoblinShiv | `133429754009531` | `106016591228223` | `eldoria-weapon-dagger-goblin-shiv-v1` | Approved | 2026-12-25 |
| DaggerHumanShort | `84798288130133` | `88528816806222` | `eldoria-weapon-dagger-human-short-v1` | Approved | 2026-12-25 |
| DaggerHumanThrowing | `132325021478933` | `131400755611123` | `eldoria-weapon-dagger-human-throwing-v1` | Approved | 2026-12-25 |
| DaggerHuman | `84931014572948` | `84728987873542` | `eldoria-weapon-dagger-human-v1` | Approved | 2026-12-25 |
| DaggerOrcBone | `113914093213862` | `113205441115199` | `eldoria-weapon-dagger-orc-bone-v1` | Approved | 2026-12-25 |
| DaggerOrc | `84916826988680` | `82639017366129` | `eldoria-weapon-dagger-orc-v1` | Approved | 2026-12-25 |
| DaggerTusk | `113185523813886` | `75805623230292` | `eldoria-weapon-dagger-tusk-v1` | Approved | 2026-12-25 |
| DaggerUndead | `126083650887441` | `90155897362308` | `eldoria-weapon-dagger-undead-v1` | Approved | 2026-12-25 |
| DaggerHumanHunting | `111425759665193` | `89061487158987` | `eldoria-weapon-hunting-dagger-v3` | Approved | 2026-12-25 |
| DaggerHumanRondel | `74534661851183` | `140047086278974` | `eldoria-weapon-rondel-dagger-v3` | Approved | 2026-12-25 |
| HammerDwarfGreathammer | `135619890954296` | `134182322329606` | `eldoria-weapon-hammer-dwarf-greathammer-v1` | Approved | 2026-12-25 |
| HammerElfOakmace | `76649745560831` | `139268803817264` | `eldoria-weapon-hammer-elf-oakmace-v1` | Approved | 2026-12-25 |
| HammerHumanFlangedmace | `71807722152438` | `110247298172859` | `eldoria-weapon-hammer-human-flangedmace-v1` | Approved | 2026-12-25 |
| HammerHumanWarhammer | `107952394358575` | `120626317635649` | `eldoria-weapon-hammer-human-warhammer-v1` | Approved | 2026-12-25 |
| HammerOrcMaul | `138336314146771` | `110026710425634` | `eldoria-weapon-hammer-orc-maul-v1` | Approved | 2026-12-25 |
| StaffElfMoonwood | `101202720204262` | `130355314152836` | `eldoria-weapon-staff-elf-moonwood-v1` | Approved | 2026-12-25 |
| StaffHumanArchmage | `113892982777874` | `121975932516852` | `eldoria-weapon-staff-human-archmage-v1` | Approved | 2026-12-25 |
| ShieldHumanHeater | `109048531393483` | `85699438476338` | `eldoria-weapon-shield-human-heater-v1` | Approved | 2026-12-25 |
| ShieldElfLeaf | `126577497533563` | `87291644006150` | `eldoria-weapon-shield-elf-leaf-v1` | Approved | 2026-12-25 |
| ShieldDwarfIronbound | `80964342659642` | `94363567886959` | `eldoria-weapon-shield-dwarf-ironbound-v1` | Approved | 2026-12-25 |
| ShieldOrcScrapwood | `92532635493721` | `126032445661332` | `eldoria-weapon-shield-orc-scrapwood-v1` | Approved | 2026-12-25 |
| BowOrcHorn | `131663803093201` | `72098035248399` | `eldoria-weapon-bow-orc-hornbow-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |
| CrossbowDwarfHeavy | `124062969224953` | `86473700567982` | `eldoria-weapon-crossbow-dwarf-heavy-v1` | Approved | 2026-12-25 (superseded 2026-12-28) |

The orc hornbow and the dwarf heavy crossbow are uploaded, but their model files are not yet in this branch: source, spec and
sidecar are on branch `claude/weapon-orcbow-dwarfcrossbow` (commits `8f0735f1` and `d83a9e51`; the latter also holds the export
of the three bows without string).

Ranged weapons, ammunition, staffs and shields are wired in `src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau` (ids and
sizes, not in `WeaponDefs`); where a shield sits is in `src/shared/Eldoria/EquipmentVisualDefs.luau`.

## Greenvale follow-up uploads (2026-12-23)

Uploaded with the owner's approval to the owner's own account (userId 12232298137) from `main` at 548e6f4
(LOD0 GLB only). Read in Studio with `InsertService:LoadAsset` without parenting: every MeshPart is textured,
sizes match the specs at 1 unit = 1 stud, parts arrive unanchored with `CollisionFidelity` Default.
Nothing was placed; crypt walkability and roof seating are not tested. The earlier stump and log ids are superseded.

| Model | Asset ID | Size in studs (X, Y, Z) | Moderation |
|---|---|---|---|
| env-greenvale-bush | `138988490275736` | 11.53 x 3.86 x 7.88 | Approved |
| env-greenvale-stump | `118322839805865` | 6.30 x 3.04 x 6.06 | Approved |
| env-greenvale-log | `121662082124646` | 14.61 x 3.86 x 5.17 | Approved |
| env-greenvale-abbey-roof | `98049614549125` | 16.00 x 22.67 x 35.21 | Approved |
| env-greenvale-abbey-crypt | `81342699236661` | 16.02 x 10.56 x 16.25 | Approved |

## After import

Check scale (1 unit = 1 stud, confirmed once), colour (flat palette colours arrive grey),
anchoring, yaw and collision for each model before use.

## Hub hideout (campfire, tent, house)

Uploaded on 2026-12-25 to the owner's account (userId 12232298137) after the owner's approval; moderation `Approved`.
One Model per stage, main model only (no collision file; the runtime builds the collision boxes from
`assets/specs/hideout-*.json`, see `docs/HIDEOUT-MODELS.md`). Meshes are named `Hideout <stage> | MOD <module>`.
Source: `tools/gen/hideout.py` at the commit of this entry. Studio play 2026-12-25 (local file): all three stages swapped in, house door walked through, camera stayed inside. Open: tent entrance walk, two players, live-server LoadAsset.

| Model | Asset ID | sha256 of the uploaded GLB (`assets/export/`) |
|---|---|---|
| hideout-campfire | `135629253292812` | `3c3f4ce59cbe04335073e376a533e46cb2f451d8762f8917ec3b4d4f564a14a0` |
| hideout-tent | `88964058392033` | `7f0282899704c60610dd26911b4b4cf73db410363d28a449367353c67628a51f` |
| hideout-house | `102928420577088` | `40b117c488df34d0a1ca8e8e5db3e073ba317415dffdd7ca1f0cd2a5e9be1509` |
