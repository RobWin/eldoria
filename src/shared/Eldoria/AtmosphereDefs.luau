--!strict
-- Ambient atmosphere per realm region of the combined place "four" (client presentation only, FR-002). Pure data and
-- blend maths: no requires, no Instances, no engine globals. All looks are [assumed] tuning values.
--
--   AtmosphereDefs.layers                      particle layers, each owned by one region (emitter = FxCommon spec)
--   AtmosphereDefs.regions[region]             leaves (count, colours), wind, bloom and sun rays of a region
--   AtmosphereDefs.night(clockTime)            0 by day, 1 at night, linear over dusk (17-19) and dawn (5-7)
--   AtmosphereDefs.nightLift(clockTime)        0 until 16:30, 1 from 18:00 to 6:00, 0 again at 7:30 (Lighting lift)
--   AtmosphereDefs.NIGHT_LIGHT                 moonlit Lighting targets (exposure, outdoorAmbient/ambient as 0..255)
--   AtmosphereDefs.newMix() / mix(weights, clockTime, out)   blends by region weights into a reused table
--   AtmosphereDefs.leafColour(weights, roll)   palette entry of a region that has leaves, picked by weight
--   AtmosphereDefs.validate()                  list of problems, empty when the content is usable
--
-- ACTIVE_LAYERS / LEAVES_ENABLED choose what is created. Budget: PARTICLES_MAX (emitters, enforced at run time by RegionAtmosphere) + LEAVES_MAX (parts) = ALIVE_MAX.
export type Rgb = { r: number, g: number, b: number }
export type Layer = {
	key: string,
	region: string,
	follow: "camera" | "ground", -- box centre: the camera, or the feet of the local character
	box: { x: number, y: number, z: number }, -- emission volume in studs
	offsetY: number,
	lead: number, -- seconds of wind the box is moved upwind, so drifting particles still surround the player
	day: number, -- share of emitter.rate by day, 0..1
	night: number, -- share of emitter.rate at night, 0..1
	emitter: any, -- FxDefs.EmitterSpec; rate is the maximum rate
}
export type Region = {
	leaves: number,
	leafColours: { Rgb },
	wind: { x: number, y: number, z: number },
	bloom: { intensity: number, size: number, threshold: number },
	rays: { intensity: number, spread: number },
}
export type Mix = {
	rates: { number }, -- by layer index
	leaves: number,
	wind: { x: number, y: number, z: number },
	bloom: { intensity: number, size: number, threshold: number },
	rays: { intensity: number, spread: number },
}

local AtmosphereDefs = {}

AtmosphereDefs.PLACE = "four"
-- Owner decision: only drifting fog (ElvesMist, DwarvesMist, OrcsHaze) and the falling leaves are on. Fireflies, dust,
-- pollen, snow, ash, embers and the other dot particles stay off. RegionAtmosphere creates only the layers listed here
-- and the leaf pool only when LEAVES_ENABLED; the other layer data is kept so a look can be switched on by adding its
-- key. Bloom, sun rays, wind and the night lift always run.
AtmosphereDefs.ACTIVE_LAYERS = table.freeze({
	ElvesMist = true,
	DwarvesMist = true,
	OrcsHaze = true,
} :: { [string]: boolean })
AtmosphereDefs.LEAVES_ENABLED = true
AtmosphereDefs.ALIVE_MAX = 400
AtmosphereDefs.LEAVES_MAX = 30
AtmosphereDefs.PARTICLES_MAX = AtmosphereDefs.ALIVE_MAX - AtmosphereDefs.LEAVES_MAX
AtmosphereDefs.INTERVAL = 0.2 -- seconds between updates (5 Hz)
AtmosphereDefs.RESERVE = 0.5 -- seconds of emission kept free in the budget, covers a late update
AtmosphereDefs.JUMP = 120 -- studs between two updates that count as a teleport
AtmosphereDefs.REDUCED_MOTION_SCALE = 0.4 -- same share as FxDefs.reducedMotion
-- Moonlit minimums of the client Lighting values at full night lift (the mountains and the forest are otherwise black).
AtmosphereDefs.NIGHT_LIGHT = table.freeze({
	exposure = 0.6,
	outdoor = table.freeze({ r = 120, g = 125, b = 145 }),
	ambient = table.freeze({ r = 95, g = 95, b = 110 }),
})
AtmosphereDefs.REGIONS = table.freeze({ "humans", "elves", "dwarves", "orcs" })
-- Leaf motion: spawn ring and height around the player, fall speed (studs/s) and share of the wind they follow.
AtmosphereDefs.leaf = table.freeze({
	radius = 45,
	minHeight = 10,
	maxHeight = 26,
	floor = -6, -- below the feet: the leaf has sunk into the ground and is reused
	fallMin = 1.6,
	fallMax = 3.2,
	sway = 2.2,
	windShare = 0.6,
})
AtmosphereDefs.textures = table.freeze({
	fire = "rbxasset://textures/particles/fire_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
})

