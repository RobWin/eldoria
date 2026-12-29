--!strict
-- The light_thread, dew_blessing, silver_pool and grove_bloom rigs (client presentation only, VISUAL ONLY). Data is in
-- SpellHealDefs (emitters, caps, timelines, layers), the shared emitter/rate/light/timeline helpers in SpellFxKit, the one
-- registry/folder/Heartbeat in SpellFxCore and the colour pulse in ScreenFx. The prepare entry points stay in SpellFxSpells
-- (which passes the rig the Build and `d`, see below). This module owns no connection and no folder; every instance it
-- creates is registered in the entry, so every cleanup path destroys it. Nothing runs on require.
--
-- Calm, never a shake and never an opaque dome. Every heal: a cast build-up at the caster tip (sparks sucked in at `tip`, a
-- swelling core, a thread of light to the target; without a tip the sparks gather at the target) -> ONE formation moment
-- (flash, shock, bursts, a soft ring, ONE gentle colour pulse per cast, never one per target) -> sustained layers -> a gentle
-- fade ending. The targets are followed (hosts, lights, motes); a target that disappears closes its own part early.
--   thread : a braided beam (soft halo, two crossing strands, a bright core) from the tip to the ally with motes riding it,
--            twinkles along it, a landing ripple and a ring that rises at the ally; both ends follow.
--   dew    : drops fall and glow, a soft disc and rings at the feet, a rising ring, orbiting motes and slow leaves.
--   pool   : a glassy disc with a bright core, a rim, ripples, floating moon petals, rising motes; hit() throws droplets and a
--            ripple at the struck point (rate limited, counted in the particle bound); the pool drains at the end.
--   bloom  : at every ally a flower opens (two layers of petals, a pistil, leaves, a ring, rising motes) with pollen.
-- d = { position, ... } as passed by SpellFxSpells; `tip` (Vector3) and `tipCurrent` are the optional caster tip.
-- Reduced motion: no pulse, no flash sprites or flash orbs, fewer motes, slower motion.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local EmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
local HealDefs = require(Eldoria:WaitForChild("SpellHealDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Kit = require(script.Parent:WaitForChild("SpellFxKit"))

local V3 = Vector3.new
local NEON = Enum.Material.Neon
local BALL = Enum.PartType.Ball
local CYLINDER = Enum.PartType.Cylinder
local PI = math.pi
local TAU = 2 * math.pi

local SpellFxHeals = {}

local TINY = V3(0.2, 0.2, 0.2)
local LEAF = { r = 0.3, g = 0.7, b = 0.28 }
local GOLDEN = { r = 1, g = 0.8, b = 0.3 }
local SILVER_BLUE = { r = 0.55, g = 0.72, b = 1 }
local PILLAR_DEW = { r = 0.55, g = 1, b = 0.78 }
local PILLAR_BLOOM = { r = 1, g = 0.55, b = 0.78 }
local LIFT = Core.RING_LIFT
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

local function ringSpec(c0: any, c1: any): any
	return { color0 = c0, color1 = c1, transparency = 0 }
end

-- A vertical light pillar of two Beams (a wide soft one and a narrow brighter one), bottom to top. The transparency runs
-- from `alpha`-scaled visible at the foot to fully clear at the top, so it reads as light and never as a solid column.
type Pillar = { wide: Core.BeamLine, narrow: Core.BeamLine, width: number }

local function addPillar(
	entry: Core.Entry,
	name: string,
	host: BasePart,
	width: number,
	c0: any,
	c1: any
): Pillar
	local wide = Core.addBeamLine(entry, name .. "Wide", host, width, c0, c1, 1)
	local narrow = Core.addBeamLine(entry, name .. "Core", host, width * 0.35, c1, c0, 1)
	return { wide = wide, narrow = narrow, width = width }
end

-- alpha 0..1 (0 hides the pillar); the foot is clearer than 0.45, the middle 0.7, the top 1.
local function placePillar(pillar: Pillar, foot: Vector3, height: number, alpha: number)
	local a = math.clamp(alpha, 0, 1)
	for index, line in ipairs({ pillar.wide, pillar.narrow }) do
		local base = if index == 1 then 0.4 else 0.22
		local k = Core.lerp(1, base, a)
		line.from.WorldPosition = foot
		line.to.WorldPosition = foot + V3(0, height, 0)
		line.beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, math.min(1, k + 0.12)),
			NumberSequenceKeypoint.new(0.35, k),
			NumberSequenceKeypoint.new(0.7, math.min(1, Core.lerp(k, 1, 0.55))),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
end

-- Helical ribbons: a small invisible carrier Part with a Trail spirals up around a centre. The trail is switched off for one
-- frame whenever the carrier wraps to the bottom or the centre jumps (teleport, respawn), so nothing streaks across.
type Ribbon = { part: Part, trail: Trail, lastH: number, lastCentre: Vector3? }

local function addRibbons(
	b: Kit.Build,
	entry: Core.Entry,
	name: string,
	count: number,
	c0: any,
	c1: any,
	width: number
): { Ribbon }
	local list: { Ribbon } = {}
	for i = 1, (if b.calm then 1 else count) do -- reduced motion: one ribbon
		local part = Core.addPart(entry, name .. i, CFrame.new(), TINY)
		part.Transparency = 1
		local spec = {
			width = width,
			lifetime = 0.8,
			lightEmission = 1,
			color0 = c0,
			color1 = c1,
			transparency0 = 0.05,
			transparency1 = 1,
		}
		local trail = Core.newTrail(part, name .. i .. "Trail", spec, 0, 1, entry)
		trail.Enabled = false
		list[i] = { part = part, trail = trail, lastH = 0, lastCentre = nil }
	end
	return list
end

-- strength 0..1 (below 0.05 the ribbons are off); height in studs; one turn and a half per rise.
local function placeRibbons(
	entry: Core.Entry,
	b: Kit.Build,
	ribbons: { Ribbon },
	centre: Vector3,
	radius: number,
	height: number,
	age: number,
	strength: number
)
	local count = #ribbons
	for i, ribbon in ipairs(ribbons) do
		local h = (age * 0.5 * b.motion + (i - 1) / count) % 1
		local angle = age * 2.4 * b.motion + (i - 1) * TAU / count + h * TAU * 1.5
		local r = radius * (0.7 + 0.3 * math.sin(h * PI))
		local last = ribbon.lastCentre
		local jumped = h < ribbon.lastH or (last ~= nil and (centre - last).Magnitude > 5)
		ribbon.lastH, ribbon.lastCentre = h, centre
		ribbon.part.CFrame =
			CFrame.new(centre + V3(math.cos(angle) * r, 0.2 + h * height, math.sin(angle) * r))
		ribbon.trail.Enabled = entry.visible and strength > 0.05 and not jumped
	end
end

-- ONE gentle colour pulse at the formation (none under reduced motion, never a shake).
local function formationPulse(b: Kit.Build, key: any, kind: string, at: Vector3)
	if b.calm then
		return
	end
	local colour = (HealDefs.colour :: any)[kind]
	local look: ScreenFx.Look = {
		tint = Kit.color3(colour.tint),
		brightness = colour.brightness,
		contrast = colour.contrast,
		saturation = colour.saturation,
	}
	ScreenFx.pulse(key, look, colour.peak, colour.attack, colour.duration, at, colour.near, colour.far)
end

local function armScreen(entry: Core.Entry, key: any)
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)
end

