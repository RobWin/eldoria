--[[
	Eldoria - client melee swing animator (presentation only, ModuleScript used by EldoriaCombat).
	EldoriaCombat stays the ONE owner of Tool.Activated; it calls Animator:swing(tool, weaponType).
	This module asks MeleeCombo whether a click is accepted/buffered/rejected, plays the swing and fires
	CombatSwing at the computed send time. The server (SurvivorCore Combat) remains the only damage authority
	and silently drops swings inside its 0.6 s cooldown, so every send is gated by MeleeCombo.

	hitDelay (MeleeAnimations) is the single authority for WHEN CombatSwing is sent. Markers only toggle the
	optional weapon Trail (presentation, shared/Eldoria/TrailMarkers): 'TrailOn' and 'Hit' switch it on ('Hit'
	idempotent, fallback for older sequences with only Hit/End), 'TrailOff', 'End' and the swing stopping switch
	it off.

	Per step, in this order:
	1. Authored animationId -> R15 track (Action priority), KeyframeMarkers drive the trail (unchanged path).
	2. `procedural` step -> ONE procedural driver: MeleePoseDriver samples MeleePoseData; every
	   RunService.PreSimulation (after the Animator) each keyed joint gets
	   joint.Transform = baseline:Lerp(target, weight), where baseline is the Animator's own output of this frame
	   (or the cached one when the Animator did not rewrite the joint) and target = keyFrom:Lerp(keyTo, alpha).
	   Never C0/C1, never multiplied deltas. Marker times from the driver drive the trail by a per-frame clock
	   check. Requires R15 joints (AnimationConstraint or Motor6D) for every keyed arm/torso part; otherwise the
	   procedural swing is not run (soft fail, see swing()).
	3. Neither -> default "Slash" toolanim (playDefault).
	With nothing usable for a weapon type, swing() returns false and EldoriaCombat keeps the original behaviour
	(default "Slash" toolanim, immediate send).

	Client-written joint Transforms are NOT replicated: other players see nothing of the procedural swing
	(only published animations replicate). EldoriaHitFeedback's hitstop pauses Action tracks only, so it is a
	no-op for procedural swings. The combo/send path was verified against the real SurvivorCore in a scratch
	place with placeholder animations (see docs/MELEE-ANIMATION.md); the procedural driver was run in Studio
	scratch places on 2026-12-20/21 (observed: swing, unequip/death mid-swing, 20 consecutive swings; the
	Animator-then-driver order inside a swing could not be isolated).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)
local MeleeCombo = require(ReplicatedStorage.Eldoria.MeleeCombo)
local TrailMarkers = require(ReplicatedStorage.Eldoria.TrailMarkers)
local MeleePoseDriver = require(ReplicatedStorage.Eldoria.MeleePoseDriver)

local MeleeAnimator = {}
MeleeAnimator.__index = MeleeAnimator

-- R15 part keyed by MeleePoseData -> name of the joint that drives it (Part1 / Attachment1 == part).
local PART_JOINT = {
	RightUpperArm = "RightShoulder",
	RightLowerArm = "RightElbow",
	RightHand = "RightWrist",
	UpperTorso = "Waist",
	LowerTorso = "Root",
	Head = "Neck",
	LeftUpperArm = "LeftShoulder",
	LeftLowerArm = "LeftElbow",
	LeftHand = "LeftWrist",
	RightUpperLeg = "RightHip",
	RightLowerLeg = "RightKnee",
	RightFoot = "RightAnkle",
	LeftUpperLeg = "LeftHip",
	LeftLowerLeg = "LeftKnee",
	LeftFoot = "LeftAnkle",
}
-- Missing joints for these parts only drop that part; any other keyed part missing disables the swing.
local OPTIONAL_PARTS = {
	Head = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
}
-- Not written while the character walks, so the walk cycle keeps playing.
local LOCOMOTION_PARTS = {
	LowerTorso = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
}

-- Clock for the procedural swing (pose sampling and trail marker times). A Studio harness may replace it
-- with MeleeAnimator.setClock(fn) to step frames deterministically; MeleeCombo send timing keeps os.clock.
local clock = os.clock

function MeleeAnimator.setClock(fn)
	clock = fn or os.clock
end

-- Same composition as the builder's Pose.CFrame: translation, then Euler YXZ from degrees.
local function poseCFrame(pose)
	return CFrame.new(pose.x, pose.y, pose.z)
		* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

-- fireSwing: sends CombatSwing; playDefault(tool): adds the default "Slash" toolanim for that swing.
function MeleeAnimator.new(character, fireSwing, playDefault)
	return setmetatable({
		character = character,
		fireSwing = fireSwing,
		playDefault = playDefault,
		state = MeleeCombo.newState(),
		generation = 0, -- bumped by cancel(); stale delayed closures compare against it
		tracks = {}, -- [animationId] = AnimationTrack (one Animator per character)
		failed = {}, -- [animationId] = true when loading failed
		trackConnections = {},
		currentTrack = nil,
		procedural = nil, -- running procedural swing (max one): connection, joints, markers
		trail = nil,
		destroyed = false,
	}, MeleeAnimator)
end

function MeleeAnimator:_animator()
	local humanoid = self.character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid:FindFirstChildOfClass("Animator")
end

function MeleeAnimator:_setTrail(enabled)
	if self.trail then
		self.trail.Enabled = enabled
	end
end

-- Marker / Stopped event -> trail state via the pure TrailMarkers state machine.
function MeleeAnimator:_trailEvent(event)
	if self.trail then
		self:_setTrail(TrailMarkers.next(self.trail.Enabled, event))
	end
end

-- Optional trail on the tool's 'Blade' part (or its Handle). Created once per tool, off by default.
function MeleeAnimator:_prepareTrail(tool)
	self.trail = nil
	local part = tool:FindFirstChild("Blade") or tool:FindFirstChild("Handle")
	if not part or not part:IsA("BasePart") then
		return
	end
	local existing = part:FindFirstChild("EldoriaMeleeTrail")
	if existing and existing:IsA("Trail") then
		self.trail = existing
		return
	end
	local half = part.Size.Magnitude * 0.35
	local a0 = Instance.new("Attachment")
	a0.Name = "EldoriaTrailTip"
	a0.Position = Vector3.new(0, 0, -half)
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Name = "EldoriaTrailBase"
	a1.Position = Vector3.new(0, 0, half * 0.1)
	a1.Parent = part
	local trail = Instance.new("Trail")
	trail.Name = "EldoriaMeleeTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.2
	trail.Transparency = NumberSequence.new(0.3, 1)
	trail.Enabled = false
	trail.Parent = part
	self.trail = trail
end

-- Loads (once per id) and returns the track, or nil when the id is empty or loading failed.
function MeleeAnimator:_track(animationId)
	if animationId == "" or self.failed[animationId] then
		return nil
	end
	local cached = self.tracks[animationId]
	if cached then
		return cached
	end
	local animator = self:_animator()
	if not animator then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = animationId
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	animation:Destroy()
	if not ok or not track then
		self.failed[animationId] = true
		warn("[Eldoria] Melee animation failed to load: " .. animationId)
		return nil
	end
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = false
	self.tracks[animationId] = track
	for _, markerName in ipairs(TrailMarkers.MARKERS) do
		table.insert(
			self.trackConnections,
			track:GetMarkerReachedSignal(markerName):Connect(function()
				self:_trailEvent(markerName)
			end)
		)
	end
	table.insert(
		self.trackConnections,
		track.Stopped:Connect(function()
			self:_trailEvent("Stopped")
		end)
	)
	return track
end

-- ===== procedural swing =====

local function drives(candidate, part)
	if candidate:IsA("Motor6D") then
		return candidate.Part1 == part
	elseif candidate:IsA("AnimationConstraint") then
		local attachment = candidate.Attachment1
		return attachment ~= nil and attachment.Parent == part
	end
	return false
end

-- The AnimationConstraint/Motor6D named jointName that drives the character's part, or nil.
local function jointFor(character, partName, jointName)
	local part = character:FindFirstChild(partName)
	if not part or not part:IsA("BasePart") then
		return nil
	end
	local direct = part:FindFirstChild(jointName)
	if direct and drives(direct, part) then
		return direct
	end
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant.Name == jointName and drives(descendant, part) then
			return descendant
		end
	end
	return nil
end

-- Resolves the joints of every part the step keys. Returns { [part] = entry } or nil when a required
-- (arm/torso) joint is missing: non-R15 bodies such as the Orc/Troll trial then skip the procedural swing.
function MeleeAnimator:_resolveJoints(weaponType, stepIndex)
	local samples = MeleePoseDriver.evaluate(weaponType, stepIndex, 0)
	if #samples == 0 then
		return nil
	end
	local joints = {}
	for _, sample in ipairs(samples) do
		local jointName = PART_JOINT[sample.part]
		local joint = jointName and jointFor(self.character, sample.part, jointName)
		if joint then
			joints[sample.part] = {
				joint = joint,
				baseline = nil, -- Animator output (cached when the Animator did not rewrite the joint)
				lastWritten = nil, -- the CFrame this module wrote last
				locomotion = LOCOMOTION_PARTS[sample.part] == true,
			}
		elseif not OPTIONAL_PARTS[sample.part] then
			return nil
		end
	end
	return joints
end

-- True when at least one procedural step of this config can run on the current character.
function MeleeAnimator:_canRunProcedural(weaponType, config)
	for index, step in ipairs(config.steps) do
		if step.procedural and self:_resolveJoints(weaponType, index) then
			return true
		end
	end
	return false
end

-- Writes the cached baseline once into every joint this swing wrote, then forgets the joints.
local function restoreJoints(run)
	for _, entry in pairs(run.joints) do
		if entry.lastWritten ~= nil and entry.baseline ~= nil then
			pcall(function()
				entry.joint.Transform = entry.baseline
			end)
		end
		entry.lastWritten = nil
	end
end

function MeleeAnimator:_stopProcedural()
	local run = self.procedural
	self.procedural = nil
	if run then
		if run.connection then
			run.connection:Disconnect()
		end
		restoreJoints(run)
	end
	self:_setTrail(false)
end

function MeleeAnimator:_proceduralFrame(run)
	if self.procedural ~= run then
		return
	end
	local character = self.character
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if self.destroyed or not character.Parent or not humanoid or humanoid.Health <= 0 then
		self:_stopProcedural()
		return
	end
	local elapsed = clock() - run.startedAt
	-- Trail by marker time (TrailOn, Hit, TrailOff, End in order, each once).
	for _, name in ipairs(TrailMarkers.MARKERS) do
		local at = run.markers[name]
		if at and not run.fired[name] and elapsed >= at then
			run.fired[name] = true
			self:_trailEvent(name)
		end
	end
	if elapsed >= run.duration + MeleePoseDriver.FADE_OUT then
		self:_stopProcedural()
		return
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator or animator.EvaluationThrottled then
		return -- the Animator did not evaluate: write nothing this frame
	end
	local weight =
		MeleePoseDriver.weight(elapsed, run.duration, MeleePoseDriver.FADE_IN, MeleePoseDriver.FADE_OUT)
	local moving = humanoid.MoveDirection.Magnitude > 0
	for _, sample in ipairs(MeleePoseDriver.evaluate(run.weaponType, run.stepIndex, elapsed)) do
		local entry = run.joints[sample.part]
		if entry then
			local joint = entry.joint
			local current = joint.Transform
			if entry.lastWritten == nil or current ~= entry.lastWritten then
				entry.baseline = current -- the Animator rewrote the joint this frame
			end
			if moving and entry.locomotion then
				if entry.lastWritten ~= nil then
					joint.Transform = entry.baseline -- hand the joint back to the walk cycle once
					entry.lastWritten = nil
				end
			else
				local target = poseCFrame(sample.from):Lerp(poseCFrame(sample.to), sample.alpha)
				local value = entry.baseline:Lerp(target, weight)
				joint.Transform = value
				entry.lastWritten = value
			end
		end
	end
end

-- Starts the procedural swing for one step. Returns false (nothing started) when the step has no pose data
-- or the character lacks a required joint.
function MeleeAnimator:_startProcedural(weaponType, stepIndex)
	local joints = self:_resolveJoints(weaponType, stepIndex)
	local markers = MeleePoseDriver.markers(weaponType, stepIndex)
	if not joints or not markers then
		return false
	end
	local run = {
		weaponType = weaponType,
		stepIndex = stepIndex,
		startedAt = clock(),
		duration = MeleePoseDriver.stepDuration(weaponType, stepIndex),
		markers = markers,
		fired = {},
		joints = joints,
		connection = nil,
	}
	self.procedural = run
	run.connection = RunService.PreSimulation:Connect(function()
		self:_proceduralFrame(run)
	end)
	return true
end

-- ===== swing =====

function MeleeAnimator:_start(tool, weaponType, config, decision)
	local step = config.steps[decision.step]
	local track = self:_track(config.animationIds[decision.step])
	if self.currentTrack and self.currentTrack ~= track then
		self.currentTrack:Stop(0.05)
	end
	self:_stopProcedural() -- a new swing replaces a still running procedural swing (baseline restored)
	self:_prepareTrail(tool)
	if track then
		local length = track.Length > 0 and track.Length or step.duration -- Length is 0 until loaded
		self.currentTrack = track
		track:Play(0.05, 1, MeleeCombo.playbackSpeed(length, step, config))
	else
		self.currentTrack = nil
		local started = step.procedural and self:_startProcedural(weaponType, decision.step)
		if not started then
			self.playDefault(tool) -- default toolslash when neither a track nor a runnable procedural swing exists
		end
	end
	local delaySeconds = decision.sendAt - os.clock()
	if delaySeconds <= 0 then
		self.fireSwing()
		return
	end
	local generation = self.generation
	task.delay(delaySeconds, function()
		if generation == self.generation and not self.destroyed then
			self.fireSwing()
		end
	end)
end

-- True when the config has an authored id or a procedural step this character can play.
function MeleeAnimator:_playable(weaponType, config)
	if not config then
		return false
	end
	for _, id in ipairs(config.animationIds) do
		if id ~= "" then
			return true
		end
	end
	return self:_canRunProcedural(weaponType, config)
end

-- Returns true when this module handled the click (accepted, buffered or rejected it); false when the
-- weapon has no configured animation (or only procedural steps this body cannot play) and the caller
-- should use the original immediate behaviour.
function MeleeAnimator:swing(tool, weaponType)
	if self.destroyed or not MeleeAnimations.hasAnimation(weaponType) then
		return false
	end
	local config = MeleeAnimations.getConfig(weaponType) -- ids resolved per swing
	if not self:_playable(weaponType, config) then
		return false
	end
	local now = os.clock()
	local decision = MeleeCombo.request(self.state, weaponType, config, now)
	if decision.kind == "unhandled" then
		return false
	elseif decision.kind == "accept" then
		self:_start(tool, weaponType, config, decision)
	elseif decision.kind == "buffer" then
		local generation = self.generation
		local function attempt()
			if generation ~= self.generation or self.destroyed then
				return
			end
			local current = MeleeAnimations.getConfig(weaponType)
			local flushed, remaining = MeleeCombo.flush(self.state, weaponType, current, os.clock())
			if remaining then
				task.delay(remaining, attempt) -- fired early: keep the buffer and wait the rest
			elseif flushed and current then
				self:_start(tool, weaponType, current, flushed)
			end
		end
		task.delay(math.max(0, decision.swingAt - now), attempt)
	end
	return true
end

-- Records a CombatSwing sent outside this module (non-animated tools): server cooldown is per player.
function MeleeAnimator:recordSend()
	MeleeCombo.recordSend(self.state, os.clock())
end

-- Unequip / death: drop the buffered click, the pending send, the playing track and the procedural swing.
function MeleeAnimator:cancel()
	self.generation += 1
	MeleeCombo.cancel(self.state)
	if self.currentTrack then
		self.currentTrack:Stop(0.1)
		self.currentTrack = nil
	end
	self:_stopProcedural()
end

-- Character removal: cancel and release caches and connections.
function MeleeAnimator:destroy()
	self:cancel()
	self.destroyed = true
	for _, connection in ipairs(self.trackConnections) do
		connection:Disconnect()
	end
	table.clear(self.trackConnections)
	table.clear(self.tracks)
	table.clear(self.failed)
	self.trail = nil
end

return MeleeAnimator
