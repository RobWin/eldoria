--!strict
-- Shared core of the spell visuals (client presentation only): the ONE registry of running effects, the ONE folder
-- workspace.EldoriaSpellFxLocal, the ONE Heartbeat connection (it exists only while an effect is active), budgets,
-- per-frame update, cleanup and the part/emitter/light/beam/trail/ring helpers used by SpellFx (charge, projectile,
-- impact, aura) and SpellFxSpells (the 13 catalogue spells). Nothing runs or is created on require. No damage, hit
-- detection, mana, cooldown, remote or input binding lives here (docs/FX-KIT.md).
--
-- An Entry is one running effect. Legacy entries (group "legacy") are budgeted per kind (oldest evicted); spell
-- entries (group "spell") are budgeted per owner plus a total cost (SpellBudget). An entry with a `virtualStep`
-- (a projectile) that is evicted does not vanish: its instances go, its step is replaced by `virtualStep` (timing
-- only, never touches an instance) and `arrive` still runs once. Virtual entries are capped by Defs.virtualCap.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local Catalog = require(Eldoria:WaitForChild("SpellCatalog"))
local Budget = require(Eldoria:WaitForChild("SpellBudget"))
local FxCommon = require(script.Parent:WaitForChild("Fx"):WaitForChild("FxCommon"))

export type Handle = { stop: () -> (), isActive: () -> boolean }

export type LightState = { light: PointLight, base: number, amplitude: number, decay: number? }
export type Entry = {
	id: number,
	kind: string,
	group: string, -- "legacy" | "spell"
	owner: any,
	cost: number,
	particles: number, -- legacy group only: upper bound of the particles this entry can have alive (rate * life + bursts)
	startedAt: number,
	expiresAt: number,
	fade: number, -- seconds the particles, trails and lights linger after release
	maxDistance: number,
	hysteresis: number,
	state: string, -- "active" | "fading"
	stoppedAt: number,
	destroyAt: number,
	removed: boolean,
	virtual: boolean, -- no instances, only the timing (projectile arrival)
	visible: boolean,
	position: Vector3,
	parts: { Instance },
	toggles: { Instance }, -- emitters, trails, beams and lights that have an Enabled property
	orbs: { Part }, -- visible solid parts (hidden with the toggles; every one is a member of `parts`)
	lights: { LightState },
	cleanups: { () -> () }, -- run once on EVERY exit (release, eviction, destroy): screen shake and colour pulse resets
	lost: (() -> boolean)?,
	step: ((now: number, dt: number) -> boolean)?, -- true = finished on its own
	virtualStep: ((now: number, dt: number) -> boolean)?, -- replaces `step` when the entry is evicted (timing only)
	arrive: (() -> ())?, -- runs once on arrival (live or virtual); cleared before it is called
	onArrive: (() -> ())?,
}

export type Anchor = { position: Vector3, current: (() -> Vector3?)?, lost: (() -> boolean)? }

local INERT: Handle = {
	stop = function() end,
	isActive = function()
		return false
	end,
}

local Core = {
	INERT = INERT,
	RING_LIFT = Vector3.new(0, 0.15, 0), -- ground rings float a little above the surface (no z-fighting)
}

local folder: Folder? = nil
local heartbeat: RBXScriptConnection? = nil
local active: { Entry } = {}
local nextId = 0
local warned = false

function Core.isReduced(): boolean
	local ok, value = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	return ok and value == true
end

function Core.cameraPosition(): Vector3?
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return nil
	end
	return camera.CFrame.Position
end

function Core.toVec(v: Vector3): Logic.Vec
	return { x = v.X, y = v.Y, z = v.Z }
end

function Core.fromVec(v: Logic.Vec): Vector3
	return Vector3.new(v.x, v.y, v.z)
end

function Core.cleanPosition(value: any): Vector3?
	local v: Vector3? = nil
	if typeof(value) == "Vector3" then
		v = value
	elseif typeof(value) == "CFrame" then
		v = value.Position
	end
	if v ~= nil and Logic.cleanVec(Core.toVec(v)) ~= nil then
		return v
	end
	return nil
end

-- The owner key of the local player (effects without a context owner belong to the local player).
function Core.localOwner(): any
	local player = Players.LocalPlayer
	if player ~= nil then
		return player.UserId
	end
	return 0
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

