--!strict
-- Data of the light_thread, dew_blessing, silver_pool and grove_bloom visuals (client presentation only): emitter specs,
-- lights, the colour pulse, caps and validation. Pure data: no requires, no engine globals, loadable under Lune. The emitter
-- data helpers, the sprite map (textures), the engine-texture allowlist and the per-emitter checks are the ones of
-- SpellEmberDefs and are handed in as `ember` (nothing is copied). VISUAL ONLY: no heal amount, targeting or range rule.
-- The heals never shake the camera. See docs/FX-KIT.md ("Heal rigs").

export type Rgb = { r: number, g: number, b: number }

local HealDefs = {}

HealDefs.KINDS = table.freeze({ "thread", "dew", "pool", "bloom" })
HealDefs.IDS = table.freeze({
	thread = "light_thread",
	dew = "dew_blessing",
	pool = "silver_pool",
	bloom = "grove_bloom",
})

-- Hard caps per cast (tests count the real instances; every particle cap stays below 62 x budget cost: 186, 186, 248, 310).
-- bloom is counted for the largest number of allies (SpellCatalog.limits.maxTargets).
HealDefs.limits = {
	thread = { maxParticles = 170, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.9, maxParts = 40 },
	dew = { maxParticles = 170, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.9, maxParts = 48 },
	pool = { maxParticles = 230, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.9, maxParts = 64 },
	bloom = { maxParticles = 290, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.9, maxParts = 130 },
}

-- Seconds after the formation moment (used by the rig; every value stays within maxEnd).
HealDefs.timeline = {
	thread = { ring = 0.6, light = 0.7 },
	dew = { ring = 0.7, light = 0.8 },
	pool = { ring = 0.8, light = 0.8, hitRipple = 0.7, hitFlash = 0.5 },
	bloom = { ring = 0.7, light = 0.8 },
}

-- Only the pool reacts to hit(): a visible reaction at most once per minInterval seconds (the hit bursts are counted for as
-- many copies as can be alive together, see worstBudget).
HealDefs.hit = {
	pool = { minInterval = 0.25 },
}

-- ONE gentle colour pulse at the formation of every heal (one per cast, never one per target). There is no shake.
HealDefs.colour = {
	thread = {
		tint = { r = 0.9, g = 0.86, b = 1.0 },
		peak = 0.25,
		attack = 0.12,
		duration = 0.6,
		brightness = 0.02,
		contrast = 0.03,
		saturation = 0.05,
		near = 25,
		far = 70,
	},
	dew = {
		tint = { r = 0.8, g = 1.0, b = 0.86 },
		peak = 0.25,
		attack = 0.12,
		duration = 0.6,
		brightness = 0.02,
		contrast = 0.03,
		saturation = 0.07,
		near = 25,
		far = 70,
	},
	pool = {
		tint = { r = 0.84, g = 0.9, b = 1.0 },
		peak = 0.25,
		attack = 0.14,
		duration = 0.65,
		brightness = 0.02,
		contrast = 0.03,
		saturation = 0.04,
		near = 30,
		far = 80,
	},
	bloom = {
		tint = { r = 0.82, g = 1.0, b = 0.8 },
		peak = 0.25,
		attack = 0.14,
		duration = 0.65,
		brightness = 0.02,
		contrast = 0.03,
		saturation = 0.08,
		near = 30,
		far = 80,
	},
}

HealDefs.PHASES = table.freeze({
	thread = table.freeze({ "cast", "release", "form", "aura", "end", "residue" }),
	dew = table.freeze({ "cast", "release", "form", "aura", "end", "residue" }),
	pool = table.freeze({ "cast", "release", "form", "aura", "hit", "end", "residue" }),
	bloom = table.freeze({ "cast", "release", "form", "aura", "end", "residue" }),
})
HealDefs.HOSTS = table.freeze({
	thread = table.freeze({ "gather", "mid", "ally" }),
	dew = table.freeze({ "gather", "body", "crown" }),
	pool = table.freeze({ "gather", "field", "center", "hit" }),
	bloom = table.freeze({ "gather", "ally" }),
})
-- Phases that are rate emitters (switched with setRate); the others are bursts fired once (or per hit / per ally).
HealDefs.RATE_PHASES = table.freeze({ "cast", "aura", "residue" })
-- Bright flashes that stay off under reduced motion.
HealDefs.FLASHES = table.freeze({ "ReleaseFlash", "FormFlash", "HitFlash" })

local WHITE: Rgb = { r = 0.97, g = 0.98, b = 1 }
local SILVER: Rgb = { r = 0.84, g = 0.9, b = 1 }
local MOON_DEEP: Rgb = { r = 0.4, g = 0.52, b = 0.82 }
local LEAF: Rgb = { r = 0.45, g = 0.76, b = 0.3 }
local LEAF_DARK: Rgb = { r = 0.2, g = 0.5, b = 0.22 }
local SPORE: Rgb = { r = 0.84, g = 0.98, b = 0.6 }
local DEW: Rgb = { r = 0.7, g = 1, b = 0.86 }
local BLOSSOM: Rgb = { r = 1, g = 0.86, b = 0.92 }
local GOLD: Rgb = { r = 1, g = 0.9, b = 0.52 }
local GOLD_DEEP: Rgb = { r = 1, g = 0.72, b = 0.25 }
local HAZE: Rgb = { r = 0.32, g = 0.56, b = 0.34 }

