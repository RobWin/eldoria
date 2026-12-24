--!strict
-- Spell visuals of the mage staff (charge, projectile, impact, aura): pure data plus validation. No requires, no
-- engine globals, loadable under Lune. Colours are { r, g, b } in 0..1. Only built-in rbxasset://textures/particles/
-- sprites are used, no asset ids. Presentation only: no damage, hit detection, mana, cooldown or remote lives here;
-- the server never reads this module. See docs/FX-KIT.md (section "Spell visuals").
-- Effect specs are generated per element from one palette, so the six elements stay consistent.

export type Rgb = { r: number, g: number, b: number }
export type Range = { min: number, max: number }
export type Vec = { x: number, y: number, z: number }
export type EmitterSpec = {
	texture: string, -- key into SpellFxDefs.textures
	rate: number, -- per second at the reference size; 0 for burst-only emitters
	burst: number?, -- particles emitted once when the effect starts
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
	shape: string?, -- nil (point) | "Sphere" | "Disc"
	shapeStyle: string?, -- "Volume" | "Surface"
	inward: boolean?, -- Sphere only: particles start on the shell and move to the centre
	rateScaling: string?, -- aura only: "none" | "radius" | "area"
	sizeScalesWithRadius: boolean?, -- aura only
	orientation: string?, -- nil (FacingCamera) | "VelocityParallel" (stretched sparks)
	squash: number?, -- ParticleEmitter.Squash, used with VelocityParallel
}
export type OrbSpec = { size0: number, size1: number, grow: number, pulse: number, color: Rgb } -- neon core ball
export type LightSpec = { range: number, brightness: number, color: Rgb, flicker: number }
export type TrailSpec = {
	width: number,
	lifetime: number,
	transparency0: number,
	transparency1: number,
	color0: Rgb,
	color1: Rgb,
	lightEmission: number,
}
export type Budget = {
	maxActive: number,
	maxDistance: number, -- not created beyond this camera distance
	hysteresis: number, -- a running effect is kept visible until maxDistance + hysteresis
	maxDuration: number, -- hard expiry in seconds (projectile: flight time is bounded by flight.maxTime instead)
	fade: number, -- seconds an effect lingers after stop/expiry so particles and trails die out
}

local SpellFxDefs = {}

SpellFxDefs.FOLDER_NAME = "EldoriaSpellFxLocal" -- the folder of SpellFx; NOT the EldoriaFx kit folder
SpellFxDefs.DEFAULT_ELEMENT = "arcane"
SpellFxDefs.ELEMENTS = table.freeze({ "arcane", "fire", "frost", "nature", "moon", "storm" })
SpellFxDefs.KINDS = table.freeze({ "charge", "projectile", "impact", "aura" })
SpellFxDefs.TIP_ATTACHMENT = "SpellTip"
SpellFxDefs.TIP_PARTS = table.freeze({ "Blade", "Handle" }) -- searched in this order when no attachment exists

-- Built-in sprites only (same files as FxDefs.textures; no new asset ids).
SpellFxDefs.textures = {
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	flame = "rbxasset://textures/particles/fire_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
} :: { [string]: string }

-- Reduced motion (GuiService.ReducedMotionEnabled): fewer particles, smaller bursts, no light pulse, short trail.
SpellFxDefs.reducedMotion = { rateScale = 0.4, burstScale = 0.5, pulseScale = 0, trailScale = 0.5 }

SpellFxDefs.budgets = {
	charge = { maxActive = 2, maxDistance = 160, hysteresis = 15, maxDuration = 3, fade = 1.4 },
	projectile = { maxActive = 8, maxDistance = 220, hysteresis = 20, maxDuration = 6, fade = 0.8 },
	impact = { maxActive = 10, maxDistance = 200, hysteresis = 20, maxDuration = 1.6, fade = 1.2 },
	aura = { maxActive = 3, maxDistance = 150, hysteresis = 15, maxDuration = 5, fade = 2.4 },
} :: { [string]: Budget }

