--!strict
-- Tests for the swinging elf cloak and knight cape: ClothSim (pure), the cloth entries of the manifests, FigureLibrary and
-- CharacterKitWear with it on Lune's Roblox Instances with fake assets, and the client script over a fake CollectionService.
-- No Studio run: the import of a skinned mesh, its deformation and the look are NOT covered.
-- Subject: { sim, figures = subject of FigureLibraryCases, roblox, runClient(environment) }.
type Case = { name: string, run: (any) -> () }

local FRAME = 1 / 60
local ELF = "robelior_elf_m"
local PRESET = "robelior_elf_m_v1"
local CLOAK_ASSET = 4242
local CAPE_ASSET = 4343 -- the skinned cape of the Robelior knight
local LEATHER_ASSET, LEATHER_CAPE_ASSET = 4444, 4545 -- his leather armour and its skinned cape
local RIGID_CAPE = { "cape__lion_blue__UpperTorso__fixed", "cape__lion_blue__LowerTorso__fixed" }
local RIGID_LEATHER_CAPE =
	{ "cape__leather_brown__UpperTorso__fixed", "cape__leather_brown__LowerTorso__fixed" }
local CLOTH = {
	kind = "cloak",
	assetId = CLOAK_ASSET,
	mesh = "flex_cloak",
	part = "UpperTorso",
	offset = { 0, -1.2863, 1.0859 },
	size = { 3.5713, 3.7966, 0.8706 },
}

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

-- Runs the simulation for `seconds` at a constant world velocity, upright and facing -Z.
local function simulate(sim: any, seconds: number, velocity: { number }, options: any?): any
	local o: any = options or {}
	local state = o.state or sim.new()
	local dt = o.dt or FRAME
	local x, y, z = 0, 0, 0
	for frame = 1, math.floor(seconds / dt + 0.5) do
		x, y, z = x + velocity[1] * dt, y + velocity[2] * dt, z + velocity[3] * dt
		sim.step(state, {
			dt = dt,
			time = frame * dt,
			x = x,
			y = y,
			z = z,
			right = o.right or { 1, 0, 0 },
			up = o.up or { 0, 1, 0 },
			back = o.back or { 0, 0, 1 },
			wind = o.wind or { 0, 0, 0 },
		})
		for bone = 1, 9 do
			local swing, side = state.swing[bone], state.side[bone]
			assert(swing >= sim.MIN_SWING and swing <= sim.MAX_SWING, `swing {bone}: {swing}`)
			assert(math.abs(side) <= sim.MAX_SIDE, `side {bone}: {side}`)
		end
	end
	return state
end

local function chain(state: any): number
	return state.swing[4] + state.swing[5] + state.swing[6] -- M, from the shoulder to the hem
end

-- The three Robelior races with the cloak on the elf, whatever the committed manifest says.
local function manifestWith(s: any, cloth: any): any
	local races: { any } = table.clone(s.figures.raceFigures.races)
	for index, race in races do
		if race.id == ELF then
			local copy, preset = table.clone(race), table.clone(race.presets[1])
			preset.cloth = cloth
			copy.presets = { preset }
			races[index] = copy
		end
	end
	return { races = races }
end

local function fakeFigure(s: any, races: any): any
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local where: { [string]: any } =
		{ LeftUpperArm = { 1, 3 }, RightUpperArm = { -1, 3 }, Head = { 0, 5 }, LeftFoot = { 0.5, 0 } }
	local asset = Instance.new("Model")
	for _, race in races do
		for key, spec in if race.id == ELF then race.presets[1].mesh else {} do
			local at = where[key] or { 0, 2 }
			local mesh = Instance.new("MeshPart")
			mesh.Name = key
			mesh.Size = Vector3.new(spec[2][1], spec[2][2], spec[2][3]) * 0.28
			mesh.CFrame = CFrame.new(at[1], at[2], 0)
			mesh.Parent = asset
		end
	end
	return asset
end

-- mode: nil a good one, "unnamed", "boneless", "metres". size: nil the one of the elf.
local function fakeCloak(s: any, mode: string?, size: { number }?): any
	local Instance, Vector3 = s.roblox.Instance, s.roblox.Vector3
	local asset = Instance.new("Model")
	local mesh = Instance.new("MeshPart")
	mesh.Name = if mode == "unnamed" then "something" else CLOTH.mesh
	local studs: { number } = size or CLOTH.size
	mesh.Size = Vector3.new(studs[1], studs[2], studs[3]) * (if mode == "metres" then 0.28 else 1)
	mesh.Parent = asset
	Instance.new("Script").Parent = mesh
	Instance.new("Decal").Parent = mesh
	if mode ~= "boneless" then
		local root = Instance.new("Bone")
		root.Name = "CloakRoot"
		root.Parent = mesh
		for _, name in s.sim.BONES do
			local parent = if string.sub(name, -1) == "1"
				then root
				else mesh:FindFirstChild(
					string.sub(name, 1, -2) .. (tonumber(string.sub(name, -1)) :: number - 1),
					true
				)
			local bone = Instance.new("Bone")
			bone.Name = name
			bone.Transform = s.roblox.CFrame.new() -- Lune has no default for it
			bone.Parent = parent
			Instance.new("StringValue").Parent = bone
		end
	end
	return asset
end