local function rgb(r: number, g: number, b: number): Rgb
	return { r = r, g = g, b = b }
end
local function range(min: number, max: number): any
	return { min = min, max = max }
end
local function vec(x: number, y: number, z: number): any
	return { x = x, y = y, z = z }
end
-- Fades in, holds and fades out, so nothing pops.
local function fade(visible: number): any
	return {
		{ time = 0, value = 1 },
		{ time = 0.2, value = visible },
		{ time = 0.75, value = visible },
		{ time = 1, value = 1 },
	}
end
-- Firefly glow: three soft pulses over the lifetime.
local PULSE = {
	{ time = 0, value = 1 },
	{ time = 0.15, value = 0.05 },
	{ time = 0.32, value = 0.85 },
	{ time = 0.5, value = 0.05 },
	{ time = 0.68, value = 0.85 },
	{ time = 0.85, value = 0.1 },
	{ time = 1, value = 1 },
}

-- With Drag d a particle settles at the wind speed plus accel / (d * ln 2).
AtmosphereDefs.layers = {
	{
		key = "HumansPollen",
		region = "humans",
		follow = "camera",
		box = vec(80, 26, 80),
		offsetY = 2,
		lead = 3,
		day = 1,
		night = 0.35,
		emitter = {
			texture = "sparkle",
			rate = 22,
			lifetime = range(6, 9),
			speed = range(0.2, 1),
			spread = 180,
			size0 = 0.24,
			size1 = 0.18,
			transparencyKeys = fade(0.2),
			color0 = rgb(1, 0.93, 0.62),
			color1 = rgb(1, 0.85, 0.45),
			lightEmission = 0.7,
			lightInfluence = 0.3,
			accel = vec(0, 0.1, 0),
			drag = 0.6,
			shapeStyle = "Volume",
		},
	},
	{
		key = "HumansFluff",
		region = "humans",
		follow = "camera",
		box = vec(80, 24, 80),
		offsetY = 5,
		lead = 3,
		day = 1,
		night = 0.5,
		emitter = {
			texture = "smoke",
			rate = 6,
			lifetime = range(8, 10),
			speed = range(0.2, 0.8),
			spread = 180,
			size0 = 0.32,
			size1 = 0.32,
			transparencyKeys = fade(0.15),
			color0 = rgb(1, 1, 0.96),
			color1 = rgb(1, 0.98, 0.9),
			lightEmission = 0.25,
			lightInfluence = 0.7,
			accel = vec(0, -0.3, 0),
			drag = 0.6,
			rotSpeed = range(-40, 40),
			shapeStyle = "Volume",
		},
	},
	{
		key = "ElvesFireflies",
		region = "elves",
		follow = "ground",
		box = vec(76, 12, 76),
		offsetY = 6,
		lead = 1,
		day = 0.35,
		night = 1,
		emitter = {
			texture = "sparkle",
			rate = 30,
			lifetime = range(4, 6),
			speed = range(0.8, 2.2),
			spread = 180,
			size0 = 0.42,
			size1 = 0.36,
			transparencyKeys = PULSE,
			color0 = rgb(0.8, 1, 0.4),
			color1 = rgb(0.5, 1, 0.55),
			lightEmission = 1,
			lightInfluence = 0,
			accel = vec(0, 0.15, 0),
			drag = 0.4,
			shapeStyle = "Volume",
		},
	},
	{
		key = "ElvesGoldDust",
		region = "elves",
		follow = "camera",
		box = vec(70, 26, 70),
		offsetY = 5,
		lead = 2.5,
		day = 1,
		night = 0.4,
		emitter = {
			texture = "sparkle",
			rate = 9,
			lifetime = range(5, 7),
			speed = range(0.2, 0.8),
			spread = 180,
			size0 = 0.22,
			size1 = 0.16,
			transparencyKeys = fade(0.2),
			color0 = rgb(1, 0.86, 0.42),
			color1 = rgb(0.95, 1, 0.6),
			lightEmission = 0.8,
			lightInfluence = 0.2,
			accel = vec(0, -0.2, 0),
			drag = 0.6,
			shapeStyle = "Volume",
		},
	},
	{
		key = "ElvesMist",
		region = "elves",
		follow = "ground",
		box = vec(110, 2, 110),
		offsetY = -0.5,
		lead = 3,
		day = 0.7,
		night = 1,
		emitter = {
			texture = "smoke",
			rate = 3,
			lifetime = range(6, 8),
			speed = range(0.1, 0.5),
			spread = 40,
			size0 = 9,
			size1 = 14,
			transparencyKeys = fade(0.9),
			color0 = rgb(0.86, 0.97, 0.92),
			color1 = rgb(0.8, 0.95, 0.95),
			lightEmission = 0.1,
			lightInfluence = 0.9,
			accel = vec(0, 0, 0),
			drag = 0.6,
			rotSpeed = range(-6, 6),
			shapeStyle = "Volume",
		},
	},
	{
		key = "DwarvesSnow",
		region = "dwarves",
		follow = "camera",
		box = vec(80, 24, 80),
		offsetY = 14,
		lead = 3,
		day = 1,
		night = 1,
		emitter = {
			texture = "smoke",
			rate = 36,
			lifetime = range(5, 7),
			speed = range(1, 3),
			spread = 60,
			size0 = 0.36,
			size1 = 0.3,
			transparencyKeys = fade(0.05),
			color0 = rgb(1, 1, 1),
			color1 = rgb(0.9, 0.96, 1),
			lightEmission = 0.25,
			lightInfluence = 0.6,
			accel = vec(0, -3, 0),
			drag = 0.9,
			rotSpeed = range(-60, 60),
			direction = "Bottom",
			shapeStyle = "Volume",
		},
	},
	{
		key = "DwarvesIceGlint",
		region = "dwarves",
		follow = "camera",
		box = vec(60, 22, 60),
		offsetY = 4,
		lead = 2,
		day = 1,
		night = 0.6,
		emitter = {
			texture = "sparkle",
			rate = 5,
			lifetime = range(3, 5),
			speed = range(0.5, 1.5),
			spread = 180,
			size0 = 0.22,
			size1 = 0.16,
			transparencyKeys = fade(0.1),
			color0 = rgb(0.8, 0.94, 1),
			color1 = rgb(1, 1, 1),
			lightEmission = 0.8,
			lightInfluence = 0.2,
			accel = vec(0, -0.8, 0),
			drag = 0.8,
			shapeStyle = "Volume",
		},
	},
	{
		key = "DwarvesMist",
		region = "dwarves",
		follow = "ground",
		box = vec(120, 3, 120),
		offsetY = 0,
		lead = 3,
		day = 1,
		night = 1,
		emitter = {
			texture = "smoke",
			rate = 3,
			lifetime = range(6, 8),
			speed = range(0.2, 1),
			spread = 40,
			size0 = 10,
			size1 = 17,
			transparencyKeys = fade(0.9),
			color0 = rgb(0.86, 0.93, 1),
			color1 = rgb(0.94, 0.97, 1),
			lightEmission = 0.1,
			lightInfluence = 0.9,
			accel = vec(0, 0, 0),
			drag = 0.5,
			rotSpeed = range(-8, 8),
			shapeStyle = "Volume",
		},
	},
	{
		key = "OrcsAsh",
		region = "orcs",
		follow = "camera",
		box = vec(80, 24, 80),
		offsetY = 12,
		lead = 3,
		day = 1,
		night = 1,
		emitter = {
			texture = "smoke",
			rate = 22,
			lifetime = range(6, 8),
			speed = range(0.5, 1.5),
			spread = 90,
			size0 = 0.34,
			size1 = 0.26,
			transparencyKeys = fade(0.1),
			color0 = rgb(0.4, 0.37, 0.35),
			color1 = rgb(0.24, 0.22, 0.21),
			lightEmission = 0,
			lightInfluence = 0.6,
			accel = vec(0, -1.4, 0),
			drag = 0.8,
			rotSpeed = range(-90, 90),
			direction = "Bottom",
			shapeStyle = "Volume",
		},
	},
	{
		key = "OrcsEmbers",
		region = "orcs",
		follow = "ground",
		box = vec(70, 3, 70),
		offsetY = 0,
		lead = 1.5,
		day = 0.8,
		night = 1,
		emitter = {
			texture = "fire",
			rate = 16,
			lifetime = range(3, 5),
			speed = range(1.5, 4),
			spread = 30,
			size0 = 0.32,
			size1 = 0.1,
			transparencyKeys = fade(0.05),
			color0 = rgb(1, 0.72, 0.28),
			color1 = rgb(1, 0.25, 0.06),
			lightEmission = 1,
			lightInfluence = 0,
			accel = vec(0, 1.6, 0),
			drag = 0.5,
			rotSpeed = range(-80, 80),
			shapeStyle = "Volume",
		},
	},
	{
		key = "OrcsHaze",
		region = "orcs",
		follow = "ground",
		box = vec(120, 5, 120),
		offsetY = 2,
		lead = 3,
		day = 1,
		night = 1,
		emitter = {
			texture = "smoke",
			rate = 3,
			lifetime = range(7, 9),
			speed = range(0.4, 1.4),
			spread = 30,
			size0 = 11,
			size1 = 19,
			transparencyKeys = fade(0.91),
			color0 = rgb(0.5, 0.36, 0.28),
			color1 = rgb(0.38, 0.3, 0.27),
			lightEmission = 0,
			lightInfluence = 0.8,
			accel = vec(0, 0.3, 0),
			drag = 0.5,
			rotSpeed = range(-8, 8),
			shapeStyle = "Volume",
		},
	},
} :: { Layer }

