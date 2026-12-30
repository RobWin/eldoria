--[[
	Eldoria - replaces the old trees of the combined place "Vier Reiche" with the toy trees (env-toy-*)
	(Studio tool, NOT shipped, not mapped in any project file). Edit mode only, no other module needed.

	RUN     Paste this whole file into the command bar / execute-code tool and replace the last line "return M" by the call:
	          return M.dryRun()
	          return M.apply({ sectors = { "humans/Sektor_03_07" } })      a trial
	          return M.apply({ templates = true })                         every saved tree and the client forest
	          return M.dryRun({ villages = true })                         the trees of the villages, then M.apply
	          return M.dryRun({ shrubs = true })                           the bushes, then M.apply; back with M.restore
	          return M.dryRun({ showcase = true })                         the forest of the showcase, likewise
	          return M.dryRun({ floor = true })                            the floor templates of the client forest, likewise
	        or mount it as ServerStorage._VR_Tools.ToyTrees and require it. LoadAsset needs the login of the asset owner.

	  M.dryRun(opts?)  writes and loads nothing -> { ok, trees, marked, counts = { [name] = { [asset] = n } }, clamped,
	                   keptOldWidth, floorCases + floorList, widest (up to 20), tooWide, unmapped + unmappedList,
	                   withoutTrunk, segments = { [realm] = n }, templates = { .. }, sizes in studs }
	  M.apply(opts?)   -> the same, plus changed, changedTemplates, remaining (old trees left in the whole place),
	                   remainingTemplates. Can be run again: what carries Spielzeug = true is skipped, a tree that an
	                   interrupted run left half done is finished from its record.
	  OPTS    sectors    list of "<realm>/Sektor_XX_YY", nil = all
	          templates  true = also ReplicatedStorage.EldoriaForestScatter.Baum_*  (dryRun always reports them)
	          maxTrunk   accepted collider width instead of 20. apply() refuses, and changes nothing, when one is wider.
	          batch      trees between two task.wait(), default 50
	          villages   true = only the trees below workspace.VierReiche, see VILLAGES; not together with sectors, templates
	          shrubs, showcase, floor   true = a run of its own, see below; only batch goes with them
	  M.restore(opts)  { shrubs = true } | { showcase = true } | { floor = true } -> { ok, restored, crowns, crownsLeft }
	                   Takes that pass back; can be run again after an interruption. The tree runs have no restore.
	RESULT  { ok = true, .. } or { ok = false, error = text }. Plain tables, numbers and strings only.

	TREE    Mesh, size, colour and texture change in place. The old height, the middle of the bottom and the yaw stay.
	Asset: family (attribute Familie, else the name), size (the name, else the height), season (VorFarbe, else Color).
	SNOW    only conifers of the dwarves that stand on Snow or Glacier, and the frost birches. Templates stand nowhere.
	TRUNK   The collider follows the trunk proxy of the asset spec and keeps its bottom and its place. It ends PATH_GAP
	studs before the nearest footpath (all realms), but never gets narrower than it was: floorList names those trees.
	No footpaths in one of the realms = error, because then nothing could be kept free.
	RECORD  At each part: ToyVorMesh, ToyVorSize, ToyVorColor, ToyVorCFrame, ToyVorTrunkSize, ToyVorTrunkCFrame (template:
	ToyVorTrunkSize = TrunkHeight, Trunk, Trunk), where needed ToyVorTexture, ToyVorPaint and ToyVorLook = name of the
	SurfaceAppearance in ServerStorage.VR_ToyTreeBackup. The passes with a restore() also keep one part per old mesh in
	ServerStorage.VR_ToyMeshBackup.
	vr_forestscatter (unify, restore) and vr_landscape (repair, grow) leave trees with Spielzeug = true alone.

	VILLAGES  { villages = true } handles the MeshParts "<Name> | MOD mesh" below workspace.VierReiche and nothing else.
	RESULT    also: remaining (villages only, with the skipped trees), untouched and unmappedNames = { [name] = n },
	          extraParts = { [name] = n } (glow1 and the like of a swapped tree, they stay visible), collideMeshes,
	          skippedCollide, blocked, scaled, tilted, keptForBuilding, each with a complete ..List; obstacles.
	COLLIDER  Only the TrunkCollider in a model that holds no other tree. It keeps its old width when the new one would
	          run into a part it did not touch before. A tree without one gets none. A mesh that collides itself loses
	          that (ToyVorCollide) when it has a solid TrunkCollider, else the tree is left alone (skippedCollide).
	BUILDING  If the visible trunk would run into a part that the old trunk did not touch, the tree shrinks to 0.75
	          (ToyVorScale, always recorded); if that does not help the old tree stays (blocked). Parts are compared by
	          their boxes. Plants, rocks, invisible parts without collision and everything that ends less than
	          GROUND_STEP above the foot (paving, floors) do not count.
	TILTED    More than 5 degrees: the full rotation stays, height and foot are measured along the tree.
	SNOW      "(snow)" in the name, or a conifer on Snow or Glacier in any realm.

	SHRUBS    MeshParts below VierReiche_Natur, below VierReiche and in VR_Showcase.village_silberwurzel.Boden, by name:
	          "Holly A | MOD mesh" or the item id "env-veg-holly-a". Old height, foot and yaw stay, collision and query flags
	          are not touched, colour white. One that would grow into a part the old one did not touch gets
	          as narrow as the old one (scaled); below 0.6 the old one stays (blocked). treePass = silver saplings of nature
	          and villages, the tree runs swap them. Dunkelwald_Pflanzen and Ambiente_VierReiche are only counted.
	RESULT    { shrubs, marked, mapped, counts, places, unmapped, unmappedNames, extraParts, onlyCounted, treePass, blocked,
	          scaled, tilted, .. }, apply also changed and remaining.
	SHOWCASE  VR_Showcase.village_silberwurzel.Wald: one slim silverleaf per "Stamm", from its bottom to the top of its
	          highest "Krone". The tallest crown is changed in place, the others go to ServerStorage.VR_ToyCrownBackup. The
	          invisible trunk stays as it is. The visible trunk (8.8 studs at a height of 110) is checked against every built
	          part and against painted paths: smaller, down to 0.6 (scaled), else the old tree stays (blocked).
	          restore() comes before vr_showcase.clear(); a new forest does not know the stored crowns (crownsLeft).
	RESULT    { trees, marked, mapped, surplusCrowns, loneCrowns, withoutCrown, widestTrunk, blocked, scaled, .. }
	FLOOR     The floor plants in ReplicatedStorage.EldoriaForestScatter, sizes and colours as ForestScatterRules.SPECIES.
	          keptOld = templates without a toy asset. vr_forestscatter.bake() makes the same ones.
	Lune test: tests/studio-tools/toytrees.test.luau
]]

local M = {}

local REALMS = { "humans", "elves", "dwarves", "orcs" }
local NATURE = "VierReiche_Natur"
local TEMPLATES = "EldoriaForestScatter"
local BACKUP = "VR_ToyTreeBackup"
local PATH_GAP = 2.5 + 1 -- half a footpath and one stud
local MAX_TRUNK = 20
local LIST = 20 -- entries per list in the report

-- Upload id (assets/catalog/roblox-vegetation-asset-ids.md); height, width, trunk width and trunk height in studs from
-- dimensions and collision.proxies of assets/specs/<name>.json. Only their ratios are used.
local ASSETS = {
	["env-toy-broadleaf-small-summer"] = { 117646703447961, 13, 13.298, 3.72, 4.53 },
	["env-toy-broadleaf-small-spring"] = { 118568242567718, 13.368, 13.298, 3.72, 4.53 },
	["env-toy-broadleaf-small-autumn"] = { 114425171866629, 13, 13.298, 3.72, 4.53 },
	["env-toy-broadleaf-small-snow"] = { 118236776007518, 13, 12.58, 3.72, 4.53 },
	["env-toy-broadleaf-small-burnt"] = { 128374277707741, 13, 11.589, 3.72, 4.53 },
	["env-toy-broadleaf-medium-summer"] = { 92840385172876, 27, 27.62, 7.73, 9.42 },
	["env-toy-broadleaf-medium-spring"] = { 106163257698803, 27.764, 27.62, 7.73, 9.42 },
	["env-toy-broadleaf-medium-autumn"] = { 73657250449639, 27, 27.62, 7.73, 9.42 },
	["env-toy-broadleaf-medium-snow"] = { 122096183260288, 27, 26.127, 7.73, 9.42 },
	["env-toy-broadleaf-medium-burnt"] = { 123458378188426, 27, 24.07, 7.73, 9.42 },
	["env-toy-broadleaf-large-summer"] = { 109101832934232, 38, 38.873, 10.89, 13.26 },
	["env-toy-broadleaf-large-spring"] = { 119843834202508, 39.075, 38.873, 10.89, 13.26 },
	["env-toy-broadleaf-large-autumn"] = { 138744011810306, 38, 38.873, 10.89, 13.26 },
	["env-toy-broadleaf-large-snow"] = { 82497250608285, 38, 36.771, 10.89, 13.26 },
	["env-toy-broadleaf-large-burnt"] = { 117205901877070, 38, 33.877, 10.89, 13.26 },
	["env-toy-conifer-small-summer"] = { 129378339947176, 14, 8.608, 2, 3.1 },
	["env-toy-conifer-small-spring"] = { 125127149288527, 14, 8.744, 2, 3.1 },
	["env-toy-conifer-small-autumn"] = { 80530226189041, 14, 8.608, 2, 3.1 },
	["env-toy-conifer-small-snow"] = { 107197374636731, 14, 8.486, 2, 3.1 },
	["env-toy-conifer-medium-summer"] = { 139392688595491, 26, 15.986, 3.71, 5.76 },
	["env-toy-conifer-medium-spring"] = { 84578152339192, 26, 16.238, 3.71, 5.76 },
	["env-toy-conifer-medium-autumn"] = { 129399075695046, 26, 15.986, 3.71, 5.76 },
	["env-toy-conifer-medium-snow"] = { 78281215813676, 26, 15.76, 3.71, 5.76 },
	["env-toy-conifer-large-summer"] = { 121777590513324, 45, 27.667, 6.43, 9.96 },
	["env-toy-conifer-large-spring"] = { 83171990763864, 45, 28.105, 6.43, 9.96 },
	["env-toy-conifer-large-autumn"] = { 119742932762735, 45, 27.667, 6.43, 9.96 },
	["env-toy-conifer-large-snow"] = { 123427803701903, 45, 27.278, 6.43, 9.96 },
	["env-toy-birch-a"] = { 84451487130879, 28.501, 9.255, 2.2, 18 },
	["env-toy-birch-b"] = { 138551681945130, 19.435, 14.033, 2, 12 },
	["env-toy-elf-silverleaf-tree-a"] = { 98789990278053, 35.727, 29.797, 4.4, 21 },
	["env-toy-elf-silverleaf-tree-b"] = { 107730962017952, 42.598, 17.56, 3.4, 28 },
	-- villages only
	["env-toy-oak-large-a"] = { 102541649472448, 37, 39.008, 10, 26 },
	["env-toy-oak-small-a"] = { 92439538092860, 12.758, 13.542, 3.6, 7 },
	["env-toy-birch-small-a"] = { 115010487769059, 11.131, 5.883, 1.4, 6 },
	["env-toy-spruce-small-a"] = { 89526317735217, 14, 8.869, 2.2, 3 },
	["env-toy-fruit-tree-a"] = { 116583098691263, 13.145, 14.313, 3, 6 },
	["env-toy-willow-a"] = { 92670139865077, 18.527, 22.386, 4.6, 9 },
	["env-toy-elf-moon-willow-a"] = { 85426799429873, 25.801, 32.958, 5.3, 17 },
	["env-toy-elf-lumen-blossom-tree-a"] = { 72441098333671, 19.596, 26.63, 3.6, 12 },
	["env-toy-elf-silver-sapling-a"] = { 115657264402724, 13.369, 9.09, 1.9, 6.4 },
}
local NOMINAL = {
	broadleaf = { { "small", 13 }, { "medium", 27 }, { "large", 38 } },
	conifer = { { "small", 14 }, { "medium", 26 }, { "large", 45 } },
}

