--!strict
-- Fake client world that runs the REAL src/client/SpellFxCore.luau, SpellFx.luau, SpellFxStaff.luau and SpellFxSpells.luau (and the real
-- shared spell modules and FxCommon) in Lune: fake Instances with parents, descendants, Destroy and write-after-destroy
-- counting, a fake Heartbeat signal, a fake clock (os.clock), fake services and Lune's Roblox datatypes.
-- Not engine semantics: no rendering, no particles, no physics; it proves that the code runs through every phase,
-- creates only what it destroys, writes nothing to destroyed parts and keeps one connection while active.
-- new(s) with s = { roblox, fakes = RobloxFakes, load(path, environment) -> module } returns the world table.
-- Also runs the real ScreenFx (render step, shake, colour pulse), SpellFxEmber, UnderwaterState and the pure ScreenFxLogic and SpellEmberDefs.
local SpellFxWorld = {}

local function newToken(key: string, modules: { [string]: any }): any
	local token: any = { _key = key }
	token.WaitForChild = function(_self: any, name: string): any
		return newToken(if key == "" then name else key .. "/" .. name, modules)
	end
	return token
end

function SpellFxWorld.new(s: any): any
	local roblox = s.roblox
	local fakes = s.fakes
	local clock = fakes.newClock(1000)
	local heartbeat = fakes.newSignal()
	local world: any = {
		clock = clock,
		heartbeat = heartbeat,
		warnings = {} :: { string },
		destroyedWrites = 0,
		created = {} :: { [string]: number }, -- instances created per Name (also destroyed ones)
		emitted = 0,
		bursts = {} :: { { at: number, count: number, life: number, emitter: any } }, -- every Emit call
		modules = {} :: { [string]: any },
	}
	local data: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
	local live: { [any]: boolean } = {}

	local function isInstance(value: any): boolean
		return type(value) == "table" and data[value] ~= nil
	end

	local function setParent(inst: any, newParent: any)
		local d = data[inst]
		local old = d.props.Parent
		if old ~= nil and data[old] ~= nil then
			local index = table.find(data[old].children, inst)
			if index then
				table.remove(data[old].children, index)
			end
		end
		d.props.Parent = newParent
		if newParent ~= nil and data[newParent] ~= nil then
			table.insert(data[newParent].children, inst)
		end
	end

	local methods: any = {}
	function methods.Destroy(self: any)
		local d = data[self]
		if d.destroyed then
			return
		end
		d.destroyed = true
		for _, child in ipairs(table.clone(d.children)) do
			child:Destroy()
		end
		setParent(self, nil)
		live[self] = nil
	end
	function methods.IsA(self: any, class: string): boolean
		local own = data[self].props.ClassName
		-- Like Roblox: Tool and Workspace inherit from Model.
		return class == own
			or class == "Instance"
			or (class == "Model" and (own == "Tool" or own == "Workspace"))
			or (class == "BasePart" and (own == "Part" or own == "MeshPart"))
			or (class == "PVInstance" and (own == "Model" or own == "Part"))
	end
	function methods.FindFirstChild(self: any, name: string, recursive: boolean?): any
		for _, child in ipairs(data[self].children) do
			if data[child].props.Name == name then
				return child
			end
			if recursive == true then
				local found = child:FindFirstChild(name, true)
				if found ~= nil then
					return found
				end
			end
		end
		return nil
	end
	function methods.GetChildren(self: any): { any }
		return table.clone(data[self].children)
	end
	function methods.GetDescendants(self: any): { any }
		local out: { any } = {}
		for _, child in ipairs(data[self].children) do
			table.insert(out, child)
			for _, deeper in ipairs(child:GetDescendants()) do
				table.insert(out, deeper)
			end
		end
		return out
	end
	function methods.IsDescendantOf(self: any, ancestor: any): boolean
		local at = data[self].props.Parent
		while at ~= nil do
			if at == ancestor then
				return true
			end
			at = data[at].props.Parent
		end
		return false
	end
	function methods.FindFirstAncestorWhichIsA(self: any, class: string): any
		local at = data[self].props.Parent
		while at ~= nil do
			if at:IsA(class) then
				return at
			end
			at = data[at].props.Parent
		end
		return nil
	end
	function methods.Emit(self: any, count: number)
		world.emitted += count
		local life = if self.Lifetime ~= nil then self.Lifetime.Max else 0
		table.insert(world.bursts, { at = clock.read(), count = count, life = life, emitter = self })
	end

	local function newInstance(class: string, fixture: boolean?): any
		local d: any = {
			props = { ClassName = class, Name = class },
			children = {},
			destroyed = false,
			fixture = fixture == true,
		}
		local inst: any = {}
		data[inst] = d
		setmetatable(inst, {
			__index = function(_, key: string): any
				local value = d.props[key]
				if value ~= nil then
					return value
				end
				return methods[key]
			end,
			__newindex = function(_, key: string, value: any)
				if d.destroyed then
					world.destroyedWrites += 1
				end
				if key == "Parent" then
					setParent(inst, value)
				else
					d.props[key] = value
				end
			end,
		})
		live[inst] = true
		return inst
	end

	local instanceApi: any = {
		new = function(class: string): any
			local inst = newInstance(class)
			-- Counted by the class name until the code names it (the first write of Name is counted below).
			world.created[class] = (world.created[class] or 0) + 1
			local d = data[inst]
			local base = getmetatable(inst)
			local oldNewIndex = base.__newindex
			base.__newindex = function(t: any, key: string, value: any)
				if key == "Name" and d.props.Name == class and not d.named then
					d.named = true
					world.created[value] = (world.created[value] or 0) + 1
				end
				oldNewIndex(t, key, value)
			end
			return inst
		end,
	}
	world.newInstance = instanceApi.new

	local workspace = newInstance("Workspace", true)
	workspace.Name = "Workspace"
	local camera = newInstance("Camera", true)
	camera.CFrame = roblox.CFrame.new(roblox.Vector3.new(0, 10, 0))
	workspace.CurrentCamera = camera
	world.workspace = workspace
	world.camera = camera

	local guiService: any = { ReducedMotionEnabled = false }
	local players: any = { LocalPlayer = { UserId = 1 } }
	local lighting = newInstance("Lighting", true)
	local binds: { [string]: any } = {}
	world.binds = binds
	local runService: any = {
		Heartbeat = heartbeat,
		BindToRenderStep = function(_self: any, name: string, priority: number, fn: () -> ())
			assert(binds[name] == nil, "render step bound twice: " .. name)
			binds[name] = { priority = priority, fn = fn }
		end,
		UnbindFromRenderStep = function(_self: any, name: string)
			binds[name] = nil
		end,
	}
	local replicated: any = newToken("", world.modules)
	-- Fake ContentProvider: world.contentMode "Success" (default) / "Failure" report at once; "Pending" keeps the callbacks
	-- in world.pendingLoads until world.finishLoads(statusName).
	world.contentMode = "Success"
	world.pendingLoads = {} :: { { id: string, cb: (string, any) -> () } }
	local contentProvider: any = {
		PreloadAsync = function(_self: any, list: { any }, cb: ((string, any) -> ())?)
			for _, inst in ipairs(list) do
				if cb ~= nil then
					if world.contentMode == "Pending" then
						table.insert(world.pendingLoads, { id = inst.Texture, cb = cb })
					else
						cb(inst.Texture, { Name = world.contentMode })
					end
				end
			end
		end,
	}
	function world.finishLoads(status: string)
		local list = world.pendingLoads
		world.pendingLoads = {}
		for _, load in ipairs(list) do
			load.cb(load.id, { Name = status })
		end
	end
	local services: any = {
		ContentProvider = contentProvider,
		GuiService = guiService,
		Lighting = lighting,
		Players = players,
		ReplicatedStorage = replicated,
		RunService = runService,
		Workspace = workspace,
	}
	world.gui = guiService
	local fakeGame: any = {
		GetService = function(_self: any, name: string): any
			return services[name]
		end,
	}
	-- Spec's `Random`: a small deterministic generator with NextNumber.
	local random: any = {
		new = function(seed: number): any
			local state = (seed % 2147483646) + 1
			return {
				NextNumber = function(_self: any): number
					state = (state * 48271) % 2147483647
					return state / 2147483647
				end,
			}
		end,
	}
	local enum: any = roblox.Enum
	local environment: any = {
		game = fakeGame,
		Instance = instanceApi,
		Random = random,
		Enum = enum,
		Vector3 = roblox.Vector3,
		Vector2 = roblox.Vector2,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		ColorSequence = roblox.ColorSequence,
		ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		NumberRange = roblox.NumberRange,
		os = { clock = clock.read, time = os.time },
		task = {
			spawn = function(fn: any, ...: any)
				fn(...)
			end,
		},
		typeof = function(value: any): string
			if isInstance(value) then
				return "Instance"
			end
			return typeof(value)
		end,
		warn = function(message: string)
			table.insert(world.warnings, message)
		end,
		require = function(token: any): any
			local module = world.modules[token._key]
			assert(module ~= nil, "unknown module: " .. tostring(token._key))
			return module
		end,
	}

	local function load(path: string, key: string, scriptKey: string?)
		local env = table.clone(environment)
		env.script = { Parent = newToken(scriptKey or "", world.modules) }
		world.modules[key] = s.load(path, env)
	end
	for _, name in ipairs({
		"SpellFxDefs",
		"SpellFxLogic",
		"FxLogic",
		"SpellCatalog",
		"SpellLayout",
		"SpellBudget",
		"SpellEmberDefs",
		"SpellTextureDefs",
		"SpellBoltDefs",
		"SpellGroundDefs",
		"SpellWardDefs",
		"SpellHealDefs",
		"SpellStaffDefs",
		"ScreenFxLogic",
	}) do
		load("src/shared/Eldoria/" .. name .. ".luau", "Eldoria/" .. name)
	end
	load("src/client/Fx/FxCommon.luau", "Fx/FxCommon")
	load("src/client/SpellFxCore.luau", "SpellFxCore")
	load("src/client/UnderwaterState.luau", "UnderwaterState")
	load("src/client/ScreenFx.luau", "ScreenFx")
	load("src/client/SpellFxTextures.luau", "SpellFxTextures") -- before the Kit: it requires the textures module
	load("src/client/SpellFxKit.luau", "SpellFxKit")
	load("src/client/SpellFxStaff.luau", "SpellFxStaff")
	load("src/client/SpellFx.luau", "SpellFx")
	load("src/client/SpellFxEmber.luau", "SpellFxEmber")
	load("src/client/SpellFxBolts.luau", "SpellFxBolts")
	load("src/client/SpellFxGround.luau", "SpellFxGround")
	load("src/client/SpellFxWards.luau", "SpellFxWards")
	load("src/client/SpellFxHeals.luau", "SpellFxHeals")
	load("src/client/SpellFxSpells.luau", "SpellFxSpells")
	world.Core = world.modules.SpellFxCore
	world.SpellFx = world.modules.SpellFx
	world.Spells = world.modules.SpellFxSpells
	world.Catalog = world.modules["Eldoria/SpellCatalog"]
	world.Defs = world.modules["Eldoria/SpellFxDefs"]
	world.Enum = enum
	world.ScreenFx = world.modules.ScreenFx
	world.Textures = world.modules.SpellFxTextures
	world.Ember = world.modules["Eldoria/SpellEmberDefs"]
	world.TextureDefs = world.modules["Eldoria/SpellTextureDefs"]
	world.Kit = world.modules.SpellFxKit
	world.Bolts = world.modules["Eldoria/SpellBoltDefs"]
	world.Ground = world.modules["Eldoria/SpellGroundDefs"]
	world.Wards = world.modules["Eldoria/SpellWardDefs"]
	world.Heals = world.modules["Eldoria/SpellHealDefs"]
	world.Staff = world.modules["Eldoria/SpellStaffDefs"]
	world.StaffRig = world.modules.SpellFxStaff
	world.ScreenLogic = world.modules["Eldoria/ScreenFxLogic"]
	world.Underwater = world.modules.UnderwaterState
	world.lighting = lighting
	world.Vector3 = roblox.Vector3
	world.CFrame = roblox.CFrame
	world.Color3 = roblox.Color3

	-- Test helpers ---------------------------------------------------------------------------------------------------

	-- The bound render steps in priority order (the engine runs them after Heartbeat input and camera; fake order only).
	function world.render()
		local list: { any } = {}
		for _, bind in pairs(binds) do
			table.insert(list, bind)
		end
		table.sort(list, function(a: any, b: any): boolean
			return a.priority < b.priority
		end)
		for _, bind in ipairs(list) do
			bind.fn()
		end
	end

	-- One frame: the clock moves on, the fake Heartbeat fires, then the render steps run.
	function world.step(dt: number)
		clock:advance(dt)
		heartbeat:Fire(dt)
		world.render()
	end

	-- Runs frames of `dt` seconds until `seconds` have passed.
	function world.run(seconds: number, dt: number?)
		local step = dt or (1 / 30)
		local passed = 0
		while passed < seconds do
			world.step(step)
			passed += step
		end
	end

	-- Live (not destroyed) instances the code under test created (test fixtures are not counted), parented or not.
	function world.effectInstances(): number
		local n = 0
		for inst in pairs(live) do
			if not data[inst].fixture then
				n += 1
			end
		end
		return n
	end

	-- Upper bound of the particles alive now: every live emitter's Rate * longest life plus the bursts still within their
	-- life (a model of the engine, not a measurement: nothing is rendered here).
	function world.particleBound(): number
		local sum = 0
		local folder = world.folder()
		if folder ~= nil then
			for _, inst in ipairs(folder:GetDescendants()) do
				if inst.ClassName == "ParticleEmitter" then
					sum += inst.Rate * inst.Lifetime.Max
				end
			end
		end
		local now = clock.read()
		for _, burst in ipairs(world.bursts) do
			if burst.at + burst.life > now and burst.emitter.Parent ~= nil then
				sum += burst.count
			end
		end
		return sum
	end

	function world.folder(): any
		return workspace:FindFirstChild(world.Defs.FOLDER_NAME)
	end

	function world.folderCount(): number
		local n = 0
		for _, child in ipairs(workspace:GetChildren()) do
			if child.Name == world.Defs.FOLDER_NAME then
				n += 1
			end
		end
		return n
	end

	function world.connections(): number
		return heartbeat:connectionCount()
	end

	-- A part in the world (followed anchors): Position and Size are plain fields.
	function world.newPart(position: any, size: any?): any
		local part = newInstance("Part", true)
		part.Name = "TestPart"
		part.Position = position
		part.Size = size or roblox.Vector3.new(2, 2, 1)
		part.Parent = workspace
		return part
	end

	-- A Model with a PrimaryPart (a character stand-in).
	-- `feet` (optional): { { name = "LeftFoot", dy = -2.5, height = 1 }, ... } foot parts, dy = centre relative to the root.
	function world.newModel(position: any, feet: { any }?): any
		local model = newInstance("Model", true)
		model.Name = "TestModel"
		model.Parent = workspace
		local root = newInstance("Part", true)
		root.Name = "Root"
		root.Position = position
		root.Size = roblox.Vector3.new(2, 2, 1)
		root.Parent = model
		model.PrimaryPart = root
		for _, spec in ipairs(feet or {}) do
			local foot = newInstance("Part", true)
			foot.Name = spec.name
			foot.Position = roblox.Vector3.new(position.X, position.Y + spec.dy, position.Z)
			foot.Size = roblox.Vector3.new(1, spec.height, 1)
			foot.Parent = model
		end
		return model
	end

	-- A Tool in a Model in the workspace whose Handle (1x1x4, at `position`) gives the tip.
	function world.newTool(position: any): any
		local model = newInstance("Model", true)
		model.Name = "ToolHolder"
		model.Parent = workspace
		local tool = newInstance("Tool", true)
		tool.Name = "TestTool"
		tool.Parent = model
		local handle = newInstance("Part", true)
		handle.Name = "Handle"
		handle.CFrame = roblox.CFrame.new(position)
		handle.Size = roblox.Vector3.new(1, 1, 4)
		handle.Parent = tool
		return tool
	end

	-- A Tool lying directly in the workspace (dropped, not held by any character).
	function world.newDroppedTool(position: any): any
		local tool = world.newTool(position)
		local holder = tool.Parent
		tool.Parent = workspace
		holder:Destroy()
		return tool
	end

	return world
end

return SpellFxWorld
