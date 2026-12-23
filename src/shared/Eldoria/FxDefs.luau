--!strict
-- FX kit data (fire, smoke, waterfall, river, lava, underwater). Pure data plus validation: no requires, no
-- engine globals, loadable under Lune. Colours are { r, g, b } in 0..1. Texture ids are data and default to
-- built-in rbxasset://textures/particles/ sprites except waterStreak and lavaFlow (own uploads, asset catalog). Sound ids are
-- empty on purpose: only the hook exists. Presentation only; the server never reads this module.
-- Read docs/FX-KIT.md for the marker convention and the budgets.

export type Rgb = { r: number, g: number, b: number }
export type Range = { min: number, max: number }
export type Vec = { x: number, y: number, z: number }
export type Key = { time: number, value: number }
export type Flipbook = { layout: string, mode: string, framerate: Range }
export type EmitterSpec = {
	texture: string, -- key into FxDefs.textures
	rate: number,
	lifetime: Range,
	speed: Range,
	spread: number, -- degrees
	size0: number,
	size1: number,
	transparency0: number,
	transparency1: number,
	color0: Rgb,
	color1: Rgb,
	lightEmission: number,
	lightInfluence: number,
	accel: Vec,
	rotSpeed: Range?,
	-- Optional store-fire fields. Unset = the plain emitter (FxCommon.newEmitter default behaviour).
	name: string?,
	sizeKeys: { Key }?, -- replaces size0/size1
	transparencyKeys: { Key }?, -- replaces transparency0/1 and the short fade-in
	brightness: number?,
	timeScale: number?,
	squash: number?,
	flipbook: Flipbook?,
	orientation: string?, -- Enum.ParticleOrientation name
	shapeStyle: string?, -- Enum.ParticleEmitterShapeStyle name
	rotation: Range?,
	lockedToPart: boolean?,
	velocityInheritance: number?,
	volume: Vec?, -- size of the emitter part in studs
	offsetY: number?, -- emitter part offset above the marker in studs
}
export type LightSpec = { range: number, brightness: number, color: Rgb, flicker: number }
export type FireSpec = {
	layers: { EmitterSpec }, -- store fire, 1..8 emitters
	fallback: { flames: EmitterSpec, embers: EmitterSpec, smoke: EmitterSpec }, -- built-in sprites
	light: LightSpec,
	maxDistance: number,
}
export type SmokeSpec = { smoke: EmitterSpec, maxDistance: number }

local FxDefs = {}

FxDefs.TAG = "EldoriaFx" -- CollectionService tag that makes a marker visible to the client kit
FxDefs.ATTR_SIZE = "FxSize" -- marker attribute: Small | Medium | Large (or S | M | L)
FxDefs.ATTR_UNDERWATER = "EldoriaFxUnderwater" -- workspace attribute, the underwater switch (default off)
FxDefs.ATTR_STORE_FIRE = "EldoriaFxStoreFire" -- workspace attribute, the store fire switch (unset = on)
FxDefs.FOLDER_NAME = "EldoriaFxLocal" -- the one client-local folder that holds every effect instance
FxDefs.ENUM_NAMES = {
	flipbookLayout = table.freeze({ "Grid2x2", "Grid4x4", "Grid8x8" }),
	flipbookMode = table.freeze({ "Loop", "OneShot", "PingPong", "Random" }),
	orientation = table.freeze({
		"FacingCamera",
		"FacingCameraWorldUp",
		"VelocityParallel",
		"VelocityPerpendicular",
	}),
	shapeStyle = table.freeze({ "Volume", "Surface" }),
}
FxDefs.SIZES = table.freeze({ "Small", "Medium", "Large" })
FxDefs.DEFAULT_SIZE = "Medium"
FxDefs.CATEGORIES = table.freeze({ "Fire", "Smoke", "Waterfall", "River", "LavaSurface", "LavaFall" })
-- Only these six prefixes make a marker name an FX marker; LootAnchor_ and the like are ignored.
FxDefs.PREFIXES = table.freeze({
	FireAnchor_ = "Fire",
	SmokeAnchor_ = "Smoke",
	WaterfallAnchor_ = "Waterfall",
	RiverAnchor_ = "River",
	LavaAnchor_ = "LavaSurface",
	LavaFallAnchor_ = "LavaFall",
})
FxDefs.REALMS = table.freeze({ "Humans", "Elves", "Dwarves", "Orcs" })
FxDefs.DEFAULT_REALM = "Humans" -- hub and unknown places

