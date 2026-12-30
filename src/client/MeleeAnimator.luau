--[[
	Eldoria - client melee swing animator (presentation only, ModuleScript used by EldoriaCombat).
	EldoriaCombat stays the ONE owner of Tool.Activated; it calls Animator:swing(tool, weaponType, cooldown).
	This module asks MeleeCombo whether a click is accepted/buffered/rejected, plays the swing and fires
	CombatSwing at the computed send time. The server (SurvivorCore Combat) remains the only damage authority
	and silently drops swings inside the weapon's cooldown, so every send is gated by MeleeCombo.

	hitDelay (MeleeAnimations) is the single authority for WHEN CombatSwing is sent. Markers only toggle the
	optional weapon Trail (presentation, shared/Eldoria/TrailMarkers): 'TrailOn' and 'Hit' switch it on ('Hit'
	idempotent, fallback for older sequences with only Hit/End), 'TrailOff', 'End' and the swing stopping switch
	it off.

	Per step, in this order:
	1. Authored animationId -> R15 track (Action priority), KeyframeMarkers drive the trail (unchanged path).
	2. `procedural` step -> ONE procedural driver: MeleePoseDriver samples MeleePoseData; the swing is ONE layer
	   on the injected per-character CharacterJointWriter, which owns the joint writes (baseline, lastWritten,
	   the single PreSimulation connection, restore). Every frame the layer returns
	   below:Lerp(target, weight), where below is the value under the layer (the Animator baseline today) and
	   target = keyFrom:Lerp(keyTo, alpha). Never C0/C1, never multiplied deltas. Marker times from the driver
	   drive the trail by a per-frame clock check. Under a weapon guard (writer:guard(), EldoriaRaceGuard) the neutral
	   start and end keys of the guarded parts are replaced by `below`, so the swing leaves and re-enters the guard.
	   With a worn shield (ShieldWatch) a step may have a clip of its own: run.variant, latched when the swing starts.
	   Requires R15 joints (AnimationConstraint or Motor6D) for every keyed arm/torso part and a writer; otherwise the procedural swing is not run (soft fail, see swing()).
	3. Neither -> default "Slash" toolanim (playDefault).
	With the switch EldoriaLibraryCombat on, the sword combo plays the converted library cuts the same way (variant LIBRARY).
	The directional sword plays its own library cuts without that switch (variant DIRECTIONAL_LIBRARY, see _variant).
	With nothing usable for a weapon type, swing() returns false and EldoriaCombat keeps the original behaviour
	(default "Slash" toolanim, immediate send).

	Client-written joint Transforms are NOT replicated (only published animations are). Other players see the
	procedural swing because their client plays it itself: EldoriaSwingObserver calls playRemote on an animator of
	its own per remote character, which neither sends nor asks MeleeCombo.
	EldoriaHitFeedback's hitstop pauses Action tracks only, so it is a no-op for procedural swings.
	The combo/send path was verified against the real SurvivorCore in a scratch place with placeholder animations (see docs/MELEE-ANIMATION.md); the procedural driver was run in Studio
	scratch places on 2026-12-20/21 (observed: swing, unequip/death mid-swing, 20 consecutive swings; the
	Animator-then-driver order inside a swing could not be isolated).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DirectionalSwing = require(ReplicatedStorage.Eldoria.DirectionalSwing)
local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)
local MeleeCombo = require(ReplicatedStorage.Eldoria.MeleeCombo)
local TrailMarkers = require(ReplicatedStorage.Eldoria.TrailMarkers)
local MeleePoseDriver = require(ReplicatedStorage.Eldoria.MeleePoseDriver)
local MeleePathReport = require(ReplicatedStorage.Eldoria.MeleePathReport)
-- Without the module every swing plays its normal clip.
local shieldModule = script.Parent:WaitForChild("ShieldWatch", 10)
local ShieldWatch = if shieldModule then require(shieldModule) else nil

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
-- A clip that owns the body (MeleePoseDriver.ownsBody) holds these and the locomotion parts with an eased share of its own.
local LEFT_ARM_PARTS = { LeftUpperArm = true, LeftLowerArm = true, LeftHand = true }
local OWN_BLEND_TIME = 0.15 -- the legs go to the walk cycle, or all of it to the crouch, in this time, seconds
local RACE_ATTRIBUTE = "RaceId"
local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local GRIP_TURN_ATTRIBUTE = "EldoriaGripTurn" -- of the Tool: extra grip pitch of the race, degrees (RaceToolGrip)
-- Layer order on the CharacterJointWriter: lower runs first (closer to the Animator baseline).
local MELEE_LAYER_ORDER = 100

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

-- One step of a linear share towards 0 or 1, and its smooth value.
local function slide(share, target, dt)
	local step = math.max(dt, 0) / OWN_BLEND_TIME
	return if target > share then math.min(share + step, target) else math.max(share - step, target)
end
local function smooth(share)
	return share * share * (3 - 2 * share)
end

-- Swing path log (docs/MELEE-ANIMATION.md): the default report prints ONE line per character and again only
-- when the path category changes. The state is weak-keyed by character and lives here, not in the pure module.
local pathState = setmetatable({}, { __mode = "k" })

local function defaultReport(info)
	if MeleePathReport.shouldLog(pathState, info.character, info.category) then
		print(MeleePathReport.describe(info))
	end
end

-- fireSwing: sends CombatSwing; playDefault(tool): adds the default "Slash" toolanim for that swing.
-- jointWriter: the character's CharacterJointWriter (owned by the caller); nil disables the procedural swing.
-- options.report(info): receives every swing's path { character, category, weaponType, poseRev, visual,
-- gripPitch } (tests inject a fake); default = defaultReport.
-- options.isMoving(): whether the character walks (remote characters: root velocity); default = MoveDirection.
function MeleeAnimator.new(character, fireSwing, playDefault, jointWriter, options)
	return setmetatable({
		report = options and options.report or defaultReport,
		isMoving = options and options.isMoving,
		reported = false, -- set by _report; reset at the start of swing()
		character = character,
		fireSwing = fireSwing,
		playDefault = playDefault,
		jointWriter = jointWriter,
		state = MeleeCombo.newState(),
		generation = 0, -- bumped by cancel(); stale delayed closures compare against it
		tracks = {}, -- [animationId] = AnimationTrack (one Animator per character)
		failed = {}, -- [animationId] = true when loading failed
		trackConnections = {},
		currentTrack = nil,
		procedural = nil, -- running procedural swing (max one): writer layer, joints, markers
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
	-- Blade direction in part space: -Z, or +Y on a turned template Handle (attribute set by the server).
	local alongY = part.Name == "Handle" and tool:GetAttribute("BladeAlongHandleY") == true
	local blade = if alongY then Vector3.new(0, 1, 0) else Vector3.new(0, 0, -1)
	local base, tip = TrailMarkers.bladeSpan(if alongY then part.Size.Y else part.Size.Z)
	local a0 = Instance.new("Attachment")
	a0.Name = "EldoriaTrailTip"
	a0.Position = blade * tip
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Name = "EldoriaTrailBase"
	a1.Position = blade * base
	a1.Parent = part
	local trail = Instance.new("Trail")
	trail.Name = "EldoriaMeleeTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.12
	trail.Color = ColorSequence.new(Color3.fromRGB(150, 158, 168)) -- muted steel
	trail.Transparency = NumberSequence.new(0.5, 1)
	trail.WidthScale = NumberSequence.new(1, 0.15)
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

-- ===== swing path report =====

-- Reports which path this swing takes. Facts of the tool (visual status, Tool.Grip pitch) are read defensively.
-- variant: of the clip that was tried, nil for the normal one; stepIndex: its step.
function MeleeAnimator:_report(tool, weaponType, category, variant, stepIndex)
	self.reported = true
	local visual = if tool and tool.GetAttribute then tool:GetAttribute("EldoriaVisualStatus") else nil
	self.report({
		character = self.character,
		category = category,
		weaponType = weaponType,
		poseRev = MeleePoseDriver.poseRev(weaponType, variant, stepIndex),
		visual = visual,
		gripPitch = MeleePathReport.gripPitch(if tool then tool.Grip else nil),
	})
end

-- ===== procedural swing =====

-- Whether the server switched the library sword cuts on (mirrored by EldoriaLibraryCombat.server).
local function libraryOn()
	return workspace ~= nil
		and workspace.GetAttribute ~= nil
		and workspace:GetAttribute(MeleePoseDriver.LIBRARY_SWITCH) == true
end

-- The clip variant of a swing that starts now: the one of a worn shield, else the library cut of the directional sword, else
-- the one of the combo when it is switched on. The library cuts are made for an upright body, so a sneaking one keeps the
-- normal clip.
function MeleeAnimator:_variant(weaponType, stepIndex)
	local variant = self:_shieldVariant(weaponType, stepIndex)
	if variant == nil then
		variant = self:_directionalVariant(weaponType, stepIndex)
	end
	if variant == nil and libraryOn() and not self:_sneaking() then
		return MeleePoseDriver.libraryVariant(weaponType, stepIndex)
	end
	return variant
end

-- The directional library cuts have no shield clearance, and most steps have no shield clip that would win over them: only a
-- body known to wear none plays them (without ShieldWatch nobody does).
function MeleeAnimator:_directionalVariant(weaponType, stepIndex)
	local variant = MeleePoseDriver.directionalLibraryVariant(weaponType, stepIndex)
	if variant == nil or ShieldWatch == nil or ShieldWatch.wears(self.character) or self:_sneaking() then
		return nil
	end
	return variant
end

function MeleeAnimator:_shieldVariant(weaponType, stepIndex)
	local shielded = ShieldWatch ~= nil and ShieldWatch.wears(self.character)
	if not shielded then
		return nil
	end
	-- A crouched body has no room for the clips that own the legs.
	local race = if self:_sneaking() then nil else self.character:GetAttribute(RACE_ATTRIBUTE)
	return MeleePoseDriver.variant(weaponType, stepIndex, shielded, race)
end

function MeleeAnimator:_sneaking()
	return self.character:GetAttribute(SNEAK_ATTRIBUTE) == true
end

-- Resolves the joints of every part the step keys through the character's joint writer (per swing, no
-- cache: ApplyDescriptionResetAsync can replace joints). Returns { [part] = joint } or nil when a required
-- (arm/torso) joint is missing or there is no writer: non-R15 bodies such as the Orc/Troll trial then skip
-- the procedural swing.
function MeleeAnimator:_resolveJoints(weaponType, stepIndex, variant)
	local writer = self.jointWriter
	if not writer then
		return nil
	end
	local requests = self:_jointRequests(weaponType, stepIndex, variant)
	if not requests then
		return nil
	end
	return writer:resolve(requests)
end

-- Joint requests of a step (one per keyed part); nil when the step has no pose data.
function MeleeAnimator:_jointRequests(weaponType, stepIndex, variant)
	local samples = MeleePoseDriver.evaluate(weaponType, stepIndex, 0, variant)
	if #samples == 0 then
		return nil
	end
	local requests = {}
	for _, sample in ipairs(samples) do
		table.insert(requests, {
			key = sample.part,
			part = sample.part,
			joint = PART_JOINT[sample.part],
			optional = OPTIONAL_PARTS[sample.part] == true,
		})
	end
	return requests
end

-- Why the procedural step cannot run on this character (diagnostics only): a MeleePathReport reason, or nil
-- when joints and pose data are fine (a refused layer is then the cause).
function MeleeAnimator:_stepFailure(weaponType, stepIndex, variant)
	local writer = self.jointWriter
	if not writer then
		return "no-writer"
	end
	local requests = self:_jointRequests(weaponType, stepIndex, variant)
	if not requests or not MeleePoseDriver.markers(weaponType, stepIndex, variant) then
		return "no-pose-data"
	end
	if writer:resolve(requests) then
		return nil
	end
	local part = if writer.firstMissing then writer:firstMissing(requests) else nil
	return MeleePathReport.jointMissing(part or "unknown")
end

-- Reason of the first procedural step that cannot run (swing() soft fail), "no-animation-config" without one.
function MeleeAnimator:_unplayableReason(weaponType, config)
	if not config then
		return "no-animation-config"
	end
	for index, step in ipairs(config.steps) do
		if step.procedural then
			return self:_stepFailure(weaponType, index, self:_variant(weaponType, index)) or "layer-refused"
		end
	end
	return "no-animation-config"
end

-- True when at least one procedural step of this config can run on the current character.
function MeleeAnimator:_canRunProcedural(weaponType, config)
	for index, step in ipairs(config.steps) do
		if step.procedural and self:_resolveJoints(weaponType, index, self:_variant(weaponType, index)) then
			return true
		end
	end
	return false
end

-- Removes the swing's layer: the writer restores the baseline of every joint it wrote synchronously and
-- drops its PreSimulation connection with the last layer.
function MeleeAnimator:_stopProcedural()
	local run = self.procedural
	self.procedural = nil
	if run and run.layer and self.jointWriter then
		self.jointWriter:removeLayer(run.layer)
	end
	self:_setTrail(false)
end

function MeleeAnimator:_moving(humanoid)
	if self.isMoving then
		return self.isMoving()
	end
	return humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0
end

-- Shares of a clip that owns the body, after run.weight and run.moving: ownArm for the left arm, ownLegs for the legs and
-- the pelvis. run.weight carries the fade of a cancelled, blocked or late swing.
function MeleeAnimator:_ownShares(run, elapsed, now)
	local dt = now - run.ownAt
	run.ownAt = now
	run.upright = slide(run.upright, if self:_sneaking() then 0 else 1, dt)
	run.planted = slide(run.planted, if run.moving then 0 else 1, dt)
	run.ownArm = MeleePoseDriver.ownShare(elapsed, run.markers) * run.weight * smooth(run.upright)
	run.ownLegs = run.ownArm * smooth(run.planted)
end

-- The share of a part in such a clip; nil = held with run.weight like in every other clip.
local function ownShareOf(run, part)
	if not run.ownsBody then
		return nil
	elseif LEFT_ARM_PARTS[part] then
		return run.ownArm
	end
	return if LOCOMOTION_PARTS[part] then run.ownLegs else nil
end

-- Layer step, every PreSimulation (also while the Animator is EvaluationThrottled, then writing = false):
-- stop checks, trail markers, end; when writing, this frame's weight and per-part targets for apply.
function MeleeAnimator:_proceduralFrame(run, writing)
	if self.procedural ~= run then
		return
	end
	local character = self.character
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if self.destroyed or not character.Parent or not humanoid or humanoid.Health <= 0 then
		self:_stopProcedural()
		return
	end
	local now = clock()
	local elapsed = now - run.startedAt
	local recoilWeight = 1
	if run.fading then
		-- Cancelled: the pose stays where it was and gives way to the one below; no markers any more.
		elapsed = run.elapsed
		run.fade = math.clamp(1 - (now - run.fading.at) / MeleePoseDriver.CANCEL_FADE, 0, 1)
		if run.fade <= 0 then
			self:_stopProcedural()
			return
		end
	elseif run.recoil then
		-- Blocked: the clip runs back; no markers any more, the end is the end of the recoil.
		elapsed, recoilWeight =
			MeleePoseDriver.recoil(run.recoil.from, run.markers.TrailOn, now - run.recoil.at)
	else
		-- Trail by marker time (TrailOn, Hit, TrailOff, End in order, each once).
		for _, name in ipairs(TrailMarkers.MARKERS) do
			local at = run.markers[name]
			if at and not run.fired[name] and elapsed >= at then
				run.fired[name] = true
				self:_trailEvent(name)
				if name == "TrailOn" and run.onStrike then
					run.onStrike()
				end
			end
		end
	end
	if recoilWeight <= 0 or elapsed >= run.duration + MeleePoseDriver.FADE_OUT then
		self:_stopProcedural()
		return
	end
	if not writing then
		return -- the Animator did not evaluate: the writer writes nothing this frame
	end
	run.weight =
		MeleePoseDriver.weight(elapsed, run.duration, MeleePoseDriver.FADE_IN, MeleePoseDriver.FADE_OUT)
	if run.fading then
		run.weight = run.fading.weight * run.fade
	elseif run.recoil then
		run.weight = run.recoil.weight * recoilWeight -- from the weight it had: no jump in the fade-out
	elseif run.windup then
		-- A swing joined in the middle (other players: replication delay) still fades in from its first frame here.
		run.weight = math.min(
			run.weight,
			MeleePoseDriver.weight(now - run.shownAt, math.huge, MeleePoseDriver.FADE_IN)
		)
	end
	run.moving = self:_moving(humanoid)
	run.elapsed = elapsed
	if run.ownsBody then
		self:_ownShares(run, elapsed, now)
	end
	local targets, blends = {}, {}
	for _, sample in
		ipairs(MeleePoseDriver.evaluate(run.weaponType, run.stepIndex, elapsed, run.variant, run.sweep))
	do
		if run.joints[sample.part] then
			local from, to = poseCFrame(sample.from), poseCFrame(sample.to)
			if sample.part == "RightHand" and run.gripTurn then
				-- The keys are made for the grip without the turn; the neutral ends belong to what stands below.
				from = if sample.fromNeutral then from else from * run.gripTurn
				to = if sample.toNeutral then to else to * run.gripTurn
			end
			local atEnd = sample.fromNeutral or sample.toNeutral
			if atEnd and ownShareOf(run, sample.part) then
				-- Its share alone leads from the pose below to the first key and from the last one back.
				targets[sample.part] = if sample.fromNeutral then to else from
				continue
			end
			targets[sample.part] = from:Lerp(to, sample.alpha)
			-- A library cut keys the legs too, whose neutral is a straight leg: all its parts start and end in the pose below.
			local open = run.ownsBody
				or run.variant == MeleePoseDriver.LIBRARY
				or run.variant == MeleePoseDriver.DIRECTIONAL_LIBRARY
				or (run.guarded and run.guarded[sample.part])
			if open and atEnd then
				-- nil end = the guard below the swing, resolved in apply
				blends[sample.part] = {
					from = if sample.fromNeutral then nil else from,
					to = if sample.toNeutral then nil else to,
					alpha = sample.alpha,
				}
			end
		end
	end
	run.targets = targets
	run.blends = blends
end

-- Starts the procedural swing for one step as one writer layer. Returns false (nothing started) when the
-- step has no pose data, the character lacks a required joint or there is no writer.
-- directional: nil, or { elapsed, windup, onStrike } of playDirectional. Second result: the variant it chose.
function MeleeAnimator:_startProcedural(tool, weaponType, stepIndex, directional)
	local variant = self:_variant(weaponType, stepIndex)
	local joints = self:_resolveJoints(weaponType, stepIndex, variant)
	local markers = MeleePoseDriver.markers(weaponType, stepIndex, variant)
	if not joints or not markers then
		return false, variant
	end
	local now = clock()
	local ownsBody = MeleePoseDriver.ownsBody(weaponType, stepIndex, variant)
	local gripTurn = if tool and tool.GetAttribute then tool:GetAttribute(GRIP_TURN_ATTRIBUTE) else nil
	local moving = self:_moving(self.character:FindFirstChildOfClass("Humanoid"))
	local race = if self.character.GetAttribute then self.character:GetAttribute(RACE_ATTRIBUTE) else nil
	local run = {
		weaponType = weaponType,
		stepIndex = stepIndex,
		variant = variant, -- latched: a shield put on or taken off meanwhile changes only the next swing
		-- Latched like the variant: the race sweep of the weapon arm (1 = Human, no RaceId, or a clip of its own).
		sweep = if ownsBody then 1 else MeleePoseDriver.sweep(race, weaponType, variant),
		startedAt = now - (if directional then directional.elapsed else 0),
		shownAt = now,
		windup = if directional then directional.windup else nil, -- set = directional swing
		onStrike = if directional then directional.onStrike else nil,
		duration = MeleePoseDriver.stepDuration(weaponType, stepIndex, variant),
		markers = markers,
		fired = {},
		joints = joints,
		layer = nil,
		weight = 0,
		moving = moving,
		ownsBody = ownsBody, -- the clip holds the left arm (ownArm) and legs and pelvis (ownLegs) over the stance layers
		ownArm = 0,
		ownLegs = 0,
		ownAt = now,
		upright = 1, -- 0 = sneaking
		planted = if moving then 0 else 1,
		-- Wrist turn that keeps the blade of a clip made for the normal grip; the clips that own the body need none.
		gripTurn = if type(gripTurn) == "number" and not ownsBody
			then CFrame.Angles(math.rad(gripTurn), 0, 0)
			else nil,
		targets = {},
		blends = {},
		elapsed = 0,
		-- Latched for the whole swing: a guard that fades meanwhile leaves its value below, so nothing jumps.
		guarded = if self.jointWriter.guard then self.jointWriter:guard() else nil,
	}
	self.procedural = run
	run.layer = self.jointWriter:addLayer({
		order = MELEE_LAYER_ORDER,
		joints = joints,
		swing = run, -- weaponType and moving: the crouch; weaponType, stepIndex, variant, markers and elapsed: the race lean
		step = function(writing)
			self:_proceduralFrame(run, writing)
		end,
		-- Locomotion joints are left to the walk cycle while the character walks (handed back once).
		skip = function(part)
			local share = ownShareOf(run, part)
			if share then
				return run.targets[part] == nil or share <= 0
			end
			return run.targets[part] == nil or (run.moving and LOCOMOTION_PARTS[part] == true)
		end,
		apply = function(part, below)
			local target = run.targets[part]
			local blend = run.blends[part]
			if blend then
				target = (blend.from or below):Lerp(blend.to or below, blend.alpha)
			end
			local weight = ownShareOf(run, part) or run.weight
			return below:Lerp(target, weight)
		end,
	})
	if not run.layer then
		self.procedural = nil
		return false, variant
	end
	return true, variant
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
		self:_report(tool, weaponType, MeleePathReport.AUTHORED)
	else
		self.currentTrack = nil
		local started, variant = false, nil
		if step.procedural then
			started, variant = self:_startProcedural(tool, weaponType, decision.step)
		end
		if not started then
			self.playDefault(tool) -- default toolslash when neither a track nor a runnable procedural swing exists
			local reason = if step.procedural
				then self:_stepFailure(weaponType, decision.step, variant) or "layer-refused"
				else "no-animation-config"
			self:_report(tool, weaponType, MeleePathReport.category(reason), variant, decision.step)
		else
			self:_report(tool, weaponType, MeleePathReport.PROCEDURAL, variant, decision.step)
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
-- should use the original immediate behaviour. cooldown: the item's weaponCooldown, nil for tools without one.
function MeleeAnimator:swing(tool, weaponType, cooldown)
	self.reported = false
	if self.destroyed then
		return false
	end
	if not MeleeAnimations.hasAnimation(weaponType) then
		self:_report(tool, weaponType, MeleePathReport.category("no-animation-config"))
		return false
	end
	local config = MeleeAnimations.getConfig(weaponType, cooldown) -- ids resolved per swing
	if not self:_playable(weaponType, config) then
		self:_report(tool, weaponType, MeleePathReport.category(self:_unplayableReason(weaponType, config)))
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
			local current = MeleeAnimations.getConfig(weaponType, cooldown)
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

-- Swing of another player's character (EldoriaSwingObserver): plays the procedural step at once, replacing a
-- running one. The server already accepted it, so no MeleeCombo gate, no send, no default slash and no report.
-- jointWriter: the character's current writer (a streamed-out character loses its old one). Returns false when
-- the step cannot run on this body.
function MeleeAnimator:playRemote(tool, weaponType, stepIndex, jointWriter)
	if self.destroyed then
		return false
	end
	self:_stopProcedural() -- on the writer it was started with
	self.jointWriter = jointWriter
	self:_prepareTrail(tool)
	return (self:_startProcedural(tool, weaponType, stepIndex))
end

-- Directional melee prototype: plays the clip of `direction` (see _variant; Hit at the end of the wind-up of
-- `windup` seconds), replacing a running swing. elapsed: seconds of the wind-up already over.
-- Sends nothing and asks no MeleeCombo; onStrike() (optional) runs when the blade starts to fall. Returns false when
-- the clip cannot run on this body.
function MeleeAnimator:playDirectional(tool, direction, elapsed, windup, jointWriter, onStrike)
	self.reported = false
	local stepIndex = DirectionalSwing.stepFor(direction, "sword") -- only one-handed swords swing this way
	if self.destroyed or not stepIndex then
		return false
	end
	if self.currentTrack then
		self.currentTrack:Stop(0.05)
		self.currentTrack = nil
	end
	self:_stopProcedural() -- on the writer it was started with
	self.jointWriter = jointWriter
	self:_prepareTrail(tool)
	local weaponType = DirectionalSwing.WEAPON_TYPE
	local started, variant = self:_startProcedural(
		tool,
		weaponType,
		stepIndex,
		{ elapsed = elapsed, windup = windup, onStrike = onStrike }
	)
	self:_report(
		tool,
		weaponType,
		if started
			then MeleePathReport.PROCEDURAL
			else MeleePathReport.category(
				self:_stepFailure(weaponType, stepIndex, variant) or "layer-refused"
			),
		variant,
		stepIndex
	)
	return started
end

-- The server counted another direction than the running directional swing shows: its clip takes over, `elapsed` seconds
-- into the swing. The strike sound is not repeated when it was already heard. Nothing happens when the direction is
-- the shown one or no directional swing runs (never started, over, fading). Returns whether the clip changed.
function MeleeAnimator:correctDirectional(tool, direction, elapsed)
	local run = self.procedural
	if
		not (run and run.windup)
		or run.fading
		or run.stepIndex == DirectionalSwing.stepFor(direction, "sword")
	then
		return false
	end
	local onStrike = if run.fired.TrailOn then nil else run.onStrike
	return self:playDirectional(tool, direction, elapsed, run.windup, self.jointWriter, onStrike)
end

-- The server ended the wind-up: fades a running directional swing out (CANCEL_FADE) and touches nothing else. Returns
-- whether one was running.
function MeleeAnimator:cancelDirectional()
	local run = self.procedural
	if not (run and run.windup) then
		return false
	end
	if not run.fading then
		run.fading = { weight = run.weight, at = clock() }
		self:_setTrail(false)
	end
	return true
end

-- The server reported this swing as blocked: the running procedural swing bounces back (MeleePoseDriver.recoil). Only
-- after its Hit marker, so a late answer never touches the next swing. An authored track or the default slash has no
-- recoil. Returns whether one started. Presentation only: neither the combo nor the swing time changes.
function MeleeAnimator:recoil()
	local run = self.procedural
	if not run or run.recoil or run.fading or not run.fired.Hit then
		return false
	end
	run.recoil = { from = run.elapsed, weight = run.weight, at = clock() }
	self:_setTrail(false)
	return true
end

-- Records a CombatSwing sent outside this module (non-animated tools): server cooldown is per player.
function MeleeAnimator:recordSend(cooldown)
	MeleeCombo.recordSend(self.state, os.clock(), cooldown)
end

-- Unequip / death: drop the buffered click, the pending send, the playing track and the procedural swing (a directional one fades).
function MeleeAnimator:cancel()
	self.generation += 1
	MeleeCombo.cancel(self.state)
	if self.currentTrack then
		self.currentTrack:Stop(0.1)
		self.currentTrack = nil
	end
	if not self:cancelDirectional() then
		self:_stopProcedural()
	end
end

-- Character removal: cancel and release caches and connections.
function MeleeAnimator:destroy()
	self:cancel()
	self:_stopProcedural()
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
