# Vegetation kit: in-place updates, 2026-12-22

Existing assets (owner userId 12232298137, test place only) were updated in place with the Open Cloud Update Asset route `PATCH /assets/v1/assets/{assetId}` (multipart `fileContent`, request `{"assetId": ...}`). IDs unchanged, revision 1 -> 2, all `moderationState: Approved`, `state: Active`. Source file for each update: `%USERPROFILE%\Documents\EldoriaUpload\env-veg-<name>-v3.glb` (LOD0, same pivot, scale and orientation as the previous export; changes: smooth calm bark on the trim sheets, oak crowns and leaf/bark variation, ember cracks on charred bark). The asset `displayName` was not changed, so some still carry `-v2`.

Registry (in use = placed by the realm sessions; 'unused' marks superseded assets). The first table was produced from `docs/VEGETATION-UPLOAD-IDS-2026-12-22.md` (main checkout, by the coordinator session).

| name | assetId | revision | update operationId | moderation | status | last update |
|---|---|---|---|---|---|---|
| env-veg-oak-a | 71152783196400 | 2 | ee307fc6-19a9-4bf7-bc40-7d6f6a59b0b2 | Approved | in use | 2026-12-22 |
| env-veg-birch-a | 129679881052829 | 2 | af670850-db0e-4a59-bb3f-f6fad37318c2 | Approved | in use | 2026-12-22 |
| env-veg-birch-b | 135583723115694 | 2 | 9406bc69-04ee-46dd-870a-0a725084a967 | Approved | in use | 2026-12-22 |
| env-veg-blossom-tree | 70787150811350 | 2 | 88729d4a-3db1-4cd4-8b2e-bf642fc7edda | Approved | in use | 2026-12-22 |
| env-veg-dead-tree-a | 93341784974299 | 2 | 49267f2b-fd17-4808-9b9e-15e8bf970331 | Approved | in use | 2026-12-22 |
| env-veg-dead-tree-b | 114282149489962 | 2 | 337736e3-7307-4c65-8978-e3450fb83c96 | Approved | in use | 2026-12-22 |
| env-veg-frost-birch | 84156095878910 | 2 | ee71c15e-4391-4a8f-a728-a3ad840b8544 | Approved | in use | 2026-12-22 |
| env-veg-fruit-tree | 110723801177972 | 2 | 6dedaee9-4057-4779-9776-18b6c7de4649 | Approved | in use | 2026-12-22 |
| env-veg-giant-lumen-tree | 81915899308946 | 2 | 2247d711-f056-433b-8985-449251287096 | Approved | in use | 2026-12-22 |
| env-veg-heart-tree | 126664797988556 | 2 | 677880a2-cc16-41c8-9d1c-e445f0bb3704 | Approved | in use | 2026-12-22 |
| env-veg-lumen-blossom-tree | 105423281913391 | 2 | 081fb492-1526-4d16-868a-c91a47abaad0 | Approved | in use | 2026-12-22 |
| env-veg-maple-autumn-a | 117026509217400 | 2 | 4e7ade64-bc20-4f70-b367-27f046790df7 | Approved | in use | 2026-12-22 |
| env-veg-maple-autumn-b | 101160841179536 | 2 | 9c06f46b-2cc7-42fe-bab9-b2aa1db7ad14 | Approved | in use | 2026-12-22 |
| env-veg-moon-willow | 77461567673126 | 2 | c4ae6fea-7201-43bf-b205-1bba4d87a554 | Approved | in use | 2026-12-22 |
| env-veg-mountain-pine-b-snow | 123108135662085 | 2 | 8eaeec1e-4c1e-43cf-a8a3-fef46c0cc2bf | Approved | in use | 2026-12-22 |
| env-veg-mountain-pine-b | 71065461204513 | 2 | 628e37e3-14d5-483c-b1dc-1183a1d332a2 | Approved | in use | 2026-12-22 |
| env-veg-oak-ancient | 78255882957280 | 2 | 2f0818da-ec61-40c5-beb5-bf98bc84b1cb | Approved | in use | 2026-12-22 |
| env-veg-oak-b | 84763767374937 | 2 | 3b26637c-e57b-4774-94f9-1e2ec0037d97 | Approved | in use | 2026-12-22 |
| env-veg-oak-c | 89767004886408 | 2 | c937320a-6f12-410a-8a52-b0eacbacadc5 | Approved | in use | 2026-12-22 |
| env-veg-sapling-birch | 97626488463583 | 2 | 09e9f5fc-7462-4296-85e3-aa6f4272dfbb | Approved | in use | 2026-12-22 |
| env-veg-sapling-oak | 89353851397133 | 2 | e96fc601-480f-4380-88b3-13719340180c | Approved | in use | 2026-12-22 |
| env-veg-sapling-pine | 119640681139593 | 2 | edc193df-cb98-427c-b00e-beaf5ac0bcce | Approved | in use | 2026-12-22 |
| env-veg-sapling-silver | 82440355551680 | 2 | 7590db52-25c7-4ade-a7c4-1b7512f87bf8 | Approved | in use | 2026-12-22 |
| env-veg-sapling-spruce | 97095987696226 | 2 | 4d2c5ccd-525c-4c4f-ad63-9190fb88c680 | Approved | in use | 2026-12-22 |
| env-veg-scorched-oak | 77786905536418 | 2 | 8aa4e454-49d7-4240-9fa4-41f7987cbad2 | Approved | in use | 2026-12-22 |
| env-veg-silverleaf-tree-a | 130379500669815 | 2 | a022286f-7539-48e2-8a5e-6f7813ea811e | Approved | in use | 2026-12-22 |
| env-veg-silverleaf-tree-b | 88077414425771 | 2 | cdef8edd-9704-474c-a616-ac3029bd8e5e | Approved | in use | 2026-12-22 |
| env-veg-spruce-large | 108531999537579 | 2 | 0bfc14ee-054f-4256-93bb-3ec529f29c53 | Approved | in use | 2026-12-22 |
| env-veg-spruce-small-snow | 117571669929327 | 2 | 5b62a610-8374-43f7-b5c6-1065347a5cbb | Approved | in use | 2026-12-22 |
| env-veg-thorn-tree | 89978883700284 | 2 | ca09eecf-6f82-4341-af2c-f593d40bb634 | Approved | in use | 2026-12-22 |
| env-veg-willow | 128738432623794 | 2 | dcc085cf-80c7-4b4e-886d-5736734aad8f | Approved | in use | 2026-12-22 |