local function buildBase(kind: string, pal: { [string]: Rgb }, ember: any): any
	local h = ember.helpers
	local e, seq, range, vec = h.e, h.seq, h.range, h.vec
	local core, glow, accent, deep = pal.core, pal.glow, pal.accent, pal.deep

	-- The build-up at the caster's tip (or at the target when there is no tip): sparks sucked in and a soft swelling glow,
	-- released with one flash and a few sparks.
	local function castItems(spark: Rgb, tint: Rgb): { any }
		return {
			{
				name = "CastSuck",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "sparkle",
					rate = 28,
					lifetime = range(0.22, 0.3),
					speed = range(6, 9),
					size0 = 0.4,
					size1 = 0.08,
					transparency0 = 0,
					color0 = spark,
					color1 = core,
					shape = "Sphere",
					shapeStyle = "Surface",
					inward = true,
					transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
				}),
			},
			{
				name = "CastGlow",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "glow",
					rate = 6,
					lifetime = range(0.3, 0.4),
					size0 = 1,
					size1 = 3,
					color0 = glow,
					color1 = tint,
					sizeKeys = seq(0, 1, 1, 3),
					transparencyKeys = seq(0, 0.65, 0.5, 0.5, 1, 1),
				}),
			},
			{
				name = "ReleaseFlash",
				phase = "release",
				host = "gather",
				spec = e({
					texture = "core",
					burst = 1,
					lifetime = range(0.08, 0.12),
					size0 = 4,
					size1 = 6,
					transparency0 = 0.35,
					color0 = spark,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "ReleaseSparks",
				phase = "release",
				host = "gather",
				spec = e({
					texture = "sparkle",
					burst = 6,
					lifetime = range(0.4, 0.6),
					speed = range(3, 7),
					spread = 180,
					size0 = 0.4,
					size1 = 0.06,
					transparency0 = 0,
					color0 = spark,
					color1 = tint,
					drag = 1.4,
				}),
			},
		}
	end

	local function items(...: { any }): { any }
		local out: { any } = {}
		for _, list in ipairs({ ... }) do
			for _, item in ipairs(list) do
				table.insert(out, item)
			end
		end
		return out
	end

	local function flash(host: string, c0: Rgb, c1: Rgb, size: number): any
		return {
			name = "FormFlash",
			phase = "form",
			host = host,
			spec = e({
				texture = "core",
				burst = 1,
				lifetime = range(0.1, 0.14),
				size0 = size,
				size1 = size * 1.5,
				transparency0 = 0.4,
				color0 = c0,
				color1 = c1,
				zOffset = 1,
			}),
		}
	end

	local function shock(host: string, size: number, c0: Rgb, c1: Rgb): any
		return {
			name = "FormShock",
			phase = "form",
			host = host,
			spec = e({
				texture = "shockwave",
				burst = 1,
				lifetime = range(0.5, 0.7),
				size0 = 1.5,
				size1 = size,
				transparency0 = 0.55,
				color0 = c0,
				color1 = c1,
				sizeKeys = seq(0, 1.5, 0.3, size / 1.6, 1, size),
				transparencyKeys = seq(0, 0.55, 0.5, 0.75, 1, 1),
				zOffset = 0.5,
			}),
		}
	end

	if kind == "thread" then
		return {
			emitters = items(castItems(WHITE, core), {
				flash("ally", WHITE, glow, 5),
				shock("ally", 7, glow, accent),
				{
					name = "FormGlints",
					phase = "form",
					host = "ally",
					spec = e({
						texture = "sparkle",
						burst = 10,
						lifetime = range(0.6, 0.9),
						speed = range(2, 5),
						spread = 180,
						size0 = 0.4,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, 2, 0),
						drag = 1.2,
					}),
				},
				{
					name = "FormFountain",
					phase = "form",
					host = "ally",
					spec = e({
						texture = "sparkle",
						burst = 24,
						lifetime = range(0.9, 1.3),
						speed = range(7, 13),
						spread = 30,
						size0 = 0.75,
						size1 = 0.1,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, -9, 0),
						drag = 0.5,
					}),
				},
				-- Sustained: sparkles at the tip, twinkles along the beam, a soft glow and rising motes at the ally.
				{
					name = "TipSparkles",
					phase = "aura",
					host = "gather",
					spec = e({
						texture = "sparkle",
						rate = 7,
						lifetime = range(0.9, 1.3),
						speed = range(0.4, 1.4),
						spread = 180,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						drag = 1,
					}),
				},
				{
					name = "BeamTwinkle",
					phase = "aura",
					host = "mid",
					spec = e({
						texture = "sparkle",
						rate = 7,
						lifetime = range(0.7, 1),
						speed = range(0.2, 0.8),
						spread = 180,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0.1,
						color0 = glow,
						color1 = accent,
						drag = 1,
					}),
				},
				{
					name = "AllyGlow",
					phase = "aura",
					host = "ally",
					spec = e({
						texture = "glow",
						rate = 2,
						lifetime = range(1.5, 1.9),
						size0 = 3,
						size1 = 6,
						transparency0 = 0.55,
						color0 = glow,
						color1 = deep,
						sizeKeys = seq(0, 3, 1, 6),
						transparencyKeys = seq(0, 1, 0.25, 0.55, 1, 1),
					}),
				},
				{
					name = "AllyMotes",
					phase = "aura",
					host = "ally",
					spec = e({
						texture = "sparkle",
						rate = 8,
						lifetime = range(1.1, 1.5),
						speed = range(0.3, 1),
						spread = 60,
						size0 = 0.32,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = glow,
						accel = vec(0, 1.6, 0),
						drag = 1,
					}),
				},
				{
					name = "LetGoSparks",
					phase = "end",
					host = "ally",
					spec = e({
						texture = "sparkle",
						burst = 10,
						lifetime = range(0.7, 1),
						speed = range(1, 4),
						spread = 180,
						size0 = 0.36,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = glow,
						accel = vec(0, 1.5, 0),
						drag = 1.2,
					}),
				},
				{
					name = "LetGoMist",
					phase = "end",
					host = "ally",
					spec = e({
						texture = "glow",
						burst = 2,
						lifetime = range(0.8, 1.1),
						size0 = 2.5,
						size1 = 6,
						transparency0 = 0.7,
						color0 = glow,
						color1 = deep,
						sizeKeys = seq(0, 2.5, 1, 6),
						transparencyKeys = seq(0, 1, 0.2, 0.7, 1, 1),
					}),
				},
				{
					name = "ResidueMotes",
					phase = "residue",
					host = "ally",
					spec = e({
						texture = "sparkle",
						rate = 5,
						lifetime = range(0.7, 1),
						speed = range(0.3, 1),
						spread = 90,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, 1, 0),
						drag = 1,
					}),
				},
			}),
			lights = { ally = { range = 22, brightness = 3.2, color = glow, flicker = 0.08 } },
			colours = { halo = GOLD_DEEP, strand = GOLD, core = WHITE, mote = GOLD, ring = GOLD },
			cast = { flash = WHITE, swell = 1.1 },
			layers = { motes = 9, pulsePeriod = 1.5 },
		}
	elseif kind == "dew" then
		return {
			emitters = items(castItems(SPORE, DEW), {
				flash("body", SPORE, glow, 5),
				shock("body", 7, DEW, LEAF),
				{
					name = "FormDew",
					phase = "form",
					host = "body",
					spec = e({
						texture = "sparkle",
						burst = 12,
						lifetime = range(0.6, 1),
						speed = range(1, 4),
						spread = 180,
						size0 = 0.4,
						size1 = 0.06,
						transparency0 = 0,
						color0 = DEW,
						color1 = glow,
						accel = vec(0, 1.5, 0),
						drag = 1.2,
					}),
				},
				{
					name = "FormFountain",
					phase = "form",
					host = "body",
					spec = e({
						texture = "sparkle",
						burst = 24,
						lifetime = range(0.9, 1.3),
						speed = range(7, 13),
						spread = 30,
						size0 = 0.75,
						size1 = 0.1,
						transparency0 = 0,
						color0 = DEW,
						color1 = glow,
						accel = vec(0, -9, 0),
						drag = 0.5,
					}),
				},
				-- Sustained: a soft green mist, rising leaves, glints and dew that falls from above the target.
				{
					name = "DewMist",
					phase = "aura",
					host = "body",
					spec = e({
						texture = "glow",
						rate = 2.4,
						lifetime = range(1.5, 1.9),
						size0 = 2.5,
						size1 = 5.5,
						transparency0 = 0.6,
						color0 = glow,
						color1 = HAZE,
						sizeKeys = seq(0, 2.5, 1, 5.5),
						transparencyKeys = seq(0, 1, 0.25, 0.6, 1, 1),
					}),
				},
				{
					name = "DewGlints",
					phase = "aura",
					host = "body",
					spec = e({
						texture = "sparkle",
						rate = 8,
						lifetime = range(1.1, 1.5),
						speed = range(0.3, 1.2),
						spread = 180,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0,
						color0 = DEW,
						color1 = glow,
						accel = vec(0, 0.8, 0),
						drag = 1,
					}),
				},
				{
					name = "DewLeaves",
					phase = "aura",
					host = "body",
					spec = e({
						texture = "embers",
						rate = 3,
						lifetime = range(1.4, 1.8),
						speed = range(0.4, 1.2),
						spread = 180,
						size0 = 0.45,
						size1 = 0.1,
						transparency0 = 0,
						color0 = LEAF,
						color1 = LEAF_DARK,
						lightEmission = 0.3,
						accel = vec(0, 0.5, 0),
						drag = 0.9,
						rotSpeed = range(-120, 120),
					}),
				},
				{
					name = "DewFall",
					phase = "aura",
					host = "crown",
					spec = e({
						texture = "embers",
						rate = 11,
						lifetime = range(0.9, 1.2),
						speed = range(0.2, 0.8),
						spread = 40,
						size0 = 0.5,
						size1 = 0.12,
						transparency0 = 0.05,
						color0 = DEW,
						color1 = glow,
						accel = vec(0, -4, 0),
						drag = 0.6,
					}),
				},
				{
					name = "DewGlints",
					phase = "aura",
					host = "body",
					spec = e({
						texture = "sparkle",
						rate = 9,
						lifetime = range(1.4, 1.8),
						speed = range(0.3, 1),
						spread = 30,
						size0 = 1.0,
						size1 = 0.2,
						transparency0 = 0.1,
						color0 = WHITE,
						color1 = DEW,
						accel = vec(0, 2.2, 0),
						drag = 0.8,
					}),
				},
				{
					name = "DewRisers",
					phase = "aura",
					host = "body",
					spec = e({
						texture = "sparkle",
						rate = 16,
						lifetime = range(1.3, 1.7),
						speed = range(0.3, 1),
						spread = 50,
						size0 = 0.55,
						size1 = 0.08,
						transparency0 = 0,
						color0 = WHITE,
						color1 = DEW,
						accel = vec(0, 2.6, 0),
						drag = 0.8,
					}),
				},
				{
					name = "FadeSparkles",
					phase = "end",
					host = "body",
					spec = e({
						texture = "sparkle",
						burst = 10,
						lifetime = range(0.7, 1),
						speed = range(1, 3),
						spread = 180,
						size0 = 0.34,
						size1 = 0.05,
						transparency0 = 0,
						color0 = DEW,
						color1 = glow,
						accel = vec(0, 1.2, 0),
						drag = 1.2,
					}),
				},
				{
					name = "FadeMist",
					phase = "end",
					host = "body",
					spec = e({
						texture = "glow",
						burst = 2,
						lifetime = range(0.8, 1.1),
						size0 = 2.5,
						size1 = 6,
						transparency0 = 0.72,
						color0 = glow,
						color1 = HAZE,
						sizeKeys = seq(0, 2.5, 1, 6),
						transparencyKeys = seq(0, 1, 0.2, 0.72, 1, 1),
					}),
				},
				{
					name = "ResidueDew",
					phase = "residue",
					host = "body",
					spec = e({
						texture = "sparkle",
						rate = 5,
						lifetime = range(0.7, 1),
						speed = range(0.3, 1),
						spread = 90,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0,
						color0 = DEW,
						color1 = glow,
						accel = vec(0, 0.8, 0),
						drag = 1,
					}),
				},
			}),
			lights = { body = { range = 24, brightness = 3.6, color = glow, flicker = 0.08 } },
			colours = { drop = DEW, dropCore = WHITE, ring = glow, mote = SPORE, halo = glow },
			cast = { flash = SPORE, swell = 1.1 },
			layers = { motes = 5, pulsePeriod = 1.7 },
		}
	elseif kind == "pool" then
		return {
			emitters = items(castItems(SILVER, accent), {
				flash("center", WHITE, glow, 6),
				shock("field", 16, SILVER, accent),
				{
					name = "FormMist",
					phase = "form",
					host = "field",
					spec = e({
						texture = "boom",
						burst = 3,
						lifetime = range(1, 1.4),
						speed = range(0.3, 1),
						spread = 30,
						size0 = 3,
						size1 = 8,
						transparency0 = 0.8,
						color0 = SILVER,
						color1 = MOON_DEEP,
						lightEmission = 0.4,
						lightInfluence = 0.2,
						rotSpeed = range(-15, 15),
						sizeKeys = seq(0, 3, 1, 8),
						transparencyKeys = seq(0, 1, 0.2, 0.8, 1, 1),
						accel = vec(0, 0.8, 0),
						drag = 1,
					}),
				},
				{
					name = "FormFountain",
					phase = "form",
					host = "center",
					spec = e({
						texture = "sparkle",
						burst = 30,
						lifetime = range(0.9, 1.3),
						speed = range(7, 13),
						spread = 30,
						size0 = 0.75,
						size1 = 0.1,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, -9, 0),
						drag = 0.5,
					}),
				},
				-- Sustained: moon motes rising off the water, glints, a low glow and a soft mist.
				{
					name = "PoolMotes",
					phase = "aura",
					host = "field",
					spec = e({
						texture = "sparkle",
						rate = 16,
						lifetime = range(1.2, 1.6),
						speed = range(0.4, 1.4),
						spread = 40,
						size0 = 0.5,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, 1.4, 0),
						drag = 1,
					}),
				},
				{
					name = "PoolGlints",
					phase = "aura",
					host = "center",
					spec = e({
						texture = "sparkle",
						rate = 9,
						lifetime = range(1.4, 1.8),
						speed = range(0.3, 1),
						spread = 25,
						size0 = 1.0,
						size1 = 0.2,
						transparency0 = 0.1,
						color0 = WHITE,
						color1 = SILVER,
						accel = vec(0, 2, 0),
						drag = 0.8,
					}),
				},
				{
					name = "PoolShimmer",
					phase = "aura",
					host = "field",
					spec = e({
						texture = "sparkle",
						rate = 14,
						lifetime = range(0.8, 1.1),
						speed = range(0.1, 0.5),
						spread = 180,
						size0 = 0.7,
						size1 = 0.1,
						transparency0 = 0.1,
						color0 = WHITE,
						color1 = MOON_DEEP,
						drag = 1,
					}),
				},
				{
					name = "PoolMist",
					phase = "aura",
					host = "field",
					spec = e({
						texture = "boom",
						rate = 4,
						lifetime = range(1.6, 2),
						speed = range(0.2, 0.8),
						spread = 30,
						size0 = 2.5,
						size1 = 6.5,
						transparency0 = 0.82,
						color0 = SILVER,
						color1 = MOON_DEEP,
						lightEmission = 0.35,
						lightInfluence = 0.2,
						rotSpeed = range(-15, 15),
						sizeKeys = seq(0, 2.5, 1, 6.5),
						transparencyKeys = seq(0, 1, 0.25, 0.82, 1, 1),
						accel = vec(0, 0.6, 0),
						drag = 1,
					}),
				},
				{
					name = "PoolGlow",
					phase = "aura",
					host = "center",
					spec = e({
						texture = "glow",
						rate = 2,
						lifetime = range(1.5, 2),
						size0 = 3,
						size1 = 7,
						transparency0 = 0.58,
						color0 = glow,
						color1 = deep,
						sizeKeys = seq(0, 3, 1, 7),
						transparencyKeys = seq(0, 1, 0.25, 0.58, 1, 1),
					}),
				},
				-- A blow on the water: droplets, a flash, a small ring sprite and glints at the struck point.
				{
					name = "HitDroplets",
					phase = "hit",
					host = "hit",
					spec = e({
						texture = "embers",
						burst = 5,
						lifetime = range(0.4, 0.6),
						speed = range(4, 8),
						spread = 50,
						size0 = 0.4,
						size1 = 0.07,
						transparency0 = 0.05,
						color0 = WHITE,
						color1 = SILVER,
						accel = vec(0, -18, 0),
						drag = 0.6,
					}),
				},
				{
					name = "HitFlash",
					phase = "hit",
					host = "hit",
					spec = e({
						texture = "core",
						burst = 1,
						lifetime = range(0.08, 0.12),
						size0 = 2.5,
						size1 = 4,
						transparency0 = 0.4,
						color0 = WHITE,
						color1 = glow,
						zOffset = 1,
					}),
				},
				{
					name = "HitShock",
					phase = "hit",
					host = "hit",
					spec = e({
						texture = "shockwave",
						burst = 1,
						lifetime = range(0.35, 0.45),
						size0 = 1,
						size1 = 4.5,
						transparency0 = 0.5,
						color0 = SILVER,
						color1 = accent,
						transparencyKeys = seq(0, 0.5, 0.5, 0.7, 1, 1),
						zOffset = 0.5,
					}),
				},
				{
					name = "HitGlints",
					phase = "hit",
					host = "hit",
					spec = e({
						texture = "sparkle",
						burst = 4,
						lifetime = range(0.4, 0.6),
						speed = range(1, 4),
						spread = 180,
						size0 = 0.36,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, 1, 0),
						drag = 1.2,
					}),
				},
				{
					name = "DrainGlints",
					phase = "end",
					host = "field",
					spec = e({
						texture = "sparkle",
						burst = 12,
						lifetime = range(0.8, 1.2),
						speed = range(1, 3),
						spread = 80,
						size0 = 0.36,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, 1.2, 0),
						drag = 1.2,
					}),
				},
				{
					name = "DrainMist",
					phase = "end",
					host = "field",
					spec = e({
						texture = "boom",
						burst = 2,
						lifetime = range(1, 1.3),
						speed = range(0.3, 1),
						spread = 30,
						size0 = 3,
						size1 = 7,
						transparency0 = 0.8,
						color0 = SILVER,
						color1 = MOON_DEEP,
						lightEmission = 0.3,
						lightInfluence = 0.25,
						sizeKeys = seq(0, 3, 1, 7),
						transparencyKeys = seq(0, 1, 0.2, 0.8, 1, 1),
						accel = vec(0, 0.8, 0),
						drag = 1,
					}),
				},
				{
					name = "ResidueMotes",
					phase = "residue",
					host = "field",
					spec = e({
						texture = "sparkle",
						rate = 5,
						lifetime = range(0.8, 1.1),
						speed = range(0.3, 1),
						spread = 60,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0,
						color0 = WHITE,
						color1 = accent,
						accel = vec(0, 1, 0),
						drag = 1,
					}),
				},
			}),
			lights = { field = { range = 32, brightness = 4.2, color = glow, flicker = 0.06 } },
			colours = {
				water = SILVER,
				waterDeep = MOON_DEEP,
				ring = glow,
				ripple = accent,
				petal = { r = 0.45, g = 0.66, b = 1 },
				petalTip = { r = 0.46, g = 0.62, b = 0.95 },
				mote = WHITE,
			},
			cast = { flash = SILVER, swell = 1.2 },
			layers = { petals = 8, motes = 9, pulsePeriod = 1.8 },
		}
	end
	-- bloom: everything on host "ally" is built once per ally (see worstBudget).
	return {
		emitters = items(castItems(SPORE, LEAF), {
			flash("ally", BLOSSOM, glow, 3.6),
			shock("ally", 6, glow, LEAF),
			{
				name = "FormPetals",
				phase = "form",
				host = "ally",
				spec = e({
					texture = "embers",
					burst = 6,
					lifetime = range(0.6, 1),
					speed = range(2, 6),
					spread = 70,
					size0 = 0.5,
					size1 = 0.1,
					transparency0 = 0,
					color0 = BLOSSOM,
					color1 = LEAF,
					accel = vec(0, -3, 0),
					drag = 1,
					rotSpeed = range(-160, 160),
				}),
			},
			{
				name = "FormGlints",
				phase = "form",
				host = "ally",
				spec = e({
					texture = "sparkle",
					burst = 5,
					lifetime = range(0.6, 0.9),
					speed = range(1, 4),
					spread = 180,
					size0 = 0.36,
					size1 = 0.05,
					transparency0 = 0,
					color0 = GOLD,
					color1 = glow,
					accel = vec(0, 1.5, 0),
					drag = 1.2,
				}),
			},
			{
				name = "FormFountain",
				phase = "form",
				host = "ally",
				spec = e({
					texture = "sparkle",
					burst = 8,
					lifetime = range(0.9, 1.3),
					speed = range(7, 13),
					spread = 30,
					size0 = 0.75,
					size1 = 0.1,
					transparency0 = 0,
					color0 = GOLD,
					color1 = glow,
					accel = vec(0, -9, 0),
					drag = 0.5,
				}),
			},
			-- Sustained: pollen, a few drifting leaves and a soft glow at every ally.
			{
				name = "BloomGlints",
				phase = "aura",
				host = "ally",
				spec = e({
					texture = "sparkle",
					rate = 4,
					lifetime = range(1.4, 1.8),
					speed = range(0.3, 1),
					spread = 25,
					size0 = 0.9,
					size1 = 0.2,
					transparency0 = 0.1,
					color0 = GOLD,
					color1 = BLOSSOM,
					accel = vec(0, 2, 0),
					drag = 0.8,
				}),
			},
			{
				name = "BloomPollen",
				phase = "aura",
				host = "ally",
				spec = e({
					texture = "sparkle",
					rate = 6,
					lifetime = range(1.1, 1.4),
					speed = range(0.3, 1),
					spread = 90,
					size0 = 0.3,
					size1 = 0.05,
					transparency0 = 0,
					color0 = GOLD,
					color1 = SPORE,
					accel = vec(0, 1, 0),
					drag = 1,
				}),
			},
			{
				name = "BloomLeaves",
				phase = "aura",
				host = "ally",
				spec = e({
					texture = "embers",
					rate = 3,
					lifetime = range(1.3, 1.6),
					speed = range(0.3, 1),
					spread = 120,
					size0 = 0.4,
					size1 = 0.1,
					transparency0 = 0,
					color0 = LEAF,
					color1 = LEAF_DARK,
					lightEmission = 0.3,
					accel = vec(0, 0.6, 0),
					drag = 0.9,
					rotSpeed = range(-120, 120),
				}),
			},
			{
				name = "BloomGlow",
				phase = "aura",
				host = "ally",
				spec = e({
					texture = "glow",
					rate = 1.2,
					lifetime = range(1.6, 1.9),
					size0 = 2.5,
					size1 = 5,
					transparency0 = 0.6,
					color0 = glow,
					color1 = HAZE,
					sizeKeys = seq(0, 2.5, 1, 5),
					transparencyKeys = seq(0, 1, 0.25, 0.6, 1, 1),
				}),
			},
			{
				name = "CloseSparks",
				phase = "end",
				host = "ally",
				spec = e({
					texture = "sparkle",
					burst = 6,
					lifetime = range(0.7, 1),
					speed = range(1, 3),
					spread = 180,
					size0 = 0.34,
					size1 = 0.05,
					transparency0 = 0,
					color0 = GOLD,
					color1 = glow,
					accel = vec(0, 1.2, 0),
					drag = 1.2,
				}),
			},
			{
				name = "CloseMist",
				phase = "end",
				host = "ally",
				spec = e({
					texture = "glow",
					burst = 1,
					lifetime = range(0.8, 1.1),
					size0 = 2.5,
					size1 = 5.5,
					transparency0 = 0.75,
					color0 = glow,
					color1 = HAZE,
					sizeKeys = seq(0, 2.5, 1, 5.5),
					transparencyKeys = seq(0, 1, 0.2, 0.75, 1, 1),
				}),
			},
		}),
		lights = { body = { range = 26, brightness = 3.4, color = glow, flicker = 0.08 } },
		colours = {
			petal = { r = 1, g = 0.4, b = 0.68 },
			petalInner = { r = 1, g = 0.72, b = 0.15 },
			leaf = LEAF,
			leafDark = LEAF_DARK,
			pistil = GOLD,
			mote = SPORE,
			ring = glow,
			ripple = accent,
		},
		cast = { flash = SPORE, swell = 1.1 },
		layers = { leaves = 3, innerPetals = 4, pulsePeriod = 1.8 },
	}
