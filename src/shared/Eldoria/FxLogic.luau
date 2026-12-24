--!strict
-- FX kit rules (pure, no requires, no engine globals): marker names, sizes, nearest-N selection with
-- hysteresis, flicker, underwater depth test, blend stepping and the spec-anchor conversion.
-- Positions are plain { x, y, z } tables so Lune can test everything. See docs/FX-KIT.md.

export type Vec = { x: number, y: number, z: number }
export type Candidate =
	{ key: string, category: string, x: number, y: number, z: number, maxDistance: number }
export type Budget = { maxActive: number, hysteresis: number }
export type Parsed = { category: string, size: string }

local FxLogic = {}

local PREFIXES: { { prefix: string, category: string } } = {
	{ prefix = "FireAnchor_", category = "Fire" },
	{ prefix = "SmokeAnchor_", category = "Smoke" },
	{ prefix = "WaterfallAnchor_", category = "Waterfall" },
	{ prefix = "RiverAnchor_", category = "River" },
	{ prefix = "LavaFallAnchor_", category = "LavaFall" },
	{ prefix = "LavaAnchor_", category = "LavaSurface" },
}
local SIZE_WORDS: { [string]: string } = {
	small = "Small",
	s = "Small",
	medium = "Medium",
	m = "Medium",
	large = "Large",
	l = "Large",
}
local DEFAULT_SIZE = "Medium"

-- "Small" | "S" | "medium" ... -> Small | Medium | Large, anything else nil.
function FxLogic.normalizeSize(value: any): string?
	if type(value) ~= "string" then
		return nil
	end
	return SIZE_WORDS[string.lower(value)]
end

