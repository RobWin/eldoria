--!strict
-- Tests for src/server/EnemyRigBuilder.luau on Lune's Roblox Instances with a fake asset loader, over the real EnemyRigData,
-- the real loadAsset of FigureLibrary and the real AssetLibrary. No Studio execution: InsertService, physics and clips
-- on the rig are not covered.
-- Subject: data, figures() (a fresh FigureLibrary), roster, roblox, read, load(path, script).
type Case = { name: string, run: (any) -> () }

local BUILDER = "src/server/EnemyRigBuilder.luau"
local SERVER = "src/server/EldoriaServer.server.luau"
local AT = { 40, 7, -9 } -- where the fake asset stands

-- The six toy enemies wired with four presets each.
local TOYS = { "Zombie", "SkeletonArcher", "Bandit", "OrcShaman", "ShadowCultist", "Necromancer" }

local function check(condition: any, message: string)
	assert(condition, message)
end

local function presetOf(s: any, assetId: number): (any, any)
	for _, rig in s.data do
		for _, preset in rig.presets do
			if preset.assetId == assetId then
				return rig, preset
			end
		end
	end
	error("unknown asset " .. assetId)
end

-- A loaded Model: one body mesh per part (the head has a face and glowing eyes), filled up to meshCount, one mesh per
-- sub-Model. `mode` breaks it.
local function fakeAsset(s: any, rig: any, preset: any, mode: string?): any
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local asset = Instance.new("Model")
	local count = 0
	local function add(name: string, at: { number }, size: { number })
		local scale = if mode == "scale" then 0.28 else 1
		local side = if mode == "turned" then -1 else 1
		local mesh = Instance.new("MeshPart")
		mesh.Name = name
		mesh.Size = Vector3.new(size[1], size[2], size[3]) * scale
		mesh.CFrame = CFrame.new(AT[1] + at[1] * side * scale, AT[2] + at[2] * scale, AT[3] + at[3] * scale)
		mesh.Color = s.roblox.Color3.new(0.5, 0.5, 0.5)
		local holder = Instance.new("Model")
		holder.Parent = asset
		mesh.Parent = holder
		count += 1
	end
	for part, spec in rig.parts do
		if part == "Head" then
			add("face__test__Head__skin", spec.centre, spec.size)
			add("eyes__test_glow__Head__fixed", spec.centre, { 0.5, 0.2, 0.2 })
		elseif not (mode == "limb" and part == "LeftHand") then
			local tall = if string.find(part, "Foot$") then spec.centre[2] * 2 else spec.size[2]
			add(`body__test__{part}__skin`, spec.centre, { spec.size[1], tall, spec.size[3] })
		end
	end
	local target = preset.meshCount - (if mode == "count" then 1 else 0)
	while count < target do
		local name = if mode == "twice"
			then "gear__same__UpperTorso__fixed"
			else `gear__g{count}__UpperTorso__fixed`
		add(name, rig.parts.UpperTorso.centre, { 1, 1, 1 })
	end
	if mode == "name" then
		asset:FindFirstChild("face__test__Head__skin", true).Name = "Cube"
	end
	return asset
end

-- start() with synchronous threads; load(assetId) gives the asset, errors or yields.
local function start(s: any, load: (number) -> any): (any, any, { string })
	local builder = s.load(BUILDER, { Parent = { EnemyRigData = s.data } })
	local assets = s.roblox.Instance.new("Folder")
	local warnings: { string } = {}
	builder.start({
		load = s.figures().loadAsset,
		loadAsset = load,
		assets = assets,
		spawn = function(fn: () -> ())
			local ok, err = coroutine.resume(coroutine.create(fn))
			assert(ok, err)
		end,
		wait = function() end,
		warn = function(message: string)
			table.insert(warnings, message)
		end,
	})
	return builder, assets:FindFirstChild("Creatures"), warnings
end

local function loadAll(s: any): (number) -> any
	return function(id)
		local rig, preset = presetOf(s, id)
		return fakeAsset(s, rig, preset)
	end
end