end

-- Restyle layer (own textures of SpellTextureDefs) -----------------------------------------------------------------------
-- Replaces the engine sprite of named emitters by a shared own texture (tintable, so the colours stay). { key, brightness,
-- sheet?, upright? }: a sheet gets the Grid4x4 OneShot flipbook, upright means no random start rotation. The cast build-up
-- (CastSuck) stays an engine sprite and silver_pool's first emitter stays a plain sprite.
local function skin(key: string, brightness: number, sheet: boolean?, upright: boolean?): any
	return { key = key, brightness = brightness, sheet = sheet == true, upright = upright == true }
end

HealDefs.skins = {
	thread = {
		CastGlow = skin("spell_glow", 1.2),
		ReleaseSparks = skin("spell_star", 1.5),
		FormShock = skin("spell_ring", 1.3),
		FormGlints = skin("spell_star", 1.6),
		FormFountain = skin("spell_star", 1.6),
		TipSparkles = skin("spell_star", 1.4),
		BeamTwinkle = skin("spell_star", 1.4),
		AllyGlow = skin("spell_glow", 1.2),
		AllyMotes = skin("spell_star", 1.4),
		LetGoSparks = skin("spell_star", 1.4),
		LetGoMist = skin("spell_glow", 1),
		ResidueMotes = skin("spell_star", 1.3),
	},
	dew = {
		CastGlow = skin("spell_glow", 1.2),
		ReleaseSparks = skin("spell_droplet", 1.4, false, true),
		FormShock = skin("spell_ring", 1.3),
		FormDew = skin("spell_droplet", 1.4, false, true),
		FormFountain = skin("spell_droplet", 1.5, false, true),
		DewMist = skin("spell_wisp_flipbook", 0.9, true),
		DewGlints = skin("spell_star", 1.4),
		DewLeaves = skin("spell_petal", 1.1),
		DewFall = skin("spell_droplet", 1.5, false, true),
		DewRisers = skin("spell_star", 1.4),
		FadeSparkles = skin("spell_star", 1.3),
		FadeMist = skin("spell_glow", 1),
		ResidueDew = skin("spell_droplet", 1.3, false, true),
	},
	pool = {
		CastGlow = skin("spell_glow", 1.2),
		ReleaseSparks = skin("spell_star", 1.5),
		FormShock = skin("spell_ring", 1.3),
		FormMist = skin("spell_splash_flipbook", 1.1, true),
		FormFountain = skin("spell_droplet", 1.5, false, true),
		PoolMotes = skin("spell_star", 1.4),
		PoolGlints = skin("spell_star", 1.4),
		PoolShimmer = skin("spell_star", 1.5),
		PoolMist = skin("spell_wisp_flipbook", 0.9, true),
		PoolGlow = skin("spell_glow", 1.2),
		HitDroplets = skin("spell_droplet", 1.5, false, true),
		HitShock = skin("spell_ring", 1.3),
		HitGlints = skin("spell_star", 1.4),
		DrainGlints = skin("spell_star", 1.3),
		DrainMist = skin("spell_wisp_flipbook", 0.9, true),
		ResidueMotes = skin("spell_star", 1.3),
	},
	bloom = {
		CastGlow = skin("spell_glow", 1.2),
		ReleaseSparks = skin("spell_star", 1.5),
		FormShock = skin("spell_ring", 1.3),
		FormPetals = skin("spell_petal", 1.2),
		FormLeaves = skin("spell_leaf", 1.1),
		FormGlints = skin("spell_star", 1.5),
		FormFountain = skin("spell_star", 1.5),
		BloomGlints = skin("spell_star", 1.4),
		BloomPollen = skin("spell_star", 1.3),
		BloomLeaves = skin("spell_leaf", 1.1),
		BloomGlow = skin("spell_glow", 1.1),
		CloseSparks = skin("spell_star", 1.3),
		CloseMist = skin("spell_glow", 1),
	},
}

