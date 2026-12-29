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
	charge = { maxParticles = 300, maxParts = 6, maxLights = 1, maxParticleLife = 1.3 },
	projectile = { maxParticles = 300, maxParts = 6, maxLights = 1, maxParticleLife = 0.8 },
	impact = { maxParticles = 360, maxParts = 7, maxLights = 1, maxParticleLife = 1.2 },
	aura = { maxParticles = 360, maxParts = 4, maxLights = 1, maxParticleLife = 2.2 },
}

-- Sprite keys per element and role: the engine sprites stay underneath (legacy layers), the textured layers on top use the
-- own sprites. Keys are SpellTextureDefs.textures (shared) or, for fire only, SpellEmberDefs.ownTextures (the fire set).
--   book   impact flipbook      smoke  mist / wake flipbook     glow  soft round glow     ring  shockwave ring
--   streak velocity-aligned spark streak (vertical, head up)   chip  tumbling bit (leaf, shard, star ...)
--   rune   flat glowing rune circle (Beam disc, only glowing lines, never a square)
StaffDefs.STYLE = table.freeze({
	fire = table.freeze({
		book = "fireBook",
		smoke = "smokeBook",
		glow = "glowTex",
		ring = "ringTex",
		streak = "sparkTex",
		chip = "spell_star",
		rune = "runeTex",
	}),
	storm = table.freeze({
		book = "spell_arc_flipbook",
		smoke = "spell_arc_flipbook",
		glow = "spell_glow",
		ring = "spell_ring",
		streak = "spell_spark",
		chip = "spell_star",
		rune = "spell_rune_arcane",
	}),
	frost = table.freeze({
		book = "spell_frost_flipbook",
		smoke = "spell_wisp_flipbook",
		glow = "spell_glow",
		ring = "spell_ring",
		streak = "spell_spark",
		chip = "spell_shard",
		rune = "spell_rune_frost",
	}),
	nature = table.freeze({
		book = "spell_wisp_flipbook",
		smoke = "spell_wisp_flipbook",
		glow = "spell_glow",
		ring = "spell_ring",
		streak = "spell_spark",
		chip = "spell_leaf",
		rune = "spell_rune_nature",
	}),
	moon = table.freeze({
		book = "spell_wisp_flipbook",
		smoke = "spell_wisp_flipbook",
		glow = "spell_glow",
		ring = "spell_ring",
		streak = "spell_spark",
		chip = "spell_crescent",
		rune = "spell_rune_moon",
	}),
	arcane = table.freeze({
		book = "spell_wisp_flipbook",
		smoke = "spell_wisp_flipbook",
		glow = "spell_glow",
		ring = "spell_ring",
		streak = "spell_spark",
		chip = "spell_petal",
		rune = "spell_rune_arcane",
	}),
})

-- True for the 4x4 sheets (SpellTextureDefs.FLIPBOOK_KEYS and the three ember books).
local function isBook(key: string): boolean
	return string.match(key, "flipbook$") ~= nil or string.match(key, "Book$") ~= nil
end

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
StaffDefs.FLASHES = table.freeze({
	"ChargeStartFlash",
	"LaunchFlash",
	"LaunchRing",
	"ImpactFlash",
	"ImpactSprites",
	"ImpactShock",
	"ImpactRingTex",
	"ImpactGlowTex",
})

-- Seconds after the impact (the entry ends at `light`; residue emitters stop at `residue`).
StaffDefs.timeline =
	{ hotFlash = 0.1, shellInner = 0.2, shellOuter = 0.28, ring = 0.45, residue = 0.55, light = 0.6 }
