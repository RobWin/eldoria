--!strict
-- Spell visuals of the mage staff (client presentation only): charge, projectile, impact and aura. No damage, hit
-- detection, mana, cooldown, remote or input binding lives here; nothing calls this module yet (docs/FX-KIT.md).
-- Data is in SpellFxDefs, the pure rules in SpellFxLogic. Nothing runs or is created on require: the first play
-- creates the local folder "EldoriaSpellFxLocal" (not the EldoriaFx kit folder) and ONE Heartbeat connection that
-- lives only while an effect is active. Effects expire on their own, are budgeted per kind (oldest evicted), are
-- skipped beyond the camera cull distance and honour GuiService.ReducedMotionEnabled.
--
--   SpellFx.playCharge(source, element?)                      -> Handle   motes gather at the staff tip
--   SpellFx.playProjectile(from, to, element?, onArrive?)     -> Handle   bolt with a two-layer Trail, then an impact
--   SpellFx.playImpact(position, element?)                    -> Handle   one-shot burst, flash and light
--   SpellFx.playAura(center, radius?, element?)               -> Handle   ground ring and rising motes
--   SpellFx.stopAll()                                         immediate cleanup of everything
--   SpellFx.tipPosition(tool)                                 -> Vector3? SpellTip attachment, else -Z face of Blade, else Handle
-- source: a Tool (tip re-resolved every frame; the effect stops when the tool is destroyed or is no longer under a
-- Model in the workspace), a CFrame or a Vector3. center: Vector3, CFrame or BasePart (followed, bottom of the part).
-- onArrive runs once when the bolt reaches its (range-limited) end point; it does not run after stop() or stopAll().
-- Handle.stop() lets particles and the trail die out (the instances are gone after Defs.budgets[kind].fade at most).

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local FxCommon = require(script.Parent:WaitForChild("Fx"):WaitForChild("FxCommon"))

export type Handle = { stop: () -> (), isActive: () -> boolean }

type LightState = { light: PointLight, base: number, amplitude: number, decay: number? }
type Entry = {
	id: number,
	kind: string,
	startedAt: number,
	expiresAt: number,
	state: string, -- "active" | "fading"
	stoppedAt: number,
	destroyAt: number,
	removed: boolean,
	virtual: boolean, -- culled at the start: no instances, only the timing (projectile onArrive)
	visible: boolean,
	position: Vector3,
	parts: { Instance },
	toggles: { Instance }, -- emitters, trails, beams and lights that have an Enabled property
	orbs: { Part }, -- visible neon balls (hidden with the toggles; every orb is a member of `parts`)
	lights: { LightState },
	lost: (() -> boolean)?,
	step: ((now: number, dt: number) -> boolean)?, -- true = finished on its own
	onArrive: (() -> ())?,
}

local SpellFx = {}

local folder: Folder? = nil
local heartbeat: RBXScriptConnection? = nil
local active: { Entry } = {}
local nextId = 0
local warned = false

local INERT: Handle = {
	stop = function() end,
	isActive = function()
		return false
	end,
}

local function isReduced(): boolean
	local ok, value = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	return ok and value == true
end

local function cameraPosition(): Vector3?
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return nil
	end
	return camera.CFrame.Position
end

local function toVec(v: Vector3): Logic.Vec
	return { x = v.X, y = v.Y, z = v.Z }
end

local function fromVec(v: Logic.Vec): Vector3
	return Vector3.new(v.x, v.y, v.z)
end

local function cleanPosition(value: any): Vector3?
	local v: Vector3? = nil
	if typeof(value) == "Vector3" then
		v = value
	elseif typeof(value) == "CFrame" then
		v = value.Position
	end
	if v ~= nil and Logic.cleanVec(toVec(v)) ~= nil then
		return v
	end
	return nil
end

local function getFolder(): Folder
	local current = folder
	if current == nil or current.Parent == nil then
		local created = Instance.new("Folder")
		created.Name = Defs.FOLDER_NAME
		created.Parent = Workspace
		folder = created
		return created
	end
	return current