-- The ground rune circle (flat textured Beam discs, stays where the cast began), the small rune at the staff tip and the
-- soft base disc under it. `scale` x radius is the circle diameter (`diameter` = fixed studs when no radius applies).
HealDefs.runes = {
	thread = { texture = "spell_rune_arcane", diameter = 6, tip = 2.2, spin = 0.5, c0 = GOLD, c1 = WHITE },
	dew = { texture = "spell_rune_nature", scale = 2.6, tip = 2, spin = 0.4, c0 = DEW, c1 = LEAF },
	pool = { texture = "spell_rune_moon", scale = 1.85, tip = 2.2, spin = 0.25, c0 = SILVER, c1 = MOON_DEEP },
	bloom = { texture = "spell_rune_nature", scale = 2.4, tip = 2, spin = 0.45, c0 = BLOSSOM, c1 = LEAF },
}
HealDefs.RUNE_ALPHA = 0.25 -- transparency of a fully shown circle (only the glowing lines read)
-- The released light flies from the tip to the target in this many seconds (only with a tip); the formation fires on arrival.
HealDefs.travel = { thread = 0.18, dew = 0.16, pool = 0.16, bloom = 0.16 }
-- Tapered, flickering light (SpellFxKit.addTaper / placeTaper shape): the thread and the released bolt.
HealDefs.shape = { midFrac = 0.5, tipExtend = 0.3, flickerWidth = 0.14, flickerAlpha = 0.1 }
HealDefs.BOLT_TAIL = 3.2 -- longest tail of the released bolt in studs