## New assets created in the same run

Six trees were missing from the first upload table, so they were uploaded as new Models (revision 1, Approved, Active) from their `-v3` files:

| name | assetId | operationId | moderation | status |
|---|---|---|---|---|
| env-veg-charred-tree-a | 74857771764059 | 182810b4-3c00-4db5-8f01-f570d37b7a9b | Approved | in use |
| env-veg-charred-tree-b | 107545225049079 | 2241464f-4264-4301-9015-ad801bd03456 | Approved | in use |
| env-veg-mountain-pine-a | 129100687071861 | 96e56b01-5fa6-477e-b418-e38a86c4bfe6 | Approved | in use |
| env-veg-mountain-pine-a-snow | 89191129989951 | 259386e3-06eb-4b26-ae47-4f67d35b5b4e | Approved | in use |
| env-veg-spruce-large-snow | 93515199518268 | 8df71193-6ab0-4d5d-8b85-023b83c8e886 | Approved | in use |
| env-veg-spruce-small | 109783917366855 | c1318bbe-9362-4753-969b-e4aaa0ddcc5a | Approved | in use |

(The first attempt for charred-tree-a failed with a Studio connection error before anything was sent; the retry created the asset once.)

## Bark texture sets (Image assets, uploaded 2026-12-22)

Tileable 480x480 RGB, no alpha; use as SurfaceAppearance ColorMap / NormalMap / RoughnessMap. Revision 1, all Approved, Active. Later changes are made in place (same id).

