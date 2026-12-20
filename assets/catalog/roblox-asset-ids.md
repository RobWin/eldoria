# Roblox asset catalog (character kits and Orc body trial)

Mesh assets uploaded 2026-12-20 under the owner's own account via the Studio 3D Importer
(preset `Eldoria-CM`, creator "Ich"). Source: Blender generators in `tools/gen/characters/`
and `assets/source/`. Uploads are permanent and moderated; no moderation result is recorded
here yet. Review status in Studio: `Approved` means "usable in the playtest", not production
quality.

- **Kit pieces** (Human "Krieger" and the other sets, Elf, Dwarf, Orc): MeshId of the Accessory
  `Handle` in `ServerStorage.EldoriaAssets.<folder>`.
- **Orc body (draft)**: MeshId of the MeshParts in `ServerStorage.EldoriaAssets.BodyMeshes.Orc`,
  coloured with the fixed vertex-colour exporter. A first grey upload of the same 15 parts
  also exists on the account and is unused (ids not recorded).
- **Known issue:** the 43 Elf/Dwarf/Orc and 31 Human kit meshes were exported with the old
  double-encoded vertex colours (too light). Re-export and re-upload is pending; these ids will
  change then. See `docs/CHARACTER-PIPELINE.md`.
- Studio-side backup of the templates: `assets/studio/eldoria-assets.rbxm` (when present).

