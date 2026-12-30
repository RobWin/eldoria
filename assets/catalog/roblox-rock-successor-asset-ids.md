# RobelioR rock successor Roblox asset ids

Uploaded 2026-12-29 from `assets/export/robelior-rock-successors/` (visual and collision GLBs), assetType Model, creator user id 12232298137. Updated in place on 2026-12-30 with the look fixes of that day: all 44 visual assets and the 7 collision assets that changed (Open Cloud `PATCH /assets/v1/assets/{assetId}`, same asset ids, revision 1 -> 2, no new assets); the other 30 collision assets are unchanged (revision 1). Status: hochgeladen, nicht platziert. Not placed in any place, not walk-tested. The collision asset is a separate Model per module (several mesh nodes); ENV-793, 796, 797, 798, 808, 809 and 810 have no collision. In ENV-804 the nodes `lava-hazard-1` and `lava-hazard-2` are damage volumes and need CanCollide off. Moderation states as returned by Open Cloud after the update.

Load check of the current versions (2026-12-30): a newly started Studio with a new unpublished Baseplate (nothing saved), `InsertService:LoadAsset` of all 44 visual and all 37 collision assets, compared with the same measurement taken before the update and with the spec. All load. Every visual and every updated collision asset has other MeshIds and another `GetLatestAssetVersionAsync` value than before; the 30 untouched collision assets have the same ones. Visual bounding sizes are within 0.005 studs of the spec, collision parts (centre and size per proxy, Blender (x, y, z) arrives as Roblox (-x, z, y)) within 0.009 studs. Screenshots of the placed visual meshes were reviewed by the uploading agent. Not walk-tested, not placed in a game place.

Collision changed by the update of 2026-12-30:

| Model | Change |
|---|---|
| ENV-770 | same five hulls, moved by up to 0.3 studs (the loose drum now leans on the columns, so the middle moved) |
| ENV-788 | same hull of the rock ring, up to 0.3 studs different |
| ENV-789 | one edge rock, 0.01 studs |
| ENV-801 | same hull names; the seven seat hulls follow the side rocks of the shaft, the cracked columns have wider gaps |
| ENV-802 | same hull names, up to 0.6 studs different (rocks cut level at the foot) |
| ENV-811, ENV-812 | new: hulls per bed of rock (foot, belly, crest), spurs behind and props in front |

The collision geometry of all other modules is unchanged.

