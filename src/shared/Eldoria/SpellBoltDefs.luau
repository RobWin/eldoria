--!strict
-- Data of the storm_thread and moon_crescent visuals (client presentation only): emitter specs, timelines, lights, screen
-- effect numbers, caps and validation. Pure data: no requires, no engine globals, loadable under Lune. The emitter data
-- helpers, the sprite map (textures), the engine-texture allowlist and the per-emitter checks are the ones of SpellEmberDefs
-- and are handed in as `ember` (nothing is copied). VISUAL ONLY: no damage or targeting. See docs/FX-KIT.md ("Bolt rigs").

export type Rgb = { r: number, g: number, b: number }

local BoltDefs = {}

BoltDefs.KINDS = table.freeze({ "storm", "moon" })

-- Hard caps per cast (tests count the real instances; the particle caps stay below 62 x budget cost: 248 and 186).
BoltDefs.limits = {
	-- maxBeams (storm): worst case of 5 legs, see BoltDefs.stormBeamBudget.
	storm = {
		maxParticles = 220,
		maxLights = 2,
		maxParticleLife = 2.4,
		maxEnd = 0.9,
		maxForks = 8,
		maxBeams = 205,
	},
	moon = { maxParticles = 170, maxLights = 2, maxParticleLife = 2.4, maxEnd = 0.65, maxForks = 0 },
}

-- The sky strike of storm_thread (VISUAL ONLY): a jagged bolt from `height` studs above the final hit down to it, shown
-- `show` seconds at the final hit and re-struck at the listed seconds after it (only during the phase "hold"; the last one
-- at most `maxAfterHit` s after the hit). Pure schedule data: it is NOT part of timeline.storm (maxEnd). Reduced motion
-- uses `calmStrikes`: a single strike. `lightFade` = seconds the impact light re-pulses per strike.
BoltDefs.sky = {
	height = 24,
	segments = 6,
	branches = 2,
	branchLength = { min = 3.5, max = 6 },
	amplitude = 2.4,
	widthScale = 1.15, -- x the catalogue width
	show = 0.15,
	strikes = { 0, 0.5, 1.0 },
	calmStrikes = { 0 },
	maxAfterHit = 1.15,
	lightFade = 0.3,
	maxStrikes = 3,
}

-- Worst case of the catalogue (SpellCatalog.limits.maxPoints = 5 path points plus the tip: 5 legs; segmentsPerLeg 4).
BoltDefs.maxLegs = 5
BoltDefs.maxSegsPerLeg = 4

-- Beam instances of the worst storm cast: `legs` legs of `segs` segments (3 layers = 6 beams each), `forks` forks (2 layers
-- = 4 beams), the sky bolt (segments x 6 plus 4 per branch) the two rune discs and the 4 shared arc beams.
function BoltDefs.stormBeamBudget(legs: number, segs: number, forks: number): number
	return legs * segs * 6 + forks * 4 + BoltDefs.sky.segments * 6 + BoltDefs.sky.branches * 4 + 6
end

-- Along-path width of the storm bolt at segment i of n: `floor` at both ends, 1 in the middle (Layout.taper goes down to 0.35).
function BoltDefs.pathTaper(index: number, count: number, floor: number): number
	if count <= 1 then
		return 1
	end
	local u = (index - 1) / (count - 1)
	return floor + (1 - floor) * math.sin(math.pi * u)
end

-- Seconds after the final hit (storm) or the impact (moon).
BoltDefs.timeline = {
	storm = { hotFlash = 0.1, shellInner = 0.22, shellOuter = 0.3, ring = 0.45, residue = 0.8, light = 0.7 },
	moon = { hotFlash = 0.1, shellInner = 0.2, shellOuter = 0.28, ring = 0.45, residue = 0.5, light = 0.6 },
}

-- One shake and one colour pulse per impact (the ScreenFx slots decide the rest).
BoltDefs.shake = {
	storm = { peak = 0.7, duration = 0.4, near = 25, far = 100 },
	moon = { peak = 0.55, duration = 0.4, near = 25, far = 100 },
}
BoltDefs.colour = {
	storm = {
		tint = { r = 0.78, g = 0.88, b = 1.0 },
		peak = 0.55,
		attack = 0.04,
		duration = 0.45,
		brightness = 0.06,
		contrast = 0.1,
		saturation = 0.05,
		near = 30,
		far = 80,
	},
	moon = {
		tint = { r = 0.82, g = 0.9, b = 1.0 },
		peak = 0.5,
		attack = 0.05,
		duration = 0.5,
		brightness = 0.05,
		contrast = 0.1,
		saturation = 0.04,
		near = 30,
		far = 80,
	},
}

