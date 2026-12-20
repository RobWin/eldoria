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
	With no animation id configured for a weapon type, swing() returns false and EldoriaCombat keeps the
	original behaviour (default "Slash" toolanim, immediate send). Verified against the real SurvivorCore in a scratch place with placeholder animations; first run 405e866 plus patch, fresh re-run on the committed content 2026-12-20 (unpatched), see docs/MELEE-ANIMATION.md; the WaitForChild fallback branch and the race itself were not exercised.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)
local MeleeCombo = require(ReplicatedStorage.Eldoria.MeleeCombo)
local TrailMarkers = require(ReplicatedStorage.Eldoria.TrailMarkers)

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

function MeleeAnimator:_start(tool, config, decision)
	local step = config.steps[decision.step]
	local track = self:_track(config.animationIds[decision.step])
	if self.currentTrack and self.currentTrack ~= track then
		self.currentTrack:Stop(0.05)
	end
	self:_prepareTrail(tool)
	if track then
		local length = track.Length > 0 and track.Length or step.duration -- Length is 0 until loaded
		self.currentTrack = track
		track:Play(0.05, 1, MeleeCombo.playbackSpeed(length, step, config))
	else
		self.currentTrack = nil
		self.playDefault(tool) -- default toolslash only when no custom track plays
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
	self:_setTrail(false)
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