-- Shrubs and floor plants: id, height, width as in ASSETS.
local PLANTS = {
	["env-toy-berry-bush-a"] = { 80123631796007, 3.664, 5.852 },
	["env-toy-berry-bush-b"] = { 103906662077666, 3.663, 5.697 },
	["env-toy-bramble-a"] = { 139479816855171, 3.694, 9.783 },
	["env-toy-bramble-b"] = { 79221904586351, 3.52, 10.024 },
	["env-toy-holly-a"] = { 71258404560303, 7.067, 7.782 },
	["env-toy-holly-b"] = { 115352364684263, 5.417, 6.873 },
	["env-toy-hazel-a"] = { 133026740159167, 8.404, 9.34 },
	["env-toy-hazel-b"] = { 74937690252450, 8.629, 9.029 },
	["env-toy-elf-starberry-bush-a"] = { 126450030871312, 5.989, 8.923 },
	["env-toy-elf-starberry-bush-b"] = { 111978574541171, 7.599, 12.055 },
	["env-toy-elf-lumen-hazel-a"] = { 133025473013378, 11.645, 14.314 },
	["env-toy-dwarf-alpine-willow-a"] = { 96387672199073, 5.162, 10.043 },
	["env-toy-dwarf-alpine-willow-a-snow"] = { 119002781496748, 5.162, 10.043 },
	["env-toy-dwarf-alpine-willow-b"] = { 78080749263203, 6.183, 12.454 },
	["env-toy-dwarf-alpine-willow-b-snow"] = { 138952669165463, 6.183, 12.501 },
	["env-toy-bush-a"] = { 75586948956763, 3.447, 5.527 },
	["env-toy-orc-thorn-bush-a"] = { 105049002691466, 3.647, 6.908 },
	["env-toy-leaf-litter-a"] = { 113065586888588, 0.202, 8.829 },
	["env-toy-moss-patch-a"] = { 91367354310692, 0.842, 10.641 },
	["env-toy-fern-a"] = { 108099477484943, 2.464, 7.995 },
	["env-toy-fern-b"] = { 104422984735163, 1.285, 7.288 },
	["env-toy-bluebell-a"] = { 114079701935761, 2.094, 3.576 },
	["env-toy-elf-petal-litter-a"] = { 80463843792668, 0.282, 9.37 },
	["env-toy-elf-moonbell-a"] = { 125671025172348, 2.305, 5.82 },
	["env-toy-dwarf-frost-fern-a"] = { 136114330957894, 2.101, 9.158 },
	["env-toy-dwarf-frost-heather-a"] = { 101944185228524, 2.346, 4.762 },
	["env-toy-dwarf-pine-litter-a"] = { 88584771905234, 1.014, 8.477 },
	["env-toy-dwarf-lichen-patch-a"] = { 112131531990064, 0.58, 12.506 },
}
local SILVERLEAF, SAPLING = "env-toy-elf-silverleaf-tree-b", "env-toy-elf-silver-sapling-a"
local WHITE = Color3.new(1, 1, 1)
-- Floor template -> asset, scale, colour; the same as ForestScatterRules.SPECIES (tested).
local FLOOR = {
	litter = { "env-toy-leaf-litter-a", 1.03 },
	moss = { "env-toy-moss-patch-a", 1.03 },
	fernA = { "env-toy-fern-a", 0.89 },
	fernB = { "env-toy-fern-b", 1.13 },
	berry = { "env-toy-berry-bush-b", 1.69 },
	holly = { "env-toy-holly-a", 1.23 },
	bluebell = { "env-toy-bluebell-a", 1.5 },
	petals = { "env-toy-elf-petal-litter-a", 0.92 },
	moonbell = { "env-toy-elf-moonbell-a", 1.14 },
	starberry = { "env-toy-elf-starberry-bush-a", 1.04 },
	lumenHazel = { "env-toy-elf-lumen-hazel-a", 1.08 },
	frostFern = { "env-toy-dwarf-frost-fern-a", 0.62 },
	frostHeather = { "env-toy-dwarf-frost-heather-a", 1.13 },
	alpineWillow = { "env-toy-dwarf-alpine-willow-b", 0.74 },
	pineLitter = { "env-toy-dwarf-pine-litter-a", 1.08 },
	lichen = { "env-toy-dwarf-lichen-patch-a", 0.87 },
	ashScrub = { "env-toy-orc-thorn-bush-a", 1.74 },
	emberThorn = { "env-toy-orc-thorn-bush-a", 1.14 },
}
-- Plain name of a shrub (M.shrubName) -> asset, colour. A snowy one gets asset .. "-snow" where that exists.
local SHRUBS = {
	["berry bush a"] = { "env-toy-berry-bush-a" },
	["berry bush b"] = { "env-toy-berry-bush-b" },
	["berry bush c"] = { "env-toy-berry-bush-a" },
	["greenvale berry bush"] = { "env-toy-berry-bush-a" },
	["env greenvale bush"] = { "env-toy-berry-bush-a" },
	["bramble a"] = { "env-toy-bramble-a" },
	["bramble b"] = { "env-toy-bramble-b" },
	["bramble c"] = { "env-toy-bramble-a" },
	["holly a"] = { "env-toy-holly-a" },
	["holly b"] = { "env-toy-holly-b" },
	["holly c"] = { "env-toy-holly-b" },
	["hazel a"] = { "env-toy-hazel-a" },
	["hazel b"] = { "env-toy-hazel-b" },
	["hazel c"] = { "env-toy-hazel-b" },
	["starberry bush a"] = { "env-toy-elf-starberry-bush-a" },
	["starberry bush b"] = { "env-toy-elf-starberry-bush-b" },
	["lumen hazel"] = { "env-toy-elf-lumen-hazel-a" },
	["alpine willow a"] = { "env-toy-dwarf-alpine-willow-a" },
	["alpine willow b"] = { "env-toy-dwarf-alpine-willow-b" },
	["ash scrub a"] = { "env-toy-orc-thorn-bush-a" },
	["ash scrub b"] = { "env-toy-orc-thorn-bush-a" },
	["ember thorn a"] = { "env-toy-orc-thorn-bush-a" },
	["ember thorn b"] = { "env-toy-orc-thorn-bush-a" },
	["ember thorn c"] = { "env-toy-orc-thorn-bush-a" },
	["sapling silver"] = { SAPLING },
	["silverleaf sapling"] = { SAPLING },
}
local SHRUB_SMALLEST = 0.6 -- a shrub that would have to get smaller than this stays old
local COUNT_ONLY = { Dunkelwald_Pflanzen = true, Ambiente_VierReiche = true }
local SHOWCASE, SHOWCASE_VILLAGE = "VR_Showcase", "village_silberwurzel"
local CROWNS = "VR_ToyCrownBackup" -- ServerStorage: surplus crowns of the showcase
local SAMPLES = "VR_ToyMeshBackup" -- ServerStorage: one part per old mesh, for restore()
local FOREST_STEPS = { 1, 0.9, 0.8, 0.7, 0.6 }
local PATH_ROOM = 2.5 -- vr_showcase.planTrees: trunk + 2.5 to the edge of a path
local PATH_MATERIALS = {
	Ground = true,
	Cobblestone = true,
	Pavement = true,
	Brick = true,
	Concrete = true,
	Limestone = true,
}
local RECORD = {
	"ToyVorSize",
	"ToyVorCFrame",
	"ToyVorColor",
	"ToyVorTexture",
	"ToyVorLook",
	"ToyVorLookColor",
	"ToyVorScale",
	"ToyVorMesh",
}

local SUFFIX = " | MOD mesh"
-- Name of the MeshPart without SUFFIX -> family.
local FAMILY = {
	["Broadleaf Oak A"] = "broadleaf",
	["Broadleaf Oak B"] = "broadleaf",
	["Birch A"] = "broadleaf",
	["Birch B"] = "broadleaf",
	["Blossom Tree"] = "broadleaf",
	["Silverleaf Tree A"] = "broadleaf",
	["Silverleaf Tree B"] = "broadleaf",
	["Silverleaf Sapling"] = "broadleaf",
	["Frost Birch"] = "broadleaf",
	["Spruce small"] = "conifer",
	["Spruce large"] = "conifer",
	["Mountain Pine B"] = "conifer",
	["Gnarled Dead Tree A"] = "burnt",
	["Gnarled Dead Tree B"] = "burnt",
	["Charred Tree A"] = "burnt",
	["Thorn Tree"] = "burnt",
}
local OWN_ASSET = {
	["Birch A"] = "env-toy-birch-a",
	["Birch B"] = "env-toy-birch-b",
	["Silverleaf Tree A"] = "env-toy-elf-silverleaf-tree-a",
	["Silverleaf Tree B"] = "env-toy-elf-silverleaf-tree-b",
	["Silverleaf Sapling"] = "env-toy-elf-silverleaf-tree-a", -- the compact one; the slim b would be a pole
}
-- vr_landscape.repair gave several species the same mesh, so for templates the realm decides: { elves, all others }.
local MESH_NAME = {
	["107267292667142"] = { "Silverleaf Tree A", "Broadleaf Oak A" },
	["111355945067939"] = { "Broadleaf Oak B", "Broadleaf Oak B" },
	["91388072772592"] = { "Silverleaf Tree B", "Birch A" },
	["131282044518679"] = { "Blossom Tree", "Birch B" },
	["116896149781494"] = { "Silverleaf Sapling", "Silverleaf Sapling" },
	["124371315304496"] = { "Spruce small", "Spruce small" },
}

local VILLAGES = "VierReiche"
local OUTSIDE = { [NATURE] = true, VR_Showcase = true, ElflandPack_City = true }
local TILT = 5 -- degrees
local SMALLER = 0.75
local GROUND_STEP = 1.5
local OLD_TRUNK = 0.09 -- trunk / crown width and
local OLD_TRUNK_HEIGHT = 0.4 -- trunk / tree height of the old trees (addTrunk in vegetation.luau)
-- Name without SUFFIX and "(snow)" -> asset, "broadleaf" | "conifer", or the season of a broadleaf tree.
local VILLAGE = {
	["Broadleaf Oak A"] = "broadleaf",
	["Broadleaf Oak B"] = "broadleaf",
	["Broadleaf Oak C"] = "env-toy-oak-large-a",
	["Birch A"] = "env-toy-birch-a",
	["Birch B"] = "env-toy-birch-b",
	["Spruce small"] = "conifer",
	["Spruce large"] = "conifer",
	["Mountain Pine B"] = "conifer",
	["Apple Tree"] = "env-toy-fruit-tree-a",
	["Moon Willow"] = "env-toy-elf-moon-willow-a",
	["Lumen Blossom Tree"] = "env-toy-elf-lumen-blossom-tree-a",
	["Weeping Willow"] = "env-toy-willow-a",
	["Autumn Maple A"] = "autumn",
	["Autumn Maple B"] = "autumn",
	["Blossom Tree"] = "spring",
	["Frost Birch"] = "snow",
	["Silverleaf Tree A"] = "env-toy-elf-silverleaf-tree-a",
	["Silverleaf Tree B"] = "env-toy-elf-silverleaf-tree-b",
	["Birch Sapling"] = "env-toy-birch-small-a",
	["Oak Sapling"] = "env-toy-oak-small-a",
	["Spruce Sapling"] = "env-toy-spruce-small-a",
	["Mountain Pine Sapling"] = "env-toy-spruce-small-a",
	["Silverleaf Sapling"] = "env-toy-elf-silver-sapling-a",
	["Charred Tree A"] = "burnt",
	["Charred Tree B"] = "burnt",
	["Charred Dead Tree A"] = "burnt",
	["Charred Dead Tree B"] = "burnt",
	["Scorched Oak"] = "burnt",
	["Gnarled Dead Tree A"] = "burnt",
	["Gnarled Dead Tree B"] = "burnt",
	["Thorn Tree"] = "burnt",
}
local UNTOUCHED = { ["Ancient Oak"] = true, ["Giant Lumen Tree"] = true }
local function set(text)
	local out = {}
	for _, word in string.split(text, " ") do
		out[word] = true
	end
	return out