BoltDefs.PHASES = table.freeze({
	storm = table.freeze({ "cast", "release", "crackle", "hop", "impact", "sky" }),
	moon = table.freeze({ "cast", "release", "flight", "impact" }),
})
BoltDefs.HOSTS = table.freeze({
	storm = table.freeze({ "gather", "crackle", "hop", "impact", "sky" }),
	moon = table.freeze({ "gather", "body", "impact" }),
})
-- Phases that are rate emitters (switched with setRate); the others are bursts fired once (or per jitter/hop).
BoltDefs.RATE_PHASES = table.freeze({ "cast", "flight" })
-- Bright flashes that stay off under reduced motion.
BoltDefs.FLASHES = table.freeze({
	"ReleaseFlash",
	"ReleaseArc",
	"HopArc",
	"ImpactArc",
	"HopFlash",
	"ImpactFlash",
	"ImpactSprites",
	"SkyFlash",
	"SkyArc",
	"MoonFlash",
	"MoonRecoilFlash",
	"MoonImpactFlash",
	"MoonImpactSprites",
})

local WHITE: Rgb = { r = 0.97, g = 0.98, b = 1 }
local SILVER_BLUE: Rgb = { r = 0.72, g = 0.82, b = 1 }
local MIST: Rgb = { r = 0.55, g = 0.66, b = 0.86 }
local PALE: Rgb = { r = 0.9, g = 0.94, b = 1 }
local OZONE: Rgb = { r = 0.45, g = 0.52, b = 0.7 }
local DUST: Rgb = { r = 0.5, g = 0.55, b = 0.68 }

