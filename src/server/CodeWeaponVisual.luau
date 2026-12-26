--!strict
--[[
	Runtime weapon visuals from an uploaded mesh (INTERIM, see src/server_storage/EldoriaAssets/CodeWeaponMeshes).
	No import side effects, no Roblox globals at module top: everything engine-bound is injected by the
	composition root (EldoriaServer.server.luau).

	deps = {
		data = { [itemId]: Entry },                     -- CodeWeaponMeshes
		createMeshPart = (meshId: string) -> any,       -- production: AssetService:CreateMeshPartAsync(Content.fromUri(id)); may yield or error
		spawn = (fn: () -> ()) -> (),                   -- task.spawn
		delay = (seconds: number, fn: () -> ()) -> (),  -- task.delay
		timeoutSeconds = number,                        -- one bounded attempt
		warn = ((string) -> ())?,
		onReady = ((itemId: string) -> ())?,            -- after a mesh became usable (get answers from then on)
	}

	preload() returns immediately; the work runs in deps.spawn. One attempt per item. A result that arrives after the
	timeout (or after a failure) is DISCARDED: the item stays on the prototype. get(itemId) never yields and returns
	a fresh clone plus the entry, or nil.
]]

export type Entry = {
	meshId: string,
	size: { x: number, y: number, z: number },
	expectedMeshSize: { x: number, y: number, z: number },
	-- Second accepted loaded size (e.g. already in studs). All axes must match the SAME size, never a mix.
	expectedMeshSizeAlt: { x: number, y: number, z: number }?,
	ratioTolerance: number,
	gripPosY: number?, -- off-axis grip, nil = 0
	gripPosZ: number,
	weaponType: string,
	-- Bows: place of the mesh and of the string in the Handle frame (the mesh is not the Handle).
	bow: { position: { x: number, y: number, z: number }, stringZ: number, stringLength: number }?,
}

local CodeWeaponVisual = {}

local function finitePositive(n: any): boolean
	return type(n) == "number" and n == n and n > 0 and n < math.huge
end

local function finite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) < math.huge
end

local function vec3Ok(v: any): boolean
	return type(v) == "table" and finitePositive(v.x) and finitePositive(v.y) and finitePositive(v.z)
end

-- Returns nil when the entry is usable, else a reason.
function CodeWeaponVisual.validateEntry(entry: any): string?
	if type(entry) ~= "table" then
		return "entry is not a table"
	end
	if type(entry.meshId) ~= "string" or string.match(entry.meshId, "^rbxassetid://%d+$") == nil then
		return "meshId must be rbxassetid://<digits>"
	end
	if not vec3Ok(entry.size) then
		return "size must be positive finite x/y/z"
	end
	if not vec3Ok(entry.expectedMeshSize) then
		return "expectedMeshSize must be positive finite x/y/z"
	end
	if entry.expectedMeshSizeAlt ~= nil and not vec3Ok(entry.expectedMeshSizeAlt) then
		return "expectedMeshSizeAlt must be nil or positive finite x/y/z"
	end
	if not finitePositive(entry.ratioTolerance) or entry.ratioTolerance >= 1 then
		return "ratioTolerance must be in (0, 1)"
	end
	if
		type(entry.gripPosZ) ~= "number"
		or entry.gripPosZ ~= entry.gripPosZ
		or math.abs(entry.gripPosZ) == math.huge
	then
		return "gripPosZ must be a finite number"
	end
	local posY = entry.gripPosY
	if posY ~= nil and (type(posY) ~= "number" or posY ~= posY or math.abs(posY) == math.huge) then
		return "gripPosY must be nil or a finite number"
	end
	if type(entry.weaponType) ~= "string" or entry.weaponType == "" then
		return "weaponType must be a non-empty string"
	end
	local bow = entry.bow
	if bow ~= nil then
		local at = type(bow) == "table" and bow.position
		if
			type(at) ~= "table"
			or not (finite(at.x) and finite(at.y) and finite(at.z) and finite(bow.stringZ))
			or not finitePositive(bow.stringLength)
		then
			return "bow must hold a finite position and stringZ and a positive stringLength"
		end
	end
	return nil
