# RobelioR rock successor Roblox asset ids

Uploaded 2026-12-29 from `assets/export/robelior-rock-successors/` (visual GLBs), assetType Model, creator user id 12232298137. Status: hochgeladen, nicht platziert. Not placed in any place, not walk-tested. The collision GLBs are not uploaded. Moderation states as returned by Open Cloud on the day of the upload.

Only ENV-789 was load-checked in Studio; the other 43 assets were not loaded or measured.

| Model | Name | Visual asset ID | Moderation | Collision | Load check |
|---|---|---|---|---|---|
| ENV-770 | Robelior basalt column bundle | 98198404978229 | Approved | collision GLB not uploaded | no |
| ENV-771 | Robelior standing stone grey | 95153374056913 | Approved | collision GLB not uploaded | no |
| ENV-772 | Robelior standing stone basalt | 106254009482030 | Approved | collision GLB not uploaded | no |
| ENV-773 | Robelior low cliff wall | 108403095488021 | Approved | collision GLB not uploaded | no |
| ENV-774 | Robelior low cliff end left | 104885028824149 | Approved | collision GLB not uploaded | no |
| ENV-775 | Robelior low cliff end right | 96456265088557 | Approved | collision GLB not uploaded | no |
| ENV-776 | Robelior low cliff corner inner | 139934690602028 | Approved | collision GLB not uploaded | no |
| ENV-777 | Robelior low cliff corner outer | 126609824907807 | Approved | collision GLB not uploaded | no |
| ENV-778 | Robelior low cliff wall B | 117756317148146 | Approved | collision GLB not uploaded | no |
| ENV-779 | Robelior low cliff wall short | 128316140472528 | Approved | collision GLB not uploaded | no |
| ENV-780 | Robelior low cliff wall snow | 100646052333987 | Approved | collision GLB not uploaded | no |
| ENV-781 | Robelior low cliff end left snow | 127270208444892 | Approved | collision GLB not uploaded | no |
| ENV-782 | Robelior low cliff end right snow | 136063349257190 | Approved | collision GLB not uploaded | no |
| ENV-783 | Robelior low cliff corner inner snow | 97293400930914 | Approved | collision GLB not uploaded | no |
| ENV-784 | Robelior low cliff corner outer snow | 119249568645987 | Approved | collision GLB not uploaded | no |
| ENV-785 | Robelior low cliff wall B snow | 101034878380162 | Approved | collision GLB not uploaded | no |
| ENV-786 | Robelior low cliff wall short snow | 95190602157061 | Approved | collision GLB not uploaded | no |
| ENV-787 | Robelior small basalt rocks | 72486613239650 | Approved | collision GLB not uploaded | no |
| ENV-788 | Robelior sulfur vent | 86428034851881 | Approved | collision GLB not uploaded | no |
| ENV-789 | Robelior lava crust hump | 114380313644760 | Approved | collision GLB not uploaded | yes (see Evidence) |
| ENV-790 | Robelior small snow rock | 126570575302122 | Approved | collision GLB not uploaded | no |
| ENV-791 | Robelior boulder | 105676022400183 | Approved | collision GLB not uploaded | no |
| ENV-792 | Robelior rock chunk | 138953770791608 | Approved | collision GLB not uploaded | no |
| ENV-793 | Robelior small rock group | 134448022185951 | Approved | collision GLB not uploaded | no |
| ENV-794 | Robelior rock outcrop | 84026043620461 | Approved | collision GLB not uploaded | no |
| ENV-795 | Robelior stepping stones | 97330553804094 | Approved | collision GLB not uploaded | no |
| ENV-796 | Robelior pebbles | 134520946271502 | Approved | collision GLB not uploaded | no |
| ENV-797 | Robelior ember crust small | 70404214605119 | Approved | collision GLB not uploaded | no |
| ENV-798 | Robelior ember crust large | 128682572923626 | Approved | collision GLB not uploaded | no |
| ENV-799 | Robelior basalt peaks | 102961350880486 | Approved | collision GLB not uploaded | no |
| ENV-800 | Robelior obsidian peaks | 110491010203274 | Approved | collision GLB not uploaded | no |
| ENV-801 | Robelior rock needle base | 109491047710172 | Approved | collision GLB not uploaded | no |
| ENV-802 | Robelior rock needle shaft | 100849795584452 | Approved | collision GLB not uploaded | no |
| ENV-803 | Robelior rock needle top | 137124531737397 | Approved | collision GLB not uploaded | no |
| ENV-804 | Robelior lava tee | 81388252592065 | Approved | collision GLB not uploaded | no |
| ENV-805 | Robelior small crystals red a | 85859604959705 | Approved | collision GLB not uploaded | no |
| ENV-806 | Robelior small crystals red b | 132447526863990 | Approved | collision GLB not uploaded | no |
| ENV-807 | Robelior small crystals red c | 99755657051688 | Approved | collision GLB not uploaded | no |
| ENV-808 | Robelior small crystals ice a | 72354705702954 | Approved | collision GLB not uploaded | no |
| ENV-809 | Robelior small crystals ice b | 129166295447556 | Approved | collision GLB not uploaded | no |
| ENV-810 | Robelior small crystals ember | 73676099521416 | Approved | collision GLB not uploaded | no |
| ENV-811 | Robelior rock brow a | 86678689721166 | Approved | collision GLB not uploaded | no |
| ENV-812 | Robelior rock brow b | 109212707747795 | Approved | collision GLB not uploaded | no |
| ENV-813 | Robelior postern cliff | 94317053748516 | Approved | collision GLB not uploaded | no |

## Evidence (ENV-789 only)

2026-12-29, unpublished Baseplate template (nothing saved), `InsertService:LoadAsset(114380313644760)`, screenshot reviewed by the uploading agent:

- two MeshParts, `Robelior lava crust hump | Rock.002` and `Robelior lava crust hump | Lava_Neon.002` (the names end in the Blender mesh suffix, so match `_Neon` as a substring);
- combined size 22.5 x 4 x 17 studs, as in the spec;
- parts arrive with the default grey `Color` and material `Plastic`: with `Color` white the vertex colours show, `_Neon` parts need material `Neon`.

## Duplicate

`88365096850180` is a second upload of the same ENV-789 file: the first request returned a transport error but had reached Roblox. It is not used and not listed in the sidecar; the owner can archive it in the Creator Dashboard.
