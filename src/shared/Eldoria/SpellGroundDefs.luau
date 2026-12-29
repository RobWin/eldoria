--!strict
-- Data of the shard_rain and thorn_grasp visuals (client presentation only): emitter specs, timelines, lights, screen
-- effect numbers, caps and validation. Pure data: no requires, no engine globals, loadable under Lune. The emitter data
-- helpers, the sprite map (textures), the engine-texture allowlist and the per-emitter checks are the ones of SpellEmberDefs
-- and are handed in as `ember` (nothing is copied). VISUAL ONLY: no damage or targeting. See docs/FX-KIT.md ("Ground rigs").

export type Rgb = { r: number, g: number, b: number }

local GroundDefs = {}

GroundDefs.KINDS = table.freeze({ "shard", "thorn" })

-- Hard caps per cast (tests count the real instances; the particle caps stay below 62 x budget cost: 310 each).
GroundDefs.limits = {
	shard = { maxParticles = 280, maxLights = 2, maxParticleLife = 2.4, maxEnd = 0.7, maxParts = 64 },
	thorn = { maxParticles = 260, maxLights = 1, maxParticleLife = 2.4, maxEnd = 0.7, maxParts = 96 },
}

-- Seconds after the first impact / the start of the eruption (used by the rig; every value stays within maxEnd).
GroundDefs.timeline = {
	shard = { markIn = 0.45, lightFlash = 0.2 },
	thorn = { hotFlash = 0.1, shellInner = 0.25, shellOuter = 0.35, ring = 0.5, light = 0.6 },
}

-- One shake and one colour pulse per cast (the ScreenFx slots decide the rest).
GroundDefs.shake = {
	shard = { peak = 0.45, duration = 0.4, near = 25, far = 100 },
	thorn = { peak = 0.5, duration = 0.45, near = 25, far = 100 },
}
GroundDefs.colour = {
	shard = {
		tint = { r = 0.8, g = 0.92, b = 1.0 },
		peak = 0.45,
		attack = 0.06,
		duration = 0.5,
		brightness = 0.04,
		contrast = 0.08,
		saturation = 0.04,
		near = 30,
		far = 80,
	},
	thorn = {
		tint = { r = 0.7, g = 1.0, b = 0.65 },
		peak = 0.4,
		attack = 0.08,
		duration = 0.55,
		brightness = 0.03,
		contrast = 0.08,
		saturation = 0.1,
		near = 30,
		far = 80,
	},
}

GroundDefs.PHASES = table.freeze({
	shard = table.freeze({ "cast", "release", "cloud", "field", "impact", "residue" }),
	thorn = table.freeze({ "cast", "release", "field", "erupt", "vine", "crumble", "residue" }),
})
GroundDefs.HOSTS = table.freeze({
	shard = table.freeze({ "gather", "cloud", "field", "impact" }),
	thorn = table.freeze({ "gather", "field", "center", "vine" }),
})
-- Phases that are rate emitters (switched with setRate); the others are bursts fired once (or per impact / vine).
GroundDefs.RATE_PHASES = table.freeze({ "cast", "cloud", "field" })
-- Hosts that are moved and fired many times (one emitter set, many bursts): their bursts overlap, see particleBudget.
GroundDefs.MOVING_HOSTS = table.freeze({ "impact", "vine" })
-- Bright flashes that stay off under reduced motion.
GroundDefs.FLASHES = table.freeze({ "ReleaseFlash", "ShardFlash", "EruptFlash", "EruptSprites" })

local WHITE: Rgb = { r = 0.97, g = 0.99, b = 1 }
local ICE: Rgb = { r = 0.68, g = 0.86, b = 1 }
local ICE_PALE: Rgb = { r = 0.86, g = 0.95, b = 1 }
local ICE_DEEP: Rgb = { r = 0.3, g = 0.5, b = 0.78 }
local CLOUD: Rgb = { r = 0.62, g = 0.74, b = 0.9 }
local CLOUD_DARK: Rgb = { r = 0.38, g = 0.48, b = 0.66 }
local SOIL: Rgb = { r = 0.34, g = 0.25, b = 0.16 }
local DUST: Rgb = { r = 0.5, g = 0.42, b = 0.3 }
local LEAF: Rgb = { r = 0.45, g = 0.72, b = 0.24 }
local LEAF_DARK: Rgb = { r = 0.2, g = 0.46, b = 0.18 }
local SPORE: Rgb = { r = 0.82, g = 0.96, b = 0.55 }
local HAZE: Rgb = { r = 0.3, g = 0.5, b = 0.26 }