| name | assetId | operationId | moderation | status |
|---|---|---|---|---|
| env-veg-bark-oak-albedo | 118675635122722 | 558e2447-59d8-4274-8248-1aeeb3879e3e | Approved | in use (unplaced) |
| env-veg-bark-oak-normal | 81285513735738 | 23b4f73b-9650-4bf8-ba30-aa862e4cb247 | Approved | in use (unplaced) |
| env-veg-bark-oak-roughness | 130815918885708 | acf4f5ee-204c-4a75-9c4a-f799f4cbc8ea | Approved | in use (unplaced) |
| env-veg-bark-birch-albedo | 78091045543471 | d57f92cc-af93-41ac-8a7d-a906140e96ea | Approved | in use (unplaced) |
| env-veg-bark-birch-normal | 89958391938944 | 8242a49d-aad4-4c63-9966-627cd63ee6f0 | Approved | in use (unplaced) |
| env-veg-bark-birch-roughness | 130581338719099 | a903dc3c-f9f0-45ad-811d-233c70c569cf | Approved | in use (unplaced) |
| env-veg-bark-pine-albedo | 84145583012109 | e6506b1f-73e8-40fc-a1f1-b1bfc92c02aa | Approved | in use (unplaced) |
| env-veg-bark-pine-normal | 74873073989813 | 99e257db-6950-48d4-b1dd-2e007f0fc30a | Approved | in use (unplaced) |
| env-veg-bark-pine-roughness | 135983577608647 | 0f51f612-377f-45ae-bb15-029a2102a451 | Approved | in use (unplaced) |
| env-veg-bark-orc-albedo | 118518493957800 | ae110cd0-9279-49b3-8a9a-2cff30ba2d48 | Approved | in use (unplaced) |
| env-veg-bark-orc-normal | 90406263523091 | 86daa973-0908-4449-b46e-bad742fe0981 | Approved | in use (unplaced) |
| env-veg-bark-orc-roughness | 85585922542283 | 8b76edbb-af86-4c1f-bb52-fb310ab70d5b | Approved | in use (unplaced) |
| env-veg-bark-elven-albedo | 112571209306371 | cf11bf32-e2b4-401b-93b8-ad555450f0bb | Approved | in use (unplaced) |
| env-veg-bark-elven-normal | 121733155528459 | 01bf8f5f-daec-461b-b34e-707668eca0f7 | Approved | in use (unplaced) |
| env-veg-bark-elven-roughness | 90799192105170 | 338a4bba-ddcf-4b3b-a2c7-11f8e10b5de1 | Approved | in use (unplaced) |

Non-tree pieces were not re-uploaded; their GLBs embed the trim sheets, whose bark cells changed, so they differ slightly from the uploaded revision but do not need an update for gameplay.

## War damage set, new Model assets, 2026-12-23 (owner userId 12232298137, all revision 1, Approved/Active)

| name | assetId |
|---|---|
| env-veg-war-stump-a | 100404118021407 |
| env-veg-war-stump-b | 107416448766089 |
| env-veg-war-snapped-tree-a | 73138591712569 |
| env-veg-war-snapped-tree-b | 114350655721928 |
| env-veg-war-snapped-spruce | 124178639389605 |
| env-veg-war-stump-dwarf | 129231314583873 |
| env-veg-war-snapped-silverleaf | 97533550624502 |
| env-veg-war-stump-elf | 112114877731033 |
| env-veg-war-fallen-log-a | 123963808483452 |
| env-veg-war-fallen-log-b | 101861332402506 |
| env-veg-war-fallen-log-dwarf | 105442902145925 |
| env-veg-war-fallen-log-elf | 81005046341528 |
| env-veg-war-ash-patch | 72498574454093 |
| env-veg-war-ash-patch-dwarf | 118804385524877 |
| env-veg-war-ash-patch-elf | 139534617208746 |
| env-veg-war-burnt-crops | 82020721697422 |
| env-veg-war-trampled-crops | 108395684041369 |
| env-veg-war-burnt-hedge | 140098684378759 |

## Soft tree foot update, 2026-12-23

37 existing tree models were updated in place (same assetIds, PATCH, new revision 2 or 3, all Approved/Active) with the soft foot (moss, litter or snow skirt at the trunk base): oak-a/b/c, oak-ancient, birch-a/b, maple-autumn-a/b, blossom-tree, fruit-tree, spruce-small, spruce-small-snow, spruce-large, spruce-large-snow, willow, dead-tree-a/b, sapling-oak/birch/spruce/silver/pine, charred-tree-a/b, scorched-oak, thorn-tree, mountain-pine-a/-a-snow/-b/-b-snow, frost-birch, silverleaf-tree-a/b, moon-willow, lumen-blossom-tree, heart-tree, giant-lumen-tree. Some displayNames still carry a `-v2` suffix (not changed by PATCH). Source files: `<id>-v4.glb` in the shared upload folder.

New: env-veg-frost-birch-snow = 97614232330241 (revision 1).

## War damage set, part 2 (human realm, uploaded 2026-12-23, private, Approved)

| Asset | Roblox asset ID |
| --- | --- |
| env-veg-war-charred-sapling | 86337349061913 |
| env-veg-war-charred-sapling-b | 126579773551856 |
| env-veg-war-fallen-log-c | 77798765275221 |
| env-veg-war-branch-pile | 133623443115760 |
| env-veg-war-scorched-grass | 76305164763967 |
| env-veg-war-burnt-crops-b | 132612825210206 |
| env-veg-war-trampled-crops-b | 74702742633937 |
| env-veg-war-burnt-bush | 132545723725797 |

## Support fix (no floating parts), 2026-12-23

