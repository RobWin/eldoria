--[[
	Eldoria - Studio-only melee pose builder. NOT part of the shipped game: it is outside
	default.project.json and tests.project.json, not CI.

	SAFETY
	- Builds KeyframeSequence instances only. It uploads, saves and publishes NOTHING. Publishing is done
	  by the USER in the Animation Editor under the game's account (docs/MELEE-ANIMATION.md).
	- preview()/probe() use KeyframeSequenceProvider:RegisterKeyframeSequence, whose ids are temporary and
	  valid only in this Studio session; they must never be pasted into MeleeAnimations.luau.
	- Use a disposable place or a local copy; never the persisted live place's world. It only writes
	  ServerStorage.MeleePoseSequences (its own folder, replaced on each build) and, on request, a rig's
	  AnimSaves.

	SOURCE OF TRUTH
	Pose data: src/shared/Eldoria/MeleePoseData.luau (conventions and tuning notes at its top). Timing
	authority: src/shared/Eldoria/MeleeAnimations.luau. TrailMarkers supplies export aliases. All three are required from ReplicatedStorage.Eldoria
	(present in a place built with `rojo build default.project.json`; otherwise the executor copies the three
	ModuleScripts there first, as the other tools/studio scripts expect).

	USE (paste into the command bar or a Script, then call the returned functions; e.g. Studio MCP
	execute_luau with `local B = <this file>`):
	  B.build()                       -- EDIT mode: validate all, create sword_1..3, axe_1..2
	  B.toAnimSaves(rig)              -- copy them into rig.AnimSaves so the Animation Editor can open them
	  B.preview("sword_1", rig)       -- PLAYTEST only: register temporarily and play on an R15 rig
	  B.probe("sword_1", rig, {0, 0.12, 0.2})  -- PLAYTEST only: engine joint Transform vs sampler
	  B.checkPublished("rbxassetid://...")      -- after the USER published: markers and length
	Run preview/probe in the context that owns the rig (server view for a workspace dummy).

	FINDINGS (measured in earlier Studio scratch runs with ad-hoc scripts, NOT with this file's probe(); no output
	files kept; not re-run after these edits)
	- R15 players use AnimationConstraint joints (jointFor/probe handle them; Motor6D is the fallback).
	- C0/C1 (attachment frames for AnimationConstraint) are identity for the 12 joints the data uses.
	- Engine Transform == MeleePoseData.sample at keyframe times (0.00 deg) with fade 0 after >= 6 heartbeats.
	- Euler order YXZ (CFrame.fromEulerAnglesYXZ(rx, ry, rz); ToEulerAnglesYXZ returns rx, ry, rz).
	- Signs: RightUpperArm rx 90 forward / 180 up, ry +45 raised arm to the left, ry -45 to the right, rz +45
	  abducts; RightLowerArm rx > 0 bends the elbow up; UpperTorso ry > 0 twists left, rx < 0 leans forward;
	  LowerTorso z < 0 forward, y < 0 down; RightHand rx < 0 points the blade to the ground.
	- The RightHand keys above were first measured WITHOUT the -50 deg Tool.Grip; they were re-tuned once WITH
	  that grip (see the GRIP CAVEAT in MeleePoseData.luau for what was and was not iterated). The prototype grip
	  is now -70 deg (WeaponGrips.luau) and the keys were compensated offline (oldKey * Rx(-20)); not run here.
	The AnimationConstraint branch of jointFor/probe and the 6-heartbeat wait in probe() were added after that
	run and are not yet executed in Studio. The runtime procedural swing (MeleeAnimator + MeleePoseDriver) uses
	the same data and composition (CFrame.new(x, y, z) * CFrame.fromEulerAnglesYXZ).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local MeleePoseData = require(ReplicatedStorage.Eldoria.MeleePoseData)
local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)
local TrailMarkers = require(ReplicatedStorage.Eldoria.TrailMarkers)

local function exportMarkers(emit)
	for _, name in ipairs(MeleePoseData.MARKER_ORDER) do
		emit(name, name)
	end
	for _, alias in ipairs(TrailMarkers.EXPORT_ALIASES) do
		emit(alias.name, alias.at)
	end
end

local FOLDER_NAME = "MeleePoseSequences"
local EPSILON = 1e-6

local Builder = {}

local function poseCFrame(pose)
	pose = pose or {}
	return CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx or 0), math.rad(pose.ry or 0), math.rad(pose.rz or 0))
end
Builder.poseCFrame = poseCFrame

local function allAnimations()
	local list = {}
	for weaponType, steps in pairs(MeleePoseData.animations) do
		for index, data in ipairs(steps) do
			table.insert(list, { weaponType = weaponType, index = index, data = data })
		end
	end
	table.sort(list, function(a, b)
		return a.data.name < b.data.name
	end)
	return list
end

