--!strict
-- The prism_ward, bark_mantle, rime_ring and leaf_wall rigs (client presentation only, VISUAL ONLY). Data is in
-- SpellWardDefs (emitters, caps, timelines, layers), the shared emitter/rate/screen/impact helpers in SpellFxKit, the one
-- registry/folder/Heartbeat in SpellFxCore and the shared shake and colour pulse in ScreenFx. The prepare entry points stay in
-- SpellFxSpells (which passes the rig the Build and `d`, see below). This module owns no connection and no folder; every
-- instance it creates is registered in the entry, so every cleanup path destroys it. Nothing runs on require.
--
-- d = { position, where? () -> Vector3 (followed centre, also moves entry.position), radius, tip? (Vector3),
--       tipCurrent? () -> Vector3? }. `tip` is the optional caster tip (context field `from`: Tool, CFrame or Vector3).
--
-- Every ward: cast build-up (sparks sucked in at the tip, or at the ward when there is no tip; with a tip also a swelling
-- core and a thread of light to the ward) -> ONE formation moment (flash, shock, bursts, soft shells and a flat ring, ONE
-- gentle colour pulse; rime_ring also ONE shake) -> sustained layers -> a shatter or fade ending.
--   prism  : hexagonal panes with glowing rims orbit the target, two tilted rings, orbiting motes, a faint breathing veil
--            (never opaque); hit() answers with a flash of the panes, a ripple ring and sparks at the struck point.
--   bark   : bark plates with sap, orbiting leaf flecks and fireflies, a leaf ring, a faint green veil; hit() jolts the plates
--            and throws leaves and chips. Both shields follow their target (hosts, lights, motes).
--   rime   : frost disc, rotating rings and a travelling pulse, spikes with glowing cores and side shards rising one after
--            another with a burst at every base, chasing glints; fixed at its ground point.
--   leaf   : swirling wall of leaves and flecks, stems at the rim, fireflies, a faint veil and a rising pulse ring.
-- Reduced motion: no shake, no pulse, no flash sprites or flash orbs, fewer motes, slower orbits.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local EmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
local WardDefs = require(Eldoria:WaitForChild("SpellWardDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Kit = require(script.Parent:WaitForChild("SpellFxKit"))

local V3 = Vector3.new
local NEON = Enum.Material.Neon
local BALL = Enum.PartType.Ball
local BLOCK = Enum.PartType.Block
local CYLINDER = Enum.PartType.Cylinder
local WEDGE = Enum.PartType.Wedge
local PI = math.pi
local TAU = 2 * math.pi

local SpellFxWards = {}

local TINY = V3(0.2, 0.2, 0.2)
local GROUND_LIFT = Core.RING_LIFT
local FLAT = CFrame.Angles(0, 0, PI / 2) -- a cylinder lies with its axis up

-- Shared helpers ------------------------------------------------------------------------------------------------------------

local function position(value: Vector3?, current: (() -> Vector3?)?): Vector3?
	if current ~= nil then
		local now = current()
		if now ~= nil then
			return now
		end
	end
	return value
end

-- Progress of a ward: build-up 0..1 before the formation, q 0..1 linear after it, gone 0..1 in the last phase.
local function stages(b: Kit.Build, fa: number, phase: string, u: number): (number, number, number, number)
	local first, last = b.spans[1].name, b.spans[#b.spans].name
	local p = if phase == first then u else 1
	local build = math.min(1, p / fa)
	local q = math.clamp((p - fa) / (1 - fa), 0, 1)
	local gone = if phase == last then Layout.smooth(u) else 0
	return build, q, gone, p
end

-- ONE gentle colour pulse (none under reduced motion); rime_ring adds its ONE shake through the Kit.
local function formationScreen(b: Kit.Build, key: any, kind: string, at: Vector3)
	local shake = (WardDefs.shake :: any)[kind]
	local colour = (WardDefs.colour :: any)[kind]
	if shake ~= nil then
		Kit.screenImpact(b, key, shake, colour, at)
		return
	end
	if b.calm then
		return
	end
	local look: ScreenFx.Look = {
		tint = Kit.color3(colour.tint),
		brightness = colour.brightness,
		contrast = colour.contrast,
		saturation = colour.saturation,
	}
	ScreenFx.pulse(key, look, colour.peak, colour.attack, colour.duration, at, colour.near, colour.far)
end

local function scaled(sizes: any, factor: number): any
	return {
		inner0 = sizes.inner0 * factor,
		inner1 = sizes.inner1 * factor,
		outer0 = sizes.outer0 * factor,
		outer1 = sizes.outer1 * factor,
	}
end

-- The soft formation shells and flat ring (Kit.newImpact), sized from the ward radius.
local function formationImpact(
	b: Kit.Build,
	kind: string,
	spec: any,
	at: Vector3,
	radius: number,
	factor: number,
	name: string
)
	local ringSpec: any = table.clone(spec.ring)
	ringSpec.radius1 = radius * 1.1
	local pulseSpec = { shells = spec.shells, shellSizes = scaled(spec.shellSizes, factor), ring = ringSpec }
	return Kit.newImpact(b, WardDefs.timeline[kind], at, pulseSpec, name)
end

type Cast = (now: number, buildU: number, centre: Vector3) -> ()

-- The build-up at the tip (sparks sucked in, a swelling core and a thread of light to the ward), released once.
local function newCast(b: Kit.Build, d: any, spec: any, groups: Kit.Groups, gather: Part): Cast
	local entry = b.entry
	local tip: Vector3? = d.tip
	local cast = groups.rate.cast or {}
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, spec.shells.flash) else nil
	local thread: Core.BeamLine? = if tip ~= nil
		then Core.addBeamLine(entry, "CastThread", gather, 0.01, spec.shells.flash, spec.shells.inner, 0.35)
		else nil
	local releasedAt: number? = nil
	return function(now: number, buildU: number, centre: Vector3)
		local at = centre
		if tip ~= nil then
			at = position(tip, d.tipCurrent) or tip
		end
		gather.CFrame = CFrame.new(at)
		local flash, line = swell, thread
		if buildU < 1 then
			Kit.setRate(cast, 0.35 + 0.65 * buildU)
			if flash ~= nil then
				Core.placeOrb(
					entry,
					flash,
					at,
					Core.lerp(0.2, spec.core.swell, Layout.easeOutBack(math.min(1, buildU * 1.2))),
					0.3
				)
			end
			if line ~= nil then
				line.from.WorldPosition = at
				line.to.WorldPosition = at:Lerp(centre, Layout.easeOut(buildU))
				line.beam.Width0, line.beam.Width1 = 0.4 * buildU, 0.1
			end
		elseif releasedAt == nil then
			releasedAt = now
			Kit.setRate(cast, 0)
			Kit.emitLate(b, groups.late.release, 1, WardDefs.FLASHES)
			if flash ~= nil then
				flash.Transparency = 1
			end
		end
		if line ~= nil and releasedAt ~= nil then
			local k = 1 - math.min(1, (now - releasedAt) / 0.3)
			line.from.WorldPosition = at
			line.beam.Width0, line.beam.Width1 = 0.4 * k, 0.1 * k
		end
	end
end

local function addDisc(entry: Core.Entry, name: string, color: any): Part
	return Core.addSolid(entry, name, CYLINDER, NEON, color, CFrame.new(), TINY)
end

local function placeDisc(entry: Core.Entry, part: Part, at: Vector3, diameter: number, transparency: number)
	local size = math.max(0.1, diameter)
	Core.placeSolid(entry, part, CFrame.new(at) * FLAT, V3(0.08, size, size), transparency)
end

local function ringSpec(c0: any, c1: any): any
	return { color0 = c0, color1 = c1, transparency = 0 }
end

-- A reaction of the shield at a struck point: the hit host moves there and the bursts of the hit emitters fire, at most
-- once per minInterval. Returns true when the bursts fired.
type Hits = { update: (now: number, centre: Vector3, radius: number, active: boolean) -> boolean }

local function newHits(b: Kit.Build, groups: Kit.Groups, hitHost: Part, minInterval: number): Hits
	local seen = b.hitAt -- hits before the cast do not count
	local lastBurst = -1e9
	return {
		update = function(now: number, centre: Vector3, radius: number, active: boolean): boolean
			if b.hitAt == seen then
				return false
			end
			seen = b.hitAt
			if not active or now - lastBurst < minInterval then
				return false
			end
			lastBurst = now
			local yaw, lift = b.rng() * TAU, b.rng() * 0.9 - 0.2
			local dir = V3(math.cos(yaw) * math.cos(lift), math.sin(lift), math.sin(yaw) * math.cos(lift))
			hitHost.CFrame = CFrame.new(centre + dir * radius)
			Kit.emitLate(b, groups.late.hit, 1, WardDefs.FLASHES)
			return true
		end,
	}
end

-- prism_ward -------------------------------------------------------------------------------------------------------------

function SpellFxWards.prism(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = WardDefs.build("prism", b.pal, EmberDefs)
	local tl = WardDefs.timeline.prism
	local p = b.spell.params
	local radius: number = d.radius
	local cs = spec.colours
	local where: () -> Vector3 = d.where
	local fa = WardDefs.formAt.prism
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)

	-- Hosts, emitters, light ------------------------------------------------------------------------------------------
	local start: Vector3 = d.position
	local body =
		Core.addPart(entry, "WardCenter", CFrame.new(start), V3(radius * 1.8, radius * 1.8, radius * 1.8))
	local gather = Core.addPart(entry, "WardGather", CFrame.new(d.tip or start), V3(3, 3, 3))
	local hitHost = Core.addPart(entry, "WardHit", CFrame.new(start), V3(1, 1, 1))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, body = body, hit = hitHost },
		EmberDefs.textures,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, body, spec.lights.body, 1)
	local cast = newCast(b, d, spec, groups, gather)
	local hits = newHits(b, groups, hitHost, WardDefs.hit.prism.minInterval)
	local impact = formationImpact(b, "prism", spec, start, radius, radius / 3, "Ward")

	-- Layers: panes with rims, a faint veil, two tilted rings, a ripple, orbiting motes -----------------------------------
	local count = p.panes
	local panes: { Part } = {}
	local rims: { Part } = {}
	for i = 1, count do
		local colour = if i % 2 == 0 then b.pal.glow else b.pal.accent
		panes[i] = Core.addSolid(entry, "Pane" .. i, BLOCK, NEON, colour, CFrame.new(), TINY)
		rims[i] = Core.addSolid(entry, "PaneRim" .. i, BLOCK, NEON, cs.edge, CFrame.new(), TINY)
	end
	local veil = Core.addSolid(entry, "WardVeil", BALL, NEON, cs.bubble, CFrame.new(), TINY)
	local ringA =
		Core.addRing(entry, "WardRingA", start, radius * 1.05, 0.14, ringSpec(cs.ring, b.pal.accent))
	local ringB = Core.addRing(entry, "WardRingB", start, radius * 1.15, 0.1, ringSpec(b.pal.accent, cs.ring))
	local ripple = Core.addRing(entry, "HitRipple", start, radius * 0.3, 0.2, ringSpec(cs.mote, cs.ring))
	Core.setRingTransparency(ripple, 1)
	Core.setRingTransparency(ringA, 1)
	Core.setRingTransparency(ringB, 1)
	local motes: { Part } = {}
	for i = 1, (if b.calm then 4 else spec.layers.motes) do
		motes[i] = Core.addOrb(entry, "WardMote" .. i, start, cs.mote)
	end

	-- Timeline --------------------------------------------------------------------------------------------------------------
	local formedAt: number? = nil
	local ended = false
	local rippleAt: number? = nil
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, q, gone, progress = stages(b, fa, phase, u)
		local grow = Layout.smooth(q)
		local centre = where()
		body.CFrame = CFrame.new(centre)
		cast(now, build, centre)

		if formedAt == nil and progress >= fa then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "prism", centre)
		end
		if formedAt ~= nil then
			impact.update(now - formedAt)
		end
		if gone > 0 and not ended then
			ended = true
			Kit.setRate(auraRate, 0)
			Kit.setRate(residueRate, 1)
			Kit.emitLate(b, groups.late["end"], 1, WardDefs.FLASHES)
		end
		Kit.setRate(auraRate, if ended then 0 else grow)

		-- A blow: panes flash, a ripple runs over the shield, sparks fly at the struck point (rate limited by newHits).
		if hits.update(now, centre, radius, grow > 0.5 and not ended) then
			rippleAt = now
		end
		local flash = Kit.recentFlash(b, now, tl.hitFlash)
		local pulse = if b.calm then 0 else 0.5 + 0.5 * math.sin(TAU * age / spec.layers.pulsePeriod)
		local time = age * b.motion
		light.base = spec.lights.body.brightness
			* (0.45 * grow * (1 - gone) + 0.9 * flash + 0.25 * pulse * grow)

		for i, pane in ipairs(panes) do
			local offset, angle = Layout.orbitPane(i, count, time, radius, p.speed, grow)
			local motion, spin, fade = Vector3.zero, 0, 0
			if ended then
				local m, s, f = Layout.breakMotion(i, count, gone, radius * 1.6)
				motion, spin, fade = Kit.v3(m), s, f
			end
			local pos = centre + Kit.v3(offset) + motion
			local facing = CFrame.lookAt(pos, pos + V3(math.cos(angle), 0, math.sin(angle)))
			local tilt = (if i % 2 == 0 then 0.28 else -0.22) + spin
			local size = (0.35 + 0.65 * Layout.easeOut(grow)) * (1 + 0.1 * flash + 0.05 * pulse)
			local transparency = Core.lerp(1, Core.lerp(0.58 - 0.28 * flash - 0.05 * pulse, 1, fade), grow)
			local cf = facing * CFrame.Angles(tilt, 0, tilt * 0.5)
			Core.placeSolid(entry, pane, cf, V3(1.5 * size, 2.1 * size, 0.08), transparency)
			Core.placeSolid(
				entry,
				rims[i],
				cf,
				V3(1.7 * size, 2.3 * size, 0.04),
				math.min(1, transparency + 0.22)
			)
		end

		-- The veil breathes and never gets close to opaque (transparency stays at 0.8 or above).
		local veilT = Core.lerp(1, spec.layers.bubble - 0.03 * pulse - 0.1 * flash, grow)
		local veilK = if ended then Core.lerp(0.82, 1, gone) else veilT
		Core.placeOrb(entry, veil, centre, radius * 2.3 * (1 + 0.03 * pulse + 0.5 * gone), veilK)

		local ringT = Core.lerp(1, 0.45 - 0.2 * pulse, grow)
		for k, ring in ipairs({ ringA, ringB }) do
			local sign = if k == 1 then 1 else -1
			ring.part.CFrame = CFrame.new(centre)
				* CFrame.Angles(
					0.12 * k * math.sin(age * 0.7),
					age * 0.5 * sign * b.motion,
					if k == 1 then 0.1 else 1.05
				)
			Core.setRingRadius(ring, radius * (1.05 + 0.1 * k + 0.5 * gone + 0.04 * pulse))
			Core.setRingTransparency(ring, Core.lerp(ringT, 1, gone))
		end

		local rk = if rippleAt ~= nil then (now - rippleAt) / tl.hitRipple else 1
		if rk < 1 then
			ripple.part.CFrame = CFrame.new(centre)
			Core.setRingRadius(ripple, Core.lerp(radius * 0.3, radius * 1.25, Layout.easeOut(rk)))
			Core.setRingTransparency(ripple, Core.lerp(0.15, 1, rk))
		else
			Core.setRingTransparency(ripple, 1)
		end

		for i, mote in ipairs(motes) do
			local a = time * (0.9 + 0.13 * i) + i * 2.4
			local r = radius * (0.85 + 0.25 * math.sin(i * 1.3)) * (1 + 0.6 * gone)
			local pos = centre + V3(math.cos(a) * r, math.sin(a * 1.3 + i) * radius * 0.55, math.sin(a) * r)
			local twinkle = 0.25 + 0.3 * math.sin(age * 4 + i * 1.7)
			Core.placeOrb(
				entry,
				mote,
				pos,
				0.2 + 0.1 * flash,
				Core.lerp(Core.lerp(1, twinkle, grow), 1, gone)
			)
		end
	end)