end

-- Tip ------------------------------------------------------------------------------------------------------------

function SpellFx.tipPosition(tool: any): Vector3?
	if typeof(tool) ~= "Instance" then
		return nil
	end
	local attachment = tool:FindFirstChild(Defs.TIP_ATTACHMENT, true)
	if attachment ~= nil and attachment:IsA("Attachment") then
		return attachment.WorldPosition
	end
	for _, name in ipairs(Defs.TIP_PARTS) do
		local part = tool:FindFirstChild(name)
		if part ~= nil and part:IsA("BasePart") then
			local offset = Logic.tipOffset(toVec(part.Size))
			if offset ~= nil then
				return (part.CFrame * CFrame.new(offset.x, offset.y, offset.z)).Position
			end
		end
	end
	return nil
end

local function toolAlive(tool: Instance): boolean
	return tool.Parent ~= nil
		and tool:IsDescendantOf(Workspace)
		and tool:FindFirstAncestorWhichIsA("Model") ~= nil
end

-- Resolves a charge/projectile source to (position now, per-frame position, lost check). nil = unusable source.
local function trackSource(source: any): (Vector3?, (() -> Vector3?)?, (() -> boolean)?)
	if typeof(source) == "Instance" then
		if not source:IsA("Tool") then
			return nil, nil, nil
		end
		local tool = source
		local start = SpellFx.tipPosition(tool)
		if start == nil or not toolAlive(tool) then
			return nil, nil, nil
		end
		return start,
			function()
				return SpellFx.tipPosition(tool)
			end,
			function()
				return not toolAlive(tool)
			end
	end
	local fixed = cleanPosition(source)
	if fixed == nil then
		return nil, nil, nil
	end
	return fixed, nil, nil
end

-- Registry -------------------------------------------------------------------------------------------------------

local onHeartbeat: (number) -> ()

local function destroyEntry(entry: Entry)
	if entry.removed then
		return
	end
	entry.removed = true
	local at = table.find(active, entry)
	if at ~= nil then
		table.remove(active, at)
	end
	for _, instance in ipairs(entry.parts) do
		instance:Destroy()
	end
	table.clear(entry.parts)
	table.clear(entry.toggles)
	table.clear(entry.orbs)
	table.clear(entry.lights)
	entry.step = nil
	entry.lost = nil
	entry.onArrive = nil
	if #active == 0 then
		local connection = heartbeat
		if connection ~= nil then
			connection:Disconnect()
			heartbeat = nil
		end
		local current = folder
		if current ~= nil then
			current:Destroy()
			folder = nil
		end
	end
end

local function setToggles(entry: Entry, enabled: boolean)
	for _, instance in ipairs(entry.toggles) do
		(instance :: any).Enabled = enabled
	end
	if not enabled then
		for _, orb in ipairs(entry.orbs) do
			orb.Transparency = 1 -- the per-frame step shows it again when the effect is visible
		end
	end
end

-- Active -> fading: no new particles, the trail and the light die out, the instances go after `fade` seconds.
local function release(entry: Entry, now: number)
	if entry.removed or entry.state ~= "active" then
		return
	end
	entry.state = "fading"
	entry.stoppedAt = now
	entry.destroyAt = now + Defs.budgets[entry.kind].fade
	setToggles(entry, false)
	for _, state in ipairs(entry.lights) do
		state.light.Enabled = true -- keep the dimming light visible while it fades out
	end
end

local function newEntry(kind: string, position: Vector3): Entry
	nextId += 1
	local now = os.clock()
	return {
		id = nextId,
		kind = kind,
		startedAt = now,
		expiresAt = now + Defs.budgets[kind].maxDuration,
		state = "active",
		stoppedAt = 0,
		destroyAt = 0,
		removed = false,
		virtual = false,
		visible = true,
		position = position,
		parts = {},
		toggles = {},
		orbs = {},
		lights = {},
		lost = nil,
		step = nil,
		onArrive = nil,
	}