-- Tip and anchors ------------------------------------------------------------------------------------------------

function Core.tipPosition(tool: any): Vector3?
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
			local offset = Logic.tipOffset(Core.toVec(part.Size))
			if offset ~= nil then
				return (part.CFrame * CFrame.new(offset.x, offset.y, offset.z)).Position
			end
		end
	end
	return nil
end

local function toolAlive(tool: Instance): boolean
	if tool.Parent == nil or not tool:IsDescendantOf(Workspace) then
		return false
	end
	-- Workspace is a Model too: only a real character/model between the tool and Workspace counts as "held".
	local parent = tool.Parent
	for _ = 1, 64 do
		if parent == nil or parent == Workspace then
			return false
		end
		if parent:IsA("Model") then
			return true
		end
		parent = parent.Parent
	end
	return false
end

-- Resolves a charge/projectile source to (position now, per-frame position, lost check). nil = unusable source.
function Core.trackSource(source: any): (Vector3?, (() -> Vector3?)?, (() -> boolean)?)
	if typeof(source) == "Instance" then
		if not source:IsA("Tool") then
			return nil, nil, nil
		end
		local tool = source
		local start = Core.tipPosition(tool)
		if start == nil or not toolAlive(tool) then
			return nil, nil, nil
		end
		return start,
			function()
				return Core.tipPosition(tool)
			end,
			function()
				return not toolAlive(tool)
			end
	end
	local fixed = Core.cleanPosition(source)
	if fixed == nil then
		return nil, nil, nil
	end
	return fixed, nil, nil
end

-- Distance from a character root to the soles, read ONCE from the foot parts (R15 feet, R6-like legs) when the anchor is
-- resolved: the lowest foot wins, so a swinging leg does not matter and the value never changes per frame (the ring does
-- not bob with the walk animation). nil = no usable foot (then the bottom of the root part is used).
local FOOT_NAMES = { "LeftFoot", "RightFoot", "Left Leg", "Right Leg" }

local function soleOffset(model: Instance, root: BasePart): number?
	local best: number? = nil
	for _, name in ipairs(FOOT_NAMES) do
		local foot = model:FindFirstChild(name)
		if foot ~= nil and foot:IsA("BasePart") then
			local drop = root.Position.Y - (foot.Position.Y - foot.Size.Y / 2)
			if drop == drop and drop > 0 and drop < 12 and (best == nil or drop > best) then
				best = drop
			end
		end
	end
	return best
end

-- Anchor of a spell: Vector3/CFrame (fixed), BasePart or Model with a PrimaryPart (followed; `ground` = bottom of the
-- part instead of its centre, for a Model the soles of its feet) or a Tool (tip). nil = unusable.
function Core.resolveAnchor(value: any, ground: boolean): Anchor?
	if typeof(value) == "Instance" then
		local part: BasePart? = nil
		local drop: number? = nil
		if value:IsA("BasePart") then
			part = value
		elseif value:IsA("Tool") then
			-- Tool inherits from Model in Roblox and has no PrimaryPart: check it BEFORE the Model branch.
			local start, current, lost = Core.trackSource(value)
			if start == nil then
				return nil
			end
			return { position = start, current = current, lost = lost }
		elseif value:IsA("Model") then
			part = value.PrimaryPart
			if ground and part ~= nil then
				drop = soleOffset(value, part)
			end
		end
		if part == nil then
			return nil
		end
		local followed: BasePart = part
		local solePart: number? = drop
		local function where(): Vector3?
			local p = followed.Position
			if ground then
				p -= Vector3.new(0, solePart or followed.Size.Y / 2, 0)
			end
			return Core.cleanPosition(p)
		end
		local first = where()
		if first == nil then
			return nil
		end
		return {
			position = first,
			current = where,
			lost = function()
				return followed.Parent == nil or not followed:IsDescendantOf(Workspace)
			end,
		}
	end
	local fixed = Core.cleanPosition(value)
	if fixed == nil then
		return nil
	end
	return { position = fixed, current = nil, lost = nil }
end

-- Registry -------------------------------------------------------------------------------------------------------

local onHeartbeat: (number) -> ()