AtmosphereDefs.regions = {
	humans = {
		leaves = 16,
		leafColours = { rgb(0.5, 0.66, 0.22), rgb(0.75, 0.7, 0.24), rgb(0.82, 0.52, 0.2) },
		wind = vec(5, 0, 2),
		bloom = { intensity = 0.35, size = 22, threshold = 1.5 },
		rays = { intensity = 0.1, spread = 0.75 },
	},
	elves = {
		leaves = 28,
		leafColours = { rgb(0.95, 0.74, 0.22), rgb(0.88, 0.6, 0.18), rgb(0.72, 0.8, 0.3) },
		wind = vec(2.5, 0, 1.5),
		bloom = { intensity = 0.6, size = 30, threshold = 1.3 },
		rays = { intensity = 0.14, spread = 0.9 },
	},
	dwarves = {
		leaves = 0,
		leafColours = {},
		wind = vec(9, 0, -5),
		bloom = { intensity = 0.3, size = 20, threshold = 1.8 },
		rays = { intensity = 0.05, spread = 0.6 },
	},
	orcs = {
		leaves = 0,
		leafColours = {},
		wind = vec(-6, 0, 4),
		bloom = { intensity = 0.55, size = 26, threshold = 1.4 },
		rays = { intensity = 0.07, spread = 0.5 },
	},
} :: { [string]: Region }