67 models were overwritten in place (PATCH, same asset ids, new revision, all Approved/Active; spot-checked): every model that the support audit had flagged, listed with ids in the side-session note veg-float-overwrite-list.md. Source files `<id>-v5.glb` in the shared upload folder. New Model assets (revision 1, Approved):

| name | assetId |
|---|---|
| env-veg-alpine-willow-a-snow | 82488730356073 |
| env-veg-alpine-willow-b-snow | 114386524534455 |

## Building growth set (uploaded 2026-12-23, private, revision 1, Approved/Active)

| name | assetId |
|---|---|
| env-veg-bldg-ivy-wall-a | 80548994796869 |
| env-veg-bldg-ivy-wall-b | 74852410400250 |
| env-veg-bldg-rose-wall | 131348202295569 |
| env-veg-bldg-vine-curtain | 133324617106095 |
| env-veg-bldg-moss-strip-a | 99895197813458 |
| env-veg-bldg-moss-strip-b | 102837051730954 |
| env-veg-bldg-grass-fringe | 132517485622093 |
| env-veg-bldg-shrub-row | 92475491262366 |
| env-veg-bldg-roof-moss-a | 128380764240157 |
| env-veg-bldg-roof-moss-b | 117955900697634 |
| env-veg-bldg-wall-weeds | 128596615897994 |
| env-veg-bldg-starvine-wall-large | 99371503773074 |
| env-veg-bldg-moss-strip-elf | 132399364930902 |
| env-veg-bldg-frost-creeper-wall | 98565237763771 |
| env-veg-bldg-frost-moss-strip | 95731388298095 |
| env-veg-bldg-ash-creeper-wall | 83133287818276 |
| env-veg-bldg-ash-weeds-strip | 133289681482804 |

## Ground plants placed by the ambience tool (uploaded 2026-12-22)

Used by `tools/studio/vr_ambience.luau` in the combined place. Model uploads via Open Cloud (owner userId 12232298137, owner approval in chat), all moderationState Approved, state Active; copied from the upload record `docs/VEGETATION-UPLOAD-IDS-2026-12-22.md` (main checkout, 112 uploads). Source file of each: `%USERPROFILE%\Documents\EldoriaUpload\env-veg-<name>.glb`; description, dimensions, generator, provenance and license: `assets/specs/env-veg-<name>.json` (procedural, first-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed). "not recorded": the operationId was lost for the first rows of the upload. The particles of the tool use only the built-in `rbxasset://textures/particles/sparkles_main.dds` and `smoke_main.dds`.

