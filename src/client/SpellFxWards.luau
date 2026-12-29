--!strict
-- The prism_ward, bark_mantle, rime_ring and leaf_wall rigs (client presentation only, VISUAL ONLY). Data is in
-- SpellWardDefs (emitters, caps, timelines, layers, runes), the shared emitter/rate/screen/impact/disc/taper helpers in
-- SpellFxKit, the one registry/folder/Heartbeat in SpellFxCore and the shared shake and colour pulse in ScreenFx. The prepare
-- entry points stay in SpellFxSpells (which passes the rig the Build and `d`, see below). This module owns no connection and
-- no folder; every instance it creates is registered in the entry, so every cleanup path destroys it. Nothing runs on require.
--
-- d = { position, groundY?, where? () -> Vector3 (followed centre, also moves entry.position), radius, tip? (Vector3),
--       tipCurrent? () -> Vector3? }. `tip` is the optional caster tip (context field `from`: Tool, CFrame or Vector3).
--
-- Phases of every ward: CHARGE (the whole first catalogue phase: sparks sucked in at the tip, a swelling core, a thread of
-- light to the ward, a small rune at the tip, the ground rune circle fading in and growing) -> RELEASE exactly at the end
-- of that phase (flash, formation burst, ONE gentle colour pulse; rime_ring also ONE shake; an edge ring runs out over the
-- ground) -> HOLD / IMPACT (sustained layers, hit reactions) -> AFTERGLOW (the last phase: break or fade, rune fades, residue).
-- The ground rune circle is a flat textured Beam disc (glowing lines only) on the groundY of the caster (without it: under
-- the anchor); it stays where the cast began and only the followed shields carry it along after the release.
--   prism  : faceted translucent panes with glowing rims and a star glint each orbit the target, two tilted rings, motes, a
--            faint breathing veil; hit() answers with a flash of the panes, a ripple ring, a kick of the rune edge and sparks.
--   bark   : bark plates with a bark-chip texture and sap, orbiting leaf discs and fireflies, a leaf ring, a faint green
--            veil; hit() jolts the plates and throws leaves and chips. Both shields follow their target.
--   rime   : frost rune and an expanding ring, ice spikes with tapered glowing cores and side shards rising one after
--            another with a frost flipbook burst at every base, chasing glints; fixed at its ground point.
--   leaf   : a dense swirling wall of textured leaf discs, tapered vines at the rim, fireflies, a faint veil and a rising
--            pulse ring.
-- Reduced motion: no shake, no pulse, no flash sprites or flash orbs, fewer motes, slower orbits, steady glints.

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