end
local SHRUB_WORDS = set("bush bushes shrub shrubs scrub hazel holly berry thorn thorns bramble willow hedge")
-- Leaves of the kit trees, no obstacle while they do not collide (as in vr_showcase).
local LEAFY = { "leaves", "foliage", "strands", "climbers", "limb" }
local TREE_ONLY = set("tree trees sapling")
local TREE_WORDS = set("tree trees oak birch spruce pine willow maple sapling fir larch conifer broadleaf")
local NO_TREE_WORDS = set("bush bushes shrub stump stumps litter log logs root roots branch")
-- Never an obstacle: by name of a part unless it also has a BUILT word, or by name of any folder or model above it.
local PLANT_WORDS = set(
	"tree trees sapling bush bushes shrub stump litter roots root branch hazel holly fern grass heather bramble ivy vine "
		.. "moss lily reeds cattails flower daisy poppy bluebell buttercup foxglove lavender clover sunflower mushroom "
		.. "mushrooms thorns thorn scrub edelweiss gentian lichen moonbell starflower crops rock rocks boulder pebbles "
		.. "crop furrow flowers meadow wildflower"
)
local BUILT_WORDS = set(
	"wall house hall hut roof tower gate fence door beam plank stair stairs bridge floor palisade platform deck"
)
local PLANT_FOLDERS = {
	[NATURE] = true,
	Dunkelwald_Pflanzen = true,
	Ambiente_VierReiche = true,
	EldoriaForestFloor = true,
	EldoriaForestTrees = true,
}
local PLANT_PREFIX = { "env-veg-", "env-toy-", "env-peak-" }

local function fail(message)
	return { ok = false, error = message }
end

local function round(value)
	return math.floor(value * 100 + 0.5) / 100
end

-- ---------------------------------------------------------------------------------------------- pure rules