-- Progress of a heal: build-up 0..1 in the first phase (1 afterwards), whether the build-up is over, the closing 0..1.
local function stages(b: Kit.Build, phase: string, u: number): (number, boolean, number)
	local first, last = b.spans[1].name, b.spans[#b.spans].name
	local build = if phase == first then u else 1
	local formed = phase ~= first or u >= 0.999
	local close = if phase == last then Layout.smooth(u) else 0
	return build, formed, close
end

type Cast = (now: number, buildU: number, centre: Vector3) -> ()
type Status = { releasedAt: number?, arrivedAt: number? }

-- The build-up at the tip (sparks sucked in, a swelling core and a small rune turning at the staff tip), released ONCE at
-- the end of the first catalogue phase: a flash, and (with a tip, `bolt`) a tapered bolt of light that flies to the target.
-- status.arrivedAt is when the light has landed (at once without a tip): the rigs fire their formation moment then.
local function newCast(
	b: Kit.Build,
	d: any,
	spec: any,
	groups: Kit.Groups,
	gather: Part,
	kind: string,
	sprites: { [string]: string },
	bolt: boolean
): (Cast, Status)
	local entry = b.entry
	local tip: Vector3? = d.tip
	local cast = groups.rate.cast or {}
	local rune = HealDefs.runes[kind]
	local travel = if tip ~= nil then HealDefs.travel[kind] else 0
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, spec.cast.flash) else nil
	local face: Part? = if tip ~= nil then Core.addPart(entry, "CastFace", CFrame.new(tip), TINY) else nil
	local tipRune: Kit.Disc? = nil
	if face ~= nil then
		tipRune = Kit.addDisc(
			entry,
			face,
			"CastRune",
			sprites[rune.texture],
			{ color0 = rune.c0, color1 = rune.c1 }
		)
	end
	local boltPart: Part? = if tip ~= nil and bolt
		then Core.addPart(entry, "CastBolt", CFrame.new(tip), TINY)
		else nil
	local taper: Kit.Taper? = nil
	if boltPart ~= nil then
		taper = Kit.addTaper(entry, boltPart, "Bolt", {
			{ name = "BoltGlow", mult = 3.2, texture = sprites.spell_glow, color = rune.c0, alpha = 0.45 },
			{ name = "BoltCore", mult = 1, texture = "", color = spec.cast.flash, alpha = 0.05 },
		})
	end
	local status: Status = { releasedAt = nil, arrivedAt = nil }
	return function(now: number, buildU: number, centre: Vector3)
		local at = centre
		if tip ~= nil then
			at = position(tip, d.tipCurrent) or tip
		end
		gather.CFrame = CFrame.new(at)
		local dir = centre - at
		if face ~= nil and dir.Magnitude > 1e-3 then
			face.CFrame = CFrame.lookAt(at, centre)
		end
		local orb, ring = swell, tipRune
		if buildU < 1 then
			Kit.setRate(cast, 0.35 + 0.65 * buildU)
			if orb ~= nil then
				Core.placeOrb(
					entry,
					orb,
					at,
					Core.lerp(0.2, spec.cast.swell, Layout.easeOutBack(math.min(1, buildU * 1.2))),
					0.35
				)
			end
			if ring ~= nil then
				Kit.poseFacing(ring, HealDefs.runeHalf(rune.tip, buildU), now * 3 * b.motion, 0.6)
				Kit.discAlpha(ring, Core.lerp(0.9, 0.1, buildU))
			end
		elseif status.releasedAt == nil then
			status.releasedAt = now
			Kit.setRate(cast, 0)
			Kit.emitLate(b, groups.late.release, 1, HealDefs.FLASHES)
			if orb ~= nil then
				orb.Transparency = 1
			end
			if ring ~= nil then
				Kit.discAlpha(ring, 1) -- the tip rune is gone at the release
			end
			if travel <= 0 then
				status.arrivedAt = now
			end
		end
		local released = status.releasedAt
		if released ~= nil and status.arrivedAt == nil then
			local k = HealDefs.flight(now - released, travel)
			if k >= 1 then
				status.arrivedAt = now
			end
			local line = boltPart
			if line ~= nil and taper ~= nil and dir.Magnitude > 1e-3 then
				local head = at:Lerp(centre, Layout.easeOut(k))
				line.CFrame = CFrame.lookAt(head, head + dir) -- the tip leads, the tail runs back toward the caster
				Kit.placeTaper(
					taper,
					HealDefs.shape,
					0.5,
					1,
					HealDefs.boltTail((head - at).Magnitude),
					now,
					b.calm
				)
			end
		elseif taper ~= nil and released ~= nil then
			Kit.hideTaper(taper)
		end
	end,
		status
end

-- The ground rune circle of a heal: a rune and a soft disc (flat textured Beam discs on one part) LATCHED at the ground point
-- of the first step. It stays put when the target walks on; only glowing lines, it opens during the charge and fades out.
type Circle = { host: Part, rune: Kit.Disc, soft: Kit.Disc, latch: Kit.Latch, diameter: number, spin: number }