-- Progress of a ward (WardDefs.progress): build 0..1 over the charge, q 0..1 over the growth after the release, gone 0..1 in
-- the last phase.
local function stages(
	b: Kit.Build,
	phase: string,
	u: number,
	since: number?,
	growTime: number
): (number, number, number)
	local build, q = WardDefs.progress(phase == b.spans[1].name, u, since, growTime)
	local gone = if phase == b.spans[#b.spans].name then Layout.smooth(u) else 0
	return build, q, gone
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

-- Beam discs are not parts: they ignore the entry's visibility, so a hidden entry gets transparency 1.
local function shown(entry: Core.Entry, transparency: number): number
	return if entry.visible then transparency else 1
end

-- The ground rune circle: a textured Beam disc (glowing lines) plus an edge ring disc that runs out at the release and
-- kicks at a hit. The circle stays where the cast began (latched); `follow` carries it along after the release.
type GroundRune = {
	place: (
		centre: Vector3,
		follow: boolean,
		radius: number,
		age: number,
		size: number,
		alpha: number,
		q: number?,
		kick: number,
		gone: number
	) -> (),
	hide: () -> (),
}

local function newGroundRune(
	b: Kit.Build,
	name: string,
	spec: any,
	sprites: { [string]: string },
	groundY: number
): GroundRune
	local entry = b.entry
	local host = Core.addPart(entry, name, CFrame.new(), TINY)
	local circle = Kit.addDisc(entry, host, name .. "Circle", sprites[spec.texture], spec)
	local edge = Kit.addDisc(
		entry,
		host,
		name .. "Edge",
		sprites.spell_ring,
		{ color0 = spec.color1, color1 = spec.color0 }
	)
	local latched = Kit.newLatch()
	Kit.discAlpha(circle, 1)
	Kit.discAlpha(edge, 1)
	return {
		place = function(centre, follow, radius, age, size, alpha, q, kick, gone)
			local at = if follow then centre else Kit.latch(latched, centre)
			host.CFrame = Kit.groundFrame(at, groundY, 0)
			local full = radius * spec.scale * 0.5
			Kit.poseFlat(circle, math.max(0.05, full * size), age * spec.spin * b.motion, 0.02)
			Kit.discAlpha(circle, shown(entry, alpha))
			local edgeHalf, edgeAlpha = full, 1
			if q ~= nil and q < 1 then
				edgeHalf = full * (0.4 + 0.65 * q)
				edgeAlpha = Core.lerp(0.25, 1, q ^ 0.6)
			elseif kick > 0 then
				edgeHalf = full * size * (1 + 0.2 * (1 - kick))
				edgeAlpha = Core.lerp(1, 0.3, kick)
			end
			Kit.poseFlat(edge, math.max(0.05, edgeHalf), 0, 0.03)
			Kit.discAlpha(edge, shown(entry, edgeAlpha * (1 - gone) + gone))
		end,
		hide = function()
			Kit.discAlpha(circle, 1)
			Kit.discAlpha(edge, 1)
		end,
	}
end

type Cast = (now: number, buildU: number, centre: Vector3) -> ()

-- The build-up at the tip (sparks sucked in, a swelling core, a small rune and a thread of light to the ward), released once
-- when the charge phase ends.
local function newCast(
	b: Kit.Build,
	d: any,
	spec: any,
	groups: Kit.Groups,
	gather: Part,
	sprites: { [string]: string }
): Cast
	local entry = b.entry
	local tip: Vector3? = d.tip
	local cast = groups.rate.cast or {}
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, spec.shells.flash) else nil
	local thread: Core.BeamLine? = if tip ~= nil
		then Core.addBeamLine(entry, "CastThread", gather, 0.01, spec.shells.flash, spec.shells.inner, 0.35)
		else nil
	local tipSpec = spec.runes.tip
	local tipRune: Kit.Disc? = if tip ~= nil
		then Kit.addDisc(entry, gather, "TipRune", sprites[tipSpec.texture], tipSpec)
		else nil
	local releasedAt: number? = nil
	return function(now: number, buildU: number, centre: Vector3)
		local at = centre
		if tip ~= nil then
			at = position(tip, d.tipCurrent) or tip
		end
		gather.CFrame = if (centre - at).Magnitude > 0.05 then CFrame.lookAt(at, centre) else CFrame.new(at)
		local flash, line, rune = swell, thread, tipRune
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
			if rune ~= nil then
				Kit.poseFacing(
					rune,
					tipSpec.diameter * 0.5 * math.max(0.05, Layout.easeOut(buildU)),
					now * tipSpec.spin * b.motion,
					tipSpec.offset
				)
				Kit.discAlpha(rune, shown(entry, Core.lerp(1, tipSpec.transparency, math.min(1, buildU * 3))))
			end
		elseif releasedAt == nil then
			releasedAt = now
			Kit.setRate(cast, 0)
			Kit.emitLate(b, groups.late.release, 1, WardDefs.FLASHES)
			if flash ~= nil then
				flash.Transparency = 1
			end
			if rune ~= nil then
				Kit.discAlpha(rune, 1)
			end
		end
		if line ~= nil and releasedAt ~= nil then
			local k = 1 - math.min(1, (now - releasedAt) / 0.3)
			line.from.WorldPosition = at
			line.beam.Width0, line.beam.Width1 = 0.4 * k, 0.1 * k
		end
	end