StaffDefs.chargeRamp = 1.2 -- seconds the build-up takes to reach full strength
StaffDefs.auraRamp = 0.8
StaffDefs.runeSeconds = 0.5 -- the impact rune circle grows and fades inside this (before the light ends)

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
function StaffDefs.build(kind: string, pal: { [string]: Rgb }, ember: any, element: string?): any
	local h = ember.helpers
	local e, seq, range, vec = h.e, h.seq, h.range, h.vec
	local core, glow, accent, deep = pal.core, pal.glow, pal.accent, pal.deep
	local hot = mix(core, WHITE, 0.6)
	local st = StaffDefs.STYLE[element or "arcane"] or StaffDefs.STYLE.arcane
	local ANY = range(0, 360)
	local NONE = range(0, 0)
	local BOOK = { layout = "Grid4x4", mode = "OneShot", framerate = range(1, 1) }
	local function item(name: string, phase: string, host: string, spec: any): any
		return { name = name, phase = phase, host = host, spec = spec }
	end
	-- A layer with an own sprite of the element style (role = a STYLE key): brightness and rotation are explicit, a sheet
	-- gets its Grid4x4 flipbook. The engine layers underneath stay.
	local function tex(role: string, o: any): any
		local key = st[role]
		o.texture = key
		o.brightness = o.brightness or 1.2
		o.rotation = o.rotation or ANY
		if isBook(key) then
			o.flipbook = BOOK
			if o.rotation == ANY then
				o.rotation = range(-15, 15)
			end
		end
		return e(o)
	end
	-- Velocity-aligned spark streak (the sprite is a vertical streak, head up).
	local function streak(o: any): any
		o.orientation = "VelocityParallel"
		o.squash = o.squash or 1
		o.brightness = o.brightness or 2
		o.rotation = NONE
		return tex("streak", o)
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
					"ChargeStreaks",
					"cast",
					"tip",
					streak({
						rate = 60,
						lifetime = range(0.3, 0.4),
						speed = range(8, 10),
						size0 = 0.9,
						size1 = 0.2,
						transparency0 = 0,
						color0 = accent,
						color1 = core,
						shape = "Sphere",
						shapeStyle = "Surface",
						inward = true,
					})
				),
				item(
					"ChargeGlowTex",
					"cast",
					"tip",
					tex("glow", {
						rate = 10,
						lifetime = range(0.5, 0.7),
						size0 = 2.0,
						size1 = 3.4,
						transparency0 = 0.55,
						color0 = glow,
						color1 = core,
						brightness = 1.4,
					})
				),
				item(
					"ChargeChips",
					"cast",
					"tip",
					tex("chip", {
						rate = 16,
						lifetime = range(0.7, 1.0),
						speed = range(4, 5),
						size0 = 0.4,
						size1 = 0.1,
						transparency0 = 0.05,
						color0 = core,
						color1 = accent,
						shape = "Sphere",
						shapeStyle = "Surface",
						inward = true,
						rotSpeed = range(-180, 180),
					})
				),
				item(
					"ChargeWisp",
					"cast",
					"tip",
					tex("smoke", {
						rate = 7,
						lifetime = range(0.9, 1.2),
						size0 = 1.6,
						size1 = 2.8,
						transparency0 = 0.5,
						color0 = glow,
						color1 = deep,
						brightness = 1.1,
					})
				),
				item(
					"ChargeRingIn",
					"cast",
					"tip",
					tex("ring", {
						rate = 3,
						lifetime = range(0.4, 0.5),
						size0 = 4.5,
						size1 = 0.8,
						transparency0 = 0.5,
						color0 = glow,
						color1 = core,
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
			-- Two crossing rune circles at the staff tip (one flat, one standing), turning against each other.
			rune = { key = st.rune, half = 1.5, speed = 0.9, color0 = accent, color1 = glow },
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
					"BoltStreaks",
					"flight",
					"head",
					streak({
						rate = 45,
						lifetime = range(0.25, 0.4),
						speed = range(4, 8),
						spread = 10,
						size0 = 1.4,
						size1 = 0.2,
						transparency0 = 0,
						color0 = accent,
						color1 = core,
						direction = "Back",
					})
				),
				item(
					"BoltGlowTex",
					"flight",
					"head",
					tex("glow", {
						rate = 22,
						lifetime = range(0.22, 0.3),
						size0 = 2.4,
						size1 = 1.0,
						transparency0 = 0.35,
						color0 = glow,
						color1 = core,
						brightness = 1.5,
					})
				),
				item(
					"BoltWake",
					"flight",
					"head",
					tex("smoke", {
						rate = 14,
						lifetime = range(0.5, 0.7),
						size0 = 1.8,
						size1 = 3,
						transparency0 = 0.55,
						color0 = glow,
						color1 = deep,
						brightness = 1.1,
					})
				),
				item(
					"BoltChips",
					"flight",
					"head",
					tex("chip", {
						rate = 14,
						lifetime = range(0.5, 0.7),
						speed = range(1, 3),
						spread = 180,
						size0 = 0.4,
						size1 = 0.1,
						transparency0 = 0.05,
						color0 = accent,
						color1 = deep,
						rotSpeed = range(-200, 200),
					})
				),
				item(
					"LaunchRing",
					"launch",
					"head",
					tex("ring", {
						burst = 1,
						lifetime = range(0.22, 0.3),
						size0 = 1.5,
						size1 = 7,
						transparency0 = 0.3,
						color0 = core,
						color1 = glow,
						zOffset = 1,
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
			-- Tapered, flickering beam body on the head part (Kit.addTaper / placeTaper): the tail runs back along the flight.
			taper = {
				width = 0.55,
				length = 3.2,
				shape = { midFrac = 0.3, tipExtend = 1.1, flickerWidth = 0.14, flickerAlpha = 0.12 },
				layers = {
					{ name = "BoltShell", mult = 1.9, texture = "", color = glow, alpha = 0.6 },
					{ name = "BoltBeam", mult = 0.7, texture = "", color = hot, alpha = 0.05 },
					{ name = "BoltBeamGlow", mult = 2.6, texture = st.glow, color = glow, alpha = 0.5 },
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
					"ImpactStreaks",
					"burst",
					"burst",
					streak({
						burst = 30,
						lifetime = range(0.3, 0.5),
						speed = range(22, 38),
						spread = 180,
						size0 = 1.4,
						size1 = 0.2,
						transparency0 = 0,
						color0 = accent,
						color1 = core,
						accel = vec(0, -14, 0),
						drag = 1,
					})
				),
				item(
					"ImpactChips",
					"burst",
					"burst",
					tex("chip", {
						burst = 14,
						lifetime = range(0.5, 0.9),
						speed = range(8, 18),
						spread = 180,
						size0 = 0.55,
						size1 = 0.15,
						transparency0 = 0.05,
						color0 = core,
						color1 = deep,
						accel = vec(0, -22, 0),
						rotSpeed = range(-300, 300),
					})
				),
				item(
					"ImpactBook",
					"burst",
					"burst",
					tex("book", {
						burst = 3,
						lifetime = range(0.5, 0.7),
						size0 = 3,
						size1 = 9,
						transparency0 = 0.35,
						color0 = glow,
						color1 = core,
						brightness = 1.4,
					})
				),
				item(
					"ImpactWisp",
					"burst",
					"burst",
					tex("smoke", {
						burst = 4,
						lifetime = range(0.8, 1.1),
						speed = range(2, 5),
						spread = 180,
						size0 = 2.5,
						size1 = 6,
						transparency0 = 0.5,
						color0 = glow,
						color1 = deep,
						brightness = 1.1,
					})
				),
				item(
					"ImpactGlowTex",
					"burst",
					"burst",
					tex("glow", {
						burst = 3,
						lifetime = range(0.4, 0.6),
						size0 = 5,
						size1 = 12,
						transparency0 = 0.4,
						color0 = glow,
						color1 = deep,
						brightness = 1.5,
					})
				),
				item(
					"ImpactRingTex",
					"burst",
					"burst",
					tex("ring", {
						burst = 2,
						lifetime = range(0.35, 0.5),
						size0 = 2,
						size1 = 14,
						transparency0 = 0.25,
						color0 = core,
						color1 = glow,
						brightness = 1.3,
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
					"ResidueWisp",
					"residue",
					"burst",
					tex("smoke", {
						rate = 5,
						lifetime = range(0.9, 1.2),
						speed = range(0.5, 1.2),
						size0 = 1.8,
						size1 = 3.6,
						transparency0 = 0.65,
						color0 = glow,
						color1 = deep,
						accel = vec(0, 0.8, 0),
						brightness = 1.1,
					})
				),
				item(
					"ResidueChips",
					"residue",
					"burst",
					tex("chip", {
						rate = 8,
						lifetime = range(0.8, 1.1),
						speed = range(1, 2),
						spread = 180,
						size0 = 0.3,
						size1 = 0.08,
						transparency0 = 0.1,
						color0 = accent,
						color1 = deep,
						accel = vec(0, 1.4, 0),
						rotSpeed = range(-90, 90),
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
			-- A rune circle seared into the plane of the hit (on the spray host: faces the shooter, flat when neutral).
			rune = { key = st.rune, half0 = 1.6, half1 = 5.5, color0 = accent, color1 = glow },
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
					"AuraStreaks",
					"aura",
					"ground",
					streak({
						rate = 18,
						lifetime = range(1.0, 1.5),
						speed = range(3, 5),
						spread = 6,
						size0 = 1.6,
						size1 = 0.3,
						transparency0 = 0.1,
						color0 = accent,
						color1 = core,
						accel = vec(0, 1.5, 0),
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
						brightness = 1.8,
					})
				),
				item(
					"AuraChips",
					"aura",
					"ground",
					tex("chip", {
						rate = 6,
						lifetime = range(1.8, 2.2),
						speed = range(1, 2),
						spread = 20,
						size0 = 0.45,
						size1 = 0.12,
						transparency0 = 0.1,
						color0 = core,
						color1 = accent,
						accel = vec(0, 0.8, 0),
						rotSpeed = range(-90, 90),
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
					})
				),
				item(
					"AuraWisp",
					"aura",
					"ground",
					tex("smoke", {
						rate = 2.5,
						lifetime = range(1.8, 2.2),
						size0 = 4,
						size1 = 8,
						transparency0 = 0.75,
						color0 = glow,
						color1 = deep,
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
						sizeScalesWithRadius = true,
						brightness = 1.1,
					})
				),
				item(
					"AuraGlowTex",
					"aura",
					"ground",
					tex("glow", {
						rate = 3,
						lifetime = range(1.6, 2.2),
						size0 = 3,
						size1 = 6,
						transparency0 = 0.7,
						color0 = glow,
						color1 = deep,
						shape = "Disc",
						shapeStyle = "Volume",
						rateScaling = "area",
						sizeScalesWithRadius = true,
						brightness = 1.3,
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
			-- Two rune circles lying on the ground (diameter = this fraction of the radius x 2), turning against each other.
			runes = {
				outer = {
					key = st.rune,
					reach = 0.98,
					speed = 0.25,
					color0 = accent,
					color1 = glow,
					transparency = 0.45,
				},
				inner = {
					key = st.rune,
					reach = 0.6,
					speed = -0.4,
					color0 = core,
					color1 = accent,
					transparency = 0.55,
				},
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
			local spec = StaffDefs.build(kind, pal, ember, name)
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
					ember.ownTextures, -- the fire set (flipbooks, spark, ring, rune); the other elements use `shared`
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
			local runeKeys: { string } = {}
			if spec.rune ~= nil then
				table.insert(runeKeys, spec.rune.key)
			end
			for _, rune in pairs(spec.runes or {}) do
				table.insert(runeKeys, rune.key)
			end
			for _, key in ipairs(runeKeys) do
				if shared ~= nil and shared[key] == nil and ember.ownTextures[key] == nil then
					table.insert(problems, where .. ": unknown rune texture " .. tostring(key))
				end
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