-- Transparency of the ground circle: hidden before the charge, shown once the charge is full, gone with the close (0..1 each).
function HealDefs.runeAlpha(build: number, close: number): number
	local shown = math.clamp(build, 0, 1) * (1 - math.clamp(close, 0, 1))
	return 1 + (HealDefs.RUNE_ALPHA - 1) * shown
end

-- Half size of the circle while it opens during the charge.
function HealDefs.runeHalf(diameter: number, build: number): number
	return math.max(0.05, diameter * 0.5 * (0.35 + 0.65 * math.clamp(build, 0, 1)))
end

function HealDefs.runeDiameter(kind: string, radius: number): number
	local rune = HealDefs.runes[kind]
	return rune.diameter or (rune.scale * radius)
end

-- The ground height of a circle at y: the caller's groundY when it is finite and within 4 studs of y, else y itself.
function HealDefs.groundOf(groundY: number?, y: number): number
	if
		type(groundY) == "number"
		and groundY == groundY
		and math.abs(groundY :: number) < 1e9
		and math.abs((groundY :: number) - y) <= 4
	then
		return groundY :: number
	end
	return y
end

-- 0..1 progress of the released light after `elapsed` seconds of a flight of `seconds` (1 at once when there is no flight).
function HealDefs.flight(elapsed: number, seconds: number): number
	if seconds <= 0 then
		return 1
	end
	return math.clamp(elapsed / seconds, 0, 1)
