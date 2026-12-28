--!strict
-- The mage-staff rig (client presentation only, VISUAL ONLY): charge, projectile, impact and aura of the six elements at
-- the quality of the own spell rigs. Data is in SpellStaffDefs (layered emitters, lights, shells, caps), the shared emitter,
-- rate, impact-shell and screen helpers in SpellFxKit, the one registry/folder/Heartbeat/particle account in SpellFxCore and
-- the shared shake and colour pulse in ScreenFx. SpellFx is the public face (API unchanged) and calls this module. This
-- module owns no connection and no folder; every instance it creates is registered in the entry, so every cleanup path
-- destroys it. Nothing runs on require.
--
--   charge     : motes gather at the staff tip (re-resolved every frame), a core ball swells inside a faint halo, embers and
--                a slow vortex rise, three motes orbit, the light ramps.
--   projectile : bright head with a halo and two orbiting motes, five trailing/radiating particle layers, three trails
--                (glow, core, spark ribbon), launch flash and spark spray; the flight direction is tip -> target.
--   impact     : flash, faint soft shells, one flat ring, stretched sparks, motes, dust, a spray back along the flight (up
--                when the impact has no direction), residue; ONE shake and ONE colour pulse (none under reduced motion).
--   aura       : ground ring (two counter-rotating beam rings), a faint ground disc, rising motes, rim sparkle, embers, mist.
-- Textures: per element its own sprite set (SpellStaffDefs.STYLE: shared SpellTextureDefs sprites, the ember set for fire)
-- over the engine sprites, flipbooks for impact and mist, a flat rune circle (Beam disc, glowing lines only) at the charge
-- tip, in the impact plane and on the aura ground, and a tapered flickering beam body behind the bolt head (Kit.addTaper).
-- Textured beams stay invisible until their texture is loaded (Kit.gate). No extra parts: discs and beams sit on existing ones.
-- Particles: every legacy emitter reserves its full rate and bursts in SpellFxCore at build time (main layers first), so the
-- 1500 account holds; Kit scales late bursts and rates by the same factor. Reduced motion: no shake, no pulse, no flash
-- balls or flash sprites, no orbiting, fewer and smaller particles, a short trail.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local EmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
local StaffDefs = require(Eldoria:WaitForChild("SpellStaffDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Kit = require(script.Parent:WaitForChild("SpellFxKit"))
local Textures = require(script.Parent:WaitForChild("SpellFxTextures"))

export type Handle = Core.Handle

local SpellFxStaff = {}

local V3 = Vector3.new
local CYLINDER = Enum.PartType.Cylinder
local NEON = Enum.Material.Neon

local INERT = Core.INERT
local lerp = Core.lerp

local specs: { [string]: { [string]: any } } = {} -- built lazily per element and kind
local sprites: { [string]: string }? = nil

-- The sprite map of the rig: the built-in engine sprites, the shared own textures (Kit.spriteMap) and the ember set for the
-- fire element (a copy: the shared maps stay untouched). Built and preloaded on first use (non-blocking, a no-op once loaded).
local function spriteMap(): { [string]: string }
	local map = sprites
	if map == nil then
		local built = Kit.spriteMap(EmberDefs.textures)
		local ownIds: { string } = {}
		for key, id in pairs(EmberDefs.ownTextures) do
			built[key] = id
			table.insert(ownIds, id)
		end
		Textures.preload(ownIds)
		Kit.preloadShared()
		sprites = built
		map = built
	end
	return map :: { [string]: string }
end

local function specFor(element: string, kind: string): any
	local byKind = specs[element]
	if byKind == nil then
		byKind = {}
		specs[element] = byKind
	end
	local spec = byKind[kind]
	if spec == nil then
		spec = StaffDefs.build(kind, Defs.elements[element], EmberDefs, element)
		byKind[kind] = spec
	end
	return spec
end

-- The Build record the Kit helpers read (no spell, no timeline: only the entry, palette and the reduced-motion scales).
local function newBuild(entry: Core.Entry, element: string): Kit.Build
	local rate, burst, pulse, trail = Core.scales()
	local b: any = {
		entry = entry,
		pal = Defs.elements[element],
		rate = rate,
		burst = burst,
		pulse = pulse,
		trail = trail,
		motion = if pulse <= 0 then 0.4 else 1,
		calm = pulse <= 0,
	}
	return b
end

local function easeOut(u: number): number
	local k = 1 - math.clamp(u, 0, 1)
	return 1 - k * k * k
end

-- Orbiting neon motes around a centre; `frame` turns the orbit plane (identity = the horizontal-ish default).
local function placeOrbit(
	entry: Core.Entry,
	motes: { Part },
	spec: any,
	frame: CFrame,
	age: number,
	calm: boolean
)
	local turn = if calm then 0 else age * spec.speed
	for index, mote in ipairs(motes) do
		local a = turn + (index - 1) * (2 * math.pi / math.max(1, #motes))
		local local3 = V3(
			math.cos(a) * spec.radius,
			math.sin(a * 1.7 + index) * spec.radius * 0.45,
			math.sin(a) * spec.radius
		)
		Core.placeOrb(entry, mote, frame * local3, spec.size, 0.1)
	end
end

local function newMotes(entry: Core.Entry, spec: any, at: Vector3): { Part }
	local motes: { Part } = {}
	for index = 1, spec.count do
		table.insert(motes, Core.addOrb(entry, "OrbitMote" .. index, at, spec.color))
	end
	return motes
end

-- charge ---------------------------------------------------------------------------------------------------------------

function SpellFxStaff.charge(source: any, element: any?): Handle
	local start, current, lost = Core.trackSource(source)
	if start == nil or Core.culledAtStart("charge", start) then
		return INERT
	end
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	Core.makeRoom("charge")
	local entry = Core.newEntry("charge", start)
	entry.lost = lost
	local ok, err = pcall(function()
		local spec = specFor(name, "charge")
		local b = newBuild(entry, name)
		local host = Core.addPart(
			entry,
			"SpellCharge",
			CFrame.new(start),
			V3(spec.shapeSize, spec.shapeSize, spec.shapeSize)
		)
		-- Main particle layers first: they are reserved before the garnish if the account is tight.
		local map = spriteMap()
		local groups = Kit.buildEmitters(b, spec.emitters, { tip = host }, map, StaffDefs.RATE_PHASES)
		local cast = groups.rate.cast or {}
		-- Two crossing rune circles at the tip: flat lines of light only (Beam discs, gated on the texture preload).
		local rune = spec.rune
		local flatRune = Kit.addDisc(entry, host, "RuneFlat", map[rune.key], rune)
		local standRune = Kit.addDisc(entry, host, "RuneStand", map[rune.key], rune)
		Kit.emitLate(b, groups.late.start, 1, StaffDefs.FLASHES)
		local _, light = Core.addLight(entry, "SpellLight", spec.light, host, b.pulse, 1, nil)
		local ball = Core.addOrb(entry, "CoreBall", start, spec.orb.color)
		local shell = Core.addOrb(entry, "HaloBall", start, spec.halo.color)
		local motes = newMotes(entry, spec.orbit, start)
		local function update(now: number)
			local age = now - entry.startedAt
			local u = math.clamp(age / StaffDefs.chargeRamp, 0, 1)
			Kit.setRate(cast, 0.35 + 0.65 * u)
			light.base = spec.light.brightness * (0.4 + 0.6 * u)
			local flicker = Logic.pulse(now, entry.id + 11, spec.orb.pulse * b.pulse)
			local at = entry.position
			Core.placeOrb(entry, ball, at, lerp(spec.orb.size0, spec.orb.size1, easeOut(u)) * flicker, 0.2)
			Core.placeOrb(
				entry,
				shell,
				at,
				spec.halo.size * (0.4 + 0.6 * u) * flicker,
				spec.halo.transparency
			)
			placeOrbit(entry, motes, spec.orbit, CFrame.new(at), age, b.calm)
			local half = rune.half * (0.35 + 0.65 * easeOut(u))
			local turn = if b.calm then 0 else age * rune.speed
			Kit.poseFlat(flatRune, half, turn, 0)
			Kit.poseFacing(standRune, half * 0.8, -turn * 1.3, 0)
			local alpha = lerp(0.85, 0.35, u)
			Kit.discAlpha(flatRune, alpha)
			Kit.discAlpha(standRune, alpha + 0.1)
		end
		update(entry.startedAt)
		entry.step = function(now: number): boolean
			if current ~= nil then
				local tip = current()
				if tip ~= nil then
					entry.position = tip
					host.CFrame = CFrame.new(tip)
				end
			end
			update(now)
			return false
		end
	end)
	if not ok then
		Core.onFailure(entry, err)
		return INERT
	end
	return Core.register(entry)
end

-- impact ---------------------------------------------------------------------------------------------------------------

-- Orientation of the spray host: its Top axis (the emission direction) points along `up`.
local function sprayFrame(at: Vector3, up: Vector3): CFrame
	local reference = if math.abs(up.Y) < 0.99 then V3(0, 1, 0) else V3(1, 0, 0)
	local right = reference:Cross(up).Unit
	return CFrame.fromMatrix(at, right, up)
end

-- direction: the flight direction of the bolt that ended here (unit, tip -> target), nil for a direction-neutral impact.
function SpellFxStaff.impact(position: any, element: any?, direction: Vector3?): Handle
	local at = Core.cleanPosition(position)
	if at == nil or Core.culledAtStart("impact", at) then
		return INERT
	end
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	Core.makeRoom("impact")
	local entry = Core.newEntry("impact", at)
	local ok, err = pcall(function()
		local spec = specFor(name, "impact")
		local tl = StaffDefs.timeline
		local b = newBuild(entry, name)
		local burstHost = Core.addPart(entry, "SpellImpact", CFrame.new(at), V3(2.4, 2.4, 2.4))
		local up = V3(0, 1, 0)
		if direction ~= nil and direction.Magnitude > 1e-3 then
			up = (-direction.Unit + V3(0, 0.35, 0)).Unit -- back along the incoming path
		end
		local sprayHost = Core.addPart(entry, "SprayHost", sprayFrame(at, up), V3(1, 1, 1))
		local map = spriteMap()
		local groups = Kit.buildEmitters(
			b,
			spec.emitters,
			{ burst = burstHost, spray = sprayHost },
			map,
			StaffDefs.RATE_PHASES
		)
		-- A rune circle seared into the plane of the hit (faces the shooter; flat for a direction-neutral impact).
		local rune = spec.rune
		local runeDisc = Kit.addDisc(entry, sprayHost, "RuneImpact", map[rune.key], rune)
		Kit.emitLate(b, groups.late.burst, 1, StaffDefs.FLASHES)
		Kit.emitLate(b, groups.late.spray, 1, StaffDefs.FLASHES)
		Kit.emitLate(b, groups.late.residue, 1, nil)
		Core.addLight(entry, "SpellLight", spec.light, burstHost, b.pulse, 1, tl.light)
		local shells = Kit.newImpact(b, tl, at, spec, "Staff")
		Core.addCleanup(entry, function()
			ScreenFx.cancel(entry)
		end)
		local colour: any = table.clone(StaffDefs.colour)
		colour.tint = StaffDefs.tint(Defs.elements[name])
		Kit.screenImpact(b, entry, StaffDefs.shake, colour, at)
		local residueOff = false
		entry.step = function(now: number): boolean
			local since = now - entry.startedAt
			shells.update(since)
			local ru = math.clamp(since / StaffDefs.runeSeconds, 0, 1)
			if ru < 1 then
				Kit.poseFlat(
					runeDisc,
					lerp(rune.half0, rune.half1, 1 - (1 - ru) ^ 3),
					if b.calm then 0 else since * 2.4,
					0.12
				)
				Kit.discAlpha(runeDisc, lerp(0.15, 1, ru ^ 0.7))
			else
				Kit.discAlpha(runeDisc, 1)
			end
			if not residueOff and since >= tl.residue then
				residueOff = true
				for _, late in ipairs(groups.late.residue or {}) do
					late.emitter.Rate = 0
				end
			end
			return since >= tl.light
		end
	end)
	if not ok then
		Core.onFailure(entry, err)
		return INERT
	end
	return Core.register(entry)
end

-- projectile -----------------------------------------------------------------------------------------------------------

function SpellFxStaff.projectile(from: any, to: any, element: any?, onArrive: (() -> ())?): Handle
	local start = Core.trackSource(from)
	local aim = Core.cleanPosition(to)
	if start == nil or aim == nil then
		return INERT
	end
	local flight = Defs.flight
	local target, distance = Logic.clampTarget(Core.toVec(start), Core.toVec(aim), flight.maxRange)
	if target == nil then
		return INERT
	end
	local goal = Core.fromVec(target)
	local duration = Logic.flightTime(distance, flight.speed, flight.minTime, flight.maxTime)
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	local entry = Core.newEntry("projectile", start)
	entry.onArrive = onArrive
	-- Always from the tip to the target, never from the orientation of the tool.
	local travel = goal - start
	local facing = if travel.Magnitude > 1e-3 then travel.Unit else V3(0, 0, -1)

	-- Runs the arrival once. Everything that could run twice is cleared BEFORE the callback is called, so a callback
	-- that yields (or an eviction in the meantime) can neither cause a second impact nor a second onArrive. The impact gets
	-- the flight direction also when the bolt was evicted and only its timing is left.
	local function arrive()
		local callback = entry.onArrive
		entry.onArrive = nil
		entry.arrive = nil
		entry.virtualStep = nil
		entry.step = function(): boolean
			return true
		end
		SpellFxStaff.impact(goal, name, facing)
		if callback ~= nil then
			local ok, err = pcall(callback)
			if not ok then
				warn("[Eldoria] SpellFx onArrive failed: " .. tostring(err))
			end
		end
	end
	-- Timing only: used when the bolt is culled at the start or evicted later (no instance is touched).
	entry.arrive = arrive
	entry.virtualStep = function(now: number): boolean
		if now - entry.startedAt >= duration then
			arrive()
			return true
		end
		return false
	end

	if Core.culledAtStart("projectile", start) then
		-- Too far from the camera: no instances, but the timing and onArrive stay the same.
		entry.virtual = true
		entry.step = entry.virtualStep
		Core.makeVirtualRoom()
		return Core.register(entry)
	end

	Core.makeRoom("projectile")
	local ok, err = pcall(function()
		local spec = specFor(name, "projectile")
		local b = newBuild(entry, name)
		local head =
			Core.addPart(entry, "SpellProjectile", CFrame.lookAt(start, start + facing), V3(0.8, 0.8, 0.8))
		local map = spriteMap()
		local groups = Kit.buildEmitters(b, spec.emitters, { head = head }, map, StaffDefs.RATE_PHASES)
		Kit.setRate(groups.rate.flight, 1)
		Kit.emitLate(b, groups.late.launch, 1, StaffDefs.FLASHES)
		-- Tapered, flickering beam body behind the head (the tail runs back along +Z of the head frame); the textured layer
		-- stays invisible until its texture is loaded (Kit gates it), the plain layers carry the look alone.
		local tp = spec.taper
		local layers: { any } = {}
		for _, layer in ipairs(tp.layers) do
			local copy: any = table.clone(layer)
			if copy.texture ~= "" then
				copy.texture = map[copy.texture]
			end
			table.insert(layers, copy)
		end
		local taper = Kit.addTaper(entry, head, "Bolt", layers)
		Core.newTrail(head, "TrailOuter", spec.trails.outer, 0, b.trail, entry)
		Core.newTrail(head, "TrailInner", spec.trails.inner, 0, b.trail, entry)
		Core.newTrail(head, "TrailRibbon", spec.trails.ribbon, 0, b.trail, entry)
		Core.addLight(entry, "SpellLight", spec.light, head, b.pulse, 1, nil)
		local ball = Core.addOrb(entry, "HeadBall", start, spec.ball.color)
		local shell = Core.addOrb(entry, "HeadHalo", start, spec.halo.color)
		local motes = newMotes(entry, spec.orbit, start)
		entry.step = function(now: number): boolean
			local elapsed = now - entry.startedAt
			local at =
				Core.fromVec(Logic.flightPosition(Core.toVec(start), Core.toVec(goal), elapsed, duration))
			entry.position = at
			local frame = CFrame.lookAt(at, at + facing)
			head.CFrame = frame
			Kit.placeTaper(
				taper,
				tp.shape,
				tp.width,
				1,
				math.min(tp.length, 0.4 + (at - start).Magnitude),
				now,
				b.calm
			)
			local flicker = Logic.pulse(now, entry.id + 5, spec.ball.pulse * b.pulse)
			Core.placeOrb(entry, ball, at, spec.ball.size * flicker, 0.15)
			Core.placeOrb(entry, shell, at, spec.halo.size * flicker, spec.halo.transparency)
			-- The motes circle the head in the plane across the flight.
			local turn = if b.calm then 0 else elapsed * spec.orbit.speed
			for index, mote in ipairs(motes) do
				local a = turn + (index - 1) * (2 * math.pi / math.max(1, #motes))
				local offset = V3(math.cos(a) * spec.orbit.radius, math.sin(a) * spec.orbit.radius, 0)
				Core.placeOrb(entry, mote, frame * offset, spec.orbit.size, 0.1)
			end
			if elapsed >= duration then
				arrive()
				return true
			end
			return false
		end
	end)
	if not ok then
		Core.onFailure(entry, err)
		return INERT
	end
	return Core.register(entry)
end

-- aura -----------------------------------------------------------------------------------------------------------------

function SpellFxStaff.aura(center: any, radius: any?, element: any?): Handle
	local part: BasePart? = nil
	local at: Vector3? = nil
	if typeof(center) == "Instance" then
		if center:IsA("BasePart") then
			part = center
			at = center.Position - V3(0, center.Size.Y / 2, 0)
		end
	else
		at = Core.cleanPosition(center)
	end
	if at == nil or (part ~= nil and Logic.cleanVec(Core.toVec(at)) == nil) then
		return INERT
	end
	local origin: Vector3 = at
	if Core.culledAtStart("aura", origin) then
		return INERT
	end
	local area = Defs.area
	local r = Logic.sanitizeRadius(radius, area)
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	Core.makeRoom("aura")
	local entry = Core.newEntry("aura", origin)
	if part ~= nil then
		local followed = part
		entry.lost = function()
			return followed.Parent == nil
		end
	end
	local ok, err = pcall(function()
		local spec = specFor(name, "aura")
		local b = newBuild(entry, name)
		local host = Core.addPart(entry, "SpellAura", CFrame.new(origin), V3(r * 2, 0.4, r * 2))
		local sizeScale = r / area.refRadius
		local map = spriteMap()
		-- One build per emitter: each scales its rate with the radius (or the area) and its size with the radius.
		local lists: { { Kit.RateEmitter } } = {}
		for _, item in ipairs(spec.emitters) do
			local own: any = table.clone(item)
			local copy: any = table.clone(item.spec)
			if copy.sizeScalesWithRadius == true then
				copy.size0 *= sizeScale
				copy.size1 *= sizeScale
			end
			own.spec = copy
			local scaled: any = table.clone(b)
			scaled.rate = b.rate * Logic.areaRateScale(r, area.refRadius, copy.rateScaling)
			local groups = Kit.buildEmitters(scaled, { own }, { ground = host }, map, StaffDefs.RATE_PHASES)
			table.insert(lists, groups.rate.aura or {})
		end
		Core.addLight(entry, "SpellLight", spec.light, host, b.pulse, sizeScale, nil)
		local rings: { { ring: Core.Ring, speed: number } } = {}
		for _, key in ipairs({ "outer", "inner" }) do
			local ringSpec = spec.rings[key]
			local ring = Core.addRing(
				entry,
				"GroundRing_" .. key,
				origin + Core.RING_LIFT,
				r * ringSpec.radius,
				ringSpec.width,
				ringSpec
			)
			table.insert(rings, { ring = ring, speed = if b.calm then 0 else ringSpec.speed })
		end
		local disc = Core.addSolid(
			entry,
			"GroundDisc",
			CYLINDER,
			NEON,
			spec.disc.color,
			CFrame.new(origin),
			V3(spec.disc.height, r * 1.8, r * 1.8)
		)
		-- Rune circles lying on the ground, turning against each other (flat Beam discs on the aura host).
		local runes: { { disc: Kit.Disc, spec: any } } = {}
		for _, key in ipairs({ "outer", "inner" }) do
			local runeSpec = spec.runes[key]
			table.insert(runes, {
				disc = Kit.addDisc(entry, host, "Rune_" .. key, map[runeSpec.key], runeSpec),
				spec = runeSpec,
			})
		end
		local rampDone = false
		entry.step = function(now: number): boolean
			local followed = part
			if followed ~= nil then
				local ground = followed.Position - V3(0, followed.Size.Y / 2, 0)
				entry.position = ground
				host.CFrame = CFrame.new(ground)
			end
			local age = now - entry.startedAt
			if not rampDone then
				local u = math.clamp(age / StaffDefs.auraRamp, 0, 1)
				for _, list in ipairs(lists) do
					Kit.setRate(list, u)
				end
				rampDone = u >= 1
			end
			local fadeIn = math.clamp(age / StaffDefs.auraRamp, 0, 1)
			for _, item in ipairs(runes) do
				local turn = if b.calm then 0 else age * item.spec.speed
				Kit.poseFlat(item.disc, r * item.spec.reach, turn, Core.RING_LIFT.Y * 0.6)
				Kit.discAlpha(item.disc, lerp(1, item.spec.transparency, fadeIn))
			end
			for _, item in ipairs(rings) do
				item.ring.part.CFrame = CFrame.new(entry.position + Core.RING_LIFT)
					* CFrame.Angles(0, age * item.speed, 0)
			end
			local wave = if b.calm then 0 else math.sin(now * 1.6 + entry.id) * spec.disc.pulse
			Core.placeSolid(
				entry,
				disc,
				CFrame.new(entry.position + Core.RING_LIFT) * CFrame.Angles(0, 0, math.pi / 2),
				V3(spec.disc.height, r * 1.8, r * 1.8),
				math.clamp(spec.disc.transparency + wave, 0, 1)
			)
			return false
		end
	end)
	if not ok then
		Core.onFailure(entry, err)
		return INERT
	end
	return Core.register(entry)
end

return SpellFxStaff