-- pal = the element palette { core, glow, accent, deep }; ember = SpellEmberDefs (helpers). Returns the whole spec.
function GroundDefs.build(kind: string, pal: { [string]: Rgb }, ember: any): any
	local h = ember.helpers
	local e, seq, range, vec = h.e, h.seq, h.range, h.vec
	local core, glow, deep = pal.core, pal.glow, pal.deep
	-- Own (shared) textures need an explicit rotation and a brightness; flipbooks play once over the particle's life.
	local ZERO = range(0, 0)
	local ANY = range(0, 360)
	local SPARK_ROT = range(ember.SPARK_ROTATION, ember.SPARK_ROTATION)
	local BOOK = { layout = "Grid4x4", mode = "OneShot", framerate = range(1, 1) }
	if kind == "shard" then
		local emitters = {
			{
				name = "FrostSuck",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "sparkle",
					rate = 40,
					lifetime = range(0.22, 0.3),
					speed = range(7, 10),
					size0 = 0.45,
					size1 = 0.08,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = core,
					shape = "Sphere",
					shapeStyle = "Surface",
					inward = true,
					transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
				}),
			},
			{
				name = "FrostCoreGlow",
				phase = "cast",
				host = "gather",
				spec = e({
					texture = "spell_glow",
					rate = 8,
					lifetime = range(0.3, 0.4),
					size0 = 1.2,
					size1 = 3.4,
					color0 = glow,
					color1 = ICE_PALE,
					rotation = ZERO,
					brightness = 1.4,
					sizeKeys = seq(0, 1.2, 1, 3.4),
					transparencyKeys = seq(0, 0.6, 0.5, 0.45, 1, 1),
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
					size0 = 6,
					size1 = 9,
					transparency0 = 0.15,
					color0 = WHITE,
					color1 = glow,
					zOffset = 1,
				}),
			},
			{
				name = "ReleaseFlakes",
				phase = "release",
				host = "gather",
				spec = e({
					texture = "spell_shard",
					burst = 10,
					lifetime = range(0.3, 0.5),
					speed = range(8, 16),
					spread = 180,
					size0 = 0.9,
					size1 = 0.12,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = ICE,
					drag = 1.2,
					rotation = ANY,
					rotSpeed = range(-240, 240),
					brightness = 1.3,
				}),
			},
			-- The cloud: a slow vortex, soft grey-blue mass and a drizzle of frost motes (all wide, low and soft).
			{
				name = "CloudVortex",
				phase = "cloud",
				host = "cloud",
				spec = e({
					texture = "vortex",
					rate = 5,
					lifetime = range(1.2, 1.8),
					size0 = 8,
					size1 = 18,
					transparency0 = 0.8,
					color0 = CLOUD,
					color1 = CLOUD_DARK,
					lightEmission = 0.3,
					lightInfluence = 0.3,
					rotSpeed = range(-40, 40),
					sizeKeys = seq(0, 8, 1, 18),
					transparencyKeys = seq(0, 1, 0.2, 0.7, 1, 1),
				}),
			},
			{
				name = "CloudMass",
				phase = "cloud",
				host = "cloud",
				spec = e({
					texture = "boom",
					rate = 7,
					lifetime = range(1.4, 1.9),
					speed = range(0.3, 1),
					size0 = 6,
					size1 = 14,
					transparency0 = 0.72,
					color0 = CLOUD,
					color1 = CLOUD_DARK,
					lightEmission = 0.25,
					lightInfluence = 0.4,
					rotSpeed = range(-20, 20),
					sizeKeys = seq(0, 6, 1, 14),
					transparencyKeys = seq(0, 1, 0.2, 0.72, 1, 1),
					drag = 1,
				}),
			},
			{
				name = "CloudFlakes",
				phase = "cloud",
				host = "cloud",
				spec = e({
					texture = "sparkle",
					rate = 14,
					lifetime = range(0.9, 1.2),
					speed = range(1, 4),
					spread = 40,
					size0 = 0.5,
					size1 = 0.08,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = ICE,
					accel = vec(0, -6, 0),
					drag = 0.6,
				}),
			},
			-- Ground mist and glints while the shards fall.
			{
				name = "FrostMist",
				phase = "field",
				host = "field",
				spec = e({
					texture = "boom",
					rate = 6,
					lifetime = range(1.5, 2),
					speed = range(0.3, 1.2),
					spread = 30,
					size0 = 2.5,
					size1 = 7,
					transparency0 = 0.75,
					color0 = ICE_PALE,
					color1 = CLOUD,
					lightEmission = 0.35,
					lightInfluence = 0.2,
					rotSpeed = range(-20, 20),
					sizeKeys = seq(0, 2.5, 1, 7),
					transparencyKeys = seq(0, 1, 0.2, 0.75, 1, 1),
					accel = vec(0, 0.8, 0),
					drag = 1,
				}),
			},
			{
				name = "FrostGlints",
				phase = "field",
				host = "field",
				spec = e({
					texture = "spell_star",
					rate = 8,
					lifetime = range(0.9, 1.3),
					speed = range(0.5, 2.5),
					spread = 60,
					size0 = 0.8,
					size1 = 0.1,
					transparency0 = 0,
					color0 = WHITE,
					color1 = ICE,
					accel = vec(0, 1.5, 0),
					drag = 1,
					rotation = ANY,
					rotSpeed = range(-90, 90),
					brightness = 1.6,
				}),
			},
			-- One set per landing shard (moved to the landing point before every burst).
			{
				name = "ShardFlash",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "core",
					burst = 1,
					lifetime = range(0.08, 0.12),
					size0 = 4,
					size1 = 7,
					transparency0 = 0.1,
					color0 = WHITE,
					color1 = ICE,
					zOffset = 1,
				}),
			},
			{
				name = "ShardChips",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_spark",
					burst = 5,
					lifetime = range(0.35, 0.6),
					speed = range(10, 22),
					spread = 70,
					size0 = 1.4,
					size1 = 0.3,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = ICE_DEEP,
					accel = vec(0, -30, 0),
					drag = 0.5,
					orientation = "VelocityParallel",
					rotation = SPARK_ROT,
					brightness = 1.8,
				}),
			},
			{
				-- Frost crystals flowering at the landing point (flipbook, one per landing).
				name = "ShardBook",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_frost_flipbook",
					burst = 1,
					lifetime = range(0.55, 0.75),
					speed = range(0, 0.6),
					size0 = 3.5,
					size1 = 7,
					transparency0 = 0.05,
					color0 = WHITE,
					color1 = ICE,
					rotation = range(-15, 15),
					brightness = 1.3,
					flipbook = BOOK,
					sizeKeys = seq(0, 3, 0.4, 6.5, 1, 7),
					transparencyKeys = seq(0, 0.1, 0.6, 0.15, 1, 1),
					zOffset = 0.5,
				}),
			},
			{
				-- Splinters of ice thrown out of the landing point.
				name = "ShardSplinters",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "spell_shard",
					burst = 4,
					lifetime = range(0.4, 0.6),
					speed = range(8, 18),
					spread = 80,
					size0 = 0.9,
					size1 = 0.2,
					transparency0 = 0,
					color0 = ICE_PALE,
					color1 = ICE,
					accel = vec(0, -30, 0),
					drag = 0.6,
					rotation = ANY,
					rotSpeed = range(-300, 300),
					brightness = 1.3,
				}),
			},
			{
				name = "ShardFrost",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "sparkle",
					burst = 2,
					lifetime = range(0.5, 0.8),
					speed = range(2, 7),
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
				name = "ShardMist",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "boom",
					burst = 1,
					lifetime = range(0.6, 0.9),
					speed = range(0.5, 2),
					spread = 40,
					size0 = 1.4,
					size1 = 4,
					transparency0 = 0.7,
					color0 = ICE_PALE,
					color1 = CLOUD,
					lightEmission = 0.35,
					lightInfluence = 0.2,
					sizeKeys = seq(0, 1.4, 1, 4),
					transparencyKeys = seq(0, 1, 0.15, 0.7, 1, 1),
					accel = vec(0, 1.5, 0),
					drag = 1,
				}),
			},
			{
				name = "ShardShock",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "shockwave",
					burst = 1,
					lifetime = range(0.3, 0.4),
					size0 = 1,
					size1 = 6,
					transparency0 = 0.3,
					color0 = ICE_PALE,
					color1 = ICE,
					sizeKeys = seq(0, 1, 0.3, 4, 1, 6),
					transparencyKeys = seq(0, 0.3, 0.5, 0.6, 1, 1),
					zOffset = 0.5,
				}),
			},
			{
				name = "MeltMist",
				phase = "residue",
				host = "field",
				spec = e({
					texture = "boom",
					rate = 5,
					lifetime = range(1.1, 1.5),
					speed = range(0.5, 1.5),
					spread = 30,
					size0 = 2,
					size1 = 6,
					transparency0 = 0.75,
					color0 = ICE_PALE,
					color1 = CLOUD,
					lightEmission = 0.3,
					lightInfluence = 0.25,
					sizeKeys = seq(0, 2, 1, 6),
					transparencyKeys = seq(0, 1, 0.2, 0.75, 1, 1),
					accel = vec(0, 1.5, 0),
					drag = 1,
				}),
			},
		}
		return {
			emitters = emitters,
			lights = {
				cloud = { range = 30, brightness = 2.6, color = ICE, flicker = 0.2 },
				ground = { range = 26, brightness = 2.4, color = glow, flicker = 0.1 },
			},
			colours = { cloud = CLOUD, puff = CLOUD, ice = ICE, iceCore = ICE_PALE, mark = ICE },
			cloud = { puffs = 5, thickness = 3.5, swirl = 0.7 }, -- thickness: studs of the soft body overhead
			shard = { glowWidth = 0.09, glowDepth = 0.24, trailWidth = 0.5 },
			mark = { size = 1.8, grow = 0.5, transparency = 0.45, settled = 0.8 },
			core = { swell = 1.6 }, -- the tip core at the end of the cast
		}
	end
	local emitters = {
		{
			name = "RootSuck",
			phase = "cast",
			host = "gather",
			spec = e({
				texture = "sparkle",
				rate = 40,
				lifetime = range(0.22, 0.3),
				speed = range(7, 10),
				size0 = 0.45,
				size1 = 0.08,
				transparency0 = 0,
				color0 = SPORE,
				color1 = core,
				shape = "Sphere",
				shapeStyle = "Surface",
				inward = true,
				transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
			}),
		},
		{
			name = "RootCoreGlow",
			phase = "cast",
			host = "gather",
			spec = e({
				texture = "spell_glow",
				rate = 8,
				lifetime = range(0.3, 0.4),
				size0 = 1.2,
				size1 = 3.4,
				color0 = glow,
				color1 = LEAF,
				rotation = ZERO,
				brightness = 1.4,
				sizeKeys = seq(0, 1.2, 1, 3.4),
				transparencyKeys = seq(0, 0.6, 0.5, 0.45, 1, 1),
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
				size0 = 6,
				size1 = 9,
				transparency0 = 0.2,
				color0 = SPORE,
				color1 = glow,
				zOffset = 1,
			}),
		},
		{
			name = "ReleaseLeaves",
			phase = "release",
			host = "gather",
			spec = e({
				texture = "spell_leaf",
				burst = 10,
				lifetime = range(0.3, 0.5),
				speed = range(8, 16),
				spread = 180,
				size0 = 0.9,
				size1 = 0.15,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				drag = 1.2,
				rotation = ANY,
				rotSpeed = range(-200, 200),
				brightness = 1.1,
			}),
		},
		-- Ground: drifting spores, a low green haze and glowing motes while the thicket stands.
		{
			name = "Spores",
			phase = "field",
			host = "field",
			spec = e({
				texture = "sparkle",
				rate = 10,
				lifetime = range(1.6, 2.2),
				speed = range(0.5, 2),
				spread = 50,
				size0 = 0.35,
				size1 = 0.06,
				transparency0 = 0,
				color0 = SPORE,
				color1 = LEAF,
				accel = vec(0, 1.6, 0),
				drag = 1,
			}),
		},
		{
			name = "RootHaze",
			phase = "field",
			host = "field",
			spec = e({
				texture = "boom",
				rate = 4,
				lifetime = range(1.6, 2),
				speed = range(0.3, 1),
				spread = 30,
				size0 = 2.5,
				size1 = 6,
				transparency0 = 0.8,
				color0 = HAZE,
				color1 = LEAF_DARK,
				lightEmission = 0.25,
				lightInfluence = 0.4,
				rotSpeed = range(-15, 15),
				sizeKeys = seq(0, 2.5, 1, 6),
				transparencyKeys = seq(0, 1, 0.2, 0.8, 1, 1),
				accel = vec(0, 0.6, 0),
				drag = 1,
			}),
		},
		-- The ground breaks at the centre: flash, green pulse sprite and a burst of leaf flecks.
		{
			name = "EruptFlash",
			phase = "erupt",
			host = "center",
			spec = e({
				texture = "core",
				burst = 2,
				lifetime = range(0.08, 0.12),
				size0 = 8,
				size1 = 13,
				transparency0 = 0.2,
				color0 = SPORE,
				color1 = glow,
				zOffset = 1,
			}),
		},
		{
			name = "EruptShock",
			phase = "erupt",
			host = "center",
			spec = e({
				texture = "shockwave",
				burst = 1,
				lifetime = range(0.45, 0.6),
				size0 = 2,
				size1 = 16,
				transparency0 = 0.3,
				color0 = glow,
				color1 = LEAF,
				sizeKeys = seq(0, 2, 0.25, 8, 1, 16),
				transparencyKeys = seq(0, 0.3, 0.5, 0.6, 1, 1),
				zOffset = 0.5,
			}),
		},
		{
			name = "EruptLeaves",
			phase = "erupt",
			host = "center",
			spec = e({
				texture = "spell_leaf",
				burst = 14,
				lifetime = range(0.6, 1),
				speed = range(8, 18),
				spread = 60,
				size0 = 1.1,
				size1 = 0.2,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				accel = vec(0, -14, 0),
				drag = 0.8,
				rotSpeed = range(-180, 180),
				rotation = ANY,
				brightness = 1.1,
			}),
		},
		-- One set per vine, moved to the vine's foot before every burst.
		{
			name = "SoilBurst",
			phase = "vine",
			host = "vine",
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
			name = "DebrisSpray",
			phase = "vine",
			host = "vine",
			spec = e({
				texture = "embers",
				burst = 5,
				lifetime = range(0.45, 0.7),
				speed = range(10, 20),
				spread = 55,
				size0 = 0.85,
				size1 = 0.18,
				transparency0 = 0,
				color0 = DUST,
				color1 = SOIL,
				lightEmission = 0,
				lightInfluence = 0.6,
				accel = vec(0, -35, 0),
				drag = 0.4,
				orientation = "VelocityParallel",
				squash = -1,
			}),
		},
		{
			name = "VineLeaves",
			phase = "vine",
			host = "vine",
			spec = e({
				texture = "spell_leaf",
				burst = 3,
				lifetime = range(0.6, 1),
				speed = range(4, 9),
				spread = 80,
				size0 = 1.2,
				size1 = 0.25,
				transparency0 = 0,
				color0 = LEAF,
				color1 = LEAF_DARK,
				lightEmission = 0.2,
				accel = vec(0, -9, 0),
				drag = 1,
				rotSpeed = range(-200, 200),
				rotation = ANY,
				brightness = 1.1,
			}),
		},
		{
			-- Tendrils curling up out of the soil at every foot.
			name = "VineCurl",
			phase = "vine",
			host = "vine",
			spec = e({
				texture = "spell_vine",
				burst = 2,
				lifetime = range(0.7, 1),
				speed = range(1, 3),
				spread = 25,
				size0 = 1.8,
				size1 = 4.2,
				transparency0 = 0.1,
				color0 = LEAF,
				color1 = LEAF_DARK,
				lightEmission = 0.3,
				rotation = range(-30, 30),
				brightness = 1.1,
				sizeKeys = seq(0, 1.8, 0.5, 4, 1, 4.2),
				transparencyKeys = seq(0, 0.1, 0.6, 0.2, 1, 1),
				accel = vec(0, 2, 0),
				drag = 1,
			}),
		},
		-- Retreat: every vine crumbles into soil and dry leaf bits.
		{
			name = "CrumbleSoil",
			phase = "crumble",
			host = "vine",
			spec = e({
				texture = "boom",
				burst = 2,
				lifetime = range(0.6, 0.9),
				speed = range(0.5, 2),
				spread = 40,
				size0 = 1.2,
				size1 = 3.4,
				transparency0 = 0.6,
				color0 = DUST,
				color1 = SOIL,
				lightEmission = 0,
				lightInfluence = 0.6,
				sizeKeys = seq(0, 1.2, 1, 3.4),
				transparencyKeys = seq(0, 1, 0.15, 0.6, 1, 1),
				accel = vec(0, 0.6, 0),
				drag = 1.2,
			}),
		},
		{
			name = "CrumbleBits",
			phase = "crumble",
			host = "vine",
			spec = e({
				texture = "embers",
				burst = 4,
				lifetime = range(0.5, 0.8),
				speed = range(2, 6),
				spread = 90,
				size0 = 0.45,
				size1 = 0.08,
				transparency0 = 0,
				color0 = LEAF_DARK,
				color1 = SOIL,
				lightEmission = 0,
				lightInfluence = 0.5,
				accel = vec(0, -18, 0),
				drag = 0.8,
			}),
		},
		{
			name = "CrumbleDust",
			phase = "residue",
			host = "field",
			spec = e({
				texture = "boom",
				rate = 6,
				lifetime = range(0.9, 1.2),
				speed = range(0.5, 1.5),
				spread = 30,
				size0 = 1.6,
				size1 = 4.5,
				transparency0 = 0.7,
				color0 = DUST,
				color1 = SOIL,
				lightEmission = 0,
				lightInfluence = 0.6,
				sizeKeys = seq(0, 1.6, 1, 4.5),
				transparencyKeys = seq(0, 1, 0.15, 0.7, 1, 1),
				accel = vec(0, 0.8, 0),
				drag = 1,
			}),
		},
	}
	return {
		emitters = emitters,
		lights = { ground = { range = 26, brightness = 3, color = glow, flicker = 0.15 } },
		colours = {
			vine = LEAF_DARK,
			leaf = LEAF,
			thorn = { r = 0.86, g = 0.8, b = 0.52 },
			crack = glow,
			mark = deep,
		},
		vine = { segments = 5, thickness = 2.55, overshoot = 0.2, leavesPerVine = 2, thornsPerVine = 4 },
		crack = { width = 0.5, pieces = 2 },
		clods = { life = 0.8, gravity = 28 },
		-- the green pulse at the centre (soft shells and a flat ring, radius1 is set from the cast radius)
		shells = { inner = glow, outer = LEAF, flash = SPORE },
		shellSizes = { inner0 = 1.5, inner1 = 5, outer0 = 2, outer1 = 7 },
		ring = { radius0 = 1, radius1 = 8, width = 1.4, color0 = glow, color1 = LEAF },
		core = { swell = 1.6 },
	}
