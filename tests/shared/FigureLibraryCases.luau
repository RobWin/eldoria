--!strict
-- Tests for src/server/FigureLibrary.luau on Lune's Roblox Instances with a fake asset loader, over the real
-- RosterManifest. No Studio execution: InsertService, the welds under physics and the death tween are not covered.
-- The modular kit is tested the same way, with a fake kit asset over KitManifest.
-- Subject: load() (a fresh module), manifest, kitManifest, lookData, roblox, factory, stats, weapons, profiles, voices, items, read.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local TYPES = { "OrcRaider", "DwarfOutlaw", "ElfRogue" }

local function check(condition: any, message: string)
	assert(condition, message)
end

-- A loaded figure asset as InsertService returns it: one MeshPart per preset and part, at a smaller scale than the
-- manifest, plus a script.
local function fakeAsset(s: any, library: any, raceId: string, stale: string?): any
	if raceId == "kit" then
		return s.fakeKit(s)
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
	for _, race in s.manifest.races do
		if race.id ~= raceId then
			continue
		end
		for _, preset in race.presets do
			for _, partName in library.PARTS do
				local size = preset.mesh[partName][2]
				local at = where[partName] or { 0, 2, 0 }
				local mesh = Instance.new("MeshPart")
				mesh.Name = `{preset.id}__{partName}`
				local tall = if stale == preset.id and partName == "Head" then 1.1 else 1
				mesh.Size = Vector3.new(size[1] * 0.5, size[2] * 0.5 * tall, size[3] * 0.5)
				mesh.CFrame = CFrame.new(at[1], at[2], at[3])
				mesh.Parent = holder
			end
		end
	end
	return asset
end

-- The uploaded kit: one MeshPart per manifest mesh, at 0.28 of the manifest studs. `mode` breaks one mesh.
local function fakeKit(s: any, mode: string?): any
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local where: { [string]: any } = {
		body__dwarf__LeftUpperArm__skin = { -1, 3, 0 },
		body__dwarf__RightUpperArm__skin = { 1, 3, 0 },
		face__dwarf_broadnose__Head__skin = { 0, 5, 0 },
		body__dwarf__LeftFoot__skin = { -0.5, 0, 0 },
	}
	local asset = Instance.new("Model")
	for name, spec in s.kitManifest.meshes do
		local victim = name == "headgear__miner_cap__Head__fixed"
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

