--!strict
-- Pure mood composition (BB-017 target slice, FR-002, QR-006). No requires, no Instances, no clocks: definitions
-- and the current time are passed in. The client applier uses it; the server never writes these properties.
--
--   normalize(weights)                       weights -> weights that sum to 1 ({} when nothing positive)
--   blendOffsets(moodsById, weights, neutral)-> Offsets (weighted zone offsets; neutral mood when no weights)
--   blendGrade(moodsById, weights, neutralId, gradeOf) -> Grade (weighted colour grade; gradeOf = ZoneMoodDefs.gradeOf)
--   compose(weather, offsets)                -> Target (weather x zone, clamped to engine ranges)
--   ease(kind, t) / progress(start, now, dur)-> eased 0..1 alpha ("quadOut" = TweenInfo default)
--   transition(from, to, alpha)              -> Target (Atmosphere/Clouds lerp; brightness base steps instantly)
--   desired(target, clockTime)               -> Desired { Atmosphere, Clouds, Lighting }
--   plan(current, desired, epsilon)          -> writes (only properties whose value changed)
--   resolveState(raw, byId, defaultId, dur, now) -> reconstructed replicated state (late joiner)
export type Offsets = {
	density: number,
	haze: number,
	glare: number,
	cover: number,
	cloudDensity: number,
	brightnessMult: number,
}

export type Grade = { tintR: number, tintG: number, tintB: number, saturation: number, contrast: number }

export type Target = {
	density: number,
	haze: number,
	glare: number,
	cover: number,
	cloudDensity: number,
	brightnessBase: number,
}

export type Desired = {
	Atmosphere: { Density: number, Haze: number, Glare: number },
	Clouds: { Cover: number, Density: number },
	Lighting: { Brightness: number },
}

export type Write = { class: string, property: string, value: number }

local MoodBlend = {}

MoodBlend.EPSILON = 1e-4

-- Fixed write order and the property set; one entry = one owned property (single writer: the client applier).
MoodBlend.PROPERTIES = table.freeze({
	{ class = "Atmosphere", property = "Density" },
	{ class = "Atmosphere", property = "Haze" },
	{ class = "Atmosphere", property = "Glare" },
	{ class = "Clouds", property = "Cover" },
	{ class = "Clouds", property = "Density" },
	{ class = "Lighting", property = "Brightness" },
})

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function sortedIds(map: { [string]: any }): { string }
	local ids = {}
	for id in pairs(map) do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

function MoodBlend.normalize(weights: { [string]: number }): { [string]: number }
	local total = 0
	local clean: { [string]: number } = {}
	for _, id in ipairs(sortedIds(weights)) do
		local weight = weights[id]
		if isFinite(weight) and weight > 0 then
			clean[id] = weight
			total += weight
		end
	end
	if total <= 0 then
		return {}
	end
	local result: { [string]: number } = {}
	for id, weight in pairs(clean) do
		result[id] = weight / total
	end
	return result
end

function MoodBlend.blendOffsets(
	moods: { [string]: any },
	weights: { [string]: number },
	neutralId: string
): Offsets
	local normalized = MoodBlend.normalize(weights)
	local known: { [string]: number } = {}
	for id, weight in pairs(normalized) do
		if moods[id] ~= nil then
			known[id] = weight
		end
	end
	-- Unknown ids are dropped and the rest renormalised; with nothing left the neutral mood applies.
	known = MoodBlend.normalize(known)
	if next(known) == nil then
		known = { [neutralId] = 1 }
	end
	local out: Offsets = { density = 0, haze = 0, glare = 0, cover = 0, cloudDensity = 0, brightnessMult = 0 }
	for _, id in ipairs(sortedIds(known)) do
		local mood = moods[id]
		local weight = known[id]
		out.density += mood.densityOffset * weight
		out.haze += mood.hazeOffset * weight
		out.glare += mood.glareOffset * weight
		out.cover += mood.coverOffset * weight
		out.cloudDensity += mood.cloudDensityOffset * weight
		out.brightnessMult += mood.brightnessMult * weight
	end
	return out
end

-- Weighted colour grade of the zone moods. Same weight handling as blendOffsets (unknown ids dropped, neutral mood
-- when nothing is left). `gradeOf(mood)` supplies the neutral defaults of rows without grade fields.
function MoodBlend.blendGrade(
	moods: { [string]: any },
	weights: { [string]: number },
	neutralId: string,
	gradeOf: (any) -> Grade
): Grade
	local known: { [string]: number } = {}
	for id, weight in pairs(MoodBlend.normalize(weights)) do
		if moods[id] ~= nil then
			known[id] = weight
		end
	end
	known = MoodBlend.normalize(known)
	if next(known) == nil then
		known = { [neutralId] = 1 }
	end
	local out: Grade = { tintR = 0, tintG = 0, tintB = 0, saturation = 0, contrast = 0 }
	for _, id in ipairs(sortedIds(known)) do
		local grade = gradeOf(moods[id])
		local weight = known[id]
		out.tintR += grade.tintR * weight
		out.tintG += grade.tintG * weight
		out.tintB += grade.tintB * weight
		out.saturation += grade.saturation * weight
		out.contrast += grade.contrast * weight
	end
	return out