end

-- Ground rune circles (flat textured Beam discs: glowing lines only, they stay where the cast began and fade out). `target`
-- lies at the area (diameter = 2 x radius x reach), `caster` under the staff tip (small, only during the charge).
-- `texture` is a key of SpellTextureDefs.textures.
GroundDefs.rune = {
	shard = {
		texture = "spell_rune_frost",
		reach = 1.15,
		spin = 0.3,
		color0 = WHITE,
		color1 = ICE,
		transparency = 0.1,
		casterDiameter = 5.5,
		casterSpin = -0.8,
		casterFade = 0.4, -- seconds after the release
	},
	thorn = {
		texture = "spell_rune_nature",
		reach = 1.15,
		spin = -0.25,
		color0 = SPORE,
		color1 = LEAF,
		transparency = 0.1,
		casterDiameter = 4.5,
		casterSpin = 0.7,
		casterFade = 0.4,
	},
}

-- The tapered thread of light from the staff tip (charge): shape of SpellFxKit.placeTaper plus widths (x width).
GroundDefs.thread = {
	shape = { midFrac = 0.3, tipExtend = 0.4, flickerWidth = 0.12, flickerAlpha = 0.1 },
	width = 0.55,
	shellMult = 2.2,
	coreMult = 0.8,
	fade = 0.3, -- seconds after the release
}