-- A started library in which only the elf and his cloak load. cloak(): the asset, or it errors.
local function startLibrary(s: any, cloak: () -> any): (any, any, { string })
	local races = manifestWith(s, CLOTH)
	local library = s.figures.load(races)
	library.KITS.Human_m_robelior.assetId = 0
	library.KITS.Human_m_robelior.knightAssetId = 0
	local warnings: { string } = {}
	local folder = s.roblox.Instance.new("Folder")
	library.start({
		assets = folder,
		loadAsset = function(id: number): any
			if id == CLOAK_ASSET then
				return cloak()
			end
			for _, entry in library.RACES do
				if entry.assetId == id and entry.race == ELF then
					return fakeFigure(s, races.races)
				end
			end
			error("not in this test")
		end,
		spawn = function(fn: () -> ())
			assert(coroutine.resume(coroutine.create(fn)))
		end,
		wait = function() end,
		warn = function(message: string)
			if not string.find(message, "not in this test", 1, true) then
				table.insert(warnings, message)
			end
		end,
	})
	return library, folder:FindFirstChild("Creatures"):FindFirstChild("ElfRogue_" .. PRESET), warnings
end

local function boneCount(mesh: any): number
	local count = 0
	for _, item in mesh:GetDescendants() do
		if item:IsA("Bone") then
			count += 1
		end
	end
	return count
end

-- A bare R15 character that wears the plan.
local function wearOn(s: any, library: any, plan: any, source: any): any
	local Instance = s.roblox.Instance
	local model = Instance.new("Model")
	for _, name in { "HumanoidRootPart", table.unpack(library.PARTS) } do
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
	local ok, reason = s.figures.wear.wear(model, plan, source, {
		onDestroying = function(): any
			return { Disconnect = function() end }
		end,
	})
	assert(ok, reason)
	return model
end

-- The base or knight asset of the Robelior man, facing +Z as in its file, so that the kit has to be turned.
local function fakeKit(s: any, kitData: any): any
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local where: { [string]: any } = {
		body__base__LeftUpperArm__skin = { 1, 3 },
		body__base__RightUpperArm__skin = { -1, 3 },
		body__base__LeftFoot__skin = { 0.5, 0 },
	}
	local asset = Instance.new("Model")
	for name, spec in kitData.meshes do
		local at = where[name] or { 0, if spec.part == "Head" then 5 else 2 }
		local mesh = Instance.new("MeshPart")
		mesh.Name = name
		mesh.Size = Vector3.new(spec.size[1], spec.size[2], spec.size[3]) * 0.28
		mesh.CFrame = CFrame.new(at[1], at[2], 0)
		mesh.Parent = asset
	end
	return asset
end

local function capeEntry(s: any): any
	return s.figures.robeliorKnight.slots.cape.options.lion_blue.cloth
end

-- A started library in which only the Robelior man loads. more: [asset id] = function that returns the asset or errors, for
-- what loads beside his two kit assets; an id that is not in it counts as not uploaded. knightFails: the rigid pieces of the
-- knight do not load.
local function startMan(
	s: any,
	more: { [number]: () -> any },
	knightFails: boolean?
): (any, { string }, { [number]: number })
	local function uploaded(id: number): number
		return if more[id] then id else 0
	end
	local library =
		s.figures.load(nil, nil, uploaded(CAPE_ASSET), uploaded(LEATHER_ASSET), uploaded(LEATHER_CAPE_ASSET))
	local warnings: { string } = {}
	local asked: { [number]: number } = {}
	library.start({
		assets = s.roblox.Instance.new("Folder"),
		loadAsset = function(id: number): any
			asked[id] = (asked[id] or 0) + 1
			if id == library.ROBELIOR_BASE_ASSET_ID then
				return fakeKit(s, s.figures.robeliorBase)
			elseif id == library.ROBELIOR_KNIGHT_ASSET_ID and not knightFails then
				return fakeKit(s, s.figures.robeliorKnight)
			elseif more[id] then
				return more[id]()
			end
			error("not in this test")
		end,
		spawn = function(fn: () -> ())
			assert(coroutine.resume(coroutine.create(fn)))
		end,
		wait = function() end,
		warn = function(message: string)
			if not string.find(message, "not in this test", 1, true) then
				table.insert(warnings, message)
			end
		end,
	})
	return library, warnings, asked
end

-- The same without the leather armour. capeId: CAPE_ASSET or 0; cape(): the skinned cape, or it errors.
local function startKnight(
	s: any,
	capeId: number,
	cape: () -> any,
	knightFails: boolean?
): (any, { string }, { [number]: number })
	return startMan(s, if capeId == 0 then {} else { [capeId] = cape }, knightFails)
end

local function layersByKey(plan: any): { [string]: any }
	local found = {}
	for _, layer in plan.layers do
		assert(found[layer.key] == nil, layer.key .. " twice")
		found[layer.key] = layer
	end
	return found
end

local function manChoice(s: any): any
	return s.figures.lookData.kitChoice("Human", { kitBody = "m" })
end

-- The same man asking for the leather armour.
local function leatherChoice(s: any): any
	local choice = table.clone(manChoice(s))
	choice.outfit = "leather"
	return choice
end

local function leatherCloth(s: any): any
	return s.figures.robeliorLeather.slots.cape.options.leather_brown.cloth
end

local function bandit(library: any): any
	return library.enemyModel("Bandit", function(): number
		return 0
	end)
end

-- The kit without the leather armour: whoever asks for it wears the knight, and nothing of it is left in the library.
local function assertKnightOnly(s: any, library: any, label: string)
	assert(library.kitId("Human", "m") == "Human_m_robelior", label .. ": the kit is built")
	assert(library.settled("Bandit"), label .. ": settled")
	local plan, source = library.kitPlan("Human", leatherChoice(s))
	local layers = layersByKey(plan)
	assert(layers.outfit__knight_lion__UpperTorso__fixed, label .. ": the knight")
	for key in s.figures.robeliorLeather.meshes do
		assert(layers[key] == nil and source:FindFirstChild(key) == nil, `{label}: {key}`)
	end
	assert(source:FindFirstChild("Skin_Cloak_leather") == nil, label .. ": no brown cape")
	local model = bandit(library)
	assert(model:FindFirstChild("Skin_outfit__knight_lion__UpperTorso__fixed"), label .. ": bandit")