-- pal = the element palette { core, glow, accent, deep }; ember = SpellEmberDefs (helpers). Returns the whole spec.
function BoltDefs.build(kind: string, pal: { [string]: Rgb }, ember: any): any
	local h = ember.helpers
	local e, seq, range, vec = h.e, h.seq, h.range, h.vec
	local core, glow, accent, deep = pal.core, pal.glow, pal.accent, pal.deep
	-- Own layers (SpellTextureDefs keys) carry brightness and an explicit rotation; a flipbook key also a Grid4x4 flipbook.
	local UPRIGHT = range(0, 0)
	local SPIN = range(0, 360)
	local SPARK_ROT = range(ember.SPARK_ROTATION, ember.SPARK_ROTATION)
	local BOOK = { layout = "Grid4x4", mode = "OneShot", framerate = range(1, 1) }
	if kind == "storm" then
		local emitters = {
			{
				name = "StormSuck",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "sparkle",
					rate = 55,
					lifetime = range(0.22, 0.3),
					speed = range(8, 11),
					size0 = 0.4,
					size1 = 0.08,
					transparency0 = 0,
					color0 = accent,
					color1 = core,
					shape = "Sphere",
					shapeStyle = "Surface",
					inward = true,
					transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
				}),
			},
			{
				name = "StormCoreGlow",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "spell_glow",
					rate = 10,
					lifetime = range(0.3, 0.4),
					size0 = 1.2,
					size1 = 3.6,
					color0 = glow,
					color1 = core,
					rotation = UPRIGHT,
					brightness = 1.4,
					sizeKeys = seq(0, 1.2, 1, 3.6),
					transparencyKeys = seq(0, 0.6, 0.5, 0.45, 1, 1),
				}),
			},
			{
				-- the charge crackles: a small arc sheet flickers at the tip
				name = "ChargeArc",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "spell_arc_flipbook",
					rate = 9,
					lifetime = range(0.2, 0.28),
					size0 = 2.2,
					size1 = 3.4,
					transparency0 = 0.15,
					color0 = WHITE,
					color1 = glow,
					rotation = SPIN,
					brightness = 1.6,
					flipbook = BOOK,
				}),
			},
			{
				name = "ReleaseArc",
				phase = "release",
				host = "gather",
				spec = e({
					texture = "spell_arc_flipbook",
					burst = 3,
					lifetime = range(0.16, 0.24),
					size0 = 5,
					size1 = 8,
					transparency0 = 0.05,
					color0 = WHITE,
					color1 = glow,
					rotation = SPIN,
					brightness = 1.8,
					flipbook = BOOK,
				}),
			},
			{
				name = "ReleaseFlash",
				phase = "release",
				host = "gather",
				spec = e({
					texture = "core",
					burst = 2,
					lifetime = range(0.07, 0.12),
					size0 = 7,
					size1 = 10,
					transparency0 = 0.1,
					color0 = WHITE,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "ReleaseSparks",
				phase = "release",
				host = "gather",
				spec = e({
					texture = "spell_spark",
					burst = 12,
					lifetime = range(0.3, 0.5),
					speed = range(14, 26),
					spread = 180,
					size0 = 1.1,
					size1 = 0.2,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					drag = 1.2,
					orientation = "VelocityParallel",
					squash = -1,
					rotation = SPARK_ROT,
					brightness = 2,
				}),
			},
			{
				name = "CrackleSparks",
				phase = "crackle",
				host = "crackle",
				spec = e({
					texture = "spell_spark",
					burst = 3,
					lifetime = range(0.18, 0.32),
					speed = range(6, 14),
					spread = 180,
					size0 = 0.8,
					size1 = 0.12,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					drag = 1.5,
					orientation = "VelocityParallel",
					squash = -1,
					rotation = SPARK_ROT,
					brightness = 2,
				}),
			},
			{
				-- a small branching arc where the crackle spark is thrown
				name = "CrackleArc",
				phase = "crackle",
				host = "crackle",
				spec = e({
					texture = "spell_arc_flipbook",
					burst = 1,
					lifetime = range(0.16, 0.24),
					size0 = 3.2,
					size1 = 4.6,
					transparency0 = 0.1,
					color0 = WHITE,
					color1 = glow,
					rotation = SPIN,
					brightness = 1.6,
					flipbook = BOOK,
				}),
			},
			{
				name = "HopArc",
				phase = "hop",
				host = "hop",
				spec = e({
					texture = "spell_arc_flipbook",
					burst = 1,
					lifetime = range(0.2, 0.3),
					size0 = 6,
					size1 = 9,
					transparency0 = 0.05,
					color0 = WHITE,
					color1 = glow,
					rotation = SPIN,
					brightness = 1.8,
					flipbook = BOOK,
				}),
			},
			{
				name = "HopFlash",
				phase = "hop",
				host = "hop",
				spec = e({
					texture = "core",
					burst = 1,
					lifetime = range(0.08, 0.14),
					size0 = 6,
					size1 = 9,
					transparency0 = 0.15,
					color0 = WHITE,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "HopSparks",
				phase = "hop",
				host = "hop",
				spec = e({
					texture = "spell_spark",
					burst = 5,
					lifetime = range(0.3, 0.55),
					speed = range(10, 22),
					spread = 180,
					size0 = 1,
					size1 = 0.15,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					drag = 1.5,
					accel = vec(0, -12, 0),
					orientation = "VelocityParallel",
					squash = -1,
					rotation = SPARK_ROT,
					brightness = 2,
				}),
			},
			{
				name = "HopAfterglow",
				phase = "hop",
				host = "hop",
				spec = e({
					texture = "spell_glow",
					rate = 3,
					burst = 1,
					lifetime = range(0.6, 0.9),
					size0 = 1.4,
					size1 = 2.6,
					transparency0 = 0.5,
					color0 = glow,
					color1 = deep,
					rotation = UPRIGHT,
					brightness = 1.2,
					sizeKeys = seq(0, 1.4, 1, 2.6),
					transparencyKeys = seq(0, 0.5, 0.5, 0.7, 1, 1),
				}),
			},
			{
				name = "ImpactFlash",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "core",
					burst = 2,
					lifetime = range(0.08, 0.12),
					size0 = 18,
					size1 = 24,
					transparency0 = 0,
					transparency1 = 0.4,
					color0 = WHITE,
					color1 = core,
					zOffset = 2,
				}),
			},
			{
				name = "ImpactSprites",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_star",
					burst = 4,
					lifetime = range(0.12, 0.2),
					size0 = 8,
					size1 = 14,
					transparency0 = 0.05,
					color0 = WHITE,
					color1 = accent,
					rotSpeed = range(-90, 90),
					zOffset = 1.5,
					rotation = SPIN,
					brightness = 1.8,
				}),
			},
			{
				-- the final hit: a branching arc sheet
				name = "ImpactArc",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_arc_flipbook",
					burst = 2,
					lifetime = range(0.22, 0.32),
					size0 = 10,
					size1 = 15,
					transparency0 = 0.05,
					color0 = WHITE,
					color1 = glow,
					rotation = SPIN,
					brightness = 1.8,
					flipbook = BOOK,
					zOffset = 1,
				}),
			},
			{
				name = "ImpactSparks",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_spark",
					burst = 24,
					lifetime = range(0.4, 0.8),
					speed = range(24, 48),
					spread = 180,
					size0 = 1.7,
					size1 = 0.3,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					accel = vec(0, -40, 0),
					drag = 0.6,
					orientation = "VelocityParallel",
					squash = -1.2,
					rotation = SPARK_ROT,
					brightness = 2,
				}),
			},
			{
				name = "ImpactShock",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_ring",
					burst = 1,
					lifetime = range(0.35, 0.45),
					size0 = 3,
					size1 = 26,
					transparency0 = 0.1,
					rotation = UPRIGHT,
					brightness = 1.4,
					color0 = core,
					color1 = glow,
					sizeKeys = seq(0, 3, 0.2, 12, 1, 26),
					transparencyKeys = seq(0, 0.1, 0.5, 0.5, 1, 1),
					zOffset = 1,
				}),
			},
			{
				name = "ImpactResidue",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "boom",
					rate = 8,
					burst = 3,
					lifetime = range(1.0, 1.6),
					speed = range(1, 3),
					spread = 20,
					size0 = 1.5,
					size1 = 6,
					transparency0 = 0.7,
					color0 = OZONE,
					color1 = DUST,
					lightEmission = 0.3,
					lightInfluence = 0.3,
					rotSpeed = range(-30, 30),
					sizeKeys = seq(0, 1.5, 1, 6),
					transparencyKeys = seq(0, 1, 0.15, 0.7, 1, 1),
					accel = vec(0, 1.5, 0),
					drag = 0.8,
				}),
			},
			{
				name = "ImpactEmbers",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_star",
					rotation = SPIN,
					brightness = 1.4,
					rate = 6,
					burst = 8,
					lifetime = range(0.8, 1.4),
					speed = range(4, 14),
					spread = 180,
					size0 = 0.35,
					size1 = 0.04,
					transparency0 = 0,
					color0 = accent,
					color1 = deep,
					accel = vec(0, 4, 0),
					drag = 1.6,
				}),
			},
			-- The sky strike (fired `fires` times at most, counted in the particle budget). Small, own phase.
			{
				name = "SkyFlash",
				phase = "sky",
				host = "sky",
				fires = 3,
				spec = e({
					texture = "core",
					burst = 1,
					lifetime = range(0.08, 0.12),
					size0 = 9,
					size1 = 13,
					transparency0 = 0.2,
					transparency1 = 0.6,
					color0 = WHITE,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "SkyArc",
				phase = "sky",
				host = "sky",
				fires = 3,
				spec = e({
					texture = "spell_arc_flipbook",
					burst = 1,
					lifetime = range(0.14, 0.2),
					size0 = 6,
					size1 = 9,
					transparency0 = 0.1,
					color0 = WHITE,
					color1 = glow,
					rotation = SPIN,
					brightness = 1.7,
					flipbook = BOOK,
				}),
			},
			{
				name = "SkySparks",
				phase = "sky",
				host = "sky",
				fires = 3,
				spec = e({
					texture = "spell_spark",
					burst = 6,
					lifetime = range(0.25, 0.45),
					speed = range(14, 30),
					spread = 180,
					size0 = 1.2,
					size1 = 0.2,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					accel = vec(0, -36, 0),
					drag = 0.8,
					orientation = "VelocityParallel",
					squash = -1,
					rotation = SPARK_ROT,
					brightness = 2,
				}),
			},
		}
		return {
			emitters = emitters,
			lights = {
				body = { range = 24, brightness = 3.6, color = glow, flicker = 0.25 },
				impact = { range = 30, brightness = 5, color = accent, flicker = 0 },
			},
			-- Branches: short forked beams that leave the main bolt and are re-jittered with it.
			-- Each fork is ONE tapered beam (thick at the main bolt, pointed at the end).
			fork = { perLeg = 2, segments = 1, minLength = 2.4, maxLength = 5.5, width = 0.6 },
			-- The main bolt: one tapered, flickering segment per jagged segment; each extends `overlap` x its length past both
			-- ends so the segments join without gaps. widths = x catalogue width. `endWidth` (fraction of the width kept at
			-- both ends of a segment, SpellFxKit.placeTaper) makes the bolt read continuous instead of a chain of spindles;
			-- `taperFloor` = along-path width at both ends of the bolt; `lift` = how much brighter (less transparent) every
			-- layer gets for a moment at each re-jitter (subtle, none under reduced motion).
			bolt = {
				overlap = 0.1,
				shape = {
					midFrac = 0.5,
					tipExtend = 0,
					flickerWidth = 0.3,
					flickerAlpha = 0.15,
					endWidth = 0.55,
				},
				forkShape = { midFrac = 0.75, tipExtend = 0, flickerWidth = 0.3, flickerAlpha = 0.15 },
				taperFloor = 0.7,
				lift = { min = 0.05, max = 0.13 },
				shellWidth = 0.95,
				coreWidth = 0.42,
				glowWidth = 2.8,
				shellAlpha = 0.5,
				coreAlpha = 0.03,
				glowAlpha = 0.55,
			},
			-- Rune circle (flat Beam discs, SpellTextureDefs key): `feet` on the ground under the caster (only with a usable
			-- groundY, latched where the cast began), `tip` small at the staff tip facing the shot.
			runeDiscs = {
				feet = {
					texture = "spell_rune_arcane",
					diameter = 8,
					spin = -0.8,
					color0 = WHITE,
					color1 = glow,
					transparency = 0.1,
				},
				tip = {
					texture = "spell_rune_arcane",
					diameter = 2.6,
					offset = 0.9,
					spin = 2.4,
					color0 = WHITE,
					color1 = accent,
					transparency = 0.1,
				},
				fade = 0.3, -- seconds after the release until the tip rune is gone
				afterglow = 0.7, -- seconds after the release until the feet rune has faded out
			},
			core = { growSize = 3.2, haloSize = 6.5 }, -- multiples of the catalogue nodeSize at the end of the charge
			shells = { inner = WHITE, outer = glow, flash = WHITE },
			shellSizes = { inner0 = 2, inner1 = 8, outer0 = 2.5, outer1 = 10 },
			ring = { radius0 = 1, radius1 = 14, width = 1.6, color0 = core, color1 = glow },
		}
	end
	local emitters = {
		{
			name = "MoonSuck",
			phase = "cast",
			host = "gather",
			spec = e({
				texture = "sparkle",
				rate = 70,
				lifetime = range(0.2, 0.3),
				speed = range(7, 10),
				size0 = 0.45,
				size1 = 0.08,
				transparency0 = 0,
				color0 = SILVER_BLUE,
				color1 = core,
				shape = "Sphere",
				shapeStyle = "Surface",
				inward = true,
				transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
			}),
		},
		{
			name = "MoonGlow",
			phase = "cast",
			host = "body",
			spec = e({
				texture = "spell_glow",
				rotation = UPRIGHT,
				brightness = 1.4,
				rate = 10,
				lifetime = range(0.3, 0.4),
				size0 = 1.6,
				size1 = 4.5,
				color0 = glow,
				color1 = SILVER_BLUE,
				sizeKeys = seq(0, 1.6, 1, 4.5),
				transparencyKeys = seq(0, 0.6, 0.5, 0.5, 1, 1),
			}),
		},
		{
			name = "MoonImplosion",
			phase = "cast",
			host = "body",
			spec = e({
				texture = "implosion",
				rate = 3,
				lifetime = range(0.35, 0.4),
				size0 = 6,
				size1 = 0.8,
				color0 = SILVER_BLUE,
				color1 = PALE,
				rotSpeed = range(-70, 70),
				sizeKeys = seq(0, 6, 1, 0.8),
				transparencyKeys = seq(0, 1, 0.15, 0.3, 0.8, 0.4, 1, 1),
			}),
		},
		{
			name = "MoonFlash",
			phase = "release",
			host = "body",
			spec = e({
				texture = "core",
				burst = 2,
				lifetime = range(0.07, 0.12),
				size0 = 6,
				size1 = 9,
				transparency0 = 0.15,
				color0 = WHITE,
				color1 = SILVER_BLUE,
				zOffset = 1,
			}),
		},
		{
			name = "MoonRecoil",
			phase = "release",
			host = "body",
			spec = e({
				texture = "spell_star",
				rotation = SPIN,
				brightness = 1.5,
				burst = 8,
				lifetime = range(0.3, 0.5),
				speed = range(8, 16),
				spread = 180,
				size0 = 1.1,
				size1 = 0.15,
				transparency0 = 0,
				color0 = PALE,
				color1 = SILVER_BLUE,
				drag = 1.2,
			}),
		},
		{
			name = "MoonDust",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "sparkle",
				rate = 22,
				lifetime = range(0.5, 0.8),
				speed = range(0.5, 2),
				spread = 25,
				size0 = 0.3,
				size1 = 0.04,
				transparency0 = 0,
				color0 = PALE,
				color1 = SILVER_BLUE,
				drag = 1,
				direction = "Back",
			}),
		},
		{
			name = "HornSparks",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "spell_spark",
				rotation = SPARK_ROT,
				brightness = 1.8,
				orientation = "VelocityParallel",
				squash = -1,
				rate = 16,
				lifetime = range(0.35, 0.6),
				speed = range(3, 8),
				spread = 40,
				size0 = 0.9,
				size1 = 0.15,
				transparency0 = 0,
				color0 = core,
				color1 = MIST,
				drag = 1.6,
				direction = "Back",
			}),
		},
		{
			-- silver glints shed by the blade
			name = "MoonGlints",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "spell_star",
				rotation = SPIN,
				brightness = 1.5,
				rate = 8,
				lifetime = range(0.4, 0.7),
				speed = range(1, 4),
				spread = 70,
				size0 = 1,
				size1 = 0.2,
				transparency0 = 0.05,
				color0 = PALE,
				color1 = SILVER_BLUE,
				rotSpeed = range(-80, 80),
				drag = 1.2,
				direction = "Back",
			}),
		},
		{
			name = "MoonMist",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "boom",
				rate = 9,
				lifetime = range(0.9, 1.3),
				speed = range(0.3, 1),
				spread = 25,
				size0 = 2,
				size1 = 6,
				transparency0 = 0.75,
				color0 = MIST,
				color1 = DUST,
				lightEmission = 0.35,
				lightInfluence = 0.2,
				rotSpeed = range(-25, 25),
				sizeKeys = seq(0, 2, 1, 6),
				transparencyKeys = seq(0, 1, 0.15, 0.75, 1, 1),
				drag = 1.5,
				zOffset = -0.5,
				direction = "Back",
			}),
		},
		{
			name = "MoonHeadGlow",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "spell_glow",
				rotation = UPRIGHT,
				brightness = 1.4,
				rate = 14,
				lifetime = range(0.1, 0.14),
				size0 = 4,
				size1 = 2.6,
				transparency0 = 0.4,
				color0 = SILVER_BLUE,
				color1 = glow,
				zOffset = 0.6,
			}),
		},
		{
			name = "MoonImpactFlash",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "core",
				burst = 1,
				lifetime = range(0.07, 0.1),
				size0 = 3,
				size1 = 4.5,
				transparency0 = 0.72,
				transparency1 = 0.88,
				color0 = MIST,
				color1 = MIST,
				zOffset = 2,
			}),
		},
		{
			name = "MoonImpactSprites",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "spell_star",
				rotation = SPIN,
				brightness = 1.5,
				burst = 4,
				lifetime = range(0.12, 0.2),
				size0 = 3,
				size1 = 5,
				transparency0 = 0.55,
				color0 = SILVER_BLUE,
				color1 = MIST,
				rotSpeed = range(-90, 90),
				zOffset = 1.5,
			}),
		},
		{
			name = "MoonShock",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "spell_ring",
				rotation = UPRIGHT,
				brightness = 1.3,
				burst = 1,
				lifetime = range(0.35, 0.45),
				size0 = 2,
				size1 = 24,
				transparency0 = 0.15,
				color0 = SILVER_BLUE,
				color1 = glow,
				sizeKeys = seq(0, 2, 0.2, 10, 1, 24),
				transparencyKeys = seq(0, 0.15, 0.5, 0.55, 1, 1),
				zOffset = 1,
			}),
		},
		{
			name = "MoonSparks",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "spell_spark",
				rotation = SPARK_ROT,
				brightness = 1.8,
				burst = 22,
				lifetime = range(0.4, 0.75),
				speed = range(20, 40),
				spread = 180,
				size0 = 1.5,
				size1 = 0.25,
				transparency0 = 0,
				color0 = PALE,
				color1 = SILVER_BLUE,
				accel = vec(0, -30, 0),
				drag = 0.6,
				orientation = "VelocityParallel",
				squash = -1.2,
			}),
		},
		{
			-- afterglow: silver glints drift up from the hit
			name = "MoonImpactGlints",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "spell_star",
				rotation = SPIN,
				brightness = 1.5,
				burst = 8,
				lifetime = range(0.7, 1.1),
				speed = range(3, 9),
				spread = 180,
				size0 = 1.1,
				size1 = 0.2,
				transparency0 = 0.05,
				color0 = PALE,
				color1 = SILVER_BLUE,
				rotSpeed = range(-60, 60),
				accel = vec(0, 2.5, 0),
				drag = 1.4,
			}),
		},
		{
			name = "MoonMotes",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "sparkle",
				burst = 12,
				lifetime = range(0.7, 1.2),
				speed = range(4, 12),
				spread = 180,
				size0 = 0.35,
				size1 = 0.04,
				transparency0 = 0,
				color0 = PALE,
				color1 = MIST,
				accel = vec(0, 2, 0),
				drag = 1.5,
			}),
		},
		{
			name = "MoonResidue",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "boom",
				rate = 10,
				burst = 3,
				lifetime = range(0.6, 0.9),
				speed = range(1, 3),
				spread = 30,
				size0 = 1.4,
				size1 = 5,
				transparency0 = 0.7,
				color0 = MIST,
				color1 = DUST,
				lightEmission = 0.35,
				lightInfluence = 0.2,
				sizeKeys = seq(0, 1.4, 1, 5),
				transparencyKeys = seq(0, 1, 0.15, 0.7, 1, 1),
				accel = vec(0, 1.2, 0),
				drag = 1,
			}),
		},
		{
			name = "MoonDustRing",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "smoke",
				burst = 8,
				lifetime = range(0.5, 0.8),
				speed = range(8, 14),
				size0 = 1.6,
				size1 = 5,
				transparency0 = 0.65,
				color0 = DUST,
				color1 = MIST,
				lightEmission = 0.2,
				shape = "Disc",
				shapeStyle = "Surface",
			}),
		},
	}
	return {
		emitters = emitters,
		lights = {
			body = { range = 22, brightness = 3.2, color = SILVER_BLUE, flicker = 0.1 },
			impact = { range = 14, brightness = 1.6, color = MIST, flicker = 0 },
		},
		-- The crescent blade: two flat textured discs in the plane of the flight (a soft wide glow under a sharp bright
		-- crescent, SpellTextureDefs key spell_crescent) over a thin bright edge of blocks (the arc of the catalogue, kept
		-- as the visible fallback while the texture loads). `angle` (radians) turns the discs in their plane: the one number
		-- to change if a Studio check shows the convex edge of the sprite not leading.
		crescent = {
			scale = 1.7,
			thickness = 0.12,
			coreTransparency = 0.3,
			angle = 0,
			-- size = half-extent in multiples of the scaled arc radius
			sharp = {
				texture = "spell_crescent",
				size = 1.05,
				color0 = WHITE,
				color1 = PALE,
				transparency = 0.04,
			},
			soft = {
				texture = "spell_crescent",
				size = 1.55,
				color0 = SILVER_BLUE,
				color1 = glow,
				transparency = 0.5,
			},
		},
		-- Luminous tapered trail behind the blade (tail along +Z of the body).
		trail = {
			shape = { midFrac = 0.35, tipExtend = 0.4, flickerWidth = 0.12, flickerAlpha = 0.12 },
			width = 1.1,
			chargeLength = 1.5,
			length = 7,
			shellWidth = 1.5,
			coreWidth = 0.5,
			glowWidth = 2.6,
		},
		runeDiscs = {
			feet = {
				texture = "spell_rune_moon",
				diameter = 7.5,
				spin = -0.7,
				color0 = WHITE,
				color1 = SILVER_BLUE,
				transparency = 0.1,
			},
			tip = {
				texture = "spell_rune_moon",
				diameter = 2.4,
				offset = 0.8,
				spin = 2,
				color0 = WHITE,
				color1 = SILVER_BLUE,
				transparency = 0.1,
			},
			fade = 0.25,
			afterglow = 0.7,
		},
		-- Horn ribbons: one trail per tip of the crescent.
		horns = { lifetime = 0.4, color0 = WHITE, color1 = MIST },
		orbit = { count = 4, radius = 1.2, speed = 3.4, size = 0.28 },
		colours = { core = PALE, edge = SILVER_BLUE, halo = glow, mist = MIST },
		shells = { inner = MIST, outer = MIST, flash = SILVER_BLUE, dim = 0.12 },
		shellSizes = { inner0 = 1.2, inner1 = 3.5, outer0 = 1.5, outer1 = 5 },
		ring = { radius0 = 1, radius1 = 16, width = 2, color0 = SILVER_BLUE, color1 = glow },
	}
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- A ground rune needs a usable ground under the staff tip: finite, below the tip and at most `maxDrop` studs under it
-- (the caster stands there). Anything else (nil, NaN, above or far below the tip, e.g. a target on a ledge) gives nil: only
-- the sigil at the tip is shown. The caller's `groundY` is otherwise used unchanged.
BoltDefs.maxGroundDrop = 10