-- Texture ids. waterStreak and lavaFlow are own uploads (assets/textures/fx, assets/catalog/roblox-asset-ids.md).
FxDefs.textures = {
	fire = "rbxasset://textures/particles/fire_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	foam = "rbxasset://textures/particles/smoke_main.dds",
	mist = "rbxasset://textures/particles/smoke_main.dds",
	bubble = "rbxasset://textures/particles/sparkles_main.dds",
	waterStreak = "rbxassetid://130784236609312",
	lavaFlow = "rbxassetid://124667894175275",
	-- Store fire (Creator Store model 12136850996); origin unverifiable, release-blocking
	-- (assets/catalog/license-exceptions.json, THIRD-PARTY-NOTICES.md).
	storeSmokeThick = "rbxassetid://11414939890",
	storeSmokeFaint = "rbxassetid://11414936089",
	storeFlameBall = "rbxassetid://11489199156",
	storeGroundFire = "rbxassetid://11490546802",
	storeFastFire = "rbxassetid://14025376080",
	storeTorchFlame = "rbxassetid://14202464705",
	storeEmbers = "rbxassetid://18856103258",
	storeGlow = "rbxassetid://251657030",
} :: { [string]: string }
-- Sound hook: empty ids mean no sound is created.
FxDefs.storeTextureKeys = table.freeze({
	"storeSmokeThick",
	"storeSmokeFaint",
	"storeFlameBall",
	"storeGroundFire",
	"storeFastFire",
	"storeTorchFlame",
	"storeEmbers",
	"storeGlow",
})
FxDefs.sounds = { fire = "", waterfall = "", river = "", lava = "", underwater = "" } :: { [string]: string }

-- Reduced motion (GuiService.ReducedMotionEnabled): no flicker, fewer particles, slower flow.
FxDefs.reducedMotion = { rateScale = 0.4, flowScale = 0.35 }

local function rgb(r: number, g: number, b: number): Rgb
	return { r = r, g = g, b = b }
end
local function range(min: number, max: number): Range
	return { min = min, max = max }
end
local function vec(x: number, y: number, z: number): Vec
	return { x = x, y = y, z = z }
end

-- Budgets per category: how many effects may exist at once, from how far, and the hysteresis band in studs
-- (an effect is created inside maxDistance and kept until maxDistance + hysteresis).
export type Budget = { maxActive: number, maxDistance: number, hysteresis: number }
FxDefs.budgets = (
	{
		Fire = { maxActive = 10, maxDistance = 150, hysteresis = 15 },
		Smoke = { maxActive = 8, maxDistance = 220, hysteresis = 20 },
		Waterfall = { maxActive = 4, maxDistance = 420, hysteresis = 40 },
		River = { maxActive = 6, maxDistance = 260, hysteresis = 30 },
		LavaSurface = { maxActive = 4, maxDistance = 260, hysteresis = 30 },
		LavaFall = { maxActive = 3, maxDistance = 360, hysteresis = 40 },
	} :: any
) :: { [string]: Budget }
FxDefs.selectionHz = 4 -- the one shared selection loop
-- Which local axis of a Beam attachment spans the ribbon width when FaceCamera is off. "Y" verified in a Studio
-- playtest of the demo scene (sheets lie flat).
FxDefs.beamWidthAxis = "Y"

local EMBER_COLOR_0 = rgb(1.0, 0.75, 0.3)
local EMBER_COLOR_1 = rgb(1.0, 0.25, 0.05)

local function flames(scale: number): EmitterSpec
	return {
		texture = "fire",
		rate = 14 * scale * scale,
		lifetime = range(0.5, 0.9 + 0.2 * scale),
		speed = range(1.5 * scale, 3 * scale),
		spread = 14,
		size0 = 1.1 * scale,
		size1 = 0.2 * scale,
		transparency0 = 0.2,
		transparency1 = 1,
		color0 = rgb(1.0, 0.7, 0.25),
		color1 = rgb(0.9, 0.2, 0.05),
		lightEmission = 0.9,
		lightInfluence = 0,
		accel = vec(0, 2, 0),
		rotSpeed = range(-40, 40),
	}
end
local function embers(scale: number): EmitterSpec
	return {
		texture = "sparkle",
		rate = 3 * scale,
		lifetime = range(1.0, 2.0 + 0.5 * scale),
		speed = range(3 * scale, 6 * scale),
		spread = 25,
		size0 = 0.14 * scale,
		size1 = 0.03,
		transparency0 = 0,
		transparency1 = 1,
		color0 = EMBER_COLOR_0,
		color1 = EMBER_COLOR_1,
		lightEmission = 1,
		lightInfluence = 0,
		accel = vec(0, 1.5, 0),
	}
end
local function smoke(scale: number, rate: number): EmitterSpec
	return {
		texture = "smoke",
		rate = rate,
		lifetime = range(2.5, 3.5 + scale),
		speed = range(2 * scale, 3.5 * scale),
		spread = 10,
		size0 = 1.6 * scale,
		size1 = 5.5 * scale,
		transparency0 = 0.55,
		transparency1 = 1,
		color0 = rgb(0.22, 0.2, 0.19),
		color1 = rgb(0.38, 0.37, 0.36),
		lightEmission = 0,
		lightInfluence = 0.6,
		accel = vec(0.6, 1.2, 0),
		rotSpeed = range(-20, 20),
	}
end

-- Store fire layers (Medium values; `f` is the size factor 0.5 / 1 / 2 on sizes, speeds, accel, offsetY and
-- volume; rates and lifetimes stay). `o.size` and `o.transp` are flat { time, value, ... } lists.
local function keyList(flat: { number }, scale: number): { Key }
	local list: { Key } = {}
	for index = 1, #flat, 2 do
		table.insert(list, { time = flat[index], value = flat[index + 1] * scale })
	end
	return list
end