local function addCircle(
	entry: Core.Entry,
	kind: string,
	name: string,
	diameter: number,
	sprites: { [string]: string },
	at: Vector3
): Circle
	local rune = HealDefs.runes[kind]
	local host = Core.addPart(entry, name, CFrame.new(at), TINY)
	return {
		host = host,
		rune = Kit.addDisc(
			entry,
			host,
			name .. "Rune",
			sprites[rune.texture],
			{ color0 = rune.c0, color1 = rune.c1 }
		),
		soft = Kit.addDisc(
			entry,
			host,
			name .. "Soft",
			sprites.spell_glow,
			{ color0 = rune.c1, color1 = rune.c0 }
		),
		latch = Kit.newLatch(),
		diameter = diameter,
		spin = rune.spin,
	}
end

-- build 0..1 (the charge), close 0..1 (the ending); `ground` is the caller's groundY (used when it fits `centre`).
local function placeCircle(
	c: Circle,
	groundY: number?,
	centre: Vector3,
	age: number,
	motion: number,
	build: number,
	close: number
)
	local at = Kit.latch(c.latch, centre)
	c.host.CFrame = Kit.groundFrame(at, HealDefs.groundOf(groundY, at.Y), 0)
	local half = HealDefs.runeHalf(c.diameter, build) * (1 + 0.12 * close)
	local alpha = HealDefs.runeAlpha(build, close)
	Kit.poseFlat(c.rune, half, age * c.spin * motion, 0.02)
	Kit.discAlpha(c.rune, alpha)
	Kit.poseFlat(c.soft, half * 1.1, -age * 0.3 * motion, 0.01)
	Kit.discAlpha(c.soft, math.min(1, alpha + 0.4))
end

-- A ring that expands and fades once, started by `start(now)`; update(now, at) places it (hidden otherwise).
type Ripple = { start: (now: number) -> (), update: (now: number, at: Vector3) -> () }

local function newRipple(
	b: Kit.Build,
	name: string,
	at: Vector3,
	r0: number,
	r1: number,
	seconds: number,
	colours: any
): Ripple
	local ring = Core.addRing(
		b.entry,
		name,
		at + LIFT,
		r0,
		0.3,
		ringSpec(colours.ring, colours.ripple or colours.ring)
	)
	Core.setRingTransparency(ring, 1)
	local startedAt: number? = nil
	return {
		start = function(now: number)
			startedAt = now
		end,
		update = function(now: number, centre: Vector3)
			local from = startedAt
			local k = if from ~= nil then (now - from) / seconds else 1
			if k < 1 then
				ring.part.CFrame = CFrame.new(centre + LIFT)
				Core.setRingRadius(ring, Core.lerp(r0, r1, Layout.easeOut(k)))
				Core.setRingTransparency(ring, Core.lerp(0.15, 1, k))
			else
				Core.setRingTransparency(ring, 1)
			end
		end,
	}
end

-- light_thread -----------------------------------------------------------------------------------------------------------------