local REGIONS = AtmosphereDefs.REGIONS

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function weightOf(weights: any, region: string): number
	local value = weights[region]
	return if finite(value) and value > 0 then value else 0
end

-- Hours from noon (0 at noon, 12 at midnight); nil for a non-finite clock.
local function fromNoon(clockTime: number): number?
	if not finite(clockTime) then
		return nil
	end
	return math.abs(clockTime % 24 - 12)
end

function AtmosphereDefs.night(clockTime: number): number
	local away = fromNoon(clockTime)
	if away == nil then
		return 0
	end
	return math.clamp((away - 5) / 2, 0, 1)
end

-- Moonlight lift of the client Lighting values (own, earlier ramp than night()): 0 until 16:30, 1 from 18:00 to 6:00,
-- back to 0 at 7:30.
function AtmosphereDefs.nightLift(clockTime: number): number
	local away = fromNoon(clockTime)
	if away == nil then
		return 0
	end
	return math.clamp((away - 4.5) / 1.5, 0, 1)
end

function AtmosphereDefs.newMix(): Mix
	return {
		rates = table.create(#AtmosphereDefs.layers, 0),
		leaves = 0,
		wind = { x = 0, y = 0, z = 0 },
		bloom = { intensity = 0, size = 0, threshold = 0 },
		rays = { intensity = 0, spread = 0 },
	}
end

-- Weighted blend into `out` (allocates nothing). Weights are normalised; without a usable weight the particle rates
-- and the leaves are 0 and the return value is false (the other fields are then 0 and must not be applied).
function AtmosphereDefs.mix(weights: any, clockTime: number, out: Mix): boolean
	local total = 0
	for _, region in ipairs(REGIONS) do
		total += weightOf(weights, region)
	end
	local scale = if total > 0 then 1 / total else 0
	local night = AtmosphereDefs.night(clockTime)
	for index, layer in ipairs(AtmosphereDefs.layers) do
		local share = layer.day + (layer.night - layer.day) * night
		out.rates[index] = layer.emitter.rate * share * weightOf(weights, layer.region) * scale
	end
	local wind, bloom, rays = out.wind, out.bloom, out.rays
	local leaves = 0
	wind.x, wind.y, wind.z = 0, 0, 0
	bloom.intensity, bloom.size, bloom.threshold = 0, 0, 0
	rays.intensity, rays.spread = 0, 0
	for _, region in ipairs(REGIONS) do
		local w = weightOf(weights, region) * scale
		local look = AtmosphereDefs.regions[region]
		leaves += look.leaves * w
		wind.x += look.wind.x * w
		wind.y += look.wind.y * w
		wind.z += look.wind.z * w
		bloom.intensity += look.bloom.intensity * w
		bloom.size += look.bloom.size * w
		bloom.threshold += look.bloom.threshold * w
		rays.intensity += look.rays.intensity * w
		rays.spread += look.rays.spread * w
	end
	out.leaves = math.floor(leaves + 0.5)
	return total > 0
end

-- roll in 0..1. nil when no weighted region has leaves.
function AtmosphereDefs.leafColour(weights: any, roll: number): Rgb?
	local total = 0
	for _, region in ipairs(REGIONS) do
		total += weightOf(weights, region) * AtmosphereDefs.regions[region].leaves
	end
	if total <= 0 then
		return nil
	end
	local at = math.clamp(roll, 0, 1) * total
	local last: Rgb? = nil
	for _, region in ipairs(REGIONS) do
		local look = AtmosphereDefs.regions[region]
		local share = weightOf(weights, region) * look.leaves
		if share > 0 then
			local colours = look.leafColours
			last = colours[#colours]
			if at < share then
				return colours[math.min(#colours, math.floor(at / share * #colours) + 1)]
			end
			at -= share
		end
	end
	return last
end

-- Upper bound of the particles a region keeps alive in steady state (longest lifetime, highest rate), plus the reserve.
function AtmosphereDefs.steadyParticles(region: string): number
	local total = 0
	for _, layer in ipairs(AtmosphereDefs.layers) do
		if layer.region == region then
			local emitter = layer.emitter
			total += emitter.rate * math.max(layer.day, layer.night) * (emitter.lifetime.max + AtmosphereDefs.RESERVE)
		end
	end
	return total
end

function AtmosphereDefs.validate(): { string }
	local problems: { string } = {}
	local function check(ok: boolean, message: string)
		if not ok then
			table.insert(problems, message)
		end
	end
	local seen: { [string]: boolean } = {}
	for _, layer in ipairs(AtmosphereDefs.layers) do
		seen[layer.key] = false
	end
	for key in AtmosphereDefs.ACTIVE_LAYERS do
		check(seen[key] ~= nil, tostring(key) .. ": unknown active layer")
	end
	seen = {}
	for _, layer in ipairs(AtmosphereDefs.layers) do
		local emitter = layer.emitter
		check(not seen[layer.key], layer.key .. ": duplicate key")
		seen[layer.key] = true
		check(AtmosphereDefs.regions[layer.region] ~= nil, layer.key .. ": unknown region")
		check((AtmosphereDefs.textures :: any)[emitter.texture] ~= nil, layer.key .. ": unknown texture")
		check(layer.day >= 0 and layer.day <= 1, layer.key .. ": day share outside 0..1")
		check(layer.night >= 0 and layer.night <= 1, layer.key .. ": night share outside 0..1")
		check(emitter.rate > 0, layer.key .. ": rate must be positive")
		check(
			emitter.lifetime.min > 0 and emitter.lifetime.min <= emitter.lifetime.max,
			layer.key .. ": lifetime"
		)
		check(finite(emitter.drag) and emitter.drag > 0, layer.key .. ": wind needs Drag > 0")
	end
	for _, region in ipairs(REGIONS) do
		local look = AtmosphereDefs.regions[region]
		check(look ~= nil, region .. ": missing region")
		if look ~= nil then
			check(
				look.leaves >= 0 and look.leaves <= AtmosphereDefs.LEAVES_MAX,
				region .. ": too many leaves"
			)
			check(look.leaves == 0 or #look.leafColours > 0, region .. ": leaves need colours")
			check(
				AtmosphereDefs.steadyParticles(region) <= AtmosphereDefs.PARTICLES_MAX,
				region .. ": over the particle budget"
			)
		end
	end
	return problems
end

return table.freeze(AtmosphereDefs)
