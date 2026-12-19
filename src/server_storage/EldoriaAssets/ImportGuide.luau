--[=[
ELDORIA — VISUAL ASSET INTAKE

Art direction: sculpted bevels, matte painted textures, readable silhouettes and large material zones. Use the supplied hero roster as the comparison board.
Human: chestnut sweep, sapphire scarf and lion tabard, blue steel and warm brass.
Elf: slender shoulders, long silver hair, pointed ears, forest green cloth, leaf gold, bow and quiver.
Dwarf: short broad frame, braided copper beard, dark plate with wide brass trim, forge hammer.
Orc: broad olive-green frame, lower tusks, black topknot, dark iron, fur mantle and chipped axe.
Wolf: low shoulders, slate-gray dorsal coat, pale ruff, four separated paws. Goblin: compact silhouette, broad pointed ears, ochre and burgundy scavenged clothing.

1. For a Meshy or Tripo export, clean up UVs and topology in Blender. Keep hair, face accessories, clothing, armor and weapons as separate objects. Bake painted color to UV textures; pack a small shared atlas where practical. Export an FBX per body, accessory, weapon or creature with applied scale and consistent neutral pose; keep source textures alongside the FBX. Confirm facing and scale in Studio's Importer. Start with a 1K color atlas and measure triangles and draw calls in a representative crowd before increasing detail.
2. Stage every import under Candidates and capture front, side and three-quarter views at the same camera distance and lighting. Review body and facial silhouette, palette, materials and clipping against the boards.
3. For body models use Avatar Setup, R15, and keep the standard body attachments. Verify all body segments, joint range and deforming shoulders, hips and knees before creating the body HumanoidDescription. Put the description under Bodies keyed by Human, Elf, Dwarf or Orc. Use Accessory Fitting Tool for rigid attachments and caged layered clothing, and check fit on all four bodies. Place ready Accessory objects in the matching folders, one asset per ID.
4. Save weapon templates in Weapons as a Tool named after its ItemData key with a textured Handle MeshPart and authored Tool.Grip. For the iron sword use IronSword. Keep gameplay damage and harvest stats in ItemData. Test equip, swing, unequip, and visibility from a second client.
5. For creature variants use a Model named Type_Variant or Type_Default, a HumanoidRootPart and Humanoid with Animator. Wire a quadruped skeleton or R15 humanoid as appropriate; no anchored physical parts. Use authored collision geometry and keep render meshes non-colliding. Set SpawnHeight if the foot plane needs correction. Author idle, locomotion, and actions in Animation Editor and configure playback for the intended rig. Review foot contact and turns. Enemy AI, loot and health remain in EldoriaServer.
6. Approve only after inspection, motion and collision checks, and a two-client test with several active creatures and mixed equipped players. Mark the template ReviewStatus=Approved to activate it. Never approve a static mesh as an animated creature or treat a legacy prototype as a release asset.
]=]
return true
