--!strict
--[[
	Eldoria - rules for the uploaded hideout models (pure: no Roblox Instances, no requires, no services).
	The server library (src/server/HideoutModelLibrary.luau) and the builder (src/server/HideoutBuilder.luau) call
	these; tests/shared/HideoutModelsCases.luau pins them. Data: ReplicatedStorage.Eldoria.HideoutModels.

	  HideoutModelRules.moduleName(stageData, module) -> mesh name in the loaded asset ("Hideout house | MOD chest")
	  HideoutModelRules.sizeMatches(actual, expected) -> boolean (sorted sizes, tolerant)
	  HideoutModelRules.verify(stageData, found)      -> problems; found[meshName] = { size = {x,y,z}, count = n }
	  HideoutModelRules.align(stageData, centres)     -> { yaw, offset = {x,y,z} } or nil, reason
	      centres[module] = {x,y,z} (centre of the MeshPart in the loaded model). The model is turned about Y by `yaw`
	      (the loaded model faces -Z, the contract +Z) and moved so the chest module lands on its contract place; the
	      lights (a flame, ember or lantern module) must then be near their contract points (a yaw cross-check).
	  HideoutModelRules.proxyLook(proxy)              -> { transparency, hideMesh }
	  HideoutModelRules.canSwap(ctx)                  -> ok, reason (a late prefab may replace the Parts only while the
	                                                     building it was meant for still stands)
	  HideoutModelRules.warnOnce(warn)                -> function(key, text) that warns once per key
]]

local HideoutModelRules = {}

HideoutModelRules.SIZE_RELATIVE = 0.08 -- a mesh may differ from the spec extent by this share ...
HideoutModelRules.SIZE_ABSOLUTE = 0.4 -- ... plus this many studs (bevels, rounding)
HideoutModelRules.LIGHT_TOLERANCE = 2 -- studs between a light module and its contract point after alignment
HideoutModelRules.YAWS = table.freeze({ math.pi, 0 }) -- the expected turn first

function HideoutModelRules.moduleName(stageData: any, module: string): string
	return stageData.prefix .. module
end

local function sorted(v: { number }): { number }
	local copy = { v[1], v[2], v[3] }
	table.sort(copy)
	return copy
end

function HideoutModelRules.sizeMatches(actual: { number }, expected: { number }): boolean
	if type(actual) ~= "table" or type(expected) ~= "table" then
		return false
	end
	local a, e = sorted(actual), sorted(expected)
	for i = 1, 3 do
		if a[i] ~= a[i] or a[i] <= 0 then
			return false
		end
		if
			math.abs(a[i] - e[i])
			> e[i] * HideoutModelRules.SIZE_RELATIVE + HideoutModelRules.SIZE_ABSOLUTE
		then
			return false
		end
	end
	return true
end

function HideoutModelRules.verify(stageData: any, found: { [string]: any }): { string }
	local problems: { string } = {}
	for _, module in ipairs(stageData.modules) do
		local name = HideoutModelRules.moduleName(stageData, module.name)
		local entry = found[name]
		if entry == nil then
			table.insert(problems, `module {name} is missing`)
		elseif entry.count ~= 1 then
			table.insert(problems, `module {name} appears {entry.count} times`)
		elseif not HideoutModelRules.sizeMatches(entry.size, module.extent) then
			table.insert(
				problems,
				`module {name} has size {entry.size[1]} x {entry.size[2]} x {entry.size[3]}, expected about {module.extent[1]} x {module.extent[2]} x {module.extent[3]}`
			)
		end
	end
	return problems
end

local function turn(yaw: number, p: { number }): { number }
	local c, s = math.cos(yaw), math.sin(yaw)
	return { c * p[1] + s * p[3], p[2], -s * p[1] + c * p[3] }
end

local function distance(a: { number }, b: { number }): number
	return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

function HideoutModelRules.align(stageData: any, centres: { [string]: { number } }): (any, string?)
	local chest = centres[stageData.chest.module]
	if chest == nil then
		return nil, "the chest module has no position"
	end
	local worst = math.huge
	for _, yaw in ipairs(HideoutModelRules.YAWS) do
		local turned = turn(yaw, chest)
		local want = stageData.chest.centre
		local offset = { want[1] - turned[1], want[2] - turned[2], want[3] - turned[3] }
		local far = 0
		for _, light in ipairs(stageData.lights) do
			local centre = centres[light.module]
			if centre == nil then
				return nil, `light module {light.module} has no position`
			end
			local at = turn(yaw, centre)
			far = math.max(
				far,
				distance({ at[1] + offset[1], at[2] + offset[2], at[3] + offset[3] }, light.position)
			)
		end
		if far <= HideoutModelRules.LIGHT_TOLERANCE then
			return { yaw = yaw, offset = offset }, nil
		end
		worst = math.min(worst, far)
	end
	return nil,
		`the light modules are {math.floor(worst * 10) / 10} studs from their contract points (yaw mismatch?)`
end

function HideoutModelRules.proxyLook(proxy: any): { transparency: number, hideMesh: boolean }
	-- Walls, roofs, gables and the tent canvas stay "visible" to the camera (it collides with a visible part) but draw
	-- nothing through a zero-scale BlockMesh; every other proxy is simply invisible.
	if proxy.camera then
		return { transparency = 0, hideMesh = true }
	end
	return { transparency = 1, hideMesh = false }
end

function HideoutModelRules.canSwap(ctx: any): (boolean, string?)
	if ctx.alreadyApplied then
		return false, "the models are already in place"
	elseif not ctx.standing then
		return false, "the building was replaced or removed"
	elseif not ctx.parented then
		return false, "the building model is gone"
	elseif not ctx.ownerPresent then
		return false, "the owner left"
	elseif not ctx.stageMatches then
		return false, "the stage changed"
	end
	return true, nil
end

function HideoutModelRules.warnOnce(warn: (string) -> ()): (string, string) -> ()
	local seen: { [string]: boolean } = {}
	return function(key: string, text: string)
		if not seen[key] then
			seen[key] = true
			warn(text)
		end
	end
end

return HideoutModelRules