function BoltDefs.runeGround(groundY: any, tipY: number): number?
	if not finite(groundY) or not finite(tipY) then
		return nil
	end
	local y: number = groundY
	if y > tipY or tipY - y > BoltDefs.maxGroundDrop then
		return nil
	end
	return y
end

-- A copy of a taper shape ({ midFrac, tipExtend, flickerWidth, flickerAlpha }) with another tipExtend (the overlap of a
-- bolt segment). A non-finite or negative extension counts as 0.
function BoltDefs.withTipExtend(shape: any, tipExtend: number): any
	local copy: any = table.clone(shape)
	copy.tipExtend = if finite(tipExtend) and tipExtend > 0 then tipExtend else 0
	return copy
end

-- Phase value of a fade that starts at the release: 0 at the release, 1 after `seconds` (never below 0 or above 1).
function BoltDefs.fadeSince(since: number, seconds: number): number
	if not finite(since) or not finite(seconds) or seconds <= 0 then
		return 1
	end
	return math.clamp(since / seconds, 0, 1)
end

-- Sum over all emitters of rate * longest life + burst: an upper bound of the particles alive at once (hop emitters
-- count once per node: `hopNodes`).
function BoltDefs.particleBudget(spec: any, hopNodes: number): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		-- `fires` = how often a burst can be fired in one cast (the sky strike re-strikes), alive together in the worst case
		local each = (s.rate or 0) * s.lifetime.max + (s.burst or 0) * (item.fires or 1)
		sum += each * (if item.host == "hop" then hopNodes else 1)
	end
	return sum
