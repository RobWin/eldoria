# Environment slice asset catalog (candidates)

Source: `assets/source/eldoria-environment-library.blend` (Blender 5.3.1, metric, 1 unit = 1 m). Imported 2026-12-20 from the owner's local Codex/Blender session of 2026-12-19; original catalog text and previews stay outside the repository. The 46 FBX files are the author’s original exports and live in the ignored folder `assets/export/roblox/` (public repository, no generated output in Git). The SHA-256 column identifies exactly those files. `tools/export-roblox-fbx.py` re-creates them reproducibly (same 46 names; bytes differ slightly because texture paths are no longer embedded).

## Provenance and rights (ASSET-PIPELINE.md / SECURITY-AND-LICENSING.md fields)

| Field | Value |
| --- | --- |
| Creator / source | Eldoria project owner; AI-assisted procedural modelling in Blender (Codex session 2026-12-19). No third-party assets, textures or references known |
| License / scope | First-party, Eldoria Source-Available License. Ownership chain of AI-assisted content is **not yet legally reviewed**; no commercial release before that review |
| Owner account/group | Not recorded. Fill in before any Roblox upload |
| Rig / textures | None. No rigs, no image textures (128 flat-colour materials, nothing packed or linked) |
| Budget | 13,120 triangles for all 46 assets, largest single asset 1,492 (wheat patch). Mobile budgets are still TBD |
| Collision | No collision proxies; must be authored and checked in Studio |
| Approval status | **Candidate**. Not approved. Studio import, scale, pivot, materials, collision and weapon attachments are unverified |

Audit of the .blend (headless, on the copy): no embedded scripts, no packed images, no linked libraries; 46 `ROOT | <name>` collections.

## Using the models in Roblox Studio (test place only)

1. Re-create or copy the FBX files into `assets/export/roblox/` (see above) and open a **disposable** place, never `Eldoria-original.rbxl`.
2. Studio 3D Importer: select the FBX files, set **Mesh Scale Unit = Meter**, keep each file as one Model, leave the import in a `Candidates` folder.
3. Check dimensions against Blender (1 stud is about 0.28 m in Blender terms, so verify visually next to a character), pivot (ground point for environment, grip for weapons), material colours, anchoring and a simple collision (Box or Hull, never Default for large modules).
4. Weapons: add Tool.Grip and a Handle MeshPart before use; names must follow the `ItemData` keys.
5. Uploading creates persistent Roblox assets that are subject to moderation. It needs the owner’s explicit approval and the owner account or group above. Record each asset ID in this catalog afterwards.

## Assets