end

-- Tail length of the released bolt: grows with the flight and never exceeds BOLT_TAIL.
function HealDefs.boltTail(travelled: number): number
	return math.clamp(travelled, 0, HealDefs.BOLT_TAIL)
end

-- pal = the element palette { core, glow, accent, deep }; ember = SpellEmberDefs (helpers). Returns the whole spec.
function HealDefs.build(kind: string, pal: { [string]: Rgb }, ember: any): any
	local spec = buildBase(kind, pal, ember)
	local skins = HealDefs.skins[kind]
	for _, item in ipairs(spec.emitters) do
		local s = skins[item.name]
		if s ~= nil then
			item.spec.texture = s.key
			item.spec.brightness = s.brightness
			item.spec.rotation = if s.upright then { min = 0, max = 0 } else { min = 0, max = 360 }
			if s.sheet then
				item.spec.flipbook =
					{ layout = "Grid4x4", mode = "OneShot", framerate = { min = 1, max = 1 } }
			end
		end
	end
	if kind == "bloom" then
		-- a second burst of leaves from the circle at every ally (per-ally emitters are counted by worstBudget)
		local at = 1
		for index, item in ipairs(spec.emitters) do
			if item.name == "FormPetals" then
				at = index + 1
				item.spec.burst = 7
			elseif item.name == "BloomLeaves" then
				item.spec.rate = 2 -- the leaf burst below takes its share of the cap
			end
		end
		local leaf = ember.helpers.e({
			texture = "spell_leaf",
			burst = 4,
			lifetime = ember.helpers.range(0.7, 1.1),
			speed = ember.helpers.range(2, 6),
			spread = 80,
			size0 = 0.5,
			size1 = 0.12,
			transparency0 = 0,
			color0 = LEAF,
			color1 = LEAF_DARK,
			lightEmission = 0.3,
			accel = ember.helpers.vec(0, -2.5, 0),
			drag = 1,
			rotSpeed = ember.helpers.range(-160, 160),
			brightness = 1.1,
			rotation = ember.helpers.range(0, 360),
		})
		table.insert(spec.emitters, at, { name = "FormLeaves", phase = "form", host = "ally", spec = leaf })
	end
	return spec
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Bursts of one hit emitter that can be alive together when hits are accepted at most every `minInterval` seconds.
function HealDefs.hitCopies(life: number, minInterval: number): number
	if not finite(minInterval) or minInterval <= 0 then
		return 1e6 -- no usable interval: unbounded, validate reports it
	end
	return math.floor(life / minInterval) + 1