-- The vines rise during this fraction of the first phase length, counted from the release (the stagger window).
GroundDefs.RISE_FRACTION = 0.9

-- Charge progress 0..1 over the first phase (the cast pose hits at `releaseAt` = phases[1].seconds).
function GroundDefs.chargeProgress(age: number, releaseAt: number): number
	if releaseAt <= 0 then
		return 1
	end
	return math.clamp(age / releaseAt, 0, 1)
end

-- Rise progress 0..1 of the thorn vines: nothing before the release, `window` seconds after it.
function GroundDefs.riseProgress(age: number, releaseAt: number, window: number): number
	if window <= 0 then
		return if age >= releaseAt then 1 else 0
	end
	return math.clamp((age - releaseAt) / window, 0, 1)
end

-- Half the diameter of the target rune disc for a cast radius (never below 1 stud).
function GroundDefs.runeHalf(kind: string, radius: number): number
	return math.max(1, GroundDefs.rune[kind].reach * radius)
end

-- Transparency of the target rune: faint at the start of the charge, `base` at the release, gone with `gone` (0..1).
function GroundDefs.runeTransparency(base: number, charge: number, gone: number): number
	local shown = 0.95 + (base - 0.95) * math.clamp(charge, 0, 1)
	return shown + (1 - shown) * math.clamp(gone, 0, 1)
