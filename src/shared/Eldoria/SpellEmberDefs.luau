--!strict
-- Data of the ember_lance visual (client presentation only): engine texture allowlist, emitter specs, timeline, light,
-- camera shake and colour pulse numbers, caps and validation. Pure data: no requires, no engine globals, loadable under
-- Lune. The element palette is given to build() (SpellFxDefs.elements.fire). VISUAL ONLY: no damage or targeting.
-- See docs/FX-KIT.md (section "ember_lance").
--
-- Texture note: the engine-shipped rbxasset://textures/particles/ files below are UNDOCUMENTED paths. A missing file
-- fails silently (an invisible particle), so every layer that matters also has a legacy sprite underneath it (the
-- three sprites SpellFxDefs.textures already uses).

export type Rgb = { r: number, g: number, b: number }

local EmberDefs = {}

local PREFIX = "rbxasset://textures/particles/"

-- The explicit allowlist of engine files this visual may use (tests compare against it).
EmberDefs.ENGINE_TEXTURES = table.freeze({
	PREFIX .. "explosion01_core_main.dds",
	PREFIX .. "explosion01_shockwave_main.dds",
	PREFIX .. "explosion01_smoke_main.dds",
	PREFIX .. "explosion01_implosion_main.dds",
	PREFIX .. "fire_main.dds",
	PREFIX .. "fire_sparks_main.dds",
	PREFIX .. "forcefield_vortex_main.dds",
	PREFIX .. "forcefield_glow_main.dds",
	PREFIX .. "sparkles_main.dds",
})
-- The legacy sprite of SpellFxDefs.textures that is not in the list above (kept as the layer underneath).
EmberDefs.LEGACY_TEXTURE = PREFIX .. "smoke_main.dds"

EmberDefs.textures = {
	sparkle = PREFIX .. "sparkles_main.dds",
	flame = PREFIX .. "fire_main.dds",
	smoke = PREFIX .. "smoke_main.dds", -- legacy underlay
	core = PREFIX .. "explosion01_core_main.dds",
	shockwave = PREFIX .. "explosion01_shockwave_main.dds",
	boom = PREFIX .. "explosion01_smoke_main.dds",
	implosion = PREFIX .. "explosion01_implosion_main.dds",
	embers = PREFIX .. "fire_sparks_main.dds",
	vortex = PREFIX .. "forcefield_vortex_main.dds",
	glow = PREFIX .. "forcefield_glow_main.dds",
} :: { [string]: string }

-- Own textures (procedural work of tools/gen/fx_spell_textures.py, uploaded with the owner's approval; ids and SHA-256
-- in assets/catalog/roblox-asset-ids.md). A SEPARATE map: EmberDefs.textures above stays built-in only and is what the
-- other spells use. Only the ember_lance passes this map to emitterProblems/validate and merges it into its sprite map.
-- A texture that fails to load is invisible, so the key effects keep an engine-sprite layer underneath.
EmberDefs.ownTextures = {
	flameBook = "rbxassetid://90638186830010", -- ember_flame_flipbook.png, 4x4, base at the frame bottom
	fireBook = "rbxassetid://97887309341318", -- ember_fireball_flipbook.png, 4x4
	smokeBook = "rbxassetid://128878440204294", -- ember_smoke_flipbook.png, 4x4
	glowTex = "rbxassetid://108504562238966", -- ember_glow.png
	sparkTex = "rbxassetid://103036689939279", -- ember_spark.png, vertical streak, head up
	ringTex = "rbxassetid://81489707657787", -- ember_ring.png
	runeTex = "rbxassetid://89916287911667", -- ember_rune_v2.png (Beam discs, not particles)
} :: { [string]: string }
-- The sheets: Grid4x4 flipbooks, every other own texture is a single image.
EmberDefs.FLIPBOOK_KEYS =
	table.freeze({ flameBook = true, fireBook = true, smokeBook = true } :: { [string]: boolean })
EmberDefs.MAX_BRIGHTNESS = 4
-- Rotation (degrees) of the velocity-aligned spark streaks: the sprite is a vertical streak, head up. If a Studio check
-- shows the streaks sideways, change only this number (90 or -90).
EmberDefs.SPARK_ROTATION = 0

-- Hard caps per lance (tests count the real instances against them).
EmberDefs.limits = {
	maxParticles = 500, -- upper bound of alive particles: sum of rate * longest life + bursts
	maxParts = 30,
	maxLights = 2,
	maxParticleLife = 2.4,
	burstSeconds = 2.8, -- the catalogue burst phase; debris, colour, scorch and shake end inside it
	maxEndOfBurst = 2.6, -- every timeline item ends before this (seconds after the impact)
}

