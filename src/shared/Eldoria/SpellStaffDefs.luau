--!strict
-- Data of the mage-staff visuals (charge, projectile, impact, aura; client presentation only): layered emitter specs per
-- element, lights, soft impact shells, rings, per-kind particle and part caps, screen-effect numbers and validation. Pure
-- data: no requires, no engine globals, loadable under Lune. The emitter data helpers, the sprite map (textures: engine
-- files with the legacy smoke sprite as the underlay layer) and the per-emitter checks are the ones of SpellEmberDefs and are
-- handed in as `ember` (nothing is copied). VISUAL ONLY: no damage or targeting. See docs/FX-KIT.md ("Staff rig").

export type Rgb = { r: number, g: number, b: number }

local StaffDefs = {}

StaffDefs.KINDS = table.freeze({ "charge", "projectile", "impact", "aura" })

-- Hard caps per effect (tests count the real instances). maxParticles is the reserved upper bound (rate * longest life +
-- bursts, summed) of ONE effect at the reference aura radius; a normal sequence (one of each kind) is the sum of the four and
-- must stay below SpellFxDefs.maxLegacyParticles so nothing is scaled down.
StaffDefs.limits = {
	charge = { maxParticles = 260, maxParts = 6, maxLights = 1, maxParticleLife = 1.3 },
	projectile = { maxParticles = 240, maxParts = 6, maxLights = 1, maxParticleLife = 0.8 },
	impact = { maxParticles = 300, maxParts = 7, maxLights = 1, maxParticleLife = 1.2 },
	aura = { maxParticles = 300, maxParts = 4, maxLights = 1, maxParticleLife = 2.2 },
}

StaffDefs.PHASES = table.freeze({
	charge = table.freeze({ "cast", "start" }),
	projectile = table.freeze({ "flight", "launch" }),
	impact = table.freeze({ "burst", "spray", "residue" }),
	aura = table.freeze({ "aura" }),
})
StaffDefs.HOSTS = table.freeze({
	charge = table.freeze({ "tip" }),
	projectile = table.freeze({ "head" }),
	impact = table.freeze({ "burst", "spray" }),
	aura = table.freeze({ "ground" }),
})
StaffDefs.RATE_PHASES = table.freeze({ "cast", "flight", "aura" })
-- Bright flashes that stay off under reduced motion.
StaffDefs.FLASHES =
	table.freeze({ "ChargeStartFlash", "LaunchFlash", "ImpactFlash", "ImpactSprites", "ImpactShock" })

-- Seconds after the impact (the entry ends at `light`; residue emitters stop at `residue`).
StaffDefs.timeline =
	{ hotFlash = 0.1, shellInner = 0.2, shellOuter = 0.28, ring = 0.45, residue = 0.55, light = 0.6 }
StaffDefs.chargeRamp = 1.2 -- seconds the build-up takes to reach full strength
StaffDefs.auraRamp = 0.8

-- Gentle: one small shake and one soft colour pulse per impact (none under reduced motion).
StaffDefs.shake = { peak = 0.45, duration = 0.35, near = 25, far = 90 }
StaffDefs.colour = {
	peak = 0.4,
	attack = 0.05,
	duration = 0.45,
	brightness = 0.04,
	contrast = 0.08,
	saturation = 0.06,
	near = 30,
	far = 80,
}

local function mix(a: Rgb, c: Rgb, t: number): Rgb
	return { r = a.r + (c.r - a.r) * t, g = a.g + (c.g - a.g) * t, b = a.b + (c.b - a.b) * t }
end

local WHITE: Rgb = { r = 1, g = 1, b = 1 }