end

local cases: { Case } = {
	{
		name = "cloth: a standing cloak hangs still; the default wind only moves it a little",
		run = function(s)
			local state = simulate(s.sim, 3, { 0, 0, 0 })
			for bone = 1, 9 do
				assert(state.swing[bone] == 0 and state.side[bone] == 0, "still")
			end
			state = simulate(s.sim, 5, { 0, 0, 0 }, { wind = s.sim.WIND })
			assert(chain(state) > 0.005 and chain(state) < 0.15, "a breeze, got " .. chain(state))
		end,
	},
	{
		name = "cloth: running swings it back, faster further, and it comes to rest again",
		run = function(s)
			local walk, run =
				chain(simulate(s.sim, 3, { 0, 0, -8 })), chain(simulate(s.sim, 3, { 0, 0, -24 }))
			assert(walk > 0.25 and run > walk + 0.3, `walk {walk}, run {run}`)
			local state = simulate(s.sim, 3, { 0, 0, -24 })
			state.px = nil
			simulate(s.sim, 4, { 0, 0, 0 }, { state = state })
			assert(math.abs(chain(state)) < 0.01, "at rest again, got " .. chain(state))
		end,
	},
	{
		name = "cloth: backwards it stays on the body, sideways it trails; the host's axes count, not the world's",
		run = function(s)
			local back = simulate(s.sim, 3, { 0, 0, 16 })
			assert(chain(back) <= 0.15 and back.swing[4] >= s.sim.MIN_SWING, "not into the body")
			assert(simulate(s.sim, 3, { 16, 0, 0 }).side[4] < -0.1, "trails to the left when he goes right")
			assert(simulate(s.sim, 3, { -16, 0, 0 }).side[4] > 0.1, "and the other way round")
			local turned = simulate(s.sim, 3, { 16, 0, 0 }, { right = { 0, 0, 1 }, back = { -1, 0, 0 } }) -- faces +X
			local straight = simulate(s.sim, 3, { 0, 0, -16 })
			assert(near(chain(turned), chain(straight), 1e-6), "facing +X and running +X is running forwards")
		end,
	},
	{
		name = "cloth: falling lifts it and wind from the front blows it back",
		run = function(s)
			assert(chain(simulate(s.sim, 2, { 0, -60, 0 })) > 1.5, "falling")
			assert(chain(simulate(s.sim, 2, { 0, 0, 0 }, { wind = { 0, 0, 30 } })) > 0.3, "wind")
		end,
	},
	{
		name = "cloth: bad input changes nothing; long frames, corrections and teleports stay calm",
		run = function(s)
			local sim = s.sim
			local state = simulate(sim, 1, { 0, 0, -16 })
			local before = table.clone(state.swing)
			local good: any = {
				dt = FRAME,
				time = 1,
				x = 0,
				y = 0,
				z = -16,
				right = { 1, 0, 0 },
				up = { 0, 1, 0 },
				back = { 0, 0, 1 },
			}
			for _, key in { "dt", "time", "x", "y", "z" } do
				for _, value in { 0 / 0, math.huge, -math.huge } do
					local bad = table.clone(good)
					bad[key] = value
					sim.step(state, bad)
				end
			end
			for _, key in { "right", "up", "back" } do
				local bad = table.clone(good)
				bad[key] = { 0, 0 / 0, 0 }
				sim.step(state, bad)
			end
			for _, dt in { 0, -1 } do
				local bad = table.clone(good)
				bad.dt = dt
				sim.step(state, bad)
			end
			for bone = 1, 9 do
				assert(state.swing[bone] == before[bone], "unchanged")
			end
			good.wind = { 0 / 0, 0, 0 }
			sim.step(state, good)
			assert(state.swing[1] == state.swing[1], "bad wind: the default one")
			-- simulate() checks every angle against the limits
			simulate(sim, 20, { 0, 0, -30 }, { dt = 0.5 })
			simulate(sim, 20, { 10, -20, -30 }, { dt = 5 })
			state = sim.new()
			good.wind, good.z = { 0, 0, 0 }, 0
			sim.step(state, good)
			good.z = -10 -- 600 studs/s
			sim.step(state, good)
			assert(state.vz == 0, "a correction is no speed")
			state.swing[1], state.vz = 1, -50
			good.z = -500
			sim.step(state, good)
			assert(state.vz == 0 and state.swing[1] == 0, "a teleport starts at rest")
		end,
	},
	{
		name = "cloth: only the nearest cloaks within the distance are chosen",
		run = function(s)
			local chosen = s.sim.nearest({ a = 5, b = 50, c = 1, d = 130, e = 0 / 0 }, 120, 2)
			assert(chosen.a and chosen.c and not chosen.b and not chosen.d and not chosen.e, "a and c")
			chosen = s.sim.nearest({ a = 5, d = 130 }, 120, 2)
			assert(chosen.a and not chosen.d, "too far")
		end,
	},
	{
		name = "cloth: the manifest entry is optional and validated",
		run = function(s)
			local library = s.figures.load()
			assert(#library.manifestProblems(s.figures.raceFigures) == 0, "committed manifest")
			assert(#library.manifestProblems(manifestWith(s, nil)) == 0, "without")
			assert(#library.manifestProblems(manifestWith(s, CLOTH)) == 0, "with")
			for key, values in
				{
					kind = { "flag", false },
					assetId = { 0, -5, 1.5, 0 / 0, "4242" },
					mesh = { "", 3 },
					part = { "HumanoidRootPart", false },
					offset = { { 0, 0 }, { 0, 0 / 0, 0 }, "x" },
					size = { { 1, 0, 1 }, { 1, math.huge, 1 } },
				} :: { [string]: { any } }
			do
				for _, value in values do
					local bad: any = table.clone(CLOTH)
					bad[key] = value
					local problems = library.manifestProblems(manifestWith(s, bad))
					assert(
						#problems == 1 and string.find(problems[1], PRESET .. ": cloth", 1, true),
						key .. ": reported"
					)
				end
			end
		end,
	},
	{
		name = "cloth: the template gets the cloak with its bones, unresized, tagged and welded to the torso",
		run = function(s)
			local _, template, warnings = startLibrary(s, function()
				return fakeCloak(s)
			end)
			assert(template and #warnings == 0, table.concat(warnings, "\n"))
			local cloak = template:FindFirstChild("Skin_Cloak")
			assert(cloak and cloak:IsA("MeshPart") and cloak:HasTag("EldoriaCloth"), "tagged")
			assert(boneCount(cloak) == 10, "bones kept, got " .. boneCount(cloak))
			for _, item in cloak:GetDescendants() do
				assert(item:IsA("Bone") or item.Name == "SkinWeld", item.ClassName .. " is stripped")
			end
			assert(near(cloak.Size.Y, 3.7966, 1e-4), "imported size")
			assert(
				cloak.Massless and not cloak.CanCollide and not cloak.CanQuery and not cloak.CanTouch,
				"flags"
			)
			local weld, torso = cloak:FindFirstChild("SkinWeld"), template:FindFirstChild("UpperTorso")
			assert(weld.Part0 == torso and weld.Part1 == cloak, "weld")
			assert(
				near(weld.C0.Position.Z, 1.0859, 1e-4) and weld.C0.LookVector.Z < -0.99,
				"behind, not turned"
			)
			assert((cloak.CFrame.Position - (torso.CFrame * weld.C0).Position).Magnitude < 1e-4, "placed")
		end,
	},
	{
		name = "cloth: without a usable cloak the figure is still built",
		run = function(s)
			for _, mode in { "failed", "none", "unnamed", "boneless", "metres" } do
				local library, template, warnings = startLibrary(s, function(): any
					if mode == "failed" then
						error("moderated")
					end
					return if mode == "none" then nil else fakeCloak(s, mode)
				end)
				assert(
					template and library.isBuilt(PRESET) and library.settled("ElfRogue"),
					mode .. ": built"
				)
				assert(template:FindFirstChild("Skin_Cloak") == nil, mode .. ": no cloak")
				assert(#warnings == 1, mode .. ": one warning, got " .. #warnings)
				assert(#library.wearPlan(PRESET).layers == 16, mode .. ": plan without it")
			end
		end,
	},
	{
		name = "cloth: figure and cloak load side by side; a figure that fails leaves nothing behind",
		run = function(s)
			local library = s.figures.load(manifestWith(s, CLOTH))
			local figureId
			for _, entry in library.RACES do
				figureId = if entry.race == ELF then entry.assetId else figureId
			end
			local asked: { [number]: boolean } = {}
			local cloak = fakeCloak(s)
			local waits = 0
			library.start({
				assets = s.roblox.Instance.new("Folder"),
				loadAsset = function(id: number): any
					asked[id] = true
					if id == CLOAK_ASSET then
						return cloak
					end
					return coroutine.yield()
				end,
				spawn = function(fn: () -> ())
					assert(coroutine.resume(coroutine.create(fn)))
				end,
				wait = function()
					assert(asked[figureId] == nil or asked[CLOAK_ASSET], "the cloak is not waited with")
					waits += 1
				end,
				warn = function() end,
			})
			assert(asked[figureId] and asked[CLOAK_ASSET] and waits > 0, "both asked")
			assert(not library.isBuilt(PRESET) and library.settled("ElfRogue"), "settled without a figure")
			assert(not pcall(cloak.GetDescendants, cloak), "the cloak is destroyed")
		end,
	},
	{
		name = "cloth: a player wears it as a layer at its own size; the race preview shows it without bones and tag",
		run = function(s)
			local library = startLibrary(s, function()
				return fakeCloak(s)
			end)
			local plan, template = library.wearPlan(PRESET)
			local layer = plan.layers[#plan.layers]
			assert(
				#plan.layers == 17 and layer.key == "Skin_Cloak" and layer.part == "UpperTorso",
				"last layer"
			)
			assert(layer.slot == nil, "no head slot")
			local model = wearOn(s, library, plan, template)
			local worn = model:FindFirstChild("CharacterKitLayers"):FindFirstChild("Skin_Cloak")
			assert(worn and worn:HasTag("EldoriaCloth") and boneCount(worn) == 10, "tag and bones")
			assert(worn.Size == template:FindFirstChild("Skin_Cloak").Size, "never resized")
			local weld = worn:FindFirstChildWhichIsA("Weld")
			assert(
				weld.Name == "KitWeld" and weld.Part0 == model:FindFirstChild("UpperTorso"),
				"only its own weld"
			)
			s.figures.wear.release(model)

			local shown = library.previewModel("Elf"):FindFirstChild("Skin_Cloak")
			assert(shown and shown.Transparency == 0 and shown.Anchored, "shown")
			assert(not shown:HasTag("EldoriaCloth") and #shown:GetChildren() == 0, "inert")
		end,
	},
	{
		name = "cloth: the client swings cloaks in Workspace only, with one connection, and forgets removed ones",
		run = function(s)
			local Instance, CFrame = s.roblox.Instance, s.roblox.CFrame
			local world = Instance.new("Folder")
			local camera = { CFrame = CFrame.new(0, 0, 0) }
			local function cloakAt(parent: any, z: number, bones: boolean): (any, any)
				local host = Instance.new("Part")
				host.CFrame = CFrame.new(0, 0, z)
				host.Parent = parent
				local cloak = fakeCloak(s, if bones then nil else "boneless"):FindFirstChild(CLOTH.mesh)
				cloak.CFrame = host.CFrame
				cloak.Parent = parent
				local weld = Instance.new("Weld")
				weld.Part0 = host
				weld.Parent = cloak
				return cloak, host
			end
			local near1, host = cloakAt(world, -10, true)
			local far = cloakAt(world, -500, true)
			local stored = cloakAt(Instance.new("Folder"), -10, true)
			local bare = cloakAt(world, -10, false)
			local signals: { [string]: { any } } = { added = {}, removed = {}, frame = {} }
			local function signal(name: string): any
				return {
					Connect = function(_self: any, callback: any): any
						table.insert(signals[name], callback)
						return nil
					end,
				}
			end
			local services: any = {
				CollectionService = {
					GetTagged = function(): { any }
						return { near1, far, stored, bare }
					end,
					GetInstanceAddedSignal = function(): any
						return signal("added")
					end,
					GetInstanceRemovedSignal = function(): any
						return signal("removed")
					end,
				},
				RunService = { PreRender = signal("frame") },
			}
			s.runClient(services, world, camera)
			assert(#signals.frame == 1, "one connection")
			local function frames(count: number, speed: number)
				for _ = 1, count do
					host.CFrame = host.CFrame * CFrame.new(0, 0, -speed * FRAME)
					signals.frame[1](FRAME)
				end
			end
			local function angle(cloak: any): number
				local look = cloak:FindFirstChild("Cloak_M1", true).Transform.LookVector
				return math.asin(math.clamp(look.Y, -1, 1))
			end
			frames(60, 16)
			assert(angle(near1) > 0.1, "swings, got " .. angle(near1))
			assert(angle(far) == 0 and angle(stored) == 0, "far away and stored: untouched")
			camera.CFrame = CFrame.new(0, 0, 900)
			frames(20, 16)
			assert(angle(near1) == 0, "culled: at rest")
			camera.CFrame = CFrame.new(0, 0, 0)
			local late = cloakAt(world, -20, true)
			signals.added[1](late)
			frames(60, 16)
			assert(angle(near1) > 0.1 and angle(late) ~= 0, "back, and a new one in the breeze")
			signals.removed[1](near1)
			local last = angle(near1)
			frames(30, 60)
			assert(angle(near1) == last, "no longer driven")
		end,
	},
	{
		name = "knight cape: the manifest entry is one mesh with the box of the two rigid pieces, and never listed as a kit mesh",
		run = function(s)
			local base, knight = s.figures.robeliorBase, s.figures.robeliorKnight
			local cloth = capeEntry(s)
			assert(
				cloth.kind == "cloak" and cloth.part == "UpperTorso" and cloth.mesh == "flex_cloak",
				"entry"
			)
			local id = cloth.assetId
			assert(type(id) == "number" and id >= 0 and id % 1 == 0, "0 or an asset id")
			assert(knight.meshes[cloth.mesh] == nil and knight.meshes.Skin_Cloak == nil, "no kit mesh")
			-- Centre of the LowerTorso from the centre of the UpperTorso, over the waist joint.
			local up = base.body.UpperTorso.attachments.WaistRigAttachment
			local down = base.body.LowerTorso.attachments.WaistRigAttachment
			for axis = 1, 3 do
				local low, high = math.huge, -math.huge
				for _, key in RIGID_CAPE do
					local mesh = knight.meshes[key]
					local centre = mesh.offset[axis]
						+ (if mesh.part == "LowerTorso" then up[axis] - down[axis] else 0)
					low = math.min(low, centre - mesh.size[axis] / 2)
					high = math.max(high, centre + mesh.size[axis] / 2)
				end
				assert(near(cloth.size[axis], high - low, 1e-3), `size {axis}: {high - low}`)
				assert(near(cloth.offset[axis], (high + low) / 2, 1e-3), `offset {axis}: {(high + low) / 2}`)
			end
			local library = s.figures.load()
			local merged = library.mergeRobelior(base, knight)
			local carried = merged.slots.outfit.options.knight_lion.cloth
			assert(carried.mesh == cloth.mesh and #carried.replaces == 2, "carried through the merge")
			for _, key in RIGID_CAPE do
				assert(table.find(carried.replaces, key) and merged.meshes[key], key .. ": still a fallback")
			end
			assert(cloth.replaces == nil, "the fragment is not changed")
			assert(#s.figures.kitRules.problems(merged) == 0, "a usable manifest")
		end,
	},
	{
		name = "knight cape: loaded, a player wears it instead of both rigid pieces, not turned and not resized",
		run = function(s)
			local size = capeEntry(s).size
			-- Slightly off the manifest: the imported size counts.
			local imported = { size[1], size[2] + 0.01, size[3] }
			local asset = fakeCloak(s, nil, imported)
			local library, warnings, asked = startKnight(s, CAPE_ASSET, function()
				return asset
			end)
			assert(#warnings == 0, table.concat(warnings, "\n"))
			assert(
				asked[CAPE_ASSET] == 1 and not pcall(asset.GetDescendants, asset),
				"loaded once, destroyed"
			)
			local plan, source = library.kitPlan("Human", manChoice(s))
			local layers = layersByKey(plan)
			local cape = layers.Skin_Cloak
			assert(cape and cape.part == "UpperTorso" and cape.slot == "outfit", "the cape")
			assert(near(cape.size[2], imported[2], 1e-4), "imported size, got " .. cape.size[2])
			for _, key in RIGID_CAPE do
				assert(layers[key] == nil, key .. " is replaced")
			end
			assert(
				layers.outfit__knight_lion__UpperTorso__fixed.frame.LookVector.Z > 0.99,
				"the kit is turned"
			)
			assert(cape.frame.LookVector.Z < -0.99, "the cape is not")
			assert(near(cape.frame.Position.Z, capeEntry(s).offset[3], 1e-4), "behind the back")

			local model = wearOn(s, library, plan, source)
			local worn = model:FindFirstChild("CharacterKitLayers"):FindFirstChild("Skin_Cloak")
			assert(near(worn.Size.Y, imported[2], 1e-4), "never resized")
			assert(worn:HasTag("EldoriaCloth") and boneCount(worn) == 10, "tag and bones")
			for _, name in { "CloakRoot", table.unpack(s.sim.BONES) } do
				local bone = worn:FindFirstChild(name, true)
				assert(bone and bone:IsA("Bone"), "bone " .. name)
			end
			assert(worn:FindFirstChildWhichIsA("Weld").Part0 == model:FindFirstChild("UpperTorso"), "host")
			s.figures.wear.release(model)

			local shown = library.previewModel("Human", manChoice(s))
			assert(shown:FindFirstChild("Skin_Cloak") == nil, "the preview keeps the rigid cape")
			for _, key in RIGID_CAPE do
				assert(shown:FindFirstChild("Skin_" .. key), "preview: " .. key)
			end
		end,
	},
	{
		name = "knight cape: loaded, a bandit of the kit wears it too, with its bones and the outfit tint",
		run = function(s)
			local size = capeEntry(s).size
			local library = startKnight(s, CAPE_ASSET, function()
				return fakeCloak(s, nil, size)
			end)
			for _ = 1, 2 do -- the second one shows that the library keeps its mesh
				local model = bandit(library)
				local cape = model:FindFirstChild("Skin_Cloak")
				assert(cape and cape:HasTag("EldoriaCloth") and boneCount(cape) == 10, "tag and bones")
				assert(near(cape.Size.X, size[1], 1e-4) and near(cape.Size.Y, size[2], 1e-4), "size")
				local tint = library.ENEMY_KITS.Bandit.outfitTint
				assert(cape.Color == s.roblox.Color3.fromRGB(tint[1], tint[2], tint[3]), "tint")
				local weld, torso = cape:FindFirstChild("SkinWeld"), model:FindFirstChild("UpperTorso")
				assert(weld.Part0 == torso and weld.Part1 == cape, "weld")
				assert(weld.C0.LookVector.Z < -0.99, "not turned")
				for _, key in RIGID_CAPE do
					assert(model:FindFirstChild("Skin_" .. key) == nil, key .. " is replaced")
				end
				model:Destroy()
			end
		end,
	},
	{
		name = "knight cape: not uploaded (id 0) is silent, a failed or unusable one warns once; the kit keeps the rigid pair",
		run = function(s)
			for _, mode in { "not uploaded", "failed", "none", "unnamed", "boneless", "metres" } do
				local id = if mode == "not uploaded" then 0 else CAPE_ASSET
				local library, warnings, asked = startKnight(s, id, function(): any
					if mode == "failed" then
						error("moderated")
					end
					return if mode == "none" then nil else fakeCloak(s, mode, capeEntry(s).size)
				end)
				assert(asked[0] == nil, mode .. ": id 0 is not loaded")
				assert(
					#warnings == (if id == 0 then 0 else 1),
					`{mode}: {#warnings} warnings {table.concat(warnings, "\n")}`
				)
				assert(library.kitId("Human", "m") == "Human_m_robelior", mode .. ": the kit is built")
				assert(library.settled("Bandit"), mode .. ": settled")
				local layers = layersByKey(library.kitPlan("Human", manChoice(s)))
				local model = bandit(library)
				assert(
					layers.Skin_Cloak == nil and not model:FindFirstChild("Skin_Cloak"),
					mode .. ": no cloth"
				)
				for _, key in RIGID_CAPE do
					assert(layers[key] and model:FindFirstChild("Skin_" .. key), `{mode}: {key}`)
				end
			end
		end,
	},
	{
		name = "knight cape: one that never loads is given up; a kit that fails leaves no cape behind",
		run = function(s)
			local library, warnings = startKnight(s, CAPE_ASSET, function(): any
				return coroutine.yield()
			end)
			assert(
				library.kitId("Human", "m") == "Human_m_robelior" and #warnings == 1,
				"built after the timeout"
			)
			assert(layersByKey(library.kitPlan("Human", manChoice(s)))[RIGID_CAPE[1]], "rigid")
			local cape = fakeCloak(s, nil, capeEntry(s).size)
			library = startKnight(s, CAPE_ASSET, function()
				return cape
			end, true)
			assert(library.kitId("Human", "m") == "Human_m" and library.settled("Bandit"), "no kit")
			assert(not pcall(cape.GetDescendants, cape), "the cape is destroyed")
		end,
	},
	{
		name = "leather armour: the cape entry is one mesh with the box of its two rigid pieces and lies further back than the knight's",
		run = function(s)
			local base, leather = s.figures.robeliorBase, s.figures.robeliorLeather
			local cloth = leatherCloth(s)
			assert(
				cloth.kind == "cloak" and cloth.part == "UpperTorso" and cloth.mesh == "flex_cloak",
				"entry"
			)
			assert(
				type(cloth.assetId) == "number" and cloth.assetId >= 0 and cloth.assetId % 1 == 0,
				"0 or an id"
			)
			assert(cloth.assetId == 0 or cloth.assetId ~= capeEntry(s).assetId, "not the asset of the knight")
			local up = base.body.UpperTorso.attachments.WaistRigAttachment
			local down = base.body.LowerTorso.attachments.WaistRigAttachment
			for axis = 1, 3 do
				local low, high = math.huge, -math.huge
				for _, key in RIGID_LEATHER_CAPE do
					local mesh = leather.meshes[key]
					local centre = mesh.offset[axis]
						+ (if mesh.part == "LowerTorso" then up[axis] - down[axis] else 0)
					low = math.min(low, centre - mesh.size[axis] / 2)
					high = math.max(high, centre + mesh.size[axis] / 2)
				end
				assert(near(cloth.size[axis], high - low, 1e-3), `size {axis}: {high - low}`)
				assert(near(cloth.offset[axis], (high + low) / 2, 1e-3), `offset {axis}: {(high + low) / 2}`)
			end
			assert(cloth.offset[3] > capeEntry(s).offset[3] + 0.05, "clear of the leather back")
		end,
	},
	{
		name = "leather armour: merged onto the knight kit it is one more outfit, and both capes have their own key",
		run = function(s)
			local base, knight, leather =
				s.figures.robeliorBase, s.figures.robeliorKnight, s.figures.robeliorLeather
			local library = s.figures.load()
			local kit = library.mergeRobelior(base, knight)
			local merged = library.mergeRobelior(kit, leather)
			assert(#s.figures.kitRules.problems(merged) == 0, "a usable manifest")
			assert(merged.slots.outfit.default == kit.slots.outfit.default, "same default")
			assert(kit.slots.outfit.options.leather == nil, "the first merge is not changed")
			local options = merged.slots.outfit.options
			assert(options.knight_lion == kit.slots.outfit.options.knight_lion, "the knight is not changed")
			assert(options.knight_lion.cloth.key == "Skin_Cloak", "key of the knight")
			assert(options.leather.cloth.key == "Skin_Cloak_leather", "key of the leather armour")
			local listed = 0
			for key in leather.meshes do
				assert(table.find(options.leather.meshes, key), key .. " is not worn")
				listed += 1
			end
			assert(#options.leather.meshes == listed, "nothing else is worn")
			assert(not pcall(library.mergeRobelior, merged, leather), "not twice")
		end,
	},
	{
		name = "leather armour: loaded with both capes, only who asks for it wears it, each outfit with its own cape",
		run = function(s)
			local library, warnings, asked = startMan(s, {
				[CAPE_ASSET] = function()
					return fakeCloak(s, nil, capeEntry(s).size)
				end,
				[LEATHER_ASSET] = function()
					return fakeKit(s, s.figures.robeliorLeather)
				end,
				[LEATHER_CAPE_ASSET] = function()
					return fakeCloak(s, nil, leatherCloth(s).size)
				end,
			})
			assert(#warnings == 0, table.concat(warnings, "\n"))
			assert(asked[LEATHER_ASSET] == 1 and asked[LEATHER_CAPE_ASSET] == 1, "each loaded once")

			local plan, source = library.kitPlan("Human", leatherChoice(s))
			local layers = layersByKey(plan)
			local cape = layers.Skin_Cloak_leather
			assert(cape and cape.part == "UpperTorso" and layers.Skin_Cloak == nil, "the brown cape only")
			assert(near(cape.frame.Position.Z, leatherCloth(s).offset[3], 1e-4), "its own offset")
			assert(cape.frame.LookVector.Z < -0.99, "not turned")
			for key in s.figures.robeliorLeather.meshes do
				assert((layers[key] == nil) == (table.find(RIGID_LEATHER_CAPE, key) ~= nil), key)
			end
			for key in s.figures.robeliorKnight.meshes do
				assert(layers[key] == nil, key .. ": the knight is not under it")
			end
			assert(
				layers.outfit__leather__UpperTorso__fixed.frame.LookVector.Z > 0.99,
				"the pieces are turned"
			)
			local model = wearOn(s, library, plan, source)
			local worn = model:FindFirstChild("CharacterKitLayers"):FindFirstChild("Skin_Cloak_leather")
			assert(worn:HasTag("EldoriaCloth") and boneCount(worn) == 10, "tag and bones")
			assert(near(worn.Size.Z, leatherCloth(s).size[3], 1e-4), "never resized")
			s.figures.wear.release(model)

			-- Everybody else, the bandits and the preview: the knight as before.
			for _, outfit in { false, "none", "knight_lion", "nonsense" } :: { any } do
				local choice = table.clone(manChoice(s))
				choice.outfit = outfit or choice.outfit
				layers = layersByKey(library.kitPlan("Human", choice))
				assert(layers.Skin_Cloak and layers.outfit__knight_lion__UpperTorso__fixed, "the knight")
				assert(layers.Skin_Cloak_leather == nil, "no brown cape")
			end
			local enemy = bandit(library)
			assert(enemy:FindFirstChild("Skin_Cloak"):HasTag("EldoriaCloth"), "bandit: his cape")
			assert(enemy:FindFirstChild("Skin_Cloak_leather") == nil, "bandit: not the brown one")
			local shown = library.previewModel("Human", leatherChoice(s))
			for _, key in RIGID_LEATHER_CAPE do
				assert(shown:FindFirstChild("Skin_" .. key), "preview: " .. key)
			end
			shown = library.previewModel("Human", manChoice(s))
			assert(shown:FindFirstChild("Skin_" .. RIGID_CAPE[1]), "default preview")
		end,
	},
	{
		name = "leather armour: either cape can fail alone, then only that outfit wears its rigid pair",
		run = function(s)
			for _, mode in { "knight fails", "leather fails", "leather not uploaded" } do
				local more: { [number]: () -> any } = {
					[LEATHER_ASSET] = function()
						return fakeKit(s, s.figures.robeliorLeather)
					end,
					[CAPE_ASSET] = function(): any
						return fakeCloak(
							s,
							if mode == "knight fails" then "boneless" else nil,
							capeEntry(s).size
						)
					end,
				}
				if mode ~= "leather not uploaded" then
					more[LEATHER_CAPE_ASSET] = function(): any
						if mode == "leather fails" then
							error("moderated")
						end
						return fakeCloak(s, nil, leatherCloth(s).size)
					end
				end
				local library, warnings, asked = startMan(s, more)
				assert(
					#warnings == (if mode == "leather not uploaded" then 0 else 1),
					`{mode}: {#warnings} warnings`
				)
				assert(asked[0] == nil, mode .. ": id 0 is not loaded")
				local knight = layersByKey(library.kitPlan("Human", manChoice(s)))
				local leather = layersByKey(library.kitPlan("Human", leatherChoice(s)))
				local knightRigid, leatherRigid = mode == "knight fails", mode ~= "knight fails"
				assert((knight.Skin_Cloak == nil) == knightRigid, mode .. ": blue cape")
				assert((leather.Skin_Cloak_leather == nil) == leatherRigid, mode .. ": brown cape")
				assert(
					leather.Skin_Cloak == nil and knight.Skin_Cloak_leather == nil,
					mode .. ": not mixed up"
				)
				for index = 1, 2 do
					assert((knight[RIGID_CAPE[index]] ~= nil) == knightRigid, mode .. ": blue pair")
					assert(
						(leather[RIGID_LEATHER_CAPE[index]] ~= nil) == leatherRigid,
						mode .. ": brown pair"
					)
				end
			end
		end,
	},
	{
		name = "leather armour: not uploaded, failed, hanging or unusable, the kit is exactly the knight kit",
		run = function(s)
			for _, mode in { "not uploaded", "failed", "none", "hanging", "a mesh is missing" } do
				local cape = fakeCloak(s, nil, leatherCloth(s).size)
				local more: { [number]: () -> any } = {
					[CAPE_ASSET] = function()
						return fakeCloak(s, nil, capeEntry(s).size)
					end,
					[LEATHER_CAPE_ASSET] = function()
						return cape
					end,
				}
				if mode ~= "not uploaded" then
					more[LEATHER_ASSET] = function(): any
						if mode == "failed" then
							error("moderated")
						elseif mode == "none" then
							return nil
						elseif mode == "hanging" then
							return coroutine.yield()
						end
						local asset = fakeKit(s, s.figures.robeliorLeather)
						asset:FindFirstChild("belt__leather_belt__LowerTorso__fixed"):Destroy()
						return asset
					end
				end
				local library, warnings, asked = startMan(s, more)
				assert(
					#warnings == (if mode == "not uploaded" then 0 else 1),
					`{mode}: {#warnings} warnings {table.concat(warnings, "\n")}`
				)
				assertKnightOnly(s, library, mode)
				assert(
					layersByKey(library.kitPlan("Human", manChoice(s))).Skin_Cloak,
					mode .. ": the blue cape stays"
				)
				if mode == "not uploaded" then
					assert(asked[LEATHER_CAPE_ASSET] == nil, "its cape is not loaded without it")
				else
					assert(not pcall(cape.GetDescendants, cape), mode .. ": the brown cape is destroyed")
				end
			end
		end,
	},
	{
		name = "leather armour: a fragment that does not fit or is missing leaves the knight kit; a failed kit leaves no assets",
		run = function(s)
			for _, mode in { "missing module", "clash" } do
				local library = s.figures.load(nil, nil, 0, LEATHER_ASSET, 0)
				local entry = library.KITS.Human_m_robelior
				entry.leatherManifest = if mode == "clash"
					then "KitManifestRobeliorHumanMKnight"
					else "NoSuchModule"
				local warnings: { string } = {}
				library.start({
					assets = s.roblox.Instance.new("Folder"),
					loadAsset = function(id: number): any
						if id == library.ROBELIOR_BASE_ASSET_ID then
							return fakeKit(s, s.figures.robeliorBase)
						elseif id == library.ROBELIOR_KNIGHT_ASSET_ID or id == LEATHER_ASSET then
							return fakeKit(s, s.figures.robeliorKnight)
						end
						error("not in this test")
					end,
					spawn = function(fn: () -> ())
						assert(coroutine.resume(coroutine.create(fn)))
					end,
					wait = function() end,
					warn = function(message: string)
						if string.find(message, "has no leather armour", 1, true) then
							table.insert(warnings, message)
						end
					end,
				})
				assert(#warnings == 1, `{mode}: {#warnings} warnings`)
				assertKnightOnly(s, library, mode)
			end
			local leather, cape =
				fakeKit(s, s.figures.robeliorLeather), fakeCloak(s, nil, leatherCloth(s).size)
			local library = startMan(s, {
				[LEATHER_ASSET] = function()
					return leather
				end,
				[LEATHER_CAPE_ASSET] = function()
					return cape
				end,
			}, true)
			assert(library.kitId("Human", "m") == "Human_m" and library.settled("Bandit"), "no kit")
			assert(not pcall(leather.GetDescendants, leather), "the armour is destroyed")
			assert(not pcall(cape.GetDescendants, cape), "its cape is destroyed")
		end,
	},
}

return cases
