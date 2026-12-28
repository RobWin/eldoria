--!strict
-- Data of the prism_ward, rime_ring, bark_mantle and leaf_wall visuals (client presentation only): emitter specs, timelines,
-- lights, screen effect numbers, caps and validation. Pure data: no requires, no engine globals, loadable under Lune. The
-- emitter data helpers, the sprite map (textures), the engine-texture allowlist and the per-emitter checks are the ones of
-- SpellEmberDefs and are handed in as `ember` (nothing is copied). VISUAL ONLY: no damage, blocking or targeting rule.
-- See docs/FX-KIT.md ("Ward rigs").

export type Rgb = { r: number, g: number, b: number }

local WardDefs = {}

WardDefs.KINDS = table.freeze({ "prism", "rime", "bark", "leaf" })

-- Hard caps per cast (tests count the real instances; every particle cap stays below 62 x budget cost: 248, 248, 248, 310).
WardDefs.limits = {
	prism = { maxParticles = 230, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.8, maxParts = 44 },
	rime = { maxParticles = 230, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.8, maxParts = 64 },
	bark = { maxParticles = 230, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.8, maxParts = 48 },
	leaf = { maxParticles = 290, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.8, maxParts = 80 },
}

-- Seconds after the formation moment (used by the rig; every value stays within maxEnd).
WardDefs.timeline = {
	prism = {
		hotFlash = 0.1,
		shellInner = 0.25,
		shellOuter = 0.35,
		ring = 0.5,
		light = 0.6,
		hitFlash = 0.3,
		hitRipple = 0.5,
	},
	rime = { hotFlash = 0.1, shellInner = 0.25, shellOuter = 0.35, ring = 0.6, light = 0.7 },
	bark = {
		hotFlash = 0.1,
		shellInner = 0.25,
		shellOuter = 0.35,
		ring = 0.5,
		light = 0.6,
		hitFlash = 0.3,
		hitRipple = 0.45,
	},
	leaf = { hotFlash = 0.1, shellInner = 0.25, shellOuter = 0.35, ring = 0.6, light = 0.7 },
}

-- Phases of the look: CHARGE = the whole first catalogue phase (cast sparks, swelling core, thread, tip rune, ground rune
-- growing); RELEASE = exactly at the end of that phase (the cast pose hits then): flash, formation burst, one colour pulse;
-- HOLD/IMPACT = the sustained layers (and hit reactions); AFTERGLOW = the last phase (break or fade, rune fades, residue).
-- Seconds after the release over which the ward itself builds up (panes open, spikes rise, the wall grows).
WardDefs.grow = { prism = 0.55, rime = 0.8, bark = 0.55, leaf = 0.8 }

-- The ground rune circle sits `drop` studs under the anchor when the caster gave no groundY (the followed shields only).
WardDefs.groundDrop = { prism = 3, rime = 0, bark = 3, leaf = 0 }

-- Tapered beam shapes (SpellFxKit.placeTaper): rime spike cores and leaf_wall vines (widest near the base).
WardDefs.taper = {
	core = { midFrac = 0.7, tipExtend = 0.15, flickerWidth = 0.08, flickerAlpha = 0.12 },
	vine = { midFrac = 0.72, tipExtend = 0.1, flickerWidth = 0, flickerAlpha = 0 },
}

-- Only the two shields with a target react to hit(): a visible reaction at most once per minInterval seconds (bursts of the
-- hit emitters are counted for as many copies as can be alive together, see worstBudget).
WardDefs.hit = {
	prism = { minInterval = 0.25 },
	bark = { minInterval = 0.25 },
}

-- ONE shake per cast and only for rime_ring (the ice slams down); the others have none.
WardDefs.shake = {
	rime = { peak = 0.4, duration = 0.4, near = 25, far = 100 },
}
-- ONE gentle colour pulse at the formation of every ward.
WardDefs.colour = {
	prism = {
		tint = { r = 0.85, g = 0.8, b = 1.0 },
		peak = 0.3,
		attack = 0.1,
		duration = 0.55,
		brightness = 0.02,
		contrast = 0.05,
		saturation = 0.05,
		near = 25,
		far = 70,
	},
	rime = {
		tint = { r = 0.8, g = 0.92, b = 1.0 },
		peak = 0.35,
		attack = 0.08,
		duration = 0.55,
		brightness = 0.03,
		contrast = 0.06,
		saturation = 0.04,
		near = 30,
		far = 80,
	},
	bark = {
		tint = { r = 0.78, g = 1.0, b = 0.7 },
		peak = 0.3,
		attack = 0.1,
		duration = 0.55,
		brightness = 0.02,
		contrast = 0.05,
		saturation = 0.08,
		near = 25,
		far = 70,
	},
	leaf = {
		tint = { r = 0.72, g = 1.0, b = 0.66 },
		peak = 0.3,
		attack = 0.1,
		duration = 0.55,
		brightness = 0.02,
		contrast = 0.05,
		saturation = 0.08,
		near = 30,
		far = 80,
	},
}

WardDefs.PHASES = table.freeze({
	prism = table.freeze({ "cast", "release", "form", "aura", "hit", "end", "residue" }),
	bark = table.freeze({ "cast", "release", "form", "aura", "hit", "end", "residue" }),
	rime = table.freeze({ "cast", "release", "form", "spike", "aura", "end", "residue" }),
	leaf = table.freeze({ "cast", "release", "form", "aura", "end", "residue" }),
})
WardDefs.HOSTS = table.freeze({
	prism = table.freeze({ "gather", "body", "hit" }),
	bark = table.freeze({ "gather", "body", "hit" }),
	rime = table.freeze({ "gather", "field", "center", "edge" }),
	leaf = table.freeze({ "gather", "wall", "field", "center" }),
})
-- Phases that are rate emitters (switched with setRate); the others are bursts fired once (or per hit / per spike).
WardDefs.RATE_PHASES = table.freeze({ "cast", "aura", "residue" })
-- Phases fired many times from a moved host (per spike) or per accepted hit: their bursts overlap, see worstBudget.
WardDefs.REPEAT_PHASES = table.freeze({ "spike", "hit" })
-- Bright flashes that stay off under reduced motion.
WardDefs.FLASHES = table.freeze({ "ReleaseFlash", "FormFlash", "FormSprites", "HitFlash", "ShatterFlash" })