local function findAnimation(name)
	for _, entry in ipairs(allAnimations()) do
		if entry.data.name == name then
			return entry
		end
	end
	error("[pose builder] unknown animation " .. tostring(name))
end

local function validateAll()
	local errors = {}
	for _, entry in ipairs(allAnimations()) do
		local weapon = MeleeAnimations.weapons[entry.weaponType]
		local step = weapon and weapon.steps[entry.index]
		if not step then
			table.insert(errors, entry.data.name .. ": no MeleeAnimations step")
		else
			for _, message in
				ipairs(
					MeleePoseData.validate(
						entry.weaponType,
						entry.index,
						entry.data,
						step.hitDelay,
						step.duration
					)
				)
			do
				table.insert(errors, message)
			end
		end
	end
	return errors
end
Builder.validateAll = validateAll

-- One Keyframe with the nested R15 Pose tree; unkeyed ancestors get Weight 0 and identity CFrame.
local function buildKeyframe(keyframeData)
	local keyframe = Instance.new("Keyframe")
	keyframe.Time = keyframeData.time
	local needed = {}
	for part in pairs(keyframeData.poses) do
		local current = part
		while current ~= "" and not needed[current] do
			needed[current] = true
			current = MeleePoseData.PARENT[current]
		end
	end
	local style = Enum.PoseEasingStyle[keyframeData.easing or "Linear"]
	local direction = Enum.PoseEasingDirection[keyframeData.direction or "In"]
	local created = {}
	local function ensure(part)
		if created[part] then
			return created[part]
		end
		local parentName = MeleePoseData.PARENT[part]
		local parent = if parentName == "" then keyframe else ensure(parentName)
		local poseData = keyframeData.poses[part]
		local pose = Instance.new("Pose")
		pose.Name = part
		pose.CFrame = if poseData then poseCFrame(poseData) else CFrame.identity
		pose.Weight = if poseData then 1 else 0
		pose.EasingStyle = style
		pose.EasingDirection = direction
		pose.Parent = parent
		created[part] = pose
		return pose
	end
	for part in pairs(needed) do
		ensure(part)
	end
	return keyframe
end

local function buildSequence(data)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = data.name
	sequence.Loop = false
	sequence.Priority = Enum.AnimationPriority.Action
	for _, keyframeData in ipairs(data.keyframes) do
		local keyframe = buildKeyframe(keyframeData)
		exportMarkers(function(markerName, timingName)
			if math.abs(data.markers[timingName] - keyframeData.time) <= EPSILON then
				-- KeyframeMarker instance parented to the Keyframe (Keyframe:AddMarker is not used).
				local marker = Instance.new("KeyframeMarker")
				marker.Name = markerName
				marker.Parent = keyframe
			end
		end)
		keyframe.Parent = sequence
	end
	return sequence
end
Builder.buildSequence = buildSequence