-- d = { position (the tip), target (Vector3), groundY?, a () -> Vector3, c () -> Vector3, maxRange }
function SpellFxHeals.thread(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = HealDefs.build("thread", b.pal, EmberDefs)
	local p = b.spell.params
	local cs = spec.colours
	local a: () -> Vector3, c: () -> Vector3 = d.a, d.c
	local key = entry
	armScreen(entry, key)
	Kit.preloadShared()
	local sprites = Kit.spriteMap(EmberDefs.textures)

	local start: Vector3 = d.position
	local host = Core.addPart(entry, "ThreadAnchor", CFrame.new(start), V3(0.5, 0.5, 0.5))
	local mid = Core.addPart(entry, "ThreadMid", CFrame.new(start), V3(0.5, 0.5, 0.5))
	local ally = Core.addPart(entry, "AllyGlow", CFrame.new(d.target), V3(2, 0.4, 2))
	local body = Core.addPart(entry, "ThreadBody", CFrame.new(start), V3(0.5, 0.5, 0.5))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = host, mid = mid, ally = ally },
		sprites,
		HealDefs.RATE_PHASES
	)
	local castRig, status =
		newCast(b, { tip = start, tipCurrent = a }, spec, groups, host, "thread", sprites, false)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, ally, spec.lights.ally, 0.5)
	local circle =
		addCircle(entry, "thread", "ThreadRune", HealDefs.runeDiameter("thread", 0), sprites, d.target)

	-- Layers: a tapered, flickering braid (soft halo, shell, bright core) with two crossing golden strands; motes riding it;
	-- a landing ripple; a rising ring ------------------------------------------------------------------------------------
	local taper = Kit.addTaper(entry, body, "Thread", {
		{ name = "ThreadHalo", mult = 3.6, texture = sprites.spell_glow, color = cs.halo, alpha = 0.5 },
		{ name = "ThreadShell", mult = 1.5, texture = "", color = cs.strand, alpha = 0.35 },
		{ name = "ThreadCore", mult = 0.55, texture = "", color = cs.core, alpha = 0.05 },
	})
	local strandA = Core.addBeamLine(entry, "StrandA", host, p.width * 0.5, cs.strand, cs.core, 0.2)
	local strandB = Core.addBeamLine(entry, "StrandB", host, p.width * 0.5, cs.core, cs.strand, 0.2)
	local lines = { strandA, strandB }
	for _, line in ipairs(lines) do
		line.beam.Segments = 14
	end
	local motes: { Part } = {}
	for i = 1, (if b.calm then 4 else spec.layers.motes) do
		motes[i] = Core.addOrb(entry, "Mote" .. i, start, cs.mote)
	end
	local ribbons = addRibbons(b, entry, "AllyRibbon", 3, cs.mote, cs.strand, 0.42)
	local allyCore = Core.addOrb(entry, "AllyCore", start, cs.halo)
	local landing = newRipple(b, "AllyRipple", d.target, 0.6, 3.4, 0.7, cs)
	local rise = Core.addRing(entry, "AllyRise", d.target, 1, 0.2, ringSpec(cs.ring, cs.mote))
	Core.setRingTransparency(rise, 1)

	local formedAt: number? = nil
	local ended = false
	local over = false
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local p0, p1 = a(), c()
		if (p1 - p0).Magnitude > p.maxRange * 1.4 and not over then
			over = true
			entry.expiresAt = math.min(entry.expiresAt, now + 0.2)
		end
		local build, formedPhase, _close = stages(b, phase, u)
		local feet = p1 - V3(0, 1.2, 0)
		host.CFrame = CFrame.new(p0)
		mid.CFrame = CFrame.new(p0:Lerp(p1, 0.5))
		ally.CFrame = CFrame.new(feet)
		castRig(now, build, p1)
		-- release: the braid flies from the tip to the ally in HealDefs.travel.thread seconds, then it lands (formation)
		local released = status.releasedAt
		local reach = if released ~= nil
			then Layout.easeOut(HealDefs.flight(now - released, HealDefs.travel.thread))
			else 0
		local formed = formedPhase and status.arrivedAt ~= nil
		local retreat = if phase == b.spans[#b.spans].name then Layout.smooth(u) else 0
		placeCircle(circle, d.groundY, feet, age, b.motion, build, retreat)

		if formedAt == nil and formed then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, HealDefs.FLASHES)
			formationPulse(b, key, "thread", p1)
			landing.start(now)
		end
		if retreat > 0 and not ended then
			ended = true
			Kit.emitLate(b, groups.late["end"], 1, HealDefs.FLASHES)
			Kit.setRate(residueRate, 1)
		end
		Kit.setRate(auraRate, if ended or formedAt == nil then 0 else 1)

		local s, e = p0:Lerp(p1, retreat), p0:Lerp(p1, reach)
		local dir = e - s
		local flying = released ~= nil and dir.Magnitude > 1e-3
		local width = (1 + 0.12 * math.sin(age * 5 * b.motion)) * (1 - retreat)
		if flying then
			body.CFrame = CFrame.lookAt(e, e + dir) -- tip at the ally end, the tail runs back toward the caster
			Kit.placeTaper(taper, HealDefs.shape, p.width, width, dir.Magnitude, now, b.calm)
		else
			Kit.hideTaper(taper)
		end
		for _, line in ipairs(lines) do
			line.from.WorldPosition, line.to.WorldPosition = s, e
		end
		local sway = (if b.calm then 0.3 else 0.9 + 0.4 * math.sin(age * 2.1)) * (1 - retreat)
		local swing = (if b.calm then 0.2 else 0.6 * math.sin(age * 3.1)) * (1 - retreat)
		strandA.beam.CurveSize0, strandA.beam.CurveSize1 = sway + swing, -sway - swing
		strandB.beam.CurveSize0, strandB.beam.CurveSize1 = -sway - swing, sway + swing
		local strandWidth = if flying then p.width * 0.5 * width else 0
		strandA.beam.Width0, strandA.beam.Width1 = strandWidth, strandWidth * 0.4
		strandB.beam.Width0, strandB.beam.Width1 = strandWidth, strandWidth * 0.4

		-- motes ride the beam on a gentle spiral
		local side = V3(0, 1, 0)
		if dir.Magnitude > 1e-3 then
			side = dir.Unit:Cross(V3(0, 1, 0))
			side = if side.Magnitude > 1e-3 then side.Unit else V3(1, 0, 0)
		end
		for i, mote in ipairs(motes) do
			local t = (age * 0.5 * b.motion + (i - 1) / #motes) % 1
			local swirl = math.sin(t * TAU * 2 + age * 3 * b.motion + i) * 0.35 * (1 - retreat)
			local pos = s:Lerp(e, t)
				+ side * swirl
				+ V3(0, math.sin(t * PI) * sway * 0.5 + 0.1 * math.sin(age * 4 + i), 0)
			local size = 0.38 + 0.12 * math.sin(age * 5 + i * 2)
			local hidden = formedAt == nil and reach < 0.15
			Core.placeOrb(
				entry,
				mote,
				pos,
				size,
				if (retreat > 0.6) or hidden then 1 else 0.25 + 0.15 * math.sin(age * 4 + i)
			)
		end
		local held = if formedAt ~= nil and not ended then 1 else 0
		placeRibbons(entry, b, ribbons, feet, 1.5, 4, age, held * (1 - retreat))
		Core.placeOrb(
			entry,
			allyCore,
			p1 - V3(0, 0.2, 0),
			(2.2 + 0.3 * math.sin(age * 3 * b.motion)) * math.min(1, reach),
			if formedAt ~= nil then Core.lerp(0.82, 1, retreat) else 1
		)
		if formedAt ~= nil then
			landing.update(now, feet)
			local cycle = (age * b.motion / spec.layers.pulsePeriod) % 1
			if not ended then
				rise.part.CFrame = CFrame.new(feet + V3(0, 2.4 * cycle, 0))
				Core.setRingRadius(rise, 1 + 0.25 * math.sin(cycle * PI))
				Core.setRingTransparency(rise, Core.lerp(0.25, 1, cycle ^ 2))
			else
				Core.setRingTransparency(rise, 1)
			end
		end
		light.base = spec.lights.ally.brightness
			* 0.9
			* reach
			* (1 - retreat)
			* (if formedAt ~= nil then 1 else 0.3)
	end)
end
-- dew_blessing -----------------------------------------------------------------------------------------------------------------

