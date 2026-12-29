--!strict
-- Tests for the swinging elf cloak: ClothSim (pure), the cloth entry of the figure manifest, FigureLibrary and
-- CharacterKitWear with it on Lune's Roblox Instances with fake assets, and the client script over a fake CollectionService.
-- No Studio run: the import of a skinned mesh, its deformation and the look are NOT covered.
-- Subject: { sim, figures = subject of FigureLibraryCases, roblox, runClient(environment) }.
type Case = { name: string, run: (any) -> () }

local FRAME = 1 / 60
local ELF = "robelior_elf_m"
local PRESET = "robelior_elf_m_v1"
local CLOAK_ASSET = 4242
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

-- mode: nil a good one, "unnamed", "boneless", "metres".
local function fakeCloak(s: any, mode: string?): any
	local Instance, Vector3 = s.roblox.Instance, s.roblox.Vector3
	local asset = Instance.new("Model")
	local mesh = Instance.new("MeshPart")
	mesh.Name = if mode == "unnamed" then "something" else CLOTH.mesh
	mesh.Size = Vector3.new(3.5713, 3.7966, 0.8706) * (if mode == "metres" then 0.28 else 1)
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
			local Instance = s.roblox.Instance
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
			local ok, reason = s.figures.wear.wear(model, plan, template, {
				onDestroying = function(): any
					return { Disconnect = function() end }
				end,
			})
			assert(ok, reason)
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
}

return cases
