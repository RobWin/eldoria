--!strict
-- Tests for src/server/FigureLibrary.luau on Lune's Roblox Instances with a fake asset loader, over the real
-- RosterManifest, RobeliorRaceFigureManifest and BanditFigureManifest. No Studio execution: InsertService, the welds under physics and the death tween are not covered.
-- The modular kits are tested the same way, with fake kit assets over KitManifestHumanM/F and the two
-- Robelior fragments, which the bandits wear too while none of their six figures is built. KitManifestBandit only feeds the mix() case.
-- The orc kit counts as not uploaded, except in its own cases, which load it with load(nil, ORC_KIT).
-- Subject: load(races?, orcKitId?) (a fresh module), orcKit, loadSource, manifest, raceFigures, banditFigures, banditManifest, humans, kitRules, lookData, roblox, factory, stats, weapons, profiles, voices, items, read.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local TYPES = { "OrcRaider", "DwarfOutlaw", "ElfRogue" }
local FIGURES = 11 -- built presets besides the bandits: orc, dwarf and elf man of RobeliorRaceFigureManifest, 8 elf women
local ORC_KIT = 4711 -- stands for the asset id of the orc kit
local BANDITS = 6 -- presets (and assets) of BanditFigureManifest

local function check(condition: any, message: string)
	assert(condition, message)
end

local function isBandit(raceId: string): boolean
	return string.match(raceId, "^bandit_%l$") ~= nil
end

local function raceNamed(s: any, raceId: string): any
	for _, data in { s.raceFigures, s.banditFigures, s.manifest } do
		for _, race in data.races do
			if race.id == raceId then
				return race
			end
		end
	end
	error("unknown race " .. raceId)
end

-- The cloak asset of a race, as far as FigureLibrary looks at it. Its details are tested in ClothCases.
local function fakeCloth(roblox: any, cloth: any): any
	local asset = roblox.Instance.new("Model")
	local mesh = roblox.Instance.new("MeshPart")
	mesh.Name = cloth.mesh
	mesh.Size = roblox.Vector3.new(cloth.size[1], cloth.size[2], cloth.size[3])
	roblox.Instance.new("Bone").Parent = mesh
	mesh.Parent = asset
	return asset
end

-- [race id] = cloth entry of the race manifest; the releases of the race figures decide whether there is one.
local function cloths(s: any): { [string]: any }
	local found = {}
	for _, race in s.raceFigures.races do
		found[race.id] = race.presets[1].cloth
	end
	return found
end

local function clothCount(s: any): number
	local count = 0
	for _ in cloths(s) do
		count += 1
	end
	return count
end

-- The races of the loaded assets that are no bandits.
local function builtRaces(s: any): { any }
	local races = table.clone(s.raceFigures.races)
	table.insert(races, raceNamed(s, "elf_f"))
	return races
end

-- Centres of the body parts over the floor, from the joints of the manifest.
local function partCentres(s: any, race: any): { [string]: any }
	local Vector3 = s.roblox.Vector3
	local function at(part: string, joint: string): any
		local p = race.body[part].attachments[joint .. "RigAttachment"]
		return Vector3.new(p[1], p[2], p[3])
	end
	local centres: { [string]: any } = {
		LowerTorso = Vector3.new(0, race.presets[1].hipHeight, 0) - at("LowerTorso", "Root"),
	}
	local function join(joint: string, parent: string, child: string)
		centres[child] = centres[parent] + at(parent, joint) - at(child, joint)
	end
	join("Waist", "LowerTorso", "UpperTorso")
	join("Neck", "UpperTorso", "Head")
	for _, side in { "Left", "Right" } do
		join(side .. "Shoulder", "UpperTorso", side .. "UpperArm")
		join(side .. "Elbow", side .. "UpperArm", side .. "LowerArm")
		join(side .. "Wrist", side .. "LowerArm", side .. "Hand")
		join(side .. "Hip", "LowerTorso", side .. "UpperLeg")
		join(side .. "Knee", side .. "UpperLeg", side .. "LowerLeg")
		join(side .. "Ankle", side .. "LowerLeg", side .. "Foot")
	end
	return centres
end

-- A loaded figure asset as InsertService returns it: one MeshPart per mesh of a preset, at a smaller scale than the
-- manifest, plus a script. An asset of one preset has bare names (Head, Head__2). The Robelior races lie as in their
-- file: every mesh at its place, front +Z.
local function fakeAsset(s: any, _library: any, raceId: string, stale: string?): any
	if string.match(raceId, "_kit$") then
		return s.fakeKit(s, nil, raceId)
	end
	local wearer = string.match(raceId, "^cloth_(.+)$")
	if wearer then
		return fakeCloth(s.roblox, cloths(s)[wearer])
	end
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local where: { [string]: any } = {
		LeftUpperArm = { -1, 3, 0 },
		RightUpperArm = { 1, 3, 0 },
		Head = { 0, 5, 0 },
		LeftFoot = { -0.5, 0, 0 },
	}
	local asset = Instance.new("Model")
	local holder = Instance.new("Model")
	holder.Parent = asset
	Instance.new("Script").Parent = holder
	local race = raceNamed(s, raceId)
	local centres = if string.match(raceId, "^robelior_") then partCentres(s, race) else nil
	for _, preset in race.presets do
		for partName, spec in preset.mesh do
			local size = spec[2]
			local at = where[partName] or { 0, 2, 0 }
			if centres then
				local centre = centres[string.gsub(partName, "__%d$", "")]
				local offset = spec[1]
				at = {
					-(centre.X + offset[1]) * 0.5,
					(centre.Y + offset[2]) * 0.5,
					-(centre.Z + offset[3]) * 0.5,
				}
			end
			local mesh = Instance.new("MeshPart")
			mesh.Name = if #race.presets == 1 then partName else `{preset.id}__{partName}`
			local tall = if stale == preset.id and partName == "Head" then 1.1 else 1
			mesh.Size = Vector3.new(size[1] * 0.5, size[2] * 0.5 * tall, size[3] * 0.5)
			mesh.CFrame = CFrame.new(at[1], at[2], at[3])
			mesh.Parent = holder
		end
	end
	return asset
end

-- The uploaded kit: one MeshPart per manifest mesh, at 0.28 of the manifest studs. `mode` breaks one mesh.
-- `kind`: "human_m_kit", "human_f_kit", "robelior_base_kit", "robelior_knight_kit" or "robelior_orc_kit".
local function fakeKit(s: any, mode: string?, kind: string): any
	local human = s.humans[string.gsub(kind, "_kit$", "")]
	local kitManifest = if kind == "robelior_base_kit"
		then s.robeliorBase
		elseif kind == "robelior_knight_kit" then s.robeliorKnight
		elseif kind == "robelior_orc_kit" then s.orcKit
		else human.manifest
	local broken = if kind == "robelior_base_kit"
		then "face__human_m_laugh__Head__fixed"
		elseif kind == "robelior_knight_kit" then "cape__lion_blue__UpperTorso__fixed"
		elseif kind == "robelior_orc_kit" then "belt__orc_buckle__LowerTorso__fixed"
		else `headgear__{kitManifest.race}_hood__Head__fixed`
	local body = "body__base__"
	local face = if kind == "robelior_knight_kit"
		then ""
		else `face__{kitManifest.slots.face.default}__Head__skin`
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local where: { [string]: any } = {
		[body .. "LeftUpperArm__skin"] = { -1, 3, 0 },
		[body .. "RightUpperArm__skin"] = { 1, 3, 0 },
		[face] = { 0, 5, 0 },
		[body .. "LeftFoot__skin"] = { -0.5, 0, 0 },
	}
	local asset = Instance.new("Model")
	for name, spec in kitManifest.meshes do
		local victim = name == broken
		if victim and mode == "missing" then
			continue
		end
		local at = where[name] or { 0, 2, 0 }
		for _ = 1, if victim and mode == "twice" then 2 else 1 do
			local tall = if victim and mode == "stale" then 1.1 else 1
			local mesh = Instance.new("MeshPart")
			mesh.Name = name
			mesh.Size = Vector3.new(spec.size[1] * 0.28, spec.size[2] * 0.28 * tall, spec.size[3] * 0.28)
			mesh.CFrame = CFrame.new(at[1], at[2], at[3])
			mesh.Parent = asset
		end
	end
	return asset
end

-- Libraries whose Robelior ids stay as they are; every other test runs as if that kit were not uploaded.
local keepRobelior: { [any]: boolean } = {}

-- Runs start() with synchronous threads. `load(assetId)` gives the asset, errors or yields.
local function start(s: any, library: any, load: (number) -> any): (any, { string }, any)
	if not keepRobelior[library] then
		library.KITS.Human_m_robelior.assetId = 0
		library.KITS.Human_m_robelior.knightAssetId = 0
	end
	local assets = s.roblox.Instance.new("Folder")
	local warnings: { string } = {}
	local asked: { [number]: number } = {}
	library.start({
		assets = assets,
		loadAsset = function(id: number): any
			asked[id] = (asked[id] or 0) + 1
			return load(id)
		end,
		spawn = function(fn: () -> ())
			local ok, err = coroutine.resume(coroutine.create(fn))
			assert(ok, err)
		end,
		wait = function(_seconds: number) end,
		warn = function(message: string)
			table.insert(warnings, message)
		end,
	})
	return assets:FindFirstChild("Creatures"), warnings, asked
end