end

local function register(entry: Entry): Handle
	table.insert(active, entry)
	if heartbeat == nil then
		heartbeat = RunService.Heartbeat:Connect(function(dt: number)
			onHeartbeat(dt)
		end)
	end
	return {
		stop = function()
			release(entry, os.clock())
		end,
		isActive = function()
			return not entry.removed
		end,
	}
end

-- Evicts the oldest entries of a kind so that one more fits its budget.
local function makeRoom(kind: string)
	local list: { Logic.Entry } = {}
	for _, entry in ipairs(active) do
		if entry.kind == kind and not entry.virtual then
			table.insert(list, { id = entry.id, startedAt = entry.startedAt })
		end
	end
	for _, id in ipairs(Logic.admit(list, Defs.budgets[kind].maxActive)) do
		for _, entry in ipairs(table.clone(active)) do
			if entry.id == id then
				destroyEntry(entry)
			end
		end
	end
end

-- true when a new effect of this kind at `position` is too far from the camera to be worth creating.
local function culledAtStart(kind: string, position: Vector3): boolean
	local camera = cameraPosition()
	if camera == nil then
		return false
	end
	local budget = Defs.budgets[kind]
	return not Logic.cullVisible((position - camera).Magnitude, budget.maxDistance, 0, false)
end

local function onFailure(entry: Entry, err: any)
	destroyEntry(entry)
	if not warned then
		warned = true
		warn("[Eldoria] SpellFx effect failed: " .. tostring(err))
	end
end

onHeartbeat = function(dt: number)
	local now = os.clock()
	local camera = cameraPosition()
	for _, entry in ipairs(table.clone(active)) do
		if not entry.removed then
			if entry.state == "active" then
				local finished = false
				local gone = entry.expiresAt <= now
				if not gone and entry.lost ~= nil and (entry.lost :: () -> boolean)() then
					gone = true
				end
				if
					not gone
					and entry.parts[1] ~= nil
					and entry.parts[1].Parent == nil
					and not entry.virtual
				then
					gone = true -- the folder or the part was destroyed from outside
				end
				if not gone then
					local step = entry.step
					if step ~= nil then
						local ok, result = pcall(step, now, dt)
						if ok then
							finished = result == true
						else
							onFailure(entry, result)
						end
					end
				end
				if not entry.removed then
					if not entry.virtual and camera ~= nil and not finished and not gone then
						local budget = Defs.budgets[entry.kind]
						local visible = Logic.cullVisible(
							(entry.position - camera).Magnitude,
							budget.maxDistance,
							budget.hysteresis,
							entry.visible
						)
						if visible ~= entry.visible then
							entry.visible = visible
							setToggles(entry, visible)
						end
					end
					for _, state in ipairs(entry.lights) do
						local base = state.base
						if state.decay ~= nil then
							base *= Logic.fadeFactor(now - entry.startedAt, state.decay :: number)
						end
						local pulse = Logic.pulse(now, entry.id, state.amplitude)
						state.light.Brightness = if entry.visible then base * pulse else 0
					end
					if gone or finished then
						release(entry, now)
					end
				end
			else
				local fade = Defs.budgets[entry.kind].fade
				local factor = Logic.fadeFactor(now - entry.stoppedAt, fade)
				for _, state in ipairs(entry.lights) do
					state.light.Brightness = math.min(state.light.Brightness, state.base * factor)
				end
				if now >= entry.destroyAt then
					destroyEntry(entry)
				end
			end
		end
	end
end

-- Builders -------------------------------------------------------------------------------------------------------

local function scales(): (number, number, number, number)
	if isReduced() then
		local r = Defs.reducedMotion
		return r.rateScale, r.burstScale, r.pulseScale, r.trailScale
	end
	return 1, 1, 1, 1
end