end

-- Transparency of the small caster rune: like the target rune while charging, then it fades `fade` seconds after the
-- release (`since` = seconds since the release, nil before it).
function GroundDefs.casterTransparency(base: number, charge: number, since: number?, fade: number): number
	local shown = 0.95 + (base - 0.95) * math.clamp(charge, 0, 1)
	if since == nil then
		return shown
	end
	local k = if fade <= 0 then 1 else math.clamp(since / fade, 0, 1)
	return shown + (1 - shown) * k
end

-- The world position of a ground circle: the cast's x/z on the ground height (`groundY` when the caller gave one, else the
-- point's own height).
function GroundDefs.groundHeightFor(pointY: number, groundY: number?): number
	if groundY ~= nil and groundY == groundY and math.abs(groundY) < math.huge then
		return groundY
	end
	return pointY
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Sum over all emitters of rate * longest life + burst: an upper bound of the particles alive at once. Emitters on a moving
-- host (the landing shard, the vine foot) fire once per shard/vine: `overlap[host]` is how many of those bursts can be
-- alive together (nil = 1; use GroundDefs.overlap for the worst case of a cast).
function GroundDefs.particleBudget(spec: any, overlap: { [string]: number }?): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		local each = (s.rate or 0) * s.lifetime.max + (s.burst or 0)
		local copies = 1
		if overlap ~= nil and table.find(GroundDefs.MOVING_HOSTS, item.host) ~= nil then
			copies = overlap[item.host] or 1
		end
		sum += each * copies
	end
	return sum