| name | assetId | operationId | moderation |
|---|---|---|---|
| env-veg-ash-fern | 139338249539331 | not recorded | Approved |
| env-veg-ash-grass-a | 72294141915651 | not recorded | Approved |
| env-veg-ash-grass-b | 97675286766724 | not recorded | Approved |
| env-veg-ash-grass-c | 125666265527751 | not recorded | Approved |
| env-veg-ash-scrub-b | 76115835060914 | not recorded | Approved |
| env-veg-berry-bush-b | 134184671208510 | not recorded | Approved |
| env-veg-bone-thorns | 72980431270767 | not recorded | Approved |
| env-veg-buttercup | 99381930550801 | not recorded | Approved |
| env-veg-cattails | 99007486667473 | not recorded | Approved |
| env-veg-charred-roots | 109276936776361 | not recorded | Approved |
| env-veg-cinder-litter | 94728821658590 | not recorded | Approved |
| env-veg-clover-patch | 99391474881212 | not recorded | Approved |
| env-veg-ember-bloom | 114744223280698 | 5d869e88-824d-4560-8782-7a6b8994b5f6 | Approved |
| env-veg-ember-crust | 126246556518383 | 42a40117-261c-4fe4-8e5c-018f1c9c347d | Approved |
| env-veg-ember-crystal | 100280468536728 | 6c222786-e36f-4f74-850b-a341631b60df | Approved |
| env-veg-ember-thorn-b | 71222615539843 | d59f8369-cf1c-45d2-ad71-78644215481e | Approved |
| env-veg-fern-a | 107779797942188 | d5183e25-0fb5-495f-8d89-88f66d6b0a37 | Approved |
| env-veg-fern-b | 119889635506776 | 26218686-5373-430a-b69e-fbe3aeb375e6 | Approved |
| env-veg-fern-c | 76306754004817 | bd459790-c970-40a9-aa13-87a0156ad17a | Approved |
| env-veg-fire-cap-b | 102510366012570 | 6ea17fd2-312b-43b5-92c2-65e76a7592ca | Approved |
| env-veg-fire-poppy | 124813623302720 | c5b47d0e-0e20-4c2c-be15-bafe68198f3e | Approved |
| env-veg-giant-mushroom-a | 130237300356157 | 8c94a01f-6bee-47f4-9431-e3e7a3cbcbfe | Approved |
| env-veg-giant-mushroom-stone | 96657741261565 | 3010f0d8-0ced-4940-9c02-58776f37bcb9 | Approved |
| env-veg-glow-moss | 91445088397123 | 6742c305-cd69-4ea7-9f4b-cdbb0830b13c | Approved |
| env-veg-grass-tuft-b | 113224116215848 | e8af15ed-fcfc-46d4-90d6-28411227121b | Approved |
| env-veg-grass-tuft-c | 116740158667918 | c85edd5c-539d-4193-8ee8-a5806103dd55 | Approved |
| env-veg-heather-b | 99873563556869 | 81c857d2-319b-4e5c-b44e-0e1be2cea44a | Approved |
| env-veg-heather-c | 73002161998366 | 8ab401f3-61c1-42b0-bf1c-c8a978757435 | Approved |
| env-veg-ice-crystal-a | 140702967027234 | 65ac7224-6496-4857-9f58-53c61e2d124a | Approved |
| env-veg-ice-crystal-b | 91655484122903 | dc9960e3-6881-418e-8aa8-e0921c17ae6d | Approved |
| env-veg-leaf-litter-a | 98929012624070 | f04adcca-787a-4869-a3f0-63944700bf3f | Approved |
| env-veg-lichen-patch | 130012718860362 | 18c84b11-cbf9-461a-a4ad-a61273f6f3bf | Approved |
| env-veg-moonbell | 101662922082118 | 79b60068-11d0-48a6-bb1b-f72b49c230a4 | Approved |
| env-veg-moonstone-crystal | 104167957668795 | 41d84c5c-cbf3-4833-8a9d-d5111d0dd613 | Approved |
| env-veg-moss-patch | 112150641702501 | 470a0077-4827-4bd4-bf68-9ec7446bf0df | Approved |
| env-veg-mushroom-brown | 110605200986653 | 1281cc5a-6eb4-4d9c-a3df-9f489c84a5e3 | Approved |
| env-veg-mushroom-cluster | 109298413761237 | 324b4fd6-1459-4902-8170-69c530f9148b | Approved |
| env-veg-petal-litter | 89890818743236 | b8534698-9750-4e06-9931-30e5c77c202f | Approved |
| env-veg-root-patch | 118950044912968 | 7326150e-9ea1-49c4-86c4-49ebe1644b54 | Approved |
| env-veg-silver-grass-a | 129921450131346 | 9b6eb003-4319-41c1-ac88-7cadb73c4649 | Approved |
| env-veg-silver-grass-b | 99986834171522 | 8c6c58a0-e926-4146-90d1-19bc82a9ace1 | Approved |
| env-veg-silver-roots | 101235238109608 | 2073cd25-cd1d-49bc-a8d2-aa33dc30efe5 | Approved |
| env-veg-spirit-lily | 78390845058575 | ea86385c-a4d6-49f8-a901-a85dd0dbbfc8 | Approved |
| env-veg-spore-cap-a | 80319463393810 | 63b710aa-1906-4ee6-a283-b013c5655142 | Approved |
| env-veg-spore-cap-b | 117552732168447 | 47006b41-7428-42e9-9ed8-ac1a15c50b66 | Approved |
| env-veg-starberry-bush-a | 86380342453646 | 64bc525e-d6e4-4b5d-ad14-4a9a428db1e0 | Approved |
| env-veg-stone-cap | 115648804205821 | 22ae1501-b797-4e50-a22b-ed4d723e7490 | Approved |
| env-veg-sunflower | 125439262122275 | 8c3cd6ad-8a0c-4cee-8811-e6b7a867f360 | Approved |
| env-veg-wildmix-a | 87078053123836 | 7fb672ea-fc5a-47a3-adc9-3f5484de1ad4 | Approved |
| env-veg-wildmix-b | 87426705489970 | 7b55ec95-b97e-4b63-bd72-70a7d90c318a | Approved |

## Toy nature kit (env-toy-*)

All 38 first toy assets were uploaded once on 2026-12-28 by another session, moderation `Approved`, test place only (no live game). The renders of batch A (human realm) are not uploaded yet.
Each loads in Studio as one mesh at the expected size (scale 1). Imports grey until `MeshPart.Color` = white; set `Anchored` = true. Collision recommendations per asset are in the `notes` of its sidecar (`assets/catalog/models/<id>.json`); the source is `tools/gen/toy_upload_records.py`.