local function dropHeartbeatAndFolder()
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

-- Registers work that must happen when the entry stops being visible by ANY route (release, eviction, destroy).
function Core.addCleanup(entry: Entry, fn: () -> ())
	table.insert(entry.cleanups, fn)
end

-- Runs and forgets the cleanups (each one once, a failing one cannot block the others or the cleanup that follows).
function Core.runCleanups(entry: Entry)
	local list = table.clone(entry.cleanups)
	table.clear(entry.cleanups)
	for _, fn in ipairs(list) do
		local ok, err = pcall(fn)
		if not ok then
			warn("[Eldoria] SpellFx cleanup failed: " .. tostring(err))
		end
	end
end
local runCleanups = Core.runCleanups

function Core.destroyEntry(entry: Entry)
	if entry.removed then
		return
	end
	entry.removed = true
	runCleanups(entry)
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
	entry.virtualStep = nil
	entry.arrive = nil
	entry.lost = nil
	entry.onArrive = nil
	if #active == 0 then
		dropHeartbeatAndFolder()
	end
end
local destroyEntry = Core.destroyEntry

function Core.setToggles(entry: Entry, enabled: boolean)
	for _, instance in ipairs(entry.toggles) do
		(instance :: any).Enabled = enabled
	end
	if not enabled then
		for _, orb in ipairs(entry.orbs) do
			orb.Transparency = 1 -- the per-frame step shows it again when the effect is visible
		end
	end
end
local setToggles = Core.setToggles

-- Active -> fading: no new particles, the trail and the light die out, the instances go after `fade` seconds.
function Core.release(entry: Entry, now: number)
	if entry.removed or entry.state ~= "active" then
		return
	end
	entry.state = "fading"
	entry.stoppedAt = now
	entry.destroyAt = now + entry.fade
	runCleanups(entry)
	setToggles(entry, false)
	for _, state in ipairs(entry.lights) do
		state.light.Enabled = true -- keep the dimming light visible while it fades out
	end
end
local release = Core.release

export type EntryOptions = {
	group: string?,
	owner: any,
	cost: number?,
	duration: number?,
	fade: number?,
	maxDistance: number?,
	hysteresis: number?,
}

-- `kind` names a legacy budget (Defs.budgets) unless the options carry their own duration, fade and distances.
function Core.newEntry(kind: string, position: Vector3, options: EntryOptions?): Entry
	nextId += 1
	local now = os.clock()
	local legacy = Defs.budgets[kind]
	local o: EntryOptions = options or { owner = nil }
	local duration = o.duration or (if legacy ~= nil then legacy.maxDuration else 5)
	return {
		id = nextId,
		kind = kind,
		group = o.group or "legacy",
		owner = o.owner,
		cost = o.cost or 0,
		particles = 0,
		startedAt = now,
		expiresAt = now + duration,
		fade = o.fade or (if legacy ~= nil then legacy.fade else 2.4),
		maxDistance = o.maxDistance or (if legacy ~= nil then legacy.maxDistance else 130),
		hysteresis = o.hysteresis or (if legacy ~= nil then legacy.hysteresis else 15),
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
		cleanups = {},
		lost = nil,
		step = nil,
		virtualStep = nil,
		arrive = nil,
		onArrive = nil,
	}
end

-- Adds the entry to the registry (and starts the one Heartbeat if needed). `immediate`: stop() destroys at once
-- instead of letting particles and trails die out.
function Core.register(entry: Entry, immediate: boolean?): Handle
	table.insert(active, entry)
	if heartbeat == nil then
		heartbeat = RunService.Heartbeat:Connect(function(dt: number)
			onHeartbeat(dt)
		end)
	end
	return {
		stop = function()
			if immediate == true then
				destroyEntry(entry)
			else
				release(entry, os.clock())
			end
		end,
		isActive = function()
			return not entry.removed
		end,
	}
end

-- The registered entries (a copy; for tests and diagnostics).
function Core.activeEntries(): { Entry }
	return table.clone(active)
end

function Core.activeCount(): number
	return #active
end

local function virtualCount(): number
	local n = 0
	for _, entry in ipairs(active) do
		if entry.virtual and entry.arrive ~= nil then
			n += 1 -- only entries that still owe their arrival; arrived ones just fade out
		end
	end
	return n