local cases: { Case } = {
	{
		name = "enemy rigs: standard R15 joints at the spec pivots, parts at the spec centres",
		run = function(s)
			local _, creatures, warnings = start(s, loadAll(s))
			check(#warnings == 0, tostring(warnings[1]))
			check(#creatures:GetChildren() == 42, "forty-two templates")
			local parents = { Root = "HumanoidRootPart", Waist = "LowerTorso", Neck = "UpperTorso" }
			local children = { Root = "LowerTorso", Waist = "UpperTorso", Neck = "Head" }
			for _, side in { "Left", "Right" } do
				local chain = {
					{ "Shoulder", "UpperTorso", side .. "UpperArm" },
					{ "Elbow", side .. "UpperArm", side .. "LowerArm" },
					{ "Wrist", side .. "LowerArm", side .. "Hand" },
					{ "Hip", "LowerTorso", side .. "UpperLeg" },
					{ "Knee", side .. "UpperLeg", side .. "LowerLeg" },
					{ "Ankle", side .. "LowerLeg", side .. "Foot" },
				}
				for _, joint in chain do
					parents[side .. joint[1]], children[side .. joint[1]] = joint[2], joint[3]
				end
			end
			for _, rig in s.data do
				for _, preset in rig.presets do
					-- A clone, as makeEnemy takes it.
					local model = creatures:FindFirstChild(`{rig.template}_{preset.id}`):Clone()
					local motors = 0
					for _, item in model:GetDescendants() do
						motors += if item:IsA("Motor6D") then 1 else 0
					end
					check(motors == 15, "15 joints")
					for name, parent in parents do
						local child = model:FindFirstChild(children[name])
						local motor = child:FindFirstChild(name)
						check(motor and motor:IsA("Motor6D"), "joint " .. name)
						check(motor.Part0 == model:FindFirstChild(parent) and motor.Part1 == child, name)
						local pivot = rig.parts[children[name]].pivot
						local want = s.roblox.Vector3.new(pivot[1], pivot[2], pivot[3])
						local a, b = motor.Part0.CFrame * motor.C0, child.CFrame * motor.C1
						check((a.Position - want).Magnitude < 1e-3, name .. ": pivot from the parent")
						check((b.Position - want).Magnitude < 1e-3, name .. ": pivot from the child")
					end
					for name, spec in rig.parts do
						local part = model:FindFirstChild(name)
						local want = s.roblox.Vector3.new(spec.centre[1], spec.centre[2], spec.centre[3])
						check((part.CFrame.Position - want).Magnitude < 1e-3, name .. ": centre")
						check(part.Transparency == 1 and not part.Anchored, name .. ": hidden and free")
					end
				end
			end
		end,
	},
	{
		name = "enemy rigs: AssetLibrary finds them; humanoid, animator, grips, attributes and feet",
		run = function(s)
			local _, creatures = start(s, loadAll(s))
			local library = s.load("src/server_storage/EldoriaAssets/AssetLibrary.luau", {
				Parent = { Creatures = creatures },
			})
			for _, rig in s.data do
				for _, preset in rig.presets do
					local model = library.GetCreature(rig.template, preset.id)
					check(model, preset.id .. ": found")
					check(model:GetAttribute("RigStyle") == "Clips", "RigStyle")
					check(model:GetAttribute("RigKind") == "Biped", "RigKind")
					check(model:GetAttribute("Source") == "EnemyRig", "Source")
					check(model:GetAttribute("ReviewStatus") == "Approved", "ReviewStatus")
					local humanoid = model:FindFirstChildOfClass("Humanoid")
					check(humanoid.RigType == s.roblox.Enum.HumanoidRigType.R15, "R15")
					check(
						not humanoid.AutomaticScalingEnabled and not humanoid.BreakJointsOnDeath,
						"settings"
					)
					check(humanoid:FindFirstChildOfClass("Animator"), "animator")
					local root = model.PrimaryPart
					local feet = root.CFrame.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
					check(root.Name == "HumanoidRootPart" and math.abs(feet) < 1e-3, "feet at 0")
					for _, side in { "Left", "Right" } do
						local grip =
							model:FindFirstChild(side .. "Hand"):FindFirstChild(side .. "GripAttachment")
						check(grip and grip:IsA("Attachment"), side .. " grip")
					end
				end
			end
		end,
	},
	{
		name = "enemy rigs: meshes keep their place, are welded to their part, only the glow is neon",
		run = function(s)
			local _, creatures = start(s, loadAll(s))
			for _, rig in s.data do
				for _, preset in rig.presets do
					local model = creatures:FindFirstChild(`{rig.template}_{preset.id}`)
					local count, neon = 0, 0
					for _, mesh in model:GetChildren() do
						if not mesh:IsA("MeshPart") then
							continue
						end
						count += 1
						local partName = string.match(mesh.Name, "^Skin_.-__.-__(%a+)__")
						local weld = mesh:FindFirstChild("SkinWeld")
						check(weld.Part0 == model:FindFirstChild(partName) and weld.Part1 == mesh, mesh.Name)
						local centre = rig.parts[partName].centre
						local want = s.roblox.Vector3.new(centre[1], centre[2], centre[3])
						local held = weld.Part0.CFrame * weld.C0
						check((held.Position - want).Magnitude < 1e-3, mesh.Name .. ": place")
						check((mesh.CFrame.Position - want).Magnitude < 1e-3, mesh.Name .. ": own frame")
						check(
							mesh.Massless
								and not mesh.CanCollide
								and not mesh.CanTouch
								and not mesh.CanQuery
								and not mesh.Anchored,
							mesh.Name .. ": physics"
						)
						check(mesh.Color == s.roblox.Color3.new(1, 1, 1), mesh.Name .. ": colour")
						local glow = mesh.Material == s.roblox.Enum.Material.Neon
						check(
							glow == (string.find(mesh.Name, "_glow__", 1, true) ~= nil),
							mesh.Name .. ": neon"
						)
						neon += if glow then 1 else 0
					end
					check(count == preset.meshCount and neon == 1, `{preset.id}: {count} meshes, {neon} neon`)
				end
			end
		end,
	},
	{
		name = "enemy rigs: variantFor gives built presets of that type only, each of them",
		run = function(s)
			local fresh = s.load(BUILDER, { Parent = { EnemyRigData = s.data } })
			check(fresh.variantFor("OrcRaider", 0.5) == nil, "nothing before start")
			check(fresh.settled("OrcRaider"), "never started: nobody waits")
			local failed = "skeleton_warrior_rare"
			local builder = start(s, function(id)
				local rig, preset = presetOf(s, id)
				if preset.id == failed then
					error("no access")
				end
				return fakeAsset(s, rig, preset)
			end)
			local wanted =
				{ OrcRaider = 3, Skeleton = 3, Minotaur = 1, CaveTroll = 1, Goblin = 4, Kobold = 4 }
			for _, template in TOYS do
				(wanted :: any)[template] = 4
			end
			for template, want in wanted do
				local seen, count = {}, 0
				for step = 0, 99 do
					local id = builder.variantFor(template, step / 100)
					check(id and id ~= failed and builder.isBuilt(id), `{template}: {id}`)
					if not seen[id] then
						seen[id] = true
						count += 1
					end
				end
				check(count == want, `{template}: {count} presets`)
			end
			check(builder.variantFor("DwarfOutlaw", 0.5) == nil, "other types keep their figure")
			for _, race in s.roster.races do
				for _, preset in race.presets do
					check(not builder.isBuilt(preset.id), preset.id .. ": id of a player figure")
				end
			end
		end,
	},
	{
		name = "enemy rigs: a type without a factory model shows its stand-in while none of its presets is built",
		run = function(s)
			local expected: { [string]: string } = {
				Zombie = "Skeleton",
				SkeletonArcher = "Skeleton",
				ShadowCultist = "Skeleton",
				Necromancer = "Skeleton",
				OrcShaman = "OrcRaider",
				AxeKnight = "Bandit",
			}
			local fresh = s.load(BUILDER, { Parent = { EnemyRigData = s.data } })
			local whole = start(s, loadAll(s))
			local broken = start(s, function(id)
				local rig, preset = presetOf(s, id)
				-- One preset of the shaman loads, nothing of the others.
				if expected[rig.template] and preset.id ~= "orc_shaman_rare" then
					error("no access")
				end
				return fakeAsset(s, rig, preset)
			end)
			for template, standIn in expected do
				check(fresh.lookOf(template) == standIn, template .. ": switch off")
				check(whole.lookOf(template) == template, template .. ": its own model")
				local want = if template == "OrcShaman" then template else standIn
				check(broken.lookOf(template) == want, template .. ": failed load")
				check(broken.settled(template) and broken.variantFor(standIn, 0.5), "ready to spawn")
			end
			for _, template in { "Bandit", "Goblin", "Skeleton", "OrcRaider", "Wolf" } do
				check(fresh.lookOf(template) == template, template .. ": has a model of its own")
			end
			local count = 0
			for template in fresh.STAND_IN do
				check(expected[template], template)
				count += 1
			end
			check(count == 6, "six stand-ins")
		end,
	},
	{
		name = "enemy rigs: a failed, hanging or unexpected asset is left out, reported and settled",
		run = function(s)
			for _, mode in { "error", "hang", "count", "twice", "name", "limb", "scale", "turned" } do
				local builder, creatures, warnings = start(s, function(id)
					local rig, preset = presetOf(s, id)
					if rig.template ~= "OrcRaider" then
						return fakeAsset(s, rig, preset)
					elseif mode == "error" then
						error("no access")
					elseif mode == "hang" then
						coroutine.yield()
					end
					return fakeAsset(s, rig, preset, mode)
				end)
				check(builder.variantFor("OrcRaider", 0) == nil, mode .. ": no orc")
				check(#creatures:GetChildren() == 39, mode .. ": the others are built")
				check(#warnings == 3, `{mode}: one warning per preset, got {#warnings}`)
				check(
					builder.settled("OrcRaider") and builder.awaitSettled(function() end),
					mode .. ": settled"
				)
			end
		end,
	},
	{
		name = "enemy rigs: pending while loading, bounded wait, a hand-authored template stays",
		run = function(s)
			local builder = s.load(BUILDER, { Parent = { EnemyRigData = s.data } })
			local assets = s.roblox.Instance.new("Folder")
			local creatures = s.roblox.Instance.new("Folder")
			creatures.Name = "Creatures"
			creatures.Parent = assets
			local own = s.roblox.Instance.new("Model")
			own.Name = "Minotaur_minotaur_brute_uncommon"
			own.Parent = creatures
			local threads: { () -> () } = {}
			builder.start({
				load = loadAll(s),
				assets = assets,
				spawn = function(fn)
					table.insert(threads, fn)
				end,
				warn = error,
			})
			check(#threads == 42 and not builder.settled("Skeleton"), "loading in the background")
			check(builder.settled("DwarfOutlaw"), "other types do not wait")
			local waited = 0
			check(not builder.awaitSettled(function(seconds)
				waited += seconds
			end), "timeout")
			check(waited < builder.SETTLE_TIMEOUT + 1, "bounded")
			for _, thread in threads do
				thread()
			end
			check(builder.settled("Skeleton") and builder.awaitSettled(function() end), "settled")
			check(
				own.Parent == creatures and not builder.isBuilt("minotaur_brute_uncommon"),
				"own model stays"
			)
		end,
	},
	{
		name = "enemy rigs: server and port wiring (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			local function at(needle: string): number
				local found = string.find(server, needle, 1, true)
				assert(found, "missing: " .. needle)
				return found
			end
			check(at("FigureLibrary.start()") < at("EnemyRigBuilder.start()"), "after FigureLibrary")
			-- The switch: read once, default off, both the loading and the roster follow it.
			at('local enemyRigs = ServerStorage:GetAttribute("EldoriaEnemyRigs") == true')
			at("if enemyRigs then\n\tEnemyRigBuilder.start()")
			at("RealmEnemies.roster(camps, realm, regionOf, enemyRigs)")
			check(
				at("EnemyRigBuilder.variantFor(look, roll)") < at("or FigureLibrary.variantFor(look, roll)"),
				"rig before figure"
			)
			at("and EnemyRigBuilder.settled(def[1].Template)")
			check(at("\t\tEnemyRigBuilder.awaitSettled()") < at("pcall(director.step)"), "camps wait")
			at("source == FigureLibrary.SOURCE or source == EnemyRigBuilder.SOURCE")
			for _, rig in s.data do
				at(`\tTemplate = "{rig.template}",`)
			end
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			check(string.find(port, 'GetAttribute("RigStyle") == "Clips"', 1, true), "attack stamp")
		end,
	},
}

return cases