-- Projectile flight: straight line at constant speed. A target beyond maxRange is pulled back to maxRange.
SpellFxDefs.flight = { speed = 60, maxRange = 150, minTime = 0.05, maxTime = 4 }
-- Effects that were evicted from the budget but still owe an arrival (a projectile onArrive) keep only their timing
-- ("virtual"); at most this many exist at once, the oldest one arrives early when the cap is exceeded.
SpellFxDefs.virtualCap = 16
-- Active upper bound (rate * longest life + bursts) of all legacy effects together; SpellFxCore scales a new one to fit.
SpellFxDefs.maxLegacyParticles = 1500
-- Aura radius in studs (the ring sits on the radius); refRadius is the size the emitter rates are written for.
SpellFxDefs.area = { defaultRadius = 8, minRadius = 2, maxRadius = 30, refRadius = 8 }

local function rgb(r: number, g: number, b: number): Rgb
	return { r = r, g = g, b = b }
end
local function range(min: number, max: number): Range
	return { min = min, max = max }
end
local function vec(x: number, y: number, z: number): Vec
	return { x = x, y = y, z = z }
end

-- Palette roles: core (white-hot centre), glow (main body), accent (sparks), deep (dying edge).
SpellFxDefs.elements = (
	{
		arcane = {
			core = rgb(0.9, 0.78, 1.0),
			glow = rgb(0.55, 0.3, 0.98),
			accent = rgb(0.45, 0.85, 1.0),
			deep = rgb(0.2, 0.08, 0.5),
		},
		fire = {
			core = rgb(1.0, 0.92, 0.6),
			glow = rgb(1.0, 0.45, 0.1),
			accent = rgb(1.0, 0.72, 0.22),
			deep = rgb(0.5, 0.1, 0.02),
		},
		frost = {
			core = rgb(0.94, 0.99, 1.0),
			glow = rgb(0.38, 0.72, 1.0),
			accent = rgb(0.72, 0.95, 1.0),
			deep = rgb(0.1, 0.25, 0.6),
		},
		nature = {
			core = rgb(0.88, 1.0, 0.65),
			glow = rgb(0.3, 0.86, 0.32),
			accent = rgb(0.78, 0.95, 0.35),
			deep = rgb(0.08, 0.32, 0.12),
		},
		-- Silver-lavender moonlight with a pale gold accent; kept soft so it never glares at dusk.
		moon = {
			core = rgb(0.97, 0.97, 1.0),
			glow = rgb(0.74, 0.8, 0.96),
			accent = rgb(0.96, 0.92, 0.72),
			deep = rgb(0.22, 0.25, 0.48),
		},
		-- Electric yellow with cyan-white sparks.
		storm = {
			core = rgb(1.0, 1.0, 0.88),
			glow = rgb(0.96, 0.86, 0.28),
			accent = rgb(0.66, 0.94, 1.0),
			deep = rgb(0.3, 0.26, 0.55),
		},
	} :: any
) :: { [string]: { [string]: Rgb } }

-- Emitter with defaults; o overrides. Every field of EmitterSpec is filled so validate() can check it.
local function em(o: any): EmitterSpec
	return {
		texture = o.texture,
		rate = o.rate or 0,
		burst = o.burst,
		lifetime = o.lifetime,
		speed = o.speed or range(0, 0),
		spread = o.spread or 0,
		size0 = o.size0,
		size1 = o.size1,
		transparency0 = o.transparency0 or 0.2,
		transparency1 = o.transparency1 or 1,
		color0 = o.color0,
		color1 = o.color1,
		lightEmission = o.lightEmission or 1,
		lightInfluence = 0,
		accel = o.accel or vec(0, 0, 0),
		rotSpeed = o.rotSpeed,
		shape = o.shape,
		shapeStyle = o.shapeStyle,
		inward = o.inward,
		rateScaling = o.rateScaling,
		sizeScalesWithRadius = o.sizeScalesWithRadius,
		orientation = o.orientation,
		squash = o.squash,
	}
end