end

-- Arrives now (runs the arrival once) and goes away; used when the virtual cap is exceeded.
local function finishEarly(entry: Entry)
	local arrive = entry.arrive
	entry.arrive = nil
	entry.virtualStep = nil
	if arrive ~= nil then
		local ok, err = pcall(arrive)
		if not ok then
			warn("[Eldoria] SpellFx arrival failed: " .. tostring(err))
		end
	end
	destroyEntry(entry)
end

-- Makes room for one more unarrived virtual entry: when the cap is reached the oldest one arrives early. Called once
-- before a registration, no loop (the arrival callback may cast again).
function Core.makeVirtualRoom()
	if virtualCount() >= Defs.virtualCap then
		local oldest: Entry? = nil
		for _, other in ipairs(active) do
			if
				other.virtual
				and other.arrive ~= nil
				and (oldest == nil or other.startedAt < oldest.startedAt)
			then
				oldest = other
			end
		end
		if oldest ~= nil then
			finishEarly(oldest)
		end
	end
end

-- Evicts one entry. A projectile that has not arrived yet turns virtual so its arrival (onArrive) still happens;
-- anything else is destroyed. The old step is replaced, so nothing can write to a destroyed part.
function Core.evict(entry: Entry)
	if entry.removed then
		return
	end
	if entry.virtualStep == nil or entry.arrive == nil or entry.state ~= "active" or entry.virtual then
		destroyEntry(entry)
		return
	end
	Core.makeVirtualRoom()
	if entry.removed then
		return
	end
	runCleanups(entry) -- the bolt goes on as timing only: no shake, no colour pulse
	for _, instance in ipairs(entry.parts) do
		instance:Destroy()
	end
	table.clear(entry.parts)
	table.clear(entry.toggles)
	table.clear(entry.orbs)
	table.clear(entry.lights)
	entry.particles = 0 -- its emitters are gone: release the reserved account
	entry.virtual = true
	entry.visible = false
	entry.step = entry.virtualStep
	entry.lost = nil
end

-- Legacy budget: evicts the oldest entries of a kind so that one more fits.
function Core.makeRoom(kind: string)
	local list: { Logic.Entry } = {}
	for _, entry in ipairs(active) do
		if entry.group == "legacy" and entry.kind == kind and not entry.virtual then
			table.insert(list, { id = entry.id, startedAt = entry.startedAt })
		end
	end
	for _, id in ipairs(Logic.admit(list, Defs.budgets[kind].maxActive)) do
		for _, entry in ipairs(table.clone(active)) do
			if entry.id == id then
				Core.evict(entry)
			end
		end
	end
end

-- Spell budget: true when an effect of `owner` with `cost` fits (after evicting per SpellBudget.plan); false = the
-- request is rejected and nothing was evicted.
function Core.admitSpell(owner: any, cost: number): boolean
	local items: { Budget.Item } = {}
	for _, entry in ipairs(active) do
		if entry.group == "spell" and not entry.virtual and entry.state == "active" then
			table.insert(
				items,
				{ id = entry.id, owner = entry.owner, startedAt = entry.startedAt, cost = entry.cost }
			)
		end
	end
	local plan = Budget.plan(items, owner, cost, Catalog.limits, Core.localOwner())
	if not plan.admitted then
		return false
	end
	for _, id in ipairs(plan.evict) do
		for _, entry in ipairs(table.clone(active)) do
			if entry.id == id then
				Core.evict(entry)
			end
		end
	end
	return true
end

-- true when a new effect of this kind at `position` is too far from the camera to be worth creating.
function Core.culledAtStart(kind: string, position: Vector3): boolean
	local budget = Defs.budgets[kind]
	return Core.culledBeyond(position, budget.maxDistance)
end

function Core.culledBeyond(position: Vector3, maxDistance: number): boolean
	local camera = Core.cameraPosition()
	if camera == nil then
		return false
	end
	return not Logic.cullVisible((position - camera).Magnitude, maxDistance, 0, false)
end

function Core.onFailure(entry: Entry, err: any)
	destroyEntry(entry)
	if not warned then
		warned = true
		warn("[Eldoria] SpellFx effect failed: " .. tostring(err))
	end