-- Marker name (and the optional FxSize attribute value) -> { category, size }, nil for every other name.
-- Size: attribute FxSize first, else a whole name segment _S_ / _M_ / _L_ after the prefix, else Medium.
function FxLogic.parseMarker(name: any, sizeAttribute: any?): Parsed?
	if type(name) ~= "string" then
		return nil
	end
	for _, entry in ipairs(PREFIXES) do
		if string.sub(name, 1, #entry.prefix) == entry.prefix then
			local size = FxLogic.normalizeSize(sizeAttribute)
			if size == nil then
				local rest = string.sub(name, #entry.prefix + 1)
				for segment in string.gmatch(rest, "[^_]+") do
					if segment == "S" or segment == "M" or segment == "L" then
						size = SIZE_WORDS[string.lower(segment)]
						break
					end
				end
			end
			return { category = entry.category, size = size or DEFAULT_SIZE }
		end
	end
	return nil
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Deterministic nearest-N selection per category with hysteresis.
-- previous: set of keys selected last time. A new candidate enters inside its maxDistance; a selected one is
-- kept until maxDistance + hysteresis and ranks `hysteresis` studs nearer, so two effects of similar distance do
-- not swap every tick. Ties break by key. Returns (selected set, added keys, removed keys), both lists sorted.
function FxLogic.select(
	candidates: { Candidate },
	camera: Vec,
	previous: { [string]: boolean },
	budgets: { [string]: Budget }
): ({ [string]: boolean }, { string }, { string })
	local byCategory: { [string]: { { key: string, rank: number } } } = {}
	if isFinite(camera.x) and isFinite(camera.y) and isFinite(camera.z) then
		for _, candidate in ipairs(candidates) do
			local budget = budgets[candidate.category]
			if
				budget ~= nil
				and isFinite(candidate.x)
				and isFinite(candidate.y)
				and isFinite(candidate.z)
				and isFinite(candidate.maxDistance)
			then
				local dx, dy, dz = candidate.x - camera.x, candidate.y - camera.y, candidate.z - camera.z
				local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
				local held = previous[candidate.key] == true
				local limit = candidate.maxDistance + (if held then budget.hysteresis else 0)
				if distance <= limit then
					local list = byCategory[candidate.category]
					if list == nil then
						list = {}
						byCategory[candidate.category] = list
					end
					table.insert(
						list,
						{ key = candidate.key, rank = distance - (if held then budget.hysteresis else 0) }
					)
				end
			end
		end
	end
	local selected: { [string]: boolean } = {}
	for category, list in pairs(byCategory) do
		table.sort(list, function(a, b)
			if a.rank ~= b.rank then
				return a.rank < b.rank
			end
			return a.key < b.key
		end)
		local limit = math.max(0, math.floor(budgets[category].maxActive))
		for index = 1, math.min(limit, #list) do
			selected[list[index].key] = true
		end
	end
	local added: { string } = {}
	local removed: { string } = {}
	for key in pairs(selected) do
		if previous[key] ~= true then
			table.insert(added, key)
		end
	end
	for key, was in pairs(previous) do
		if was and selected[key] ~= true then
			table.insert(removed, key)
		end
	end
	table.sort(added)
	table.sort(removed)
	return selected, added, removed
end

-- Stable number in [0, 1000) from a string, used as the phase seed of a flicker.
function FxLogic.seedOf(key: string): number
	local hash = 17
	for index = 1, #key do
		hash = (hash * 31 + string.byte(key, index)) % 100003
	end
	return hash % 1000
end

-- Smooth, low-frequency, bounded flicker: a multiplier in [1 - amplitude, 1 + amplitude] (about 0.7-1.9 Hz).
function FxLogic.flicker(time: number, seed: number, amplitude: number): number
	local amp = math.clamp(amplitude, 0, 0.95)
	local a = math.sin(time * 5.1 + seed * 1.7)
	local b = math.sin(time * 11.3 + seed * 0.37)
	local value = 0.65 * a + 0.35 * b -- within [-1, 1]
	return 1 + amp * value
end

-- 1-based voxel index of a position inside a region read at `resolution`; nil when outside the region.
-- regionMin is the region's minimum corner, size the voxel counts per axis.
function FxLogic.voxelIndex(
	position: Vec,
	regionMin: Vec,
	resolution: number,
	size: Vec
): (number?, number?, number?)
	local ix = math.floor((position.x - regionMin.x) / resolution) + 1
	local iy = math.floor((position.y - regionMin.y) / resolution) + 1
	local iz = math.floor((position.z - regionMin.z) / resolution) + 1
	if ix < 1 or iy < 1 or iz < 1 or ix > size.x or iy > size.y or iz > size.z then
		return nil, nil, nil
	end
	return ix, iy, iz
end

-- Bottom Y of the voxel with 1-based index `iy`.
function FxLogic.voxelBottom(regionMinY: number, resolution: number, iy: number): number
	return regionMinY + (iy - 1) * resolution
end

-- Camera is under the liquid surface of its voxel: surface = voxel bottom + liquidOccupancy * resolution.
function FxLogic.isUnderwater(
	cameraY: number,
	voxelBottomY: number,
	liquidOccupancy: any,
	resolution: number?
): boolean
	if not isFinite(cameraY) or not isFinite(voxelBottomY) or not isFinite(liquidOccupancy) then
		return false
	end
	local occupancy = liquidOccupancy :: number
	if occupancy <= 0.001 then
		return false
	end
	return cameraY < voxelBottomY + math.min(occupancy, 1) * (resolution or 4)
end

-- Moves alpha toward target at a rate of 1 / fadeSeconds per second (fadeIn when rising, fadeOut when falling)
-- and snaps to the target when a step would overshoot or the remainder is tiny.
function FxLogic.stepAlpha(alpha: number, target: number, dt: number, fadeIn: number, fadeOut: number): number
	if alpha == target then
		return target
	end
	local fade = if target > alpha then fadeIn else fadeOut
	if fade <= 0 or dt <= 0 then
		return if fade <= 0 then target else alpha
	end
	local step = dt / fade
	local nextAlpha = if target > alpha
		then math.min(target, alpha + step)
		else math.max(target, alpha - step)
	if math.abs(nextAlpha - target) < 1e-3 then
		return target
	end
	return nextAlpha
end

-- Store fire preload: the PreloadAsync callback reports one status name per asset. "ok" only when EVERY expected
-- id reported "Success"; a pcall error, a missing callback or any other status is "failed".
-- Ids are matched by their numeric part, because the callback may report another URL form than rbxassetid://N.
function FxLogic.assetKey(id: string): string
	return string.match(id, "(%d+)%s*$") or id
end

function FxLogic.preloadResult(callOk: boolean, expected: { string }, statuses: { [string]: any }): string
	if not callOk or #expected == 0 then
		return "failed"
	end
	local byKey: { [string]: any } = {}
	for id, status in pairs(statuses) do
		byKey[FxLogic.assetKey(id)] = status
	end
	for _, id in ipairs(expected) do
		if byKey[FxLogic.assetKey(id)] ~= "Success" then
			return "failed"
		end
	end
	return "ok"
end

-- Which fire look to build: "store" only when the preload is "ok" and the attribute is not false; pending,
-- failed and an off switch use the built-in "fallback".
function FxLogic.fireLook(preload: string, attribute: any): string
	if attribute == false or preload ~= "ok" then
		return "fallback"
	end
	return "store"
end

function FxLogic.lerp(from: number, to: number, alpha: number): number
	return from + (to - from) * alpha
end

-- Asset-local Blender position (Z up, studs) -> Roblox offset from the model pivot (Y up), turned by the
-- model's import yaw in degrees (positive = counter-clockwise seen from above, like CFrame.Angles(0, yaw, 0)).
-- Blender (x, y, z) maps to Roblox (x, z, -y) before the yaw.
function FxLogic.anchorOffset(position: Vec, yawDegrees: number?): Vec
	local x, y, z = position.x, position.z, -position.y
	local yaw = math.rad(yawDegrees or 0)
	local cosine, sine = math.cos(yaw), math.sin(yaw)
	return { x = x * cosine + z * sine, y = y, z = -x * sine + z * cosine }
end

return FxLogic