end

-- The latest time (seconds after the hit) any timeline item ends.
function BoltDefs.timelineEnd(kind: string): number
	local latest = 0
	for _, value in pairs(BoltDefs.timeline[kind]) do
		latest = math.max(latest, value)
	end
	return latest
end

-- Returns a list of problems (empty when valid). `ember` = SpellEmberDefs; `hopNodes` = nodes of the longest storm path.
function BoltDefs.validate(
	kind: string,
	spec: any,
	ember: any,
	hopNodes: number,
	shared: { [string]: string }?,
	sharedFlipbooks: { [string]: boolean }?
): { string }
	local problems: { string } = {}
	if shared ~= nil then
		ember.sharedProblems(shared, sharedFlipbooks or {}, problems)
	end
	local limits = BoltDefs.limits[kind]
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
	for _, item in ipairs(spec.emitters) do
		ember.emitterProblems(
			item,
			BoltDefs.PHASES[kind],
			BoltDefs.HOSTS[kind],
			limits,
			problems,
			nil,
			shared,
			sharedFlipbooks
		)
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
	-- Flat discs (runes, crescent) are Beams, not emitters: their texture must be a shared key.
	local discs: { [string]: any } = {}
	for name, disc in pairs(spec.runeDiscs or {}) do
		discs["runeDiscs." .. name] = disc
	end
	for name, disc in
		pairs(if spec.crescent ~= nil then { sharp = spec.crescent.sharp, soft = spec.crescent.soft } else {})
	do
		discs["crescent." .. name] = disc
	end
	for name, disc in pairs(discs) do
		if type(disc) == "table" and (shared == nil or shared[disc.texture] == nil) then
			table.insert(problems, name .. ": texture is not a shared key")
		end
	end
	if BoltDefs.particleBudget(spec, hopNodes) > limits.maxParticles then
		table.insert(problems, "particle budget above the cap")
	end
	if BoltDefs.timelineEnd(kind) > limits.maxEnd then
		table.insert(problems, "timeline above the cap")
	end
	if kind == "storm" then
		local sky = BoltDefs.sky
		local last = 0
		for _, list in ipairs({ sky.strikes, sky.calmStrikes }) do
			if #list < 1 or #list > sky.maxStrikes then
				table.insert(problems, "sky strike count is invalid")
			end
			for _, at in ipairs(list) do
				if not finite(at) or at < 0 then
					table.insert(problems, "sky strike time is invalid")
				else
					last = math.max(last, at)
				end
			end
		end
		if last > sky.maxAfterHit or not finite(sky.show) or sky.show <= 0 or sky.show > 0.2 then
			table.insert(problems, "sky strike schedule above the cap")
		end
		local forks = math.min(BoltDefs.maxLegs * spec.fork.perLeg, limits.maxForks)
		if BoltDefs.stormBeamBudget(BoltDefs.maxLegs, BoltDefs.maxSegsPerLeg, forks) > limits.maxBeams then
			table.insert(problems, "beam budget above the cap")
		end
	end
	local shake, colour = BoltDefs.shake[kind], BoltDefs.colour[kind]
	for _, field in ipairs({ "peak", "duration", "near", "far" }) do
		if not finite(shake[field]) or shake[field] < 0 then
			table.insert(problems, "shake." .. field .. " is invalid")
		end
	end
	if shake.peak > 1.2 or shake.duration > 0.6 then
		table.insert(problems, "shake above the cap")
	end
	if not finite(colour.peak) or colour.peak > 0.8 or colour.duration > 0.8 then
		table.insert(problems, "colour pulse above the cap")
	end
	return problems
end

return BoltDefs