local function addPart(entry: Entry, name: string, cframe: CFrame, size: Vector3): Part
	local part = FxCommon.newPart(name, cframe, size, getFolder())
	table.insert(entry.parts, part)
	return part
end

local function addEmitter(
	entry: Entry,
	name: string,
	spec: any,
	parent: Instance,
	rateScale: number,
	burstScale: number,
	sizeScale: number
): ParticleEmitter
	local emitter = FxCommon.newEmitter(name, spec, Defs.textures, rateScale, parent)
	if sizeScale ~= 1 then
		emitter.Size = NumberSequence.new(spec.size0 * sizeScale, spec.size1 * sizeScale)
	end
	if spec.orientation == "VelocityParallel" then
		emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
		if spec.squash ~= nil then
			emitter.Squash = NumberSequence.new(spec.squash)
		end
	end
	if spec.shape == "Sphere" then
		emitter.Shape = Enum.ParticleEmitterShape.Sphere
		emitter.ShapeInOut = if spec.inward == true
			then Enum.ParticleEmitterShapeInOut.Inward
			else Enum.ParticleEmitterShapeInOut.Outward
	elseif spec.shape == "Disc" then
		emitter.Shape = Enum.ParticleEmitterShape.Disc
		emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	end
	if spec.shapeStyle == "Surface" then
		emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	elseif spec.shapeStyle == "Volume" then
		emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	end
	if spec.burst ~= nil and spec.burst > 0 then
		emitter:Emit(math.max(1, math.floor(spec.burst * burstScale + 0.5)))
	end
	table.insert(entry.toggles, emitter)
	return emitter
end

local function addLight(
	entry: Entry,
	name: string,
	spec: any,
	parent: Instance,
	pulseScale: number,
	rangeScale: number,
	decay: number?
): PointLight
	local light = FxCommon.newLight(name, spec, parent)
	light.Range = math.clamp(spec.range * rangeScale, 1, 40)
	table.insert(entry.toggles, light)
	table.insert(
		entry.lights,
		{ light = light, base = spec.brightness, amplitude = spec.flicker * pulseScale, decay = decay }
	)
	return light
end

local function baseCFrame(position: Vector3): CFrame
	return CFrame.new(position)
end