| name | assetId | moderation | status |
|---|---|---|---|
| env-toy-autumn-oak-a | 71802743126710 | Approved | uploaded, not placed |
| env-toy-bush-a | 75586948956763 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-bush-flowering-a | 110351329945803 | Approved | uploaded, not placed |
| env-toy-dwarf-berry-bush-a | 129383324317309 | Approved | uploaded, not placed |
| env-toy-dwarf-heather-a | 86205324417711 | Approved | uploaded, not placed |
| env-toy-dwarf-snow-spruce-a | 116196814404331 | Approved | uploaded, not placed |
| env-toy-elf-blossom-tree-a | 125992314847866 | Approved | uploaded, not placed |
| env-toy-elf-bush-a | 102319730213340 | Approved | uploaded, not placed |
| env-toy-elf-flower-a | 82816116689539 | Approved | uploaded, not placed |
| env-toy-flower-blue-a | 131211668829734 | Approved | uploaded, not placed |
| env-toy-flower-pink-a | 129093372830152 | Approved | uploaded, not placed |
| env-toy-flower-white-a | 80271967214604 | Approved | uploaded, not placed |
| env-toy-grass-tuft-a | 92699923201286 | Approved | uploaded, not placed |
| env-toy-ground-dirt-path | 140062495978484 | Approved | uploaded, not placed |
| env-toy-ground-edge-inner-corner | 96582435650546 | Approved | uploaded, not placed |
| env-toy-ground-edge-outer-corner | 101421955135069 | Approved | uploaded, not placed |
| env-toy-ground-edge-straight | 90043659445970 | Approved | uploaded, not placed |
| env-toy-ground-grass | 70380733457806 | Approved | uploaded, not placed |
| env-toy-hedge-corner | 95633418342946 | Approved | uploaded, not placed |
| env-toy-hedge-straight | 131645422161790 | Approved | uploaded, not placed |
| env-toy-kerb-stone | 78265153962575 | Approved | uploaded, not placed |
| env-toy-oak-a | 93750386902869 | Approved | uploaded, not placed |
| env-toy-oak-b | 127816647784002 | Approved | uploaded, not placed |
| env-toy-oak-large-a | 102541649472448 | Approved | uploaded, not placed |
| env-toy-oak-small-a | 92439538092860 | Approved | uploaded, not placed |
| env-toy-orc-crooked-tree-a | 86637716469699 | Approved | uploaded, not placed |
| env-toy-orc-flower-robust-a | 102852877078383 | Approved | uploaded, not placed |
| env-toy-orc-rough-tuft-a | 91238657362438 | Approved | uploaded, not placed |
| env-toy-orc-thorn-bush-a | 105049002691466 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-paving-cobble | 100409584249037 | Approved | uploaded, not placed |
| env-toy-paving-flagstone | 91767946541070 | Approved | uploaded, not placed |
| env-toy-paving-stone-slab | 71236873467347 | Approved | uploaded, not placed |
| env-toy-pebbles-a | 120218549216313 | Approved | uploaded, not placed |
| env-toy-rock-chunk-a | 120789872498352 | Approved | uploaded, not placed |
| env-toy-rock-group-a | 98440846072262 | Approved | uploaded, not placed |
| env-toy-spruce-a | 102842833502354 | Approved | uploaded, not placed |
| env-toy-spruce-b | 131813423782189 | Approved | uploaded, not placed |
| env-toy-spruce-small-a | 89526317735217 | Approved | uploaded, not placed |

## Toy vegetation replacements, batches A to C (env-toy-*)

74 replacement assets (human 36, dwarf 20, elf 18; see `docs/TOY-VEGETATION-REPLACEMENTS.md`) uploaded with the owner's approval, moderation `Approved`, test place only. Not loaded or checked in Studio by this session: size, colours and collision are unverified. Imports grey until `MeshPart.Color` = white; set `Anchored` = true. The recommended collision by kind is in the `notes` of each sidecar; the source is `tools/gen/toy_upload_records.py`.