end

-- bark_mantle ------------------------------------------------------------------------------------------------------------

function SpellFxWards.bark(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = WardDefs.build("bark", b.pal, EmberDefs)
	local tl = WardDefs.timeline.bark
	local p = b.spell.params
	local radius: number = d.radius
	local cs = spec.colours
	local where: () -> Vector3 = d.where
	local fa = WardDefs.formAt.bark
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)

	local start: Vector3 = d.position + V3(0, 0.9, 0) -- the anchor sits at hip height: the plates ride up to the shoulders
	local body =
		Core.addPart(entry, "MantleCenter", CFrame.new(start), V3(radius * 1.8, radius * 1.8, radius * 1.8))
	local gather = Core.addPart(entry, "MantleGather", CFrame.new(d.tip or start), V3(3, 3, 3))
	local hitHost = Core.addPart(entry, "MantleHit", CFrame.new(start), V3(1, 1, 1))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, body = body, hit = hitHost },
		EmberDefs.textures,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, body, spec.lights.body, 1)
	local cast = newCast(b, d, spec, groups, gather)
	local hits = newHits(b, groups, hitHost, WardDefs.hit.bark.minInterval)
	local impact = formationImpact(b, "bark", spec, start, radius, radius / 2.6, "Mantle")

	-- Layers: plates with sap, leaf flecks, fireflies, a leaf ring, a ripple and a faint veil ------------------------------
	local count = p.plates
	local plates: { Part } = {}
	local sap: { Part } = {}
	for i = 1, count do
		plates[i] = Core.addSolid(
			entry,
			"Plate" .. i,
			BLOCK,
			Enum.Material.Wood,
			if i % 3 == 0 then cs.moss elseif i % 2 == 0 then cs.bark else cs.barkDark,
			CFrame.new(),
			TINY
		)
		sap[i] = Core.addOrb(entry, "Sap" .. i, start, cs.sap)
	end
	local flecks: { Part } = {}
	for i = 1, (if b.calm then 4 else spec.layers.leafFlecks) do
		flecks[i] = Core.addSolid(
			entry,
			"Fleck" .. i,
			CYLINDER,
			Enum.Material.Grass,
			if i % 2 == 0 then cs.leaf else cs.moss,
			CFrame.new(),
			TINY
		)
	end
	local motes: { Part } = {}
	for i = 1, (if b.calm then 3 else spec.layers.motes) do
		motes[i] = Core.addOrb(entry, "MantleMote" .. i, start, cs.mote)
	end
	local veil = Core.addSolid(entry, "MantleVeil", BALL, NEON, cs.bubble, CFrame.new(), TINY)
	local leafRing = Core.addRing(entry, "MantleRing", start, radius, 0.12, ringSpec(b.pal.glow, cs.leaf))
	Core.setRingTransparency(leafRing, 1)
	local ripple = Core.addRing(entry, "HitRipple", start, radius * 0.3, 0.2, ringSpec(cs.mote, cs.leaf))
	Core.setRingTransparency(ripple, 1)

	local formedAt: number? = nil
	local ended = false
	local rippleAt: number? = nil
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, q, gone, progress = stages(b, fa, phase, u)
		local grow = Layout.smooth(q)
		local centre = where() + V3(0, 0.9, 0)
		body.CFrame = CFrame.new(centre)
		cast(now, build, centre)

		if formedAt == nil and progress >= fa then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "bark", centre)
		end
		if formedAt ~= nil then
			impact.update(now - formedAt)
		end
		if gone > 0 and not ended then
			ended = true
			Kit.setRate(residueRate, 1)
			Kit.emitLate(b, groups.late["end"], 1, WardDefs.FLASHES)
		end
		Kit.setRate(auraRate, if ended then 0 else grow)

		if hits.update(now, centre, radius, grow > 0.5 and not ended) then
			rippleAt = now
		end
		local flash = Kit.recentFlash(b, now, tl.hitFlash)
		local pulse = if b.calm then 0 else 0.5 + 0.5 * math.sin(TAU * age / spec.layers.pulsePeriod)
		local time = age * b.motion
		light.base = spec.lights.body.brightness
			* (0.4 * grow * (1 - gone) + 0.8 * flash + 0.15 * pulse * grow)

		for i = 1, count do
			local offset, angle =
				Layout.orbitPane(i, count, time, radius * (0.3 + 0.7 * grow) + 0.35 * flash, p.speed, 1)
			local motion, fade = Vector3.zero, 0
			if ended then
				local m, _spin, f = Layout.breakMotion(i, count, gone, radius * 0.9)
				motion, fade = Kit.v3(m) + V3(0, -gone * gone * 1.4, 0), f
			end
			local drop = (1 - grow) * -1.5
			local pos = centre + V3(offset.x, offset.y * 0.8 + drop, offset.z) + motion
			local face = CFrame.lookAt(pos, pos + V3(math.cos(angle), 0, math.sin(angle)))
			local roll = (if i % 2 == 0 then 0.2 else -0.15)
				+ fade * 1.4
				+ flash * 0.25 * (if i % 2 == 0 then 1 else -1)
			local transparency = Core.lerp(1, fade, grow)
			Core.placeSolid(
				entry,
				plates[i],
				face * CFrame.Angles(0.12, 0, roll),
				V3(1.15, 1.6, 0.36),
				transparency
			)
			Core.placeOrb(
				entry,
				sap[i],
				(face * CFrame.new(0, 0.15, -0.22)).Position,
				0.2 * (1 + flash + 0.2 * pulse),
				Core.lerp(1, Core.lerp(0.25, 1, fade), grow)
			)
		end

		for i, fleck in ipairs(flecks) do
			local a = -time * (0.8 + 0.06 * i) + i * 2.1
			local r = radius * (1.05 + 0.18 * math.sin(i * 1.7)) * (1 + 0.7 * gone)
			local pos = centre
				+ V3(
					math.cos(a) * r,
					math.sin(a * 0.9 + i) * radius * 0.45 - gone * gone * 2,
					math.sin(a) * r
				)
			Core.placeSolid(
				entry,
				fleck,
				CFrame.new(pos) * CFrame.Angles(age * 1.4 + i, a, 0.6 * math.sin(age * 2 + i)) * FLAT,
				V3(0.05, 0.4, 0.7),
				Core.lerp(1, 0.1, grow) * (1 - gone) + gone
			)
		end
		for i, mote in ipairs(motes) do
			local a = time * (0.6 + 0.2 * i) + i * 2.8
			local r = radius * (0.8 + 0.2 * math.sin(i))
			local pos = centre + V3(math.cos(a) * r, math.sin(a * 1.4 + i) * radius * 0.6, math.sin(a) * r)
			local glow = 0.2 + 0.3 * math.sin(age * 3 + i * 2)
			Core.placeOrb(entry, mote, pos, 0.2 + 0.08 * flash, Core.lerp(Core.lerp(1, glow, grow), 1, gone))
		end

		local veilK = if ended
			then Core.lerp(0.85, 1, gone)
			else Core.lerp(1, spec.layers.bubble - 0.03 * pulse - 0.1 * flash, grow)
		Core.placeOrb(entry, veil, centre, radius * 2.2 * (1 + 0.03 * pulse), veilK)
		leafRing.part.CFrame = CFrame.new(centre) * CFrame.Angles(0.15, age * 0.45 * b.motion, 0.1)
		Core.setRingRadius(leafRing, radius * (1.1 + 0.04 * pulse + 0.4 * gone))
		Core.setRingTransparency(leafRing, Core.lerp(Core.lerp(1, 0.5, grow), 1, gone))
		local rk = if rippleAt ~= nil then (now - rippleAt) / tl.hitRipple else 1
		if rk < 1 then
			ripple.part.CFrame = CFrame.new(centre)
			Core.setRingRadius(ripple, Core.lerp(radius * 0.3, radius * 1.2, Layout.easeOut(rk)))
			Core.setRingTransparency(ripple, Core.lerp(0.15, 1, rk))
		else
			Core.setRingTransparency(ripple, 1)
		end
	end)
