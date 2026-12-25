--!strict
--[[
	Eldoria - the uploaded hideout models (ModuleScript, server only). Loads the three Model assets of
	ReplicatedStorage.Eldoria.HideoutModels once, checks them against the data and hands out placed copies. Any problem
	(load failure, missing module, wrong size, misaligned lights) leaves the stage on the Part recipe of HideoutBuild
	and warns once. Studio behaviour (InsertService, Neon/Glass look, collisions) is UNVERIFIED.

	  HideoutModelLibrary.new(deps?) -> library      deps replaces the engine calls in tests
	  library.start()                                 once, from the composition root; returns at once
	  library.ready(stage) -> boolean                 the prefab of that stage passed every check
	  library.status(stage) -> "loading" | "ready" | "failed"
	  library.onReady(callback(stage)) -> disconnect  called after a stage became ready
	  library.instantiate(stage, origin, options?) -> { instances, solids } or nil, reason
	      origin = the plot centre on the ground; options.skipProxies[name] = true leaves a collision box out.
	      Everything is anchored; visual meshes never collide, collision boxes do; nothing is parented.
	      options.yaw (radians, default 0) turns the whole copy about the vertical axis through origin (meshes, boxes, lights).
	      options.skipModules[name] = true leaves a module's mesh and the boxes of that module out (scenery without a chest).
	  library.stop()                                  drops the prefabs and ignores late results
]]

local HideoutModelLibrary = {}

local PROXY_PREFIX = "Hideout collision "

