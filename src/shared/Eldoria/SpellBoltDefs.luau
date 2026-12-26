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
	storm = { maxParticles = 220, maxLights = 2, maxParticleLife = 2.4, maxEnd = 0.9, maxForks = 8 },
	moon = { maxParticles = 170, maxLights = 2, maxParticleLife = 2.4, maxEnd = 0.65, maxForks = 0 },
}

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
	storm = table.freeze({ "cast", "release", "crackle", "hop", "impact" }),
	moon = table.freeze({ "cast", "release", "flight", "impact" }),
})
BoltDefs.HOSTS = table.freeze({
	storm = table.freeze({ "gather", "crackle", "hop", "impact" }),
	moon = table.freeze({ "gather", "body", "impact" }),
})
-- Phases that are rate emitters (switched with setRate); the others are bursts fired once (or per jitter/hop).
BoltDefs.RATE_PHASES = table.freeze({ "cast", "flight" })
-- Bright flashes that stay off under reduced motion.
BoltDefs.FLASHES = table.freeze({
	"ReleaseFlash",
	"HopFlash",
	"ImpactFlash",
	"ImpactSprites",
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
					texture = "glow",
					rate = 10,
					lifetime = range(0.3, 0.4),
					size0 = 1.2,
					size1 = 3.6,
					color0 = glow,
					color1 = core,
					sizeKeys = seq(0, 1.2, 1, 3.6),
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
					texture = "embers",
					burst = 14,
					lifetime = range(0.3, 0.5),
					speed = range(14, 26),
					spread = 180,
					size0 = 0.6,
					size1 = 0.08,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					drag = 1.2,
				}),
			},
			{
				name = "CrackleSparks",
				phase = "crackle",
				host = "crackle",
				spec = e({
					texture = "embers",
					burst = 3,
					lifetime = range(0.18, 0.32),
					speed = range(6, 14),
					spread = 180,
					size0 = 0.5,
					size1 = 0.05,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					drag = 1.5,
				}),
			},
			{
				name = "HopFlash",
				phase = "hop",
				host = "hop",
				spec = e({
					texture = "core",
					burst = 2,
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
					texture = "embers",
					burst = 7,
					lifetime = range(0.3, 0.55),
					speed = range(10, 22),
					spread = 180,
					size0 = 0.55,
					size1 = 0.06,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					drag = 1.5,
					accel = vec(0, -12, 0),
				}),
			},
			{
				name = "HopAfterglow",
				phase = "hop",
				host = "hop",
				spec = e({
					texture = "glow",
					rate = 3,
					burst = 1,
					lifetime = range(0.6, 0.9),
					size0 = 1.4,
					size1 = 2.6,
					transparency0 = 0.5,
					color0 = glow,
					color1 = deep,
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
					texture = "sparkle",
					burst = 4,
					lifetime = range(0.12, 0.2),
					size0 = 8,
					size1 = 14,
					transparency0 = 0.05,
					color0 = WHITE,
					color1 = accent,
					rotSpeed = range(-90, 90),
					zOffset = 1.5,
				}),
			},
			{
				name = "ImpactSparks",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "embers",
					burst = 28,
					lifetime = range(0.4, 0.8),
					speed = range(24, 48),
					spread = 180,
					size0 = 0.9,
					size1 = 0.12,
					transparency0 = 0,
					color0 = core,
					color1 = accent,
					accel = vec(0, -40, 0),
					drag = 0.6,
					orientation = "VelocityParallel",
					squash = -1.2,
				}),
			},
			{
				name = "ImpactShock",
				phase = "impact",
				host = "impact",
				spec = e({
					texture = "shockwave",
					burst = 1,
					lifetime = range(0.35, 0.45),
					size0 = 3,
					size1 = 26,
					transparency0 = 0.1,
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
					texture = "sparkle",
					rate = 10,
					burst = 10,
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
		}
		return {
			emitters = emitters,
			lights = {
				body = { range = 24, brightness = 3.6, color = glow, flicker = 0.25 },
				impact = { range = 30, brightness = 5, color = accent, flicker = 0 },
			},
			-- Branches: short forked beams that leave the main bolt and are re-jittered with it.
			fork = { perLeg = 2, segments = 2, minLength = 2.2, maxLength = 4.5, width = 0.36 },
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
				texture = "glow",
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
				texture = "embers",
				burst = 10,
				lifetime = range(0.3, 0.5),
				speed = range(8, 16),
				spread = 180,
				size0 = 0.5,
				size1 = 0.06,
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
				texture = "embers",
				rate = 18,
				lifetime = range(0.35, 0.6),
				speed = range(3, 8),
				spread = 40,
				size0 = 0.4,
				size1 = 0.05,
				transparency0 = 0,
				color0 = core,
				color1 = MIST,
				drag = 1.6,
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
				texture = "glow",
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
				texture = "sparkle",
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
				texture = "shockwave",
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
				texture = "embers",
				burst = 26,
				lifetime = range(0.4, 0.75),
				speed = range(20, 40),
				spread = 180,
				size0 = 0.8,
				size1 = 0.1,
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
		-- The large crescent: two layers of the catalogue arc (soft outer glow, bright inner edge), scaled up.
		crescent = {
			scale = 1.7,
			thickness = 0.28,
			outerWidth = 1.9,
			outerTransparency = 0.72,
			coreTransparency = 0.25,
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

-- Sum over all emitters of rate * longest life + burst: an upper bound of the particles alive at once (hop emitters
-- count once per node: `hopNodes`).
function BoltDefs.particleBudget(spec: any, hopNodes: number): number
	local sum = 0
	for _, item in ipairs(spec.emitters) do
		local s = item.spec
		local each = (s.rate or 0) * s.lifetime.max + (s.burst or 0)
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
	if BoltDefs.particleBudget(spec, hopNodes) > limits.maxParticles then
		table.insert(problems, "particle budget above the cap")
	end
	if BoltDefs.timelineEnd(kind) > limits.maxEnd then
		table.insert(problems, "timeline above the cap")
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
