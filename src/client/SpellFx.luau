--!strict
-- Spell visuals of the mage staff (client presentation only): charge, projectile, impact and aura. No damage, hit
-- detection, mana, cooldown, remote or input binding lives here; nothing calls this module yet (docs/FX-KIT.md).
-- Data is in SpellFxDefs, the pure rules in SpellFxLogic, the registry, the folder "EldoriaSpellFxLocal", the one
-- Heartbeat connection (alive only while an effect is active), budgets, cleanup and the part/emitter/light/beam
-- helpers in SpellFxCore (shared with SpellFxSpells). This module owns no connection and creates no instance itself;
-- nothing runs on require. Effects expire on their own, are budgeted per kind (oldest evicted; an evicted bolt keeps
-- its timing so onArrive still runs), are skipped beyond the camera cull distance and honour
-- GuiService.ReducedMotionEnabled.
--
--   SpellFx.playCharge(source, element?)                      -> Handle   motes gather at the staff tip
--   SpellFx.playProjectile(from, to, element?, onArrive?)     -> Handle   bolt with a two-layer Trail, then an impact
--   SpellFx.playImpact(position, element?)                    -> Handle   one-shot burst, flash and light
--   SpellFx.playAura(center, radius?, element?)               -> Handle   ground ring and rising motes
--   SpellFx.stopAll()                                         immediate cleanup of these four kinds
--   SpellFx.tipPosition(tool)                                 -> Vector3? SpellTip attachment, else -Z face of Blade, else Handle
-- source: a Tool (tip re-resolved every frame; the effect stops when the tool is destroyed or is no longer under a
-- Model in the workspace), a CFrame or a Vector3. center: Vector3, CFrame or BasePart (followed, bottom of the part).
-- onArrive runs once when the bolt reaches its (range-limited) end point; it does not run after stop() or stopAll().
-- Handle.stop() lets particles and the trail die out (the instances are gone after the entry's fade at most).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))

export type Handle = Core.Handle

local SpellFx = {}

local INERT = Core.INERT
local newEntry = Core.newEntry
local register = Core.register
local makeRoom = Core.makeRoom
local culledAtStart = Core.culledAtStart
local onFailure = Core.onFailure
local scales = Core.scales
local addPart = Core.addPart
local addEmitter = Core.addEmitter
local addLight = Core.addLight
local addOrb = Core.addOrb
local placeOrb = Core.placeOrb
local addRing = Core.addRing
local setRingRadius = Core.setRingRadius
local setRingTransparency = Core.setRingTransparency
local newTrail = Core.newTrail
local baseCFrame = Core.baseCFrame
local lerp = Core.lerp
local toVec = Core.toVec
local fromVec = Core.fromVec
local cleanPosition = Core.cleanPosition
local trackSource = Core.trackSource
local RING_LIFT = Core.RING_LIFT

function SpellFx.tipPosition(tool: any): Vector3?
	return Core.tipPosition(tool)
end

function SpellFx.playCharge(source: any, element: any?): Handle
	local start, current, lost = trackSource(source)
	if start == nil then
		return INERT
	end
	if culledAtStart("charge", start) then
		return INERT
	end
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	local spec = Defs.effects[name].charge
	makeRoom("charge")
	local rateScale, burstScale, pulseScale = scales()
	local entry = newEntry("charge", start)
	entry.lost = lost
	local ok, err = pcall(function()
		local size = spec.shapeSize
		local part = addPart(entry, "SpellCharge", baseCFrame(start), Vector3.new(size, size, size))
		addEmitter(entry, "Motes", spec.motes, part, rateScale, burstScale, 1)
		addEmitter(entry, "Core", spec.core, part, rateScale, burstScale, 1)
		addEmitter(entry, "Halo", spec.halo, part, rateScale, burstScale, 1)
		addEmitter(entry, "Wisps", spec.wisps, part, rateScale, burstScale, 1)
		addLight(entry, "SpellLight", spec.light, part, pulseScale, 1, nil)
		local calm = pulseScale <= 0 -- reduced motion: no pulsing, no orbiting
		local orbSpec, orbitSpec = spec.orb, spec.orbit
		local core = addOrb(entry, "CoreBall", start, orbSpec.color)
		local motes: { Part } = {}
		for index = 1, orbitSpec.count do
			table.insert(motes, addOrb(entry, "OrbitMote" .. index, start, orbitSpec.color))
		end
		local function update(now: number)
			local age = now - entry.startedAt
			local grown = math.clamp(age / orbSpec.grow, 0, 1)
			local pulse = Logic.pulse(now, entry.id + 11, orbSpec.pulse * pulseScale)
			placeOrb(entry, core, entry.position, lerp(orbSpec.size0, orbSpec.size1, grown) * pulse, 0.2)
			local turn = if calm then 0 else age * orbitSpec.speed
			for index, mote in ipairs(motes) do
				local a = turn + (index - 1) * (2 * math.pi / math.max(1, #motes))
				local offset = Vector3.new(
					math.cos(a) * orbitSpec.radius,
					math.sin(a * 1.7 + index) * orbitSpec.radius * 0.45,
					math.sin(a) * orbitSpec.radius
				)
				placeOrb(entry, mote, entry.position + offset, orbitSpec.size, 0.1)
			end
		end
		update(entry.startedAt)
		entry.step = function(now: number): boolean
			if current ~= nil then
				local tip = current()
				if tip ~= nil then
					entry.position = tip
					part.CFrame = baseCFrame(tip)
				end
			end
			update(now)
			return false
		end
	end)
	if not ok then
		onFailure(entry, err)
		return INERT
	end
	return register(entry)
end

function SpellFx.playImpact(position: any, element: any?): Handle
	local at = cleanPosition(position)
	if at == nil or culledAtStart("impact", at) then
		return INERT
	end
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	local spec = Defs.effects[name].impact
	makeRoom("impact")
	local rateScale, burstScale, pulseScale = scales()
	local entry = newEntry("impact", at)
	local ok, err = pcall(function()
		local part = addPart(entry, "SpellImpact", baseCFrame(at), Vector3.new(2.4, 2.4, 2.4))
		addEmitter(entry, "Flash", spec.flash, part, rateScale, burstScale, 1)
		addEmitter(entry, "Burst", spec.burst, part, rateScale, burstScale, 1)
		addEmitter(entry, "Puff", spec.puff, part, rateScale, burstScale, 1)
		addEmitter(entry, "Shock", spec.shock, part, rateScale, burstScale, 1)
		addEmitter(entry, "Sparks", spec.sparks, part, rateScale, burstScale, 1)
		addLight(entry, "SpellLight", spec.light, part, pulseScale, 1, spec.lightFade)
		local calm = pulseScale <= 0 -- reduced motion: no flash sphere
		local flashSpec, ringSpec = spec.flashSphere, spec.ring
		local flash: Part? = if calm then nil else addOrb(entry, "FlashBall", at, flashSpec.color)
		local ring = addRing(
			entry,
			"ShockRing",
			at + Vector3.new(0, 0.15, 0),
			ringSpec.radius0,
			ringSpec.width,
			ringSpec
		)
		entry.step = function(now: number): boolean
			local age = now - entry.startedAt
			local ball = flash
			if ball ~= nil then
				local u = math.clamp(age / flashSpec.life, 0, 1)
				placeOrb(
					entry,
					ball,
					at,
					lerp(flashSpec.size0, flashSpec.size1, u),
					if u >= 1 then 1 else lerp(flashSpec.transparency0, 1, u * u)
				)
			end
			local u = math.clamp(age / ringSpec.life, 0, 1)
			local eased = 1 - (1 - u) * (1 - u)
			setRingRadius(ring, lerp(ringSpec.radius0, ringSpec.radius1, eased))
			setRingTransparency(ring, lerp(0, 1, u * u))
			return age >= spec.lightFade
		end
	end)
	if not ok then
		onFailure(entry, err)
		return INERT
	end
	return register(entry)
end

function SpellFx.playProjectile(from: any, to: any, element: any?, onArrive: (() -> ())?): Handle
	local start = trackSource(from)
	local aim = cleanPosition(to)
	if start == nil or aim == nil then
		return INERT
	end
	local flight = Defs.flight
	local target, distance = Logic.clampTarget(toVec(start), toVec(aim), flight.maxRange)
	if target == nil then
		return INERT
	end
	local goal = fromVec(target)
	local duration = Logic.flightTime(distance, flight.speed, flight.minTime, flight.maxTime)
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	local spec = Defs.effects[name].projectile
	local entry = newEntry("projectile", start)
	entry.onArrive = onArrive
	local direction = goal - start
	local facing = if direction.Magnitude > 1e-3 then direction.Unit else Vector3.new(0, 0, -1)

	-- Runs the arrival once. Everything that could run twice is cleared BEFORE the callback is called, so a callback
	-- that yields (or an eviction in the meantime) can neither cause a second impact nor a second onArrive.
	local function arrive()
		local callback = entry.onArrive
		entry.onArrive = nil
		entry.arrive = nil
		entry.virtualStep = nil
		entry.step = function(): boolean
			return true
		end
		SpellFx.playImpact(goal, name)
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

	if culledAtStart("projectile", start) then
		-- Too far from the camera: no instances, but the timing and onArrive stay the same.
		entry.virtual = true
		entry.step = entry.virtualStep
		Core.makeVirtualRoom()
		return register(entry)
	end

	makeRoom("projectile")
	local rateScale, burstScale, pulseScale, trailScale = scales()
	local ok, err = pcall(function()
		local size = spec.headSize
		local head = addPart(
			entry,
			"SpellProjectile",
			CFrame.lookAt(start, start + facing),
			Vector3.new(size, size, size)
		)
		addEmitter(entry, "Core", spec.core, head, rateScale, burstScale, 1)
		addEmitter(entry, "Glow", spec.glow, head, rateScale, burstScale, 1)
		addEmitter(entry, "Sparks", spec.sparks, head, rateScale, burstScale, 1)
		newTrail(head, "TrailOuter", spec.trailOuter, 0, trailScale, entry)
		newTrail(head, "TrailInner", spec.trailInner, 0, trailScale, entry)
		addLight(entry, "SpellLight", spec.light, head, pulseScale, 1, nil)
		local orbSpec = spec.orb
		local ball = addOrb(entry, "HeadBall", start, orbSpec.color)
		placeOrb(entry, ball, start, orbSpec.size0, 0.2)
		entry.step = function(now: number): boolean
			local elapsed = now - entry.startedAt
			local at = fromVec(Logic.flightPosition(toVec(start), toVec(goal), elapsed, duration))
			entry.position = at
			head.CFrame = CFrame.lookAt(at, at + facing)
			placeOrb(
				entry,
				ball,
				at,
				orbSpec.size0 * Logic.pulse(now, entry.id + 5, orbSpec.pulse * pulseScale),
				0.2
			)
			if elapsed >= duration then
				arrive()
				return true
			end
			return false
		end
	end)
	if not ok then
		onFailure(entry, err)
		return INERT
	end
	return register(entry)
end

function SpellFx.playAura(center: any, radius: any?, element: any?): Handle
	local part: BasePart? = nil
	local at: Vector3? = nil
	if typeof(center) == "Instance" then
		if center:IsA("BasePart") then
			part = center
			at = center.Position - Vector3.new(0, center.Size.Y / 2, 0)
		end
	else
		at = cleanPosition(center)
	end
	if at == nil or (part ~= nil and Logic.cleanVec(toVec(at)) == nil) then
		return INERT
	end
	local origin: Vector3 = at
	if culledAtStart("aura", origin) then
		return INERT
	end
	local area = Defs.area
	local r = Logic.sanitizeRadius(radius, area)
	local name = Logic.resolveElement(element, Defs.elements, Defs.DEFAULT_ELEMENT)
	local spec = Defs.effects[name].aura
	makeRoom("aura")
	local rateScale, burstScale, pulseScale = scales()
	local entry = newEntry("aura", origin)
	if part ~= nil then
		local followed = part
		entry.lost = function()
			return followed.Parent == nil
		end
	end
	local ok, err = pcall(function()
		local emitterPart = addPart(entry, "SpellAura", baseCFrame(origin), Vector3.new(r * 2, 0.4, r * 2))
		local sizeScale = r / area.refRadius
		for _, item in ipairs({ { "Ring", spec.ring }, { "Motes", spec.motes }, { "Ground", spec.ground } }) do
			local emitterSpec: any = item[2]
			local scale = rateScale * Logic.areaRateScale(r, area.refRadius, emitterSpec.rateScaling)
			addEmitter(
				entry,
				item[1] :: string,
				emitterSpec,
				emitterPart,
				scale,
				burstScale,
				if emitterSpec.sizeScalesWithRadius == true then sizeScale else 1
			)
		end
		addLight(entry, "SpellLight", spec.light, emitterPart, pulseScale, sizeScale, nil)
		local calm = pulseScale <= 0 -- reduced motion: the rings stand still
		local rings: { { ring: Core.Ring, speed: number } } = {}
		for _, key in ipairs({ "outer", "inner" }) do
			local ringSpec = spec.rings[key]
			local ring = addRing(
				entry,
				"GroundRing_" .. key,
				origin + RING_LIFT,
				r * ringSpec.radius,
				ringSpec.width,
				ringSpec
			)
			table.insert(rings, { ring = ring, speed = if calm then 0 else ringSpec.speed })
		end
		entry.step = function(now: number): boolean
			local followed = part
			if followed ~= nil then
				local ground = followed.Position - Vector3.new(0, followed.Size.Y / 2, 0)
				entry.position = ground
				emitterPart.CFrame = baseCFrame(ground)
			end
			local age = now - entry.startedAt
			for _, item in ipairs(rings) do
				item.ring.part.CFrame = baseCFrame(entry.position + RING_LIFT)
					* CFrame.Angles(0, age * item.speed, 0)
			end
			return false
		end
	end)
	if not ok then
		onFailure(entry, err)
		return INERT
	end
	return register(entry)
end

-- Immediate cleanup: every instance of these four kinds is gone when this returns; when nothing else is active the
-- folder and the frame connection are gone too.
function SpellFx.stopAll()
	Core.stopAll("legacy")
end

return SpellFx