-- d = { position, where () -> Vector3, radius, height, tip?, tipCurrent? }
function SpellFxHeals.dew(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = HealDefs.build("dew", b.pal, EmberDefs)
	local p = b.spell.params
	local cs = spec.colours
	local radius: number, height: number = d.radius, d.height
	local where: () -> Vector3 = d.where
	local key = entry
	armScreen(entry, key)
	Kit.preloadShared()
	local sprites = Kit.spriteMap(EmberDefs.textures)

	local start: Vector3 = d.position
	local body = Core.addPart(entry, "DewCenter", CFrame.new(start), V3(radius * 2, 0.4, radius * 2))
	local crown =
		Core.addPart(entry, "DewCrown", CFrame.new(start + V3(0, height, 0)), V3(radius, 0.4, radius))
	local gather = Core.addPart(entry, "DewGather", CFrame.new(d.tip or start), V3(3, 3, 3))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, body = body, crown = crown },
		sprites,
		HealDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, body, spec.lights.body, 0.5)
	local castRig, status = newCast(b, d, spec, groups, gather, "dew", sprites, true)
	local formRing = newRipple(b, "DewForm", start, radius * 0.6, radius * 3.4, 0.8, cs)

	-- Layers: drops with a bright heart, a soft disc, two rings, a rising ring, motes and slow leaves ----------------------
	local drops: { Part } = {}
	local hearts: { Part } = {}
	for i = 1, p.drops do
		drops[i] = Core.addSolid(
			entry,
			"Drop" .. i,
			BALL,
			NEON,
			if i % 3 == 0 then b.pal.core else b.pal.accent,
			CFrame.new(),
			TINY
		)
	end
	for i = 1, (if b.calm then 4 else 8) do
		hearts[i] = Core.addOrb(entry, "DewMote" .. i, start, Kit.mix(cs.mote, GOLDEN, 0.45))
	end
	local leaves: { Part } = {}
	for i = 1, (if b.calm then 2 else 4) do
		leaves[i] = Core.addSolid(
			entry,
			"DewLeaf" .. i,
			CYLINDER, -- an oval leaf (a flat ellipse), tinted green instead of a flat white quad
			Enum.Material.Grass,
			if i % 2 == 0 then Kit.mix(b.pal.glow, LEAF, 0.55) else Kit.mix(b.pal.accent, LEAF, 0.55),
			CFrame.new(),
			TINY
		)
	end
	local circle = addCircle(entry, "dew", "DewRune", HealDefs.runeDiameter("dew", radius), sprites, start)
	local pillar = addPillar(entry, "DewPillar", body, math.max(3, radius * 1.5), PILLAR_DEW, cs.ring)
	local ribbons = addRibbons(b, entry, "DewRibbon", 3, PILLAR_DEW, cs.mote, 0.45)
	local bodyCore = Core.addOrb(entry, "DewCore", start, cs.halo)
	local ring = Core.addRing(entry, "DewRing", start + LIFT, radius, 0.22, b.el.aura.rings.inner)
	local rise = Core.addRing(entry, "DewRise", start, radius * 0.9, 0.16, ringSpec(cs.ring, cs.mote))
	Core.setRingTransparency(ring, 1)
	Core.setRingTransparency(rise, 1)

	local formedAt: number? = nil
	local ended = false
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, formedPhase, close = stages(b, phase, u)
		local centre = where()
		body.CFrame = CFrame.new(centre)
		crown.CFrame = CFrame.new(centre + V3(0, height, 0))
		castRig(now, build, centre + V3(0, 1, 0))
		local formed = formedPhase and status.arrivedAt ~= nil
		if formedAt == nil and formed then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, HealDefs.FLASHES)
			formationPulse(b, key, "dew", centre)
			formRing.start(now)
		end
		if close > 0 and not ended then
			ended = true
			Kit.emitLate(b, groups.late["end"], 1, HealDefs.FLASHES)
			Kit.setRate(residueRate, 1)
		end
		Kit.setRate(auraRate, if ended or formedAt == nil then 0 else 1)
		local active = (if formedAt ~= nil then 1 else Layout.smooth(build)) * (1 - close)
		local settle = Layout.easeOut(math.min(1, build))

		for i, drop in ipairs(drops) do
			if (i - 1) / #drops > active then
				drop.Transparency = 1
			else
				local pos, scale = Layout.dropState(i, #drops, age * b.motion, p.life, p.height, p.radius)
				Core.placeSolid(
					entry,
					drop,
					CFrame.new(centre + Kit.v3(pos)),
					V3(0.6 * scale, 0.6 * scale, 0.6 * scale), -- a Ball renders at its smallest axis
					0.1
				)
			end
		end
		for i, mote in ipairs(hearts) do
			local a = age * b.motion * (0.8 + 0.1 * i) + i * 2.3
			local r = radius * (0.8 + 0.2 * math.sin(i * 1.7))
			local y = ((age * 0.22 * b.motion + i / #hearts) % 1) * height * 0.8
			Core.placeOrb(
				entry,
				mote,
				centre + V3(math.cos(a) * r, y, math.sin(a) * r),
				0.65,
				Core.lerp(1, 0.4 + 0.15 * math.sin(age * 3 + i * 2), active)
			)
		end
		for i, leaf in ipairs(leaves) do
			local a = -age * b.motion * 0.7 + i * TAU / #leaves
			local y = ((age * 0.18 * b.motion + i / #leaves) % 1) * height * 0.7
			local r = radius * 1.15
			Core.placeSolid(
				entry,
				leaf,
				CFrame.new(centre + V3(math.cos(a) * r, y, math.sin(a) * r))
					* CFrame.Angles(age + i, a, 0.5)
					* FLAT,
				V3(0.05, 0.5, 0.85),
				Core.lerp(1, 0.2, active)
			)
		end
		placeCircle(circle, d.groundY, centre, age, b.motion, build, close)
		ring.part.CFrame = CFrame.new(centre + LIFT) * CFrame.Angles(0, age * 0.6 * b.motion, 0)
		Core.setRingRadius(ring, radius * (0.4 + 0.6 * settle) * (1 + 0.25 * close))
		Core.setRingTransparency(ring, Core.lerp(1, 0.5, active))
		local cycle = (age * b.motion / spec.layers.pulsePeriod) % 1
		if formedAt ~= nil and not ended then
			rise.part.CFrame = CFrame.new(centre + V3(0, height * 0.5 * cycle, 0))
			Core.setRingRadius(rise, radius * (1.2 + 0.4 * math.sin(cycle * PI)))
			Core.setRingTransparency(rise, Core.lerp(0.15, 1, cycle ^ 2))
		else
			Core.setRingTransparency(rise, 1)
		end
		if formedAt ~= nil then
			formRing.update(now, centre)
		end
		placePillar(pillar, centre, height * 1.2, active * Layout.smooth(math.min(1, build)))
		placeRibbons(
			entry,
			b,
			ribbons,
			centre,
			radius * 0.55,
			height * 0.95,
			age,
			if ended then 0 else active
		)
		Core.placeOrb(
			entry,
			bodyCore,
			centre + V3(0, 1.2, 0),
			(2.4 + 0.4 * math.sin(age * 2.6 * b.motion)) * active,
			Core.lerp(1, 0.8, active)
		)
		light.base = spec.lights.body.brightness * 0.8 * active
	end)
end

-- silver_pool ------------------------------------------------------------------------------------------------------------------

-- d = { position, where () -> Vector3, radius, tip?, tipCurrent? }
function SpellFxHeals.pool(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = HealDefs.build("pool", b.pal, EmberDefs)
	local p = b.spell.params
	local cs = spec.colours
	local radius: number = d.radius
	local where: () -> Vector3 = d.where
	local key = entry
	armScreen(entry, key)
	Kit.preloadShared()
	local sprites = Kit.spriteMap(EmberDefs.textures)

	local ground: Vector3 = d.position
	local field = Core.addPart(entry, "PoolField", CFrame.new(ground), V3(radius * 2, 0.4, radius * 2))
	local center = Core.addPart(entry, "PoolCenter", CFrame.new(ground + V3(0, 0.5, 0)), V3(1, 1, 1))
	local hitHost = Core.addPart(entry, "PoolHit", CFrame.new(ground), V3(1, 1, 1))
	local gather = Core.addPart(entry, "PoolGather", CFrame.new(d.tip or ground), V3(3, 3, 3))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, field = field, center = center, hit = hitHost },
		sprites,
		HealDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, field, spec.lights.field, radius / 8)
	local castRig, status = newCast(b, d, spec, groups, gather, "pool", sprites, true)
	local formRing = newRipple(b, "PoolForm", ground, radius * 0.2, radius * 1.3, 0.8, cs)
	local interval: number = HealDefs.hit.pool.minInterval

	-- Layers: a glassy disc and core, a soft rim, two ripples, a hit ripple, floating moon petals, rising motes ---------------
	-- the ground circle (moon rune on a soft disc), a moonlit water disc and ripple rings, all flat textured discs on one part
	local circle =
		addCircle(entry, "pool", "PoolRune", HealDefs.runeDiameter("pool", radius), sprites, ground)
	local water = Kit.addDisc(
		entry,
		circle.host,
		"PoolWater",
		sprites.spell_glow,
		{ color0 = Kit.mix(cs.water, SILVER_BLUE, 0.5), color1 = cs.waterDeep }
	)
	local waves: { Kit.Disc } = {}
	for i, name in ipairs({ "RippleA", "RippleB", "RippleC" }) do
		waves[i] = Kit.addDisc(
			entry,
			circle.host,
			name,
			sprites.spell_ring,
			{ color0 = cs.mote, color1 = if i == 3 then cs.ripple else cs.water }
		)
	end
	local pillar = addPillar(entry, "PoolPillar", field, math.max(3.5, radius * 0.9), SILVER_BLUE, cs.water)
	local rim = Core.addRing(entry, "PoolRim", ground + LIFT, radius, 0.35, b.el.aura.rings.outer)
	local hitRing =
		Core.addRing(entry, "HitRipple", ground + LIFT, radius * 0.1, 0.3, ringSpec(cs.mote, cs.ripple))
	Core.setRingTransparency(hitRing, 1)
	local petals: { Part } = {}
	for i = 1, (if b.calm then 4 else spec.layers.petals) do
		petals[i] = Core.addSolid(
			entry,
			"MoonPetal" .. i,
			CYLINDER, -- an oval moon petal, tinted blue
			Enum.Material.SmoothPlastic,
			if i % 2 == 0 then Kit.color3(cs.petal) else Kit.color3(cs.petalTip),
			CFrame.new(),
			TINY
		)
	end
	local motes: { Part } = {}
	for i = 1, (if b.calm then 3 else spec.layers.motes) do
		motes[i] = Core.addOrb(entry, "PoolMote" .. i, ground, cs.mote)
	end
	local ribbons = addRibbons(b, entry, "PoolRibbon", 3, cs.mote, SILVER_BLUE, 0.5)
	local poolCore = Core.addOrb(entry, "PoolGlowCore", ground, Kit.mix(cs.water, SILVER_BLUE, 0.5))

	local formedAt: number? = nil
	local ended = false
	local seen = b.hitAt -- hits before the cast do not count
	local lastHit = -1e9
	local hitAt = -1e9
	local hitPoint = ground
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, formedPhase, drain = stages(b, phase, u)
		local centre = where()
		field.CFrame = CFrame.new(centre)
		center.CFrame = CFrame.new(centre + V3(0, 0.5, 0))
		castRig(now, build, centre + V3(0, 0.6, 0))
		local formed = formedPhase and status.arrivedAt ~= nil
		if formedAt == nil and formed then
			formedAt = now
			Kit.emitLate(b, groups.late.form, 1, HealDefs.FLASHES)
			formationPulse(b, key, "pool", centre)
			formRing.start(now)
		end
		if drain > 0 and not ended then
			ended = true
			Kit.emitLate(b, groups.late["end"], 1, HealDefs.FLASHES)
			Kit.setRate(residueRate, 1)
		end
		local fill = Layout.easeOut(build)
		Kit.setRate(auraRate, if ended or formedAt == nil then 0 else 1)

		-- A blow on the water (hit()): droplets, a flash and a ripple at a struck point, at most once per interval.
		if b.hitAt ~= seen then
			seen = b.hitAt
			if formedAt ~= nil and not ended and now - lastHit >= interval then
				lastHit = now
				hitAt = now
				local angle, reach = b.rng() * TAU, math.sqrt(b.rng()) * radius * 0.7
				hitPoint = centre + V3(math.cos(angle) * reach, 0, math.sin(angle) * reach)
				hitHost.CFrame = CFrame.new(hitPoint + V3(0, 0.4, 0))
				Kit.emitLate(b, groups.late.hit, 1, HealDefs.FLASHES)
			end
		end
		local flash = Kit.recentFlash(b, now, HealDefs.timeline.pool.hitFlash)
		local visible = if formedAt ~= nil then 1 else 0
		local lift = centre + LIFT
		local size = radius * 2 * math.max(0.02, fill * (1 - 0.6 * drain))
		placeCircle(circle, d.groundY, centre, age, b.motion, build, drain)
		Kit.poseFlat(water, size * 0.5, age * 0.1 * b.motion, 0.03)
		Kit.discAlpha(
			water,
			if formedAt == nil
				then 1
				else Core.lerp(0.5 - 0.12 * flash + 0.05 * math.sin(age * 2.2 * b.motion), 1, drain)
		)
		rim.part.CFrame = CFrame.new(lift)
		Core.setRingRadius(rim, math.max(0.2, radius * fill * (1 - 0.6 * drain)))
		Core.setRingTransparency(rim, Core.lerp(0.5, 1, drain))
		local first, second = Layout.ripples(age * b.motion, p.ripplePeriod)
		for i, wave in ipairs(waves) do
			local t = if i == 1 then first elseif i == 2 then second else (first + 0.5) % 1
			Kit.poseFlat(wave, math.max(0.2, radius * (0.15 + 0.8 * t) * fill), 0, 0.05)
			Kit.discAlpha(wave, Core.lerp(0.4, 1, math.max(t, drain, 1 - visible)))
		end
		local k = (now - hitAt) / HealDefs.timeline.pool.hitRipple
		if k >= 0 and k < 1 then
			hitRing.part.CFrame = CFrame.new(hitPoint + LIFT)
			Core.setRingRadius(hitRing, Core.lerp(radius * 0.08, radius * 0.5, Layout.easeOut(k)))
			Core.setRingTransparency(hitRing, Core.lerp(0.1, 1, k))
		else
			Core.setRingTransparency(hitRing, 1)
		end
		if formedAt ~= nil then
			formRing.update(now, centre)
		end

		-- moon petals drift in a slow circle on the water, motes rise and fade
		for i, petal in ipairs(petals) do
			local a = age * 0.12 * b.motion + i * TAU / #petals
			local r = radius * (0.35 + 0.45 * ((i * 0.37) % 1)) * fill
			local pos = centre
				+ V3(math.cos(a) * r, LIFT.Y + 0.05 + 0.04 * math.sin(age * 1.3 + i), math.sin(a) * r)
			Core.placeSolid(
				entry,
				petal,
				CFrame.new(pos) * CFrame.Angles(0.15 * math.sin(age + i), -a + 0.6, 0) * FLAT,
				V3(0.05, 0.9, 1.7),
				Core.lerp(Core.lerp(1, 0.3 - 0.1 * flash, math.min(1, fill * 1.5) * visible), 1, drain)
			)
		end
		for i, mote in ipairs(motes) do
			local a = age * 0.3 * b.motion + i * 2.4
			local r = radius * (0.2 + 0.6 * ((i * 0.53) % 1)) * fill
			local y = ((age * 0.3 * b.motion + i / #motes) % 1) * 3
			Core.placeOrb(
				entry,
				mote,
				centre + V3(math.cos(a) * r, 0.3 + y, math.sin(a) * r),
				0.55,
				if formedAt == nil then 1 else Core.lerp(0.2 + 0.7 * (y / 3) ^ 2, 1, drain)
			)
		end
		placePillar(pillar, centre, 7, fill * (1 - drain) * visible)
		placeRibbons(
			entry,
			b,
			ribbons,
			centre,
			math.max(1.5, radius * 0.5),
			5,
			age,
			fill * (1 - drain) * visible
		)
		Core.placeOrb(
			entry,
			poolCore,
			centre + V3(0, 0.9, 0),
			math.min(radius * 0.6, 3.2) * fill * (1 - drain),
			Core.lerp(0.84 - 0.1 * flash, 1, math.max(drain, 1 - visible))
		)
		light.base = spec.lights.field.brightness * 0.6 * fill * (1 - drain) * (1 + 0.4 * flash)
	end)
end

-- grove_bloom ------------------------------------------------------------------------------------------------------------------

-- d = { allies = { { position, where () -> Vector3, lost () -> boolean }... }, radius, tip?, tipCurrent? }
function SpellFxHeals.bloom(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = HealDefs.build("bloom", b.pal, EmberDefs)
	local p = b.spell.params
	local cs = spec.colours
	local radius: number = d.radius
	local key = entry
	armScreen(entry, key)
	Kit.preloadShared()
	local sprites = Kit.spriteMap(EmberDefs.textures)

	local first: Vector3 = d.allies[1].position
	local gather = Core.addPart(entry, "BloomGather", CFrame.new(d.tip or first), V3(3, 3, 3))
	local sharedItems: { any }, allyItems: { any } = {}, {}
	for _, item in ipairs(spec.emitters) do
		table.insert(if item.host == "ally" then allyItems else sharedItems, item)
	end
	local shared = Kit.buildEmitters(b, sharedItems, { gather = gather }, sprites, HealDefs.RATE_PHASES)
	local lightHost = Core.addPart(entry, "BloomLight", CFrame.new(first), V3(0.5, 0.5, 0.5))
	local light = Kit.controlLight(b, lightHost, spec.lights.body, 0.6)
	local castRig, status = newCast(b, d, spec, shared, gather, "bloom", sprites, true)

	-- One flower per ally: a host for the emitters, two petal layers, a pistil, leaves, a ring, a ripple and rising motes.
	local allies: { any } = {}
	for index, anchor in ipairs(d.allies) do
		local host = Core.addPart(entry, "BloomAlly" .. index, CFrame.new(anchor.position), V3(2, 0.4, 2))
		local groups = Kit.buildEmitters(b, allyItems, { ally = host }, sprites, HealDefs.RATE_PHASES)
		local circle = addCircle(
			entry,
			"bloom",
			"BloomRune" .. index,
			HealDefs.runeDiameter("bloom", radius),
			sprites,
			anchor.position
		)
		local pillar =
			addPillar(entry, "BloomPillar" .. index, host, math.max(2.5, radius * 0.7), PILLAR_BLOOM, GOLDEN)
		local ripple =
			newRipple(b, "BloomRipple" .. index, anchor.position, radius * 0.4, radius * 2.2, 0.8, cs)
		local petals: { Part } = {}
		for i = 1, p.petals do
			petals[i] = Core.addSolid(
				entry,
				"Petal" .. index .. "_" .. i,
				CYLINDER,
				Enum.Material.SmoothPlastic,
				Kit.color3(cs.petal),
				CFrame.new(),
				TINY
			)
		end
		local inner: { Part } = {}
		for i = 1, spec.layers.innerPetals do
			inner[i] = Core.addSolid(
				entry,
				"PetalIn" .. index .. "_" .. i,
				CYLINDER,
				Enum.Material.SmoothPlastic,
				Kit.color3(cs.petalInner),
				CFrame.new(),
				TINY
			)
		end
		local leaves: { Part } = {}
		for i = 1, spec.layers.leaves do
			leaves[i] = Core.addSolid(
				entry,
				"BloomLeaf" .. index .. "_" .. i,
				CYLINDER,
				Enum.Material.Grass,
				if i % 2 == 0 then Kit.color3(cs.leaf) else Kit.color3(cs.leafDark),
				CFrame.new(),
				TINY
			)
		end
		local ribbons = addRibbons(b, entry, "BloomRibbon" .. index .. "_", 2, GOLDEN, PILLAR_BLOOM, 0.4)
		local pistil = Core.addOrb(entry, "Pistil" .. index, anchor.position, cs.pistil)
		local rising: { Part } = {}
		for i = 1, p.motes do
			rising[i] = Core.addOrb(entry, "BloomMote" .. index .. "_" .. i, anchor.position, cs.mote)
		end
		table.insert(allies, {
			anchor = anchor,
			host = host,
			groups = groups,
			circle = circle,
			pillar = pillar,
			ripple = ripple,
			petals = petals,
			inner = inner,
			leaves = leaves,
			pistil = pistil,
			ribbons = ribbons,
			rising = rising,
			lostAt = nil :: number?,
			last = anchor.position,
		})
	end

	local formedAt: number? = nil
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local build, formedPhase, close = stages(b, phase, u)
		local open = Layout.easeOut(build)
		local livingSum, living = V3(0, 0, 0), 0
		for _, ally in ipairs(allies) do
			if ally.lostAt == nil and ally.anchor.lost ~= nil and ally.anchor.lost() then
				ally.lostAt = now -- this target is gone: its flower closes early, the others go on
				Kit.emitLate(b, ally.groups.late["end"], 1, HealDefs.FLASHES)
				Kit.setRate(ally.groups.rate.aura, 0)
			end
			ally.last = ally.anchor.where()
			if ally.lostAt == nil then
				livingSum += ally.last
				living += 1
			end
		end
		local centroid = if living > 0 then livingSum / living else allies[1].last
		entry.position = centroid
		lightHost.CFrame = CFrame.new(centroid + V3(0, 1, 0))
		castRig(now, build, centroid + V3(0, 1, 0))
		local formed = formedPhase and status.arrivedAt ~= nil

		local fire = formedAt == nil and formed
		if fire then
			formedAt = now
			formationPulse(b, key, "bloom", centroid) -- ONE pulse for the whole cast, not one per ally
		end
		for index, ally in ipairs(allies) do
			local center: Vector3 = ally.last
			ally.host.CFrame = CFrame.new(center)
			local closing = close
			if ally.lostAt ~= nil then
				closing = math.max(close, Layout.smooth(math.min(1, (now - ally.lostAt) / 0.5)))
			end
			if fire and ally.lostAt == nil then
				Kit.emitLate(b, ally.groups.late.form, 1, HealDefs.FLASHES)
				ally.ripple.start(now)
			end
			if formedAt ~= nil and ally.lostAt == nil then
				if close > 0 and not ally.closed then
					ally.closed = true
					Kit.emitLate(b, ally.groups.late["end"], 1, HealDefs.FLASHES)
					Kit.setRate(ally.groups.rate.aura, 0)
				elseif not ally.closed and not ally.aura then
					ally.aura = true
					Kit.setRate(ally.groups.rate.aura, 1)
				end
			end
			placeCircle(ally.circle, d.groundY, center, age, b.motion, build, closing)
			ally.ripple.update(now, center)
			placePillar(ally.pillar, center, 6, if formedAt ~= nil then open * (1 - closing) else 0)
			placeRibbons(
				entry,
				b,
				ally.ribbons,
				center,
				1.3,
				4.5,
				age + index * 0.37,
				if formedAt ~= nil and ally.lostAt == nil then open * (1 - closing) else 0
			)

			local count = #ally.petals
			for i, petal in ipairs(ally.petals) do
				local g = Layout.staggered(open, i, count, 0.5)
				local tilt = Core.lerp(1.4, 0.3, Layout.easeOutBack(g)) + closing * 0.9
				local angle = (i - 1) * TAU / count + age * 0.2 * b.motion
				local len = 1.05 * (0.4 + 0.6 * g) * (1 - 0.5 * closing)
				local out = V3(math.cos(angle), 0, math.sin(angle))
				local base = center + out * radius * 0.16 + V3(0, 0.15, 0)
				local cf = CFrame.lookAt(base, base + out)
					* CFrame.Angles(tilt, 0, 0)
					* CFrame.new(0, 0, -len / 2)
				Core.placeSolid(
					entry,
					petal,
					cf * FLAT,
					V3(0.05, 1.2, math.max(0.1, len * 1.3)),
					Core.lerp(Core.lerp(1, 0.12, g), 1, closing)
				)
			end
			local innerCount = #ally.inner
			for i, petal in ipairs(ally.inner) do
				local g = Layout.staggered(open, i + 1, innerCount + 2, 0.6)
				local tilt = Core.lerp(1.5, 0.75, Layout.easeOutBack(g)) + closing * 0.7
				local angle = (i - 0.5) * TAU / innerCount - age * 0.3 * b.motion
				local len = 0.7 * (0.3 + 0.7 * g) * (1 - 0.5 * closing)
				local out = V3(math.cos(angle), 0, math.sin(angle))
				local base = center + out * radius * 0.07 + V3(0, 0.25, 0)
				local cf = CFrame.lookAt(base, base + out)
					* CFrame.Angles(tilt, 0, 0)
					* CFrame.new(0, 0, -len / 2)
				Core.placeSolid(
					entry,
					petal,
					cf * FLAT,
					V3(0.05, 0.9, math.max(0.1, len * 1.3)),
					Core.lerp(Core.lerp(1, 0.1, g), 1, closing)
				)
			end
			Core.placeOrb(
				entry,
				ally.pistil,
				center + V3(0, 0.35 + 0.1 * open, 0),
				0.6 * open * (1 + 0.15 * math.sin(age * 3 * b.motion + index)),
				Core.lerp(1, 0.2, open) * (1 - closing) + closing
			)
			local leafCount = #ally.leaves
			for i, leaf in ipairs(ally.leaves) do
				local g = Layout.staggered(open, i, leafCount, 0.4)
				local angle = (i - 0.5) * TAU / leafCount + 0.5
				local out = V3(math.cos(angle), 0, math.sin(angle))
				local sway = if b.calm then 0 else math.sin(age * 1.4 + i + index) * 0.1
				Core.placeSolid(
					entry,
					leaf,
					CFrame.lookAt(
						center + out * radius * 0.5 + V3(0, 0.1, 0),
						center + out * radius * 1.2 + V3(0, 0.5, 0)
					)
						* CFrame.Angles(sway, 0, sway)
						* FLAT,
					V3(0.05, 0.5, math.max(0.1, 1.1 * g)),
					Core.lerp(Core.lerp(1, 0.2, g), 1, closing)
				)
			end
			for i, mote in ipairs(ally.rising) do
				local pos, scale =
					Layout.dropState(i, #ally.rising, age * b.motion + index * 0.3, 1.9, 3.2, radius * 0.5)
				Core.placeOrb(entry, mote, center + Kit.v3(pos), 0.5 * scale * open * (1 - closing), 0.15)
			end
		end
		light.base = spec.lights.body.brightness * 0.8 * open * (1 - close)
	end)
end

return SpellFxHeals