local function defaultDeps(): any
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
	local FigureLibrary = require(script.Parent.FigureLibrary) :: any
	local loadDeps = {
		loadAsset = function(assetId: number): any
			return game:GetService("InsertService"):LoadAsset(assetId)
		end,
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
	return {
		data = require(Eldoria:WaitForChild("HideoutModels")),
		rules = require(Eldoria:WaitForChild("HideoutModelRules")),
		fetch = function(assetId: number): any
			return FigureLibrary.loadAsset(assetId, loadDeps) -- bounded wait, one retry, late results destroyed
		end,
		spawn = task.spawn,
		warn = warn,
	}
end

local function color(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

function HideoutModelLibrary.new(overrides: any?)
	local deps: any = overrides or defaultDeps()
	local data, rules = deps.data, deps.rules
	local warnOnce = rules.warnOnce(deps.warn)
	local self = {}
	local states: { [string]: any } = {} -- [stage] = { status, prefab? }
	local listeners: { [number]: (string) -> () } = {}
	local nextListener = 0
	local started, stopped = false, false

	-- Checks one loaded asset and keeps what instantiate needs. Returns the prefab or nil, problem.
	local function prepare(stageData: any, asset: any): (any, string?)
		for _, item in asset:GetDescendants() do
			if item:IsA("LuaSourceContainer") then
				item:Destroy()
			end
		end
		local found: { [string]: any } = {}
		local parts: { [string]: any } = {}
		for _, item in asset:GetDescendants() do
			if item:IsA("MeshPart") then
				local entry = found[item.Name]
				if entry then
					entry.count += 1
				else
					found[item.Name] = { size = { item.Size.X, item.Size.Y, item.Size.Z }, count = 1 }
					parts[item.Name] = item
				end
			end
		end
		local problems = rules.verify(stageData, found)
		if #problems > 0 then
			return nil, table.concat(problems, "; ", 1, math.min(#problems, 3))
		end
		local centres: { [string]: { number } } = {}
		for _, module in stageData.modules do
			local at = parts[rules.moduleName(stageData, module.name)].CFrame.Position
			centres[module.name] = { at.X, at.Y, at.Z }
		end
		local placement, reason = rules.align(stageData, centres)
		if placement == nil then
			return nil, reason
		end
		return { parts = parts, yaw = placement.yaw, offset = placement.offset }, nil
	end

	local function settle(stage: string, status: string, prefab: any?)
		states[stage] = { status = status, prefab = prefab }
		if status ~= "ready" then
			return
		end
		for _, listener in pairs(table.clone(listeners)) do
			local ok, err = pcall(listener, stage)
			if not ok then
				deps.warn("[Eldoria] hideout models: listener failed: " .. tostring(err))
			end
		end
	end

	local function load(stage: string, stageData: any)
		local ok, err = pcall(function()
			local asset = deps.fetch(stageData.assetId)
			if stopped then
				if asset then
					asset:Destroy()
				end
				return
			end
			if not asset then
				warnOnce(
					stage,
					`[Eldoria] hideout models: {stage} asset {stageData.assetId} not loaded; Parts stay`
				)
				settle(stage, "failed")
				return
			end
			local prefab, problem = prepare(stageData, asset)
			if prefab == nil then
				asset:Destroy()
				warnOnce(stage, `[Eldoria] hideout models: {stage} rejected ({problem}); Parts stay`)
				settle(stage, "failed")
				return
			end
			settle(stage, "ready", prefab)
		end)
		if not ok then
			warnOnce(stage, `[Eldoria] hideout models: {stage} failed ({err}); Parts stay`)
			settle(stage, "failed")
		end
	end

	function self.start()
		if started then
			return
		end
		started = true
		for stage in pairs(data.stages) do
			states[stage] = { status = "loading" }
		end
		for stage, stageData in pairs(data.stages) do
			deps.spawn(load, stage, stageData)
		end
	end

	function self.status(stage: string): string
		local state = states[stage]
		return if state then state.status else "failed"
	end

	function self.ready(stage: string): boolean
		return self.status(stage) == "ready"
	end

	function self.onReady(callback: (string) -> ()): () -> ()
		nextListener += 1
		local id = nextListener
		listeners[id] = callback
		return function()
			listeners[id] = nil
		end
	end

	local function invisible(part: BasePart)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
	end

	function self.instantiate(stage: string, origin: Vector3, options: any?): (any, string?)
		local state = states[stage]
		local stageData = data.stages[stage]
		if state == nil or state.status ~= "ready" or stageData == nil then
			return nil, "not ready"
		end
		local prefab = state.prefab
		local skip = if options and options.skipProxies then options.skipProxies else {}
		local skipModules = if options and options.skipModules then options.skipModules else {}
		local turn = CFrame.new(origin)
			* CFrame.Angles(0, if options and options.yaw then options.yaw else 0, 0)
		local base = turn
			* CFrame.new(prefab.offset[1], prefab.offset[2], prefab.offset[3])
			* CFrame.Angles(0, prefab.yaw, 0)
		local instances: { Instance } = {}
		local solids: { BasePart } = {}

		for _, module in stageData.modules do
			if skipModules[module.name] then
				continue
			end
			local source = prefab.parts[rules.moduleName(stageData, module.name)]
			local mesh = source:Clone() :: MeshPart
			for _, item in mesh:GetDescendants() do
				if item:IsA("LuaSourceContainer") then
					item:Destroy()
				end
			end
			mesh.CFrame = base * source.CFrame
			invisible(mesh) -- visual only: players collide with the boxes below
			mesh.CastShadow = true
			if module.flat then
				mesh.Color = color(module.flat.color)
				mesh.Material = Enum.Material[module.flat.material]
				mesh.Transparency = module.flat.transparency
				mesh.CastShadow = false
			end
			table.insert(instances, mesh)
		end

		for _, proxy in stageData.proxies do
			if skip[proxy.name] or (proxy.module ~= nil and skipModules[proxy.module]) then
				continue
			end
			local part = Instance.new("Part")
			part.Name = PROXY_PREFIX .. proxy.name
			part.Size = Vector3.new(proxy.size[1], proxy.size[2], proxy.size[3])
			part.CFrame = turn * CFrame.new(proxy.pos[1], proxy.pos[2], proxy.pos[3], table.unpack(proxy.rot))
			part.Anchored = true
			part.CanCollide = true
			part.CanTouch = false
			part.CastShadow = false
			local look = rules.proxyLook(proxy)
			part.Transparency = look.transparency
			if look.hideMesh then
				local block = Instance.new("BlockMesh")
				block.Scale = Vector3.zero
				block.Parent = part
			end
			table.insert(instances, part)
			table.insert(solids, part)
		end

		for _, light in stageData.lights do
			local host = Instance.new("Part")
			host.Name = "Light " .. light.module
			host.Size = Vector3.new(0.2, 0.2, 0.2)
			host.Transparency = 1
			invisible(host)
			host.CFrame = turn * CFrame.new(light.position[1], light.position[2], light.position[3])
			local pointLight = Instance.new("PointLight")
			pointLight.Color = color(light.color)
			pointLight.Brightness = light.brightness
			pointLight.Range = light.range
			pointLight.Shadows = false
			pointLight.Parent = host
			if light.fire then
				local fire = Instance.new("Fire")
				fire.Heat = 6
				fire.Size = 7
				fire.Parent = host
			end
			table.insert(instances, host)
		end
		return { instances = instances, solids = solids }, nil
	end

	function self.stop()
		stopped = true
		table.clear(listeners)
		for stage, state in pairs(states) do
			if state.prefab then
				for _, part in pairs(state.prefab.parts) do
					part:Destroy()
				end
			end
			states[stage] = { status = "failed" }
		end
	end

	return self
end

return HideoutModelLibrary