| ID | Asset | Intended use | FBX | Triangles | SHA-256 |
| --- | --- | --- | --- | ---: | --- |
| ENV-001 | Greenvale meadow tile | Startregion, Bodenmodul | `Greenvale_meadow_tile.fbx` | 192 | `a475a60dcfc8e5853c60de6cf2472b18c9bb21e7c94c54663f79e0a86c98cf42` |
| ENV-002 | Ironpeak snow and scree tile | Bergregion, Bodenmodul | `Ironpeak_snow_and_scree_tile.fbx` | 192 | `f4ff9796408dbf7e354a8e3908ecdb515ba639a0116e617fd919ef5556a2956c` |
| ENV-003 | Shadowmarsh bog tile | Sumpfregion, Bodenmodul | `Shadowmarsh_bog_tile.fbx` | 192 | `131432d7240c4bfa41c3d994a129afde9e6b12b1eab69d772ba623ed178790b3` |
| ENV-004 | Ashlands basalt tile | Vulkanregion, Bodenmodul | `Ashlands_basalt_tile.fbx` | 192 | `f0de3dd4fb80229a5fae4e19c54d2de3f6bc6effba4ce361583c957b52d16382` |
| ENV-005 | Greenvale broadleaf oak | Waldsilhouette, Deckung | `Greenvale_broadleaf_oak.fbx` | 472 | `19308ba20bdc1c1ce5870ea9e242a2d011749bea66a38fabff6393015db8c32b` |
| ENV-006 | River stone bridge | Wegführung und Querung | `River_stone_bridge.fbx` | 168 | `029da538bd6554535672d4e2edcd4322c7df9faac583357c8a7842657b982190` |
| ENV-007 | Fortified oak gatehouse | Festungseingang | `Fortified_oak_gatehouse.fbx` | 344 | `c2818d4d2c9885c837e8a00676e5b01ef52c67886422603a70415e24a44822e1` |
| ENV-008 | Round watchtower | Burg- und Außenpostenmodul | `Round_watchtower.fbx` | 432 | `3536ffd35e045faa740d0acf7eb7855647700cc30d3b521e739ddc80fbfe77a2` |
| ENV-009 | Castle curtain wall | Burgmauer, modular erweiterbar | `Castle_curtain_wall.fbx` | 120 | `4d4b117740fbb5a618b835dd79c424dfbee1fec53caccecce3a64bc3183c3c68` |
| ENV-010 | Greenvale timber cottage | Dorfgebäude | `Greenvale_timber_cottage.fbx` | 292 | `1909220c0f305e39922f6e027422da8373b8af239ac8276477c7082c3858998a` |
| ENV-011 | Overgrown ruin arch | Erkundungsziel | `Overgrown_ruin_arch.fbx` | 164 | `38463233ca2053a5169b265d235f4f194b0c421463784f1594149c8f8fc20fa7` |
| ENV-012 | Ancient rune shrine | Entdeckung/Interaktion | `Ancient_rune_shrine.fbx` | 188 | `055a299cb8d086f94a8614e579b1dcbbf73fef853670f7f899592578730a36e9` |
| ENV-013 | Ironpeak mine entrance | Ressourcenzugang | `Ironpeak_mine_entrance.fbx` | 216 | `32b1ce4a378321b2f39edf1d6951fed4a978ef7fa26c45607d2648a44d1a5df9` |
| ENV-014 | Treasure chest | Loot-Container | `Treasure_chest.fbx` | 100 | `8c09867d300c897097e31228caa833f64d365d42ed1e078823954552815b8583` |
| ENV-015 | Ore and crystal vein | sammelbare Ressource | `Ore_and_crystal_vein.fbx` | 240 | `2d8d881f4dd17ef6b6bb42cbbbc1e6202769f8cd137454a318f6bc080c9013d4` |
| ENV-016 | Moonbloom healing herb | sammelbare Ressource | `Moonbloom_healing_herb.fbx` | 540 | `82d6253b2ed2f6a3ff48d2dcce1068bb831e4c52f219a0c839c30aa83dee8839` |
| ENV-017 | Village stone well | Dorfprop/Interaktion | `Village_stone_well.fbx` | 172 | `2d21d52b4bb8e50d7154d6051546ac87f1220afda5a5005a4f6b3e5c1a478c80` |
| ENV-018 | Castle wall corner | modularer Burg-Eckanschluss | `Castle_wall_corner.fbx` | 144 | `b69167ccc17726d5f10e476bde5e82c479498c1c27844adcd9bb5b672032dd1e` |
| ENV-019 | Castle wall end cap | modularer Mauerabschluss | `Castle_wall_end_cap.fbx` | 108 | `cc2ad1024e1cf55f4b57bb435477967df9e426d444f9a4e70f8e6fdfb16d8db8` |
| ENV-020 | Castle stair flight | Höhenwechsel in Burg/Innenhof | `Castle_stair_flight.fbx` | 192 | `7625e9781746304b6b5b0b950635246ebdf3d5ad1eafe8f9e04dfa03cd307ff7` |
| ENV-021 | Forest path bend | modularer Waldweg | `Forest_path_bend.fbx` | 140 | `a2d0c895a8652803d7fbdadb282dd2e02b48b1a67aa8ae912cc75413dab87630` |
| ENV-022 | Greenvale cliff ledge | Klippe und begehbare Kante | `Greenvale_cliff_ledge.fbx` | 232 | `8b7b910c7bb93475e8aa3dac5ea260fdd53197c31546335026633ff6a6cb179b` |
| ENV-023 | Village split rail fence | Dorf- und Feldbegrenzung | `Village_split_rail_fence.fbx` | 162 | `ca02659822ce11442af70f852bf5c85acd8432f8fed07d2e1311e6943798fe13` |
| ENV-024 | Greenvale red barn | Landwirtschaftsgebäude | `Greenvale_red_barn.fbx` | 196 | `cdbba7b4c10e8a7c5ded4e754da0e0e9d5f1780982945e2a481c27a76b4ebd50` |
| ENV-025 | Harvestable wheat patch | Feld-/Sammelobjekt | `Harvestable_wheat_patch.fbx` | 1492 | `eee368bf7d319b14c2d68b85f704f9afbab57a11abb80742018bfe6c039f8df9` |
| ENV-026 | Barrels and trade crate | Dorf- und Lootdekoration | `Barrels_and_trade_crate.fbx` | 336 | `11cf42833b877b026d40dea8a590751e624376b164b614e6279553462975518b` |
| ENV-027 | Handcart transport prop | Dorf-/Beuteprop | `Handcart_transport_prop.fbx` | 460 | `3dcad2cc0bd5435f97d4c0d10482bd788690bb8f80eaa5a0ae7f837ba075b67a` |
| ENV-028 | Crafting workbench | Crafting-Interaktion | `Crafting_workbench.fbx` | 144 | `54d60bc7ed590be9f607961e0c27ea1c44393efca0cfd30659e389e8a0001ddd` |
| ENV-029 | Dwarven blacksmith anvil | Schmiede-Interaktion | `Dwarven_blacksmith_anvil.fbx` | 88 | `86e9fd257ab9795bf0c75b8d747cb8af06fca638d7390715ab0821c7c0485dd1` |
| ENV-030 | Village lantern post | Beleuchtungsprop | `Village_lantern_post.fbx` | 146 | `36eb5802745a47a84b43979e602dcea34da255959f41d3a40d3e60dd09bd3299` |
| ENV-031 | Campfire cooking station | Lagerfeuer/Kochen | `Campfire_cooking_station.fbx` | 408 | `6acb6d66fe4967bff981ab9dace090754de6e26864672d605de426a67794d995` |
| ENV-032 | Alchemy cauldron | Alchemie/Crafting | `Alchemy_cauldron.fbx` | 144 | `5eb243d6d001279064997e3a279f1b7dba2c62e8041494a8aff17acd5961a3a1` |
| ENV-033 | Harvested oak stump | Ressourcenzustand nach Ernte | `Harvested_oak_stump.fbx` | 172 | `9ab1965fee2ca95f1607b439430b9fcbe2007bdb73582479cfee3a6e396ccd54` |
| ENV-034 | Forgotten knight statue | Ruinen-/Questdekoration | `Forgotten_knight_statue.fbx` | 260 | `dbeb2d7a7025447fe56e0f08da087d2d659c7400576c8e0db4a8a74618b904e3` |
| ENV-035 | Abandoned broken wagon | Erkundungs-/Lootdekoration | `Abandoned_broken_wagon.fbx` | 104 | `862945f6fe1adaa7ce40a06d62f01d900aed83f147ce7d856f20f64cb3b37807` |
| GEAR-001 | Human longsword | ausrüstbare Nahkampfwaffe | `Human_longsword.fbx` | 80 | `ef0d77371b72832526b07d0593784aabd08ee2b7f5c237a6da17823a4a751e5b` |
| GEAR-002 | Elven yew recurve bow | ausrüstbare Fernkampfwaffe | `Elven_yew_recurve_bow.fbx` | 236 | `38ff54b09650b3dae682400e9a75181bc04654761622c0f8db377bbf1869f331` |
| GEAR-003 | Dwarven rune warhammer | Zwergenwaffe, Runenakzent | `Dwarven_rune_warhammer.fbx` | 316 | `43df092285e7352ff3af8fd92f0ee3e648865a71908ba64a43edb32ff0f6b86b` |
| GEAR-004 | Orc iron cleaver | Orkwaffe, breite Klinge | `Orc_iron_cleaver.fbx` | 172 | `50f200c070f12f3154f07ecf1f80584d66e044ed8ed7203a089a1bc0473d36a3` |
| GEAR-005 | Human heraldic round shield | Schild, Hand-/Arm-Attachment | `Human_heraldic_round_shield.fbx` | 608 | `f27e269bf38e72600f7eaa0841430a66b24b0ac8e1b15ec6dadf6df40e1c2d1c` |
| GEAR-006 | Human hunting crossbow | Fernkampfwaffe mit Bolzen | `Human_hunting_crossbow.fbx` | 252 | `877964a4b2cd5f82c816d449e3cb72b60dace70ba7c50df4924db352bfc67d9e` |
| GEAR-007 | Arcane amethyst staff | Magiewaffe/Fokus | `Arcane_amethyst_staff.fbx` | 692 | `6884ecd77bea28e4553feff6df50f7be37278d262018f7cbeaab52206d926485` |
| GEAR-008 | Paired elven daggers | dual wield Nahkampf | `Paired_elven_daggers.fbx` | 80 | `3368f599ba1ba75e08d756de52c32a29b3947eb08ebc70e93d6b56240ced02fc` |
| ITEM-001 | Minor healing potion | Verbrauchsgegenstand | `Minor_healing_potion.fbx` | 460 | `5e2a7e8622dccb15c8590c09d7986d2931b4bb7718eda218e8aa6692d4357d50` |
| ITEM-002 | Silver moonstone amulet | sammelbares/accessory Artefakt | `Silver_moonstone_amulet.fbx` | 1032 | `c41e390b868514af41160ec505ac16d651d330483737f0042218debd67cafe66` |
| ITEM-003 | Wilderness ration bundle | Nahrung/Loot | `Wilderness_ration_bundle.fbx` | 48 | `3a06083d699addae169a74dd2cc0561ee40996a71956d3b12907f4b551613534` |

Weapons and items use a grip/centre origin; Roblox Tool.Grip and attachment offsets still need Studio fitting. Weapon names do not yet match `ItemData` keys. Stage imports under Candidates as described in `src/server_storage/EldoriaAssets/ImportGuide.luau`; never mark them Approved before inspection.