| Model | Name | Visual asset ID | Moderation | Collision asset ID | Collision moderation | Load check |
|---|---|---|---|---|---|---|
| ENV-770 | Robelior basalt column bundle | 98198404978229 | Approved | 83505565784661 | Approved | yes (2026-12-30, current version) |
| ENV-771 | Robelior standing stone grey | 95153374056913 | Approved | 89621667249719 | Approved | yes (2026-12-30, current version) |
| ENV-772 | Robelior standing stone basalt | 106254009482030 | Approved | 94529845220072 | Approved | yes (2026-12-30, current version) |
| ENV-773 | Robelior low cliff wall | 108403095488021 | Approved | 126916749540178 | Approved | yes (2026-12-30, current version) |
| ENV-774 | Robelior low cliff end left | 104885028824149 | Approved | 104100686000709 | Approved | yes (2026-12-30, current version) |
| ENV-775 | Robelior low cliff end right | 96456265088557 | Approved | 93279807603167 | Approved | yes (2026-12-30, current version) |
| ENV-776 | Robelior low cliff corner inner | 139934690602028 | Approved | 135849465144373 | Approved | yes (2026-12-30, current version) |
| ENV-777 | Robelior low cliff corner outer | 126609824907807 | Approved | 122821014415464 | Approved | yes (2026-12-30, current version) |
| ENV-778 | Robelior low cliff wall B | 117756317148146 | Approved | 103941770979645 | Approved | yes (2026-12-30, current version) |
| ENV-779 | Robelior low cliff wall short | 128316140472528 | Approved | 115759652120749 | Approved | yes (2026-12-30, current version) |
| ENV-780 | Robelior low cliff wall snow | 100646052333987 | Approved | 135085896338361 | Approved | yes (2026-12-30, current version) |
| ENV-781 | Robelior low cliff end left snow | 127270208444892 | Approved | 125698317731537 | Approved | yes (2026-12-30, current version) |
| ENV-782 | Robelior low cliff end right snow | 136063349257190 | Approved | 112708641384194 | Approved | yes (2026-12-30, current version) |
| ENV-783 | Robelior low cliff corner inner snow | 97293400930914 | Approved | 82724825783355 | Approved | yes (2026-12-30, current version) |
| ENV-784 | Robelior low cliff corner outer snow | 119249568645987 | Approved | 98270367027473 | Approved | yes (2026-12-30, current version) |
| ENV-785 | Robelior low cliff wall B snow | 101034878380162 | Approved | 126623949701080 | Approved | yes (2026-12-30, current version) |
| ENV-786 | Robelior low cliff wall short snow | 95190602157061 | Approved | 138255313325016 | Approved | yes (2026-12-30, current version) |
| ENV-787 | Robelior small basalt rocks | 72486613239650 | Approved | 111323866130543 | Approved | yes (2026-12-30, current version) |
| ENV-788 | Robelior sulfur vent | 86428034851881 | Approved | 81292832591595 | Approved | yes (2026-12-30, current version) |
| ENV-789 | Robelior lava crust hump | 114380313644760 | Approved | 116394032065362 | Approved | yes (2026-12-30, current version) |
| ENV-790 | Robelior small snow rock | 126570575302122 | Approved | 116674063949863 | Approved | yes (2026-12-30, current version) |
| ENV-791 | Robelior boulder | 105676022400183 | Approved | 77243312194675 | Approved | yes (2026-12-30, current version) |
| ENV-792 | Robelior rock chunk | 138953770791608 | Approved | 118339052161289 | Approved | yes (2026-12-30, current version) |
| ENV-793 | Robelior small rock group | 134448022185951 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-794 | Robelior rock outcrop | 84026043620461 | Approved | 139014320232242 | Approved | yes (2026-12-30, current version) |
| ENV-795 | Robelior stepping stones | 97330553804094 | Approved | 138800761811191 | Approved | yes (2026-12-30, current version) |
| ENV-796 | Robelior pebbles | 134520946271502 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-797 | Robelior ember crust small | 70404214605119 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-798 | Robelior ember crust large | 128682572923626 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-799 | Robelior basalt peaks | 102961350880486 | Approved | 123063091341096 | Approved | yes (2026-12-30, current version) |
| ENV-800 | Robelior obsidian peaks | 110491010203274 | Approved | 99720248174487 | Approved | yes (2026-12-30, current version) |
| ENV-801 | Robelior rock needle base | 109491047710172 | Approved | 86696828737000 | Approved | yes (2026-12-30, current version) |
| ENV-802 | Robelior rock needle shaft | 100849795584452 | Approved | 84536555002482 | Approved | yes (2026-12-30, current version) |
| ENV-803 | Robelior rock needle top | 137124531737397 | Approved | 119361181200442 | Approved | yes (2026-12-30, current version) |
| ENV-804 | Robelior lava tee | 81388252592065 | Approved | 112147741735344 | Approved | yes (2026-12-30, current version) |
| ENV-805 | Robelior small crystals red a | 85859604959705 | Approved | 140148640913120 | Approved | yes (2026-12-30, current version) |
| ENV-806 | Robelior small crystals red b | 132447526863990 | Approved | 101222346825844 | Approved | yes (2026-12-30, current version) |
| ENV-807 | Robelior small crystals red c | 99755657051688 | Approved | 120164171729721 | Approved | yes (2026-12-30, current version) |
| ENV-808 | Robelior small crystals ice a | 72354705702954 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-809 | Robelior small crystals ice b | 129166295447556 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-810 | Robelior small crystals ember | 73676099521416 | Approved | none | - | yes (2026-12-30, current version) |
| ENV-811 | Robelior rock brow a | 86678689721166 | Approved | 121586004490841 | Approved | yes (2026-12-30, current version) |
| ENV-812 | Robelior rock brow b | 109212707747795 | Approved | 121749071083536 | Approved | yes (2026-12-30, current version) |
| ENV-813 | Robelior postern cliff | 94317053748516 | Approved | 95243014156091 | Approved | yes (2026-12-30, current version) |

## Local source newer than the upload

Changed in the source on 2026-12-30 after the update above and not uploaded: 18 visual and 2 collision assets on Roblox are older than the local source. "older" = the GLB from the generator no longer has the SHA256 recorded below; "same" = it still has it. Every module that is not listed matches in both files. The load check and the revisions in this file belong to the uploaded versions.