local function buildCharge(p: { [string]: Rgb }): any
	return {
		shapeSize = 3.2, -- studs: the sphere the motes gather from
		-- Neon core ball: grows from size0 to size1 over `grow` seconds, then flickers by `pulse` (fraction).
		orb = { size0 = 0.3, size1 = 0.85, grow = 1.2, pulse = 0.22, color = p.glow },
		-- A few neon motes circling the core: radius studs, speed rad/s, size studs.
		orbit = { count = 3, radius = 1.6, speed = 4.5, size = 0.22, color = p.glow },
		motes = em({
			texture = "sparkle",
			rate = 38,
			lifetime = range(0.45, 0.75),
			speed = range(2.5, 4.5),
			size0 = 0.24,
			size1 = 0.04,
			transparency0 = 0,
			color0 = p.accent,
			color1 = p.core,
			shape = "Sphere",
			shapeStyle = "Surface",
			inward = true,
		}),
		core = em({
			texture = "sparkle",
			rate = 9,
			lifetime = range(0.35, 0.55),
			size0 = 0.8,
			size1 = 1.7,
			transparency0 = 0.25,
			color0 = p.core,
			color1 = p.glow,
			rotSpeed = range(-90, 90),
		}),
		halo = em({
			texture = "smoke",
			rate = 6,
			lifetime = range(0.7, 1.0),
			size0 = 1.1,
			size1 = 2.7,
			transparency0 = 0.62,
			color0 = p.glow,
			color1 = p.deep,
			lightEmission = 1,
		}),
		wisps = em({
			texture = "sparkle",
			rate = 10,
			lifetime = range(0.8, 1.3),
			speed = range(0.8, 2),
			spread = 180,
			size0 = 0.13,
			size1 = 0.02,
			transparency0 = 0,
			color0 = p.core,
			color1 = p.accent,
			accel = vec(0, 1.4, 0),
		}),
		light = { range = 14, brightness = 3.6, color = p.glow, flicker = 0.3 },
	}
end

local function buildProjectile(p: { [string]: Rgb }): any
	return {
		headSize = 0.8,
		orb = { size0 = 0.8, size1 = 0.8, grow = 0.01, pulse = 0.14, color = p.glow }, -- neon ball at the head
		core = em({
			texture = "sparkle",
			rate = 42,
			lifetime = range(0.18, 0.28),
			size0 = 1.0,
			size1 = 0.35,
			transparency0 = 0.1,
			color0 = p.core,
			color1 = p.glow,
			rotSpeed = range(-120, 120),
		}),
		glow = em({
			texture = "smoke",
			rate = 20,
			lifetime = range(0.25, 0.4),
			size0 = 2.0,
			size1 = 0.7,
			transparency0 = 0.5,
			color0 = p.glow,
			color1 = p.deep,
		}),
		sparks = em({
			texture = "sparkle",
			rate = 34,
			lifetime = range(0.4, 0.75),
			speed = range(2, 5),
			spread = 180,
			size0 = 0.17,
			size1 = 0.02,
			transparency0 = 0,
			color0 = p.accent,
			color1 = p.deep,
			accel = vec(0, -3, 0),
		}),
		trailOuter = {
			width = 1.1,
			lifetime = 0.45,
			transparency0 = 0.2,
			transparency1 = 1,
			color0 = p.glow,
			color1 = p.deep,
			lightEmission = 1,
		},
		trailInner = {
			width = 0.45,
			lifetime = 0.28,
			transparency0 = 0,
			transparency1 = 1,
			color0 = p.core,
			color1 = p.accent,
			lightEmission = 1,
		},
		light = { range = 14, brightness = 2.3, color = p.glow, flicker = 0.15 },
	}
end

local function buildImpact(p: { [string]: Rgb }): any
	return {
		lightFade = 0.5, -- seconds the flash light takes to go out; the sphere and the ring must end before it
		-- Neon sphere that expands from size0 to size1 and fades out in `life` seconds.
		flashSphere = { size0 = 0.5, size1 = 4.5, life = 0.2, transparency0 = 0.45, color = p.glow },
		-- Flat expanding ring of beams: radius0 -> radius1 in `life` seconds, fading out.
		ring = { radius0 = 0.6, radius1 = 8.5, life = 0.45, width = 0.5, color0 = p.core, color1 = p.glow },
		sparks = em({
			texture = "sparkle",
			burst = 28,
			lifetime = range(0.22, 0.5),
			speed = range(24, 42),
			spread = 180,
			size0 = 0.9,
			size1 = 0.15,
			transparency0 = 0,
			color0 = p.core,
			color1 = p.accent,
			accel = vec(0, -14, 0),
			orientation = "VelocityParallel",
			squash = 1.2,
		}),
		flash = em({
			texture = "sparkle",
			burst = 5,
			lifetime = range(0.15, 0.28),
			size0 = 3.2,
			size1 = 5.5,
			transparency0 = 0.1,
			color0 = p.core,
			color1 = p.glow,
			rotSpeed = range(-60, 60),
		}),
		burst = em({
			texture = "sparkle",
			burst = 30,
			lifetime = range(0.4, 0.85),
			speed = range(8, 19),
			spread = 180,
			size0 = 0.34,
			size1 = 0.03,
			transparency0 = 0,
			color0 = p.accent,
			color1 = p.deep,
			accel = vec(0, -12, 0),
		}),
		puff = em({
			texture = "smoke",
			burst = 10,
			lifetime = range(0.6, 1.0),
			speed = range(3, 7),
			spread = 180,
			size0 = 1.2,
			size1 = 3.6,
			transparency0 = 0.5,
			color0 = p.glow,
			color1 = p.deep,
			lightEmission = 0.6,
			rotSpeed = range(-40, 40),
		}),
		shock = em({
			texture = "sparkle",
			burst = 22,
			lifetime = range(0.3, 0.5),
			speed = range(11, 16),
			size0 = 0.4,
			size1 = 0.05,
			transparency0 = 0,
			color0 = p.core,
			color1 = p.glow,
			shape = "Disc",
			shapeStyle = "Surface",
		}),
		light = { range = 24, brightness = 2.2, color = p.glow, flicker = 0 },
	}