end

local function withinAll(sx: number, sy: number, sz: number, e: any, tolerance: number): boolean
	for _, pair in ipairs({ { sx, e.x }, { sy, e.y }, { sz, e.z } }) do
		local ratio = pair[1] / pair[2]
		if ratio ~= ratio or math.abs(ratio - 1) > tolerance then
			return false
		end
	end
	return true
end

-- meshSize: anything with numeric X/Y/Z (Vector3). True when every axis is within tolerance of expectedMeshSize, or
-- every axis is within tolerance of the optional expectedMeshSizeAlt.
function CodeWeaponVisual.meshSizeMatches(meshSize: any, entry: Entry): boolean
	if meshSize == nil then
		return false
	end
	local okRead, sx, sy, sz = pcall(function()
		return meshSize.X, meshSize.Y, meshSize.Z
	end)
	if not okRead or type(sx) ~= "number" or type(sy) ~= "number" or type(sz) ~= "number" then
		return false
	end
	if withinAll(sx, sy, sz, entry.expectedMeshSize, entry.ratioTolerance) then
		return true
	end
	local alt = entry.expectedMeshSizeAlt
	return alt ~= nil and withinAll(sx, sy, sz, alt, entry.ratioTolerance)
end

function CodeWeaponVisual.new(deps: any)
	local templates: { [string]: any } = {}
	local state: { [string]: string } = {} -- pending | ready | failed
	local started = false
	local self = {}

	local function say(message: string)
		if deps.warn then
			deps.warn("[CodeWeaponVisual] " .. message)
		end
	end

	local function discard(part: any)
		if part ~= nil then
			pcall(function()
				part:Destroy()
			end)
		end
	end

	local function load(itemId: string, entry: Entry)
		local ok, result = pcall(deps.createMeshPart, entry.meshId)
		if state[itemId] ~= "pending" then
			-- Late result after the timeout: discard, the prototype stays.
			if ok then
				discard(result)
			end
			return
		end
		if not ok or result == nil then
			state[itemId] = "failed"
			say(itemId .. " mesh load failed: " .. tostring(result))
			return
		end
		local sizeOk, meshSize = pcall(function()
			return result.MeshSize
		end)
		if not sizeOk or not CodeWeaponVisual.meshSizeMatches(meshSize, entry) then
			state[itemId] = "failed"
			say(itemId .. " mesh size does not match the expected raw size; prototype stays")
			discard(result)
			return
		end
		templates[itemId] = result
		state[itemId] = "ready"
		if deps.onReady then
			local okReady, err = pcall(deps.onReady, itemId)
			if not okReady then
				say(itemId .. " ready callback failed: " .. tostring(err))
			end
		end
	end

	-- Returns immediately. Explicit call from the composition root; a second call is a no-op.
	function self.preload()
		if started then
			return
		end
		started = true
		for itemId, entry in pairs(deps.data) do
			local reason = CodeWeaponVisual.validateEntry(entry)
			if reason then
				state[itemId] = "failed"
				say(itemId .. " entry invalid: " .. reason)
			else
				state[itemId] = "pending"
				deps.spawn(function()
					load(itemId, entry)
				end)
				deps.delay(deps.timeoutSeconds, function()
					if state[itemId] == "pending" then
						state[itemId] = "failed"
						say(itemId .. " mesh load timed out; prototype stays")
					end
				end)
			end
		end
	end

	-- Non-yielding. A fresh clone and its data entry, or nil (not preloaded, pending, failed, unknown item).
	function self.get(itemId: string): (any, Entry?)
		local template = templates[itemId]
		if template == nil then
			return nil, nil
		end
		local ok, clone = pcall(function()
			return template:Clone()
		end)
		if not ok or clone == nil then
			return nil, nil
		end
		return clone, deps.data[itemId]
	end

	function self.status(itemId: string): string
		return state[itemId] or "absent"
	end

	return self
end

return CodeWeaponVisual