-- pal = the element palette { core, glow, accent, deep }; ember = SpellEmberDefs. Returns the spec of one kind.
function StaffDefs.build(kind: string, pal: { [string]: Rgb }, ember: any): any
	local h = ember.helpers
	local e, seq, range, vec = h.e, h.seq, h.range, h.vec
	local core, glow, accent, deep = pal.core, pal.glow, pal.accent, pal.deep
	local hot = mix(core, WHITE, 0.6)
	local function item(name: string, phase: string, host: string, spec: any): any
		return { name = name, phase = phase, host = host, spec = spec }
	end
	if kind == "charge" then
		return {
			shapeSize = 3.2,
			orb = { size0 = 0.3, size1 = 0.85, pulse = 0.2, color = glow },
			halo = { size = 2.2, transparency = 0.86, color = glow },
			orbit = { count = 3, radius = 1.5, speed = 4.2, size = 0.2, color = core },
			emitters = {
				item(
					"ChargeSuck",
					"cast",
					"tip",
					e({
						texture = "sparkle",
						rate = 90,
						lifetime = range(0.3, 0.45),
						speed = range(7, 9),
						size0 = 0.32,
						size1 = 0.06,
						transparency0 = 0,
						color0 = accent,
						color1 = core,
						shape = "Sphere",
						shapeStyle = "Surface",
						inward = true,
						transparencyKeys = seq(0, 0.7, 0.2, 0, 0.8, 0.1, 1, 1),
					})
				),
				item(
					"ChargeCore",
					"cast",
					"tip",
					e({
						texture = "glow",
						rate = 14,
						lifetime = range(0.4, 0.55),
						size0 = 1.0,
						size1 = 2.6,
						color0 = glow,
						color1 = core,
						sizeKeys = seq(0, 1, 1, 2.6),
						transparencyKeys = seq(0, 0.7, 0.4, 0.4, 1, 1),
					})
				),
				item(
					"ChargeEmbers",
					"cast",
					"tip",
					e({
						texture = "embers",
						rate = 40,
						lifetime = range(0.8, 1.3),
						speed = range(0.8, 2),
						spread = 180,
						size0 = 0.3,
						size1 = 0.05,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						accel = vec(0, 1.4, 0),
						drag = 0.6,
					})
				),
				item(
					"ChargeVortex",
					"cast",
					"tip",
					e({
						texture = "vortex",
						rate = 5,
						lifetime = range(0.8, 1.0),
						size0 = 1.6,
						size1 = 2.6,
						transparency0 = 0.55,
						color0 = glow,
						color1 = deep,
						rotSpeed = range(-120, 120),
					})
				),
				item(
					"ChargeHalo",
					"cast",
					"tip",
					e({
						texture = "smoke",
						rate = 10,
						lifetime = range(0.7, 1.0),
						size0 = 1.1,
						size1 = 2.7,
						transparency0 = 0.62,
						color0 = glow,
						color1 = deep,
						rotSpeed = range(-30, 30),
					})
				),
				item(
					"ChargeStartFlash",
					"start",
					"tip",
					e({
						texture = "core",
						burst = 1,
						lifetime = range(0.1, 0.15),
						size0 = 2.5,
						size1 = 4,
						transparency0 = 0.2,
						color0 = hot,
						color1 = glow,
						zOffset = 1,
					})
				),
			},
			light = { range = 14, brightness = 3.0, color = glow, flicker = 0.25 },
		}
	elseif kind == "projectile" then
		return {
			ball = { size = 0.7, pulse = 0.14, color = core },
			halo = { size = 1.7, transparency = 0.84, color = glow },
			orbit = { count = 2, radius = 0.75, speed = 9, size = 0.18, color = accent },
			emitters = {
				item(
					"BoltCore",
					"flight",
					"head",
					e({
						texture = "core",
						rate = 40,
						lifetime = range(0.15, 0.22),
						size0 = 1.6,
						size1 = 0.5,
						transparency0 = 0.1,
						color0 = hot,
						color1 = glow,
						rotSpeed = range(-120, 120),
					})
				),
				item(
					"BoltGlow",
					"flight",
					"head",
					e({
						texture = "glow",
						rate = 24,
						lifetime = range(0.3, 0.4),
						size0 = 3.2,
						size1 = 1.2,
						transparency0 = 0.45,
						color0 = glow,
						color1 = deep,
					})
				),
				item(
					"BoltSparks",
					"flight",
					"head",
					e({
						texture = "embers",
						rate = 60,
						lifetime = range(0.45, 0.7),
						speed = range(3, 8),
						spread = 18,
						size0 = 0.4,
						size1 = 0.05,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						direction = "Back",
						drag = 1.2,
					})
				),
				item(
					"BoltSparkle",
					"flight",
					"head",
					e({
						texture = "sparkle",
						rate = 40,
						lifetime = range(0.5, 0.8),
						speed = range(1, 3),
						spread = 180,
						size0 = 0.22,
						size1 = 0.02,
						transparency0 = 0,
						color0 = accent,
						color1 = deep,
						accel = vec(0, -3, 0),
					})
				),
				item(
					"BoltMist",
					"flight",
					"head",
					e({
						texture = "smoke",
						rate = 18,
						lifetime = range(0.4, 0.6),
						size0 = 2,
						size1 = 1,
						transparency0 = 0.55,
						color0 = glow,
						color1 = deep,
					})
				),
				item(
					"BoltSwirl",
					"flight",
					"head",
					e({
						texture = "vortex",
						rate = 6,
						lifetime = range(0.25, 0.35),
						size0 = 1.2,
						size1 = 0.5,
						transparency0 = 0.5,
						color0 = accent,
						color1 = glow,
						rotSpeed = range(-200, 200),
					})
				),
				item(
					"LaunchFlash",
					"launch",
					"head",
					e({
						texture = "core",
						burst = 2,
						lifetime = range(0.1, 0.14),
						size0 = 4,
						size1 = 6,
						transparency0 = 0.15,
						color0 = hot,
						color1 = glow,
						zOffset = 1,
					})
				),
				item(
					"LaunchSparks",
					"launch",
					"head",
					e({
						texture = "embers",
						burst = 16,
						lifetime = range(0.3, 0.5),
						speed = range(10, 20),
						spread = 40,
						size0 = 0.45,
						size1 = 0.05,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						direction = "Back",
						drag = 1.5,
					})
				),
			},
			trails = {
				outer = {
					width = 1.3,
					lifetime = 0.5,
					transparency0 = 0.25,
					transparency1 = 1,
					color0 = glow,
					color1 = deep,
					lightEmission = 1,
				},
				inner = {
					width = 0.5,
					lifetime = 0.3,
					transparency0 = 0,
					transparency1 = 1,
					color0 = core,
					color1 = accent,
					lightEmission = 1,
				},
				ribbon = {
					width = 0.2,
					lifetime = 0.65,
					transparency0 = 0.1,
					transparency1 = 1,
					color0 = accent,
					color1 = glow,
					lightEmission = 1,
				},
			},
			light = { range = 13, brightness = 2.3, color = glow, flicker = 0.15 },
		}
	elseif kind == "impact" then
		return {
			shells = { flash = hot, inner = glow, outer = accent },
			shellSizes = { inner0 = 1, inner1 = 4.5, outer0 = 1.5, outer1 = 7 },
			ring = {
				radius0 = 0.6,
				radius1 = 8,
				width = 0.45,
				color0 = core,
				color1 = glow,
				transparency = 0.1,
			},
			emitters = {
				item(
					"ImpactSparks",
					"burst",
					"burst",
					e({
						texture = "embers",
						burst = 36,
						lifetime = range(0.3, 0.6),
						speed = range(20, 36),
						spread = 180,
						size0 = 0.9,
						size1 = 0.12,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						accel = vec(0, -14, 0),
						drag = 1,
						orientation = "VelocityParallel",
						squash = 1.2,
					})
				),
				item(
					"ImpactMotes",
					"burst",
					"burst",
					e({
						texture = "sparkle",
						burst = 24,
						lifetime = range(0.5, 0.9),
						speed = range(6, 14),
						spread = 180,
						size0 = 0.34,
						size1 = 0.03,
						transparency0 = 0,
						color0 = accent,
						color1 = deep,
						accel = vec(0, -10, 0),
					})
				),
				item(
					"ImpactDust",
					"burst",
					"burst",
					e({
						texture = "smoke",
						burst = 8,
						lifetime = range(0.6, 1.0),
						speed = range(3, 7),
						spread = 180,
						size0 = 1.2,
						size1 = 3.6,
						transparency0 = 0.55,
						color0 = glow,
						color1 = deep,
						lightEmission = 0.6,
						rotSpeed = range(-40, 40),
					})
				),
				item(
					"ImpactBoom",
					"burst",
					"burst",
					e({
						texture = "boom",
						burst = 5,
						lifetime = range(0.4, 0.7),
						speed = range(2, 6),
						spread = 180,
						size0 = 1.5,
						size1 = 4.2,
						transparency0 = 0.6,
						color0 = glow,
						color1 = deep,
						lightEmission = 0.7,
					})
				),
				item(
					"ImpactFlash",
					"burst",
					"burst",
					e({
						texture = "core",
						burst = 2,
						lifetime = range(0.1, 0.14),
						size0 = 7,
						size1 = 11,
						transparency0 = 0.05,
						color0 = hot,
						color1 = glow,
						zOffset = 1,
					})
				),
				item(
					"ImpactSprites",
					"burst",
					"burst",
					e({
						texture = "sparkle",
						burst = 3,
						lifetime = range(0.12, 0.2),
						size0 = 5,
						size1 = 9,
						transparency0 = 0.1,
						color0 = hot,
						color1 = glow,
						rotSpeed = range(-60, 60),
					})
				),
				item(
					"ImpactShock",
					"burst",
					"burst",
					e({
						texture = "shockwave",
						burst = 2,
						lifetime = range(0.3, 0.4),
						size0 = 2,
						size1 = 12,
						transparency0 = 0.3,
						color0 = core,
						color1 = glow,
					})
				),
				item(
					"ImpactSpray",
					"spray",
					"spray",
					e({
						texture = "embers",
						burst = 22,
						lifetime = range(0.3, 0.55),
						speed = range(18, 32),
						spread = 28,
						size0 = 0.6,
						size1 = 0.08,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						drag = 1.2,
						orientation = "VelocityParallel",
						squash = 1,
					})
				),
				item(
					"ResidueGlow",
					"residue",
					"burst",
					e({
						texture = "glow",
						rate = 10,
						lifetime = range(0.8, 1.1),
						size0 = 1.4,
						size1 = 2.8,
						transparency0 = 0.6,
						color0 = glow,
						color1 = deep,
					})
				),
				item(
					"ResidueSmoke",
					"residue",
					"burst",
					e({
						texture = "smoke",
						rate = 6,
						lifetime = range(1.0, 1.2),
						speed = range(0.5, 1.5),
						size0 = 1.2,
						size1 = 3,
						transparency0 = 0.7,
						color0 = glow,
						color1 = deep,
						accel = vec(0, 0.8, 0),
					})
				),
				item(
					"ResidueEmbers",
					"residue",
					"burst",
					e({
						texture = "embers",
						rate = 14,
						lifetime = range(0.6, 0.9),
						speed = range(1, 3),
						spread = 180,
						size0 = 0.3,
						size1 = 0.04,
						transparency0 = 0,
						color0 = accent,
						color1 = deep,
						accel = vec(0, 1.2, 0),
					})
				),
			},
			light = { range = 22, brightness = 2.4, color = glow, flicker = 0 },
		}
	elseif kind == "aura" then
		return {
			rings = {
				outer = {
					radius = 1,
					width = 0.4,
					speed = 0.45,
					transparency = 0.05,
					color0 = accent,
					color1 = glow,
				},
				inner = {
					radius = 0.66,
					width = 0.26,
					speed = -0.8,
					transparency = 0.15,
					color0 = core,
					color1 = accent,
				},
			},
			disc = { height = 0.1, transparency = 0.9, pulse = 0.05, color = glow },
			emitters = {
				item(
					"AuraMotes",
					"aura",
					"ground",
					e({
						texture = "sparkle",
						rate = 30,
						lifetime = range(1.6, 2.2),
						speed = range(2, 4),
						spread = 8,
						size0 = 0.3,
						size1 = 0.04,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						accel = vec(0, 1, 0),
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
					})
				),
				item(
					"AuraRim",
					"aura",
					"ground",
					e({
						texture = "sparkle",
						rate = 50,
						lifetime = range(0.8, 1.2),
						speed = range(0.2, 0.6),
						size0 = 0.4,
						size1 = 0.05,
						transparency0 = 0,
						color0 = accent,
						color1 = glow,
						accel = vec(0, 0.9, 0),
						shape = "Disc",
						shapeStyle = "Surface",
						rateScaling = "radius",
					})
				),
				item(
					"AuraEmbers",
					"aura",
					"ground",
					e({
						texture = "embers",
						rate = 14,
						lifetime = range(1.4, 2.0),
						speed = range(1, 2),
						spread = 12,
						size0 = 0.3,
						size1 = 0.04,
						transparency0 = 0,
						color0 = core,
						color1 = accent,
						accel = vec(0, 1.1, 0),
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
					})
				),
				item(
					"AuraGlow",
					"aura",
					"ground",
					e({
						texture = "glow",
						rate = 4,
						lifetime = range(1.6, 2.2),
						size0 = 3,
						size1 = 6,
						transparency0 = 0.74,
						color0 = glow,
						color1 = deep,
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
						sizeScalesWithRadius = true,
					})
				),
				item(
					"AuraMist",
					"aura",
					"ground",
					e({
						texture = "smoke",
						rate = 3,
						lifetime = range(1.6, 2.2),
						size0 = 3.5,
						size1 = 7,
						transparency0 = 0.78,
						color0 = glow,
						color1 = deep,
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
						sizeScalesWithRadius = true,
					})
				),
			},
			light = { range = 16, brightness = 1.9, color = glow, flicker = 0.2 },
		}
	end
	error("unknown staff kind: " .. tostring(kind))
