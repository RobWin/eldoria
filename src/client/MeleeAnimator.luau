--[[
	Eldoria - client melee swing animator (presentation only, ModuleScript used by EldoriaCombat).
	EldoriaCombat stays the ONE owner of Tool.Activated; it calls Animator:swing(tool, weaponType).
	This module asks MeleeCombo whether a click is accepted/buffered/rejected, plays the configured
	R15 animation track (Action priority) and fires CombatSwing at the computed send time. The server
	(SurvivorCore Combat) remains the only damage authority and silently drops swings inside its 0.6 s
	cooldown, so every send is gated by MeleeCombo.

	hitDelay (MeleeAnimations) is the single authority for WHEN CombatSwing is sent. KeyframeMarkers only
	toggle the optional weapon Trail (presentation, shared/Eldoria/TrailMarkers): 'TrailOn' and 'Hit' switch it
	on ('Hit' idempotent, fallback for older sequences with only Hit/End), 'TrailOff', 'End' and the track
	stopping switch it off.
	Without an authored track a step with a `pose` runs the procedural swing (joint offsets, PreSimulation)
	instead of the default toolslash. With neither id nor pose for a weapon type, swing() returns false and
	EldoriaCombat keeps the original behaviour (default "Slash" toolanim, immediate send). The combo/send path
	was verified against the real SurvivorCore in a scratch place with placeholder animations (first run 405e866
	plus patch, re-run on the committed content 2026-12-20, unpatched); the procedural pose itself is not yet
	verified in Studio. See docs/MELEE-ANIMATION.md; the WaitForChild fallback branch and the race were not exercised.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)
local MeleeCombo = require(ReplicatedStorage.Eldoria.MeleeCombo)
local TrailMarkers = require(ReplicatedStorage.Eldoria.TrailMarkers)
local MeleeSwingPose = require(ReplicatedStorage.Eldoria.MeleeSwingPose)

local MeleeAnimator = {}
MeleeAnimator.__index = MeleeAnimator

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
		proceduralConnection = nil, -- PreSimulation connection of the running procedural swing (max one)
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

local function findJoint(character, name)
	local joint = character:FindFirstChild(name, true)
	if joint and (joint:IsA("AnimationConstraint") or joint:IsA("Motor6D")) then
		return joint
	end
	return nil
end

function MeleeAnimator:_stopProcedural()
	if self.proceduralConnection then
		self.proceduralConnection:Disconnect()
		self.proceduralConnection = nil
	end
	self:_setTrail(false)
end

-- Procedural swing: RunService.PreSimulation runs after the Animator, so the offsets are composed onto
-- joint.Transform (never C0/C1). One connection per animator; a new swing replaces the old one.
function MeleeAnimator:_startProcedural(pose)
	self:_stopProcedural()
	local startedAt = os.clock()
	local length = MeleeSwingPose.length(pose)
	local trailFrom, trailTo = MeleeSwingPose.strikeWindow(pose)
	self.proceduralConnection = RunService.PreSimulation:Connect(function()
		local elapsed = os.clock() - startedAt
		if elapsed >= length or self.destroyed then
			self:_stopProcedural()
			return
		end
		local humanoid = self.character:FindFirstChildOfClass("Humanoid")
		local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
		if not humanoid or humanoid.Health <= 0 or not animator or animator.EvaluationThrottled then
			return -- do not write (and so do not accumulate) transforms
		end
		self:_setTrail(trailFrom ~= nil and trailTo ~= nil and elapsed >= trailFrom and elapsed <= trailTo)
		local angles = MeleeSwingPose.evaluate(pose, elapsed)
		local shoulder = findJoint(self.character, "RightShoulder")
		if shoulder then
			shoulder.Transform = CFrame.Angles(angles.pitch, angles.yaw, angles.roll) * shoulder.Transform
		end
		local waist = findJoint(self.character, "Waist")
		if waist then
			waist.Transform = CFrame.Angles(0, angles.waist, 0) * waist.Transform
		end
	end)
end

function MeleeAnimator:_start(tool, config, decision)
	local step = config.steps[decision.step]
	local track = self:_track(config.animationIds[decision.step])
	if self.currentTrack and self.currentTrack ~= track then
		self.currentTrack:Stop(0.05)
	end
	if track then
		self:_stopProcedural() -- an authored track wins over a still running procedural swing
	end
	self:_prepareTrail(tool)
	if track then
		local length = track.Length > 0 and track.Length or step.duration -- Length is 0 until loaded
		self.currentTrack = track
		track:Play(0.05, 1, MeleeCombo.playbackSpeed(length, step, config))
	else
		self.currentTrack = nil
		if step.pose then
			self:_startProcedural(step.pose) -- procedural default pose INSTEAD of the toolslash
		else
			self:_stopProcedural()
			self.playDefault(tool) -- default toolslash only when neither track nor pose exists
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

-- Returns true when this module handled the click (accepted, buffered or rejected it); false when the
-- weapon has no configured animation and the caller should use the original immediate behaviour.
function MeleeAnimator:swing(tool, weaponType)
	if self.destroyed or not MeleeAnimations.hasAnimation(weaponType) then
		return false
	end
	local config = MeleeAnimations.getConfig(weaponType) -- ids resolved per swing
	local now = os.clock()
	local decision = MeleeCombo.request(self.state, weaponType, config, now)
	if decision.kind == "unhandled" then
		return false
	elseif decision.kind == "accept" then
		self:_start(tool, config, decision)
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
				self:_start(tool, current, flushed)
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

-- Unequip / death: drop the buffered click, the pending send and the playing track.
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