local WHITE: Rgb = { r = 0.97, g = 0.97, b = 1 }
local ICE: Rgb = { r = 0.68, g = 0.86, b = 1 }
local ICE_PALE: Rgb = { r = 0.86, g = 0.95, b = 1 }
local ICE_DEEP: Rgb = { r = 0.3, g = 0.5, b = 0.78 }
local MIST: Rgb = { r = 0.62, g = 0.74, b = 0.9 }
local LEAF: Rgb = { r = 0.45, g = 0.72, b = 0.24 }
local LEAF_DARK: Rgb = { r = 0.2, g = 0.46, b = 0.18 }
local SPORE: Rgb = { r = 0.82, g = 0.96, b = 0.55 }
local BARK: Rgb = { r = 0.66, g = 0.46, b = 0.26 }
local BARK_DARK: Rgb = { r = 0.4, g = 0.27, b = 0.15 }
local MOSS: Rgb = { r = 0.36, g = 0.52, b = 0.2 }
local DUST: Rgb = { r = 0.5, g = 0.42, b = 0.3 }
local SOIL: Rgb = { r = 0.34, g = 0.25, b = 0.16 }
local HAZE: Rgb = { r = 0.3, g = 0.5, b = 0.26 }

-- pal = the element palette { core, glow, accent, deep }; ember = SpellEmberDefs (helpers). Returns the whole spec.
local function buildBase(kind: string, pal: { [string]: Rgb }, ember: any): any
	local h = ember.helpers
	local e, seq, range, vec = h.e, h.seq, h.range, h.vec
	local core, glow, accent, deep = pal.core, pal.glow, pal.accent, pal.deep

	-- The build-up at the caster's tip (or at the target when there is no tip): sparks sucked in and a swelling glow.
	local function castItems(host: string, spark: Rgb, tint: Rgb): { any }
		return {
			{
				name = "CastSuck",
				phase = "cast",
				host = host,
				spec = e({
					texture = "sparkle",
					rate = 36,
					lifetime = range(0.22, 0.3),
					speed = range(7, 10),
					size0 = 0.45,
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
				host = host,
				spec = e({
					texture = "glow",
					rate = 8,
					lifetime = range(0.3, 0.4),
					size0 = 1.2,
					size1 = 3.4,
					color0 = glow,
					color1 = tint,
					sizeKeys = seq(0, 1.2, 1, 3.4),
					transparencyKeys = seq(0, 0.6, 0.5, 0.45, 1, 1),
				}),
			},
			{
				name = "ReleaseFlash",
				phase = "release",
				host = host,
				spec = e({
					texture = "core",
					burst = 2,
					lifetime = range(0.07, 0.12),
					size0 = 6,
					size1 = 9,
					transparency0 = 0.2,
					color0 = spark,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "ReleaseSparks",
				phase = "release",
				host = host,
				spec = e({
					texture = "embers",
					burst = 10,
					lifetime = range(0.3, 0.5),
					speed = range(8, 16),
					spread = 180,
					size0 = 0.5,
					size1 = 0.07,
					transparency0 = 0,
					color0 = spark,
					color1 = tint,
					drag = 1.2,
				}),
			},
		}
	end

	local function formShock(host: string, size: number, c0: Rgb, c1: Rgb): any
		return {
			name = "FormShock",
			phase = "form",
			host = host,
			spec = e({
				texture = "shockwave",
				burst = 1,
				lifetime = range(0.45, 0.6),
				size0 = 2,
				size1 = size,
				transparency0 = 0.3,
				color0 = c0,
				color1 = c1,
				sizeKeys = seq(0, 2, 0.25, size / 2, 1, size),
				transparencyKeys = seq(0, 0.3, 0.5, 0.6, 1, 1),
				zOffset = 0.5,
			}),
		}
	end

	local function formFlash(host: string, c0: Rgb, c1: Rgb): any
		return {
			name = "FormFlash",
			phase = "form",
			host = host,
			spec = e({
				texture = "core",
				burst = 2,
				lifetime = range(0.08, 0.12),
				size0 = 7,
				size1 = 11,
				transparency0 = 0.25,
				color0 = c0,
				color1 = c1,
				zOffset = 1,
			}),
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

	if kind == "prism" then
		local emitters = items(castItems("gather", WHITE, core), {
			formFlash("body", WHITE, glow),
			formShock("body", 14, glow, accent),
			{
				name = "FormGlints",
				phase = "form",
				host = "body",
				spec = e({
					texture = "sparkle",
					burst = 14,
					lifetime = range(0.6, 1),
					speed = range(3, 8),
					spread = 180,
					size0 = 0.45,
					size1 = 0.06,
					transparency0 = 0,
					color0 = WHITE,
					color1 = accent,
					drag = 1,
				}),
			},
			{
				name = "FormGlow",
				phase = "form",
				host = "body",
				spec = e({
					texture = "glow",
					burst = 2,
					lifetime = range(0.5, 0.7),
					size0 = 4,
					size1 = 9,
					transparency0 = 0.6,
					color0 = glow,
					color1 = deep,
					sizeKeys = seq(0, 4, 1, 9),
					transparencyKeys = seq(0, 1, 0.2, 0.6, 1, 1),
				}),
			},
			-- Sustained: glints inside the shield volume, a soft glow and rising prism flecks.
			{
				name = "PrismShimmer",
				phase = "aura",
				host = "body",
				spec = e({
					texture = "sparkle",
					rate = 12,
					lifetime = range(1.2, 1.6),
					speed = range(0.3, 1.2),
					spread = 180,
					size0 = 0.3,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = accent,
					drag = 0.8,
				}),
			},
			{
				name = "PrismMist",
				phase = "aura",
				host = "body",
				spec = e({
					texture = "glow",
					rate = 3,
					lifetime = range(1.5, 1.9),
					size0 = 3,
					size1 = 6,
					transparency0 = 0.75,
					color0 = glow,
					color1 = deep,
					sizeKeys = seq(0, 3, 1, 6),
					transparencyKeys = seq(0, 1, 0.25, 0.75, 1, 1),
				}),
			},
			{
				name = "PrismSpecks",
				phase = "aura",
				host = "body",
				spec = e({
					texture = "embers",
					rate = 5,
					lifetime = range(1, 1.4),
					speed = range(0.5, 1.5),
					spread = 180,
					size0 = 0.3,
					size1 = 0.05,
					transparency0 = 0.1,
					color0 = accent,
					color1 = glow,
					accel = vec(0, 1, 0),
					drag = 0.8,
				}),
			},
			-- A blow on the shield: sparks, a flash, a small shock sprite and glints at the struck point.
			{
				name = "HitSparks",
				phase = "hit",
				host = "hit",
				spec = e({
					texture = "embers",
					burst = 8,
					lifetime = range(0.3, 0.5),
					speed = range(8, 16),
					spread = 90,
					size0 = 0.5,
					size1 = 0.07,
					transparency0 = 0,
					color0 = WHITE,
					color1 = glow,
					drag = 1.2,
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
					size0 = 3,
					size1 = 5,
					transparency0 = 0.3,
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
					lifetime = range(0.3, 0.4),
					size0 = 1,
					size1 = 5,
					transparency0 = 0.35,
					color0 = glow,
					color1 = accent,
					transparencyKeys = seq(0, 0.35, 0.5, 0.6, 1, 1),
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
					speed = range(2, 5),
					spread = 180,
					size0 = 0.4,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = accent,
					drag = 1.2,
				}),
			},
			-- The shatter: the panes burst into shards, glints and a soft glow.
			{
				name = "ShatterFlash",
				phase = "end",
				host = "body",
				spec = e({
					texture = "core",
					burst = 1,
					lifetime = range(0.08, 0.12),
					size0 = 5,
					size1 = 8,
					transparency0 = 0.3,
					color0 = WHITE,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "ShatterShards",
				phase = "end",
				host = "body",
				spec = e({
					texture = "embers",
					burst = 18,
					lifetime = range(0.5, 0.9),
					speed = range(6, 14),
					spread = 180,
					size0 = 0.55,
					size1 = 0.08,
					transparency0 = 0,
					color0 = WHITE,
					color1 = accent,
					accel = vec(0, -20, 0),
					drag = 0.6,
				}),
			},
			{
				name = "ShatterGlints",
				phase = "end",
				host = "body",
				spec = e({
					texture = "sparkle",
					burst = 10,
					lifetime = range(0.8, 1.2),
					speed = range(2, 6),
					spread = 180,
					size0 = 0.4,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = glow,
					accel = vec(0, -4, 0),
					drag = 1,
				}),
			},
			{
				name = "ShatterMist",
				phase = "end",
				host = "body",
				spec = e({
					texture = "glow",
					burst = 3,
					lifetime = range(0.8, 1.1),
					size0 = 3,
					size1 = 8,
					transparency0 = 0.7,
					color0 = glow,
					color1 = deep,
					sizeKeys = seq(0, 3, 1, 8),
					transparencyKeys = seq(0, 1, 0.2, 0.7, 1, 1),
				}),
			},
			{
				name = "ResidueGlints",
				phase = "residue",
				host = "body",
				spec = e({
					texture = "sparkle",
					rate = 8,
					lifetime = range(0.8, 1.1),
					speed = range(0.5, 2),
					spread = 180,
					size0 = 0.35,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = accent,
					accel = vec(0, -1, 0),
					drag = 1,
				}),
			},
		})
		return {
			emitters = emitters,
			lights = { body = { range = 18, brightness = 2, color = glow, flicker = 0.12 } },
			colours = { pane = glow, edge = accent, bubble = deep, mote = WHITE, ring = glow },
			shells = { inner = glow, outer = accent, flash = WHITE },
			shellSizes = { inner0 = 1.5, inner1 = 5, outer0 = 2, outer1 = 7 },
			ring = { radius0 = 1, radius1 = 6, width = 0.9, color0 = glow, color1 = accent },
			layers = { motes = 8, bubble = 0.93, pulsePeriod = 1.6 },
			core = { swell = 1.6 },
		}
	elseif kind == "bark" then
		local emitters = items(castItems("gather", SPORE, LEAF), {
			formFlash("body", SPORE, glow),
			formShock("body", 12, glow, LEAF),
			{
				name = "FormLeaves",
				phase = "form",
				host = "body",
				spec = e({
					texture = "embers",
					burst = 14,
					lifetime = range(0.6, 1),
					speed = range(4, 10),
					spread = 180,
					size0 = 0.6,
					size1 = 0.1,
					transparency0 = 0,
					color0 = LEAF,
					color1 = LEAF_DARK,
					accel = vec(0, -9, 0),
					drag = 1,
					rotSpeed = range(-180, 180),
				}),
			},
			{
				name = "FormBark",
				phase = "form",
				host = "body",
				spec = e({
					texture = "embers",
					burst = 8,
					lifetime = range(0.4, 0.7),
					speed = range(5, 11),
					spread = 120,
					size0 = 0.5,
					size1 = 0.1,
					transparency0 = 0,
					color0 = BARK,
					color1 = BARK_DARK,
					lightEmission = 0.1,
					lightInfluence = 0.6,
					accel = vec(0, -22, 0),
					drag = 0.6,
				}),
			},
			{
				name = "MantleLeaves",
				phase = "aura",
				host = "body",
				spec = e({
					texture = "embers",
					rate = 7,
					lifetime = range(1.3, 1.7),
					speed = range(0.3, 1.2),
					spread = 180,
					size0 = 0.45,
					size1 = 0.1,
					transparency0 = 0,
					color0 = LEAF,
					color1 = LEAF_DARK,
					lightEmission = 0.3,
					accel = vec(0, -0.8, 0),
					drag = 0.8,
					rotSpeed = range(-120, 120),
				}),
			},
			{
				name = "MantlePollen",
				phase = "aura",
				host = "body",
				spec = e({
					texture = "sparkle",
					rate = 9,
					lifetime = range(1.4, 1.8),
					speed = range(0.3, 1.2),
					spread = 180,
					size0 = 0.3,
					size1 = 0.05,
					transparency0 = 0,
					color0 = SPORE,
					color1 = LEAF,
					accel = vec(0, 0.8, 0),
					drag = 1,
				}),
			},
			{
				name = "MantleHaze",
				phase = "aura",
				host = "body",
				spec = e({
					texture = "boom",
					rate = 2,
					lifetime = range(1.6, 2),
					size0 = 2.5,
					size1 = 5.5,
					transparency0 = 0.82,
					color0 = HAZE,
					color1 = LEAF_DARK,
					lightEmission = 0.25,
					lightInfluence = 0.4,
					rotSpeed = range(-15, 15),
					sizeKeys = seq(0, 2.5, 1, 5.5),
					transparencyKeys = seq(0, 1, 0.2, 0.82, 1, 1),
				}),
			},
			{
				name = "HitLeaves",
				phase = "hit",
				host = "hit",
				spec = e({
					texture = "embers",
					burst = 8,
					lifetime = range(0.4, 0.7),
					speed = range(5, 11),
					spread = 90,
					size0 = 0.5,
					size1 = 0.08,
					transparency0 = 0,
					color0 = LEAF,
					color1 = LEAF_DARK,
					accel = vec(0, -9, 0),
					drag = 1,
					rotSpeed = range(-200, 200),
				}),
			},
			{
				name = "HitChips",
				phase = "hit",
				host = "hit",
				spec = e({
					texture = "embers",
					burst = 5,
					lifetime = range(0.3, 0.5),
					speed = range(6, 12),
					spread = 80,
					size0 = 0.45,
					size1 = 0.08,
					transparency0 = 0,
					color0 = BARK,
					color1 = BARK_DARK,
					lightEmission = 0,
					lightInfluence = 0.6,
					accel = vec(0, -28, 0),
					drag = 0.5,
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
					size0 = 3,
					size1 = 5,
					transparency0 = 0.35,
					color0 = SPORE,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "HitSap",
				phase = "hit",
				host = "hit",
				spec = e({
					texture = "glow",
					burst = 1,
					lifetime = range(0.3, 0.4),
					size0 = 1,
					size1 = 3.4,
					transparency0 = 0.4,
					color0 = glow,
					color1 = LEAF,
					sizeKeys = seq(0, 1, 1, 3.4),
					transparencyKeys = seq(0, 0.4, 1, 1),
				}),
			},
			{
				name = "ShatterBark",
				phase = "end",
				host = "body",
				spec = e({
					texture = "embers",
					burst = 16,
					lifetime = range(0.5, 0.9),
					speed = range(4, 10),
					spread = 180,
					size0 = 0.55,
					size1 = 0.1,
					transparency0 = 0,
					color0 = BARK,
					color1 = BARK_DARK,
					lightEmission = 0,
					lightInfluence = 0.6,
					accel = vec(0, -24, 0),
					drag = 0.6,
				}),
			},
			{
				name = "ShatterLeaves",
				phase = "end",
				host = "body",
				spec = e({
					texture = "embers",
					burst = 10,
					lifetime = range(0.7, 1.1),
					speed = range(3, 8),
					spread = 180,
					size0 = 0.55,
					size1 = 0.1,
					transparency0 = 0,
					color0 = LEAF,
					color1 = LEAF_DARK,
					accel = vec(0, -8, 0),
					drag = 1,
					rotSpeed = range(-200, 200),
				}),
			},
			{
				name = "ShatterDust",
				phase = "end",
				host = "body",
				spec = e({
					texture = "boom",
					burst = 3,
					lifetime = range(0.8, 1.1),
					speed = range(0.5, 2),
					spread = 90,
					size0 = 1.6,
					size1 = 4.4,
					transparency0 = 0.6,
					color0 = DUST,
					color1 = SOIL,
					lightEmission = 0,
					lightInfluence = 0.6,
					sizeKeys = seq(0, 1.6, 1, 4.4),
					transparencyKeys = seq(0, 1, 0.15, 0.6, 1, 1),
					accel = vec(0, 0.6, 0),
					drag = 1.2,
				}),
			},
			{
				name = "FallingLeaves",
				phase = "residue",
				host = "body",
				spec = e({
					texture = "embers",
					rate = 6,
					lifetime = range(0.9, 1.2),
					speed = range(0.5, 2),
					spread = 180,
					size0 = 0.4,
					size1 = 0.08,
					transparency0 = 0,
					color0 = LEAF,
					color1 = LEAF_DARK,
					accel = vec(0, -6, 0),
					drag = 1,
					rotSpeed = range(-150, 150),
				}),
			},
		})
		return {
			emitters = emitters,
			lights = { body = { range = 16, brightness = 1.6, color = glow, flicker = 0.12 } },
			colours = {
				bark = BARK,
				barkDark = BARK_DARK,
				moss = MOSS,
				sap = accent,
				leaf = LEAF,
				mote = SPORE,
				bubble = HAZE,
			},
			shells = { inner = glow, outer = LEAF, flash = SPORE },
			shellSizes = { inner0 = 1.5, inner1 = 4.5, outer0 = 2, outer1 = 6 },
			ring = { radius0 = 1, radius1 = 5, width = 0.9, color0 = glow, color1 = LEAF },
			layers = { motes = 6, leafFlecks = 8, bubble = 0.94, pulsePeriod = 1.8 },
			core = { swell = 1.6 },
		}
	elseif kind == "rime" then
		local emitters = items(castItems("gather", ICE_PALE, ICE), {
			formFlash("center", WHITE, glow),
			formShock("center", 20, ICE_PALE, ICE),
			{
				name = "FormFrost",
				phase = "form",
				host = "field",
				spec = e({
					texture = "sparkle",
					burst = 24,
					lifetime = range(0.8, 1.2),
					speed = range(1, 4),
					spread = 60,
					size0 = 0.45,
					size1 = 0.06,
					transparency0 = 0,
					color0 = WHITE,
					color1 = ICE,
					accel = vec(0, 2, 0),
					drag = 1,
				}),
			},
			{
				name = "FormMist",
				phase = "form",
				host = "field",
				spec = e({
					texture = "boom",
					burst = 4,
					lifetime = range(1, 1.4),
					speed = range(0.3, 1.2),
					spread = 30,
					size0 = 3,
					size1 = 8,
					transparency0 = 0.75,
					color0 = ICE_PALE,
					color1 = MIST,
					lightEmission = 0.35,
					lightInfluence = 0.2,
					rotSpeed = range(-20, 20),
					sizeKeys = seq(0, 3, 1, 8),
					transparencyKeys = seq(0, 1, 0.2, 0.75, 1, 1),
					accel = vec(0, 1, 0),
					drag = 1,
				}),
			},
			-- One set per rising spike (moved to the spike's base before every burst).
			{
				name = "SpikeChips",
				phase = "spike",
				host = "edge",
				spec = e({
					texture = "embers",
					burst = 4,
					lifetime = range(0.35, 0.55),
					speed = range(6, 12),
					spread = 70,
					size0 = 0.5,
					size1 = 0.07,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = ICE_DEEP,
					accel = vec(0, -25, 0),
					drag = 0.5,
					orientation = "VelocityParallel",
					squash = -1,
				}),
			},
			{
				name = "SpikeFrost",
				phase = "spike",
				host = "edge",
				spec = e({
					texture = "sparkle",
					burst = 2,
					lifetime = range(0.5, 0.8),
					speed = range(2, 6),
					spread = 180,
					size0 = 0.4,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = ICE,
					accel = vec(0, 3, 0),
					drag = 1.4,
				}),
			},
			{
				name = "SpikeMist",
				phase = "spike",
				host = "edge",
				spec = e({
					texture = "boom",
					burst = 1,
					lifetime = range(0.6, 0.9),
					speed = range(0.5, 2),
					spread = 40,
					size0 = 1.2,
					size1 = 3.5,
					transparency0 = 0.72,
					color0 = ICE_PALE,
					color1 = MIST,
					lightEmission = 0.35,
					lightInfluence = 0.2,
					sizeKeys = seq(0, 1.2, 1, 3.5),
					transparencyKeys = seq(0, 1, 0.15, 0.72, 1, 1),
					accel = vec(0, 1.5, 0),
					drag = 1,
				}),
			},
			-- Sustained: cold mist along the ground, glints and a low cold glow.
			{
				name = "FrostMist",
				phase = "aura",
				host = "field",
				spec = e({
					texture = "boom",
					rate = 5,
					lifetime = range(1.5, 2),
					speed = range(0.3, 1.2),
					spread = 30,
					size0 = 2.5,
					size1 = 7,
					transparency0 = 0.78,
					color0 = ICE_PALE,
					color1 = MIST,
					lightEmission = 0.35,
					lightInfluence = 0.2,
					rotSpeed = range(-20, 20),
					sizeKeys = seq(0, 2.5, 1, 7),
					transparencyKeys = seq(0, 1, 0.2, 0.78, 1, 1),
					accel = vec(0, 0.8, 0),
					drag = 1,
				}),
			},
			{
				name = "FrostGlints",
				phase = "aura",
				host = "field",
				spec = e({
					texture = "sparkle",
					rate = 10,
					lifetime = range(0.9, 1.3),
					speed = range(0.5, 2.5),
					spread = 60,
					size0 = 0.35,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = ICE,
					accel = vec(0, 1.5, 0),
					drag = 1,
				}),
			},
			{
				name = "FrostGlow",
				phase = "aura",
				host = "field",
				spec = e({
					texture = "glow",
					rate = 2,
					lifetime = range(1.5, 2),
					size0 = 3,
					size1 = 7,
					transparency0 = 0.8,
					color0 = glow,
					color1 = ICE_DEEP,
					sizeKeys = seq(0, 3, 1, 7),
					transparencyKeys = seq(0, 1, 0.25, 0.8, 1, 1),
				}),
			},
			{
				name = "ShatterIce",
				phase = "end",
				host = "field",
				spec = e({
					texture = "embers",
					burst = 16,
					lifetime = range(0.5, 0.9),
					speed = range(4, 10),
					spread = 60,
					size0 = 0.5,
					size1 = 0.08,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = ICE_DEEP,
					accel = vec(0, -20, 0),
					drag = 0.6,
				}),
			},
			{
				name = "ShatterGlints",
				phase = "end",
				host = "field",
				spec = e({
					texture = "sparkle",
					burst = 12,
					lifetime = range(0.8, 1.2),
					speed = range(1, 4),
					spread = 90,
					size0 = 0.4,
					size1 = 0.05,
					transparency0 = 0,
					color0 = WHITE,
					color1 = ICE,
					accel = vec(0, 1, 0),
					drag = 1,
				}),
			},
			{
				name = "ShatterMist",
				phase = "end",
				host = "field",
				spec = e({
					texture = "boom",
					burst = 3,
					lifetime = range(1, 1.3),
					speed = range(0.3, 1.2),
					spread = 30,
					size0 = 3,
					size1 = 8,
					transparency0 = 0.75,
					color0 = ICE_PALE,
					color1 = MIST,
					lightEmission = 0.3,
					lightInfluence = 0.25,
					sizeKeys = seq(0, 3, 1, 8),
					transparencyKeys = seq(0, 1, 0.2, 0.75, 1, 1),
					accel = vec(0, 1.2, 0),
					drag = 1,
				}),
			},
			{
				name = "MeltMist",
				phase = "residue",
				host = "field",
				spec = e({
					texture = "boom",
					rate = 4,
					lifetime = range(1.1, 1.5),
					speed = range(0.5, 1.5),
					spread = 30,
					size0 = 2,
					size1 = 6,
					transparency0 = 0.78,
					color0 = ICE_PALE,
					color1 = MIST,
					lightEmission = 0.3,
					lightInfluence = 0.25,
					sizeKeys = seq(0, 2, 1, 6),
					transparencyKeys = seq(0, 1, 0.2, 0.78, 1, 1),
					accel = vec(0, 1.5, 0),
					drag = 1,
				}),
			},
		})
		return {
			emitters = emitters,
			lights = { field = { range = 26, brightness = 2.4, color = glow, flicker = 0.1 } },
			colours = {
				disc = ICE,
				spike = ICE,
				spikePale = ICE_PALE,
				core = ICE_PALE,
				shard = ICE_DEEP,
				pulse = glow,
			},
			shells = { inner = glow, outer = ICE, flash = WHITE },
			shellSizes = { inner0 = 1.5, inner1 = 5, outer0 = 2, outer1 = 7 },
			ring = { radius0 = 1, radius1 = 8, width = 1.2, color0 = glow, color1 = ICE },
			layers = { pulsePeriod = 1.7, glintSpeed = 1.1 },
			core = { swell = 1.6 },
		}
	end
	-- leaf
	local emitters = items(castItems("gather", SPORE, LEAF), {
		formFlash("center", SPORE, glow),
		formShock("center", 18, glow, LEAF),
		{
			name = "FormLeaves",
			phase = "form",
			host = "field",
			spec = e({
				texture = "embers",
				burst = 20,
				lifetime = range(0.7, 1.1),
				speed = range(6, 14),
				spread = 60,
				size0 = 0.6,
				size1 = 0.1,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				accel = vec(0, -12, 0),
				drag = 0.8,
				rotSpeed = range(-180, 180),
			}),
		},
		{
			name = "FormSoil",
			phase = "form",
			host = "field",
			spec = e({
				texture = "boom",
				burst = 3,
				lifetime = range(0.7, 1),
				speed = range(1, 4),
				spread = 40,
				size0 = 1.4,
				size1 = 4,
				transparency0 = 0.55,
				color0 = DUST,
				color1 = SOIL,
				lightEmission = 0,
				lightInfluence = 0.6,
				sizeKeys = seq(0, 1.4, 1, 4),
				transparencyKeys = seq(0, 1, 0.15, 0.55, 1, 1),
				accel = vec(0, 1, 0),
				drag = 1.2,
			}),
		},
		{
			name = "WallLeaves",
			phase = "aura",
			host = "wall",
			spec = e({
				texture = "embers",
				rate = 8,
				lifetime = range(1.4, 1.8),
				speed = range(0.5, 1.5),
				spread = 180,
				size0 = 0.5,
				size1 = 0.1,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				lightEmission = 0.3,
				accel = vec(0, 0.4, 0),
				drag = 0.8,
				rotSpeed = range(-120, 120),
			}),
		},
		{
			name = "WallSpores",
			phase = "aura",
			host = "wall",
			spec = e({
				texture = "sparkle",
				rate = 10,
				lifetime = range(1.6, 2),
				speed = range(0.3, 1.5),
				spread = 180,
				size0 = 0.32,
				size1 = 0.05,
				transparency0 = 0,
				color0 = SPORE,
				color1 = LEAF,
				accel = vec(0, 1.2, 0),
				drag = 1,
			}),
		},
		{
			name = "WallHaze",
			phase = "aura",
			host = "wall",
			spec = e({
				texture = "boom",
				rate = 3,
				lifetime = range(1.8, 2.2),
				size0 = 3,
				size1 = 6.5,
				transparency0 = 0.84,
				color0 = HAZE,
				color1 = LEAF_DARK,
				lightEmission = 0.25,
				lightInfluence = 0.4,
				rotSpeed = range(-15, 15),
				sizeKeys = seq(0, 3, 1, 6.5),
				transparencyKeys = seq(0, 1, 0.2, 0.84, 1, 1),
			}),
		},
		{
			name = "GroundGlints",
			phase = "aura",
			host = "field",
			spec = e({
				texture = "sparkle",
				rate = 5,
				lifetime = range(1, 1.4),
				speed = range(0.5, 2),
				spread = 60,
				size0 = 0.35,
				size1 = 0.05,
				transparency0 = 0,
				color0 = SPORE,
				color1 = glow,
				accel = vec(0, 1.5, 0),
				drag = 1,
			}),
		},
		{
			name = "FadeLeaves",
			phase = "end",
			host = "wall",
			spec = e({
				texture = "embers",
				burst = 20,
				lifetime = range(0.7, 1.1),
				speed = range(3, 8),
				spread = 180,
				size0 = 0.55,
				size1 = 0.1,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				accel = vec(0, -8, 0),
				drag = 1,
				rotSpeed = range(-200, 200),
			}),
		},
		{
			name = "FadeSpores",
			phase = "end",
			host = "wall",
			spec = e({
				texture = "sparkle",
				burst = 10,
				lifetime = range(0.8, 1.2),
				speed = range(1, 4),
				spread = 180,
				size0 = 0.35,
				size1 = 0.05,
				transparency0 = 0,
				color0 = SPORE,
				color1 = LEAF,
				accel = vec(0, 1, 0),
				drag = 1,
			}),
		},
		{
			name = "FadeDust",
			phase = "end",
			host = "field",
			spec = e({
				texture = "boom",
				burst = 3,
				lifetime = range(0.8, 1.1),
				speed = range(0.5, 2),
				spread = 40,
				size0 = 1.6,
				size1 = 4.4,
				transparency0 = 0.65,
				color0 = DUST,
				color1 = SOIL,
				lightEmission = 0,
				lightInfluence = 0.6,
				sizeKeys = seq(0, 1.6, 1, 4.4),
				transparencyKeys = seq(0, 1, 0.15, 0.65, 1, 1),
				accel = vec(0, 0.6, 0),
				drag = 1.2,
			}),
		},
		{
			name = "DriftLeaves",
			phase = "residue",
			host = "field",
			spec = e({
				texture = "embers",
				rate = 6,
				lifetime = range(0.9, 1.2),
				speed = range(0.5, 2),
				spread = 90,
				size0 = 0.4,
				size1 = 0.08,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				accel = vec(0, -4, 0),
				drag = 1,
				rotSpeed = range(-150, 150),
			}),
		},
	})
	return {
		emitters = emitters,
		lights = { wall = { range = 26, brightness = 2.4, color = glow, flicker = 0.15 } },
		colours = {
			leaf = LEAF,
			leafDark = LEAF_DARK,
			stem = LEAF_DARK,
			mote = SPORE,
			veil = HAZE,
			mark = deep,
		},
		shells = { inner = glow, outer = LEAF, flash = SPORE },
		shellSizes = { inner0 = 1.5, inner1 = 5, outer0 = 2, outer1 = 7 },
		ring = { radius0 = 1, radius1 = 8, width = 1.2, color0 = glow, color1 = LEAF },
		layers = { stems = 8, motes = 6, veil = 0.94, pulsePeriod = 1.9 },
		core = { swell = 1.6 },
	}
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Own-texture layers that REPLACE engine sprite layers of the base spec (same name, host, phase, rate and burst; the shared
-- textures of SpellTextureDefs are tintable white sprites). `clear` lists fields that are dropped (sizeKeys of the old size).
local function spinning(range: any): any
	return range(0, 360)
end

local function overrides(kind: string, range: any): any
	local book = { layout = "Grid4x4", mode = "OneShot", framerate = range(1, 1) }
	local function leaf(size0: number, size1: number): any
		return {
			texture = "spell_leaf",
			brightness = 1,
			rotation = spinning(range),
			size0 = size0,
			size1 = size1,
			lightEmission = 0.35,
			clear = { "sizeKeys" },
		}
	end
	local function bark(size0: number, size1: number): any
		return {
			texture = "spell_bark",
			brightness = 1,
			rotation = spinning(range),
			size0 = size0,
			size1 = size1,
			lightEmission = 0.2,
			clear = { "sizeKeys" },
		}
	end
	local function star(size0: number, size1: number): any
		return {
			texture = "spell_star",
			brightness = 1.5,
			rotation = spinning(range),
			size0 = size0,
			size1 = size1,
			clear = { "sizeKeys" },
		}
	end
	local function shard(size0: number, size1: number): any
		return {
			texture = "spell_shard",
			brightness = 1.3,
			rotation = spinning(range),
			size0 = size0,
			size1 = size1,
			clear = { "sizeKeys" },
		}
	end
	local function frost(size0: number, size1: number, burst: number?): any
		return {
			texture = "spell_frost_flipbook",
			brightness = 1.2,
			rotation = range(-20, 20),
			flipbook = book,
			size0 = size0,
			size1 = size1,
			burst = burst,
			clear = { "sizeKeys" },
		}
	end
	local function wisp(size0: number, size1: number): any
		return {
			texture = "spell_wisp_flipbook",
			brightness = 1,
			rotation = range(-25, 25),
			flipbook = book,
			size0 = size0,
			size1 = size1,
			clear = { "sizeKeys" },
		}
	end
	if kind == "prism" then
		return {
			FormGlints = star(1, 0.2),
			PrismShimmer = star(0.7, 0.1),
			HitGlints = star(0.8, 0.1),
			ShatterShards = shard(0.9, 0.2),
		}
	elseif kind == "rime" then
		return {
			FormFrost = frost(2, 3.6, 10),
			SpikeFrost = frost(1.6, 2.4, nil),
			SpikeChips = shard(0.55, 0.1),
			FrostGlints = star(0.7, 0.1),
			FrostMist = wisp(3.5, 7),
			ShatterIce = shard(0.8, 0.15),
			ShatterGlints = star(0.8, 0.1),
		}
	elseif kind == "bark" then
		return {
			FormLeaves = leaf(1, 0.55),
			MantleLeaves = leaf(0.9, 0.5),
			HitLeaves = leaf(0.9, 0.5),
			ShatterLeaves = leaf(1, 0.55),
			FallingLeaves = leaf(0.9, 0.5),
			FormBark = bark(0.8, 0.35),
			HitChips = bark(0.7, 0.3),
			ShatterBark = bark(0.9, 0.35),
		}
	end
	return {
		FormLeaves = leaf(1.1, 0.6),
		WallLeaves = leaf(1, 0.55),
		FadeLeaves = leaf(1.1, 0.6),
		DriftLeaves = leaf(0.9, 0.5),
		WallHaze = wisp(3.5, 6.5),
	}
end

-- The ground rune circle and the small tip rune per kind (flat textured Beam discs of the rig; `scale` = diameter per radius
-- of the ward, `share` = how much of the circle exists at the release, the rest grows with the ward).
local function runes(kind: string, pal: { [string]: Rgb }): any
	local glow, accent = pal.glow, pal.accent
	if kind == "prism" then
		return {
			ground = {
				texture = "spell_rune_arcane",
				scale = 2.9,
				share = 0.85,
				spin = 0.35,
				color0 = WHITE,
				color1 = accent,
				transparency = 0.12,
			},
			tip = {
				texture = "spell_rune_arcane",
				diameter = 2.4,
				offset = 0.9,
				spin = 2,
				color0 = WHITE,
				color1 = glow,
				transparency = 0.1,
			},
		}
	elseif kind == "rime" then
		return {
			ground = {
				texture = "spell_rune_frost",
				scale = 2.1,
				share = 0.3,
				spin = -0.25,
				color0 = ICE_PALE,
				color1 = ICE,
				transparency = 0.15,
			},
			tip = {
				texture = "spell_rune_frost",
				diameter = 2.4,
				offset = 0.9,
				spin = -2,
				color0 = ICE_PALE,
				color1 = glow,
				transparency = 0.1,
			},
		}
	elseif kind == "bark" then
		return {
			ground = {
				texture = "spell_rune_nature",
				scale = 3,
				share = 0.85,
				spin = 0.3,
				color0 = SPORE,
				color1 = LEAF,
				transparency = 0.15,
			},
			tip = {
				texture = "spell_rune_nature",
				diameter = 2.4,
				offset = 0.9,
				spin = 2,
				color0 = SPORE,
				color1 = LEAF,
				transparency = 0.1,
			},
		}
	end
	return {
		ground = {
			texture = "spell_rune_nature",
			scale = 2.2,
			share = 0.5,
			spin = -0.3,
			color0 = SPORE,
			color1 = LEAF,
			transparency = 0.15,
		},
		tip = {
			texture = "spell_rune_nature",
			diameter = 2.4,
			offset = 0.9,
			spin = 2,
			color0 = SPORE,
			color1 = LEAF,
			transparency = 0.1,
		},
	}
end

-- The whole spec of a kind: the base emitters with the shared-texture layers replacing engine layers, plus the rune data.
function WardDefs.build(kind: string, pal: { [string]: Rgb }, ember: any): any
	local spec = buildBase(kind, pal, ember)
	local table_ = overrides(kind, ember.helpers.range)
	for _, item in ipairs(spec.emitters) do
		local o = table_[item.name]
		if o ~= nil then
			for key, value in pairs(o) do
				if key ~= "clear" then
					item.spec[key] = value
				end
			end
			for _, key in ipairs(o.clear or {}) do
				item.spec[key] = nil
			end
		end
	end
	spec.runes = runes(kind, pal)
	return spec
end

-- Pure rules of the rig ---------------------------------------------------------------------------------------------------

-- The height of the ground rune: the caster's groundY when it is a finite number, else `drop` studs under the anchor.
function WardDefs.groundLevel(groundY: number?, anchorY: number, drop: number): number
	if groundY ~= nil and finite(groundY) then
		return groundY
	end
	return anchorY - drop
end

-- Charge progress and ward growth: `build` runs 0..1 over the whole first phase (u), then stays 1; `q` runs 0..1 over `grow`
-- seconds after the release (`since` = seconds since the release, nil before it).
function WardDefs.progress(inFirst: boolean, u: number, since: number?, grow: number): (number, number)
	if inFirst then
		return math.clamp(u, 0, 1), 0
	end
	if since == nil then
		return 1, 0
	end
	return 1, math.clamp(since / math.max(grow, 1e-3), 0, 1)
end

-- Share (0.08..1) of the full ground circle: `share` of it grows with the charge, the rest with the ward after the release.
function WardDefs.runeScale(build: number, q: number, share: number): number
	local charged = share * math.clamp(build, 0, 1) ^ 0.7
	return math.max(0.08, charged + (1 - share) * math.clamp(q, 0, 1))
end

-- Transparency of the rune: invisible at the start, fades in over the first half of the charge, then `base`; `gone` (0..1)
-- fades it out in the last phase.
function WardDefs.runeAlpha(build: number, base: number, gone: number): number
	local fadeIn = math.min(1, math.max(0, build) * 2)
	local t = 1 + (base - 1) * fadeIn
	return t * (1 - gone) + gone
end

-- The number of bursts of the same emitter that can be alive together when `count` events are spaced evenly over `window`
-- seconds and the emitter lives `life` seconds (every event when they all fit; at least one).
function WardDefs.overlapping(count: number, window: number, life: number): number
	if count <= 1 or window <= 0 then
		return math.max(1, count)
	end
	local spacing = window / (count - 1)
	return math.clamp(math.floor(life / spacing) + 1, 1, count)
end

-- Bursts of one hit emitter that can be alive together when hits are accepted at most every `minInterval` seconds.
function WardDefs.hitCopies(life: number, minInterval: number): number
	if not finite(minInterval) or minInterval <= 0 then
		return 1e6 -- no usable interval: unbounded, validate reports it
	end
	return math.floor(life / minInterval) + 1
end

-- Upper bound of the particles alive at once: sum over all emitters of rate * longest life + burst. "hit" bursts count as
-- many copies as the minimum interval allows (nil interval: one), "spike" bursts as many as `count` spikes spaced over
-- `window` seconds can overlap.
function WardDefs.worstBudget(spec: any, minInterval: number?, count: number, window: number): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		local each = (s.rate or 0) * s.lifetime.max + (s.burst or 0)
		if item.phase == "hit" and minInterval ~= nil then
			each *= WardDefs.hitCopies(s.lifetime.max, minInterval)
		elseif item.phase == "spike" then
			each *= WardDefs.overlapping(count, window, s.lifetime.max)
		end
		sum += each
	end
	return sum
end

-- The latest time (seconds after the formation) any timeline item ends.
function WardDefs.timelineEnd(kind: string): number
	local latest = 0
	for _, value in pairs(WardDefs.timeline[kind]) do
		latest = math.max(latest, value)
	end
	return latest
end

-- Returns a list of problems (empty when valid). `ember` = SpellEmberDefs; `count`/`window` as in worstBudget.
function WardDefs.validate(
	kind: string,
	spec: any,
	ember: any,
	count: number,
	window: number,
	shared: { [string]: string }?,
	sharedFlipbooks: { [string]: boolean }?
): { string }
	local problems: { string } = {}
	if shared ~= nil then
		ember.sharedProblems(shared, sharedFlipbooks or {}, problems)
	end
	local limits = WardDefs.limits[kind]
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
	local hit = WardDefs.hit[kind]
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
			WardDefs.PHASES[kind],
			WardDefs.HOSTS[kind],
			limits,
			problems,
			nil,
			shared,
			sharedFlipbooks
		)
		if item.phase == "hit" and hit == nil then
			table.insert(problems, "emitters." .. item.name .. ": only a ward with hit() has hit emitters")
		end
		if
			item.spec.texture ~= nil
			and not (shared ~= nil and shared[item.spec.texture] ~= nil)
			and not table.find(ember.ENGINE_TEXTURES, ember.textures[item.spec.texture])
		then
			if ember.textures[item.spec.texture] ~= ember.LEGACY_TEXTURE then
				table.insert(problems, "emitters." .. item.name .. ": texture is not on the allowlist")
			end
		end
	end
	if
		WardDefs.worstBudget(spec, if hit ~= nil then minInterval else nil, count, window)
		> limits.maxParticles
	then
		table.insert(problems, "particle budget above the cap")
	end
	if WardDefs.timelineEnd(kind) > limits.maxEnd then
		table.insert(problems, "timeline above the cap")
	end
	local shake, colour = WardDefs.shake[kind], WardDefs.colour[kind]
	if kind ~= "rime" and shake ~= nil then
		table.insert(problems, "only rime_ring shakes")
	end
	if kind == "rime" and shake == nil then
		table.insert(problems, "rime_ring has no shake")
	end
	if shake ~= nil then
		for _, field in ipairs({ "peak", "duration", "near", "far" }) do
			if not finite(shake[field]) or shake[field] < 0 then
				table.insert(problems, "shake." .. field .. " is invalid")
			end
		end
		if shake.peak > 1.2 or shake.duration > 0.6 then
			table.insert(problems, "shake above the cap")
		end
	end
	if colour == nil then
		table.insert(problems, "no colour pulse")
	elseif not finite(colour.peak) or colour.peak > 0.5 or colour.duration > 0.7 then
		table.insert(problems, "colour pulse above the cap")
	end
	for name, rune in pairs(spec.runes or {}) do
		if shared ~= nil and shared[rune.texture] == nil then
			table.insert(problems, "runes." .. name .. ": unknown shared texture key")
		end
		if not finite(rune.transparency) or rune.transparency < 0 or rune.transparency > 1 then
			table.insert(problems, "runes." .. name .. ".transparency is invalid")
		end
		local size = if name == "ground" then rune.scale else rune.diameter
		if not finite(size) or size <= 0 or size > 12 then
			table.insert(problems, "runes." .. name .. " size is invalid")
		end
	end
	local layers = spec.layers
	if layers.bubble ~= nil and (not finite(layers.bubble) or layers.bubble < 0.85 or layers.bubble > 1) then
		table.insert(problems, "layers.bubble must stay a faint veil (transparency 0.85..1)")
	end
	if layers.veil ~= nil and (not finite(layers.veil) or layers.veil < 0.85 or layers.veil > 1) then
		table.insert(problems, "layers.veil must stay a faint veil (transparency 0.85..1)")
	end
	return problems
end

return WardDefs