| Model | Visual asset | Collision asset | Change in the source |
|---|---|---|---|
| ENV-770 | older | same | basalt tone, mesh unchanged |
| ENV-772 | older | same | basalt tone, mesh unchanged |
| ENV-787 | older | same | basalt tone, mesh unchanged |
| ENV-788 | older | same | basalt tone, sulfur colours, mesh unchanged |
| ENV-789 | older | same | basalt tone, crack colours, mesh unchanged |
| ENV-797 | older | none | basalt tone, crack colours, mesh unchanged |
| ENV-798 | older | none | basalt tone, crack colours, mesh unchanged |
| ENV-799 | older | same | basalt tone, mesh unchanged |
| ENV-800 | older | same | basalt tone of the low rocks around it; obsidian as uploaded, mesh unchanged |
| ENV-801 | older | same | basalt tone, crack colours, mesh unchanged |
| ENV-802 | older | same | basalt tone, crack colours, mesh unchanged |
| ENV-803 | older | same | basalt tone, mesh unchanged |
| ENV-805 | older | same | basalt tone of the foot, mesh unchanged |
| ENV-806 | older | same | basalt tone of the foot, mesh unchanged |
| ENV-807 | older | same | basalt tone of the foot, mesh unchanged |
| ENV-810 | older | none | basalt tone of the foot, mesh unchanged |
| ENV-811 | older | older | mesh: closed ends, calmer crest; hulls `foot-1`, `foot-2`, `belly-1`, `belly-3` (nose points) and `crest-1` to `crest-3` |
| ENV-812 | older | older | mesh: closed ends, calmer crest; hulls `foot-1`, `foot-2`, `belly-1`, `belly-3` (nose points) and `crest-1` to `crest-3` |

Until the next upload the cracks of ENV-789, 797, 798, 801 and 802 look yellow on material Neon with a white part colour. Stopgap for the uploaded versions only: `MeshPart.Color` `#FF7878` on their `_Neon` part, everything else stays white (measured in Studio with default lighting). Not for ENV-804, whose lava has to match the kit channels. The new files need white again.

## Uploaded files

SHA256 of the GLB behind the current revision of each asset (the 30 untouched collision files have the hash of their upload on 2026-12-29). The generator gave byte-identical files when run again on 2026-12-30; since the later source change that holds for all files but the 20 marked "older" above, whose hashes stay here as the record of the upload.