-- Runs start() with synchronous threads. `load(assetId)` gives the asset, errors or yields.
local function start(s: any, library: any, load: (number) -> any): (any, { string }, any)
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
	if assetId == library.KITS.Dwarf.assetId then
		return "kit"
	end
	for _, entry in library.RACES do
		if entry.assetId == assetId then
			return entry.race
		end
	end
	error("unknown asset " .. assetId)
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
			check(#creatures:GetChildren() == 32, "32 templates, got " .. #creatures:GetChildren())
			for id, count in asked do
				check(count == 1, "loaded once " .. id)
			end
			local template = creatures:FindFirstChild("OrcRaider_orc_ironjaw_v1")
			check(template, "named <Type>_<presetId>")
			check(creatures:FindFirstChild("ElfRogue_elf_f_moonblade_v1"), "female elves are ElfRogue")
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
			local size = s.manifest.races[1].presets[1].mesh.Head[2]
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
			hand.Name = "OrcRaider_orc_redcrest_v1"
			local assets = s.roblox.Instance.new("Folder")
			local creatures = s.roblox.Instance.new("Folder")
			creatures.Name = "Creatures"
			creatures.Parent = assets
			hand.Parent = creatures
			local warnings: { string } = {}
			library.start({
				assets = assets,
				loadAsset = function(id: number): any
					return fakeAsset(s, library, raceOf(library, id), "orc_ironjaw_v1")
				end,
				spawn = function(fn: () -> ())
					fn()
				end,
				wait = function() end,
				warn = function(message: string)
					table.insert(warnings, message)
				end,
			})
			check(creatures:FindFirstChild("OrcRaider_orc_redcrest_v1") == hand, "not overwritten")
			check(creatures:FindFirstChild("OrcRaider_orc_ironjaw_v1") == nil, "stale mesh: not published")
			check(#creatures:GetChildren() == 31, "the rest is built, got " .. #creatures:GetChildren())
			check(#warnings == 1 and string.find(warnings[1], "proportions", 1, true), "reported")
			check(library.spawnModel("orc", "orc_redcrest_v1") == nil, "a hand-authored template is not ours")
		end,
	},
	{
		name = "figures: preset selection is deterministic and takes loaded presets only",
		run = function(s)
			local library = s.load()
			-- Before anything is loaded: any preset of the type, so that the spawn has a stable variant.
			check(library.variantFor("OrcRaider", 0) == "orc_ironjaw_v1", "first of all")
			check(library.variantFor("Bandit", 0.5) == nil, "no figures for other types")
			check(library.spawnModel("orc", 1) == nil, "nothing loaded")
			start(s, library, function(id)
				local race = raceOf(library, id)
				if race == "elf_f" then
					error("moderated")
				end
				return fakeAsset(s, library, race, "orc_ironjaw_v1")
			end)
			local seen: { [string]: boolean } = {}
			for i = 0, 99 do
				local u = i / 100
				local orc, elf = library.variantFor("OrcRaider", u), library.variantFor("ElfRogue", u)
				check(orc == library.variantFor("OrcRaider", u), "deterministic")
				check(orc ~= "orc_ironjaw_v1", "only built presets")
				check(string.sub(elf, 1, 6) == "elf_m_", "only the loaded race")
				seen[orc] = true
			end
			local count = 0
			for _ in seen do
				count += 1
			end
			check(count == 7, "every built preset occurs, got " .. count)
			check(library.variantFor("OrcRaider", 0.999999) ~= nil, "upper edge")
			local a, b = library.spawnModel("elf", 12), library.spawnModel("elf", 12)
			check(a and b and a ~= b and a.Name == b.Name and a.Parent == nil, "unparented clones")
			check(library.spawnModel("dwarf", "dwarf_elder_v1").Name == "DwarfOutlaw_dwarf_elder_v1", "by id")
			check(library.spawnModel("dwarf", -3), "negative seed")
			check(library.spawnModel("dwarf", "orc_scout_v1") == nil, "preset of another race")
			check(library.spawnModel("elf_f", 1) == nil and library.spawnModel("human", 1) == nil, "none")
			check(
				library.spawnModel("orc", 0 / 0) == nil and library.spawnModel("orc", nil) == nil,
				"bad seed"
			)
		end,
	},
	{
		name = "figures: a failed or hanging load is retried once, warns and leaves the factory model",
		run = function(s)
			for _, mode in { "error", "hang" } do
				local library = s.load()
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
				check(#warnings == 5, mode .. ": one warning per asset, got " .. #warnings)
				check(not library.kitReady("Dwarf") and library.librarySettled(), mode .. ": no kit")
				check(asked[library.KITS.Dwarf.assetId] == 2, mode .. ": two kit attempts")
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
			check(library.settled("Bandit") and library.settled(nil), "no figures, nothing to wait for")
			local threads: { () -> () } = {}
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
			check(not library.librarySettled(), "the dwarf kit is still loading")
			finishAsset(5)
			check(library.kitReady("Dwarf"), "kit built")
			check(
				library.awaitSettled(function()
					error("nothing to wait for")
				end),
				"all settled"
			)
		end,
	},
	{
		name = "figures: no assets folder settles at once; the hub loads all five assets like every place",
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
				loads == 5 and #warnings == 0 and #creatures:GetChildren() == 32,
				"five assets, 32 templates"
			)
			check(string.find(s.read(SERVER), "FigureLibrary.start()", 1, true), "no role: the hub loads too")
		end,
	},
	{
		name = "figures: playerPreset takes the chosen built preset of the race, else the first built one",
		run = function(s)
			local library = s.load()
			check(not library.librarySettled() and library.playerPreset("Orc") == nil, "nothing built")
			check(not library.isBuilt("orc_ironjaw_v1"), "unbuilt")
			start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id), "orc_ironjaw_v1")
			end)
			check(library.playerPreset("Orc") == "orc_redcrest_v1", "first built, the stale one skipped")
			check(library.playerPreset("Orc", "orc_scout_v1") == "orc_scout_v1", "chosen")
			check(library.playerPreset("Orc", "orc_ironjaw_v1") == "orc_redcrest_v1", "unbuilt choice")
			check(
				library.playerPreset("Orc", "dwarf_elder_v1") == "orc_redcrest_v1",
				"choice of another race"
			)
			check(library.playerPreset("Dwarf") == nil, "dwarf players wear the kit, not a figure")
			check(library.playerPreset("Elf") == "elf_m_dawnblade_v1", "elf default")
			check(library.playerPreset("Elf", "elf_f_ivyguard_v1") == "elf_f_ivyguard_v1", "female elf")
			check(library.playerPreset("Human") == nil and library.playerPreset("orc") == nil, "no figures")
			check(library.isBuilt("dwarf_elder_v1") and not library.isBuilt(nil), "isBuilt")
			check(library.wearPlan("orc_ironjaw_v1") == nil and library.wearPlan(nil) == nil, "no plan")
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
			local female, male = "elf_f_ivyguard_v1", "elf_m_dawnblade_v1"
			check(library.playerPreset("Elf") == nil, "no female default while elf_m loads")
			check(library.playerPreset("Elf", male) == nil, "chosen still loading")
			check(library.playerPreset("Elf", female) == female, "chosen and built")
			check(library.playerPreset("Orc") == nil, "orc loading")
			finishAsset(3)
			check(library.playerPreset("Elf") == male, "elf default")
			check(library.playerPreset("Elf", male) == male, "choice arrived")
			check(library.playerPreset("Orc") == nil, "still loading")
			finishAsset(1)
			check(library.playerPreset("Orc") == "orc_ironjaw_v1", "orc default, dwarf still loading")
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
			for _, race in s.manifest.races do
				for _, preset in race.presets do
					local plan, template = library.wearPlan(preset.id)
					check(plan and template, preset.id)
					count += 1
					local parts = 0
					for _ in plan.parts do
						parts += 1
					end
					check(parts == 15 and #plan.layers == 15, preset.id .. ": 15 parts and layers")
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
					check(#layers == 15, preset.id .. ": worn")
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
			check(count == 32, "32 presets")
		end,
	},
	{
		name = "kit: the loaded asset becomes a private library; its plan is worn in colour and restored",
		run = function(s)
			local Instance, Color3 = s.roblox.Instance, s.roblox.Color3
			local library = s.load()
			check(not library.kitReady("Dwarf") and library.kitPlan("Dwarf", {}) == nil, "before start")
			local creatures, warnings = start(s, library, function(id)
				return fakeAsset(s, library, raceOf(library, id))
			end)
			check(#warnings == 0, table.concat(warnings, "\n"))
			check(#creatures:GetChildren() == 32, "enemy templates unchanged")
			check(library.kitReady("Dwarf") and not library.kitReady("Orc"), "dwarf only")
			local choice = s.lookData.kitChoice("Dwarf", { kitHairColor = "red" })
			choice.headgear = "dwarf_helm" -- as a worn IronHelm sets it
			local plan, folder = library.kitPlan("Dwarf", choice)
			check(folder.Parent == nil and folder:GetAttribute("ReviewStatus") == "Approved", "private")
			check(#folder:GetChildren() == 16 + 138, "parts and meshes, got " .. #folder:GetChildren())
			local spec = s.kitManifest.meshes["headgear__miner_cap__Head__fixed"]
			local cap = folder:FindFirstChild("headgear__miner_cap__Head__fixed")
			check(math.abs(cap.Size.X - spec.size[1]) < 1e-3, "size from the manifest")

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
				:FindFirstChild("headgear__dwarf_helm.hearthguard__Head__fixed")
			check(helm and helm.Color == Color3.fromRGB(255, 255, 255), "fixed colours stay white")
			local restored = s.wear.restore(model, deps)
			check(restored and model:FindFirstChild("CharacterKitLayers") == nil, "restored")
			local head = model:FindFirstChild("Head")
			check(head.Color == skin and head.Transparency == 0, "original colour and visibility")
		end,
	},
	{
		name = "kit: a missing, double or misshapen mesh builds no kit; the figures are built anyway",
		run = function(s)
			for _, mode in { "missing", "twice", "stale" } do
				local library = s.load()
				local creatures, warnings = start(s, library, function(id)
					local race = raceOf(library, id)
					return if race == "kit" then s.fakeKit(s, mode) else fakeAsset(s, library, race)
				end)
				check(not library.kitReady("Dwarf") and library.kitPlan("Dwarf", {}) == nil, mode)
				check(#creatures:GetChildren() == 32 and library.librarySettled(), mode .. ": the rest")
				check(
					#warnings == 1 and string.find(warnings[1], "kit of Dwarf", 1, true),
					mode .. ": warned"
				)
				check(string.find(warnings[1], "miner_cap", 1, true), mode .. ": names the mesh")
			end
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
			check(threads == 5, "one thread per asset")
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
		run(s)
	end
end

return cases