end

local function ringSpec(c0: any, c1: any): any
	return { color0 = c0, color1 = c1, transparency = 0 }
end

-- A hidden block that carries a textured flat disc (a leaf or a petal): placed by a frame, shown by the disc.
local function addLeafDisc(
	entry: Core.Entry,
	name: string,
	textureId: string,
	c0: any,
	c1: any
): (Part, Kit.Disc)
	local host = Core.addSolid(entry, name, BLOCK, Enum.Material.SmoothPlastic, c0, CFrame.new(), TINY)
	local disc = Kit.addDisc(entry, host, name .. "Tex", textureId, { color0 = c0, color1 = c1 })
	return host, disc
end

local function placeLeafDisc(
	entry: Core.Entry,
	host: Part,
	disc: Kit.Disc,
	frame: CFrame,
	half: number,
	transparency: number
)
	Core.placeSolid(entry, host, frame, TINY, 1)
	Kit.poseFlat(disc, math.max(0.05, half), 0, 0)
	Kit.discAlpha(disc, shown(entry, transparency))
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
	local growTime = WardDefs.grow.prism
	local sprites = Kit.spriteMap(EmberDefs.textures)
	local groundY = WardDefs.groundLevel(d.groundY, d.position.Y, WardDefs.groundDrop.prism)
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
		sprites,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, body, spec.lights.body, 1)
	local cast = newCast(b, d, spec, groups, gather, sprites)
	local hits = newHits(b, groups, hitHost, WardDefs.hit.prism.minInterval)
	local impact = formationImpact(b, "prism", spec, start, radius, radius / 3, "Ward")
	local rune = newGroundRune(b, "WardRune", spec.runes.ground, sprites, groundY)

	-- Layers: translucent panes with rims and a star glint each, a faint veil, two tilted rings, a ripple, motes --------------
	local count = p.panes
	local panes: { Part } = {}
	local rims: { Part } = {}
	local facets: { Kit.Disc } = {}
	for i = 1, count do
		local colour = if i % 2 == 0 then b.pal.glow else b.pal.accent
		panes[i] = Core.addSolid(entry, "Pane" .. i, BLOCK, NEON, colour, CFrame.new(), TINY)
		rims[i] = Core.addSolid(entry, "PaneRim" .. i, BLOCK, NEON, cs.edge, CFrame.new(), TINY)
		facets[i] = Kit.addDisc(
			entry,
			panes[i],
			"PaneFacet" .. i,
			sprites.spell_star,
			{ color0 = cs.mote, color1 = cs.edge }
		)
		Kit.discAlpha(facets[i], 1)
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
		local justFormed = false
		if formedAt == nil and phase ~= b.spans[1].name then
			formedAt = now
			justFormed = true
		end
		local since = if formedAt ~= nil then now - formedAt else nil
		local build, q, gone = stages(b, phase, u, since, growTime)
		local grow = Layout.smooth(q)
		local centre = where()
		body.CFrame = CFrame.new(centre)
		cast(now, build, centre)

		if justFormed then
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "prism", centre)
		end
		if since ~= nil then
			impact.update(since)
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

		-- The ground rune circle: grows during the charge, runs its edge out at the release, kicks at a blow.
		local runeSpec = spec.runes.ground
		rune.place(
			centre,
			formedAt ~= nil,
			radius,
			age,
			WardDefs.runeScale(build, q, runeSpec.share),
			WardDefs.runeAlpha(build, math.max(0, runeSpec.transparency - 0.2 * flash + 0.05 * pulse), gone),
			if formedAt ~= nil then q else nil,
			flash,
			gone
		)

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
			-- translucent, shimmering facets: each pane breathes on its own phase
			local shimmer = if b.calm then 0 else 0.1 * math.sin(age * 2.2 + i * 1.7)
			local transparency =
				Core.lerp(1, Core.lerp(0.62 + shimmer - 0.3 * flash - 0.05 * pulse, 1, fade), grow)
			local cf = facing * CFrame.Angles(tilt, 0, tilt * 0.5)
			Core.placeSolid(entry, pane, cf, V3(1.5 * size, 2.1 * size, 0.08), transparency)
			Core.placeSolid(
				entry,
				rims[i],
				cf,
				V3(1.7 * size, 2.3 * size, 0.04),
				math.min(1, transparency + 0.22)
			)
			local glint = if b.calm then 0.4 else 0.2 + 0.3 * (0.5 + 0.5 * math.sin(age * 3.1 + i * 2.1))
			Kit.poseFacing(facets[i], 0.6 * size, age * 0.6 * b.motion + i, 0.07)
			Kit.discAlpha(
				facets[i],
				shown(entry, Core.lerp(1, math.clamp(glint - 0.25 * flash, 0, 1), grow) * (1 - fade) + fade)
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
	local growTime = WardDefs.grow.bark
	local sprites = Kit.spriteMap(EmberDefs.textures)
	local groundY = WardDefs.groundLevel(d.groundY, d.position.Y, WardDefs.groundDrop.bark)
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
		sprites,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, body, spec.lights.body, 1)
	local cast = newCast(b, d, spec, groups, gather, sprites)
	local hits = newHits(b, groups, hitHost, WardDefs.hit.bark.minInterval)
	local impact = formationImpact(b, "bark", spec, start, radius, radius / 2.6, "Mantle")
	local rune = newGroundRune(b, "MantleRune", spec.runes.ground, sprites, groundY)

	-- Layers: plates with a bark texture and sap, leaf discs, fireflies, a leaf ring, a ripple and a faint veil ------------
	local count = p.plates
	local plates: { Part } = {}
	local sap: { Part } = {}
	local grain: { Kit.Disc } = {}
	for i = 1, count do
		local colour = if i % 3 == 0 then cs.moss elseif i % 2 == 0 then cs.bark else cs.barkDark
		plates[i] = Core.addSolid(entry, "Plate" .. i, BLOCK, Enum.Material.Wood, colour, CFrame.new(), TINY)
		grain[i] = Kit.addDisc(
			entry,
			plates[i],
			"PlateGrain" .. i,
			sprites.spell_bark,
			{ color0 = cs.bark, color1 = cs.moss }
		)
		Kit.discAlpha(grain[i], 1)
		sap[i] = Core.addOrb(entry, "Sap" .. i, start, cs.sap)
	end
	local flecks: { Part } = {}
	local fleckDiscs: { Kit.Disc } = {}
	for i = 1, (if b.calm then 4 else spec.layers.leafFlecks) do
		flecks[i], fleckDiscs[i] = addLeafDisc(
			entry,
			"Fleck" .. i,
			sprites.spell_leaf,
			if i % 2 == 0 then cs.leaf else cs.moss,
			cs.mote
		)
		Kit.discAlpha(fleckDiscs[i], 1)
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
		local justFormed = false
		if formedAt == nil and phase ~= b.spans[1].name then
			formedAt = now
			justFormed = true
		end
		local since = if formedAt ~= nil then now - formedAt else nil
		local build, q, gone = stages(b, phase, u, since, growTime)
		local grow = Layout.smooth(q)
		local centre = where() + V3(0, 0.9, 0)
		body.CFrame = CFrame.new(centre)
		cast(now, build, centre)

		if justFormed then
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "bark", centre)
		end
		if since ~= nil then
			impact.update(since)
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

		local runeSpec = spec.runes.ground
		rune.place(
			centre,
			formedAt ~= nil,
			radius,
			age,
			WardDefs.runeScale(build, q, runeSpec.share),
			WardDefs.runeAlpha(build, math.max(0, runeSpec.transparency - 0.2 * flash + 0.05 * pulse), gone),
			if formedAt ~= nil then q else nil,
			flash,
			gone
		)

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
			-- translucent wood under a bark-chip texture
			local transparency = Core.lerp(1, Core.lerp(0.3, 1, fade), grow)
			local cf = face * CFrame.Angles(0.12, 0, roll)
			Core.placeSolid(entry, plates[i], cf, V3(1.15, 1.6, 0.36), transparency)
			Kit.poseFacing(grain[i], 0.62, 0, 0.22)
			Kit.discAlpha(grain[i], shown(entry, Core.lerp(1, Core.lerp(0.15, 1, fade), grow)))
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
			placeLeafDisc(
				entry,
				fleck,
				fleckDiscs[i],
				CFrame.new(pos) * CFrame.Angles(age * 1.4 + i, a, 0.6 * math.sin(age * 2 + i)),
				0.42,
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
	local growTime = WardDefs.grow.rime
	local sprites = Kit.spriteMap(EmberDefs.textures)
	local groundY = WardDefs.groundLevel(d.groundY, ground.Y, WardDefs.groundDrop.rime)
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
		sprites,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, field, spec.lights.field, radius / 8)
	local cast = newCast(b, d, spec, groups, gather, sprites)
	local impact = formationImpact(b, "rime", spec, ground + V3(0, 0.5, 0), radius, radius / 7, "Rime")
	-- the frost rune circle lies on the ground; its part is the host of the textured discs (no plate, only glowing lines)
	local rune = newGroundRune(b, "RimeDisc", spec.runes.ground, sprites, groundY)

	-- Layers: rings, a travelling pulse, spikes with tapered glowing cores and side shards ------------------------------------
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
	local count = p.spikes
	local spikes: { Part } = {}
	local cores: { Part } = {}
	local tapers: { Kit.Taper } = {}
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
		-- the glowing core is a tapered camera-facing beam on an invisible host (the tip is at the host, the base runs +Z)
		cores[i] = Core.addSolid(
			entry,
			"SpikeCore" .. i,
			BLOCK,
			Enum.Material.SmoothPlastic,
			cs.core,
			CFrame.new(),
			TINY
		)
		tapers[i] = Kit.addTaper(entry, cores[i], "Core" .. i, {
			{ name = "SpikeGlow", mult = 1, texture = "", color = cs.core, alpha = 0.2 },
			{ name = "SpikeHalo", mult = 2.2, texture = sprites.spell_glow, color = cs.spike, alpha = 0.6 },
		})
		Kit.hideTaper(tapers[i])
		shards[i] =
			Core.addSolid(entry, "SpikeShard" .. i, WEDGE, Enum.Material.Ice, cs.shard, CFrame.new(), TINY)
	end

	local formedAt: number? = nil
	local ended = false
	local erupted: { [number]: boolean } = {}
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local justFormed = false
		if formedAt == nil and phase ~= b.spans[1].name then
			formedAt = now
			justFormed = true
		end
		local since = if formedAt ~= nil then now - formedAt else nil
		local build, q, gone = stages(b, phase, u, since, growTime)
		local grow = Layout.easeOut(q)
		cast(now, build, ground + V3(0, 1, 0))

		if justFormed then
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "rime", ground)
		end
		if since ~= nil then
			impact.update(since)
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

		-- the frost rune: a small circle during the charge, then it grows with the ring (its edge ring runs out with it)
		local runeSpec = spec.runes.ground
		rune.place(
			ground,
			false,
			radius,
			age,
			math.max(WardDefs.runeScale(build, 0, runeSpec.share), grow),
			WardDefs.runeAlpha(build, runeSpec.transparency + 0.05 * pulse, gone),
			if formedAt ~= nil then q else nil,
			0,
			gone
		)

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
			-- the up direction of the leaning spike (the lean turned into world space)
			local up = V3(math.sin(0.18) * math.cos(angle), math.cos(0.18), math.sin(0.18) * math.sin(angle))
			-- translucent ice (the glow shows through it)
			local transparency = if g <= 0.05 then 1 else Core.lerp(0.3, 1, gone)
			Core.placeSolid(
				entry,
				spikes[i],
				CFrame.new(base + V3(0, height / 2, 0)) * lean,
				V3(0.4, tall, 0.3),
				transparency
			)
			-- a tapered glowing core that a glint chases round the rim
			local chase = (age * spec.layers.glintSpeed * b.motion - (i - 1) / count) % 1
			local glint = if b.calm then 0.5 else 0.5 + 0.5 * math.sin(chase * TAU)
			local top = base + up * (height * 0.96)
			Core.placeSolid(entry, cores[i], CFrame.lookAt(top, top + up), TINY, 1)
			if g <= 0.05 or gone >= 0.99 then
				Kit.hideTaper(tapers[i])
			else
				Kit.placeTaper(
					tapers[i],
					WardDefs.taper.core,
					0.26 * (0.7 + 0.5 * glint) * (1 - gone),
					1,
					math.max(0.1, height * 0.9),
					now,
					b.calm
				)
			end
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
	local growTime = WardDefs.grow.leaf
	local sprites = Kit.spriteMap(EmberDefs.textures)
	local groundY = WardDefs.groundLevel(d.groundY, d.position.Y, WardDefs.groundDrop.leaf)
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
		sprites,
		WardDefs.RATE_PHASES
	)
	local auraRate, residueRate = groups.rate.aura or {}, groups.rate.residue or {}
	local light = Kit.controlLight(b, wall, spec.lights.wall, radius / 8)
	local cast = newCast(b, d, spec, groups, gather, sprites)
	local impact = formationImpact(b, "leaf", spec, start + V3(0, 0.5, 0), radius, radius / 7, "Leaf")
	local rune = newGroundRune(b, "WallRune", spec.runes.ground, sprites, groundY)

	-- Layers: leaf discs wrapping the wall, small leaf discs, tapered vines at the rim, fireflies, a faint veil, a pulse ----
	local leaves: { Part } = {}
	local leafDiscs: { Kit.Disc } = {}
	for i = 1, p.leaves do
		local colour = Kit.mix(b.pal.glow, b.pal.accent, (i * 0.31) % 1)
		local tint = Kit.mix(colour, b.pal.deep, 0.25)
		leaves[i], leafDiscs[i] = addLeafDisc(entry, "Leaf" .. i, sprites.spell_leaf, tint, colour)
		Kit.discAlpha(leafDiscs[i], 1)
	end
	local flecks: { Part } = {}
	local fleckDiscs: { Kit.Disc } = {}
	for i = 1, (if b.calm then 6 else math.clamp(math.floor(radius * 1.2), 8, 16)) do
		flecks[i], fleckDiscs[i] = addLeafDisc(
			entry,
			"Fleck" .. i,
			sprites.spell_leaf,
			if i % 2 == 0 then cs.leaf else cs.leafDark,
			cs.mote
		)
		Kit.discAlpha(fleckDiscs[i], 1)
	end
	local stems: { Part } = {}
	local vines: { Kit.Taper } = {}
	for i = 1, spec.layers.stems do
		stems[i] =
			Core.addSolid(entry, "Stem" .. i, BLOCK, Enum.Material.SmoothPlastic, cs.stem, CFrame.new(), TINY)
		vines[i] = Kit.addTaper(entry, stems[i], "Vine" .. i, {
			{ name = "VineBody", mult = 1, texture = sprites.spell_vine, color = cs.leaf, alpha = 0.1 },
			{ name = "VineCore", mult = 0.3, texture = "", color = cs.stem, alpha = 0.35 },
		})
		Kit.hideTaper(vines[i])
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
		local justFormed = false
		if formedAt == nil and phase ~= b.spans[1].name then
			formedAt = now
			justFormed = true
		end
		local since = if formedAt ~= nil then now - formedAt else nil
		local build, q, gone = stages(b, phase, u, since, growTime)
		local grow = Layout.easeOut(q)
		local centre = where()
		wall.CFrame = CFrame.new(centre + V3(0, p.height / 2, 0))
		field.CFrame = CFrame.new(centre)
		center.CFrame = CFrame.new(centre + V3(0, 0.5, 0))
		cast(now, build, centre + V3(0, 1.2, 0))

		if justFormed then
			Kit.emitLate(b, groups.late.form, 1, WardDefs.FLASHES)
			formationScreen(b, key, "leaf", centre)
		end
		if since ~= nil then
			impact.update(since)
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

		local runeSpec = spec.runes.ground
		rune.place(
			centre,
			formedAt ~= nil,
			radius,
			age,
			WardDefs.runeScale(build, q, runeSpec.share),
			WardDefs.runeAlpha(build, runeSpec.transparency + 0.05 * pulse, gone),
			if formedAt ~= nil then q else nil,
			0,
			gone
		)

		for i, leaf in ipairs(leaves) do
			local pos, angle, roll =
				Layout.leafState(i, #leaves, age, radius, p.height, p.speed * b.motion, grow)
			local out = V3(math.cos(angle), 0, math.sin(angle))
			local at = centre + Kit.v3(pos) + out * gone * 1.5 - V3(0, gone * gone * 1.5, 0)
			local cf = CFrame.new(at)
				* CFrame.Angles(0, -angle + PI / 2, 0)
				* CFrame.Angles(roll * 0.4 * b.motion, 0, 0.5 * math.sin(roll * b.motion))
			placeLeafDisc(
				entry,
				leaf,
				leafDiscs[i],
				cf,
				0.5 * (0.5 + 0.5 * grow),
				Core.lerp(Core.lerp(1, 0.12, grow), 1, gone)
			)
		end
		for i, fleck in ipairs(flecks) do
			local lane = (i - 1) / #flecks
			local y = ((lane * 3.7 + age * 0.3) % 1) * p.height * grow
			local a = -time * 0.8 + lane * TAU * 2 + y * 0.3
			local r = radius * (0.88 + 0.08 * math.sin(age * 1.5 + i)) + gone * 1.2
			placeLeafDisc(
				entry,
				fleck,
				fleckDiscs[i],
				CFrame.new(centre + V3(math.cos(a) * r, y - gone * gone * 1.5, math.sin(a) * r))
					* CFrame.Angles(age + i, a, 0.4),
				0.32,
				Core.lerp(Core.lerp(1, 0.15, grow), 1, gone)
			)
		end
		for i, stem in ipairs(stems) do
			local g = Layout.staggered(q, i, #stems, 0.5)
			local rising = Layout.easeOutBack(g)
			local height = p.height * (0.45 + 0.4 * ((i * 0.53) % 1)) * rising * (1 - 0.9 * gone)
			local tall = math.max(0.1, height)
			local a = (i - 1) * TAU / #stems + 0.3
			local sway = if b.calm then 0 else math.sin(age * 1.6 + i) * 0.12
			-- a tapered vine from the ground up: the host sits at the tip, the beam runs back down to the foot
			local dir = V3(sway, 1, -sway).Unit
			local foot = centre
				+ GROUND_LIFT
				+ V3(math.cos(a) * radius * 0.98, 0, math.sin(a) * radius * 0.98)
			local top = foot + dir * tall
			Core.placeSolid(entry, stem, CFrame.lookAt(top, top + dir), TINY, 1)
			if g <= 0.05 or gone >= 0.99 then
				Kit.hideTaper(vines[i])
			else
				Kit.placeTaper(vines[i], WardDefs.taper.vine, 0.7 * (1 - gone), 1, tall, now, b.calm)
			end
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
			CFrame.new(centre + V3(0, p.height / 2, 0)) * CFrame.Angles(0, 0, PI / 2),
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