end

-- Upper bound of the particles alive at once: sum over all emitters of rate * longest life + burst. "hit" bursts count as
-- many copies as the minimum interval allows (nil interval: one); emitters on the host "ally" count once per ally.
function HealDefs.worstBudget(spec: any, minInterval: number?, allies: number): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		local each = (s.rate or 0) * s.lifetime.max + (s.burst or 0)
		if item.phase == "hit" and minInterval ~= nil then
			each *= HealDefs.hitCopies(s.lifetime.max, minInterval)
		end
		if item.host == "ally" then
			each *= math.max(1, allies)
		end
		sum += each
	end
	return sum
end

-- The latest time (seconds after the formation) any timeline item ends.
function HealDefs.timelineEnd(kind: string): number
	local latest = 0
	for _, value in pairs(HealDefs.timeline[kind]) do
		latest = math.max(latest, value)
	end
	return latest
end

-- Returns a list of problems (empty when valid). `ember` = SpellEmberDefs; `allies` = the number of allies counted for.
function HealDefs.validate(
	kind: string,
	spec: any,
	ember: any,
	allies: number,
	shared: { [string]: string }?,
	sharedFlipbooks: { [string]: boolean }?
): { string }
	local problems: { string } = {}
	if shared ~= nil then
		ember.sharedProblems(shared, sharedFlipbooks or {}, problems)
	end
	local limits = HealDefs.limits[kind]
	if limits == nil then
		return { "unknown kind" }
	end
	local lightCount = 0
	for name, light in pairs(spec.lights) do
		lightCount += 1
		if
			not finite(light.range)
			or light.range <= 0
			or light.range > 40
			or not finite(light.brightness)
			or light.brightness < 0
			or light.brightness > 6
		then
			table.insert(problems, "lights." .. name .. " is invalid")
		end
	end
	if lightCount > limits.maxLights then
		table.insert(problems, "more lights than the cap")
	end
	local hit = HealDefs.hit[kind]
	local minInterval: number? = nil
	if hit ~= nil then
		minInterval = hit.minInterval
		if not finite(hit.minInterval) or hit.minInterval < 0.15 or hit.minInterval > 2 then
			table.insert(problems, "hit.minInterval is invalid")
		end
	end
	for _, item in ipairs(spec.emitters) do
		ember.emitterProblems(
			item,
			HealDefs.PHASES[kind],
			HealDefs.HOSTS[kind],
			limits,
			problems,
			nil,
			shared,
			sharedFlipbooks
		)
		if item.phase == "hit" and hit == nil then
			table.insert(problems, "emitters." .. item.name .. ": only silver_pool has hit emitters")
		end
		if item.host == "ally" and kind == "bloom" and item.phase == "cast" then
			table.insert(problems, "emitters." .. item.name .. ": the cast build-up is shared, not per ally")
		end
		if
			item.spec.texture ~= nil
			and not (shared ~= nil and shared[item.spec.texture] ~= nil)
			and not table.find(ember.ENGINE_TEXTURES, ember.textures[item.spec.texture])
			and ember.textures[item.spec.texture] ~= ember.LEGACY_TEXTURE
		then
			table.insert(problems, "emitters." .. item.name .. ": texture is not on the allowlist")
		end
	end
	if HealDefs.worstBudget(spec, minInterval, allies) > limits.maxParticles then
		table.insert(problems, "particle budget above the cap")
	end
	if HealDefs.timelineEnd(kind) > limits.maxEnd then
		table.insert(problems, "timeline above the cap")
	end
	local colour = HealDefs.colour[kind]
	if colour == nil then
		table.insert(problems, "no colour pulse")
	elseif
		not finite(colour.peak)
		or colour.peak > 0.4
		or not finite(colour.duration)
		or colour.duration > 0.7
	then
		table.insert(problems, "colour pulse above the cap")
	end
	if (HealDefs :: any).shake ~= nil then
		table.insert(problems, "the heals never shake")
	end
	return problems
end

return HealDefs