end

function MoodBlend.compose(weather: any, offsets: Offsets): Target
	return {
		density = math.clamp(weather.density + offsets.density, 0, 1),
		haze = math.clamp(weather.haze + offsets.haze, 0, 10),
		glare = math.clamp(weather.glare + offsets.glare, 0, 10),
		cover = math.clamp(weather.cover + offsets.cover, 0, 1),
		cloudDensity = math.clamp(weather.cloudDensity + offsets.cloudDensity, 0, 1),
		brightnessBase = math.clamp(weather.brightness * offsets.brightnessMult, 0, 10),
	}
end

function MoodBlend.ease(kind: string, t: number): number
	local x = if isFinite(t) then math.clamp(t, 0, 1) else 1
	if kind == "quadOut" then
		return 1 - (1 - x) * (1 - x)
	elseif kind == "smoothstep" then
		return x * x * (3 - 2 * x)
	end
	return x
end

function MoodBlend.progress(startTime: number?, now: number, duration: number): number
	if startTime == nil or not isFinite(startTime) or not isFinite(now) then
		return 1
	end
	if not isFinite(duration) or duration <= 0 then
		return 1
	end
	return math.clamp((now - startTime) / duration, 0, 1)
end

local function lerp(a: number, b: number, alpha: number): number
	-- alpha 1 returns b exactly so a finished transition equals the target bit for bit.
	if alpha >= 1 then
		return b
	end
	return a + (b - a) * alpha
end

function MoodBlend.transition(from: Target, to: Target, alpha: number): Target
	return {
		density = lerp(from.density, to.density, alpha),
		haze = lerp(from.haze, to.haze, alpha),
		glare = lerp(from.glare, to.glare, alpha),
		cover = lerp(from.cover, to.cover, alpha),
		cloudDensity = lerp(from.cloudDensity, to.cloudDensity, alpha),
		-- The old script stepped Lighting.Brightness to the new weather at once (it was not tweened).
		brightnessBase = to.brightnessBase,
	}
end

-- 0 at night, 1 at noon (same curve as the former EldoriaDayNight loop).
function MoodBlend.dayFactor(clockTime: number): number
	return math.clamp(math.sin((clockTime - 6) / 12 * math.pi), 0, 1)
end

function MoodBlend.desired(target: Target, clockTime: number): Desired
	return {
		Atmosphere = { Density = target.density, Haze = target.haze, Glare = target.glare },
		Clouds = { Cover = target.cover, Density = target.cloudDensity },
		Lighting = { Brightness = target.brightnessBase * (0.35 + 0.65 * MoodBlend.dayFactor(clockTime)) },
	}
end

-- current: same shape as Desired with the values last written/read (any entry may be nil = unknown).
function MoodBlend.plan(current: any, desired: Desired, epsilon: number?): { Write }
	local eps = epsilon or MoodBlend.EPSILON
	local writes: { Write } = {}
	for _, entry in ipairs(MoodBlend.PROPERTIES) do
		local want = (desired :: any)[entry.class][entry.property]
		local classValues = if current ~= nil then current[entry.class] else nil
		local have = if classValues ~= nil then classValues[entry.property] else nil
		if type(want) == "number" and (type(have) ~= "number" or math.abs(have - want) > eps) then
			table.insert(writes, { class = entry.class, property = entry.property, value = want })
		end
	end
	return writes
end

-- Rebuilds the replicated state from raw attribute values; bad or missing data falls back safely, so a late
-- joiner (or a malformed attribute) never errors. `start` is on the server clock (GetServerTimeNow).
function MoodBlend.resolveState(
	raw: any,
	byId: { [string]: any },
	defaultId: string,
	duration: number,
	now: number
): any
	local data = if type(raw) == "table" then raw else {}
	local state = if type(data.state) == "string" and byId[data.state] ~= nil then data.state else defaultId
	local prev = if type(data.prev) == "string" and byId[data.prev] ~= nil then data.prev else state
	local seq = if isFinite(data.seq) and data.seq >= 0 then math.floor(data.seq) else 0
	local length = if isFinite(data.duration) and data.duration > 0 then data.duration else duration
	local start = if isFinite(data.start) then data.start else now - length
	return { state = state, prev = prev, seq = seq, start = start, duration = length }
end

return table.freeze(MoodBlend)