end

-- rime_ring --------------------------------------------------------------------------------------------------------------

function SpellFxWards.rime(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = WardDefs.build("rime", b.pal, EmberDefs)
	local p = b.spell.params
	local radius: number = d.radius
	local cs = spec.colours
	local ground: Vector3 = d.position
	local fa = WardDefs.formAt.rime
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)

	local field =
		Core.addPart(entry, "RimeField", CFrame.new(ground + V3(0, 0.3, 0)), V3(radius * 2, 0.4, radius * 2))
	local center = Core.addPart(entry, "RimeCenter", CFrame.new(ground + V3(0, 0.5, 0)), V3(1, 1, 1))
	local edge = Core.addPart(entry, "RimeEdge", CFrame.new(ground), V3(1, 1, 1))
	local gather = Core.addPart(entry, "RimeGather", CFrame.new(d.tip or ground), V3(3, 3, 3))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, field = field, center = center, edge = edge },
		EmberDefs.textures,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, field, spec.lights.field, radius / 8)
	local cast = newCast(b, d, spec, groups, gather)
	local impact = formationImpact(b, "rime", spec, ground + V3(0, 0.5, 0), radius, radius / 7, "Rime")

	-- Layers: frost disc, rings, a travelling pulse, spikes with cores and side shards -----------------------------------------
	local rings = b.el.aura.rings
	local ring = Core.addRing(entry, "RimeRing", ground + Core.RING_LIFT, radius * 0.1, 0.55, rings.outer)
	local inner = Core.addRing(entry, "RimeInner", ground + Core.RING_LIFT, radius * 0.1, 0.3, rings.inner)
	local pulseRing = Core.addRing(
		entry,
		"RimePulse",
		ground + Core.RING_LIFT,
		radius * 0.1,
		0.3,
		ringSpec(cs.pulse, cs.spike)
	)
	Core.setRingTransparency(ring, 1)
	Core.setRingTransparency(inner, 1)
	Core.setRingTransparency(pulseRing, 1)
	local disc = addDisc(entry, "RimeDisc", cs.disc)
	local count = p.spikes
	local spikes: { Part } = {}
	local cores: { Part } = {}
	local shards: { Part } = {}
	for i = 1, count do
		spikes[i] = Core.addSolid(
			entry,
			"Spike" .. i,
			WEDGE,
			Enum.Material.Ice,
			if i % 2 == 0 then cs.spikePale else cs.spike,
			CFrame.new(),
			TINY
		)
		cores[i] = Core.addSolid(entry, "SpikeCore" .. i, WEDGE, NEON, cs.core, CFrame.new(), TINY)
		shards[i] =
			Core.addSolid(entry, "SpikeShard" .. i, WEDGE, Enum.Material.Ice, cs.shard, CFrame.new(), TINY)
	end

	local formedAt: number? = nil
	local ended = false
	local erupted: { [number]: boolean } = {}
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, q, gone, progress = stages(b, fa, phase, u)
		local grow = Layout.easeOut(q)
		cast(now, build, ground + V3(0, 1, 0))

		if formedAt == nil and progress >= fa then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "rime", ground)
		end
		if formedAt ~= nil then
			impact.update(now - formedAt)
		end
		if gone > 0 and not ended then
			ended = true
			Kit.setRate(residueRate, 1)
			Kit.emitLate(b, groups.late["end"], 1, WardDefs.FLASHES)
		end
		Kit.setRate(auraRate, if ended then 0 else grow)
		local pulse = if b.calm then 0 else 0.5 + 0.5 * math.sin(TAU * age / spec.layers.pulsePeriod)
		light.base = spec.lights.field.brightness * (0.3 + 0.7 * grow) * (1 - gone) * (0.9 + 0.2 * pulse)

		local r = radius * grow
		local spin = age * b.motion
		Core.setRingRadius(ring, math.max(0.2, r))
		Core.setRingRadius(inner, math.max(0.2, r * 0.7))
		Core.setRingTransparency(ring, Core.lerp(1, 0.05, math.min(1, grow * 3)) * (1 - gone) + gone)
		Core.setRingTransparency(inner, Core.lerp(1, 0.3, math.min(1, grow * 3)) * (1 - gone) + gone)
		ring.part.CFrame = CFrame.new(ground + Core.RING_LIFT) * CFrame.Angles(0, spin * 0.2, 0)
		inner.part.CFrame = CFrame.new(ground + Core.RING_LIFT) * CFrame.Angles(0, -spin * 0.35, 0)
		placeDisc(entry, disc, ground + V3(0, 0.05, 0), r * 2, Core.lerp(1, 0.9, grow) * (1 - gone) + gone)

		-- A pulse runs from the middle to the rim every pulsePeriod and fades (parts only, no particles).
		local cycle = (age / spec.layers.pulsePeriod) % 1
		if grow >= 1 and not ended then
			pulseRing.part.CFrame = CFrame.new(ground + Core.RING_LIFT)
			Core.setRingRadius(pulseRing, math.max(0.2, radius * Layout.easeOut(cycle)))
			Core.setRingTransparency(pulseRing, Core.lerp(0.25, 1, cycle))
		else
			Core.setRingTransparency(pulseRing, 1)
		end

		for i = 1, count do
			local g = Layout.staggered(q, i, count, 0.6)
			local rise = Layout.easeOutBack(g)
			local angle = (i - 1) * TAU / count + spin * 0.2
			local base = ground + GROUND_LIFT + V3(math.cos(angle) * r, 0, math.sin(angle) * r)
			if g > 0.05 and not erupted[i] then
				erupted[i] = true
				edge.CFrame = CFrame.new(base + V3(0, 0.3, 0))
				Kit.emitLate(b, groups.late.spike, 1, nil)
			end
			local height = (1.3 + 1.1 * ((i * 0.47) % 1)) * rise * (1 - 0.88 * gone)
			local tall = math.max(0.1, height)
			local lean = CFrame.Angles(0, -angle, 0) * CFrame.Angles(0, 0, -0.18)
			local transparency = if g <= 0.05 then 1 else Core.lerp(0.2, 1, gone)
			Core.placeSolid(
				entry,
				spikes[i],
				CFrame.new(base + V3(0, height / 2, 0)) * lean,
				V3(0.4, tall, 0.3),
				transparency
			)
			-- a glowing core that a glint chases round the rim
			local chase = (age * spec.layers.glintSpeed * b.motion - (i - 1) / count) % 1
			local glint = if b.calm then 0.5 else 0.5 + 0.5 * math.sin(chase * TAU)
			Core.placeSolid(
				entry,
				cores[i],
				CFrame.new(base + V3(0, height / 2, 0)) * lean,
				V3(0.14, tall * 0.92, 0.12),
				if g <= 0.05 then 1 else Core.lerp(0.55 - 0.35 * glint, 1, gone)
			)
			-- a small shard leaning the other way at the foot
			local small = math.max(0.1, height * 0.5)
			local side = CFrame.Angles(0, -angle + 0.7, 0) * CFrame.Angles(0, 0, 0.32)
			Core.placeSolid(
				entry,
				shards[i],
				CFrame.new(base + V3(math.cos(angle + 0.18) * 0.35, small / 2, math.sin(angle + 0.18) * 0.35))
					* side,
				V3(0.3, small, 0.22),
				if g <= 0.15 then 1 else Core.lerp(0.3, 1, gone)
			)
		end
	end)