-- EDIT mode: validates every animation, then (re)creates ServerStorage.MeleePoseSequences.
function Builder.build()
	local errors = validateAll()
	if #errors > 0 then
		error("[pose builder] validation failed:\n" .. table.concat(errors, "\n"))
	end
	local old = ServerStorage:FindFirstChild(FOLDER_NAME)
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for _, entry in ipairs(allAnimations()) do
		buildSequence(entry.data).Parent = folder
	end
	folder.Parent = ServerStorage
	print("[pose builder] built", #folder:GetChildren(), "sequences in ServerStorage." .. FOLDER_NAME)
	return folder
end

-- Copies the built sequences into rig.AnimSaves (where the Animation Editor lists saved animations).
function Builder.toAnimSaves(rig)
	local folder = ServerStorage:FindFirstChild(FOLDER_NAME) or Builder.build()
	local saves = rig:FindFirstChild("AnimSaves")
	if not saves then
		saves = Instance.new("ObjectValue")
		saves.Name = "AnimSaves"
		saves.Parent = rig
	end
	for _, sequence in ipairs(folder:GetChildren()) do
		local existing = saves:FindFirstChild(sequence.Name)
		if existing then
			existing:Destroy()
		end
		sequence:Clone().Parent = saves
	end
	print("[pose builder] copied sequences into", saves:GetFullName())
end

local function requirePlaytest(what)
	if not (RunService:IsStudio() and RunService:IsRunning()) then
		error("[pose builder] " .. what .. " runs only in a Studio playtest")
	end
end

local function loadTrack(name, rig)
	local entry = findAnimation(name)
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	assert(
		humanoid and humanoid.RigType == Enum.HumanoidRigType.R15,
		"[pose builder] rig needs an R15 Humanoid"
	)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local id = KeyframeSequenceProvider:RegisterKeyframeSequence(buildSequence(entry.data)) -- temporary id
	local animation = Instance.new("Animation")
	animation.AnimationId = tostring(id)
	local track = animator:LoadAnimation(animation)
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = false
	return track, entry
end

-- PLAYTEST: plays one animation on the rig (temporary registration, Studio only). Returns the track.
function Builder.preview(name, rig, speed)
	requirePlaytest("preview")
	local track = loadTrack(name, rig)
	exportMarkers(function(markerName)
		track:GetMarkerReachedSignal(markerName):Connect(function()
			print(string.format("[pose builder] %s marker %s at %.3f", name, markerName, track.TimePosition))
		end)
	end)
	track:Play(0.05, 1, speed or 1)
	return track
end

-- The joint that drives the part: AnimationConstraint (current R15 players; Attachment1 on the part) first,
-- Motor6D (Part1 == part) as fallback. Both expose .Transform.
local function jointFor(rig, partName)
	local part = rig:FindFirstChild(partName)
	if not part then
		return nil
	end
	local motor = nil
	for _, descendant in ipairs(rig:GetDescendants()) do
		if descendant:IsA("AnimationConstraint") then
			local attachment = descendant.Attachment1
			if attachment and attachment.Parent == part then
				return descendant
			end
		elseif descendant:IsA("Motor6D") and descendant.Part1 == part then
			motor = motor or descendant
		end
	end
	return motor
end

-- Joint-local frames that play the role of C0/C1: Motor6D C0/C1, AnimationConstraint attachment CFrames.
local function jointFrames(joint)
	if joint:IsA("AnimationConstraint") then
		local a0, a1 = joint.Attachment0, joint.Attachment1
		return (a0 and a0.CFrame) or CFrame.identity, (a1 and a1.CFrame) or CFrame.identity
	end
	return joint.C0, joint.C1
end

local function rotationAngle(cframe)
	local _, angle = cframe:ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- PLAYTEST: holds the track at each time (speed 0) and prints, per keyed part, the engine's joint
-- Transform next to the LINEAR sampler (equal at keyframe times; between keyframes the engine
-- easing differs). Also reports whether each joint's C0/C1 rotation is identity (assumed by the data).
function Builder.probe(name, rig, times)
	requirePlaytest("probe")
	local track, entry = loadTrack(name, rig)
	local parts = MeleePoseData.partsUsed(entry.data)
	local nonIdentity = 0
	for _, partName in ipairs(parts) do
		local joint = jointFor(rig, partName)
		if not joint then
			warn("[pose builder] no AnimationConstraint/Motor6D drives " .. partName)
		else
			local frame0, frame1 = jointFrames(joint)
			local c0, c1 = rotationAngle(frame0), rotationAngle(frame1)
			if c0 > 0.5 or c1 > 0.5 then
				nonIdentity += 1
				warn(
					string.format(
						"[pose builder] %s C0/C1 rotation %.2f / %.2f deg (data assumes 0)",
						partName,
						c0,
						c1
					)
				)
			end
		end
	end
	print(string.format("[pose builder] C0/C1 identity check: %d joint(s) with rotation", nonIdentity))
	track:Play(0, 1, 0)
	for _, t in ipairs(times or { 0, entry.data.markers.TrailOn, entry.data.markers.Hit }) do
		track.TimePosition = t
		-- Measured: the engine Transform equals the sampler only after >= 6 heartbeats (fade 0).
		for _ = 1, 6 do
			RunService.Heartbeat:Wait()
		end
		local expected = MeleePoseData.sample(entry.data.keyframes, t)
		for _, partName in ipairs(parts) do
			local joint = jointFor(rig, partName)
			if joint then
				local want = poseCFrame(expected[partName])
				local got = joint.Transform
				local angleDiff = rotationAngle(want:Inverse() * got)
				local posDiff = (want.Position - got.Position).Magnitude
				local rx, ry, rz = got:ToEulerAnglesYXZ() -- returns (rx, ry, rz) despite the YXZ name
				print(
					string.format(
						"[pose builder] %s t=%.3f %-14s engine rx=%.1f ry=%.1f rz=%.1f | diff %.2f deg %.3f studs",
						name,
						t,
						partName,
						math.deg(rx),
						math.deg(ry),
						math.deg(rz),
						angleDiff,
						posDiff
					)
				)
			end
		end
	end
	track:Stop(0)
end

-- After the USER published: loads the published sequence and lists its markers and length.
function Builder.checkPublished(assetId)
	local sequence = KeyframeSequenceProvider:GetKeyframeSequenceAsync(assetId)
	local found, length = {}, 0
	for _, keyframe in ipairs(sequence:GetKeyframes()) do
		length = math.max(length, keyframe.Time)
		for _, marker in ipairs(keyframe:GetMarkers()) do
			found[marker.Name] = keyframe.Time
		end
	end
	for _, markerName in ipairs(MeleePoseData.MARKER_ORDER) do
		print(
			string.format("[pose builder] %s marker %s: %s", assetId, markerName, tostring(found[markerName]))
		)
	end
	print(string.format("[pose builder] %s last keyframe %.3f", assetId, length))
	return found, length
end

return Builder