end
local onFailure = Core.onFailure

onHeartbeat = function(dt: number)
	local now = os.clock()
	local camera = Core.cameraPosition()
	for _, entry in ipairs(table.clone(active)) do
		if not entry.removed then
			if entry.state == "active" then
				local finished = false
				local gone = entry.expiresAt <= now
				if gone and entry.arrive ~= nil then
					-- A frame that outlasted burst + 0.3 s skipped the step: the arrival is still owed, once.
					local owed = entry.arrive :: () -> ()
					entry.arrive = nil
					local ok, err = pcall(owed)
					if not ok then
						warn("[Eldoria] SpellFx arrival failed: " .. tostring(err))
					end
				end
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
						local visible = Logic.cullVisible(
							(entry.position - camera).Magnitude,
							entry.maxDistance,
							entry.hysteresis,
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
				local factor = Logic.fadeFactor(now - entry.stoppedAt, entry.fade)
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

-- Immediate cleanup of one group ("legacy" or "spell") or, without a group, of everything. When nothing is left
-- the frame connection and the folder are gone too.
function Core.stopAll(group: string?)
	for _, entry in ipairs(table.clone(active)) do
		if group == nil or entry.group == group then
			destroyEntry(entry)
		end
	end
	if #active == 0 then
		dropHeartbeatAndFolder()
	end
end

-- Builders -------------------------------------------------------------------------------------------------------

function Core.scales(): (number, number, number, number)
	if Core.isReduced() then
		local r = Defs.reducedMotion
		return r.rateScale, r.burstScale, r.pulseScale, r.trailScale
	end
	return 1, 1, 1, 1
end

function Core.addPart(entry: Entry, name: string, cframe: CFrame, size: Vector3): Part
	local part = FxCommon.newPart(name, cframe, size, getFolder())
	table.insert(entry.parts, part)
	return part
end
local addPart = Core.addPart

-- Active particle bound of every legacy entry that still owns instances (released ones count until destroyed).
function Core.legacyParticles(except: Entry?): number
	local sum = 0
	for _, other in ipairs(active) do
		if other.group == "legacy" and not other.removed and other ~= except then
			sum += other.particles
		end
	end
	return sum
end

function Core.addEmitter(
	entry: Entry,
	name: string,
	spec: any,
	parent: Instance,
	rateScale: number,
	burstScale: number,
	sizeScale: number,
	textures: { [string]: string }?, -- sprite keys of the spec; default SpellFxDefs.textures
	deferred: boolean? -- true: reserve the full rate and the burst (x spec.fires, default 1) but start silent (rate 0, no Emit)
): (ParticleEmitter, number, number)
	-- Legacy effects share a total of Defs.maxLegacyParticles: the rate and burst of a new emitter are scaled so that the
	-- active upper bound (rate * longest life + burst, summed) never exceeds it. A burst that scales to 0 is not emitted.
	-- Returns the emitter, the factor applied to the rate and burst (1 for spells and when it fits) and the burst count
	-- to fire (already scaled; a deferred emitter leaves the firing to the caller).
	local burstCount = if spec.burst ~= nil and spec.burst > 0
		then math.floor(spec.burst * burstScale + 0.5)
		else 0
	local factor = 1
	if entry.group == "legacy" then
		local life = spec.lifetime.max
		local fires = if deferred == true then (spec.fires or 1) else 1
		local wanted = (spec.rate or 0) * rateScale * life + burstCount * fires
		local room = 0 -- an evicted (virtual) or removed entry owns no instances and cannot reserve again
		if not entry.virtual and not entry.removed then
			room = math.max(0, Defs.maxLegacyParticles - Core.legacyParticles(entry) - entry.particles)
		end
		if wanted > room then
			factor = if wanted > 0 then room / wanted else 0
			rateScale *= factor
			burstCount = math.floor(burstCount * factor)
			wanted = (spec.rate or 0) * rateScale * life + burstCount * fires
		end
		entry.particles += wanted
	elseif spec.burst ~= nil and spec.burst > 0 then
		burstCount = math.max(1, burstCount) -- spell group: one accepted burst always shows; bounded by 62 * cost
	end
	local emitter = FxCommon.newEmitter(name, spec, textures or Defs.textures, rateScale, parent)
	if deferred == true then
		emitter.Rate = 0
	end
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
	if burstCount > 0 and deferred ~= true then
		emitter:Emit(burstCount)
	end
	table.insert(entry.toggles, emitter)
	return emitter, factor, burstCount
end

function Core.addLight(
	entry: Entry,
	name: string,
	spec: any,
	parent: Instance,
	pulseScale: number,
	rangeScale: number,
	decay: number?
): (PointLight, LightState)
	local light = FxCommon.newLight(name, spec, parent)
	light.Range = math.clamp(spec.range * rangeScale, 1, 40)
	table.insert(entry.toggles, light)
	local state: LightState =
		{ light = light, base = spec.brightness, amplitude = spec.flicker * pulseScale, decay = decay }
	table.insert(entry.lights, state)
	return light, state
end

function Core.baseCFrame(position: Vector3): CFrame
	return CFrame.new(position)
end
local baseCFrame = Core.baseCFrame

-- Visible solid part (neon ball, block, cylinder, ...) inside the effect's own container, so every cleanup path
-- destroys it. It starts invisible; placeSolid shows it. `shape` is a Part shape; material and colour are given.
function Core.addSolid(
	entry: Entry,
	name: string,
	shape: Enum.PartType,
	material: Enum.Material,
	color: any,
	cframe: CFrame,
	size: Vector3
): Part
	local part = addPart(entry, name, cframe, size)
	part.Shape = shape
	part.Material = material
	part.Color = FxCommon.color(color)
	part.Transparency = 1
	table.insert(entry.orbs, part)
	return part
end

function Core.placeSolid(entry: Entry, part: Part, cframe: CFrame, size: Vector3, transparency: number)
	part.Size = size
	part.CFrame = cframe
	part.Transparency = if entry.visible then transparency else 1
end

-- Neon ball.
function Core.addOrb(entry: Entry, name: string, position: Vector3, color: any): Part
	return Core.addSolid(
		entry,
		name,
		Enum.PartType.Ball,
		Enum.Material.Neon,
		color,
		baseCFrame(position),
		Vector3.new(0.1, 0.1, 0.1)
	)
end

function Core.placeOrb(entry: Entry, part: Part, position: Vector3, size: number, transparency: number)
	Core.placeSolid(entry, part, baseCFrame(position), Vector3.new(size, size, size), transparency)
end

function Core.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Flat ring of RING_ARCS Beams (quarter arcs). The attachments sit on a circle in the part's XZ plane, X axis along
-- the tangent (the beam curve axis) and Y axis up, FaceCamera is off, so the ribbon lies on the ground. The part is
-- rotated to spin the ring; setRingRadius moves the attachments to grow or shrink it. If the ribbon shows edge-on in
-- Studio, change only ringAttachmentCFrame.
local RING_ARCS = 4
local RING_CURVE = 4 / 3 * math.tan(math.pi / (2 * RING_ARCS)) -- control handle length / radius of a quarter arc

export type Ring = { part: Part, attachments: { Attachment }, beams: { Beam } }

local function ringAttachmentCFrame(index: number, radius: number): CFrame
	local angle = (index - 1) * (2 * math.pi / RING_ARCS)
	local position = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	local tangent = Vector3.new(-math.sin(angle), 0, math.cos(angle))
	return CFrame.fromMatrix(position, tangent, Vector3.yAxis)
end

function Core.setRingRadius(ring: Ring, radius: number)
	for index, attachment in ipairs(ring.attachments) do
		attachment.CFrame = ringAttachmentCFrame(index, radius)
	end
	for _, beam in ipairs(ring.beams) do
		beam.CurveSize0 = RING_CURVE * radius
		beam.CurveSize1 = RING_CURVE * radius
	end
end

function Core.addRing(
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
	Core.setRingRadius(ring, radius)
	return ring
end

function Core.setRingTransparency(ring: Ring, transparency: number)
	for _, beam in ipairs(ring.beams) do
		beam.Transparency = NumberSequence.new(math.clamp(transparency, 0, 1))
	end
end

-- Straight camera-facing beam between two attachments of one anchor part (positions are set with WorldPosition).
export type BeamLine = { beam: Beam, from: Attachment, to: Attachment }

function Core.addBeamLine(
	entry: Entry,
	name: string,
	parent: BasePart,
	width: number,
	color0: any,
	color1: any,
	transparency: number
): BeamLine
	local from = Instance.new("Attachment")
	from.Name = name .. "A"
	from.Parent = parent
	local to = Instance.new("Attachment")
	to.Name = name .. "B"
	to.Parent = parent
	local beam = Instance.new("Beam")
	beam.Name = name
	beam.Attachment0 = from
	beam.Attachment1 = to
	beam.FaceCamera = true
	beam.Segments = 1
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Width0 = width
	beam.Width1 = width
	beam.Color = ColorSequence.new(FxCommon.color(color0), FxCommon.color(color1))
	beam.Transparency = NumberSequence.new(transparency)
	beam.Parent = parent
	table.insert(entry.toggles, beam)
	return { beam = beam, from = from, to = to }
end

function Core.newTrail(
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

-- Flat textured Beam disc (two attachments on one part, FaceCamera off, TextureSpeed 0: the default 1 scrolls the texture
-- and cuts the circle). SpellFxKit.poseFlat / poseFacing lay it out, SpellFxKit.discAlpha gates it on the preload.
export type Disc = { beam: Beam, a: Attachment, c: Attachment, texture: string }

local function newAttachment(parent: Instance, name: string): Attachment
	local at = Instance.new("Attachment")
	at.Name = name
	at.Parent = parent
	return at
end

function Core.addDisc(entry: Entry, parent: BasePart, name: string, textureId: string, spec: any): Disc
	local a = newAttachment(parent, name .. "A")
	local c = newAttachment(parent, name .. "B")
	local beam = Instance.new("Beam")
	beam.Name = name
	beam.Attachment0 = a
	beam.Attachment1 = c
	beam.FaceCamera = false
	beam.Segments = 1
	beam.Texture = textureId
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureSpeed = 0
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Width0 = 0.1
	beam.Width1 = 0.1
	beam.Color = ColorSequence.new(FxCommon.color(spec.color0), FxCommon.color(spec.color1))
	beam.Transparency = NumberSequence.new(1)
	beam.Parent = parent
	table.insert(entry.toggles, beam)
	return { beam = beam, a = a, c = c, texture = textureId }
end

-- Tapered beam body on three attachments of one part (tail, widest point, point). Beam width is linear Width0 -> Width1,
-- so every layer is two camera-facing beams meeting at the widest point. layers = { { name, mult, texture, color, alpha } }.
export type TaperBeam = { beam: Beam, mult: number, fromTail: boolean, alpha: number, texture: string }
export type Taper = { tail: Attachment, mid: Attachment, tip: Attachment, beams: { TaperBeam } }

function Core.addTaper(entry: Entry, parent: BasePart, namePrefix: string, layers: { any }): Taper
	local tail = newAttachment(parent, namePrefix .. "Tail")
	local mid = newAttachment(parent, namePrefix .. "Mid")
	local tip = newAttachment(parent, namePrefix .. "Tip")
	local beams: { TaperBeam } = {}
	for _, layer in ipairs(layers) do
		for half = 1, 2 do
			local beam = Instance.new("Beam")
			beam.Name = layer.name .. (if half == 1 then "Back" else "Front")
			beam.Attachment0 = if half == 1 then tail else mid
			beam.Attachment1 = if half == 1 then mid else tip
			beam.FaceCamera = true
			beam.Segments = 1
			beam.Texture = layer.texture
			beam.TextureMode = Enum.TextureMode.Stretch
			beam.TextureSpeed = 0
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Color = ColorSequence.new(FxCommon.color(layer.color), FxCommon.color(layer.color))
			beam.Width0, beam.Width1 = 0, 0
			beam.Transparency = NumberSequence.new(1)
			beam.Parent = parent
			table.insert(entry.toggles, beam)
			table.insert(beams, {
				beam = beam,
				mult = layer.mult,
				fromTail = half == 1,
				alpha = layer.alpha,
				texture = layer.texture,
			})
		end
	end
	return { tail = tail, mid = mid, tip = tip, beams = beams }
end

return Core