| File | SHA256 |
|---|---|
| ENV-770-successor_basalt_columns.glb | 11ed2d14f9a469730eb3513aec9fe4234858e331170452878810d3b603f2c987 |
| ENV-770-successor_basalt_columns-collision.glb | 347b3c1879c90e7598edd52eaf3bd7ee0b8b0820cbc92f3e304a3d6aac55a2ce |
| ENV-771-successor_standing_stone_grey.glb | 8c9d7978e5a1e352141eb89679c4673bbb180d68dbfcb46dd7708be45dceb940 |
| ENV-771-successor_standing_stone_grey-collision.glb | 7a60ce33388c3ab94387196f42d5b560581780709d59a1edbb5aac514a232b00 |
| ENV-772-successor_standing_stone_basalt.glb | 53043c171cd5e735813aca8a17b39ef79ee3748bd9511ab67d87b16440882b78 |
| ENV-772-successor_standing_stone_basalt-collision.glb | 2930dc91982dff502cc95f7a71efea6c29d55dc38661795d67199251e0d66329 |
| ENV-773-successor_cliff16_wall.glb | 11e2b8f0c7c7efb0baca15682a342ecd0a20d97cd9382687c0e7549d9c6c8533 |
| ENV-773-successor_cliff16_wall-collision.glb | c46aa62382101dede94d9faeb8bf627ac021d4f878856d05d8bee8e86d1dae8f |
| ENV-774-successor_cliff16_end_l.glb | d780ab3d9a2d5c0ce4f9690fc97382f97034e736c106448de10229c75f8f704a |
| ENV-774-successor_cliff16_end_l-collision.glb | 457521f95dde26be9f866164572faaf13e8e4fcb588a2622adced38f035b0988 |
| ENV-775-successor_cliff16_end_r.glb | c90cd3f7950fd64c5d1c6cd2bb8c0dbc2d5cfa54679636fe6d41fe77e8146d4a |
| ENV-775-successor_cliff16_end_r-collision.glb | 47121edbf98506830d46ab15861d1c29d1bb4c44810b0fdb25fd64694c07afd3 |
| ENV-776-successor_cliff16_corner_in.glb | e0d71b3ea1151b24581a5fac57111b543bd8f1fd492b4e11f52b2afb62e46440 |
| ENV-776-successor_cliff16_corner_in-collision.glb | 6d8ca3eaa3eeee1a2af42ddfef4aff04c9ae90696499e91004d5d8cb506248cc |
| ENV-777-successor_cliff16_corner_out.glb | 8bd1f30415504414916b4d7faadc327267c4167e3204a57d1b5a372c3b9ab35a |
| ENV-777-successor_cliff16_corner_out-collision.glb | f72e41fb76c95cb6b1adb7bfb38a674f82e594f28a4def6a089bee2cbf0aed25 |
| ENV-778-successor_cliff16_wall_b.glb | 24a2dba07917c0c977fcf8e36f476970d00403abddc8cbfd7ba3e3a5ac3e3e13 |
| ENV-778-successor_cliff16_wall_b-collision.glb | 94290565f674ce55c7986cab137666c9ace90163cb85b4ea5c4fa21f5297ed98 |
| ENV-779-successor_cliff16_wall_short.glb | 1d575340e1d1ef7e75974d2006d25583b4d26f7b179b283c9d7e8e84d7fd1da4 |
| ENV-779-successor_cliff16_wall_short-collision.glb | 68c0b7cfe561e2f5213f62fcf99e5fb3b6cb122e40a259b5e6de311a2dd51c87 |
| ENV-780-successor_cliff16_wall_snow.glb | 627371cd2a129b52c986aa4f915c3ad4800b1c4238e5e6fad8e18d917963c587 |
| ENV-780-successor_cliff16_wall_snow-collision.glb | 85facaac3bf59bc1c49fde53a3d748d3c4a8e6aecff04eeb41a57c9b35e4f702 |
| ENV-781-successor_cliff16_end_l_snow.glb | 242f6b8fe8b27e783f4225be6fd8757249267c51206f4e76232ba63a85d12ecd |
| ENV-781-successor_cliff16_end_l_snow-collision.glb | f347e4a87291e8b96cf8072bd824553789e7a16e62c67d5d5f71b893c7bb7a5f |
| ENV-782-successor_cliff16_end_r_snow.glb | adb4d868bb1a46c4b38513dde683cbb6cc3014f84d64b56cb563f8c579a2660b |
| ENV-782-successor_cliff16_end_r_snow-collision.glb | bcca6577d07c8730e2a59d85c0d90fd67ae906689a2ad2c18716f0020940c613 |
| ENV-783-successor_cliff16_corner_in_snow.glb | 5cde7429288541b963c9c157e0eeb8849345b5ccaaba8f18764bba6197b6707c |
| ENV-783-successor_cliff16_corner_in_snow-collision.glb | 390c034d8fa7a94d55c49fc523f72ad6fd0a7cfacfe6916a221a92f9c32483af |
| ENV-784-successor_cliff16_corner_out_snow.glb | 75f66bd77f155caaf8ab0f26664cdc8283902cb5b49bc984d52dcee3f745cf86 |
| ENV-784-successor_cliff16_corner_out_snow-collision.glb | 1600b86a81803df437902572b154d8aaaf737d3ea8a75dd530d280fa00e0bf35 |
| ENV-785-successor_cliff16_wall_b_snow.glb | 7f1a5fcda5c17c4db4cc5928add5047609cef39ba7bad530434ee25d1d7b048b |
| ENV-785-successor_cliff16_wall_b_snow-collision.glb | 81093e086ad2186b29fc6229ce280bd99459b69e7b0ce550bb1089e2e8f17ca8 |
| ENV-786-successor_cliff16_wall_short_snow.glb | c2366f4dbc25c81e629d468438ec80ad62dca1379dd64040573e932b2a72d328 |
| ENV-786-successor_cliff16_wall_short_snow-collision.glb | c42edd74af1517d0e8816563f7e409c185d2c1b243e8acf5a6d8843a864d2ac8 |
| ENV-787-successor_rock_small.glb | 9becd2e0305625b7540b424a8d9ed5cba935d8a06e5a117c8b258e788cea4306 |
| ENV-787-successor_rock_small-collision.glb | f073bfdf1ee734e6b5ab1ed81e2287b63394e13288649af240d61db27e75dc14 |
| ENV-788-successor_sulfur_vent.glb | 094c4d4e9358fe25b43e532d684508da7a0ad031adddff55d3fd69762af1420a |
| ENV-788-successor_sulfur_vent-collision.glb | f3c98fbb78f414ac70ba3d7b2b59f3cecc93bd78a04e97a299389d08b43dbece |
| ENV-789-successor_lava_crust_hump.glb | 96dcab81f6215299eaf697489f638ead1e96271df654544406de48567620868d |
| ENV-789-successor_lava_crust_hump-collision.glb | ae6b5eebebc2e4731923ccc40dd94cd85d6a8be2b29dbbbcb96d41f933575a6d |
| ENV-790-successor_rock_snow_small.glb | 4d729cceb49d0e99ba04440563a158f58feaff9db38fb3e4bc7cd4c86ffed5e1 |
| ENV-790-successor_rock_snow_small-collision.glb | 98ffa800d00092c1acdb4a5c55655d0001aa18d0eb377999434523d66c3bbd94 |
| ENV-791-successor_rock_boulder.glb | 77c5840cf72c22b8b016e4631310d2816c96701deb175c106d25cb4d21c1f3a0 |
| ENV-791-successor_rock_boulder-collision.glb | 5de23e3aa54e3637559caa3e2b6dd758e341a77702fd992ae67ad09b0cf84bc9 |
| ENV-792-successor_rock_chunk.glb | 240540041d8400d986ee54b9a3fc76de76684bc4bca5805c4163b5dac96453c1 |
| ENV-792-successor_rock_chunk-collision.glb | 678524157d123bbd1e6a63c6c97b61008c31f2b8806625db18d47494e46c833f |
| ENV-793-successor_rock_group.glb | 42688423d248956349474fa080eaa7bd8772a1e9f89ffd3b55ff8fc9e77a1cf8 |
| ENV-794-successor_rock_outcrop.glb | e2efa80d2587251de14673456f4cd4d8c683b91974a2874de21514ddfd5d4e47 |
| ENV-794-successor_rock_outcrop-collision.glb | df7536a30860f3f8f1c09bc9aef61805e227ab97d3a2b61472956d501b1d2721 |
| ENV-795-successor_stepping_stones.glb | 833dd4b3d534fe4c63fa23970953f5d1fa4bd528e1649c086f1a6dc1803a90f4 |
| ENV-795-successor_stepping_stones-collision.glb | 93060fcefc7dc170f5b6ab6daf7ac1b38978da2e3734b94a3f27a61b0cee33ce |
| ENV-796-successor_pebbles.glb | 92cc6aa2eb94703d803ab1aa83d5a30574b48016dfbc7c8592cd157e14b449da |
| ENV-797-successor_ember_crust_small.glb | bd0946984a9ca43d1f4214b999dc5323e162bbd0a3cf77f416588fe5a5331aed |
| ENV-798-successor_ember_crust_large.glb | 92371fd1cdb78c909c37372781a93fe39d26c2a602e4d04da054da950766282d |
| ENV-799-successor_basalt_peaks.glb | 7bfbdf0d316848b596a55eebcc518332f4c73351b3d5a40d07cc93bb5201d719 |
| ENV-799-successor_basalt_peaks-collision.glb | 4ea867ce552818ec2cef35fee9758ea61cc0125f988cb412ce927dc5c8453fe3 |
| ENV-800-successor_obsidian_peaks.glb | a661459ca35723d14f796e0980d5ed5cc5a29859ecb3fa0b091455cbdb522815 |
| ENV-800-successor_obsidian_peaks-collision.glb | 9a18fa4cbe907fc99c90c1ab6c13f6cca1b9023d5a833e8f821569b9d5ef6116 |
| ENV-801-successor_needle_base.glb | a9aef9b67664da2aa40e64441ca88896acbc6f273eb8d69c58441511a1dec3e9 |
| ENV-801-successor_needle_base-collision.glb | de817c5a9c51b62ac6aea6303781cf1bdb56fb630bf93a98a602ac192dcc542d |
| ENV-802-successor_needle_shaft.glb | fbbaf5916d379fb20144e108584733ec3d1ede46717d7399722755128a891cf3 |
| ENV-802-successor_needle_shaft-collision.glb | 5841bd4883fe580e1befb192f6db72f7fd97e9fb58f156042e5907dd11f00b19 |
| ENV-803-successor_needle_top.glb | a6da1e0da6a7b24abaedf75ceb7a23a670ab2b8523d726193517be96b7811c53 |
| ENV-803-successor_needle_top-collision.glb | 1343b5ce4d93fd42d80ffa6b71ccd7344c130a346647505a3b5dcbf41065be74 |
| ENV-804-successor_lava_tee.glb | aec893e6ed641322b582d5104d76079e33e4c930fec57c131ea7663242deece1 |
| ENV-804-successor_lava_tee-collision.glb | c4997a41688e11b417b58b13c23463a38985f92c40db7eab92ad8f219f1841b8 |
| ENV-805-successor_crystal_red_a.glb | 0a73e5f2a3a129e5a04ca9b3a781d0ab9504ffec0def3903413688c7d4bb2f8f |
| ENV-805-successor_crystal_red_a-collision.glb | 1709a45e11dc39398b8dfc472eac6a5127b442bb19ffe6173e6ab899ecf20f86 |
| ENV-806-successor_crystal_red_b.glb | d601e12e0c6ecc8980a20ad7265143b7668e5a1ee8845c5f15ef73930d129f93 |
| ENV-806-successor_crystal_red_b-collision.glb | 011c0a498f62040eacd8e0cb466474c97766e44535be09fde396fd79c28c764e |
| ENV-807-successor_crystal_red_c.glb | cda50071eb7f960753eafcbf6295d0e12a57648ac22f39df431fe3b379c94ee9 |
| ENV-807-successor_crystal_red_c-collision.glb | 09e706ef90de79399f7a1cb0cb665047079adc13baf859489953d54392694759 |
| ENV-808-successor_crystal_ice_a.glb | 436792b3bbfadf7f050535e71dc6d87afe16e66dc0234f96a00383d2fc3a4465 |
| ENV-809-successor_crystal_ice_b.glb | e839cdac76b703b602283bd87010ed579ce25280e94b01eafc6a09d19a94ee43 |
| ENV-810-successor_crystal_ember.glb | a819b5f46d2c469a2bf0a861be35acf0bdb9cfc6ae4a35f474cdd2573e103318 |
| ENV-811-successor_brow_a.glb | 623a2c99479d5eab05e2d390b0eb0d69fb264c4d9ae0348402849f6c4e7b702c |
| ENV-811-successor_brow_a-collision.glb | f1652bffe82538b42d2676fdc67ec3814194f3a5d48d3029683212ae60c00244 |
| ENV-812-successor_brow_b.glb | 376a97292960d4e835ae908c67cb188ffb9a38026134fb3c0b0612ad35adbd17 |
| ENV-812-successor_brow_b-collision.glb | f6f7e41e14d32b657f861f813a195fc0a813fe03c98647e0b2cd5d377baa7740 |
| ENV-813-successor_postern.glb | c898cfb93be7af172fbbffb9d0759cac84ec665333b581c11c637a682af3bffa |
| ENV-813-successor_postern-collision.glb | 0cc1a4978751589f43a6860d76375d7e2f7e1245bc248c9bcd0b1a236a395c9b |