end

-- Sum over all emitters of rate * longest life + burst * fires: the reserved upper bound at the reference radius.
function StaffDefs.particleBudget(spec: any): number
	local sum = 0
	for _, entry in ipairs(spec.emitters) do
		local s = entry.spec
		sum += (s.rate or 0) * s.lifetime.max + (s.burst or 0) * (s.fires or 1)
	end
	return sum
end

-- Colour of the screen pulse of an element (a pale tint of its core colour).
function StaffDefs.tint(pal: { [string]: Rgb }): Rgb
	return mix(pal.core, WHITE, 0.5)
end

-- Returns a list of problems (empty when valid). `elements` = { [name] = palette }.
function StaffDefs.validate(
	elements: { [string]: { [string]: Rgb } },
	ember: any,
	shared: { [string]: string }?,
	sharedFlipbooks: { [string]: boolean }?
): { string }
	local problems: { string } = {}
	if shared ~= nil then
		ember.sharedProblems(shared, sharedFlipbooks or {}, problems)
	end
	local finite = ember.helpers.finite
	for name, pal in pairs(elements) do
		for _, kind in ipairs(StaffDefs.KINDS) do
			local spec = StaffDefs.build(kind, pal, ember)
			local limits = StaffDefs.limits[kind]
			local where = name .. "." .. kind
			for _, item in ipairs(spec.emitters) do
				local before = #problems
				ember.emitterProblems(
					item,
					StaffDefs.PHASES[kind],
					StaffDefs.HOSTS[kind],
					limits,
					problems,
					nil,
					shared,
					sharedFlipbooks
				)
				for index = before + 1, #problems do
					problems[index] = where .. ": " .. problems[index]
				end
			end
			if StaffDefs.particleBudget(spec) > limits.maxParticles then
				table.insert(problems, where .. ": particle budget above the cap")
			end
			local light = spec.light
			if
				not finite(light.range)
				or light.range <= 0
				or light.range > 40
				or not finite(light.brightness)
				or light.brightness > 6
			then
				table.insert(problems, where .. ": light is invalid")
			end
		end
	end
	if not finite(StaffDefs.shake.peak) or StaffDefs.shake.peak > 1 or StaffDefs.colour.peak > 1 then
		table.insert(problems, "the impact shake and colour pulse stay gentle")
	end
	return problems
end

return StaffDefs