local function storeLayer(name: string, texture: string, f: number, o: any): EmitterSpec
	local sizeKeys = keyList(o.size, f)
	local transparencyKeys = keyList(o.transp, 1)
	local color: Rgb = o.color or rgb(0, 0, 0)
	local volume: Vec = o.volume or vec(0.001, 0.001, 0.001)
	return {
		name = name,
		texture = texture,
		rate = o.rate,
		lifetime = range(o.life, o.life),
		speed = range(o.speed * f, o.speed * f),
		spread = o.spread,
		size0 = sizeKeys[1].value,
		size1 = sizeKeys[#sizeKeys].value,
		transparency0 = transparencyKeys[1].value,
		transparency1 = transparencyKeys[#transparencyKeys].value,
		color0 = color,
		color1 = color,
		lightEmission = o.le,
		lightInfluence = o.li,
		accel = vec(0, (o.accelY or 0) * f, 0),
		rotSpeed = range(o.rotSpeed[1], o.rotSpeed[2]),
		sizeKeys = sizeKeys,
		transparencyKeys = transparencyKeys,
		brightness = o.brightness,
		timeScale = o.timeScale,
		squash = o.squash,
		flipbook = o.flipbook,
		orientation = o.orientation,
		shapeStyle = o.shapeStyle,
		rotation = range(0, o.rotation),
		lockedToPart = true,
		velocityInheritance = o.velocityInheritance,
		volume = vec(volume.x * f, volume.y * f, volume.z * f),
		offsetY = (o.offsetY or 0) * f,
	}
end

local function flipbook(mode: string, low: number, high: number): Flipbook
	return { layout = "Grid8x8", mode = mode, framerate = range(low, high) }
end

local function storeLayers(f: number): { EmitterSpec }
	local orange = rgb(1, 0.333, 0)
	local smokeTransp = { 0, 1, 0.501, 0.825, 1, 1 }
	local smokeBase = {
		rate = 11,
		life = 0.5,
		speed = 60,
		spread = 0,
		size = { 0, 0.546, 1, 10 },
		transp = smokeTransp,
		le = 0,
		li = 0,
		brightness = 10,
		timeScale = 0.1,
		rotation = 360,
		rotSpeed = { 10, 10 },
		flipbook = flipbook("Loop", 30, 30),
		orientation = "FacingCamera",
		shapeStyle = "Volume",
	}
	local function smokeLayer(name: string, texture: string, change: any): EmitterSpec
		local o: any = table.clone(smokeBase)
		for key, value in pairs(change) do
			o[key] = value
		end
		return storeLayer(name, texture, f, o)
	end
	local fireTransp = { 0, 1, 0.501, 0, 1, 1 }
	local groundBase = {
		rate = 5,
		life = 1,
		speed = 3,
		spread = 0,
		size = { 0, 0, 1, 4.59 },
		transp = fireTransp,
		color = orange,
		le = 1,
		li = 0.9,
		brightness = 30,
		timeScale = 0.3,
		rotation = 0,
		rotSpeed = { 0, 0 },
		flipbook = flipbook("OneShot", 14, 23),
		orientation = "FacingCameraWorldUp",
		shapeStyle = "Surface",
		squash = 0.3,
	}
	local function groundLayer(name: string, texture: string, change: any): EmitterSpec
		local o: any = table.clone(groundBase)
		for key, value in pairs(change) do
			o[key] = value
		end
		return storeLayer(name, texture, f, o)
	end
	local emberVolume = vec(1.6, 3.32, 1.42)
	return {
		smokeLayer("SmokeThick", "storeSmokeThick", {}),
		smokeLayer("SmokeFaint", "storeSmokeFaint", {
			speed = 41,
			size = { 0, 0, 1, 10 },
			brightness = 0,
			timeScale = 0.05,
			rotation = 0,
			rotSpeed = { 0, 0 },
		}),
		storeLayer("FlameBall", "storeFlameBall", f, {
			rate = 2,
			life = 1,
			speed = 2,
			spread = 0,
			size = { 0, 0, 1, 5.082 },
			transp = { 0, 1, 0.5, 0.257, 1, 1 },
			color = orange,
			le = 1,
			li = 0.9,
			brightness = 20,
			timeScale = 0.6,
			rotation = 360,
			rotSpeed = { -50, -50 },
			flipbook = flipbook("OneShot", 14, 23),
			orientation = "FacingCamera",
			shapeStyle = "Surface",
			squash = 0.1,
		}),
		groundLayer("GroundFire", "storeGroundFire", {}),
		groundLayer("FastFire", "storeFastFire", { size = { 0, 0, 1, 4.372 } }),
		groundLayer("TorchFlame", "storeTorchFlame", { speed = 6, size = { 0, 0, 1, 7.541 }, squash = 0.1 }),
		storeLayer("Embers", "storeEmbers", f, {
			rate = 10,
			life = 1.75,
			speed = 4,
			spread = 50,
			size = { 0, 0, 1, 0.055 },
			transp = {
				0,
				1,
				0.014,
				0.678,
				0.085,
				0.25,
				0.272,
				0.089,
				0.514,
				0.1,
				0.617,
				0.172,
				0.731,
				0.361,
				0.893,
				0.639,
				1,
				1,
			},
			color = rgb(1, 0.337, 0.004),
			accelY = 3,
			le = 1,
			li = 0.9,
			brightness = 20,
			timeScale = 0.35,
			rotation = 360,
			rotSpeed = { 360, 360 },
			orientation = "FacingCamera",
			shapeStyle = "Volume",
			velocityInheritance = 1,
			volume = emberVolume,
			offsetY = 1.7,
		}),
		storeLayer("Glow", "storeGlow", f, {
			rate = 50,
			life = 1,
			speed = 3,
			spread = 45,
			size = { 0, 4, 1, 0 },
			transp = { 0, 1, 0.499, 0.989, 1, 1 },
			color = rgb(1, 0.369, 0),
			le = 1,
			li = 0,
			brightness = 10,
			timeScale = 0.25,
			rotation = 0,
			rotSpeed = { -200, 200 },
			orientation = "FacingCamera",
			shapeStyle = "Volume",
			volume = emberVolume,
			offsetY = 1.7,
		}),
	}
end

FxDefs.fire = (
	{
		Small = {
			layers = storeLayers(0.5),
			fallback = { flames = flames(1), embers = embers(1), smoke = smoke(1, 4) },
			light = { range = 10, brightness = 1.2, color = rgb(1.0, 0.62, 0.28), flicker = 0.25 },
			maxDistance = 90,
		},
		Medium = {
			layers = storeLayers(1),
			fallback = { flames = flames(2), embers = embers(2), smoke = smoke(2, 6) },
			light = { range = 18, brightness = 1.8, color = rgb(1.0, 0.6, 0.25), flicker = 0.3 },
			maxDistance = 140,
		},
		Large = {
			layers = storeLayers(2),
			fallback = { flames = flames(4), embers = embers(4), smoke = smoke(4, 9) },
			light = { range = 32, brightness = 2.6, color = rgb(1.0, 0.56, 0.22), flicker = 0.35 },
			maxDistance = 200,
		},
	} :: any
) :: { [string]: FireSpec }

FxDefs.smoke = (
	{
		Small = { smoke = smoke(1.2, 3), maxDistance = 140 },
		Medium = { smoke = smoke(2.4, 5), maxDistance = 200 },
		Large = { smoke = smoke(4.5, 8), maxDistance = 280 },
	} :: any
) :: { [string]: SmokeSpec }

-- Flow sheets: Beams with native TextureSpeed. A layer picks a colour role of the realm tint
-- (water: shallow | deep | foam, lava: core | edge | glow). widthScale multiplies the marker width.
export type Layer = {
	role: string,
	texture: string,
	transparency: number,
	textureSpeed: number, -- texture lengths per second, negative flows the other way
	textureLength: number, -- studs per texture tile
	widthScale: number,
	lightEmission: number,
	lightInfluence: number,
}
export type FlowSpec = {
	kind: string, -- "water" | "lava"
	vertical: boolean, -- true: falls straight down, length = marker height
	edgeFade: number, -- fraction of the length that fades in and out
	layers: { Layer },
	foam: EmitterSpec?,
	mist: EmitterSpec?,
	splash: EmitterSpec?,
	glow: LightSpec?,
	embers: EmitterSpec?,
	smoke: EmitterSpec?,
}

local function layer(
	role: string,
	texture: string,
	transparency: number,
	speed: number,
	length: number,
	widthScale: number,
	emission: number
): Layer
	return {
		role = role,
		texture = texture,
		transparency = transparency,
		textureSpeed = speed,
		textureLength = length,
		widthScale = widthScale,
		lightEmission = emission,
		lightInfluence = if emission > 0.4 then 0 else 0.5,
	}
end

local function baseEmitter(texture: string, rate: number, size0: number, size1: number): EmitterSpec
	return {
		texture = texture,
		rate = rate,
		lifetime = range(0.8, 1.6),
		speed = range(2, 5),
		spread = 40,
		size0 = size0,
		size1 = size1,
		transparency0 = 0.5,
		transparency1 = 1,
		color0 = rgb(1, 1, 1),
		color1 = rgb(0.9, 0.95, 1),
		lightEmission = 0.1,
		lightInfluence = 0.8,
		accel = vec(0, 0.5, 0),
	}
end

FxDefs.waterfall = {
	kind = "water",
	vertical = true,
	edgeFade = 0.08,
	layers = {
		layer("shallow", "waterStreak", 0.15, 1.69, 18, 1.0, 0.1),
		layer("foam", "waterStreak", 0.4, 2.03, 12, 0.85, 0.15),
		layer("deep", "waterStreak", 0.45, 1.1, 26, 0.7, 0),
	},
	foam = baseEmitter("foam", 18, 2.5, 5),
	mist = baseEmitter("mist", 10, 5, 12),
	splash = baseEmitter("sparkle", 14, 0.5, 0.1),
} :: FlowSpec

FxDefs.river = {
	kind = "water",
	vertical = false,
	edgeFade = 0.1,
	layers = {
		layer("shallow", "waterStreak", 0.2, 0.7, 16, 1.0, 0.05),
		layer("foam", "waterStreak", 0.5, 0.95, 11, 0.7, 0.1),
	},
} :: FlowSpec

FxDefs.lavaSurface = {
	kind = "lava",
	vertical = false,
	edgeFade = 0.06,
	layers = {
		layer("core", "lavaFlow", 0.05, 0.2, 22, 1.0, 0.9),
		layer("edge", "lavaFlow", 0.35, 0.33, 15, 0.8, 0.7),
	},
	glow = { range = 28, brightness = 2.2, color = rgb(1.0, 0.45, 0.12), flicker = 0.15 },
	embers = embers(2),
	smoke = smoke(2, 3),
} :: FlowSpec

FxDefs.lavaFall = {
	kind = "lava",
	vertical = true,
	edgeFade = 0.05,
	layers = {
		layer("core", "lavaFlow", 0.05, 1.03, 14, 1.0, 0.9),
		layer("edge", "lavaFlow", 0.35, 1.5, 9, 0.75, 0.7),
	},
	glow = { range = 32, brightness = 2.4, color = rgb(1.0, 0.45, 0.12), flicker = 0.15 },
	embers = embers(2),
	smoke = smoke(3, 4),
	splash = baseEmitter("sparkle", 12, 0.6, 0.15),
} :: FlowSpec

FxDefs.flow = {
	Waterfall = FxDefs.waterfall,
	River = FxDefs.river,
	LavaSurface = FxDefs.lavaSurface,
	LavaFall = FxDefs.lavaFall,
} :: { [string]: FlowSpec }

local DEFAULT_LAVA = { core = rgb(1.0, 0.45, 0.08), edge = rgb(0.55, 0.12, 0.03), glow = rgb(1.0, 0.5, 0.15) }

-- Per-realm tints. The hub and unknown places use Humans.
FxDefs.tints = (
	{
		Humans = {
			water = {
				shallow = rgb(0.3, 0.72, 0.78),
				deep = rgb(0.08, 0.38, 0.5),
				foam = rgb(0.92, 0.97, 0.98),
			},
			lava = DEFAULT_LAVA,
		},
		Elves = {
			water = {
				shallow = rgb(0.62, 0.84, 0.86),
				deep = rgb(0.18, 0.46, 0.5),
				foam = rgb(0.95, 0.98, 1.0),
			},
			lava = DEFAULT_LAVA,
		},
		Dwarves = {
			water = { shallow = rgb(0.62, 0.8, 0.92), deep = rgb(0.2, 0.4, 0.58), foam = rgb(0.9, 0.96, 1.0) },
			lava = DEFAULT_LAVA,
		},
		Orcs = {
			water = {
				shallow = rgb(0.16, 0.17, 0.18),
				deep = rgb(0.05, 0.05, 0.06),
				foam = rgb(0.55, 0.55, 0.55),
			},
			lava = { core = rgb(1.0, 0.3, 0.06), edge = rgb(0.45, 0.07, 0.02), glow = rgb(1.0, 0.35, 0.1) },
		},
	} :: any
) :: { [string]: { water: { [string]: Rgb }, lava: { [string]: Rgb } } }

-- Underwater look per realm. fog is blended into the WeatherApplier overlay; atmosphere colour/decay are
-- written by the underwater module itself (saved and restored).
export type UnderwaterLook = {
	tint: Rgb,
	saturation: number,
	brightness: number,
	contrast: number,
	blur: number,
	atmosphereColor: Rgb,
	atmosphereDecay: Rgb,
	fog: { Density: number, Haze: number, Glare: number },
}
FxDefs.underwater = (
	{
		Humans = {
			tint = rgb(0.72, 0.92, 1.0),
			saturation = -0.05,
			brightness = -0.04,
			contrast = 0.05,
			blur = 6,
			atmosphereColor = rgb(0.1, 0.38, 0.48),
			atmosphereDecay = rgb(0.05, 0.2, 0.3),
			fog = { Density = 0.62, Haze = 2.2, Glare = 0 },
		},
		Elves = {
			tint = rgb(0.8, 0.95, 0.97),
			saturation = -0.12,
			brightness = -0.02,
			contrast = 0.04,
			blur = 5,
			atmosphereColor = rgb(0.3, 0.55, 0.58),
			atmosphereDecay = rgb(0.18, 0.32, 0.36),
			fog = { Density = 0.55, Haze = 2.0, Glare = 0 },
		},
		Dwarves = {
			tint = rgb(0.75, 0.88, 1.0),
			saturation = -0.2,
			brightness = -0.06,
			contrast = 0.08,
			blur = 6,
			atmosphereColor = rgb(0.2, 0.36, 0.55),
			atmosphereDecay = rgb(0.1, 0.2, 0.34),
			fog = { Density = 0.66, Haze = 2.4, Glare = 0 },
		},
		Orcs = {
			tint = rgb(0.6, 0.65, 0.66),
			saturation = -0.35,
			brightness = -0.12,
			contrast = 0.1,
			blur = 8,
			atmosphereColor = rgb(0.06, 0.07, 0.08),
			atmosphereDecay = rgb(0.03, 0.03, 0.04),
			fog = { Density = 0.78, Haze = 2.8, Glare = 0 },
		},
	} :: any
) :: { [string]: UnderwaterLook }
FxDefs.underwaterParams = {
	checkInterval = 0.1, -- seconds between voxel reads (10 Hz)
	resolution = 4, -- Terrain voxel size in studs
	fadeIn = 0.35, -- seconds to blend in
	fadeOut = 0.5, -- seconds to blend out
	bubbles = baseEmitter("bubble", 12, 0.25, 0.1),
	drift = baseEmitter("sparkle", 6, 0.12, 0.05),
}
-- Terrain water values per realm. DOCUMENTED ONLY: nothing in the client kit writes Terrain properties.
FxDefs.terrainWater = {
	Humans = { WaterColor = rgb(0.2, 0.55, 0.62), WaterTransparency = 0.85, WaterReflectance = 0.7 },
	Elves = { WaterColor = rgb(0.55, 0.78, 0.8), WaterTransparency = 0.8, WaterReflectance = 0.8 },
	Dwarves = { WaterColor = rgb(0.5, 0.7, 0.85), WaterTransparency = 0.75, WaterReflectance = 0.6 },
	Orcs = { WaterColor = rgb(0.1, 0.1, 0.11), WaterTransparency = 0.4, WaterReflectance = 0.5 },
}

-- Realm name for tints and looks: the four realms by name, everything else (hub, nil) is Humans.
function FxDefs.resolveRealm(realm: any): string
	if type(realm) == "string" and FxDefs.tints[realm] ~= nil then
		return realm
	end
	return FxDefs.DEFAULT_REALM
end

-- Scale of the maxDistance of one marker: sized categories use the preset, the others the budget.
function FxDefs.maxDistance(category: string, size: string): number
	local budget = FxDefs.budgets[category]
	if budget == nil then
		return 0
	end
	if category == "Fire" then
		local spec = FxDefs.fire[size] or FxDefs.fire[FxDefs.DEFAULT_SIZE]
		return spec.maxDistance
	elseif category == "Smoke" then
		local spec = FxDefs.smoke[size] or FxDefs.smoke[FxDefs.DEFAULT_SIZE]
		return spec.maxDistance
	end
	return budget.maxDistance
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function checkRgb(problems: { string }, where: string, value: any)
	if type(value) ~= "table" then
		table.insert(problems, where .. ": colour missing")
		return
	end
	for _, channel in ipairs({ "r", "g", "b" }) do
		local number = value[channel]
		if not finite(number) or number < 0 or number > 1 then
			table.insert(problems, where .. "." .. channel .. " must be a number in 0..1")
		end
	end
end

local function checkRange(problems: { string }, where: string, value: any)
	if type(value) ~= "table" or not finite(value.min) or not finite(value.max) or value.min > value.max then
		table.insert(problems, where .. ": range must have finite min <= max")
	end
end

local function checkKeys(problems: { string }, where: string, list: any, low: number, high: number)
	if type(list) ~= "table" or #list < 2 or #list > 20 then
		table.insert(problems, where .. ": needs 2..20 keys")
		return
	end
	local last = -1
	for index, key in ipairs(list) do
		if
			type(key) ~= "table"
			or not finite(key.time)
			or key.time < 0
			or key.time > 1
			or not finite(key.value)
			or key.value < low
			or key.value > high
		then
			table.insert(problems, where .. "[" .. index .. "] must be { time 0..1, finite value in range }")
			return
		end
		if key.time <= last then
			table.insert(problems, where .. ": key times must ascend")
			return
		end
		last = key.time
	end
	if list[1].time ~= 0 or list[#list].time ~= 1 then
		table.insert(problems, where .. ": first key time must be 0 and last 1")
	end
end

local function hasName(list: { string }, value: any): boolean
	return table.find(list, value) ~= nil
end

local function checkOptional(problems: { string }, where: string, spec: any)
	if spec.name ~= nil and (type(spec.name) ~= "string" or spec.name == "") then
		table.insert(problems, where .. ".name must be a non-empty string")
	end
	if spec.sizeKeys ~= nil then
		checkKeys(problems, where .. ".sizeKeys", spec.sizeKeys, 0, math.huge)
	end
	if spec.transparencyKeys ~= nil then
		checkKeys(problems, where .. ".transparencyKeys", spec.transparencyKeys, 0, 1)
	end
	for _, field in ipairs({ "brightness", "timeScale" }) do
		if spec[field] ~= nil and (not finite(spec[field]) or spec[field] < 0) then
			table.insert(problems, where .. "." .. field .. " must be a finite number >= 0")
		end
	end
	if spec.squash ~= nil and (not finite(spec.squash) or spec.squash < -1 or spec.squash > 1) then
		table.insert(problems, where .. ".squash must be in -1..1")
	end
	if
		spec.velocityInheritance ~= nil
		and (not finite(spec.velocityInheritance) or spec.velocityInheritance < 0)
	then
		table.insert(problems, where .. ".velocityInheritance must be a finite number >= 0")
	end
	if spec.offsetY ~= nil and not finite(spec.offsetY) then
		table.insert(problems, where .. ".offsetY must be finite")
	end
	if spec.lockedToPart ~= nil and type(spec.lockedToPart) ~= "boolean" then
		table.insert(problems, where .. ".lockedToPart must be a boolean")
	end
	if spec.rotation ~= nil then
		checkRange(problems, where .. ".rotation", spec.rotation)
	end
	if spec.orientation ~= nil and not hasName(FxDefs.ENUM_NAMES.orientation, spec.orientation) then
		table.insert(problems, where .. ".orientation is not a known enum name")
	end
	if spec.shapeStyle ~= nil and not hasName(FxDefs.ENUM_NAMES.shapeStyle, spec.shapeStyle) then
		table.insert(problems, where .. ".shapeStyle is not a known enum name")
	end
	if spec.flipbook ~= nil then
		local book = spec.flipbook
		if
			type(book) ~= "table"
			or not hasName(FxDefs.ENUM_NAMES.flipbookLayout, book.layout)
			or not hasName(FxDefs.ENUM_NAMES.flipbookMode, book.mode)
		then
			table.insert(problems, where .. ".flipbook needs a known layout and mode")
		else
			checkRange(problems, where .. ".flipbook.framerate", book.framerate)
			if type(book.framerate) == "table" and finite(book.framerate.min) and book.framerate.min < 0 then
				table.insert(problems, where .. ".flipbook.framerate must be >= 0")
			end
		end
	end
	if spec.volume ~= nil then
		local volume = spec.volume
		if
			type(volume) ~= "table"
			or not finite(volume.x)
			or not finite(volume.y)
			or not finite(volume.z)
			or volume.x <= 0
			or volume.y <= 0
			or volume.z <= 0
		then
			table.insert(problems, where .. ".volume must be { x, y, z } > 0")
		end
	end
end

local function checkEmitter(problems: { string }, where: string, spec: any)
	if type(spec) ~= "table" then
		table.insert(problems, where .. ": emitter missing")
		return
	end
	if type(spec.texture) ~= "string" or FxDefs.textures[spec.texture] == nil then
		table.insert(problems, where .. ": unknown texture key")
	end
	for _, field in ipairs({ "rate", "size0", "size1", "spread", "lightEmission", "lightInfluence" }) do
		if not finite(spec[field]) or spec[field] < 0 then
			table.insert(problems, where .. "." .. field .. " must be a finite number >= 0")
		end
	end
	for _, field in ipairs({ "transparency0", "transparency1" }) do
		if not finite(spec[field]) or spec[field] < 0 or spec[field] > 1 then
			table.insert(problems, where .. "." .. field .. " must be in 0..1")
		end
	end
	checkRange(problems, where .. ".lifetime", spec.lifetime)
	checkRange(problems, where .. ".speed", spec.speed)
	checkRgb(problems, where .. ".color0", spec.color0)
	checkRgb(problems, where .. ".color1", spec.color1)
	if
		type(spec.accel) ~= "table"
		or not finite(spec.accel.x)
		or not finite(spec.accel.y)
		or not finite(spec.accel.z)
	then
		table.insert(problems, where .. ".accel must be { x, y, z }")
	end
	checkOptional(problems, where, spec)
end

local function checkLight(problems: { string }, where: string, light: any)
	if type(light) ~= "table" then
		table.insert(problems, where .. ": light missing")
		return
	end
	if not finite(light.range) or light.range <= 0 or light.range > 60 then
		table.insert(problems, where .. ".range must be in (0, 60]")
	end
	if not finite(light.brightness) or light.brightness < 0 then
		table.insert(problems, where .. ".brightness must be >= 0")
	end
	if not finite(light.flicker) or light.flicker < 0 or light.flicker >= 1 then
		table.insert(problems, where .. ".flicker must be in 0..1")
	end
	checkRgb(problems, where .. ".color", light.color)
end

-- Returns a list of problems (empty when the data is valid). `defs` defaults to this module, so a test can
-- validate a mutated clone.
function FxDefs.validate(defs: any?): { string }
	local d: any = defs or FxDefs
	local problems: { string } = {}
	for key, value in pairs(d.textures) do
		if type(value) ~= "string" or value == "" then
			table.insert(problems, "textures." .. tostring(key) .. " must be a non-empty string")
		end
	end
	for key, value in pairs(d.sounds) do
		if type(value) ~= "string" then
			table.insert(problems, "sounds." .. tostring(key) .. " must be a string (empty = none)")
		end
	end
	for _, category in ipairs(FxDefs.CATEGORIES) do
		local budget = d.budgets[category]
		if
			type(budget) ~= "table"
			or not finite(budget.maxActive)
			or budget.maxActive < 1
			or not finite(budget.maxDistance)
			or budget.maxDistance <= 0
			or not finite(budget.hysteresis)
			or budget.hysteresis < 0
		then
			table.insert(problems, "budgets." .. category .. " is invalid")
		end
	end
	for _, size in ipairs(FxDefs.SIZES) do
		local fire = d.fire[size]
		if fire == nil then
			table.insert(problems, "fire." .. size .. " missing")
		else
			if type(fire.layers) ~= "table" or #fire.layers < 1 or #fire.layers > 8 then
				table.insert(problems, "fire." .. size .. ".layers needs 1..8 emitters")
			else
				for index, layerSpec in ipairs(fire.layers) do
					checkEmitter(problems, "fire." .. size .. ".layers[" .. index .. "]", layerSpec)
				end
			end
			if type(fire.fallback) ~= "table" then
				table.insert(problems, "fire." .. size .. ".fallback missing")
			else
				checkEmitter(problems, "fire." .. size .. ".fallback.flames", fire.fallback.flames)
				checkEmitter(problems, "fire." .. size .. ".fallback.embers", fire.fallback.embers)
				checkEmitter(problems, "fire." .. size .. ".fallback.smoke", fire.fallback.smoke)
			end
			checkLight(problems, "fire." .. size .. ".light", fire.light)
			if not finite(fire.maxDistance) or fire.maxDistance <= 0 then
				table.insert(problems, "fire." .. size .. ".maxDistance must be > 0")
			end
		end
		local smokeSpec = d.smoke[size]
		if smokeSpec == nil then
			table.insert(problems, "smoke." .. size .. " missing")
		else
			checkEmitter(problems, "smoke." .. size .. ".smoke", smokeSpec.smoke)
			if not finite(smokeSpec.maxDistance) or smokeSpec.maxDistance <= 0 then
				table.insert(problems, "smoke." .. size .. ".maxDistance must be > 0")
			end
		end
	end
	for name, flow in pairs(d.flow) do
		local where = "flow." .. tostring(name)
		if flow.kind ~= "water" and flow.kind ~= "lava" then
			table.insert(problems, where .. ".kind must be water or lava")
		end
		if type(flow.layers) ~= "table" or #flow.layers == 0 then
			table.insert(problems, where .. " needs at least one layer")
		else
			for index, entry in ipairs(flow.layers) do
				local at = where .. ".layers[" .. index .. "]"
				if d.textures[entry.texture] == nil then
					table.insert(problems, at .. ": unknown texture key")
				end
				local roles = if flow.kind == "water"
					then { shallow = true, deep = true, foam = true }
					else { core = true, edge = true, glow = true }
				if roles[entry.role] ~= true then
					table.insert(
						problems,
						at .. ": role " .. tostring(entry.role) .. " does not fit " .. tostring(flow.kind)
					)
				end
				for _, field in ipairs({
					"textureSpeed",
					"textureLength",
					"widthScale",
					"lightEmission",
					"lightInfluence",
				}) do
					if not finite(entry[field]) then
						table.insert(problems, at .. "." .. field .. " must be finite")
					end
				end
				if finite(entry.textureLength) and entry.textureLength <= 0 then
					table.insert(problems, at .. ".textureLength must be > 0")
				end
				if not finite(entry.transparency) or entry.transparency < 0 or entry.transparency > 1 then
					table.insert(problems, at .. ".transparency must be in 0..1")
				end
			end
		end
		for _, emitter in ipairs({ "foam", "mist", "splash", "embers", "smoke" }) do
			if flow[emitter] ~= nil then
				checkEmitter(problems, where .. "." .. emitter, flow[emitter])
			end
		end
		if flow.glow ~= nil then
			checkLight(problems, where .. ".glow", flow.glow)
		end
	end
	for _, realm in ipairs(FxDefs.REALMS) do
		local tint = d.tints[realm]
		if tint == nil then
			table.insert(problems, "tints." .. realm .. " missing")
		else
			for _, role in ipairs({ "shallow", "deep", "foam" }) do
				checkRgb(problems, "tints." .. realm .. ".water." .. role, tint.water[role])
			end
			for _, role in ipairs({ "core", "edge", "glow" }) do
				checkRgb(problems, "tints." .. realm .. ".lava." .. role, tint.lava[role])
			end
		end
		local look = d.underwater[realm]
		if look == nil then
			table.insert(problems, "underwater." .. realm .. " missing")
		else
			checkRgb(problems, "underwater." .. realm .. ".tint", look.tint)
			checkRgb(problems, "underwater." .. realm .. ".atmosphereColor", look.atmosphereColor)
			checkRgb(problems, "underwater." .. realm .. ".atmosphereDecay", look.atmosphereDecay)
			for _, field in ipairs({ "saturation", "brightness", "contrast", "blur" }) do
				if not finite(look[field]) then
					table.insert(problems, "underwater." .. realm .. "." .. field .. " must be finite")
				end
			end
			for _, field in ipairs({ "Density", "Haze", "Glare" }) do
				if not finite(look.fog[field]) or look.fog[field] < 0 or look.fog[field] > 10 then
					table.insert(problems, "underwater." .. realm .. ".fog." .. field .. " must be in 0..10")
				end
			end
		end
		if d.terrainWater[realm] == nil then
			table.insert(problems, "terrainWater." .. realm .. " missing")
		end
	end
	if d.beamWidthAxis ~= "X" and d.beamWidthAxis ~= "Y" and d.beamWidthAxis ~= "Z" then
		table.insert(problems, "beamWidthAxis must be X, Y or Z")
	end
	local params = d.underwaterParams
	if
		type(params) ~= "table"
		or not finite(params.checkInterval)
		or params.checkInterval <= 0
		or not finite(params.fadeIn)
		or params.fadeIn <= 0
		or not finite(params.fadeOut)
		or params.fadeOut <= 0
		or params.resolution ~= 4
	then
		table.insert(problems, "underwaterParams invalid (resolution must be 4)")
	end
	return problems
end

return FxDefs