| Studio path | MeshId | Sets / role |
|---|---|---|
| Accessories/BeltPouch_Mage | `rbxassetid://137181887692433` | Magier |
| Accessories/Belt | `rbxassetid://121744443333212` | Krieger,Waldlaeufer |
| Accessories/Dwarf_Goggles | `rbxassetid://123936007351205` | Eisenwaechter |
| Accessories/Elf_Belt | `rbxassetid://102992791878219` | Silberwacht |
| Accessories/Elf_Circlet | `rbxassetid://101696963430127` | Silberwacht |
| Accessories/Elf_Quiver | `rbxassetid://79741510860487` | Silberwacht |
| Accessories/Goggles_Smith | `rbxassetid://105644529460983` | Schmied |
| Accessories/Orc_FurCollar | `rbxassetid://110428645784585` | Aschenkrieger |
| Accessories/Quiver | `rbxassetid://120122442949838` | Waldlaeufer |
| Accessories/ToolBelt_Builder | `rbxassetid://100353861313321` | Baumeister |
| Armor/Boot_L | `rbxassetid://79755793068567` | Krieger |
| Armor/Boot_R | `rbxassetid://76065837060589` | Krieger |
| Armor/Bracer_L | `rbxassetid://74609079885345` | Krieger |
| Armor/Bracer_R | `rbxassetid://87739111731939` | Krieger |
| Armor/ChestPlate | `rbxassetid://119759786049139` | Krieger |
| Armor/Dwarf_Boot_L | `rbxassetid://74860911142866` | Eisenwaechter |
| Armor/Dwarf_Boot_R | `rbxassetid://106533522927741` | Eisenwaechter |
| Armor/Dwarf_Bracer_L | `rbxassetid://119058539552964` | Eisenwaechter |
| Armor/Dwarf_Bracer_R | `rbxassetid://104598400495591` | Eisenwaechter |
| Armor/Dwarf_Chestplate | `rbxassetid://108774905310903` | Eisenwaechter |
| Armor/Dwarf_Pauldron_L | `rbxassetid://123539883107234` | Eisenwaechter |
| Armor/Dwarf_Pauldron_R | `rbxassetid://135253561428500` | Eisenwaechter |
| Armor/Elf_Boot_L | `rbxassetid://90651148177765` | Silberwacht |
| Armor/Elf_Boot_R | `rbxassetid://131145445458097` | Silberwacht |
| Armor/Elf_Bracer_L | `rbxassetid://116462976287225` | Silberwacht |
| Armor/Elf_Bracer_R | `rbxassetid://133506569751154` | Silberwacht |
| Armor/Elf_Pauldron_L | `rbxassetid://97652436684250` | Silberwacht |
| Armor/Elf_Pauldron_R | `rbxassetid://138887408194609` | Silberwacht |
| Armor/Orc_Boot_L | `rbxassetid://106030146873374` | Aschenkrieger |
| Armor/Orc_Boot_R | `rbxassetid://79273933102250` | Aschenkrieger |
| Armor/Orc_Bracer_L | `rbxassetid://118249044498631` | Aschenkrieger |
| Armor/Orc_Bracer_R | `rbxassetid://129213110348599` | Aschenkrieger |
| Armor/Orc_FurPauldron_L | `rbxassetid://88902182498951` | Aschenkrieger |
| Armor/Orc_FurPauldron_R | `rbxassetid://137693955605403` | Aschenkrieger |
| Armor/Orc_IronPauldron | `rbxassetid://101471678005688` | Aschenkrieger |
| Armor/ShoulderPlate_L | `rbxassetid://72817793473110` | Krieger |
| Armor/ShoulderPlate_R | `rbxassetid://73565452161903` | Krieger |
| Armor/Tassets | `rbxassetid://78467302280492` | Krieger |
| BodyMeshes/Orc/Head | `rbxassetid://106047546107722` | Orc body (draft) |
| BodyMeshes/Orc/LeftFoot | `rbxassetid://124347056910409` | Orc body (draft) |
| BodyMeshes/Orc/LeftHand | `rbxassetid://92022718923542` | Orc body (draft) |
| BodyMeshes/Orc/LeftLowerArm | `rbxassetid://114834016786696` | Orc body (draft) |
| BodyMeshes/Orc/LeftLowerLeg | `rbxassetid://116283990767599` | Orc body (draft) |
| BodyMeshes/Orc/LeftUpperArm | `rbxassetid://81659691993014` | Orc body (draft) |
| BodyMeshes/Orc/LeftUpperLeg | `rbxassetid://114355888998938` | Orc body (draft) |
| BodyMeshes/Orc/LowerTorso | `rbxassetid://73049216488770` | Orc body (draft) |
| BodyMeshes/Orc/RightFoot | `rbxassetid://93742765222189` | Orc body (draft) |
| BodyMeshes/Orc/RightHand | `rbxassetid://81394397251548` | Orc body (draft) |
| BodyMeshes/Orc/RightLowerArm | `rbxassetid://77286940749392` | Orc body (draft) |
| BodyMeshes/Orc/RightLowerLeg | `rbxassetid://78846647129512` | Orc body (draft) |
| BodyMeshes/Orc/RightUpperArm | `rbxassetid://115420251362110` | Orc body (draft) |
| BodyMeshes/Orc/RightUpperLeg | `rbxassetid://112050645397484` | Orc body (draft) |
| BodyMeshes/Orc/UpperTorso | `rbxassetid://82054028826244` | Orc body (draft) |
| Clothing/Apron_Smith | `rbxassetid://95642359087061` | Schmied |
| Clothing/BootLeather_L | `rbxassetid://101730325418182` | Waldlaeufer,Schmied,Baumeister |
| Clothing/BootLeather_R | `rbxassetid://123155293274585` | Waldlaeufer,Schmied,Baumeister |
| Clothing/BracerLeather_L | `rbxassetid://100049097446521` | Waldlaeufer,Schmied,Baumeister |
| Clothing/BracerLeather_R | `rbxassetid://111151669610620` | Waldlaeufer,Schmied,Baumeister |
| Clothing/Cap_Builder | `rbxassetid://124793742406197` | Baumeister |
| Clothing/Cape | `rbxassetid://92762982899707` | Krieger,Magier |
| Clothing/Dwarf_Apron | `rbxassetid://109857160185627` | Eisenwaechter |
| Clothing/Dwarf_Belt | `rbxassetid://132480547701889` | Eisenwaechter |
| Clothing/Elf_Cloak | `rbxassetid://85485209724226` | Silberwacht |
| Clothing/Elf_Mantle | `rbxassetid://132984814822351` | Silberwacht |
| Clothing/Elf_Tunic | `rbxassetid://128826710204417` | Silberwacht |
| Clothing/Hat_Mage | `rbxassetid://81130754513402` | Magier |
| Clothing/Hood_Ranger | `rbxassetid://114009806991618` | Waldlaeufer |
| Clothing/Jerkin_Leather | `rbxassetid://113921991513535` | Waldlaeufer,Baumeister |
| Clothing/Mantle_Ranger | `rbxassetid://104554299686017` | Waldlaeufer |
| Clothing/Orc_Belt | `rbxassetid://80144582787720` | Aschenkrieger |
| Clothing/Orc_WarHarness | `rbxassetid://136962419669357` | Aschenkrieger |
| Clothing/Orc_WarKilt | `rbxassetid://113749881562781` | Aschenkrieger |
| Clothing/Robe_Mage | `rbxassetid://123844820134873` | Magier |
| Clothing/Scarf | `rbxassetid://79663141559638` | Krieger |
| Clothing/Tabard | `rbxassetid://98631528122356` | Krieger |
| Faces/Brows_Stern | `rbxassetid://112352011434968` | Krieger,Waldlaeufer,Schmied |
| Faces/Dwarf_BeardBraid_L | `rbxassetid://76488620579380` | Eisenwaechter |
| Faces/Dwarf_BeardBraid_R | `rbxassetid://115965589658735` | Eisenwaechter |
| Faces/Dwarf_Beard | `rbxassetid://90000398017027` | Eisenwaechter |
| Faces/Elf_Ears | `rbxassetid://106832389604007` | Silberwacht |
| Faces/Orc_BrowRidge | `rbxassetid://98271860232383` | Aschenkrieger |
| Faces/Orc_Tusks | `rbxassetid://134849594186816` | Aschenkrieger |
| Hair/Dwarf_Helmet | `rbxassetid://97642386299530` | Eisenwaechter |
| Hair/Elf_Hair_Long | `rbxassetid://93300977558977` | Silberwacht |
| Hair/Hair_Braid | `rbxassetid://117009238753570` | Magier,Baumeister |
| Hair/Hair_Short | `rbxassetid://111102793652693` | Schmied |
| Hair/Hair_Swept | `rbxassetid://98439309745882` | Krieger |
| Hair/Orc_Braid | `rbxassetid://85350917185162` | Aschenkrieger |
| Hair/Orc_Topknot | `rbxassetid://116577392148780` | Aschenkrieger |
