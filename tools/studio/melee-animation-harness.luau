--[[
	Eldoria - Studio-only placeholder melee animation harness. NOT part of the shipped game:
	it is outside default.project.json and tests.project.json. Do not upload; no publishing.

	Usage (disposable test place, Studio playtest only): paste into a LocalScript under
	StarterPlayer.StarterPlayerScripts, play, equip a sword or the Stone Axe, click. It builds a crude R15
	KeyframeSequence per weapon type (3 poses and a 'Hit' KeyframeMarker), registers it with
	KeyframeSequenceProvider:RegisterKeyframeSequence and injects the returned id into the
	MeleeAnimations table for the current client session only. Nothing persists.

	Placeholder poses only; real animations are authored in the Animation Editor / Moon Animator and
	uploaded to the test place with explicit approval (docs/MELEE-ANIMATION.md).
	Verified only with placeholder animations against a fake server in a disposable place on 2026-12-20;
	see docs/MELEE-ANIMATION.md. AnimationClipProvider:RegisterAnimationClip may supersede the API.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)

local function pose(name, cframe, parent)
	local p = Instance.new("Pose")
	p.Name = name
	p.CFrame = cframe
	p.Weight = 1
	p.Parent = parent
	return p
end

-- One R15 keyframe: UpperTorso twist plus RightUpperArm swing (radians).
local function addKeyframe(sequence, time, twist, armPitch, armYaw)
	local keyframe = Instance.new("Keyframe")
	keyframe.Time = time
	keyframe.Parent = sequence
	local root = pose("HumanoidRootPart", CFrame.new(), keyframe)
	local lower = pose("LowerTorso", CFrame.new(), root)
	local upper = pose("UpperTorso", CFrame.Angles(0, twist, 0), lower)
	pose("RightUpperArm", CFrame.Angles(armPitch, armYaw, 0), upper)
	return keyframe
end

local function newMarker(name)
	local marker = Instance.new("KeyframeMarker")
	marker.Name = name
	return marker
end

local function buildSequence(name, length, windup, strike, twistSign)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = name
	sequence.Loop = false
	sequence.Priority = Enum.AnimationPriority.Action
	addKeyframe(sequence, 0, 0, 0, 0)
	addKeyframe(sequence, windup, -0.5 * twistSign, math.rad(-150), math.rad(20))
	local hit = addKeyframe(sequence, strike, 0.6 * twistSign, math.rad(-40), math.rad(-30))
	hit:AddMarker(newMarker("Hit"))
	local last = addKeyframe(sequence, length, 0, 0, 0)
	last:AddMarker(newMarker("End"))
	return sequence
end

local function register(sequence)
	local ok, id = pcall(function()
		return KeyframeSequenceProvider:RegisterKeyframeSequence(sequence)
	end)
	if not ok then
		warn("[melee harness] RegisterKeyframeSequence failed: " .. tostring(id))
		return nil
	end
	return tostring(id)
end

-- weaponType -> list of (length, windup, strike, twistSign) per combo step.
local plan = {
	sword = { { 0.5, 0.1, 0.2, 1 }, { 0.5, 0.1, 0.2, -1 }, { 0.55, 0.12, 0.25, 1 } },
	axe = { { 0.55, 0.12, 0.25, 1 }, { 0.55, 0.12, 0.25, -1 } },
}

for weaponType, steps in pairs(plan) do
	for index, spec in ipairs(steps) do
		local id = register(buildSequence(weaponType .. "Swing" .. index, spec[1], spec[2], spec[3], spec[4]))
		local step = MeleeAnimations.weapons[weaponType].steps[index]
		if id and step then
			step.animationId = id -- read per swing by MeleeAnimations.getConfig
			print("[melee harness] injected", weaponType, index, id)
		end
	end
end