end

local function buildAura(p: { [string]: Rgb }): any
	return {
		-- Ground rings built from Beams (flat, no camera facing). radius is a factor of the aura radius; speed is rad/s
		-- (negative = counter-clockwise); the inner ring turns the other way.
		rings = {
			outer = {
				radius = 1,
				width = 0.4,
				speed = 0.45,
				transparency = 0.05,
				color0 = p.accent,
				color1 = p.glow,
			},
			inner = {
				radius = 0.66,
				width = 0.26,
				speed = -0.8,
				transparency = 0.15,
				color0 = p.core,
				color1 = p.accent,
			},
		},
		ring = em({
			texture = "sparkle",
			rate = 56,
			lifetime = range(0.8, 1.2),
			speed = range(0.2, 0.6),
			size0 = 0.4,
			size1 = 0.05,
			transparency0 = 0,
			color0 = p.accent,
			color1 = p.glow,
			accel = vec(0, 0.9, 0),
			shape = "Disc",
			shapeStyle = "Surface",
			rateScaling = "radius",
		}),
		motes = em({
			texture = "sparkle",
			rate = 36,
			lifetime = range(1.4, 2.2),
			speed = range(2, 4),
			spread = 8,
			size0 = 0.3,
			size1 = 0.04,
			transparency0 = 0,
			color0 = p.core,
			color1 = p.accent,
			accel = vec(0, 1, 0),
			shape = "Disc",
			shapeStyle = "Volume",
			rateScaling = "area",
		}),
		ground = em({
			texture = "smoke",
			rate = 5,
			lifetime = range(1.5, 2.2),
			size0 = 3.5,
			size1 = 7,
			transparency0 = 0.72,
			color0 = p.glow,
			color1 = p.deep,
			shape = "Disc",
			shapeStyle = "Volume",
			rateScaling = "area",
			sizeScalesWithRadius = true,
		}),
		light = { range = 18, brightness = 2.4, color = p.glow, flicker = 0.2 },
	}
end

-- effects[element][kind]
SpellFxDefs.effects = (function(): { [string]: { [string]: any } }
	local all: { [string]: { [string]: any } } = {}
	for _, element in ipairs(SpellFxDefs.ELEMENTS) do
		local palette = SpellFxDefs.elements[element]
		all[element] = {
			charge = buildCharge(palette),
			projectile = buildProjectile(palette),
			impact = buildImpact(palette),
			aura = buildAura(palette),
		}
	end
	return all
end)()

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