end

-- leaf_wall --------------------------------------------------------------------------------------------------------------

function SpellFxWards.leaf(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = WardDefs.build("leaf", b.pal, EmberDefs)
	local p = b.spell.params
	local radius: number = d.radius
	local cs = spec.colours
	local where: () -> Vector3 = d.where
	local fa = WardDefs.formAt.leaf
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)

	local start: Vector3 = d.position
	local wall = Core.addPart(
		entry,
		"LeafWallHost",
		CFrame.new(start + V3(0, p.height / 2, 0)),
		V3(radius * 2, p.height, radius * 2)
	)
	local field = Core.addPart(entry, "LeafField", CFrame.new(start), V3(radius * 2, 0.4, radius * 2))
	local center = Core.addPart(entry, "LeafCenter", CFrame.new(start + V3(0, 0.5, 0)), V3(1, 1, 1))
	local gather = Core.addPart(entry, "LeafGather", CFrame.new(d.tip or start), V3(3, 3, 3))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, wall = wall, field = field, center = center },
		EmberDefs.textures,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, wall, spec.lights.wall, radius / 8)
	local cast = newCast(b, d, spec, groups, gather)
	local impact = formationImpact(b, "leaf", spec, start + V3(0, 0.5, 0), radius, radius / 7, "Leaf")

	-- Layers: leaves and flecks wrapping the wall, stems at the rim, fireflies, a faint veil, base rings, a rising pulse ------
	local leaves: { Part } = {}
	for i = 1, p.leaves do
		local colour = Kit.mix(b.pal.glow, b.pal.accent, (i * 0.31) % 1)
		leaves[i] = Core.addSolid(
			entry,
			"Leaf" .. i,
			CYLINDER,
			NEON,
			Kit.mix(colour, b.pal.deep, 0.25),
			CFrame.new(),
			TINY
		)
	end
	local flecks: { Part } = {}
	for i = 1, (if b.calm then 6 else math.clamp(math.floor(radius * 1.2), 8, 16)) do
		flecks[i] = Core.addSolid(
			entry,
			"Fleck" .. i,
			CYLINDER,
			Enum.Material.Grass,
			if i % 2 == 0 then cs.leaf else cs.leafDark,
			CFrame.new(),
			TINY
		)
	end
	local stems: { Part } = {}
	for i = 1, spec.layers.stems do
		stems[i] = Core.addSolid(entry, "Stem" .. i, BLOCK, Enum.Material.Grass, cs.stem, CFrame.new(), TINY)
	end
	local motes: { Part } = {}
	for i = 1, (if b.calm then 3 else spec.layers.motes) do
		motes[i] = Core.addOrb(entry, "WallMote" .. i, start, cs.mote)
	end
	local veil = Core.addSolid(entry, "WallVeil", CYLINDER, NEON, cs.veil, CFrame.new(), TINY)
	local base = Core.addRing(entry, "WallBase", start + Core.RING_LIFT, radius, 0.3, b.el.aura.rings.outer)
	local baseInner =
		Core.addRing(entry, "WallInner", start + Core.RING_LIFT, radius * 0.7, 0.2, b.el.aura.rings.inner)
	local rise = Core.addRing(entry, "WallPulse", start, radius, 0.16, ringSpec(cs.mote, b.pal.glow))
	Core.setRingTransparency(base, 1)
	Core.setRingTransparency(baseInner, 1)
	Core.setRingTransparency(rise, 1)

	local formedAt: number? = nil
	local ended = false
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, q, gone, progress = stages(b, fa, phase, u)
		local grow = Layout.easeOut(q)
		local centre = where()
		wall.CFrame = CFrame.new(centre + V3(0, p.height / 2, 0))
		field.CFrame = CFrame.new(centre)
		center.CFrame = CFrame.new(centre + V3(0, 0.5, 0))
		cast(now, build, centre + V3(0, 1.2, 0))

		if formedAt == nil and progress >= fa then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "leaf", centre)
		end
		if formedAt ~= nil then
			impact.update(now - formedAt)
		end
		if gone > 0 and not ended then
			ended = true
			Kit.setRate(residueRate, 1)
			Kit.emitLate(b, groups.late["end"], 1, WardDefs.FLASHES)
		end
		Kit.setRate(auraRate, if ended then 0 else grow)
		local pulse = if b.calm then 0 else 0.5 + 0.5 * math.sin(TAU * age / spec.layers.pulsePeriod)
		light.base = spec.lights.wall.brightness * 0.5 * (1 - gone) * grow * (0.9 + 0.2 * pulse)
		local time = age * p.speed * b.motion

		for i, leaf in ipairs(leaves) do
			local pos, angle, roll =
				Layout.leafState(i, #leaves, age, radius, p.height, p.speed * b.motion, grow)
			local out = V3(math.cos(angle), 0, math.sin(angle))
			local at = centre + Kit.v3(pos) + out * gone * 1.5 - V3(0, gone * gone * 1.5, 0)
			local cf = CFrame.new(at)
				* CFrame.Angles(0, -angle + PI / 2, 0)
				* CFrame.Angles(roll * 0.4 * b.motion, 0, 0.5 * math.sin(roll * b.motion))
			Core.placeSolid(
				entry,
				leaf,
				cf * FLAT,
				V3(0.05, 0.55, 1.0),
				Core.lerp(Core.lerp(1, 0.3, grow), 1, gone)
			)
		end
		for i, fleck in ipairs(flecks) do
			local lane = (i - 1) / #flecks
			local y = ((lane * 3.7 + age * 0.3) % 1) * p.height * grow
			local a = -time * 0.8 + lane * TAU * 2 + y * 0.3
			local r = radius * (0.88 + 0.08 * math.sin(age * 1.5 + i)) + gone * 1.2
			Core.placeSolid(
				entry,
				fleck,
				CFrame.new(centre + V3(math.cos(a) * r, y - gone * gone * 1.5, math.sin(a) * r))
					* CFrame.Angles(age + i, a, 0.4)
					* FLAT,
				V3(0.05, 0.4, 0.7),
				Core.lerp(Core.lerp(1, 0.15, grow), 1, gone)
			)
		end
		for i, stem in ipairs(stems) do
			local g = Layout.staggered(q, i, #stems, 0.5)
			local height = p.height
				* (0.45 + 0.4 * ((i * 0.53) % 1))
				* Layout.easeOutBack(g)
				* (1 - 0.9 * gone)
			local tall = math.max(0.1, height)
			local a = (i - 1) * TAU / #stems + 0.3
			local sway = if b.calm then 0 else math.sin(age * 1.6 + i) * 0.12
			Core.placeSolid(
				entry,
				stem,
				CFrame.new(
					centre
						+ GROUND_LIFT
						+ V3(math.cos(a) * radius * 0.98, tall / 2, math.sin(a) * radius * 0.98)
				) * CFrame.Angles(sway, -a, sway),
				V3(0.3, tall, 0.3),
				if g <= 0.05 then 1 else gone
			)
		end
		for i, mote in ipairs(motes) do
			local a = time * (0.5 + 0.15 * i) + i * 2.6
			local y = ((age * 0.25 + i / #motes) % 1) * p.height
			local r = radius * (0.7 + 0.2 * math.sin(i * 1.9))
			local glow = 0.2 + 0.3 * math.sin(age * 3 + i * 2)
			Core.placeOrb(
				entry,
				mote,
				centre + V3(math.cos(a) * r, y, math.sin(a) * r),
				0.22,
				Core.lerp(Core.lerp(1, glow, grow), 1, gone)
			)
		end

		Core.placeSolid(
			entry,
			veil,
			CFrame.new(centre + V3(0, p.height / 2, 0)) * FLAT,
			V3(math.max(0.1, p.height * grow), radius * 2, radius * 2),
			if ended then Core.lerp(0.9, 1, gone) else Core.lerp(1, spec.layers.veil - 0.02 * pulse, grow)
		)
		base.part.CFrame = CFrame.new(centre + Core.RING_LIFT) * CFrame.Angles(0, age * 0.3 * b.motion, 0)
		baseInner.part.CFrame = CFrame.new(centre + Core.RING_LIFT)
			* CFrame.Angles(0, -age * 0.5 * b.motion, 0)
		Core.setRingRadius(base, radius * (0.4 + 0.6 * grow))
		Core.setRingRadius(baseInner, radius * 0.7 * (0.4 + 0.6 * grow))
		Core.setRingTransparency(base, Core.lerp(Core.lerp(1, 0.3, grow), 1, gone))
		Core.setRingTransparency(baseInner, Core.lerp(Core.lerp(1, 0.45, grow), 1, gone))
		local cycle = (age / spec.layers.pulsePeriod) % 1
		if grow >= 1 and not ended then
			rise.part.CFrame = CFrame.new(centre + V3(0, p.height * cycle, 0))
			Core.setRingRadius(rise, radius * (1 + 0.05 * math.sin(cycle * PI)))
			Core.setRingTransparency(rise, Core.lerp(0.2, 1, cycle ^ 2))
		else
			Core.setRingTransparency(rise, 1)
		end
	end)
end

return SpellFxWards