-- The lance body is drawn with tapered Beams (two per layer, meeting at the widest point), built backwards (+Z) from the
-- tip. chargeLength is the longest tail while charging and at release: it must stay shorter than the gap between the
-- staff tip and the caster's body, so the lance never reaches through the caster. In flight the tail grows by the
-- distance travelled, up to the catalogue length.
EmberDefs.lance = {
	chargeLength = 2.0, -- studs, longest tail behind the source while charging
	minLength = 0.3, -- studs, the lance starts short
	tipExtend = 1.7, -- studs the point reaches beyond the tip balls
	midFrac = 0.3, -- widest point, as a fraction of the length measured from the tip
	coreWidth = 0.42, -- x catalogue width
	shellWidth = 1.15, -- x catalogue width
	flickerWidth = 0.12, -- fraction of width, per frame
	flickerAlpha = 0.12,
}

-- Tail length of the lance. grow = 0..1 charge progress (before release), travelled = studs since the release (nil while
-- charging), full = catalogue length. Charging: minLength -> chargeLength. Flight: chargeLength + travelled, capped at
-- full, so the tail is never more than chargeLength behind the source and the value is continuous at the release.
function EmberDefs.lanceLength(grow: number, travelled: number?, full: number): number
	local l = EmberDefs.lance
	local top = math.min(full, l.chargeLength)
	if travelled == nil then
		return l.minLength + (top - l.minLength) * math.clamp(grow, 0, 1)
	end
	return math.min(full, top + math.max(0, travelled))
end

-- Seconds after the impact.
EmberDefs.timeline = {
	hotFlash = 0.1,
	shellInner = 0.2, -- the sphere shells are only a faint, small glow; the particles carry the burst
	shellOuter = 0.28,
	shockwave = 0.5,
	debrisMax = 1.7,
	lingerFire = 1.0,
	smokeColumn = 1.5,
	light = 1.2,
	scorchHold = 1.4,
	scorchEnd = 2.5,
}

-- Camera shake (studs, seconds) and the warm colour pulse. near/far in studs from the effect to the camera.
EmberDefs.shake = {
	impact = { peak = 1.0, duration = 0.5, near = 25, far = 110 }, -- the only shake of the lance (no recoil shake)
}
EmberDefs.colour = {
	tint = { r = 1.0, g = 0.8, b = 0.6 },
	peak = 0.8,
	attack = 0.05,
	duration = 0.6,
	brightness = 0.07,
	contrast = 0.14,
	saturation = 0.12,
	near = 30,
	far = 90,
}

local function range(min: number, max: number): { min: number, max: number }
	return { min = min, max = max }
end
local function vec(x: number, y: number, z: number): { x: number, y: number, z: number }
	return { x = x, y = y, z = z }
end

-- seq(t0, v0, t1, v1, ...) -> { { time, value } }
local function seq(...: number): { { time: number, value: number } }
	local list = { ... }
	local out = {}
	for i = 1, #list, 2 do
		table.insert(out, { time = list[i], value = list[i + 1] })
	end
	return out
end

local function cseq(...: any): { { time: number, color: Rgb } }
	local list = { ... }
	local out = {}
	for i = 1, #list, 2 do
		table.insert(out, { time = list[i], color = list[i + 1] })
	end
	return out
end

local EXTRA = {
	"rotSpeed",
	"shape",
	"shapeStyle",
	"inward",
	"orientation",
	"squash",
	"sizeKeys",
	"transparencyKeys",
	"colorKeys",
	"drag",
	"zOffset",
	"direction",
	"rotation",
	"flipbook", -- own flipbook sheets only: { layout, mode, framerate }
	"brightness", -- ParticleEmitter.Brightness, required on every own-texture layer
}

-- A full SpellFxDefs-style emitter spec (every base field filled) plus the optional extras.
local function e(o: any): any
	local spec: any = {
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
		lightEmission = if o.lightEmission ~= nil then o.lightEmission else 1,
		lightInfluence = o.lightInfluence or 0,
		accel = o.accel or vec(0, 0, 0),
	}
	for _, key in ipairs(EXTRA) do
		spec[key] = o[key]
	end
	return spec
end

export type Item = { name: string, phase: string, host: string, spec: any }

EmberDefs.PHASES = table.freeze({ "cast", "release", "flight", "impact" })
EmberDefs.HOSTS = table.freeze({ "gather", "body", "impact" })