local function checkEmitter(problems: { string }, where: string, spec: any, textures: any)
	if type(spec) ~= "table" then
		table.insert(problems, where .. ": emitter missing")
		return
	end
	if type(spec.texture) ~= "string" or textures[spec.texture] == nil then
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
	if spec.burst ~= nil and (not finite(spec.burst) or spec.burst < 0 or spec.burst > 100) then
		table.insert(problems, where .. ".burst must be in 0..100")
	end
	if (spec.rate or 0) == 0 and (spec.burst or 0) == 0 then
		table.insert(problems, where .. " emits nothing (rate and burst are 0)")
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
	if spec.shape ~= nil and spec.shape ~= "Sphere" and spec.shape ~= "Disc" then
		table.insert(problems, where .. ".shape must be Sphere or Disc")
	end
	if spec.shapeStyle ~= nil and spec.shapeStyle ~= "Volume" and spec.shapeStyle ~= "Surface" then
		table.insert(problems, where .. ".shapeStyle must be Volume or Surface")
	end
	if
		spec.orientation ~= nil
		and spec.orientation ~= "FacingCamera"
		and spec.orientation ~= "VelocityParallel"
	then
		table.insert(problems, where .. ".orientation must be FacingCamera or VelocityParallel")
	end
	if spec.squash ~= nil and (not finite(spec.squash) or spec.squash < -4 or spec.squash > 4) then
		table.insert(problems, where .. ".squash must be a finite number in -4..4")
	end
	if spec.inward ~= nil and spec.shape ~= "Sphere" then
		table.insert(problems, where .. ".inward needs shape Sphere")
	end
	local scaling = spec.rateScaling
	if scaling ~= nil and scaling ~= "none" and scaling ~= "radius" and scaling ~= "area" then
		table.insert(problems, where .. ".rateScaling must be none, radius or area")
	end
end

local function checkLight(problems: { string }, where: string, light: any)
	if type(light) ~= "table" then
		table.insert(problems, where .. ": light missing")
		return
	end
	if not finite(light.range) or light.range <= 0 or light.range > 40 then
		table.insert(problems, where .. ".range must be in (0, 40]")
	end
	if not finite(light.brightness) or light.brightness < 0 or light.brightness > 6 then
		table.insert(problems, where .. ".brightness must be in 0..6")
	end
	if not finite(light.flicker) or light.flicker < 0 or light.flicker >= 1 then
		table.insert(problems, where .. ".flicker must be in 0..1")
	end
	checkRgb(problems, where .. ".color", light.color)
end

local function checkNumbers(
	problems: { string },
	where: string,
	spec: any,
	fields: { string },
	min: number,
	max: number
)
	if type(spec) ~= "table" then
		table.insert(problems, where .. ": missing")
		return
	end
	for _, field in ipairs(fields) do
		local value = spec[field]
		if not finite(value) or value < min or value > max then
			table.insert(
				problems,
				where .. "." .. field .. " must be a finite number in " .. min .. ".." .. max
			)
		end
	end
end

local function checkColours(problems: { string }, where: string, spec: any, fields: { string })
	if type(spec) == "table" then
		for _, field in ipairs(fields) do
			checkRgb(problems, where .. "." .. field, spec[field])
		end
	end
end

local function checkTrail(problems: { string }, where: string, trail: any)
	if type(trail) ~= "table" then
		table.insert(problems, where .. ": trail missing")
		return
	end
	if not finite(trail.width) or trail.width <= 0 or trail.width > 4 then
		table.insert(problems, where .. ".width must be in (0, 4]")
	end
	if not finite(trail.lifetime) or trail.lifetime <= 0 or trail.lifetime > 2 then
		table.insert(problems, where .. ".lifetime must be in (0, 2]")
	end
	for _, field in ipairs({ "transparency0", "transparency1", "lightEmission" }) do
		if not finite(trail[field]) or trail[field] < 0 or trail[field] > 1 then
			table.insert(problems, where .. "." .. field .. " must be in 0..1")
		end
	end
	checkRgb(problems, where .. ".color0", trail.color0)
	checkRgb(problems, where .. ".color1", trail.color1)
end

-- Longest particle or trail lifetime of one effect spec: the fade time must cover it.
local function longestLife(effect: any): number
	local longest = 0
	if type(effect) ~= "table" then
		return 0
	end
	for _, item in pairs(effect) do
		if type(item) == "table" then
			if type(item.lifetime) == "table" and finite(item.lifetime.max) then
				longest = math.max(longest, item.lifetime.max)
			elseif finite(item.lifetime) then
				longest = math.max(longest, item.lifetime)
			end
		end
	end
	return longest
end