-- "Birch A | MOD mesh" -> "Birch A"; nil for everything that does not end like that.
function M.baseName(partName)
	local name = string.gsub(partName, "%.%d+$", "")
	if string.sub(name, -#SUFFIX) ~= SUFFIX then
		return nil
	end
	return string.sub(name, 1, -#SUFFIX - 1)
end

-- "autumn" | "spring" | "summer" from a part colour (vr_landscape.LEAF and PINK).
function M.seasonOf(color)
	if color ~= nil then
		local r, g, b = color.R, color.G, color.B
		if r > g and g > b and r - b > 0.25 and g < r * 0.85 then
			return "autumn"
		elseif r > b and b > g and r - g > 0.15 then
			return "spring"
		end
	end
	return "summer"
end

-- The name decides while the height is within half and double of that size, else the nearest size.
function M.sizeOf(kind, height, name)
	local list = NOMINAL[kind]
	local word = string.lower(name or "")
	local said = if string.find(word, "small", 1, true) or string.find(word, "sapling", 1, true)
		then list[1]
		elseif string.find(word, "large", 1, true) then list[3]
		else nil
	if said ~= nil and height >= said[2] / 2 and height <= said[2] * 2 then
		return said[1]
	end
	local best, bestOff = list[1], math.huge
	for _, entry in list do
		local off = math.abs(math.log(height / entry[2]))
		if off < bestOff then
			best, bestOff = entry, off
		end
	end
	return best[1]
end

-- tree = { name?, family?, height, color?, realm?, onSnow?, swapped? } -> asset name, or nil when it is no known tree.
-- swapped = vr_forestscatter.unify changed the mesh, so the size in the name says nothing any more.
function M.assetFor(tree)
	local name = tree.name or ""
	local family = tree.family or FAMILY[name]
	local sizeName = if tree.swapped then nil else name
	if family == "burnt" then
		return "env-toy-broadleaf-" .. M.sizeOf("broadleaf", tree.height, sizeName) .. "-burnt"
	elseif family ~= "broadleaf" and family ~= "conifer" then
		return nil
	elseif family == "broadleaf" and OWN_ASSET[name] then
		return OWN_ASSET[name]
	end
	local season = M.seasonOf(tree.color)
	if name == "Blossom Tree" then
		season = "spring"
	end
	local frosty = family == "broadleaf" and name == "Frost Birch"
	local snowed = family == "conifer" and tree.realm == "dwarves" and tree.onSnow
	if frosty or snowed then
		season = "snow"
	end
	return "env-toy-" .. family .. "-" .. M.sizeOf(family, tree.height, sizeName) .. "-" .. season
end

-- learned = { [mesh number] = name } from the saved trees, for meshes MESH_NAME does not know.
function M.templateName(meshNumber, realm, learned)
	local known = MESH_NAME[meshNumber]
	if known ~= nil then
		return known[if realm == "elves" then 1 else 2]
	end
	return if learned then learned[meshNumber] else nil
end

-- "x,z,x,z,.." -> list of { x0, z0, x1, z1 }, or nil when the text is broken.
function M.segments(text)
	local numbers = {}
	for _, word in string.split(text, ",") do
		local number = tonumber(word)
		if number == nil or number ~= number or math.abs(number) == math.huge then
			return nil
		end
		table.insert(numbers, number)
	end
	if #numbers % 2 ~= 0 then
		return nil
	end
	local out = {}
	for i = 1, #numbers - 3, 2 do
		table.insert(out, { numbers[i], numbers[i + 1], numbers[i + 2], numbers[i + 3] })
	end
	return out
end

function M.pathDistance(segments, x, z)
	local best = math.huge
	for _, s in segments do
		local dx, dz = s[3] - s[1], s[4] - s[2]
		local length = dx * dx + dz * dz
		local t = if length > 0 then math.clamp(((x - s[1]) * dx + (z - s[2]) * dz) / length, 0, 1) else 0
		local ox, oz = x - s[1] - dx * t, z - s[2] - dz * t
		best = math.min(best, ox * ox + oz * oz)
	end
	return math.sqrt(best)
end

-- Collider width -> width, "clamped" | "floor" (the path asks for less than the old width) | "old" | nil
function M.trunkWidth(wanted, old, distance)
	local room = 2 * (distance - PATH_GAP)
	if wanted <= room then
		return math.max(wanted, old), if wanted < old then "old" else nil
	elseif room < old then
		return old, "floor"
	end
	return room, "clamped"
end

-- Trunk width and height of an asset at a tree height.
function M.proxyFor(asset, height)
	local spec = ASSETS[asset]
	return spec[4] / spec[2] * height, spec[5] / spec[2] * height
end

M.ASSETS, M.PLANTS, M.FLOOR = ASSETS, PLANTS, FLOOR

local function hasWord(name, words)
	for word in string.gmatch(string.lower(name), "%a+") do
		if words[word] then
			return true
		end
	end
	return false
end

-- "Spruce large (snow)" -> "Spruce large", true
function M.villageName(name)
	local plain, count = string.gsub(name, "%s*%(snow%)", "")
	return plain, count > 0
end

-- tree = { name, height, color?, onSnow?, swapped? } -> asset name or nil
function M.villageAssetFor(tree)
	local name, snowed = M.villageName(tree.name or "")
	local rule = VILLAGE[name]
	if rule == nil or ASSETS[rule] ~= nil then
		return rule
	end
	local kind, season = "broadleaf", rule
	if rule == "conifer" or rule == "broadleaf" then
		kind = rule
		season = if snowed or (kind == "conifer" and tree.onSnow) then "snow" else M.seasonOf(tree.color)
	end
	return "env-toy-"
		.. kind
		.. "-"
		.. M.sizeOf(kind, tree.height, if tree.swapped then nil else name)
		.. "-"
		.. season
end

-- "tree" = swapped in the villages, "untouched", "unmapped" = looks like a tree, nil = something else
function M.villageKind(name)
	local plain = M.villageName(name)
	if VILLAGE[plain] ~= nil then
		return "tree"
	elseif UNTOUCHED[plain] then
		return "untouched"
	end
	return if hasWord(plain, TREE_WORDS) and not hasWord(plain, NO_TREE_WORDS) then "unmapped" else nil
end

function M.isPlant(partName)
	local name = M.villageName(string.match(partName, "^(.-) | MOD") or partName)
	if VILLAGE[name] ~= nil or UNTOUCHED[name] then
		return true
	end
	return hasWord(name, PLANT_WORDS) and not hasWord(name, BUILT_WORDS)
end

-- "Berry Bush B (blue-black berries) | MOD mesh" and "env-veg-berry-bush-b-v2" -> "berry bush b"; then: with snow?
-- nil for any other form of a name.
function M.shrubName(partName)
	local plain = string.gsub(partName, "%.%d+$", "")
	local name = M.baseName(plain)
	if name == nil then
		if string.match(plain, "^[%l%d%-]+$") == nil then
			return nil, false
		end
		name = string.gsub(plain, "^env%-veg%-", "")
		name = string.gsub(name, "%-v%d+$", "")
		name = string.gsub(name, "%-", " ")
	end
	name = string.lower(name)
	local snowed = string.find(name, "(snow)", 1, true) ~= nil or string.sub(name, -5) == " snow"
	name = string.gsub(name, "%s*%b()", "")
	name = string.gsub(name, " snow$", "")
	name = string.gsub(name, " shrub", "")
	return name, snowed
end

-- -> asset, colour; nil when it is no known shrub
function M.shrubAssetFor(partName)
	local name, snowed = M.shrubName(partName)
	local rule = if name then SHRUBS[name] else nil
	if rule == nil then
		return nil, nil
	end
	local snowy = rule[1] .. "-snow"
	return if snowed and PLANTS[snowy] then snowy else rule[1], rule[2]
end

-- "shrub" = has an asset, "extra" = glow part and the like of one, "unmapped" = looks like a shrub, nil = something else
function M.shrubKind(partName)
	if M.shrubAssetFor(partName) ~= nil then
		return "shrub"
	elseif string.sub(partName, 1, 8) == "env-toy-" then
		return nil
	end
	local owner = string.match(partName, "^(.-) | MOD")
	if owner ~= nil and M.baseName(partName) == nil and M.shrubAssetFor(owner .. SUFFIX) ~= nil then
		return "extra"
	end
	local name = M.villageName(owner or partName)
	if VILLAGE[name] ~= nil or UNTOUCHED[name] or hasWord(name, TREE_ONLY) or hasWord(name, BUILT_WORDS) then
		return nil
	end
	return if hasWord(name, SHRUB_WORDS) then "unmapped" else nil
end

-- The box seen along its axis nearest to the vertical: that axis (1 X, 2 Y, 3 Z), up, height, width, tilt, foot.
function M.upright(cf, size)
	local axes = {
		{ cf.RightVector, size.X, math.max(size.Y, size.Z) },
		{ cf.UpVector, size.Y, math.max(size.X, size.Z) },
		{ cf.LookVector, size.Z, math.max(size.X, size.Y) },
	}
	local best = 2
	for i, axis in axes do
		if math.abs(axis[1].Y) > math.abs(axes[best][1].Y) + 1e-4 then
			best = i
		end
	end
	local up, height = axes[best][1], axes[best][2]
	if up.Y < 0 then
		up = up * -1
	end
	return {
		axis = best,
		up = up,
		height = height,
		width = axes[best][3],
		tilt = math.deg(math.acos(math.min(1, up.Y))),
		foot = cf.Position - up * (height / 2),
	}
end

-- Two turned boxes; touching is no overlap.
function M.boxesOverlap(a, b)
	local ax = { a.cf.RightVector, a.cf.UpVector, a.cf.LookVector }
	local bx = { b.cf.RightVector, b.cf.UpVector, b.cf.LookVector }
	local ah = { a.size.X / 2, a.size.Y / 2, a.size.Z / 2 }
	local bh = { b.size.X / 2, b.size.Y / 2, b.size.Z / 2 }
	local offset = b.cf.Position - a.cf.Position
	local function apart(line)
		local length = line.Magnitude
		if length < 1e-3 then
			return false
		end
		local reach = 0
		for i = 1, 3 do
			reach += ah[i] * math.abs(ax[i]:Dot(line)) + bh[i] * math.abs(bx[i]:Dot(line))
		end
		return math.abs(offset:Dot(line)) >= reach - 0.05 * length
	end
	for i = 1, 3 do
		if apart(ax[i]) or apart(bx[i]) then
			return false
		end
	end
	for i = 1, 3 do
		for j = 1, 3 do
			if apart(ax[i]:Cross(bx[j])) then
				return false
			end
		end
	end
	return true
end

-- Areas are { x0, z0, x1, z1 }. want() opens cells, add() stores an item only in open cells -> stored?, near() finds the
-- items around an area. An item lies in the level whose cells are at least its size, so in four cells at most.
function M.newGrid()
	local steps, levels = { 32, 128, 512, 2048 }, { {}, {}, {}, {} }
	local function visit(level, area, call)
		local step = steps[level]
		for ix = math.floor(area[1] / step), math.floor(area[3] / step) do
			for iz = math.floor(area[2] / step), math.floor(area[4] / step) do
				call(ix * 1000000 + iz)
			end
		end
	end
	local grid = {}
	function grid.want(area)
		for level, cells in levels do
			visit(level, area, function(key)
				cells[key] = cells[key] or {}
			end)
		end
	end
	function grid.add(area, item)
		local level, extent, stored = 1, math.max(area[3] - area[1], area[4] - area[2]), false
		while level < #steps and steps[level] < extent do
			level += 1
		end
		visit(level, area, function(key)
			if levels[level][key] ~= nil then
				table.insert(levels[level][key], item)
				stored = true
			end
		end)
		return stored
	end
	function grid.near(area)
		local out, seen = {}, {}
		for level, cells in levels do
			visit(level, area, function(key)
				for _, item in cells[key] or {} do
					if not seen[item] then
						seen[item] = true
						table.insert(out, item)
					end
				end
			end)
		end
		return out
	end
	return grid
end

-- ---------------------------------------------------------------------------------------------- the place

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function halfExtents(cf, size)
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
end

-- Also for meshes whose own Y axis lies on the side.
local function yawOf(cf)
	local look, right = cf.LookVector, cf.RightVector
	if look.X * look.X + look.Z * look.Z >= 0.25 then
		return math.atan2(-look.X, -look.Z)
	end
	return math.atan2(-right.Z, right.X)
end

local function meshNumber(id)
	return string.match(tostring(id), "%d+") or tostring(id)
end

local terrainParams = nil
local function groundMaterial(x, bottom, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = true
	end
	-- First from just above the foot, because rock may hang over the tree.
	local hit = workspace:Raycast(Vector3.new(x, bottom + 20, z), Vector3.new(0, -60, 0), terrainParams)
		or workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
	return if hit then hit.Material else nil
end

local function standsOnSnow(x, bottom, z)
	local material = groundMaterial(x, bottom, z)
	return material == Enum.Material.Snow or material == Enum.Material.Glacier
end

local function readPaths(nature)
	local all, counts = {}, {}
	for _, realm in REALMS do
		local folder = nature:FindFirstChild(realm .. "_Pfade")
		if folder == nil then
			return nil, nil, NATURE .. "." .. realm .. "_Pfade is missing: footpaths could not be kept free"
		end
		counts[realm] = 0
		for _, value in folder:GetChildren() do
			if value:IsA("StringValue") and string.sub(value.Name, 1, 5) == "Pfad_" then
				local list = M.segments(value.Value)
				if list == nil then
					return nil, nil, realm .. "_Pfade." .. value.Name .. " is not a list of x,z pairs"
				end
				for _, segment in list do
					table.insert(all, segment)
				end
				counts[realm] += #list
			end
		end
		if counts[realm] == 0 then
			return nil, nil, realm .. "_Pfade has no segments: footpaths could not be kept free"
		end
	end
	return all, counts, nil
end

-- Every saved tree { part, trunk?, name, realm, sector, marked } and the names of meshes with a trunk that are unknown.
local function readTrees(nature)
	local trees, unknown = {}, {}
	for _, realm in REALMS do
		local root = nature:FindFirstChild(realm)
		for _, sector in if root then root:GetChildren() else {} do
			for _, part in sector:GetDescendants() do
				breathe()
				if not part:IsA("MeshPart") then
					continue
				end
				local model, trunk = part.Parent, nil
				while model ~= sector and trunk == nil do
					trunk = model:FindFirstChild("TrunkCollider")
					model = model.Parent
				end
				local name = M.baseName(part.Name)
				if name ~= nil and FAMILY[name] ~= nil then
					table.insert(trees, {
						part = part,
						trunk = trunk,
						name = name,
						realm = realm,
						sector = realm .. "/" .. sector.Name,
						marked = part:GetAttribute("Spielzeug") == true,
					})
				elseif trunk ~= nil then
					table.insert(unknown, realm .. "/" .. sector.Name .. ": " .. part.Name)
				end
			end
		end
	end
	return trees, unknown
end

-- { [mesh number] = most frequent tree name }, only from trees that still have the mesh of their name.
local function learnNames(trees)
	local counts, out = {}, {}
	for _, tree in trees do
		if tree.part:GetAttribute("VorMesh") == nil then
			local key = meshNumber(tree.part:GetAttribute("ToyVorMesh") or tree.part.MeshId)
			counts[key] = counts[key] or {}
			counts[key][tree.name] = (counts[key][tree.name] or 0) + 1
		end
	end
	for key, names in counts do
		local best = nil
		for name, count in names do
			if best == nil or count > names[best] or (count == names[best] and name < best) then
				best = name
			end
		end
		out[key] = best
	end
	return out
end

local function familyAttribute(tree)
	local inst = tree.part
	while inst ~= nil and inst.Name ~= NATURE do
		local family = inst:GetAttribute("Familie")
		if family ~= nil then
			return family
		end
		inst = inst.Parent
	end
	return nil
end

-- What a saved tree becomes. After an interrupted run the record counts, not the half-changed part.
local function planTree(tree, segments)
	local part, trunk = tree.part, tree.trunk
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local _, half = halfExtents(cf, size)
	local at = cf.Position
	local plan = { height = 2 * half, bottom = at.Y - half, cf = cf, x = at.X, z = at.Z }
	local family = familyAttribute(tree) or FAMILY[tree.name]
	plan.asset = M.assetFor({
		name = tree.name,
		family = family,
		height = plan.height,
		color = part:GetAttribute("VorFarbe") or part:GetAttribute("ToyVorColor") or part.Color,
		realm = tree.realm,
		onSnow = family == "conifer" and tree.realm == "dwarves" and standsOnSnow(at.X, plan.bottom, at.Z),
		swapped = part:GetAttribute("VorMesh") ~= nil,
	})
	if plan.asset == nil then
		return nil
	end
	if trunk ~= nil then
		-- A cylinder whose X axis points up.
		local oldSize = part:GetAttribute("ToyVorTrunkSize") or trunk.Size
		local oldCf = part:GetAttribute("ToyVorTrunkCFrame") or trunk.CFrame
		local wanted, height = M.proxyFor(plan.asset, plan.height)
		local foot = oldCf.Position
		local oldWidth = math.max(oldSize.Y, oldSize.Z)
		plan.distance = M.pathDistance(segments, foot.X, foot.Z)
		plan.width, plan.limit = M.trunkWidth(wanted, oldWidth, plan.distance)
		plan.oldWidth, plan.wanted = oldWidth, wanted
		plan.trunkSize = Vector3.new(height, plan.width, plan.width)
		plan.trunkCf = oldCf.Rotation + Vector3.new(foot.X, foot.Y - oldSize.X / 2 + height / 2, foot.Z)
	end
	return plan
end

local function planTemplate(part, learned)
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local _, half = halfExtents(cf, size)
	local height = part:GetAttribute("Height") or 2 * half
	local realm = part:GetAttribute("Realm")
	local name = M.templateName(meshNumber(part:GetAttribute("ToyVorMesh") or part.MeshId), realm, learned)
	local asset = M.assetFor({
		name = name,
		family = part:GetAttribute("Family"),
		height = height,
		color = part:GetAttribute("ToyVorColor") or part.Color,
		realm = realm,
	})
	if asset == nil then
		return nil
	end
	local width, trunkHeight = M.proxyFor(asset, height)
	return {
		asset = asset,
		name = name,
		height = height,
		bottom = cf.Position.Y - half,
		cf = cf,
		x = cf.Position.X,
		z = cf.Position.Z,
		width = width,
		trunkHeight = trunkHeight,
	}
end

local function templateParts()
	local folder = game:GetService("ReplicatedStorage"):FindFirstChild(TEMPLATES)
	local out = {}
	for _, part in if folder then folder:GetChildren() else {} do
		if part:IsA("MeshPart") and string.match(part.Name, "^Baum_%d+$") then
			table.insert(out, part)
		end
	end
	return out
end

local function noteCollider(report, colliders, tree, limit)
	local plan = tree.plan
	local entry = {
		sector = tree.sector,
		name = tree.name,
		asset = plan.asset,
		x = round(plan.x),
		y = round(plan.bottom),
		z = round(plan.z),
		height = round(plan.height),
		width = round(plan.width),
		oldWidth = round(plan.oldWidth),
		wantedWidth = round(plan.wanted),
		pathDistance = round(plan.distance),
	}
	table.insert(colliders, entry)
	report.tooWide += if plan.width > limit then 1 else 0
	if plan.limit == "clamped" then
		report.clamped += 1
	elseif plan.limit == "old" then
		report.keptOldWidth += 1
	elseif plan.limit == "floor" then
		report.floorCases += 1
		if #report.floorList < LIST then
			table.insert(report.floorList, entry)
		end
	end
end

local function listWidest(report, colliders)
	table.sort(colliders, function(a, b)
		if a.width ~= b.width then
			return a.width > b.width
		end
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	for i = 1, math.min(LIST, #colliders) do
		report.widest[i] = colliders[i]
	end
end

-- ---------------------------------------------------------------------------------------------- the villages

-- The trees below workspace.VierReiche { part, name, sector, marked, frame } and what else looks like one. A frame is a
-- folder or model with the number of tree meshes and the trunk colliders anywhere below it.
local function readVillages()
	local trees, found = {}, { unmapped = {}, untouched = {}, extra = {} }
	local function count(list, name)
		list[name] = (list[name] or 0) + 1
	end
	local function visit(inst, frame, sector)
		breathe()
		if OUTSIDE[inst.Name] then
			return
		end
		local inner = frame
		if not inst:IsA("BasePart") then
			inner = { above = frame, isModel = inst:IsA("Model"), trees = 0, trunks = {} }
		elseif inst.Name == "TrunkCollider" then
			local trunk, at = { part = inst, used = false }, frame
			while at ~= nil do
				table.insert(at.trunks, trunk)
				at = at.above
			end
		elseif inst:IsA("MeshPart") then
			local name = M.baseName(inst.Name)
			local kind = M.villageKind(name or inst.Name)
			if name ~= nil and kind ~= nil then
				local at = frame
				while at ~= nil do
					at.trees += 1
					at = at.above
				end
			end
			if name ~= nil and kind == "tree" then
				table.insert(trees, {
					part = inst,
					name = name,
					sector = sector,
					marked = inst:GetAttribute("Spielzeug") == true,
					frame = frame,
				})
			elseif kind == "untouched" then
				count(found.untouched, name or inst.Name)
			else
				local owner = string.match(inst.Name, "^(.-) | MOD")
				if owner ~= nil and M.villageKind(owner) == "tree" then
					count(found.extra, inst.Name)
				elseif kind ~= nil and string.sub(inst.Name, 1, 8) ~= "env-toy-" then
					count(found.unmapped, name or inst.Name)
				end
			end
		end
		for _, child in inst:GetChildren() do
			visit(child, inner, sector)
		end
	end
	local root = workspace:FindFirstChild(VILLAGES)
	for _, child in if root then root:GetChildren() else {} do
		visit(child, nil, child.Name)
	end
	return trees, found
end

-- The nearest collider in the innermost model that has one and holds no other tree; not farther off than the crown.
local function ownTrunk(tree, foot, crown)
	local frame, recorded = tree.frame, tree.part:GetAttribute("ToyVorTrunkCFrame") ~= nil
	while frame ~= nil and frame.trees == 1 do
		local best, bestOff = nil, if recorded then math.huge else math.max(2, crown / 2)
		for _, trunk in if frame.isModel then frame.trunks else {} do
			local at = trunk.part.CFrame.Position
			local off = math.sqrt((at.X - foot.X) ^ 2 + (at.Z - foot.Z) ^ 2)
			if not trunk.used and off <= bestOff then
				best, bestOff = trunk, off
			end
		end
		if best ~= nil then
			best.used = true
			return best.part
		end
		frame = frame.above
	end
	return nil
end

local function areaOf(box)
	local hx, _, hz = halfExtents(box.cf, box.size)
	local at = box.cf.Position
	return { at.X - hx, at.Z - hz, at.X + hx, at.Z + hz }
end

-- The visible trunk of the new tree.
local function trunkBox(plan, scale)
	local width, height = M.proxyFor(plan.asset, plan.fullHeight * scale)
	return { cf = plan.base * CFrame.new(0, height / 2, 0), size = Vector3.new(width, height, width) }
end

local function sizeCollider(plan, width, height)
	local old = plan.oldTrunk
	plan.width = width
	plan.trunkSize = Vector3.new(
		if old.axis == 1 then height else width,
		if old.axis == 2 then height else width,
		if old.axis == 3 then height else width
	)
	plan.trunkCf = plan.oldBox.cf.Rotation + (old.foot + old.up * (height / 2))
end

-- Everything that depends on the size of the tree.
local function scalePlan(plan, scale)
	plan.scale, plan.height = scale, plan.fullHeight * scale
	plan.stand = plan.base * CFrame.new(0, plan.height / 2, 0)
	if plan.oldTrunk ~= nil then
		local wanted, height = M.proxyFor(plan.asset, plan.height)
		plan.wanted = wanted
		local width, limit = M.trunkWidth(wanted, plan.oldWidth, plan.distance)
		plan.limit = limit
		sizeCollider(plan, width, height)
	end
end

-- height, foot, rotation, tilt and box of a plant; an upright one keeps only its yaw.
local function standing(cf, size)
	local box = M.upright(cf, size)
	if box.tilt > TILT then
		local lean = CFrame.fromAxisAngle(Vector3.new(0, 1, 0):Cross(box.up).Unit, math.rad(box.tilt))
		local turn = lean * CFrame.Angles(0, yawOf(lean:Inverse() * cf.Rotation), 0)
		return box.height, box.foot, turn, box.tilt, box
	end
	local _, half = halfExtents(cf, size)
	return 2 * half, cf.Position - Vector3.new(0, half, 0), CFrame.Angles(0, yawOf(cf), 0), box.tilt, box
end

-- From the record when an interrupted run left one. The buildings come later, in fitTree.
local function planVillageTree(tree, segments)
	local part = tree.part
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local height, foot, turn, tilt, box = standing(cf, size)
	local plan = {
		cf = cf,
		x = foot.X,
		z = foot.Z,
		bottom = foot.Y,
		tilt = tilt,
		fullHeight = height,
		base = turn + foot,
	}
	plan.asset = M.villageAssetFor({
		name = tree.name,
		height = height,
		color = part:GetAttribute("VorFarbe") or part:GetAttribute("ToyVorColor") or part.Color,
		onSnow = VILLAGE[(M.villageName(tree.name))] == "conifer" and standsOnSnow(foot.X, foot.Y, foot.Z),
		swapped = part:GetAttribute("VorMesh") ~= nil,
	})
	tree.trunk = ownTrunk(tree, foot, box.width)
	plan.collide = part.CanCollide or part:GetAttribute("ToyVorCollide") == true
	if tree.trunk ~= nil then
		plan.oldBox = {
			cf = part:GetAttribute("ToyVorTrunkCFrame") or tree.trunk.CFrame,
			size = part:GetAttribute("ToyVorTrunkSize") or tree.trunk.Size,
		}
		plan.oldTrunk = M.upright(plan.oldBox.cf, plan.oldBox.size)
		plan.oldWidth = plan.oldTrunk.width
		plan.distance = M.pathDistance(segments, plan.oldTrunk.foot.X, plan.oldTrunk.foot.Z)
	else
		local width, tall = OLD_TRUNK * box.width, OLD_TRUNK_HEIGHT * height
		plan.oldBox = { cf = plan.base * CFrame.new(0, tall / 2, 0), size = Vector3.new(width, tall, width) }
	end
	scalePlan(plan, 1)
	return plan
end

-- Puts every part that can be in the way into the open cells of the grid -> how many. No spatial query, because the
-- kit buildings have CanQuery = false. skip = set of folders that are left out; with it also the loose leaves of kit
-- trees.
local function collectObstacles(grid, skip)
	local stack, stored = workspace:GetChildren(), 0
	while #stack > 0 do
		breathe()
		local inst = table.remove(stack)
		local name = inst.Name
		local plant = PLANT_FOLDERS[name] == true or inst:IsA("Terrain") or inst:IsA("Camera")
		for _, prefix in PLANT_PREFIX do
			plant = plant or string.sub(name, 1, #prefix) == prefix
		end
		if plant or (skip ~= nil and skip[inst]) then
			continue
		end
		if inst:IsA("BasePart") and name ~= "TrunkCollider" and not M.isPlant(name) then
			local loose = false
			for _, word in if skip ~= nil and not inst.CanCollide then LEAFY else {} do
				loose = loose or string.find(string.lower(name), word, 1, true) ~= nil
			end
			if not loose and (inst.Transparency < 1 or inst.CanCollide) then
				local cf, size = inst.CFrame, inst.Size
				local _, half = halfExtents(cf, size)
				local item = { cf = cf, size = size, top = cf.Position.Y + half, name = name }
				stored += if grid.add(areaOf(item), item) then 1 else 0
			end
		end
		for _, child in inst:GetChildren() do
			table.insert(stack, child)
		end
	end
	return stored
end

-- Name of a part that the box runs into and the old trunk did not, or nil.
local function newlyHit(grid, plan, box)
	for _, item in grid.near(areaOf(box)) do
		if
			item.top > plan.bottom + GROUND_STEP
			and M.boxesOverlap(box, item)
			and not M.boxesOverlap(plan.oldBox, item)
		then
			return item.name
		end
	end
	return nil
end

-- Shrinks the tree and its collider until they fit -> true, or false and the part that is in the way.
local function fitTree(tree, grid)
	local plan = tree.plan
	local recorded = tree.part:GetAttribute("ToyVorScale")
	if recorded ~= nil then
		scalePlan(plan, recorded)
	else
		plan.reason = newlyHit(grid, plan, trunkBox(plan, 1))
		if plan.reason ~= nil then
			local still = newlyHit(grid, plan, trunkBox(plan, SMALLER))
			if still ~= nil then
				return false, still
			end
			scalePlan(plan, SMALLER)
		end
	end
	if plan.width ~= nil and plan.width > plan.oldWidth then
		plan.keptFor = newlyHit(grid, plan, { cf = plan.trunkCf, size = plan.trunkSize })
		if plan.keptFor ~= nil then
			local _, height = M.proxyFor(plan.asset, plan.height)
			sizeCollider(plan, plan.oldWidth, height)
			plan.limit = "building"
		end
	end
	return true, nil
end

local function surveyVillages(opts, segments, segmentCounts)
	if opts.sectors ~= nil or opts.templates then
		return fail("villages = true does not go together with sectors or templates")
	elseif workspace:FindFirstChild(VILLAGES) == nil then
		return fail("workspace." .. VILLAGES .. " is missing")
	end
	local trees, found = readVillages()
	local report = {
		ok = true,
		trees = #trees,
		marked = 0,
		counts = {},
		clamped = 0,
		keptOldWidth = 0,
		floorCases = 0,
		floorList = {},
		widest = {},
		tooWide = 0,
		withoutTrunk = 0,
		unmapped = 0,
		unmappedNames = found.unmapped,
		untouched = found.untouched,
		extraParts = found.extra,
		segments = segmentCounts,
		collideMeshes = 0,
		skippedCollide = 0,
		skippedCollideList = {},
		blocked = 0,
		blockedList = {},
		scaled = 0,
		scaledList = {},
		tilted = 0,
		tiltedList = {},
		keptForBuilding = 0,
		keptForBuildingList = {},
	}
	for _, count in found.unmapped do
		report.unmapped += count
	end
	local function note(key, tree, extra)
		local plan = tree.plan
		report[key] += 1
		table.insert(
			report[key .. "List"],
			string.format(
				"%s: %s at %.1f, %.1f, %.1f%s",
				tree.sector,
				tree.name,
				plan.x,
				plan.bottom,
				plan.z,
				extra
			)
		)
	end
	local grid, open = M.newGrid(), {}
	for _, tree in trees do
		breathe()
		if tree.marked then
			report.marked += 1
			continue
		end
		tree.plan = planVillageTree(tree, segments)
		if tree.plan.collide then
			report.collideMeshes += 1
			if tree.trunk == nil or not tree.trunk.CanCollide then
				note("skippedCollide", tree, "")
				continue
			end
		end
		grid.want(areaOf(trunkBox(tree.plan, 1)))
		if tree.trunk ~= nil then
			grid.want(areaOf({ cf = tree.plan.trunkCf, size = tree.plan.trunkSize }))
		end
		table.insert(open, tree)
	end
	report.obstacles = collectObstacles(grid)
	local jobs, colliders, limit = {}, {}, opts.maxTrunk or MAX_TRUNK
	for _, tree in open do
		breathe()
		local plan = tree.plan
		local fits, part = fitTree(tree, grid)
		if not fits then
			note("blocked", tree, ", in the way: " .. tostring(part))
			continue
		end
		if plan.scale ~= 1 then
			note("scaled", tree, ", in the way: " .. (plan.reason or "recorded"))
		end
		if plan.tilt > TILT then
			note("tilted", tree, string.format(", %.0f degrees", plan.tilt))
		end
		if plan.keptFor ~= nil then
			note("keptForBuilding", tree, ", in the way: " .. plan.keptFor)
		end
		table.insert(jobs, tree)
		report.counts[tree.name] = report.counts[tree.name] or {}
		report.counts[tree.name][plan.asset] = (report.counts[tree.name][plan.asset] or 0) + 1
		if plan.width == nil then
			report.withoutTrunk += 1
		else
			noteCollider(report, colliders, tree, limit)
		end
	end
	listWidest(report, colliders)
	return report, jobs, {}
end

-- Reads everything and writes nothing -> report, jobs, template jobs; or a failure.
local function survey(opts)
	if game:GetService("RunService"):IsRunning() then
		return fail("run this in Edit mode, not during a playtest")
	end
	local nature = workspace:FindFirstChild(NATURE)
	if nature == nil then
		return fail("workspace." .. NATURE .. " is missing")
	end
	local segments, segmentCounts, problem = readPaths(nature)
	if segments == nil then
		return fail(problem)
	end
	if opts.villages then
		return surveyVillages(opts, segments, segmentCounts)
	end
	local trees, unknown = readTrees(nature)
	local wanted = nil
	if opts.sectors ~= nil then
		wanted = {}
		for _, id in opts.sectors do
			local parts = string.split(id, "/")
			local root = if table.find(REALMS, parts[1]) then nature:FindFirstChild(parts[1]) else nil
			if #parts ~= 2 or root == nil or root:FindFirstChild(parts[2]) == nil then
				return fail("unknown sector " .. tostring(id) .. ', use "humans/Sektor_XX_YY"')
			end
			wanted[id] = true
		end
	end
	local limit = opts.maxTrunk or MAX_TRUNK
	local report = {
		ok = true,
		trees = 0,
		marked = 0,
		counts = {},
		clamped = 0,
		keptOldWidth = 0,
		floorCases = 0,
		floorList = {},
		widest = {},
		tooWide = 0,
		withoutTrunk = 0,
		unmapped = 0,
		unmappedList = {},
		segments = segmentCounts,
		templates = {},
	}
	local jobs, templateJobs, colliders = {}, {}, {}
	local function unmapped(text)
		report.unmapped += 1
		if #report.unmappedList < LIST then
			table.insert(report.unmappedList, text)
		end
	end
	for _, text in unknown do
		if wanted == nil or wanted[string.match(text, "^[^:]+")] then
			unmapped(text)
		end
	end
	for _, tree in trees do
		breathe()
		if wanted ~= nil and not wanted[tree.sector] then
			continue
		end
		report.trees += 1
		if tree.marked then
			report.marked += 1
			continue
		end
		local plan = planTree(tree, segments)
		if plan == nil then
			unmapped(tree.sector .. ": " .. tree.part.Name)
			continue
		end
		tree.plan = plan
		table.insert(jobs, tree)
		report.counts[tree.name] = report.counts[tree.name] or {}
		report.counts[tree.name][plan.asset] = (report.counts[tree.name][plan.asset] or 0) + 1
		if plan.width == nil then
			report.withoutTrunk += 1
			continue
		end
		noteCollider(report, colliders, tree, limit)
	end
	listWidest(report, colliders)
	local learned = learnNames(trees)
	for _, part in templateParts() do
		local entry: any = { template = part.Name, realm = part:GetAttribute("Realm") }
		table.insert(report.templates, entry)
		if part:GetAttribute("Spielzeug") == true then
			entry.marked = true
			continue
		end
		local plan = planTemplate(part, learned)
		if plan == nil then
			entry.asset = "unmapped"
			unmapped(TEMPLATES .. "." .. part.Name)
			continue
		end
		entry.name, entry.asset = plan.name or "by family", plan.asset
		entry.height, entry.trunk = round(plan.height), round(plan.width)
		-- Client trunks grow with the tree; the forest rules keep their own distance to paths.
		entry.trunkAtScaleMax = round(plan.width * (part:GetAttribute("ScaleMax") or 1))
		if opts.templates then
			report.tooWide += if plan.width > limit then 1 else 0
			table.insert(templateJobs, { part = part, plan = plan })
		end
	end
	return report, jobs, templateJobs
end

-- ---------------------------------------------------------------------------------------------- change

local function loadMesh(asset)
	local spec = ASSETS[asset] or PLANTS[asset]
	local ok, model = pcall(function()
		return game:GetService("InsertService"):LoadAsset(spec[1])
	end)
	if not ok or model == nil then
		return nil, string.sub(tostring(model), 1, 160)
	end
	local found = {}
	for _, part in model:GetDescendants() do
		if part:IsA("MeshPart") then
			table.insert(found, part)
		end
	end
	if #found ~= 1 then
		return nil, string.format("%d MeshParts, exactly one is needed", #found)
	end
	local part = found[1]
	local hx, hy, hz = halfExtents(part.CFrame, part.Size)
	local ratio = (math.max(hx, hz) / hy) / (spec[3] / spec[2])
	if ratio < 0.85 or ratio > 1.18 then
		return nil, "the proportions differ from the spec: other upload or not upright"
	end
	return { part = part, height = 2 * hy, crown = 2 * math.max(hx, hz) }, nil
end

-- Every mesh of the jobs -> { [asset] = mesh }, or nil and the problem.
local function loadMeshes(lists)
	local meshes = {}
	for _, list in lists do
		for _, job in list do
			local asset = job.plan.asset
			if meshes[asset] == nil then
				local mesh, reason = loadMesh(asset)
				if mesh == nil then
					local id = (ASSETS[asset] or PLANTS[asset])[1]
					return nil, string.format("%s (%d): %s", asset, id, tostring(reason))
				end
				meshes[asset] = mesh
			end
		end
	end
	return meshes, nil
end

local function childFolder(parent, name)
	local folder = parent:FindFirstChild(name)
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = name
		folder.Parent = parent
	end
	return folder
end

-- sample(part) keeps one bare copy of the old mesh, restore() needs it for ApplyMesh.
local function newSamples()
	return function(part)
		if part:GetAttribute("ToyVorMesh") ~= nil then
			return
		end
		local folder = childFolder(game:GetService("ServerStorage"), SAMPLES)
		local name = "Mesh_" .. meshNumber(part.MeshId)
		if folder:FindFirstChild(name) ~= nil then
			return
		end
		local copy = part:Clone()
		for _, child in copy:GetChildren() do
			child:Destroy()
		end
		for _, tag in copy:GetTags() do
			copy:RemoveTag(tag)
		end
		for key in copy:GetAttributes() do
			copy:SetAttribute(key, nil)
		end
		copy.Name = name
		copy.Parent = folder
	end
end

-- backup(look, mesh number) -> name of its only copy in ServerStorage
local function newBackup()
	local storage = game:GetService("ServerStorage")
	local folder = storage:FindFirstChild(BACKUP)
	local known, count = {}, 0
	for _, look in if folder then folder:GetChildren() else {} do
		known[look:GetAttribute("Key")] = look.Name
		count += 1
	end
	return function(look, number)
		local key = table.concat({
			number,
			tostring(look.ColorMap),
			tostring(look.NormalMap),
			tostring(look.RoughnessMap),
			tostring(look.MetalnessMap),
		}, "|")
		if known[key] == nil then
			if folder == nil then
				folder = Instance.new("Folder")
				folder.Name = BACKUP
				folder.Parent = storage
			end
			count += 1
			local copy = look:Clone()
			copy.Name = "Look_" .. count
			copy:SetAttribute("Key", key)
			copy:SetAttribute("OldName", look.Name)
			copy.Parent = folder
			known[key] = copy.Name
		end
		return known[key]
	end
end

local function swapMesh(part, plan, mesh, backup)
	if part:GetAttribute("ToyVorMesh") == nil then
		part:SetAttribute("ToyVorSize", part.Size)
		part:SetAttribute("ToyVorColor", part.Color)
		part:SetAttribute("ToyVorCFrame", part.CFrame)
		if part.TextureID ~= "" then
			part:SetAttribute("ToyVorTexture", part.TextureID)
		end
		part:SetAttribute("ToyVorMesh", part.MeshId) -- last: it says that the record is complete
	end
	local number = meshNumber(part:GetAttribute("ToyVorMesh"))
	for _, look in part:GetChildren() do
		if look:IsA("SurfaceAppearance") then
			local ok, tint = pcall(function()
				return look.Color
			end)
			if ok and tint ~= nil and tint ~= WHITE then
				part:SetAttribute("ToyVorLookColor", tint)
			end
			part:SetAttribute("ToyVorLook", backup(look, number))
			look:Destroy()
		end
	end
	part:ApplyMesh(mesh.part)
	part.Size = mesh.part.Size * (plan.height / mesh.height)
	local stand = plan.stand
		or CFrame.new(plan.x, plan.bottom + plan.height / 2, plan.z) * CFrame.Angles(0, yawOf(plan.cf), 0)
	part.CFrame = stand * mesh.part.CFrame.Rotation
	part.Color = plan.color or WHITE
	part.TextureID = ""
end

local function mark(part)
	part:SetAttribute("Repaired", 2)
	part:SetAttribute("Spielzeug", true)
end

local function changeTree(tree, mesh, backup)
	local part, trunk, plan = tree.part, tree.trunk, tree.plan
	if trunk ~= nil and part:GetAttribute("ToyVorTrunkCFrame") == nil then
		part:SetAttribute("ToyVorTrunkSize", trunk.Size)
		part:SetAttribute("ToyVorTrunkCFrame", trunk.CFrame)
	end
	if plan.scale ~= nil then
		part:SetAttribute("ToyVorScale", plan.scale)
	end
	if plan.collide then
		part:SetAttribute("ToyVorCollide", true)
	end
	swapMesh(part, plan, mesh, backup)
	if trunk ~= nil then
		trunk.Size = plan.trunkSize
		trunk.CFrame = plan.trunkCf
	end
	if plan.collide then
		part.CanCollide = false -- the trunk is solid
	end
	mark(part)
end

local function changeTemplate(part, plan, mesh, backup)
	if part:GetAttribute("ToyVorTrunkSize") == nil then
		local width, height = part:GetAttribute("Trunk") or 0, part:GetAttribute("TrunkHeight") or 0
		part:SetAttribute("ToyVorPaint", part:GetAttribute("Paint") == true)
		part:SetAttribute("ToyVorTrunkSize", Vector3.new(height, width, width))
	end
	swapMesh(part, plan, mesh, backup)
	part:SetAttribute("Crown", mesh.crown * plan.height / mesh.height)
	part:SetAttribute("Trunk", plan.width)
	part:SetAttribute("TrunkHeight", plan.trunkHeight)
	part:SetAttribute("Paint", false)
	mark(part)
end

-- ---------------------------------------------------------------------------------------------- shrubs, showcase, floor

-- A mode is { survey -> report, jobs { part, plan, .. }; change, remaining, recorded, finish? }.
local MODES = {}

local function add(list, name)
	list[name] = (list[name] or 0) + 1
end

local function noteAt(report, key, where, name, at, extra)
	report[key] += 1
	table.insert(
		report[key .. "List"],
		string.format("%s: %s at %.1f, %.1f, %.1f%s", where, name, at.X, at.Y, at.Z, extra)
	)
end

local function showcaseFolder(name)
	local showcase = workspace:FindFirstChild(SHOWCASE)
	local village = showcase and showcase:FindFirstChild(SHOWCASE_VILLAGE)
	return village and village:FindFirstChild(name)
end

-- The planted trees and plants of the showcase are no obstacles, the rest of it is.
local function plantedShowcase()
	local out = {}
	for _, name in { "Wald", "Boden" } do
		local folder = showcaseFolder(name)
		if folder ~= nil then
			out[folder] = true
		end
	end
	return out
end

-- Every shrub of the three places { part, name, sector, asset, tint, marked }, and what else looks like one.
local function readShrubs()
	local shrubs, found = {}, { unmapped = {}, extra = {}, onlyCounted = {}, treePass = 0 }
	local function visit(inst, sector, place)
		breathe()
		if COUNT_ONLY[inst.Name] then
			sector, place = inst.Name, "count"
			found.onlyCounted[sector] = found.onlyCounted[sector] or {}
		elseif place ~= "showcase" and OUTSIDE[inst.Name] then
			return
		end
		local kind = if inst:IsA("MeshPart") then M.shrubKind(inst.Name) else nil
		if place == "count" then
			if (kind == "shrub" or kind == "unmapped") and not inst:GetAttribute("Spielzeug") then
				add(found.onlyCounted[sector], inst.Name)
			end
		elseif kind == "shrub" then
			local asset, tint = M.shrubAssetFor(inst.Name)
			local marked = inst:GetAttribute("Spielzeug") == true
			if asset == SAPLING and place ~= "showcase" then
				found.treePass += if marked then 0 else 1 -- a tree there, see FAMILY and VILLAGE
			else
				table.insert(shrubs, {
					part = inst,
					name = inst.Name,
					sector = sector,
					asset = asset,
					tint = tint,
					marked = marked,
				})
			end
		elseif kind == "extra" then
			add(found.extra, inst.Name)
		elseif kind == "unmapped" then
			add(found.unmapped, inst.Name)
		end
		for _, child in inst:GetChildren() do
			visit(child, sector, place)
		end
	end
	for _, name in { NATURE, VILLAGES } do
		local root = workspace:FindFirstChild(name)
		for _, child in if root then root:GetChildren() else {} do
			visit(child, name .. "." .. child.Name, "place")
		end
	end
	local boden = showcaseFolder("Boden")
	if boden ~= nil then
		visit(boden, SHOWCASE .. "." .. SHOWCASE_VILLAGE, "showcase")
	end
	for name in COUNT_ONLY do
		local folder = workspace:FindFirstChild(name)
		if folder ~= nil then
			visit(folder, name, "count")
		end
	end
	return shrubs, found
end

-- Old height, foot and yaw. contained = the scale at which the new shrub is nowhere wider than the old one.
local function planShrub(shrub)
	local part, spec = shrub.part, PLANTS[shrub.asset] or ASSETS[shrub.asset]
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local height, foot, turn, tilt = standing(cf, size)
	local plan = {
		asset = shrub.asset,
		color = shrub.tint,
		cf = cf,
		bottom = foot.Y,
		foot = foot,
		tilt = tilt,
		fullHeight = height,
		fullWidth = spec[3] / spec[2] * height,
		base = turn + foot,
		oldBox = { cf = cf, size = size },
	}
	local hx, _, hz = halfExtents(plan.base:Inverse() * cf, size)
	plan.contained = 2 * math.min(hx, hz) / plan.fullWidth
	return plan
end

local function shrubBox(plan)
	local width, height = plan.fullWidth, plan.fullHeight
	return { cf = plan.base * CFrame.new(0, height / 2, 0), size = Vector3.new(width, height, width) }
end

MODES.shrubs = {
	survey = function()
		if workspace:FindFirstChild(NATURE) == nil and workspace:FindFirstChild(VILLAGES) == nil then
			return fail("workspace." .. NATURE .. " and workspace." .. VILLAGES .. " are missing")
		end
		local shrubs, found = readShrubs()
		local report = {
			ok = true,
			shrubs = #shrubs,
			marked = 0,
			mapped = 0,
			counts = {},
			places = {},
			unmapped = 0,
			unmappedNames = found.unmapped,
			extraParts = found.extra,
			onlyCounted = found.onlyCounted,
			treePass = found.treePass,
			blocked = 0,
			blockedList = {},
			scaled = 0,
			scaledList = {},
			tilted = 0,
		}
		for _, count in found.unmapped do
			report.unmapped += count
		end
		local grid, open = M.newGrid(), {}
		for _, shrub in shrubs do
			breathe()
			if shrub.marked then
				report.marked += 1
				continue
			end
			shrub.plan = planShrub(shrub)
			if shrub.plan.contained < 1 then
				grid.want(areaOf(shrubBox(shrub.plan)))
			end
			table.insert(open, shrub)
		end
		report.obstacles = collectObstacles(grid, plantedShowcase())
		local jobs = {}
		for _, shrub in open do
			breathe()
			local plan, reason = shrub.plan, nil
			plan.scale = shrub.part:GetAttribute("ToyVorScale")
			if plan.scale == nil then
				reason = if plan.contained < 1 then newlyHit(grid, plan, shrubBox(plan)) else nil
				plan.scale = if reason then plan.contained else 1
			end
			if plan.scale < SHRUB_SMALLEST then
				local extra = ", in the way: " .. tostring(reason)
				noteAt(report, "blocked", shrub.sector, shrub.name, plan.foot, extra)
				continue
			elseif plan.scale ~= 1 then
				local extra = string.format(", %.2f, in the way: %s", plan.scale, reason or "recorded")
				noteAt(report, "scaled", shrub.sector, shrub.name, plan.foot, extra)
			end
			report.tilted += if plan.tilt > TILT then 1 else 0
			plan.height = plan.fullHeight * plan.scale
			plan.stand = plan.base * CFrame.new(0, plan.height / 2, 0)
			report.mapped += 1
			report.counts[shrub.name] = report.counts[shrub.name] or {}
			add(report.counts[shrub.name], plan.asset)
			add(report.places, shrub.sector)
			table.insert(jobs, shrub)
		end
		return report, jobs
	end,
	change = function(shrub, mesh, backup, sample)
		sample(shrub.part)
		shrub.part:SetAttribute("ToyVorScale", shrub.plan.scale)
		swapMesh(shrub.part, shrub.plan, mesh, backup)
		shrub.part:SetAttribute("Spielzeug", true)
	end,
	remaining = function()
		local count = 0
		for _, shrub in (readShrubs()) do
			count += if shrub.marked then 0 else 1
		end
		return count
	end,
	recorded = function()
		local parts = {}
		for _, shrub in (readShrubs()) do
			if shrub.part:GetAttribute("ToyVorMesh") ~= nil then
				table.insert(parts, shrub.part)
			end
		end
		return parts
	end,
}

-- Which crown belongs to which trunk. Both are lists of { x, z, bottom, height }, crowns also with reach. vr_showcase
-- gives a trunk the bottom of its crown and 0.4 of its height; that decides between trunks that stand close together,
-- the distance decides the rest. -> { [index of the crown] = index of the trunk }
function M.groupCrowns(stems, crowns)
	local out = {}
	for i, crown in crowns do
		local best, bestCost = nil, math.huge
		for k, stem in stems do
			local away = math.sqrt((stem.x - crown.x) ^ 2 + (stem.z - crown.z) ^ 2)
			if away <= math.max(8, crown.reach) then
				local cost = away
					+ (if math.abs(stem.bottom - crown.bottom) > 0.1 then 50 else 0)
					+ (if math.abs(stem.height - 0.4 * crown.height) > 0.1 then 50 else 0)
				if cost < bestCost then
					best, bestCost = k, cost
				end
			end
		end
		out[i] = best
	end
	return out
end

local function crownStore()
	local folder = game:GetService("ServerStorage"):FindFirstChild(CROWNS)
	return folder and folder:FindFirstChild(SHOWCASE_VILLAGE)
end

-- Trunks { part, crowns, group, marked }, crowns without a trunk, other names, the highest group number. A tree that a
-- run has begun is put together from its group number; its surplus crowns may already be in the store.
local function readForest(wald)
	local stems, crowns, others, highest = {}, {}, {}, 0
	local function read(part, stored)
		local size = part:GetAttribute("ToyVorSize") or part.Size
		local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
		local hx, hy, hz = halfExtents(cf, size)
		local at, group = cf.Position, part:GetAttribute("ToyVorGruppe")
		highest = math.max(highest, group or 0)
		return {
			part = part,
			cf = cf,
			x = at.X,
			z = at.Z,
			bottom = at.Y - hy,
			height = 2 * hy,
			reach = math.max(hx, hz),
			group = group,
			stored = stored,
			marked = part:GetAttribute("Spielzeug") == true,
			crowns = {},
		}
	end
	for _, part in wald:GetChildren() do
		breathe()
		if part.Name == "Stamm" and part:IsA("BasePart") then
			table.insert(stems, read(part, false))
		elseif part.Name == "Krone" and part:IsA("MeshPart") then
			table.insert(crowns, read(part, false))
		else
			add(others, part.Name)
		end
	end
	local store = crownStore()
	for _, part in if store then store:GetChildren() else {} do
		table.insert(crowns, read(part, true))
	end
	local byGroup, freeStems, freeCrowns, lone = {}, {}, {}, 0
	for _, stem in stems do
		if stem.group ~= nil then
			byGroup[stem.group] = stem
		else
			table.insert(freeStems, stem)
		end
	end
	for _, crown in crowns do
		local stem = byGroup[crown.group or 0]
		if stem ~= nil then
			table.insert(stem.crowns, crown)
		elseif crown.stored or crown.marked then
			lone += 1
		else
			table.insert(freeCrowns, crown)
		end
	end
	local owner = M.groupCrowns(freeStems, freeCrowns)
	for i, crown in freeCrowns do
		if owner[i] ~= nil then
			table.insert(freeStems[owner[i]].crowns, crown)
		else
			lone += 1
		end
	end
	return stems, lone, others, highest
end

-- Does the edge of a trunk with this radius stand on a path? The paths of the showcase are painted ground.
local function onPath(foot, radius)
	for i = 0, 7 do
		local a = i * math.pi / 4
		local x, z = foot.X + math.cos(a) * radius, foot.Z + math.sin(a) * radius
		local material = groundMaterial(x, foot.Y, z)
		if material ~= nil and PATH_MATERIALS[material.Name] then
			return true
		end
	end
	return false
end

local function planForestTree(stem)
	local keeper, begun, top = nil, false, -math.huge
	for _, crown in stem.crowns do
		top = math.max(top, crown.bottom + crown.height)
		if crown.part:GetAttribute("ToyVorMesh") ~= nil then
			keeper, begun = crown, true
		elseif keeper == nil or (not begun and crown.height > keeper.height) then
			keeper = crown
		end
	end
	stem.keeper = keeper
	local foot = Vector3.new(stem.x, stem.bottom, stem.z)
	local plan = {
		asset = SILVERLEAF,
		cf = keeper.cf,
		bottom = stem.bottom,
		foot = foot,
		fullHeight = top - stem.bottom,
		base = CFrame.new(foot) * CFrame.Angles(0, yawOf(keeper.cf), 0),
		oldBox = { cf = stem.part.CFrame, size = stem.part.Size },
	}
	-- vr_showcase keeps the invisible trunk PATH_ROOM away from the edge of every path.
	local half = (M.proxyFor(SILVERLEAF, plan.fullHeight)) / 2
	local room = M.upright(stem.part.CFrame, stem.part.Size).width / 2 + PATH_ROOM
	plan.pathScale = if half > room and onPath(foot, half) then room / half else 1
	return plan
end

-- The largest of FOREST_STEPS at which the visible trunk fits -> scale, reason; or nil, reason.
local function fitForestTree(plan, grid)
	local reason = if plan.pathScale < 1 then "path" else nil
	if plan.pathScale < FOREST_STEPS[#FOREST_STEPS] then
		return nil, reason
	end
	for _, step in FOREST_STEPS do
		local scale = math.min(step, plan.pathScale)
		local hit = newlyHit(grid, plan, trunkBox(plan, scale))
		if hit == nil then
			return scale, reason
		end
		reason = hit
	end
	return nil, reason
end

MODES.showcase = {
	survey = function()
		local wald = showcaseFolder("Wald")
		if wald == nil then
			return fail("workspace." .. SHOWCASE .. "." .. SHOWCASE_VILLAGE .. ".Wald is missing")
		end
		local stems, lone, others, highest = readForest(wald)
		local report = {
			ok = true,
			trees = #stems,
			marked = 0,
			mapped = 0,
			asset = SILVERLEAF,
			surplusCrowns = 0,
			loneCrowns = lone,
			withoutCrown = 0,
			withoutCrownList = {},
			unmappedNames = others,
			blocked = 0,
			blockedList = {},
			scaled = 0,
			scaledList = {},
			widestTrunk = 0,
		}
		local grid, open = M.newGrid(), {}
		for _, stem in stems do
			breathe()
			if stem.marked then
				report.marked += 1
			elseif #stem.crowns == 0 then
				local at = Vector3.new(stem.x, stem.bottom, stem.z)
				noteAt(report, "withoutCrown", "Wald", "Stamm", at, "")
			else
				stem.plan = planForestTree(stem)
				grid.want(areaOf(trunkBox(stem.plan, 1)))
				table.insert(open, stem)
			end
		end
		report.obstacles = collectObstacles(grid, plantedShowcase())
		local jobs = {}
		for _, stem in open do
			breathe()
			local plan, reason = stem.plan, "recorded"
			plan.scale = stem.keeper.part:GetAttribute("ToyVorScale")
			if plan.scale == nil then
				plan.scale, reason = fitForestTree(plan, grid)
			end
			if plan.scale == nil then
				noteAt(report, "blocked", "Wald", "Stamm", plan.foot, ", in the way: " .. tostring(reason))
				continue
			elseif plan.scale ~= 1 then
				local extra = string.format(", %.2f, in the way: %s", plan.scale, tostring(reason))
				noteAt(report, "scaled", "Wald", "Stamm", plan.foot, extra)
			end
			plan.height = plan.fullHeight * plan.scale
			plan.stand = plan.base * CFrame.new(0, plan.height / 2, 0)
			local width = M.proxyFor(plan.asset, plan.height)
			report.widestTrunk = math.max(report.widestTrunk, round(width))
			report.mapped += 1
			report.surplusCrowns += #stem.crowns - 1
			if stem.group == nil then
				highest += 1
			end
			stem.number = stem.group or highest
			table.insert(jobs, stem)
		end
		return report, jobs
	end,
	change = function(stem, mesh, backup, sample)
		-- The trunk after its crowns: a number without a trunk means that the crown is still free.
		for _, crown in stem.crowns do
			crown.part:SetAttribute("ToyVorGruppe", stem.number)
		end
		stem.part:SetAttribute("ToyVorGruppe", stem.number)
		local keeper = stem.keeper.part
		sample(keeper)
		keeper:SetAttribute("ToyVorScale", stem.plan.scale)
		swapMesh(keeper, stem.plan, mesh, backup)
		keeper:SetAttribute("Spielzeug", true)
		for _, crown in stem.crowns do
			if crown ~= stem.keeper and not crown.stored then
				local storage = game:GetService("ServerStorage")
				crown.part.Parent = childFolder(childFolder(storage, CROWNS), SHOWCASE_VILLAGE)
			end
		end
		stem.part:SetAttribute("Spielzeug", true)
	end,
	remaining = function()
		local count = 0
		for _, stem in (readForest(showcaseFolder("Wald"))) do
			count += if stem.marked then 0 else 1
		end
		return count
	end,
	recorded = function()
		local wald, parts = showcaseFolder("Wald"), {}
		if wald == nil then
			return nil, "workspace." .. SHOWCASE .. "." .. SHOWCASE_VILLAGE .. ".Wald is missing"
		end
		for _, part in wald:GetChildren() do
			if part.Name == "Krone" and part:GetAttribute("ToyVorMesh") ~= nil then
				table.insert(parts, part)
			end
		end
		return parts
	end,
	-- The surplus crowns come back to their trunks. Those of a forest that was built anew since then stay in the store.
	finish = function(result)
		local wald, store, groups = showcaseFolder("Wald"), crownStore(), {}
		for _, part in wald:GetChildren() do
			if part.Name == "Stamm" and part:GetAttribute("ToyVorGruppe") ~= nil then
				groups[part:GetAttribute("ToyVorGruppe")] = true
			end
		end
		result.crowns, result.crownsLeft = 0, 0
		for _, part in if store then store:GetChildren() else {} do
			if groups[part:GetAttribute("ToyVorGruppe")] then
				part.Parent = wald
				result.crowns += 1
			else
				result.crownsLeft += 1
			end
		end
		for _, name in { "Stamm", "Krone" } do -- the trunks first, see change
			for _, part in wald:GetChildren() do
				if part.Name == name then
					part:SetAttribute("Spielzeug", nil)
					part:SetAttribute("ToyVorGruppe", nil)
				end
			end
		end
		if store ~= nil and result.crownsLeft == 0 then
			local parent = store.Parent
			store:Destroy()
			if #parent:GetChildren() == 0 then
				parent:Destroy()
			end
		end
	end,
}

local function floorTemplates()
	local folder = game:GetService("ReplicatedStorage"):FindFirstChild(TEMPLATES)
	local list, others = {}, {}
	for _, part in if folder then folder:GetChildren() else {} do
		if part:IsA("MeshPart") and FLOOR[part.Name] ~= nil then
			table.insert(list, part)
		elseif part:IsA("MeshPart") and string.match(part.Name, "^Baum_%d+$") == nil then
			table.insert(others, part.Name)
		end
	end
	table.sort(others)
	return list, others, folder
end

MODES.floor = {
	survey = function()
		local list, others, folder = floorTemplates()
		if folder == nil then
			return fail("ReplicatedStorage." .. TEMPLATES .. " is missing: vr_forestscatter.bake() makes it")
		end
		local report = { ok = true, templates = #list, marked = 0, mapped = 0, counts = {}, keptOld = others }
		local jobs = {}
		for _, part in list do
			if part:GetAttribute("Spielzeug") == true then
				report.marked += 1
				continue
			end
			local row = FLOOR[part.Name]
			local height = PLANTS[row[1]][2] * row[2]
			report.mapped += 1
			report.counts[part.Name] = row[1]
			-- A template stands with the middle of its bottom on the origin.
			local stand = CFrame.new(0, height / 2, 0)
			local plan = { asset = row[1], color = row[3], height = height, stand = stand }
			table.insert(jobs, { part = part, plan = plan })
		end
		return report, jobs
	end,
	change = function(job, mesh, backup, sample)
		sample(job.part)
		swapMesh(job.part, job.plan, mesh, backup)
		job.part:SetAttribute("Spielzeug", true)
	end,
	remaining = function()
		local count = 0
		for _, part in (floorTemplates()) do
			count += if part:GetAttribute("Spielzeug") == true then 0 else 1
		end
		return count
	end,
	recorded = function()
		local parts = {}
		for _, part in (floorTemplates()) do
			if part:GetAttribute("ToyVorMesh") ~= nil then
				table.insert(parts, part)
			end
		end
		return parts
	end,
}

-- opts -> mode or nil, problem or nil
local function modeOf(opts)
	local found, count = nil, 0
	for name, mode in MODES do
		if opts[name] then
			found = mode
			count += 1
		end
	end
	if found == nil then
		return nil, nil
	elseif count > 1 or opts.villages or opts.templates or opts.sectors ~= nil then
		return nil, "shrubs, showcase and floor each need a run of their own"
	elseif game:GetService("RunService"):IsRunning() then
		return nil, "run this in Edit mode, not during a playtest"
	end
	return found, nil
end

function M.dryRun(opts)
	opts = opts or {}
	local mode, problem = modeOf(opts)
	if problem ~= nil then
		return fail(problem)
	end
	local report = if mode then mode.survey() else survey(opts)
	return report
end

local function applyMode(mode, opts)
	local report, jobs = mode.survey()
	if not report.ok then
		return report
	end
	local meshes, problem = loadMeshes({ jobs })
	if meshes == nil then
		return fail(problem)
	end
	local backup, sample = newBackup(), newSamples()
	report.changed = 0
	local ok, reason = pcall(function()
		for _, job in jobs do
			mode.change(job, meshes[job.plan.asset], backup, sample)
			report.changed += 1
			if report.changed % (opts.batch or 50) == 0 then
				task.wait()
			end
		end
	end)
	if not ok then
		report.ok, report.error = false, "stopped, run apply again: " .. tostring(reason)
	end
	report.remaining = mode.remaining()
	return report
end

-- ToyVorMesh goes last: while it is there a second restore starts this part again.
local function restorePart(part, samples, looks)
	part:SetAttribute("Spielzeug", nil)
	part:ApplyMesh(samples[meshNumber(part:GetAttribute("ToyVorMesh"))])
	part.Size = part:GetAttribute("ToyVorSize")
	part.CFrame = part:GetAttribute("ToyVorCFrame")
	part.Color = part:GetAttribute("ToyVorColor")
	part.TextureID = part:GetAttribute("ToyVorTexture") or ""
	local look = part:GetAttribute("ToyVorLook")
	if look ~= nil and part:FindFirstChildOfClass("SurfaceAppearance") == nil then
		local copy = looks[look]:Clone()
		copy.Name = copy:GetAttribute("OldName") or "SurfaceAppearance"
		copy:SetAttribute("Key", nil)
		copy:SetAttribute("OldName", nil)
		pcall(function()
			copy.Color = part:GetAttribute("ToyVorLookColor") or WHITE
		end)
		copy.Parent = part
	end
	for _, key in RECORD do
		part:SetAttribute(key, nil)
	end
end

function M.restore(opts)
	local mode, problem = modeOf(opts or {})
	if mode == nil then
		return fail(problem or "restore needs { shrubs = true }, { showcase = true } or { floor = true }")
	end
	local parts, missing = mode.recorded()
	if parts == nil then
		return fail(missing)
	end
	-- Everything that is needed is there before the first change.
	local storage, samples, looks = game:GetService("ServerStorage"), {}, {}
	local meshFolder, lookFolder = storage:FindFirstChild(SAMPLES), storage:FindFirstChild(BACKUP)
	for _, part in parts do
		local number, look = meshNumber(part:GetAttribute("ToyVorMesh")), part:GetAttribute("ToyVorLook")
		samples[number] = meshFolder and meshFolder:FindFirstChild("Mesh_" .. number)
		if samples[number] == nil then
			return fail("ServerStorage." .. SAMPLES .. " has no sample of mesh " .. number)
		elseif look ~= nil then
			looks[look] = lookFolder and lookFolder:FindFirstChild(look)
			if looks[look] == nil then
				return fail("ServerStorage." .. BACKUP .. "." .. look .. " is missing")
			end
		end
	end
	local result = { ok = true, restored = 0 }
	local ok, reason = pcall(function()
		for _, part in parts do
			restorePart(part, samples, looks)
			result.restored += 1
			breathe()
		end
		if mode.finish ~= nil then
			mode.finish(result)
		end
	end)
	if not ok then
		result.ok, result.error = false, "stopped, run restore again: " .. tostring(reason)
	end
	return result
end

function M.apply(opts)
	opts = opts or {}
	local mode, refused = modeOf(opts)
	if refused ~= nil then
		return fail(refused)
	elseif mode ~= nil then
		return applyMode(mode, opts)
	end
	local report, jobs, templateJobs = survey(opts)
	if not report.ok then
		return report
	end
	local limit = opts.maxTrunk or MAX_TRUNK
	if report.tooWide > 0 then
		report.ok = false
		report.error = string.format(
			"%d trunks are wider than %g studs (see widest and templates); opts.maxTrunk accepts more",
			report.tooWide,
			limit
		)
		return report
	end
	-- Every mesh is there before the first tree changes.
	local meshes, missing = loadMeshes({ jobs, templateJobs })
	if meshes == nil then
		return fail(missing)
	end
	local backup, batch = newBackup(), opts.batch or 50
	report.changed, report.changedTemplates = 0, 0
	local ok, problem = pcall(function()
		for _, tree in jobs do
			changeTree(tree, meshes[tree.plan.asset], backup)
			report.changed += 1
			if report.changed % batch == 0 then
				task.wait()
			end
		end
		for _, job in templateJobs do
			changeTemplate(job.part, job.plan, meshes[job.plan.asset], backup)
			report.changedTemplates += 1
		end
	end)
	if not ok then
		report.ok, report.error = false, "stopped, run apply again: " .. tostring(problem)
	end
	if opts.villages then
		report.remaining = 0
		for _, tree in (readVillages()) do
			report.remaining += if tree.marked then 0 else 1
		end
		return report
	end
	report.remaining, report.remainingTemplates = 0, 0
	for _, tree in (readTrees(workspace:FindFirstChild(NATURE))) do
		report.remaining += if tree.marked then 0 else 1
	end
	for _, part in templateParts() do
		report.remainingTemplates += if part:GetAttribute("Spielzeug") == true then 0 else 1
	end
	return report
end

return M