-- Neon ball (a visible Ball part inside the effect's own container, so every cleanup path destroys it).
local function addOrb(entry: Entry, name: string, position: Vector3, color: any): Part
	local part = addPart(entry, name, baseCFrame(position), Vector3.new(0.1, 0.1, 0.1))
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.Neon
	part.Color = FxCommon.color(color)
	part.Transparency = 1
	table.insert(entry.orbs, part)
	return part
end

local function placeOrb(entry: Entry, part: Part, position: Vector3, size: number, transparency: number)
	part.Size = Vector3.new(size, size, size)
	part.CFrame = baseCFrame(position)
	part.Transparency = if entry.visible then transparency else 1
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Flat ring of RING_ARCS Beams (quarter arcs). The attachments sit on a circle in the part's XZ plane, X axis along
-- the tangent (the beam curve axis) and Y axis up, FaceCamera is off, so the ribbon lies on the ground. The part is
-- rotated to spin the ring; setRingRadius moves the attachments to grow or shrink it. If the ribbon shows edge-on in
-- Studio, change only ringAttachmentCFrame.
local RING_ARCS = 4
local RING_CURVE = 4 / 3 * math.tan(math.pi / (2 * RING_ARCS)) -- control handle length / radius of a quarter arc

local RING_LIFT = Vector3.new(0, 0.15, 0) -- ground rings float a little above the surface (no z-fighting)

type Ring = { part: Part, attachments: { Attachment }, beams: { Beam } }

local function ringAttachmentCFrame(index: number, radius: number): CFrame
	local angle = (index - 1) * (2 * math.pi / RING_ARCS)
	local position = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	local tangent = Vector3.new(-math.sin(angle), 0, math.cos(angle))
	return CFrame.fromMatrix(position, tangent, Vector3.yAxis)
end

local function setRingRadius(ring: Ring, radius: number)
	for index, attachment in ipairs(ring.attachments) do
		attachment.CFrame = ringAttachmentCFrame(index, radius)
	end
	for _, beam in ipairs(ring.beams) do
		beam.CurveSize0 = RING_CURVE * radius
		beam.CurveSize1 = RING_CURVE * radius
	end
end

local function addRing(
	entry: Entry,
	name: string,
	origin: Vector3,
	radius: number,
	width: number,
	spec: any
): Ring
	local part = addPart(entry, name, baseCFrame(origin), Vector3.new(0.2, 0.2, 0.2))
	local ring: Ring = { part = part, attachments = {}, beams = {} }
	for index = 1, RING_ARCS do
		local attachment = Instance.new("Attachment")
		attachment.Name = "Point" .. index
		attachment.Parent = part
		table.insert(ring.attachments, attachment)
	end
	for index = 1, RING_ARCS do
		local beam = Instance.new("Beam")
		beam.Name = "Arc" .. index
		beam.Attachment0 = ring.attachments[index]
		beam.Attachment1 = ring.attachments[index % RING_ARCS + 1]
		beam.FaceCamera = false
		beam.Segments = 14
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Width0 = width
		beam.Width1 = width
		beam.Color = ColorSequence.new(FxCommon.color(spec.color0), FxCommon.color(spec.color1))
		beam.Transparency = NumberSequence.new(spec.transparency or 0)
		beam.Parent = part
		table.insert(ring.beams, beam)
		table.insert(entry.toggles, beam)
	end
	setRingRadius(ring, radius)
	return ring
end

local function setRingTransparency(ring: Ring, transparency: number)
	for _, beam in ipairs(ring.beams) do
		beam.Transparency = NumberSequence.new(transparency)
	end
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

local function newTrail(
	head: Part,
	name: string,
	spec: any,
	z: number,
	trailScale: number,
	entry: Entry
): Trail
	local top = Instance.new("Attachment")
	top.Name = name .. "A"
	top.Position = Vector3.new(0, spec.width / 2, z)
	top.Parent = head
	local bottom = Instance.new("Attachment")
	bottom.Name = name .. "B"
	bottom.Position = Vector3.new(0, -spec.width / 2, z)
	bottom.Parent = head
	local trail = Instance.new("Trail")
	trail.Name = name
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = spec.lifetime * trailScale
	trail.MinLength = 0.1
	trail.FaceCamera = true
	trail.LightEmission = spec.lightEmission
	trail.LightInfluence = 0
	trail.Color = ColorSequence.new(FxCommon.color(spec.color0), FxCommon.color(spec.color1))
	trail.Transparency = NumberSequence.new(spec.transparency0, spec.transparency1)
	trail.WidthScale =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) })
	trail.Parent = head
	table.insert(entry.toggles, trail)
	return trail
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

	local function arrive()
		SpellFx.playImpact(goal, name)
		local callback = entry.onArrive
		entry.onArrive = nil
		if callback ~= nil then
			local ok, err = pcall(callback)
			if not ok then
				warn("[Eldoria] SpellFx onArrive failed: " .. tostring(err))
			end
		end
	end

	if culledAtStart("projectile", start) then
		-- Too far from the camera: no instances, but the timing and onArrive stay the same.
		entry.virtual = true
		entry.step = function(now: number): boolean
			if now - entry.startedAt >= duration then
				arrive()
				return true
			end
			return false
		end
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
		local rings: { { ring: Ring, speed: number } } = {}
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

-- Immediate cleanup: every instance, the folder and the frame connection are gone when this returns.
function SpellFx.stopAll()
	for _, entry in ipairs(table.clone(active)) do
		destroyEntry(entry)
	end
	local connection = heartbeat
	if connection ~= nil then
		connection:Disconnect()
		heartbeat = nil
	end
	local current = folder
	if current ~= nil then
		current:Destroy()
		folder = nil
	end
end

return SpellFx