-- Returns a list of problems (empty when valid). `defs` defaults to this module, so a test can validate a clone.
function SpellFxDefs.validate(defs: any?): { string }
	local d: any = defs or SpellFxDefs
	local problems: { string } = {}
	for key, value in pairs(d.textures) do
		if type(value) ~= "string" or string.find(value, "rbxasset://textures/particles/", 1, true) ~= 1 then
			table.insert(
				problems,
				"textures." .. tostring(key) .. " must be a built-in rbxasset://textures/particles/ sprite"
			)
		end
	end
	if type(d.DEFAULT_ELEMENT) ~= "string" or d.elements[d.DEFAULT_ELEMENT] == nil then
		table.insert(problems, "DEFAULT_ELEMENT must name an element")
	end
	for _, kind in ipairs(SpellFxDefs.KINDS) do
		local budget = d.budgets[kind]
		if
			type(budget) ~= "table"
			or not finite(budget.maxActive)
			or budget.maxActive < 1
			or not finite(budget.maxDistance)
			or budget.maxDistance <= 0
			or not finite(budget.hysteresis)
			or budget.hysteresis < 0
			or not finite(budget.maxDuration)
			or budget.maxDuration <= 0
			or not finite(budget.fade)
			or budget.fade <= 0
		then
			table.insert(problems, "budgets." .. kind .. " is invalid")
		end
	end
	local flight = d.flight
	if
		type(flight) ~= "table"
		or not finite(flight.speed)
		or flight.speed <= 0
		or not finite(flight.maxRange)
		or flight.maxRange <= 0
		or not finite(flight.minTime)
		or flight.minTime <= 0
		or not finite(flight.maxTime)
		or flight.maxTime < flight.minTime
	then
		table.insert(problems, "flight is invalid")
	elseif flight.maxRange / flight.speed > flight.maxTime then
		table.insert(problems, "flight.maxRange / flight.speed exceeds flight.maxTime")
	end
	local area = d.area
	if
		type(area) ~= "table"
		or not finite(area.minRadius)
		or area.minRadius <= 0
		or not finite(area.maxRadius)
		or area.maxRadius < area.minRadius
		or not finite(area.defaultRadius)
		or area.defaultRadius < area.minRadius
		or area.defaultRadius > area.maxRadius
		or not finite(area.refRadius)
		or area.refRadius <= 0
	then
		table.insert(problems, "area is invalid")
	end
	if not finite(d.maxLegacyParticles) or d.maxLegacyParticles < 1 or d.maxLegacyParticles > 5000 then
		table.insert(problems, "maxLegacyParticles must be in 1..5000")
	end
	if not finite(d.virtualCap) or d.virtualCap < 1 or d.virtualCap > 64 then
		table.insert(problems, "virtualCap must be in 1..64")
	end
	local reduced = d.reducedMotion
	if
		type(reduced) ~= "table"
		or not finite(reduced.rateScale)
		or reduced.rateScale <= 0
		or reduced.rateScale > 1
		or not finite(reduced.burstScale)
		or reduced.burstScale <= 0
		or reduced.burstScale > 1
		or not finite(reduced.pulseScale)
		or reduced.pulseScale < 0
		or reduced.pulseScale > 1
		or not finite(reduced.trailScale)
		or reduced.trailScale <= 0
		or reduced.trailScale > 1
	then
		table.insert(problems, "reducedMotion is invalid")
	end
	for _, element in ipairs(SpellFxDefs.ELEMENTS) do
		local palette = d.elements[element]
		if type(palette) ~= "table" then
			table.insert(problems, "elements." .. element .. " missing")
		else
			for _, role in ipairs({ "core", "glow", "accent", "deep" }) do
				checkRgb(problems, "elements." .. element .. "." .. role, palette[role])
			end
		end
		local set = d.effects[element]
		if type(set) ~= "table" then
			table.insert(problems, "effects." .. element .. " missing")
		else
			for _, kind in ipairs(SpellFxDefs.KINDS) do
				if type(set[kind]) ~= "table" then
					table.insert(problems, "effects." .. element .. "." .. kind .. " missing")
				end
			end
			local at = "effects." .. element
			local charge, projectile, impact, aura = set.charge, set.projectile, set.impact, set.aura
			for _, kind in ipairs(SpellFxDefs.KINDS) do
				local longest = longestLife(set[kind])
				local budget = d.budgets[kind]
				if type(budget) == "table" and finite(budget.fade) and budget.fade < longest then
					table.insert(
						problems,
						"budgets." .. kind .. ".fade must cover the longest particle/trail lifetime"
					)
				end
			end
			if charge ~= nil then
				for _, name in ipairs({ "motes", "core", "halo", "wisps" }) do
					checkEmitter(problems, at .. ".charge." .. name, charge[name], d.textures)
				end
				checkLight(problems, at .. ".charge.light", charge.light)
				checkNumbers(problems, at .. ".charge.orb", charge.orb, { "size0", "size1" }, 0.05, 12)
				checkNumbers(problems, at .. ".charge.orb", charge.orb, { "grow" }, 0.01, 5)
				checkNumbers(problems, at .. ".charge.orb", charge.orb, { "pulse" }, 0, 0.9)
				checkColours(problems, at .. ".charge.orb", charge.orb, { "color" })
				checkNumbers(problems, at .. ".charge.orbit", charge.orbit, { "count" }, 0, 6)
				checkNumbers(
					problems,
					at .. ".charge.orbit",
					charge.orbit,
					{ "radius", "speed", "size" },
					0.05,
					12
				)
				checkColours(problems, at .. ".charge.orbit", charge.orbit, { "color" })
				if not finite(charge.shapeSize) or charge.shapeSize <= 0 then
					table.insert(problems, at .. ".charge.shapeSize must be > 0")
				end
			end
			if projectile ~= nil then
				for _, name in ipairs({ "core", "glow", "sparks" }) do
					checkEmitter(problems, at .. ".projectile." .. name, projectile[name], d.textures)
				end
				checkTrail(problems, at .. ".projectile.trailOuter", projectile.trailOuter)
				checkTrail(problems, at .. ".projectile.trailInner", projectile.trailInner)
				checkLight(problems, at .. ".projectile.light", projectile.light)
				checkNumbers(
					problems,
					at .. ".projectile.orb",
					projectile.orb,
					{ "size0", "size1" },
					0.05,
					12
				)
				checkNumbers(problems, at .. ".projectile.orb", projectile.orb, { "grow" }, 0.01, 5)
				checkNumbers(problems, at .. ".projectile.orb", projectile.orb, { "pulse" }, 0, 0.9)
				checkColours(problems, at .. ".projectile.orb", projectile.orb, { "color" })
				if not finite(projectile.headSize) or projectile.headSize <= 0 then
					table.insert(problems, at .. ".projectile.headSize must be > 0")
				end
			end
			if impact ~= nil then
				for _, name in ipairs({ "flash", "burst", "puff", "shock", "sparks" }) do
					checkEmitter(problems, at .. ".impact." .. name, impact[name], d.textures)
					if type(impact[name]) == "table" and (impact[name].burst or 0) <= 0 then
						table.insert(problems, at .. ".impact." .. name .. " must be a burst emitter")
					end
				end
				checkLight(problems, at .. ".impact.light", impact.light)
				if not finite(impact.lightFade) or impact.lightFade <= 0 then
					table.insert(problems, at .. ".impact.lightFade must be > 0")
				end
				local fadeLimit = if finite(impact.lightFade) then impact.lightFade else 0
				checkNumbers(
					problems,
					at .. ".impact.flashSphere",
					impact.flashSphere,
					{ "size0", "size1" },
					0.05,
					14
				)
				checkNumbers(
					problems,
					at .. ".impact.flashSphere",
					impact.flashSphere,
					{ "transparency0" },
					0,
					1
				)
				checkNumbers(
					problems,
					at .. ".impact.flashSphere",
					impact.flashSphere,
					{ "life" },
					0.01,
					fadeLimit
				)
				checkColours(problems, at .. ".impact.flashSphere", impact.flashSphere, { "color" })
				checkNumbers(
					problems,
					at .. ".impact.ring",
					impact.ring,
					{ "radius0", "radius1", "width" },
					0.05,
					30
				)
				checkNumbers(problems, at .. ".impact.ring", impact.ring, { "life" }, 0.01, fadeLimit)
				checkColours(problems, at .. ".impact.ring", impact.ring, { "color0", "color1" })
			end
			if aura ~= nil then
				for _, name in ipairs({ "ring", "motes", "ground" }) do
					checkEmitter(problems, at .. ".aura." .. name, aura[name], d.textures)
				end
				checkLight(problems, at .. ".aura.light", aura.light)
				for _, name in ipairs({ "outer", "inner" }) do
					local ring = if type(aura.rings) == "table" then aura.rings[name] else nil
					local where = at .. ".aura.rings." .. name
					checkNumbers(problems, where, ring, { "radius", "width" }, 0.05, 2)
					checkNumbers(problems, where, ring, { "speed" }, -6, 6)
					checkNumbers(problems, where, ring, { "transparency" }, 0, 1)
					checkColours(problems, where, ring, { "color0", "color1" })
				end
			end
		end
	end
	return problems
end

return SpellFxDefs