local function raceOf(library: any, assetId: number): string
	if assetId == library.KITS.Human_m.assetId then
		return "human_m_kit"
	end
	if assetId == library.KITS.Human_f.assetId then
		return "human_f_kit"
	end
	if assetId == ORC_KIT then
		return "robelior_orc_kit"
	end
	local robelior = library.KITS.Human_m_robelior
	if robelior.assetId ~= 0 and assetId == robelior.assetId then
		return "robelior_base_kit"
	end
	if robelior.knightAssetId ~= 0 and assetId == robelior.knightAssetId then
		return "robelior_knight_kit"
	end
	for _, entry in library.RACES do
		if entry.assetId == assetId then
			return entry.race
		end
	end
	for raceId, cloth in library.testCloths or {} do
		if cloth.assetId == assetId then
			return "cloth_" .. raceId
		end
	end
	error("unknown asset " .. assetId)
end

-- unit() of one spawn seed, as makeEnemy gives it.
local function rolls(s: any, seed: number): (number) -> number
	return function(slot: number): number
		return s.stats.unit(seed, s.stats.KIT_STREAM + slot)
	end
end

-- The person a bandit of this seed must be, read from the real Robelior base manifest.
local function banditChoice(s: any, seed: number): any
	local unit, base = rolls(s, seed), s.robeliorBase
	local function pick(list: { any }, slot: number): any
		return list[math.floor(unit(slot) * #list) + 1]
	end
	local tones = {}
	for tone in base.skinTones do
		table.insert(tones, tone)
	end
	table.sort(tones)
	local hair = pick(base.presets, 10).hair
	return {
		face = pick(base.slots.face.order, 1),
		beard = pick(base.slots.beard.order, 2),
		hairstyle = pick(base.slots.hairstyle.order, 3),
		skinTone = pick(tones, 9),
		hair = hair,
		hairSide = hair,
		headgear = "none",
		outfit = "knight_lion",
		legs = "none",
		shins = "none",
		footwear = "none",
	}
end

-- The look of a mixed figure: its meshes with their colours, sorted.
local function look(model: any): string
	local out = {}
	for _, item in model:GetChildren() do
		if item:IsA("MeshPart") then
			table.insert(out, `{item.Name} {item.Color}`)
		end
	end
	table.sort(out)
	return table.concat(out, "\n")
end

-- The part of the real makeEnemy that chooses and places the model, over the real library and CreatureFactory.
-- creatures: the folder of published templates that VisualAssets.GetCreature reads; nil: it finds none.
local function placeEnemy(s: any, library: any, creatures: any?): (any, any, any) -> any
	local server = s.read(SERVER)
	local from = string.find(server, "\tlocal roll = EnemyStats.unit(", 1, true)
	local to = string.find(server, "\tif model then\n", from, true)
	assert(from and to, "makeEnemy changed")
	-- Lune has no Model:PivotTo and GetPivot; the pivot of a figure is its primary part.
	local body, moves = string.gsub(string.sub(server, from, to - 1), "model:PivotTo%(", "pivotTo(model, ")
	local reads
	body, reads = string.gsub(body, "model:GetPivot%(%)", "model.PrimaryPart.CFrame")
	assert(moves == 1 and reads == 1, "makeEnemy places the model once")
	return s.loadSource("return function(config, position, seed)\n" .. body .. "\treturn model\nend", {
		pivotTo = function(model: any, target: any)
			local move = target * model.PrimaryPart.CFrame:Inverse()
			for _, item in model:GetDescendants() do
				if item:IsA("BasePart") then
					item.CFrame = move * item.CFrame
				end
			end
		end,
		FigureLibrary = library,
		-- Never started: no jointed model is built.
		EnemyRigBuilder = s.loadSource(s.read("src/server/EnemyRigBuilder.luau"), {
			script = { Parent = { EnemyRigData = {} } },
			require = function(module: any): any
				return module
			end,
			Vector3 = s.roblox.Vector3,
		}),
		EnemyStats = s.stats,
		CreatureFactory = s.factory,
		VisualAssets = {
			GetCreature = function(template: string, variant: string?): any
				return creatures and creatures:FindFirstChild(`{template}_{variant}`)
			end,
		},
		CFrame = s.roblox.CFrame,
		Vector3 = s.roblox.Vector3,
	})
end

local cases: { Case } = {
	{
		name = "figures: the real manifest is usable; broken manifests are reported",
		run = function(s)
			local library = s.load()
			check(#library.manifestProblems(s.manifest) == 0, "real manifest")
			local ids = 0
			for _, race in s.manifest.races do
				ids += #race.presets
			end
			check(#s.manifest.races == 4 and ids == 32, "4 races, 32 presets")
			check(
				#library.manifestProblems(nil) == 1 and #library.manifestProblems({ races = {} }) == 1,
				"empty"
			)
			local body = {}
			for _, part in library.PARTS do
				body[part] = {}
			end
			local preset = { id = "a", hipHeight = 2, mesh = table.clone(body) }
			local bad = { id = "a", hipHeight = 0, mesh = {} }
			local problems = library.manifestProblems({
				races = { { id = "orc", body = body, presets = { preset, bad, {} :: any } } },
			})
			local text = table.concat(problems, "\n")
			for _, needle in
				{ "a: duplicate id", "a: bad hipHeight", "a: mesh Head is missing", "no valid id" }
			do
				check(string.find(text, needle, 1, true), needle)
			end
		end,
	},
	{
		name = "figures: orc, dwarf and elf man of the race manifest stand on the floor at the height of their files",
		run = function(s)
			local library = s.load()
			local races = s.raceFigures.races
			check(#races == 3 and #library.manifestProblems(s.raceFigures) == 0, "usable")
			local all = table.clone(s.manifest.races)
			table.move(races, 1, #races, #all + 1, all)
			table.move(s.banditFigures.races, 1, BANDITS, #all + 1, all)
			check(#library.manifestProblems({ races = all }) == 0, "ids unique in all manifests")
			local creatures, warnings = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			-- heightStuds of the exported JSONs; a head on the wrong neck joint or a wrong hip height misses them.
			local heights = { robelior_orc = 7.3597, robelior_dwarf = 5.3301, robelior_elf_m = 5.9824 }
			for index, race in races do
				local entry, preset = library.RACES[index], race.presets[1]
				check(entry.race == race.id and #race.presets == 1, race.id .. ": loaded")
				check(preset.id == race.id .. "_v1" and #preset.id <= 32, race.id .. ": a storable id")
				local template = creatures:FindFirstChild(`{entry.template}_{preset.id}`)
				local low, high = math.huge, -math.huge
				for key, spec in preset.mesh do
					local mesh = template:FindFirstChild("Skin_" .. key)
					check(mesh and math.abs(mesh.Size.Y - spec[2][2]) < 1e-3, `{race.id}: {key}`)
					low = math.min(low, mesh.CFrame.Position.Y - mesh.Size.Y / 2)
					high = math.max(high, mesh.CFrame.Position.Y + mesh.Size.Y / 2)
					-- The files face +Z, so every mesh is turned.
					check(mesh:FindFirstChild("SkinWeld").C0.LookVector.Z > 0.99, `{race.id}: {key} turned`)
				end
				check(math.abs(low) < 2e-3, `{race.id}: feet at {low}`)
				check(math.abs(high - heights[race.id]) < 2e-3, `{race.id}: {high} high`)
				check(template:FindFirstChild("RightHand"):FindFirstChild("RightGripAttachment"), "grip")
			end
			local dwarf = raceNamed(s, "robelior_dwarf").body
			local neck = dwarf.UpperTorso.attachments
			check(
				math.abs(neck.NeckAttachment[2] - neck.NeckRigAttachment[2] - 0.3) < 1e-3,
				"the dwarf's neck joint is lowered"
			)
		end,
	},
	{
		name = "figures: loaded assets become complete R15 templates that AssetLibrary accepts",
		run = function(s)
			local library = s.load()
			local assets: { any } = {}
			local creatures, warnings, asked = start(s, library, function(id)
				local asset = fakeAsset(s, library, raceOf(library, id))
				table.insert(assets, asset)
				return asset
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(
				#creatures:GetChildren() == FIGURES + BANDITS,
				"17 templates, got " .. #creatures:GetChildren()
			)
			for id, count in asked do
				check(count == 1, "loaded once " .. id)
			end
			local template = creatures:FindFirstChild("OrcRaider_robelior_orc_v1")
			check(template, "named <Type>_<presetId>")
			check(
				creatures:FindFirstChild("ElfRogue_elf_f_moonblade_v1"),
				"female elves are published for players"
			)
			check(template:GetAttribute("ReviewStatus") == "Approved", "approved")
			check(template:GetAttribute("Source") == library.SOURCE, "source")
			check(
				template:GetAttribute("RigStyle") == "Parts" and template:GetAttribute("RigKind") == "Biped",
				"rig"
			)
			local humanoid = template:FindFirstChildOfClass("Humanoid")
			check(humanoid and humanoid:FindFirstChildOfClass("Animator"), "animator")
			check(humanoid.BreakJointsOnDeath == false, "joints stay")
			check(template.PrimaryPart == template:FindFirstChild("HumanoidRootPart"), "primary part")
			for _, name in s.poseJoints do
				local motor = template:FindFirstChild(name, true)
				-- Forearm_L is a Goblin joint that R15 does not have.
				check(name == "Forearm_L" or (motor and motor:IsA("Motor6D")), "joint " .. name)
			end
			local head = template:FindFirstChild("Skin_Head")
			local size = raceNamed(s, "robelior_orc").presets[1].mesh.Head[2]
			check(math.abs(head.Size.Y - size[2]) < 1e-3, "size from the manifest, not from the import")
			local hand = template:FindFirstChild("RightHand")
			check(hand:FindFirstChild("RightGripAttachment"), "grip attachment")
			for _, item in template:GetDescendants() do
				check(not item:IsA("LuaSourceContainer"), "no scripts")
			end
			for _, asset in assets do
				check(not pcall(asset.GetDescendants, asset), "loaded assets are destroyed")
			end
		end,
	},
	{
		name = "figures: a hand-authored template stays; a broken preset is skipped and the others are built",
		run = function(s)
			local library = s.load()
			local hand = s.roblox.Instance.new("Model")
			hand.Name = "ElfRogue_elf_f_rosethorn_v1"
			local assets = s.roblox.Instance.new("Folder")
			local creatures = s.roblox.Instance.new("Folder")
			creatures.Name = "Creatures"
			creatures.Parent = assets
			hand.Parent = creatures
			local warnings: { string } = {}
			library.start({
				assets = assets,
				loadAsset = function(id: number): any
					return fakeAsset(s, library, raceOf(library, id), "elf_f_moonblade_v1")
				end,
				spawn = function(fn: () -> ())
					fn()
				end,
				wait = function() end,
				warn = function(message: string)
					table.insert(warnings, message)
				end,
			})
			check(creatures:FindFirstChild("ElfRogue_elf_f_rosethorn_v1") == hand, "not overwritten")
			check(creatures:FindFirstChild("ElfRogue_elf_f_moonblade_v1") == nil, "stale mesh: not published")
			check(
				#creatures:GetChildren() == FIGURES - 1 + BANDITS,
				"the rest is built, got " .. #creatures:GetChildren()
			)
			check(#warnings == 1 and string.find(warnings[1], "proportions", 1, true), "reported")
			check(
				library.spawnModel("elf", "elf_f_rosethorn_v1") == nil,
				"a hand-authored template is not ours"
			)
		end,
	},
	{
		name = "figures: preset selection is deterministic and takes loaded presets only",
		run = function(s)
			local library = s.load()
			-- Before anything is loaded: any preset of the type, so that the spawn has a stable variant.
			check(library.variantFor("OrcRaider", 0) == "robelior_orc_v1", "the orc")
			check(library.variantFor("Bandit", 0.5) == nil, "no bandit preset is built: kit or factory look")
			check(library.variantFor("Goblin", 0.5) == nil, "no figures for other types")
			check(library.spawnModel("orc", 1) == nil, "nothing loaded")
			start(s, library, function(id)
				local race = raceOf(library, id)
				if race == "bandit_a" then
					error("moderated")
				end
				return fakeAsset(s, library, race, "elf_f_moonblade_v1")
			end)
			for kind, wanted in
				{
					OrcRaider = "robelior_orc_v1",
					DwarfOutlaw = "robelior_dwarf_v1",
					ElfRogue = "robelior_elf_m_v1",
				} :: { [string]: string }
			do
				for i = 0, 99 do
					check(library.variantFor(kind, i / 100) == wanted, kind)
				end
				check(library.variantFor(kind, 0.999999) == wanted, kind .. ": upper edge")
			end
			check(library.variantFor("Bandit", 0) == "bandit_b_v1", "only built presets")
			local people: { [string]: boolean } = {}
			local count = 0
			for seed = 1, 50 do
				local a, b = library.spawnModel("elf", seed), library.spawnModel("elf", seed)
				check(a and b and a ~= b and a.Name == b.Name and a.Parent == nil, "unparented clones")
				check(a.Name ~= "ElfRogue_elf_f_moonblade_v1", "not the broken one")
				if not people[a.Name] then
					people[a.Name] = true
					count += 1
				end
			end
			check(count == 8, "the man and seven women, got " .. count)
			for _, race in { "orc", "dwarf" } do
				check(library.spawnModel(race, -3), race .. ": negative seed")
				check(library.spawnModel(race, `robelior_{race}_v1`), race .. ": by id")
			end
			check(library.spawnModel("dwarf", "robelior_orc_v1") == nil, "preset of another race")
			check(library.spawnModel("elf_f", 1), "a race of RACES")
			check(library.spawnModel("elf_m", 1) == nil and library.spawnModel("human", 1) == nil, "none")
			check(
				library.spawnModel("orc", 0 / 0) == nil and library.spawnModel("orc", nil) == nil,
				"bad seed"
			)
		end,
	},
	{
		name = "figures: an elf enemy is the man; the women are for players only, also while the man is missing",
		run = function(s)
			for _, mode in { "built", "failed" } do
				local library = s.load()
				local creatures = start(s, library, function(id)
					local race = raceOf(library, id)
					if race == "robelior_elf_m" and mode == "failed" then
						error("no access")
					end
					return fakeAsset(s, library, race)
				end)
				check(library.settled("ElfRogue") and library.isBuilt("elf_f_ivyguard_v1"), mode .. ": women")
				local place = placeEnemy(s, library, creatures)
				for seed = 1, 60 do
					local model = place({ Template = "ElfRogue" }, s.roblox.Vector3.new(1, 0, 2), seed)
					check(not string.find(model.Name, "elf_f", 1, true), mode .. ": no woman")
					check(
						(model:GetAttribute("Source") == library.SOURCE) == (mode == "built"),
						mode .. ": the figure, or the factory model without it"
					)
					if mode == "failed" then
						check(model:FindFirstChild("Body"), "factory model")
					end
				end
				local default = library.playerPreset("Elf")
				local wanted = if mode == "built" then "robelior_elf_m_v1" else "elf_f_moonblade_v1"
				check(default == wanted, mode .. ": player default")
			end
		end,
	},
	{
		name = "figures: an enemy type whose jointed model is missing is placed with its stand-in and keeps its type",
		run = function(s)
			for _, mode in { "built", "failed" } do
				local library = s.load()
				local creatures = start(s, library, function(id)
					local race = raceOf(library, id)
					if race == "robelior_orc" and mode == "failed" then
						error("no access")
					end
					return fakeAsset(s, library, race)
				end)
				local place = placeEnemy(s, library, creatures)
				for _, kind in { "Zombie", "SkeletonArcher", "ShadowCultist", "Necromancer", "OrcShaman" } do
					check(s.factory.GetTemplate(kind) == nil, kind .. ": no factory model of its own")
					local model = place({ Template = kind }, s.roblox.Vector3.new(1, 0, 2), 5)
					check(model, `{mode} {kind}: a model`)
					check(model:GetAttribute("EnemyType") == kind, `{mode} {kind}: enemy type`)
					check(model:FindFirstChildOfClass("Humanoid"), `{mode} {kind}: humanoid`)
					local figure = kind == "OrcShaman" and mode == "built"
					check(
						(model:GetAttribute("Source") == library.SOURCE) == figure,
						`{mode} {kind}: the orc figure or a factory model`
					)
				end
			end
		end,
	},
	{
		name = "figures: a failed or hanging load is retried once, warns and leaves the factory model",
		run = function(s)
			for _, mode in { "error", "hang" } do
				local library = s.load()
				keepRobelior[library] = true
				local creatures, warnings, asked = start(s, library, function()
					if mode == "hang" then
						coroutine.yield()
					end
					error("no access")
				end)
				check(creatures and #creatures:GetChildren() == 0, mode .. ": folder exists, no templates")
				for _, kind in TYPES do
					check(library.settled(kind), mode .. ": settled " .. kind)
				end
				check(library.settled("Bandit"), mode .. ": settled Bandit")
				check(library.enemyModel("Bandit", rolls(s, 1)) == nil, mode .. ": no bandit figure")
				check(library.variantFor("Bandit", 0.3) == nil, mode .. ": no bandit preset")
				check(
					asked[library.ROBELIOR_BASE_ASSET_ID] == 2
						and asked[library.ROBELIOR_KNIGHT_ASSET_ID] == 2,
					mode .. ": two attempts for both assets of the bandits"
				)
				check(
					#warnings == 8 + BANDITS + clothCount(s),
					mode .. ": one warning per asset, got " .. #warnings
				)
				check(not library.kitReady("Human") and library.librarySettled(), mode .. ": no kit")
				check(asked[library.KITS.Human_f.assetId] == 2, mode .. ": two kit attempts")
				for _, entry in library.RACES do
					check(asked[entry.assetId] == 2, mode .. ": two attempts")
				end
				for _, kind in TYPES do
					local variant = library.variantFor(kind, 0.3)
					check(variant, kind .. ": a variant")
					local model = s.factory.BuildEnemy(kind, variant, s.roblox.Vector3.new(0, 0, 0))
					check(model and model:FindFirstChild("Body"), kind .. ": factory model")
					check(model:GetAttribute("Variant") == variant, kind .. ": variant kept")
					model = s.factory.BuildEnemy(kind, nil, s.roblox.Vector3.new(0, 0, 0))
					check(model, kind .. ": without a variant")
				end
			end
		end,
	},
	{
		name = "figures: a type is pending until all its assets are done; Greenvale and the camps wait for that",
		run = function(s)
			local library = s.load()
			check(not library.settled("OrcRaider") and not library.settled("ElfRogue"), "before start")
			check(not library.settled("Bandit"), "the bandit kit is awaited too")
			check(library.settled("Goblin") and library.settled(nil), "no figures, nothing to wait for")
			local threads: { () -> () } = {}
			library.KITS.Human_m_robelior.assetId = 0 -- no asset of it here; the Robelior kit has its own tests
			library.KITS.Human_m_robelior.knightAssetId = 0
			local assets = s.roblox.Instance.new("Folder")
			library.start({
				assets = assets,
				loadAsset = function(id: number): any
					return fakeAsset(s, library, raceOf(library, id))
				end,
				spawn = function(fn: () -> ())
					table.insert(threads, fn)
				end,
				wait = function()
					coroutine.yield()
				end,
				warn = function() end,
			})
			local polled = 0
			check(not library.awaitSettled(function(seconds: number)
				polled += seconds
			end), "gives up")
			check(polled > library.LOAD_ATTEMPTS * library.LOAD_TIMEOUT, "longer than all load attempts")
			-- One asset after the other; the inner load thread runs synchronously.
			local queued = threads
			threads = {}
			local function finishAsset(index: number)
				local co = coroutine.create(queued[index])
				assert(coroutine.resume(co))
				for _, load in threads do
					coroutine.wrap(load)()
				end
				threads = {}
				while coroutine.status(co) == "suspended" do
					assert(coroutine.resume(co))
				end
			end
			finishAsset(1)
			check(library.settled("OrcRaider") and not library.settled("DwarfOutlaw"), "orc only")
			finishAsset(2)
			finishAsset(3)
			check(library.settled("DwarfOutlaw") and not library.settled("ElfRogue"), "one of two elf assets")
			finishAsset(4)
			check(library.settled("ElfRogue"), "both elf assets")
			for index = 5, 4 + BANDITS do
				check(
					library.variantFor("Bandit", 0.999999)
						== (
							if index == 5
								then nil
								else `bandit_{string.sub("abcdef", index - 5, index - 5)}_v1`
						),
					"the built bandits only"
				)
				finishAsset(index)
			end
			check(not library.librarySettled(), "the player kits are still loading")
			check(not library.settled("Bandit"), "the bandits wait for the Robelior kit")
			for index = 5 + BANDITS, 8 + BANDITS do -- the order of the player kits (two, idle Robelior and orc) is not defined
				finishAsset(index)
			end
			check(library.kitReady("Human", "m") and library.kitReady("Human", "f"), "human kits built")
			check(library.settled("Bandit"), "settled with the idle Robelior kit")
			check(library.enemyModel("Bandit", rolls(s, 1)) == nil, "no Robelior kit, no figure")
			check(
				library.awaitSettled(function()
					error("nothing to wait for")
				end),
				"all settled"
			)
		end,
	},
	{
		name = "figures: no assets folder settles at once; the hub loads all assets like every place",
		run = function(s)
			local library = s.load()
			library.start({ warn = function() end })
			for _, kind in TYPES do
				check(library.settled(kind), "missing folder: " .. kind)
			end
			check(library.librarySettled(), "all settled")
			local hub = s.load()
			local creatures, warnings, asked = start(s, hub, function(id)
				return fakeAsset(s, hub, raceOf(hub, id))
			end)
			local loads = 0
			for _ in asked do
				loads += 1
			end
			check(
				loads == 6 + BANDITS + clothCount(s)
					and #warnings == 0
					and #creatures:GetChildren() == FIGURES + BANDITS,
				"12 assets, 17 templates"
			)
			check(string.find(s.read(SERVER), "FigureLibrary.start()", 1, true), "no role: the hub loads too")
		end,
	},
	{
		name = "figures: playerPreset takes the chosen built preset of the race, else the first built one",
		run = function(s)
			local library = s.load()
			check(not library.librarySettled() and library.playerPreset("Orc") == nil, "nothing built")
			check(not library.isBuilt("robelior_orc_v1"), "unbuilt")
			start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id), "elf_f_moonblade_v1")
			end)
			for raceId, id in
				{ Orc = "robelior_orc_v1", Dwarf = "robelior_dwarf_v1", Elf = "robelior_elf_m_v1" } :: { [string]: string }
			do
				check(library.playerPreset(raceId) == id, raceId .. ": default")
				check(library.playerPreset(raceId, id) == id, raceId .. ": chosen")
			end
			check(library.playerPreset("Elf", "elf_f_ivyguard_v1") == "elf_f_ivyguard_v1", "female elf")
			check(library.playerPreset("Elf", "elf_f_moonblade_v1") == "robelior_elf_m_v1", "unbuilt choice")
			check(
				library.playerPreset("Orc", "robelior_dwarf_v1") == "robelior_orc_v1",
				"choice of another race"
			)
			-- Presets that a look chosen earlier may still name: known to RosterManifest, no longer loaded.
			check(library.playerPreset("Elf", "elf_m_dawnblade_v1") == "robelior_elf_m_v1", "old elf")
			check(library.playerPreset("Orc", "orc_scout_v1") == "robelior_orc_v1", "old orc")
			check(library.playerPreset("Human") == nil and library.playerPreset("orc") == nil, "no figures")
			check(not library.isBuilt("dwarf_elder_v1") and not library.isBuilt(nil), "isBuilt")
			check(library.wearPlan("orc_scout_v1") == nil and library.wearPlan(nil) == nil, "no plan")
		end,
	},
	{
		name = "figures: dwarf players wear the dwarf figure and no kit; without its asset they have none",
		run = function(s)
			for _, mode in { "built", "failed" } do
				local library = s.load()
				local _, _, asked = start(s, library, function(id)
					local race = raceOf(library, id)
					if race == "robelior_dwarf" and mode == "failed" then
						error("no access")
					end
					return fakeAsset(s, library, race)
				end)
				check(library.librarySettled(), mode .. ": settled")
				check(asked[74918127671778] == nil and library.KITS.Dwarf == nil, mode .. ": no kit asset")
				check(library.kitId("Dwarf") == nil and not library.kitReady("Dwarf"), mode .. ": no kit")
				local id = library.playerPreset("Dwarf")
				if mode == "failed" then
					check(id == nil, "the caller keeps the earlier look")
					continue
				end
				local plan, template = library.wearPlan(id)
				check(template.Name == "DwarfOutlaw_robelior_dwarf_v1", "template")
				check(#plan.layers == 17 and plan.hipHeight == 2.2446, "three head meshes")
			end
		end,
	},
	{
		name = "figures: playerPreset gives no default while the race loads, a built choice at once",
		run = function(s)
			local library = s.load()
			local threads: { () -> () } = {}
			library.start({
				assets = s.roblox.Instance.new("Folder"),
				loadAsset = function(id: number): any
					return fakeAsset(s, library, raceOf(library, id))
				end,
				spawn = function(fn: () -> ())
					table.insert(threads, fn)
				end,
				wait = function()
					coroutine.yield()
				end,
				warn = function() end,
			})
			local queued = threads
			local function finishAsset(index: number)
				threads = {}
				local co = coroutine.create(queued[index])
				assert(coroutine.resume(co))
				for _, load in threads do
					coroutine.wrap(load)()
				end
				while coroutine.status(co) == "suspended" do
					assert(coroutine.resume(co))
				end
			end
			finishAsset(4) -- elf_f first
			local female, male = "elf_f_ivyguard_v1", "robelior_elf_m_v1"
			check(library.playerPreset("Elf") == nil, "no female default while the man loads")
			check(library.playerPreset("Elf", male) == nil, "chosen still loading")
			check(library.playerPreset("Elf", female) == female, "chosen and built")
			check(library.playerPreset("Orc") == nil, "orc loading")
			finishAsset(3)
			check(library.playerPreset("Elf") == male, "elf default")
			check(library.playerPreset("Elf", male) == male, "choice arrived")
			check(library.playerPreset("Orc") == nil, "still loading")
			finishAsset(1)
			check(library.playerPreset("Orc") == "robelior_orc_v1", "orc default, dwarf still loading")
		end,
	},
	{
		name = "figures: every preset has a wear plan that CharacterKitWear puts on an R15 character from its template",
		run = function(s)
			local Instance = s.roblox.Instance
			local library = s.load()
			start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			local count = 0
			for _, race in builtRaces(s) do
				for _, preset in race.presets do
					local plan, template = library.wearPlan(preset.id)
					check(plan and template, preset.id)
					count += 1
					local parts, meshes = 0, 0
					for _ in plan.parts do
						parts += 1
					end
					for _ in preset.mesh do
						meshes += 1
					end
					if preset.cloth then
						meshes += 1 -- worn as one more layer
					end
					check(parts == 15 and #plan.layers == meshes, preset.id .. ": 15 parts, all meshes")
					check(plan.hideBody and plan.hipHeight == preset.hipHeight, preset.id .. ": plan")
					local model = Instance.new("Model")
					local names = table.clone(library.PARTS)
					table.insert(names, "HumanoidRootPart")
					for _, name in names do
						local part = Instance.new("MeshPart")
						part.Name = name
						part.Parent = model
						for attachmentName in if plan.parts[name] then plan.parts[name].attachments else {} do
							local attachment = Instance.new("Attachment")
							attachment.Name = attachmentName
							attachment.Parent = part
						end
					end
					Instance.new("Humanoid").Parent = model
					local ok, reason = s.wear.wear(model, plan, template, {
						onDestroying = function(): any
							return { Disconnect = function() end }
						end,
					})
					check(ok, preset.id .. ": " .. tostring(reason))
					local layers = model:FindFirstChild("CharacterKitLayers"):GetChildren()
					check(#layers == meshes, preset.id .. ": worn")
					for i, layer in layers do
						local weld = layer:FindFirstChild("KitWeld")
						local source = template:FindFirstChild(plan.layers[i].key):FindFirstChild("SkinWeld")
						check(layer:FindFirstChild("SkinWeld") == nil, preset.id .. ": template weld dropped")
						check(weld.Part0 == model:FindFirstChild(plan.layers[i].part), preset.id .. ": host")
						check(
							(weld.C0.Position - source.C0.Position).Magnitude < 1e-4,
							preset.id .. ": offset"
						)
					end
					s.wear.release(model)
				end
			end
			check(count == FIGURES, "11 presets")
		end,
	},
	{
		name = "kit: the loaded asset becomes a private library; its plan is worn in colour and restored",
		run = function(s)
			local Instance, Color3 = s.roblox.Instance, s.roblox.Color3
			local library = s.load()
			check(
				not library.kitReady("Human", "f") and library.kitPlan("Human", { body = "f" }) == nil,
				"before start"
			)
			local creatures, warnings = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(#creatures:GetChildren() == FIGURES + BANDITS, "enemy templates unchanged")
			check(library.kitReady("Human", "f") and not library.kitReady("Orc"), "humans only")
			local choice = s.lookData.kitChoice("Human", { kitBody = "f", kitHairColor = "red" })
			choice.headgear = "human_f_kettle" -- as a worn IronHelm sets it
			local plan, folder = library.kitPlan("Human", choice)
			check(folder.Parent == nil and folder:GetAttribute("ReviewStatus") == "Approved", "private")
			check(#folder:GetChildren() == 16 + 103, "parts and meshes, got " .. #folder:GetChildren())
			local spec = s.humans.human_f.manifest.meshes["headgear__human_f_hood__Head__fixed"]
			local hood = folder:FindFirstChild("headgear__human_f_hood__Head__fixed")
			check(math.abs(hood.Size.X - spec.size[1]) < 1e-3, "size from the manifest")

			local model = Instance.new("Model")
			local names = table.clone(library.PARTS)
			table.insert(names, "HumanoidRootPart")
			local skin = Color3.new(0.2, 0.4, 0.6)
			for _, name in names do
				local part = Instance.new("MeshPart")
				part.Name = name
				part.Color = skin
				part.Parent = model
				for attachmentName in if plan.parts[name] then plan.parts[name].attachments else {} do
					local attachment = Instance.new("Attachment")
					attachment.Name = attachmentName
					attachment.Parent = part
				end
			end
			Instance.new("Humanoid").Parent = model
			local deps = {
				onDestroying = function(): any
					return { Disconnect = function() end }
				end,
			}
			local ok, reason = s.wear.wear(model, plan, folder, deps)
			check(ok, tostring(reason))
			local layers = model:FindFirstChild("CharacterKitLayers"):GetChildren()
			check(#layers == #plan.layers, "worn")
			for i, layer in layers do
				local wanted = plan.layers[i]
				check(layer.Name == wanted.key and layer.Color == wanted.color, "colour of " .. wanted.key)
				local weld = layer:FindFirstChild("KitWeld")
				check((weld.C0.Position - wanted.frame.Position).Magnitude < 1e-4, "offset " .. wanted.key)
			end
			local helm = model
				:FindFirstChild("CharacterKitLayers")
				:FindFirstChild("headgear__human_f_kettle__Head__fixed")
			check(helm and helm.Color == Color3.fromRGB(255, 255, 255), "fixed colours stay white")
			local restored = s.wear.restore(model, deps)
			check(restored and model:FindFirstChild("CharacterKitLayers") == nil, "restored")
			local head = model:FindFirstChild("Head")
			check(head.Color == skin and head.Transparency == 0, "original colour and visibility")
		end,
	},
	{
		name = "human kit: race and body pick the kit; every option plans to meshes of its own library",
		run = function(s)
			local library = s.load()
			check(
				library.kitId("Human", "m") == "Human_m" and library.kitId("Human", "f") == "Human_f",
				"ids"
			)
			check(library.kitId("Human", "x") == nil and library.kitId("Orc") == nil, "none")
			check(not library.kitReady("Human"), "before start")
			for raceId, bodies in library.RACE_KITS do
				for body, id in bodies do
					check(library.KITS[id], `{raceId} {body}`)
				end
			end
			local _, warnings = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			local slots = s.lookData.RACES.Human
			for body, meshes in { m = 105, f = 103 } :: { [string]: number } do
				check(library.kitReady("Human", body), body .. " ready")
				local manifest = s.humans["human_" .. body].manifest
				local folder
				for slot in slots do
					if not s.lookData.ON_FIGURE[slot] then
						continue
					end
					for _, option in s.lookData.optionsFor("Human", slot, body) do
						local chosen = { kitBody = body, [slot] = option.id }
						if slot == "kitBody" and option.id ~= body then
							continue
						end
						local plan, from = library.kitPlan("Human", s.lookData.kitChoice("Human", chosen))
						check(folder == nil or from == folder, "one library per body")
						folder = from
						check(plan.hipHeight == manifest.slots.outfit.options.none.hipHeight, "hip height")
						for _, layer in plan.layers do
							check(folder:FindFirstChild(layer.key), layer.key)
							check(layer.frame and layer.color, layer.key .. ": placed and coloured")
						end
					end
				end
				check(#folder:GetChildren() == 16 + meshes, `{body}: {#folder:GetChildren()} children`)
			end
		end,
	},
	{
		name = "orc kit: built from the real manifest and worn as the ready-made figure; enemies keep that figure",
		run = function(s)
			local library = s.load(nil, ORC_KIT)
			check(library.kitId("Orc") == "robelior_orc" and not library.kitReady("Orc"), "still loading")
			check(library.previewModel("Orc") == nil, "no preview of the old figure while the kit loads")
			local _, warnings, asked = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(asked[ORC_KIT] == 1, "loaded once")
			check(library.kitReady("Orc") and library.kitId("Orc") == "robelior_orc", "built")
			check(s.lookData.kitChoice("Orc") == nil, "no kit slots yet, so the first preset is worn")
			local plan, folder = library.kitPlan("Orc", nil)
			local own = s.kitRules.plan(s.orcKit, s.orcKit.presets[1])
			check(folder.Name == "Kitrobelior_orc" and #plan.layers == #own.layers, "the first preset")
			local worn = {}
			for _, layer in plan.layers do
				check(folder:FindFirstChild(layer.key) and layer.frame, layer.key)
				worn[layer.slot or "body"] = true
			end
			for _, slot in { "hairstyle", "outfit", "legs", "footwear", "shoulders", "belt", "bracers" } do
				check(worn[slot], "worn: " .. slot)
			end
			local tone = s.orcKit.skinTones.orc_green.skin
			check(plan.layers[1].color == s.roblox.Color3.fromRGB(tone[1], tone[2], tone[3]), "green skin")
			local bare = table.clone(s.orcKit.presets[1])
			bare.shoulders = "none"
			check(#library.kitPlan("Orc", bare).layers == #plan.layers - 3, "a choice is respected")
			check(
				#library.previewModel("Orc"):GetChildren() == #plan.layers + 1,
				"preview: the kit and the head"
			)
			check(library.variantFor("OrcRaider", 0) == "robelior_orc_v1", "enemies: the figure")
			check(library.playerPreset("Orc") == "robelior_orc_v1", "the figure stays loaded")
			check(library.kitId("Dwarf") == nil and library.kitId("Elf") == nil, "the other races have none")
		end,
	},
	{
		name = "orc kit: not uploaded, failed or broken leaves the ready-made figure in kitId, kitPlan and the preview",
		run = function(s)
			for _, mode in { "unset", "error", "missing", "twice", "stale" } do
				local library = s.load(nil, if mode == "unset" then nil else ORC_KIT)
				if mode == "unset" then
					check(library.kitId("Orc") == nil, "nothing to wait for")
				end
				local _, warnings, asked = start(s, library, function(id)
					local race = raceOf(library, id)
					if race == "robelior_orc_kit" then
						if mode == "error" then
							error("no access")
						end
						return s.fakeKit(s, mode, race)
					end
					return fakeAsset(s, library, race)
				end)
				check(asked[0] == nil, "id 0 is never loaded")
				check((#warnings == 0) == (mode == "unset"), `{mode}: {#warnings} warnings`)
				check(library.librarySettled(), mode .. ": settled")
				check(library.kitId("Orc") == nil and not library.kitReady("Orc"), mode .. ": no kit")
				check(library.kitPlan("Orc", nil) == nil, mode .. ": no plan")
				check(library.playerPreset("Orc") == "robelior_orc_v1", mode .. ": figure")
				local figure = library.wearPlan("robelior_orc_v1")
				check(#library.previewModel("Orc"):GetChildren() == #figure.layers + 1, mode .. ": preview")
			end
		end,
	},
	{
		name = "human kit: one body that cannot be built leaves the other body and the other races alone",
		run = function(s)
			for _, mode in { "error", "missing", "twice", "stale" } do
				local library = s.load()
				local creatures, warnings = start(s, library, function(id)
					local race = raceOf(library, id)
					if race ~= "human_f_kit" then
						return fakeAsset(s, library, race)
					end
					if mode == "error" then
						error("no access")
					end
					return s.fakeKit(s, mode, race)
				end)
				check(#warnings == 1 and library.librarySettled(), mode .. ": warned once")
				check(library.kitReady("Human", "m") and library.kitReady("Human"), mode .. ": man")
				check(not library.kitReady("Human", "f") and library.playerPreset("Dwarf"), mode .. ": woman")
				check(#creatures:GetChildren() == FIGURES + BANDITS, mode .. ": the figures are built")
				check(
					mode == "error" or string.find(warnings[1], "human_f_hood", 1, true),
					mode .. ": names the mesh"
				)
				local choice = s.lookData.kitChoice("Human", { kitBody = "f" })
				check(library.kitPlan("Human", choice) == nil, mode .. ": legacy look")
			end
		end,
	},
	{
		name = "robelior kit: id 0 means not uploaded; nothing is loaded and the Human_m kit is worn",
		run = function(s)
			local library = s.load()
			library.KITS.Human_m_robelior.assetId = 0
			library.KITS.Human_m_robelior.knightAssetId = 0
			check(library.kitId("Human", "m") == "Human_m", "before start")
			local _, warnings, asked = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(asked[0] == nil and library.librarySettled(), "no load of id 0, settled at once")
			check(library.kitId("Human", "m") == "Human_m" and library.kitReady("Human", "m"), "fallback")
			local plan = library.kitPlan("Human", s.lookData.kitChoice("Human", { kitBody = "m" }))
			check(plan and #plan.layers > 0, "Human_m plan")
		end,
	},
	{
		name = "robelior kit: both assets build the merged kit; kitId, kitReady and kitPlan agree",
		run = function(s)
			local library = s.load()
			keepRobelior[library] = true
			local _, warnings, asked = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(
				asked[library.ROBELIOR_BASE_ASSET_ID] == 1
					and asked[library.ROBELIOR_KNIGHT_ASSET_ID] == 1
					and library.librarySettled(),
				"both loaded once"
			)
			check(library.kitId("Human", "m") == "Human_m_robelior", "kitId")
			check(library.kitId("Human", "f") == "Human_f", "woman unchanged")
			check(library.kitReady("Human", "m") and library.kitReady("Human"), "ready")
			local base, knight = s.robeliorBase, s.robeliorKnight
			local knightCount = 0
			for _ in knight.meshes do
				knightCount += 1
			end
			-- The merged manifest is a copy; the required fragments are untouched.
			check(
				base.slots.outfit.options.knight_lion == nil and base.meshes[next(knight.meshes)] == nil,
				"no mutation"
			)
			local plan, folder = library.kitPlan("Human", s.lookData.kitChoice("Human", { kitBody = "m" }))
			check(plan and folder, "plan")
			check(
				#s.kitRules.problems(library.mergeRobelior(base, knight)) == 0,
				"merged manifest has no problems"
			)
			check(plan.hipHeight == 2.4483, "hip height from the manifest")
			local drawn: { [string]: boolean } = {}
			for _, layer in plan.layers do
				drawn[layer.key] = true
				check(folder:FindFirstChild(layer.key), layer.key)
			end
			for key in knight.meshes do
				check(drawn[key], `knight mesh {key} is not in the plan`)
			end
			check(#folder:GetChildren() == 16 + 0 + (function()
				local n = 0
				for _ in base.meshes do
					n += 1
				end
				return n + knightCount
			end)(), "library has every mesh")
			for _, mesh in folder:GetChildren() do
				check(mesh.Parent == folder, "kept")
			end
		end,
	},
	{
		name = "robelior kit: one failing, hanging or broken asset leaves Human_m in kitId, kitPlan and kitReady",
		run = function(s)
			for _, mode in { "error-base", "error-knight", "missing-base", "missing-knight", "twice-base" } do
				local library = s.load()
				keepRobelior[library] = true
				local _, warnings = start(s, library, function(id)
					local race = raceOf(library, id)
					if race == "robelior_base_kit" or race == "robelior_knight_kit" then
						local which = if race == "robelior_base_kit" then "base" else "knight"
						local kind, side = string.match(mode, "^(%a+)-(%a+)$")
						if side == which then
							if kind == "error" then
								error("no access")
							end
							return s.fakeKit(s, kind, race)
						end
					end
					return fakeAsset(s, library, race)
				end)
				check(#warnings >= 1 and library.librarySettled(), mode .. ": warned and settled")
				check(library.kitId("Human", "m") == "Human_m", mode .. ": kitId")
				check(library.kitReady("Human", "m"), mode .. ": Human_m still ready")
				local plan, folder =
					library.kitPlan("Human", s.lookData.kitChoice("Human", { kitBody = "m" }))
				check(plan and folder and folder.Name == "KitHuman_m", mode .. ": Human_m plan")
			end
		end,
	},
	{
		name = "robelior kit: while it is loading a built Human_m is not worn; then Robelior, or Human_m if it failed",
		run = function(s)
			for _, mode in { "built", "failed" } do
				local library = s.load()
				local robelior = library.KITS.Human_m_robelior
				check(robelior.assetId ~= 0 and robelior.knightAssetId ~= 0, "both Robelior ids are set")
				local choice = s.lookData.kitChoice("Human", { kitBody = "m" })
				local waiting: { thread } = {}
				local released = false
				library.start({
					assets = s.roblox.Instance.new("Folder"),
					loadAsset = function(id: number): any
						local race = raceOf(library, id)
						if race == "robelior_base_kit" or race == "robelior_knight_kit" then
							while not released do
								coroutine.yield()
							end
							if mode == "failed" then
								error("no access")
							end
						end
						return fakeAsset(s, library, race)
					end,
					spawn = function(fn: () -> ())
						local co = coroutine.create(fn)
						local ok, err = coroutine.resume(co)
						assert(ok, err)
						if coroutine.status(co) == "suspended" then
							table.insert(waiting, co)
						end
					end,
					wait = function()
						coroutine.yield()
					end,
					warn = function() end,
				})
				check(#waiting > 0 and not library.librarySettled(), mode .. ": Robelior is loading")
				check(library.settled("kit_Human_m"), mode .. ": Human_m is settled")
				check(library.kitId("Human", "m") == "Human_m", mode .. ": kitId is unchanged")
				check(not library.kitReady("Human", "m"), mode .. ": man not ready")
				check(library.kitPlan("Human", choice) == nil, mode .. ": no plan, so the caller waits")
				check(not library.settled("Bandit"), mode .. ": bandit spawners wait")
				check(library.enemyModel("Bandit", rolls(s, 1)) == nil, mode .. ": no bandit yet")
				check(
					library.kitReady("Human", "f") and library.playerPreset("Dwarf"),
					mode .. ": others ready"
				)

				released = true
				for _ = 1, 10 do
					for _, co in table.clone(waiting) do
						if coroutine.status(co) == "suspended" then
							local ok, err = coroutine.resume(co)
							assert(ok, err)
						end
					end
				end
				check(library.librarySettled() and library.settled("Bandit"), mode .. ": settled")
				local bandit = library.enemyModel("Bandit", rolls(s, 1))
				check((bandit ~= nil) == (mode == "built"), mode .. ": bandit figure only with the kit")
				local expected = if mode == "built" then "Human_m_robelior" else "Human_m"
				check(library.kitId("Human", "m") == expected, mode .. ": kitId")
				check(library.kitReady("Human", "m"), mode .. ": man ready")
				local plan, folder = library.kitPlan("Human", choice)
				check(plan and folder and folder.Name == "Kit" .. expected, mode .. ": plan")
			end
		end,
	},
	{
		name = "robelior kit: every male look id and every worn-clothes id plans on the Robelior kit",
		run = function(s)
			local library = s.load()
			keepRobelior[library] = true
			start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(library.kitId("Human", "m") == "Human_m_robelior", "built")
			local data = s.lookData
			local function planOf(choice: any, label: string): any
				local plan, folder = library.kitPlan("Human", choice)
				check(plan and folder, label .. ": figure dropped")
				for _, layer in plan.layers do
					check(folder:FindFirstChild(layer.key), `{label}: {layer.key}`)
				end
				return plan
			end
			local seen = 0
			for _, slot in { "kitSkin", "kitFace", "kitHair", "kitBeard", "kitHeadgear", "kitOutfit" } do
				for _, option in data.optionsFor("Human", slot, "m") do
					local choice = data.kitChoice("Human", { kitBody = "m", [slot] = option.id })
					planOf(choice, `{slot} {option.id}`)
					seen += 1
				end
			end
			check(seen > 10, "options were visited")
			-- Clothes of worn items, as EldoriaRaceSystem writes them over the choice.
			local worn: { [string]: { string } } = {}
			for slot, items in s.clothes.BY_SLOT do
				worn[slot] = {}
				for itemId in items do
					table.insert(worn[slot], itemId)
				end
				table.insert(worn[slot], "UnknownItem")
			end
			for _, head in worn.head do
				for _, chest in worn.chest do
					local choice = data.kitChoice("Human", { kitBody = "m" })
					local clothes = s.clothes.choice("Human", "m", {
						head = head,
						chest = chest,
						legs = worn.legs[1],
						feet = worn.feet[1],
					})
					for slot, option in clothes or {} do
						choice[slot] = option
					end
					local plan = planOf(choice, `{head} {chest}`)
					local hair = false
					for _, layer in plan.layers do
						hair = hair or layer.slot == "hairstyle"
					end
					check(hair, "hair stays visible under any worn headgear")
				end
			end
			-- Unknown ids drop nothing and the caller's choice is not changed.
			local odd = data.kitChoice("Human", { kitBody = "m" })
			odd.face, odd.hairstyle, odd.beard, odd.skinTone = "nope", "nope", "nope", "nope"
			odd.hair, odd.hairSide = nil, nil
			planOf(odd, "unknown ids")
			check(odd.face == "nope" and odd.outfit == "none", "choice not mutated")
		end,
	},
	{
		name = "bandit mix: allowed options only, every option occurs, no conflict, same rolls give the same choice",
		run = function(s)
			local library, manifest = s.load(), s.banditManifest
			local seen: { [string]: boolean } = {}
			for seed = 1, 3000 do
				local choice = library.mix(manifest, rolls(s, seed))
				for name, slot in manifest.slots do
					if name ~= "body" then
						check(table.find(slot.order, choice[name]), `{seed}: {name}`)
						seen[`{name}.{choice[name]}`] = true
					end
				end
				for _, pair in manifest.conflicts do
					local all = true
					for slot, id in pair do
						all = all and choice[slot] == id
					end
					check(not all, seed .. ": conflict")
				end
				seen["tone." .. choice.skinTone] = true
				for name, rgb in manifest.hairColours do
					if rgb == choice.hair then
						seen["hair." .. name] = true
					end
				end
				check(choice.hairSide == choice.hair, "one hair colour")
				if seed <= 20 then
					local again = library.mix(manifest, rolls(s, seed))
					for key, value in choice do
						check(again[key] == value, `{seed}: {key} is not stable`)
					end
				end
			end
			for name, slot in manifest.slots do
				for _, id in if name == "body" then {} else slot.order do
					check(seen[`{name}.{id}`], `{name}.{id} never occurs`)
				end
			end
			for name in manifest.skinTones do
				check(seen["tone." .. name], "tone " .. name)
			end
			for name in manifest.hairColours do
				check(seen["hair." .. name], "hair " .. name)
			end
			for _, edge in { 0, 1 - 2 ^ -32 } do
				library.mix(manifest, function()
					return edge
				end)
			end
		end,
	},
	{
		name = "bandit figure: a loaded kit gives a new, complete R15 enemy per spawn and keeps none of them",
		run = function(s)
			local library = s.load()
			keepRobelior[library] = true
			local manifest = library.mergeRobelior(s.robeliorBase, s.robeliorKnight)
			local tint = library.ENEMY_KITS.Bandit.outfitTint
			check(
				tint[1] < 160 and tint[1] > tint[2] and tint[2] > tint[3],
				"the outfit tint is a dark brown"
			)
			check(library.enemyModel("Bandit", rolls(s, 1)) == nil, "before start")
			local assets: { any } = {}
			local creatures, warnings = start(s, library, function(id)
				local asset = fakeAsset(s, library, raceOf(library, id))
				table.insert(assets, asset)
				return asset
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(#assets == 8 + BANDITS + clothCount(s), "eight assets, the bandit figures and cloaks")
			for _, asset in assets do
				check(not pcall(asset.GetDescendants, asset), "loaded assets are destroyed")
			end
			check(not library.kitReady("Bandit") and library.KITS.Bandit == nil, "not a player race")
			check(library.enemyModel("Goblin", rolls(s, 1)) == nil, "bandits only")
			local looks: { [string]: boolean } = {}
			for seed = 1, 40 do
				local model = library.enemyModel("Bandit", rolls(s, seed))
				check(model and model.Parent == nil, seed .. ": unparented")
				check(model:GetAttribute("Source") == library.SOURCE, "source")
				check(model:GetAttribute("RigStyle") == "Parts", "rig style")
				check(model:GetAttribute("RigKind") == "Biped", "rig kind")
				local plan = s.kitRules.plan(manifest, banditChoice(s, seed))
				local humanoid = model:FindFirstChildOfClass("Humanoid")
				check(humanoid and humanoid:FindFirstChildOfClass("Animator"), "animator")
				check(math.abs(humanoid.HipHeight - plan.hipHeight) < 1e-4, "hip height")
				check(humanoid.BreakJointsOnDeath == false, "joints stay")
				check(model.PrimaryPart == model:FindFirstChild("HumanoidRootPart"), "primary part")
				for _, name in s.poseJoints do
					local motor = model:FindFirstChild(name, true)
					check(name == "Forearm_L" or (motor and motor:IsA("Motor6D")), "joint " .. name)
				end
				check(model:FindFirstChild("RightHand"):FindFirstChild("RightGripAttachment"), "grip")
				local count = 0
				for _, item in model:GetChildren() do
					count += if item:IsA("MeshPart") then 1 else 0
				end
				check(count == #plan.layers, `{seed}: {count} meshes`)
				for key in s.robeliorKnight.meshes do
					check(model:FindFirstChild("Skin_" .. key), `{seed}: knight mesh {key} is missing`)
				end
				for _, layer in plan.layers do
					local mesh = model:FindFirstChild("Skin_" .. layer.key)
					check(mesh, layer.key)
					local clothes = s.robeliorKnight.meshes[layer.key] ~= nil
					check((layer.slot == "outfit") == clothes, layer.key .. ": only the clothes are outfit")
					local wanted = if clothes then tint else layer.rgb -- the clothes are white in the plan
					local rgb = s.roblox.Color3.fromRGB(wanted[1], wanted[2], wanted[3])
					check(mesh.Color == rgb, layer.key .. ": colour")
					check(math.abs(mesh.Size.Y - layer.size[2]) < 1e-3, layer.key .. ": size")
					check(
						not mesh.CanCollide and mesh.Massless and not mesh.Anchored,
						layer.key .. ": physics"
					)
					local weld = mesh:FindFirstChild("SkinWeld")
					check(weld.Part0 == model:FindFirstChild(layer.part), layer.key .. ": host")
					local offset = s.roblox.Vector3.new(layer.offset[1], layer.offset[2], layer.offset[3])
					check((weld.C0.Position - offset).Magnitude < 1e-4, layer.key .. ": offset")
				end
				local again = library.enemyModel("Bandit", rolls(s, seed))
				check(again ~= model and look(again) == look(model), "a new model with the same look")
				looks[look(model)] = true
				model:Destroy()
				check(look(again) ~= "", "independent of the destroyed one")
			end
			local distinct = 0
			for _ in looks do
				distinct += 1
			end
			check(distinct >= 38, "different bandits, got " .. distinct)
			check(#creatures:GetChildren() == FIGURES + BANDITS, "enemyModel publishes nothing")
		end,
	},
	{
		name = "bandit figure: a failed load or a mismatching mesh keeps the factory look; the others are built",
		run = function(s)
			for index, mode in { "error", "missing", "twice", "stale", "error", "missing", "twice", "stale" } do
				local library = s.load()
				keepRobelior[library] = true
				local broken = if index <= 4 then "robelior_base_kit" else "robelior_knight_kit"
				local creatures, warnings = start(s, library, function(id)
					local race = raceOf(library, id)
					if race ~= broken and not isBandit(race) then
						return fakeAsset(s, library, race)
					end
					if mode == "error" or isBandit(race) then
						error("no access")
					end
					return s.fakeKit(s, mode, race)
				end)
				check(library.settled("Bandit") and library.librarySettled(), mode .. ": settled")
				check(library.enemyModel("Bandit", rolls(s, 1)) == nil, mode .. ": no figure")
				check(
					#creatures:GetChildren() == FIGURES and library.kitReady("Human", "f"),
					mode .. ": the rest"
				)
				check(#warnings == 1 + BANDITS, mode .. ": warned once per asset")
				local assetId = if index <= 4
					then library.ROBELIOR_BASE_ASSET_ID
					else library.ROBELIOR_KNIGHT_ASSET_ID
				local needle = if mode == "error" then tostring(assetId) else "kit of Human_m_robelior"
				check(string.find(table.concat(warnings, "\n"), needle, 1, true), mode .. ": names the kit")
				local place = placeEnemy(s, library)
				local config = { Template = "Bandit", Name = "Bandit" }
				local model = place(config, s.roblox.Vector3.new(3, 0, 4), 77)
				check(model:FindFirstChild("Body"), mode .. ": factory model")
				check(model:GetAttribute("Source") == nil, mode .. ": not a figure")
				check((config :: any).Variant == nil, mode .. ": Variant stays nil")
			end
		end,
	},
	{
		name = "bandit figure: without a built preset makeEnemy places the kit bandit and captain, the look follows the spawn seed",
		run = function(s)
			local library = s.load()
			keepRobelior[library] = true
			local creatures = start(s, library, function(id)
				local race = raceOf(library, id)
				if isBandit(race) then
					error("no access")
				end
				return fakeAsset(s, library, race)
			end)
			local place = placeEnemy(s, library, creatures)
			local at = s.roblox.Vector3.new(30, 7, -12)
			for _, config in
				{
					{ Template = "Bandit", Name = "Bandit" },
					{ Template = "Bandit", Name = "Bandit Captain", Boss = true },
				} :: { any }
			do
				local model = place(config, at, 77)
				check(model:GetAttribute("Source") == library.SOURCE, "figure")
				check(model:GetAttribute("EnemyType") == "Bandit", "enemy type")
				check(model:GetAttribute("Variant") == nil and config.Variant == nil, "no variant")
				local root, humanoid = model.PrimaryPart, model:FindFirstChildOfClass("Humanoid")
				local feet = root.CFrame.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
				check(math.abs(feet - at.Y) < 1e-3, "feet on the ground, got " .. feet)
				check(look(place(config, at, 77)) == look(model), "same seed, same look")
				check(look(place(config, at, 78)) ~= look(model), "another seed, another look")
			end
			check(place({ Template = "Goblin" }, at, 77):FindFirstChild("Body"), "goblins keep their model")
			check(s.stats.KIT_STREAM > s.stats.PRESET_STREAM, "apart from the other streams")
		end,
	},
	{
		name = "bandit presets: six figures on the Robelior body, no part without a mesh, unique ids",
		run = function(s)
			local library = s.load()
			local races = s.banditFigures.races
			check(#library.manifestProblems(s.banditFigures) == 0, "usable")
			local all = table.clone(s.manifest.races)
			table.move(races, 1, #races, #all + 1, all)
			check(#library.manifestProblems({ races = all }) == 0, "ids unique with the roster")
			table.insert(all, races[1])
			local text = table.concat(library.manifestProblems({ races = all }), "\n")
			check(string.find(text, "bandit_a: duplicate race id", 1, true), "a double race is reported")
			local function same(a: any, b: any, path: string)
				check(type(a) == type(b), path)
				if type(a) ~= "table" then
					check(a == b, path)
					return
				end
				for key, value in a do
					same(value, b[key], `{path}.{key}`)
				end
				for key in b do
					check(a[key] ~= nil, `{path}.{key} is missing`)
				end
			end
			check(#races == BANDITS, "six figures")
			local chunked = 0
			for index, race in races do
				check(race.id == `bandit_{string.sub("abcdef", index, index)}`, race.id)
				same(race.body, s.robeliorBase.body, race.id .. ".body")
				check(#race.presets == 1, race.id .. ": one preset")
				local preset = race.presets[1]
				check(
					preset.hipHeight == s.robeliorBase.slots.outfit.options.none.hipHeight,
					race.id .. ": hip"
				)
				for key, mesh in preset.mesh do
					local part, number = string.match(key, "^(%a+)__(%d)$")
					check(table.find(library.PARTS, part or key), `{race.id}: {key}`)
					if number then
						chunked += 1
						local before = if number == "2"
							then part
							else `{part}__{tonumber(number) :: number - 1}`
						check(preset.mesh[before], `{race.id}: {key} without {before}`)
					end
					for axis = 1, 3 do
						check(math.abs(mesh[1][axis]) < 1.5, `{race.id}: {key} is far from its part`)
						check(mesh[2][axis] > 0.1 and mesh[2][axis] < 5, `{race.id}: {key} size`)
					end
				end
				local entry = library.RACES[4 + index]
				check(entry.race == race.id and entry.template == "Bandit", race.id .. ": loaded as Bandit")
			end
			check(chunked == 5, "five figures have a second head mesh, got " .. chunked)
		end,
	},
	{
		name = "bandit presets: bare and chunked meshes become one rig; makeEnemy picks among all six per spawn",
		run = function(s)
			local library = s.load()
			keepRobelior[library] = true -- the presets win although the kit bandit is ready too
			local creatures, warnings = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			for _, race in s.banditFigures.races do
				local preset = race.presets[1]
				local template = creatures:FindFirstChild("Bandit_" .. preset.id)
				check(template and library.isBuilt(preset.id), preset.id .. ": published")
				local wanted, count = 0, 0
				for key, spec in preset.mesh do
					wanted += 1
					local mesh = template:FindFirstChild("Skin_" .. key)
					check(mesh and mesh:IsA("MeshPart"), `{preset.id}: {key}`)
					check(math.abs(mesh.Size.Y - spec[2][2]) < 1e-3, `{preset.id}: {key} size`)
					local weld = mesh:FindFirstChild("SkinWeld")
					local host = string.gsub(key, "__%d$", "")
					check(weld.Part0 == template:FindFirstChild(host), `{preset.id}: {key} host`)
					local offset = s.roblox.Vector3.new(spec[1][1], spec[1][2], spec[1][3])
					check((weld.C0.Position - offset).Magnitude < 1e-4, `{preset.id}: {key} offset`)
				end
				for _, item in template:GetChildren() do
					count += if item:IsA("MeshPart") then 1 else 0
				end
				check(count == wanted, `{preset.id}: {count} of {wanted} meshes`)
				check(template:FindFirstChild("RightHand"):FindFirstChild("RightGripAttachment"), "grip")
				local plan = library.wearPlan(preset.id)
				check(#plan.layers == wanted, preset.id .. ": the plan has every mesh")
			end
			local place = placeEnemy(s, library, creatures)
			local at = s.roblox.Vector3.new(30, 7, -12)
			local seen: { [string]: boolean } = {}
			local distinct = 0
			for seed = 1, 120 do
				local config: any = { Template = "Bandit", Name = "Bandit", Boss = seed % 2 == 0 }
				local model = place(config, at, seed)
				local variant = model:GetAttribute("Variant")
				check(
					model.Name == "Bandit_" .. variant and config.Variant == variant,
					"a preset, no kit bandit"
				)
				check(model:GetAttribute("Source") == library.SOURCE, "figure")
				check(model:GetAttribute("EnemyType") == "Bandit", "enemy type")
				local root, humanoid = model.PrimaryPart, model:FindFirstChildOfClass("Humanoid")
				local feet = root.CFrame.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
				check(math.abs(feet - at.Y) < 1e-3, "feet on the ground, got " .. feet)
				local again = place({ Template = "Bandit", Name = "Bandit" }, at, seed)
				check(again ~= model and again.Name == model.Name, "same seed, same figure")
				if not seen[variant] then
					seen[variant] = true
					distinct += 1
				end
			end
			check(distinct == BANDITS, "every figure occurs, got " .. distinct)
		end,
	},
	{
		name = "bandit presets: a failed or broken asset leaves the others; players do not wait for bandits",
		run = function(s)
			local library = s.load()
			local creatures, warnings = start(s, library, function(id)
				local race = raceOf(library, id)
				if race == "bandit_a" then
					error("no access")
				end
				local asset = fakeAsset(s, library, race, "bandit_b_v1")
				if race == "bandit_c" or race == "bandit_d" then
					local mesh =
						asset:FindFirstChild(if race == "bandit_d" then "Head__2" else "LeftHand", true)
					mesh:Destroy()
				end
				return asset
			end)
			check(#warnings == 4, "one warning each, got " .. #warnings)
			check(
				string.find(table.concat(warnings, "\n"), "bandit_d_v1__Head__2", 1, true),
				"names the chunk"
			)
			check(#creatures:GetChildren() == FIGURES + 2 and library.settled("Bandit"), "the rest")
			check(library.variantFor("Bandit", 0) == "bandit_e_v1", "first built")
			check(library.variantFor("Bandit", 0.999999) == "bandit_f_v1", "last built")

			local waiting = s.load()
			waiting.KITS.Human_m_robelior.assetId = 0
			waiting.KITS.Human_m_robelior.knightAssetId = 0
			local threads: { thread } = {}
			waiting.start({
				assets = s.roblox.Instance.new("Folder"),
				loadAsset = function(id: number): any
					local race = raceOf(waiting, id)
					if isBandit(race) then
						coroutine.yield()
					end
					return fakeAsset(s, waiting, race)
				end,
				spawn = function(fn: () -> ())
					local co = coroutine.create(fn)
					assert(coroutine.resume(co))
					table.insert(threads, co)
				end,
				wait = function()
					coroutine.yield()
				end,
				warn = function() end,
			})
			check(#threads > 0 and not waiting.settled("Bandit"), "bandits are loading")
			check(waiting.librarySettled(), "the player look is complete")
			local function never()
				error("nothing to wait for")
			end
			check(waiting.awaitLibrarySettled(never), "no wait for players")
			check(not waiting.awaitSettled(function() end), "the camps still wait, bounded")
			check(
				string.find(
					s.read("src/server/EldoriaRaceSystem.server.luau"),
					"FigureLibrary.awaitLibrarySettled()",
					1,
					true
				),
				"the race system uses it"
			)
		end,
	},
	{
		name = "figures: spawners wait without a yield in makeEnemy (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			check(
				string.find(server, "local ready = FigureLibrary.settled(def[1].Template)", 1, true),
				"Greenvale skips pending figures"
			)
			local wait = string.find(server, "FigureLibrary.awaitSettled()", 1, true)
			local step = string.find(server, "pcall(director.step)", 1, true)
			check(wait and step and wait < step, "the camp loop waits")
			local from =
				string.find(server, "local function makeEnemy(config, position, post)", 1, true) :: number
			local make = string.sub(server, from, string.find(server, "\nend\n", from, true) :: number)
			check(not string.find(make, "Settled", 1, true), "makeEnemy does not wait")
		end,
	},
	{
		name = "figures: the folder is created before the first load",
		run = function(s)
			local library = s.load()
			local assets = s.roblox.Instance.new("Folder")
			local threads = 0
			library.start({
				assets = assets,
				spawn = function()
					threads += 1
					check(assets:FindFirstChild("Creatures"), "folder first")
				end,
				warn = function() end,
			})
			check(
				threads == 8 + BANDITS,
				"one thread per figure asset and player kit, the Robelior and the orc kit included"
			)
			check(assets:FindFirstChild("Creatures"), "created without any thread running")
		end,
	},
	{
		name = "figures: a corpse lies on its back with the feet where they stood",
		run = function(s)
			local library = s.load()
			local CFrame, Vector3 = s.roblox.CFrame, s.roblox.Vector3
			local root = CFrame.new(10, 4, -3) * CFrame.Angles(0, 1, 0)
			local down = library.toppleFrame(root, 2, 3)
			check(math.abs(down:VectorToWorldSpace(Vector3.new(0, 1, 0)).Y) < 1e-3, "level")
			check(down.Position.Y < 1.5, "on the ground")
			local back = down:VectorToWorldSpace(Vector3.new(0, 1, 0))
			check((back - root:VectorToWorldSpace(Vector3.new(0, 0, 1))).Magnitude < 1e-3, "backwards")
		end,
	},
	{
		name = "figures: archetypes, stats, weapons, attack profiles, voices and loot of the three types",
		run = function(s)
			local server = s.read(SERVER)
			local library = s.load()
			for _, kind in TYPES do
				local block = string.match(server, '\tTemplate = "' .. kind .. '",\n(.-)\n}\n')
				check(block, kind .. ": archetype")
				local loot = string.match(block, 'Loot = "(%w+)"')
				check(loot and s.items.Get(loot), kind .. ": loot is an item")
				local config: any = {
					Template = kind,
					Name = kind,
					Health = tonumber(string.match(block, "Health = (%d+)")),
					Damage = tonumber(string.match(block, "Damage = ([%d%.]+)")),
					WalkSpeed = tonumber(string.match(block, "WalkSpeed = (%d+)")),
				}
				local applied, ok, code = s.stats.applyTo(config, 7)
				check(ok, `{kind}: {code}`)
				check(applied.config ~= config and config.Variant == nil, "a copy")
				check(#s.weapons.BY_TEMPLATE[kind] > 1, kind .. ": weapons")
				check(s.profiles.Profiles[kind].archetype == "biped", kind .. ": profile")
				check(s.voices[kind], kind .. ": voice")
				check(library.variantFor(kind, 0.5), kind .. ": presets")
				check(s.factory.GetTemplate(kind), kind .. ": factory fallback")
			end
			check(
				string.find(server, "EnemyStats.unit(seed, EnemyStats.PRESET_STREAM)", 1, true),
				"own stream"
			)
			check(s.stats.PRESET_STREAM > s.stats.RANK_STREAM, "apart from the other streams")
			check(string.find(server, "FigureLibrary.start()", 1, true), "preload at boot")
			check(
				string.find(
					server,
					'FigureLibrary.topple(root, humanoid, model:GetAttribute("RigKind"))',
					1,
					true
				),
				"death pose"
			)
			check(string.find(server, "attachFigureWeapon(model, config, position)", 1, true), "weapon")
		end,
	},
}

-- The cases reach the kit fake through the subject, which fakeAsset also needs.
for _, case in cases do
	local run = case.run
	case.run = function(s)
		s.fakeKit = fakeKit
		local subject = table.clone(s)
		subject.load = function(races: any?, orcKitId: number?): any
			local library = s.load(races, orcKitId)
			library.testCloths = cloths(s) -- for raceOf
			return library
		end
		run(subject)
	end
end

return cases