| name | assetId | moderation | status |
|---|---|---|---|
| env-toy-berry-bush-a | 80123631796007 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-berry-bush-b | 103906662077666 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-birch-a | 84451487130879 | Approved | uploaded, not placed |
| env-toy-birch-b | 138551681945130 | Approved | uploaded, not placed |
| env-toy-birch-small-a | 115010487769059 | Approved | uploaded, not placed |
| env-toy-bluebell-a | 114079701935761 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-bramble-a | 139479816855171 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-bramble-b | 79221904586351 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-buttercup-a | 79591786967025 | Approved | uploaded, not placed |
| env-toy-cattails-a | 109063612109653 | Approved | uploaded, not placed |
| env-toy-clover-a | 110766635425825 | Approved | uploaded, not placed |
| env-toy-daisy-a | 84155504849219 | Approved | uploaded, not placed |
| env-toy-dwarf-alpine-cushion-a | 70419161443818 | Approved | uploaded, not placed |
| env-toy-dwarf-alpine-willow-a | 96387672199073 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-dwarf-alpine-willow-a-snow | 119002781496748 | Approved | uploaded, not placed |
| env-toy-dwarf-alpine-willow-b | 78080749263203 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-dwarf-alpine-willow-b-snow | 138952669165463 | Approved | uploaded, not placed |
| env-toy-dwarf-edelweiss-a | 117646258982687 | Approved | uploaded, not placed |
| env-toy-dwarf-frost-birch-a | 79539403897316 | Approved | uploaded, not placed |
| env-toy-dwarf-frost-birch-a-snow | 136678102237424 | Approved | uploaded, not placed |
| env-toy-dwarf-frost-fern-a | 136114330957894 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-dwarf-frost-heather-a | 101944185228524 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-dwarf-frost-heather-b | 125023490349535 | Approved | uploaded, not placed |
| env-toy-dwarf-gentian-a | 128525425140313 | Approved | uploaded, not placed |
| env-toy-dwarf-lichen-patch-a | 112131531990064 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-dwarf-mountain-pine-a | 81623544254250 | Approved | uploaded, not placed |
| env-toy-dwarf-mountain-pine-a-snow | 93009795501826 | Approved | uploaded, not placed |
| env-toy-dwarf-mountain-pine-b | 110546519086846 | Approved | uploaded, not placed |
| env-toy-dwarf-mountain-pine-b-snow | 110407609743758 | Approved | uploaded, not placed |
| env-toy-dwarf-pine-litter-a | 88584771905234 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-dwarf-snow-grass-a | 70369773636855 | Approved | uploaded, not placed |
| env-toy-dwarf-snow-grass-b | 118930746418940 | Approved | uploaded, not placed |
| env-toy-elf-glow-fern-a | 105130925263459 | Approved | uploaded, not placed |
| env-toy-elf-glow-moss-a | 75925140392281 | Approved | uploaded, not placed |
| env-toy-elf-lumen-blossom-tree-a | 72441098333671 | Approved | uploaded, not placed |
| env-toy-elf-lumen-hazel-a | 133025473013378 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-elf-moon-lily-pads-a | 134446683553881 | Approved | uploaded, not placed |
| env-toy-elf-moon-willow-a | 85426799429873 | Approved | uploaded, not placed |
| env-toy-elf-moonbell-a | 125671025172348 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-elf-petal-litter-a | 80463843792668 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-elf-silver-grass-a | 93531981673986 | Approved | uploaded, not placed |
| env-toy-elf-silver-grass-b | 132643968132868 | Approved | uploaded, not placed |
| env-toy-elf-silver-reeds-a | 140423135066804 | Approved | uploaded, not placed |
| env-toy-elf-silver-sapling-a | 115657264402724 | Approved | uploaded, not placed |
| env-toy-elf-silverleaf-tree-a | 98789990278053 | Approved | uploaded, not placed |
| env-toy-elf-silverleaf-tree-b | 107730962017952 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-elf-spirit-lily-a | 82620522859743 | Approved | uploaded, not placed |
| env-toy-elf-starberry-bush-a | 126450030871312 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-elf-starberry-bush-b | 111978574541171 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-elf-starflower-a | 75111508065997 | Approved | uploaded, not placed |
| env-toy-fern-a | 108099477484943 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-fern-b | 104422984735163 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-foxglove-a | 93390789037988 | Approved | uploaded, not placed |
| env-toy-fruit-tree-a | 116583098691263 | Approved | uploaded, not placed |
| env-toy-hazel-a | 133026740159167 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-hazel-b | 74937690252450 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-holly-a | 71258404560303 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-holly-b | 115352364684263 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-lavender-a | 124265620634362 | Approved | uploaded, not placed |
| env-toy-leaf-litter-a | 113065586888588 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-leaf-litter-b | 125050742075266 | Approved | uploaded, not placed |
| env-toy-lily-pads-a | 76481261323476 | Approved | uploaded, not placed |
| env-toy-moss-patch-a | 91367354310692 | Approved | placed in the unpublished Vier Reiche draft, not playtested |
| env-toy-poppy-a | 133943948800769 | Approved | uploaded, not placed |
| env-toy-reeds-a | 135073839870093 | Approved | uploaded, not placed |
| env-toy-rock-boulder-a | 81686797221258 | Approved | uploaded, not placed |
| env-toy-rock-outcrop-a | 97100721619286 | Approved | uploaded, not placed |
| env-toy-rock-standing-a | 92809241078546 | Approved | uploaded, not placed |
| env-toy-rock-stepping-a | 82973277868611 | Approved | uploaded, not placed |
| env-toy-sunflower-a | 136483637602157 | Approved | uploaded, not placed |
| env-toy-tall-grass-a | 95382416520857 | Approved | uploaded, not placed |
| env-toy-wildmix-a | 91637030121706 | Approved | uploaded, not placed |
| env-toy-wildmix-b | 92435161424957 | Approved | uploaded, not placed |
| env-toy-willow-a | 92670139865077 | Approved | uploaded, not placed |