## Revisions

Revision and operation id of the current version, and the value of `InsertService:GetLatestAssetVersionAsync` at the load check. For the ENV-801 visual asset the update request ended with a transport error; the asset's revision list showed revision 2, so it was not sent again and there is no operation id.

| Model | Asset | Revision | Update operation id | Latest asset version |
|---|---|---|---|---|
| ENV-770 | visual | 2 | 901b531c-8836-43cb-8676-4acef90f1512 | 25683997701109 |
| ENV-770 | collision | 2 | d7c981c2-66d2-47c3-bc2f-a38b718204cc | 58337622428030 |
| ENV-771 | visual | 2 | dfd9437b-bac2-4ccb-83eb-f7988cbaf3be | 13909239928612 |
| ENV-771 | collision | 1 | not updated | 49961191205677 |
| ENV-772 | visual | 2 | 4db81f4a-0320-4ac2-ab37-bead330d3000 | 45081743513010 |
| ENV-772 | collision | 1 | not updated | 16119244400262 |
| ENV-773 | visual | 2 | 8398b37a-6525-4014-b65f-3b93e256adcc | 43306907747011 |
| ENV-773 | collision | 1 | not updated | 42819126436570 |
| ENV-774 | visual | 2 | 53689f12-b6ca-4c89-ba03-f126b206370a | 39391331306683 |
| ENV-774 | collision | 1 | not updated | 11803620881216 |
| ENV-775 | visual | 2 | 60fc5b25-6a65-4a82-9b89-2b28c5e0377a | 20238199497271 |
| ENV-775 | collision | 1 | not updated | 42553212869133 |
| ENV-776 | visual | 2 | ddfd661e-da81-4e29-acb1-a141404016ca | 4687636135409 |
| ENV-776 | collision | 1 | not updated | 18209855105656 |
| ENV-777 | visual | 2 | 2da26393-de57-4943-a54f-6da37b5e35e7 | 21127396547158 |
| ENV-777 | collision | 1 | not updated | 441132495087 |
| ENV-778 | visual | 2 | c0973e46-00bc-448b-ad25-958a05b386b7 | 19686901519795 |
| ENV-778 | collision | 1 | not updated | 68747309930280 |
| ENV-779 | visual | 2 | 897b1329-ff9b-4ab1-902e-dd9e4379ff39 | 34951052856584 |
| ENV-779 | collision | 1 | not updated | 34797215970971 |
| ENV-780 | visual | 2 | f03ba1e5-21b0-4d0d-a4cc-b8d21cd269b6 | 65949745668630 |
| ENV-780 | collision | 1 | not updated | 42896686679868 |
| ENV-781 | visual | 2 | 8f5c36ab-2801-4989-b480-dfa892a70b67 | 56248968203158 |
| ENV-781 | collision | 1 | not updated | 30180524187531 |
| ENV-782 | visual | 2 | ae77e7b2-18ec-49f6-bda7-d92f45e4bcd7 | 68623953634636 |
| ENV-782 | collision | 1 | not updated | 4613737542380 |
| ENV-783 | visual | 2 | 323478a8-7205-43a5-b42e-f626bcd1016f | 36913194080995 |
| ENV-783 | collision | 1 | not updated | 44883205194960 |
| ENV-784 | visual | 2 | 57a34f69-9724-43ee-a66f-d1f69558ceae | 13164147312520 |
| ENV-784 | collision | 1 | not updated | 53884001267776 |
| ENV-785 | visual | 2 | 9073ee61-c9b4-4309-8326-eca01f05f25d | 58352698986632 |
| ENV-785 | collision | 1 | not updated | 5480630033586 |
| ENV-786 | visual | 2 | ab54a4c4-b52f-4a05-91d3-85195fdc96a4 | 59961007682683 |
| ENV-786 | collision | 1 | not updated | 64703618236147 |
| ENV-787 | visual | 2 | 62d36ed7-c60c-4c07-8a9b-6493b150ba82 | 51928667055297 |
| ENV-787 | collision | 1 | not updated | 26535572073130 |
| ENV-788 | visual | 2 | b1b14b87-d357-481f-b392-997b0be84a71 | 51643868664452 |
| ENV-788 | collision | 2 | 61acbd4f-a85f-4e12-9d35-6772e9447a6f | 9505485655301 |
| ENV-789 | visual | 2 | 40731405-98c8-4bcd-8e65-d4e6a16867e8 | 52669236428761 |
| ENV-789 | collision | 2 | a6e61f8b-c263-4f5a-8907-fc97fcac3ce9 | 21530000917022 |
| ENV-790 | visual | 2 | 03b87613-17a4-4c84-b13f-92cd2f40023d | 35541263542967 |
| ENV-790 | collision | 1 | not updated | 2186159525445 |
| ENV-791 | visual | 2 | d1ac0a86-a3ae-467d-8b2d-ffe7a647756f | 40528304360261 |
| ENV-791 | collision | 1 | not updated | 38395568947302 |
| ENV-792 | visual | 2 | e7eb4e25-abcf-40ed-8698-c869dcc49a55 | 45563256084011 |
| ENV-792 | collision | 1 | not updated | 62255820318748 |
| ENV-793 | visual | 2 | d8a17ecb-bc65-4ca8-afd6-0af66f5353c3 | 36203207971141 |
| ENV-794 | visual | 2 | da8adda2-e0c4-4d15-9cd9-8a74a2c8898c | 56486738165617 |
| ENV-794 | collision | 1 | not updated | 26087365266682 |
| ENV-795 | visual | 2 | f8424a5c-f3b7-476a-bd81-4c6d56d51bb3 | 60892177322271 |
| ENV-795 | collision | 1 | not updated | 40037949221010 |
| ENV-796 | visual | 2 | e6de2dd2-2e20-4eb5-9c03-931b7e6d94a9 | 66094341937310 |
| ENV-797 | visual | 2 | 67eda6c5-e946-4034-85c7-f96ac9809b5d | 33560011666748 |
| ENV-798 | visual | 2 | ac13a5a2-ad3c-4d6e-b23c-41b782b3bca9 | 9608565940623 |
| ENV-799 | visual | 2 | ea200262-7fde-4223-9532-da898a17c59a | 49733924197782 |
| ENV-799 | collision | 1 | not updated | 59992053122172 |
| ENV-800 | visual | 2 | d2bb06c0-3613-49ca-b8c2-bfad5a9a0edd | 22410693504667 |
| ENV-800 | collision | 1 | not updated | 68237849772987 |
| ENV-801 | visual | 2 | not returned | 69095676181436 |
| ENV-801 | collision | 2 | 700458f7-69bb-43e3-8859-6e88cc02a8a0 | 59741667912862 |
| ENV-802 | visual | 2 | 39435979-3c91-4e3a-bfce-44ae9f98256c | 12998269757227 |
| ENV-802 | collision | 2 | 0092f4e9-4dae-4b23-b252-939ecd149f17 | 59588211172335 |
| ENV-803 | visual | 2 | 430782e8-eb3c-484f-bdee-f7d77a0c157e | 25434137860180 |
| ENV-803 | collision | 1 | not updated | 22987784186770 |
| ENV-804 | visual | 2 | cc748ff2-c454-4d2f-a71f-c91c334e87e0 | 57714202322121 |
| ENV-804 | collision | 1 | not updated | 12957490479946 |
| ENV-805 | visual | 2 | d331d1af-14bb-4389-adc9-981c3107f72b | 21884535491260 |
| ENV-805 | collision | 1 | not updated | 22012809367457 |
| ENV-806 | visual | 2 | 86c07ecc-fcb3-440a-9700-ba5e48626f1e | 52963022204432 |
| ENV-806 | collision | 1 | not updated | 68705984009346 |
| ENV-807 | visual | 2 | dadae01f-fe20-41ed-8065-16349e401842 | 70285945935032 |
| ENV-807 | collision | 1 | not updated | 15813233420746 |
| ENV-808 | visual | 2 | 03e5fb2f-2011-4a36-95ab-4192fe36832c | 48994705454462 |
| ENV-809 | visual | 2 | 582fab97-8908-46ea-91d6-f406e871cc38 | 23260682770137 |
| ENV-810 | visual | 2 | 59584d28-d53a-47b1-bc9d-f9cfb4908940 | 36955858208541 |
| ENV-811 | visual | 2 | fce7fbad-90a3-4d54-a956-94c55000a234 | 38612055726854 |
| ENV-811 | collision | 2 | a1c2ea7e-56c3-4aa8-9976-4f23af864578 | 59364014157430 |
| ENV-812 | visual | 2 | 556ba6a3-b15d-41e0-ba27-2f224b1b657a | 41295711572499 |
| ENV-812 | collision | 2 | 0f67f11e-12d5-4725-af55-ccec03149a48 | 39473032190477 |
| ENV-813 | visual | 2 | 7b6afb44-3301-4e95-acbf-b6b9f21fa584 | 12801419805429 |
| ENV-813 | collision | 1 | not updated | 6112836699826 |

## Evidence (first load, ENV-789, version of 2026-12-29)

2026-12-29, unpublished Baseplate template (nothing saved), `InsertService:LoadAsset(114380313644760)`, screenshot reviewed by the uploading agent:

- two MeshParts, `Robelior lava crust hump | Rock.002` and `Robelior lava crust hump | Lava_Neon.002` (the names end in the Blender mesh suffix, so match `_Neon` as a substring);
- combined size 22.5 x 4 x 17 studs, as in the spec;
- parts arrive with the default grey `Color` and material `Plastic`: with `Color` white the vertex colours show, `_Neon` parts need material `Neon`.

## Duplicate

`88365096850180` is a second upload of the same ENV-789 file: the first request returned a transport error but had reached Roblox. It is not used and not listed in the sidecar; the owner can archive it in the Creator Dashboard.