end

-- The number of landings of the same emitter that can be alive together when `count` landings are spaced evenly over
-- `window` seconds and the emitter lives `life` seconds (every landing when they all fit; at least one).
function GroundDefs.overlapping(count: number, window: number, life: number): number
	if count <= 1 or window <= 0 then
		return math.max(1, count)
	end
	local spacing = window / (count - 1)
	return math.clamp(math.floor(life / spacing) + 1, 1, count)
end

-- Budget with the worst-case overlap: the longest life of the moving-host emitters of the spec over `count` events spread
-- over `window` seconds (shard: shards over the fall window; thorn: vines over their stagger).
function GroundDefs.worstBudget(spec: any, count: number, window: number): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		local each = (s.rate or 0) * s.lifetime.max + (s.burst or 0)
		if table.find(GroundDefs.MOVING_HOSTS, item.host) ~= nil then
			each *= GroundDefs.overlapping(count, window, s.lifetime.max)
		end
		sum += each
	end
	return sum
end

-- The latest time (seconds after the start) any timeline item ends.
function GroundDefs.timelineEnd(kind: string): number
	local latest = 0
	for _, value in pairs(GroundDefs.timeline[kind]) do
		latest = math.max(latest, value)
	end
	return latest
end

-- Returns a list of problems (empty when valid). `ember` = SpellEmberDefs; `count`/`window` as in worstBudget.
function GroundDefs.validate(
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
	local limits = GroundDefs.limits[kind]
	if limits == nil then
		return { "unknown kind" }
	end
	local rune = GroundDefs.rune[kind]
	if shared ~= nil and shared[rune.texture] == nil then
		table.insert(problems, "rune texture is not a shared texture")
	end
	if not finite(rune.reach) or rune.reach <= 0 or rune.reach > 2 or not finite(rune.casterDiameter) then
		table.insert(problems, "rune numbers are invalid")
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
			GroundDefs.PHASES[kind],
			GroundDefs.HOSTS[kind],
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
	if GroundDefs.worstBudget(spec, count, window) > limits.maxParticles then
		table.insert(problems, "particle budget above the cap")
	end
	if GroundDefs.timelineEnd(kind) > limits.maxEnd then
		table.insert(problems, "timeline above the cap")
	end
	local shake, colour = GroundDefs.shake[kind], GroundDefs.colour[kind]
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

return GroundDefs