local WHITE: Rgb = { r = 1, g = 0.97, b = 0.86 }
local UPRIGHT = range(0, 0)
local SPARK_ROT = range(EmberDefs.SPARK_ROTATION, EmberDefs.SPARK_ROTATION)
-- Roblox ParticleEmitter: FlipbookLayout Grid4x4, FlipbookMode OneShot (the 16 frames play once over the particle's life).
local BOOK = { layout = "Grid4x4", mode = "OneShot", framerate = range(1, 1) }
local ASH: Rgb = { r = 0.1, g = 0.09, b = 0.09 }
local DUST: Rgb = { r = 0.38, g = 0.25, b = 0.15 }

-- pal = the fire palette { core, glow, accent, deep }. Returns the whole spec of one lance.
function EmberDefs.build(pal: { [string]: Rgb }): any
	local core, glow, accent, deep = pal.core, pal.glow, pal.accent, pal.deep
	local fireColours = cseq(0, WHITE, 0.25, core, 0.55, glow, 1, deep)
	local emitters: { Item } = {
		-- Cast: ember streaks sucked inward (own spark), engine motes and implosion, glow that grows into a hot core.
		{
			name = "CastSuck",
			phase = "cast",
			host = "gather",
			spec = e({
				texture = "sparkTex",
				rate = 110,
				lifetime = range(0.2, 0.3),
				speed = range(9, 12),
				size0 = 1.8,
				size1 = 0.5,
				transparency0 = 0,
				color0 = WHITE,
				color1 = accent,
				shape = "Sphere",
				shapeStyle = "Surface",
				inward = true,
				orientation = "VelocityParallel",
				rotation = SPARK_ROT,
				brightness = 2,
				transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
			}),
		},
		{
			name = "CastMotes",
			phase = "cast",
			host = "gather",
			spec = e({
				texture = "sparkle",
				rate = 40,
				lifetime = range(0.2, 0.3),
				speed = range(9, 12),
				size0 = 0.5,
				size1 = 0.1,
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
			name = "CastImplosion",
			phase = "cast",
			host = "body",
			spec = e({
				texture = "implosion",
				rate = 5,
				lifetime = range(0.45, 0.5),
				size0 = 7,
				size1 = 0.8,
				color0 = glow,
				color1 = core,
				rotSpeed = range(-80, 80),
				sizeKeys = seq(0, 7, 1, 0.8),
				transparencyKeys = seq(0, 1, 0.15, 0.25, 0.8, 0.35, 1, 1),
			}),
		},
		{
			name = "CastGlow",
			phase = "cast",
			host = "body",
			spec = e({
				texture = "glow",
				rate = 12,
				lifetime = range(0.35, 0.45),
				size0 = 1.2,
				size1 = 3,
				color0 = glow,
				color1 = accent,
				sizeKeys = seq(0, 1.2, 1, 3),
				transparencyKeys = seq(0, 0.7, 0.5, 0.6, 1, 1),
			}),
		},
		{
			name = "CastCoreGlow",
			phase = "cast",
			host = "body",
			spec = e({
				texture = "glowTex",
				rate = 8,
				lifetime = range(0.35, 0.45),
				size0 = 0.8,
				size1 = 3,
				color0 = WHITE,
				color1 = glow,
				rotation = UPRIGHT,
				brightness = 1,
				sizeKeys = seq(0, 0.8, 0.7, 2.2, 1, 3),
				transparencyKeys = seq(0, 0.85, 0.4, 0.5, 1, 1),
				zOffset = 0.4,
			}),
		},
		-- Release: spark burst, flash and a small ring at the muzzle.
		{
			name = "RecoilSparks",
			phase = "release",
			host = "body",
			spec = e({
				texture = "sparkTex",
				burst = 26,
				lifetime = range(0.3, 0.6),
				speed = range(12, 26),
				spread = 180,
				size0 = 1.6,
				size1 = 0.3,
				transparency0 = 0,
				color0 = WHITE,
				color1 = accent,
				drag = 1.2,
				accel = vec(0, -10, 0),
				orientation = "VelocityParallel",
				rotation = SPARK_ROT,
				brightness = 2,
			}),
		},
		{
			name = "RecoilFlash",
			phase = "release",
			host = "body",
			spec = e({
				texture = "core",
				burst = 3,
				lifetime = range(0.08, 0.14),
				size0 = 6,
				size1 = 9,
				transparency0 = 0.1,
				color0 = WHITE,
				color1 = glow,
				zOffset = 1,
			}),
		},
		{
			name = "RecoilRing",
			phase = "release",
			host = "body",
			spec = e({
				texture = "ringTex",
				burst = 2,
				lifetime = range(0.22, 0.3),
				size0 = 2,
				size1 = 11,
				transparency0 = 0.05,
				color0 = WHITE,
				color1 = glow,
				rotation = range(0, 360),
				brightness = 1.6,
				sizeKeys = seq(0, 2, 0.3, 7, 1, 11),
				transparencyKeys = seq(0, 0.05, 0.5, 0.3, 1, 1),
				zOffset = 1,
			}),
		},
		-- Flight: flame flipbook trail over the engine flames, own spark streaks, flipbook smoke wake, glow at the head.
		-- One coherent streak: velocity-aligned tongues (tip backward along the lance), two sizes and lifetimes, random
		-- small rotation, overlapping.
		{
			name = "FlameTongue",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "flameBook",
				rate = 90,
				lifetime = range(0.3, 0.44),
				speed = range(7, 12),
				spread = 5,
				size0 = 5,
				size1 = 5,
				transparency0 = 0.05,
				color0 = WHITE,
				color1 = glow,
				orientation = "VelocityParallel",
				rotation = SPARK_ROT,
				brightness = 1.5,
				flipbook = BOOK,
				sizeKeys = seq(0, 3.2, 0.3, 5.5, 1, 4),
				transparencyKeys = seq(0, 0.05, 0.6, 0.15, 1, 1),
				colorKeys = cseq(0, WHITE, 0.6, WHITE, 1, accent),
				drag = 2,
				direction = "Back",
				zOffset = 0.3,
			}),
		},
		{
			name = "FlameTongueSmall",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "flameBook",
				rate = 50,
				lifetime = range(0.2, 0.34),
				speed = range(3, 8),
				spread = 16,
				size0 = 3,
				size1 = 3,
				transparency0 = 0.1,
				color0 = accent,
				color1 = deep,
				orientation = "VelocityParallel",
				rotation = SPARK_ROT,
				brightness = 1.3,
				flipbook = BOOK,
				sizeKeys = seq(0, 2, 0.3, 3.4, 1, 2.2),
				transparencyKeys = seq(0, 0.1, 0.6, 0.25, 1, 1),
				drag = 1.5,
				direction = "Back",
			}),
		},
		{
			name = "FlameCore",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "flame",
				rate = 40,
				lifetime = range(0.16, 0.26),
				speed = range(0, 2),
				spread = 8,
				size0 = 1.2,
				size1 = 0.3,
				transparency0 = 0.15,
				color0 = core,
				color1 = glow,
				rotSpeed = range(-150, 150),
				sizeKeys = seq(0, 1.2, 0.4, 2.0, 1, 0.3),
				transparencyKeys = seq(0, 0.15, 0.6, 0.35, 1, 1),
				colorKeys = fireColours,
				zOffset = 0.2,
			}),
		},
		{
			name = "FlameBody",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "flame",
				rate = 50,
				lifetime = range(0.3, 0.5),
				speed = range(2, 5),
				spread = 22,
				size0 = 1.8,
				size1 = 0.5,
				transparency0 = 0.25,
				color0 = accent,
				color1 = deep,
				rotSpeed = range(-120, 120),
				sizeKeys = seq(0, 1.8, 0.3, 2.8, 1, 0.5),
				transparencyKeys = seq(0, 0.25, 0.5, 0.4, 1, 1),
				colorKeys = fireColours,
				accel = vec(0, 3, 0),
				drag = 2,
				direction = "Back",
			}),
		},
		{
			name = "EmberSparks",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "sparkTex",
				rate = 44,
				lifetime = range(0.6, 1.1),
				speed = range(6, 14),
				spread = 38,
				size0 = 1.5,
				size1 = 0.2,
				transparency0 = 0,
				color0 = WHITE,
				color1 = deep,
				accel = vec(0, 5, 0),
				drag = 2.2,
				direction = "Back",
				orientation = "VelocityParallel",
				rotation = SPARK_ROT,
				brightness = 2,
				colorKeys = cseq(0, WHITE, 0.3, accent, 1, deep),
			}),
		},
		{
			name = "EmberTiny",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "sparkle",
				rate = 28,
				lifetime = range(0.5, 0.9),
				speed = range(1, 4),
				spread = 180,
				size0 = 0.22,
				size1 = 0.03,
				transparency0 = 0,
				color0 = accent,
				color1 = glow,
				accel = vec(0, 3, 0),
				drag = 1.2,
			}),
		},
		{
			name = "SmokeWake",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "smokeBook",
				rate = 16,
				lifetime = range(0.8, 1.2),
				speed = range(0.5, 1.5),
				spread = 20,
				size0 = 2.4,
				size1 = 5,
				transparency0 = 0.55,
				color0 = WHITE,
				color1 = WHITE,
				lightEmission = 0.05,
				lightInfluence = 0.3,
				rotation = range(-25, 25),
				brightness = 1,
				flipbook = BOOK,
				sizeKeys = seq(0, 2.4, 1, 5),
				transparencyKeys = seq(0, 1, 0.15, 0.55, 1, 1),
				accel = vec(0, 1.5, 0),
				drag = 1.5,
				zOffset = -0.5,
				direction = "Back",
			}),
		},
		{
			name = "HeatUnderlay",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "smoke",
				rate = 24,
				lifetime = range(0.22, 0.32),
				size0 = 2.6,
				size1 = 1,
				transparency0 = 0.55,
				color0 = glow,
				color1 = deep,
				zOffset = -1,
			}),
		},
		{
			name = "HeadGlow",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "glow",
				rate = 24,
				lifetime = range(0.1, 0.14),
				size0 = 4.2,
				size1 = 2.6,
				transparency0 = 0.35,
				color0 = core,
				color1 = glow,
				zOffset = 0.6,
			}),
		},
		{
			name = "HeadGlowSoft",
			phase = "flight",
			host = "body",
			spec = e({
				texture = "glowTex",
				rate = 24,
				lifetime = range(0.1, 0.14),
				size0 = 6.5,
				size1 = 4,
				transparency0 = 0.3,
				color0 = WHITE,
				color1 = glow,
				rotation = UPRIGHT,
				brightness = 1.3,
				zOffset = 0.8,
			}),
		},
		-- Impact: hot flash and glow, fireball flipbooks over the engine fireball, lingering flame flipbook, own spark
		-- streaks, shock sprites and ring, flipbook smoke over the engine dust, rising embers.
		{
			name = "HotFlash",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "core",
				burst = 2,
				lifetime = range(0.07, 0.1),
				size0 = 22,
				size1 = 26,
				transparency0 = 0,
				transparency1 = 0.4,
				color0 = WHITE,
				color1 = core,
				zOffset = 2,
			}),
		},
		{
			name = "ImpactGlow",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "glowTex",
				burst = 2,
				lifetime = range(0.35, 0.5),
				size0 = 12,
				size1 = 26,
				transparency0 = 0.1,
				color0 = WHITE,
				color1 = glow,
				rotation = UPRIGHT,
				brightness = 1.3,
				sizeKeys = seq(0, 12, 0.3, 24, 1, 26),
				transparencyKeys = seq(0, 0.1, 0.4, 0.3, 1, 1),
				zOffset = 1.5,
			}),
		},
		{
			name = "FlashSprites",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "sparkle",
				burst = 5,
				lifetime = range(0.12, 0.2),
				size0 = 10,
				size1 = 16,
				transparency0 = 0.05,
				color0 = WHITE,
				color1 = accent,
				rotSpeed = range(-90, 90),
				zOffset = 1.5,
			}),
		},
		{
			name = "Fireball",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "flame",
				burst = 8,
				lifetime = range(0.5, 1.0),
				speed = range(6, 17),
				spread = 180,
				size0 = 2.5,
				size1 = 0.8,
				transparency0 = 0.1,
				color0 = core,
				color1 = deep,
				rotSpeed = range(-100, 100),
				sizeKeys = seq(0, 2.5, 0.25, 6.5, 1, 0.8),
				transparencyKeys = seq(0, 0.1, 0.5, 0.35, 1, 1),
				colorKeys = fireColours,
				accel = vec(0, 7, 0),
				drag = 2.8,
				zOffset = 0.5,
			}),
		},
		{
			name = "FireballCore",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "fireBook",
				burst = 3,
				lifetime = range(0.95, 1.15),
				speed = range(0, 1.5),
				spread = 30,
				size0 = 10,
				size1 = 18,
				transparency0 = 0,
				color0 = WHITE,
				color1 = WHITE,
				rotation = range(-10, 10),
				brightness = 1.4,
				flipbook = BOOK,
				sizeKeys = seq(0, 9, 0.35, 16, 1, 19),
				transparencyKeys = seq(0, 0.15, 0.3, 0, 0.8, 0.2, 1, 1),
				accel = vec(0, 3, 0),
				zOffset = 1,
			}),
		},
		{
			name = "FireballWisps",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "fireBook",
				burst = 9,
				lifetime = range(0.8, 1.1),
				speed = range(5, 16),
				spread = 180,
				size0 = 5,
				size1 = 10,
				transparency0 = 0.1,
				color0 = accent,
				color1 = deep,
				rotation = range(-12, 12),
				brightness = 1.2,
				flipbook = BOOK,
				sizeKeys = seq(0, 4, 0.4, 9, 1, 11),
				transparencyKeys = seq(0, 0.1, 0.5, 0.2, 1, 1),
				accel = vec(0, 5, 0),
				drag = 2.4,
				zOffset = 0.5,
			}),
		},
		{
			name = "FireLinger",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "flameBook",
				rate = 22,
				lifetime = range(0.6, 1.0),
				speed = range(1, 4),
				spread = 60,
				size0 = 4,
				size1 = 4,
				transparency0 = 0.1,
				color0 = WHITE,
				color1 = accent,
				rotation = range(-10, 10),
				brightness = 1.4,
				flipbook = BOOK,
				sizeKeys = seq(0, 3, 0.4, 5.5, 1, 4),
				transparencyKeys = seq(0, 0.1, 0.5, 0.25, 1, 1),
				accel = vec(0, 6, 0),
				drag = 1.5,
			}),
		},
		{
			name = "StretchSparks",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "sparkTex",
				burst = 56,
				lifetime = range(0.5, 1.1),
				speed = range(30, 60),
				spread = 180,
				size0 = 4,
				size1 = 0.6,
				transparency0 = 0,
				color0 = WHITE,
				color1 = deep,
				colorKeys = cseq(0, WHITE, 0.3, accent, 1, deep),
				accel = vec(0, -45, 0),
				drag = 0.6,
				orientation = "VelocityParallel",
				rotation = SPARK_ROT,
				brightness = 2,
			}),
		},
		{
			name = "EmberRise",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "sparkle",
				burst = 36,
				lifetime = range(1.0, 2.2),
				speed = range(8, 22),
				spread = 180,
				size0 = 0.4,
				size1 = 0.04,
				transparency0 = 0,
				color0 = accent,
				color1 = deep,
				accel = vec(0, 6, 0),
				drag = 1.6,
			}),
		},
		{
			name = "ShockSprite",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "shockwave",
				burst = 2,
				lifetime = range(0.4, 0.5),
				size0 = 3,
				size1 = 36,
				transparency0 = 0.1,
				color0 = core,
				color1 = glow,
				sizeKeys = seq(0, 3, 0.2, 14, 1, 36),
				transparencyKeys = seq(0, 0.1, 0.5, 0.5, 1, 1),
				zOffset = 1,
			}),
		},
		{
			name = "ShockRingTex",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "ringTex",
				burst = 1,
				lifetime = range(0.4, 0.5),
				size0 = 4,
				size1 = 44,
				transparency0 = 0,
				color0 = WHITE,
				color1 = glow,
				rotation = range(0, 360),
				brightness = 1.6,
				sizeKeys = seq(0, 4, 0.25, 22, 1, 44),
				transparencyKeys = seq(0, 0, 0.5, 0.35, 1, 1),
				zOffset = 1.2,
			}),
		},
		{
			name = "SmokeColumn",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "smokeBook",
				rate = 12,
				burst = 5,
				lifetime = range(1.6, 2.4),
				speed = range(3, 7),
				spread = 14,
				size0 = 6,
				size1 = 15,
				transparency0 = 0.45,
				color0 = WHITE,
				color1 = WHITE,
				lightEmission = 0.05,
				lightInfluence = 0.5,
				rotation = range(-25, 25),
				brightness = 1,
				flipbook = BOOK,
				sizeKeys = seq(0, 6, 0.5, 11, 1, 15),
				transparencyKeys = seq(0, 1, 0.12, 0.45, 1, 1),
				accel = vec(0, 2.2, 0),
				drag = 0.8,
			}),
		},
		{
			name = "SmokeBillow",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "smokeBook",
				burst = 4,
				lifetime = range(1.4, 1.9),
				speed = range(4, 9),
				spread = 80,
				size0 = 5,
				size1 = 12,
				transparency0 = 0.5,
				color0 = WHITE,
				color1 = WHITE,
				lightEmission = 0.05,
				lightInfluence = 0.5,
				rotation = range(-25, 25),
				brightness = 1,
				flipbook = BOOK,
				sizeKeys = seq(0, 4, 0.5, 9, 1, 12),
				transparencyKeys = seq(0, 1, 0.15, 0.5, 1, 1),
				accel = vec(0, 1.5, 0),
				drag = 1.4,
			}),
		},
		{
			name = "DustRing",
			phase = "impact",
			host = "impact",
			spec = e({
				texture = "smoke",
				burst = 14,
				lifetime = range(0.7, 1.3),
				speed = range(10, 18),
				size0 = 2,
				size1 = 7,
				transparency0 = 0.6,
				color0 = DUST,
				color1 = ASH,
				lightEmission = 0.1,
				shape = "Disc",
				shapeStyle = "Surface",
			}),
		},
	}
	return {
		emitters = emitters,
		lights = {
			body = { range = 26, brightness = 4.2, color = glow, flicker = 0.2 },
			impact = { range = 36, brightness = 6, color = accent, flicker = 0 },
		},
		-- Textured Beam discs (flat; no scene-lit Decal): the rune circle at the feet (or a sigil at the muzzle without
		-- groundY), a smaller one at the staff tip, the scorch rune and the shock ring disc at the impact.
		runeDiscs = {
			feet = {
				texture = "runeTex",
				diameter = 8.8,
				spin = -0.75,
				color0 = WHITE,
				color1 = accent,
				transparency = 0.05,
			},
			tip = {
				texture = "runeTex",
				diameter = 2.8,
				offset = 0.9,
				spin = 2.2,
				color0 = WHITE,
				color1 = glow,
				transparency = 0.05,
			},
			scorch = {
				texture = "runeTex",
				diameter = 9.5,
				color0 = WHITE,
				color1 = accent,
				transparency = 0.1,
				lift = 0.1,
			},
			shock = { texture = "ringTex", reach = 1.35, color0 = WHITE, color1 = glow, transparency = 0.05 },
		},
		runeRings = {
			outer = {
				radius = 3.4,
				width = 0.35,
				speed = 1.4,
				color0 = accent,
				color1 = glow,
				transparency = 0.05,
			},
			inner = {
				radius = 2.2,
				width = 0.25,
				speed = -2.2,
				color0 = core,
				color1 = accent,
				transparency = 0.1,
			},
		},
		ribbon = {
			count = 2,
			radius = 0.95,
			spin = 24,
			lifetime = 0.35,
			width = 0,
			color0 = WHITE,
			color1 = deep,
		},
		shockRing = { radius0 = 1, radius1 = 20, width = 2.6, color0 = core, color1 = glow },
		shellColours = { inner = WHITE, outer = glow, flash = WHITE },
		debris = {
			count = 8,
			minLife = 0.9,
			maxLife = 1.7,
			gravity = 55,
			color = { r = 0.16, g = 0.1, b = 0.07 },
			ember = glow,
		},
		scorch = { color = { r = 0.04, g = 0.03, b = 0.02 }, diameter = 7, transparency = 0.35 },
	}
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function sequenceProblem(list: any, valueKey: string): boolean
	if type(list) ~= "table" or #list < 2 then
		return true
	end
	local last = -1
	for index, key in ipairs(list) do
		if
			type(key) ~= "table"
			or not finite(key.time)
			or key.time < 0
			or key.time > 1
			or key.time <= last
		then
			return true
		end
		if valueKey == "value" and not finite(key.value) then
			return true
		end
		if valueKey == "color" and type(key.color) ~= "table" then
			return true
		end
		last = key.time
		if index == 1 and key.time ~= 0 then
			return true
		end
	end
	return list[#list].time ~= 1
end

-- Sum over all emitters of rate * longest life + burst: an upper bound of the particles alive at once.
function EmberDefs.particleBudget(spec: any): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		sum += (s.rate or 0) * s.lifetime.max + (s.burst or 0)
	end
	return sum
end

-- The shared emitter data helpers (SpellBoltDefs builds its specs with them instead of copying them).
EmberDefs.helpers = {
	e = e,
	seq = seq,
	cseq = cseq,
	range = range,
	vec = vec,
	finite = finite,
	sequenceProblem = sequenceProblem,
}

-- Appends the problems of one emitter item { name, phase, host, spec } (phases and hosts = the allowed names). Shared by
-- the ember and the bolt specs: same texture keys (EmberDefs.textures), same numeric bounds.
function EmberDefs.emitterProblems(
	item: any,
	phases: { string },
	hosts: { string },
	limits: any,
	problems: { string },
	own: { [string]: string }?, -- the own-texture map; only the ember_lance passes it
	shared: { [string]: string }?, -- SpellTextureDefs.textures (the shared own textures of the other spells)
	sharedFlipbooks: { [string]: boolean }? -- SpellTextureDefs.FLIPBOOK_KEYS
)
	local where = "emitters." .. tostring(item.name)
	local s = item.spec
	if not table.find(phases, item.phase) then
		table.insert(problems, where .. ": unknown phase")
	end
	if not table.find(hosts, item.host) then
		table.insert(problems, where .. ": unknown host")
	end
	local isShared = type(s.texture) == "string" and shared ~= nil and shared[s.texture] ~= nil
	local isOwn = isShared or (type(s.texture) == "string" and own ~= nil and own[s.texture] ~= nil)
	if type(s.texture) ~= "string" or (EmberDefs.textures[s.texture] == nil and not isOwn) then
		table.insert(problems, where .. ": unknown texture key")
	end
	if isOwn then
		if not finite(s.brightness) or s.brightness <= 0 or s.brightness > EmberDefs.MAX_BRIGHTNESS then
			table.insert(problems, where .. ".brightness must be in (0, " .. EmberDefs.MAX_BRIGHTNESS .. "]")
		end
		local r = s.rotation
		if type(r) ~= "table" or not finite(r.min) or not finite(r.max) or r.min > r.max then
			table.insert(problems, where .. ".rotation must be set explicitly on an own texture")
		end
		local book = s.flipbook
		if EmberDefs.FLIPBOOK_KEYS[s.texture] or (sharedFlipbooks ~= nil and sharedFlipbooks[s.texture]) then
			if
				type(book) ~= "table"
				or book.layout ~= "Grid4x4"
				or (book.mode ~= "OneShot" and book.mode ~= "Loop")
				or type(book.framerate) ~= "table"
				or not finite(book.framerate.min)
				or not finite(book.framerate.max)
				or book.framerate.min <= 0
				or book.framerate.min > book.framerate.max
			then
				table.insert(problems, where .. ": a flipbook texture needs a Grid4x4 flipbook")
			end
		elseif book ~= nil then
			table.insert(problems, where .. ": flipbook on a single-image texture")
		end
	elseif s.flipbook ~= nil or s.brightness ~= nil then
		table.insert(problems, where .. ": flipbook and brightness are only for own textures")
	end
	for _, field in ipairs({ "rate", "size0", "size1", "spread", "lightEmission", "lightInfluence" }) do
		if not finite(s[field]) or s[field] < 0 then
			table.insert(problems, where .. "." .. field .. " must be a finite number >= 0")
		end
	end
	if not finite(s.lifetime and s.lifetime.max) or s.lifetime.max > limits.maxParticleLife then
		table.insert(problems, where .. ": lifetime above the particle cap")
	elseif s.lifetime.min > s.lifetime.max or s.lifetime.min <= 0 then
		table.insert(problems, where .. ": lifetime range")
	end
	if (s.rate or 0) == 0 and (s.burst or 0) == 0 then
		table.insert(problems, where .. " emits nothing")
	end
	if s.burst ~= nil and (not finite(s.burst) or s.burst < 0 or s.burst > 100) then
		table.insert(problems, where .. ".burst must be in 0..100")
	end
	if s.drag ~= nil and (not finite(s.drag) or s.drag < 0 or s.drag > 20) then
		table.insert(problems, where .. ".drag must be in 0..20")
	end
	if s.zOffset ~= nil and (not finite(s.zOffset) or math.abs(s.zOffset) > 10) then
		table.insert(problems, where .. ".zOffset must be in -10..10")
	end
	if s.direction ~= nil and s.direction ~= "Back" and s.direction ~= "Top" then
		table.insert(problems, where .. ".direction must be Back or Top")
	end
	if s.squash ~= nil and (not finite(s.squash) or s.squash < -4 or s.squash > 4) then
		table.insert(problems, where .. ".squash must be in -4..4")
	end
	if s.sizeKeys ~= nil and sequenceProblem(s.sizeKeys, "value") then
		table.insert(problems, where .. ".sizeKeys is invalid")
	end
	if s.transparencyKeys ~= nil and sequenceProblem(s.transparencyKeys, "value") then
		table.insert(problems, where .. ".transparencyKeys is invalid")
	end
	if s.colorKeys ~= nil and sequenceProblem(s.colorKeys, "color") then
		table.insert(problems, where .. ".colorKeys is invalid")
	end
end

-- Problems of the shared texture map of SpellTextureDefs: every value an rbxassetid, no key shared with the built-in
-- sprites or with the ember_lance's own textures, and every flipbook key present in the map. Appended to `problems`.
function EmberDefs.sharedProblems(
	shared: { [string]: string },
	sharedFlipbooks: { [string]: boolean },
	problems: { string }
)
	for key, value in pairs(shared) do
		if type(value) ~= "string" or string.match(value, "^rbxassetid://%d+$") == nil then
			table.insert(problems, "shared textures." .. tostring(key) .. " must be an rbxassetid")
		end
		if EmberDefs.textures[key] ~= nil then
			table.insert(problems, "shared textures." .. tostring(key) .. " clashes with a built-in key")
		end
		if EmberDefs.ownTextures[key] ~= nil then
			table.insert(problems, "shared textures." .. tostring(key) .. " clashes with an ember own key")
		end
	end
	for key in pairs(sharedFlipbooks) do
		if shared[key] == nil then
			table.insert(problems, "shared flipbook " .. tostring(key) .. " is not a shared texture")
		end
	end
end

-- The latest time (seconds after the impact) any timeline item ends.
function EmberDefs.timelineEnd(): number
	local latest = 0
	for _, value in pairs(EmberDefs.timeline) do
		latest = math.max(latest, value)
	end
	return latest
end

-- Returns a list of problems (empty when valid).
function EmberDefs.validate(spec: any): { string }
	local problems: { string } = {}
	local limits = EmberDefs.limits
	for key, value in pairs(EmberDefs.textures) do
		if type(value) ~= "string" or string.find(value, PREFIX, 1, true) ~= 1 then
			table.insert(problems, "textures." .. tostring(key) .. " must be a built-in particle sprite")
		elseif not table.find(EmberDefs.ENGINE_TEXTURES, value) and value ~= EmberDefs.LEGACY_TEXTURE then
			table.insert(problems, "textures." .. tostring(key) .. " is not on the allowlist")
		end
	end
	local usedOwn: { [string]: boolean } = {}
	for key, value in pairs(EmberDefs.ownTextures) do
		if type(value) ~= "string" or string.match(value, "^rbxassetid://%d+$") == nil then
			table.insert(problems, "ownTextures." .. tostring(key) .. " must be an rbxassetid")
		end
		if EmberDefs.textures[key] ~= nil then
			table.insert(problems, "ownTextures." .. tostring(key) .. " clashes with a built-in key")
		end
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
		EmberDefs.emitterProblems(
			item,
			EmberDefs.PHASES,
			EmberDefs.HOSTS,
			limits,
			problems,
			EmberDefs.ownTextures
		)
		usedOwn[item.spec.texture] = true
	end
	for key in pairs(EmberDefs.ownTextures) do
		if not usedOwn[key] and key ~= "runeTex" then
			table.insert(problems, "ownTextures." .. key .. " is not used by any emitter")
		end
	end
	for name, disc in pairs(spec.runeDiscs) do
		if EmberDefs.ownTextures[disc.texture] == nil or EmberDefs.FLIPBOOK_KEYS[disc.texture] then
			table.insert(problems, "runeDiscs." .. name .. " needs a single-image own texture")
		end
	end
	if EmberDefs.particleBudget(spec) > limits.maxParticles then
		table.insert(problems, "particle budget above the cap")
	end
	if EmberDefs.timelineEnd() > limits.maxEndOfBurst or limits.maxEndOfBurst > limits.burstSeconds then
		table.insert(problems, "timeline does not fit into the burst phase")
	end
	if spec.debris.maxLife > EmberDefs.timeline.debrisMax then
		table.insert(problems, "debris outlives the timeline")
	end
	return problems
end

return EmberDefs