## New tree set (env-toy-*, uploaded 2026-12-29)

30 toy trees (broadleaf and conifer, small, medium, large, five seasons; see `docs/TOY-VEGETATION-REPLACEMENTS.md`, section "New tree set") uploaded with the owner's approval, moderation `Approved`, test place only. Not placed in a game place and not checked in Studio by this session: size, colours and collision are unverified; owner review of the look pending. Imports grey until `MeshPart.Color` = white; set `Anchored` = true. The source of the ids is `tools/gen/toy_upload_records.py` (TREES).

| name | assetId | moderation | status |
|---|---|---|---|
| env-toy-broadleaf-small-summer | 117646703447961 | Approved | uploaded, not placed |
| env-toy-broadleaf-small-spring | 118568242567718 | Approved | uploaded, not placed |
| env-toy-broadleaf-small-autumn | 114425171866629 | Approved | uploaded, not placed |
| env-toy-broadleaf-small-snow | 118236776007518 | Approved | uploaded, not placed |
| env-toy-broadleaf-small-burnt | 128374277707741 | Approved | uploaded, not placed |
| env-toy-broadleaf-medium-summer | 92840385172876 | Approved | uploaded, not placed |
| env-toy-broadleaf-medium-spring | 106163257698803 | Approved | uploaded, not placed |
| env-toy-broadleaf-medium-autumn | 73657250449639 | Approved | uploaded, not placed |
| env-toy-broadleaf-medium-snow | 122096183260288 | Approved | uploaded, not placed |
| env-toy-broadleaf-medium-burnt | 123458378188426 | Approved | uploaded, not placed |
| env-toy-broadleaf-large-summer | 109101832934232 | Approved | uploaded, not placed |
| env-toy-broadleaf-large-spring | 119843834202508 | Approved | uploaded, not placed |
| env-toy-broadleaf-large-autumn | 138744011810306 | Approved | uploaded, not placed |
| env-toy-broadleaf-large-snow | 82497250608285 | Approved | uploaded, not placed |
| env-toy-broadleaf-large-burnt | 117205901877070 | Approved | uploaded, not placed |
| env-toy-conifer-small-summer | 129378339947176 | Approved | uploaded, not placed |
| env-toy-conifer-small-spring | 125127149288527 | Approved | uploaded, not placed |
| env-toy-conifer-small-autumn | 80530226189041 | Approved | uploaded, not placed |
| env-toy-conifer-small-snow | 107197374636731 | Approved | uploaded, not placed |
| env-toy-conifer-small-burnt | 104527902152663 | Approved | uploaded, not placed |
| env-toy-conifer-medium-summer | 139392688595491 | Approved | uploaded, not placed |
| env-toy-conifer-medium-spring | 84578152339192 | Approved | uploaded, not placed |
| env-toy-conifer-medium-autumn | 129399075695046 | Approved | uploaded, not placed |
| env-toy-conifer-medium-snow | 78281215813676 | Approved | uploaded, not placed |
| env-toy-conifer-medium-burnt | 72352015421035 | Approved | uploaded, not placed |
| env-toy-conifer-large-summer | 121777590513324 | Approved | uploaded, not placed |
| env-toy-conifer-large-spring | 83171990763864 | Approved | uploaded, not placed |
| env-toy-conifer-large-autumn | 119742932762735 | Approved | uploaded, not placed |
| env-toy-conifer-large-snow | 123427803701903 | Approved | uploaded, not placed |
| env-toy-conifer-large-burnt | 94699245236990 | Approved | uploaded, not placed |
