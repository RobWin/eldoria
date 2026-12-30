--[[
	Shows the overhand spear throw on a character (docs/RANGED-ANIMATION.md, section 15). Presentation only: the server
	decides the throw; nothing here is sent or reported. The pose is the pure module ThrowPoseData, written as ONE layer on
	the character's CharacterJointWriter: upper body only, under the shield arm, block and roll, over the ready stance.

	Not part of MeleeAnimator: a swing ends when its Tool leaves the hand, a thrown spear leaves the hand by succeeding.

	Requiring the module does nothing. ThrowPoseView.new() returns a view:
	  view.start(character, remote?)  the own throw from its first key, then HOLDS at the release until accept() or fade();
	                                  remote: another player's throw, already accepted, blended into the wind-up. Returns
	                                  false when there is no pose: no joints (another body), dead, too many or too far away
	                                  (the client calls accept() when the own SpearShot or an accepting answer arrives)
	  view.accept(character)          the follow-through of a held throw; without a held one it does nothing
	  view.fade(character)            back to the pose below
	  view.stop(character)            at once
	A pose fades by itself behind a shield or a sword guard, under an action lock and when another Tool is taken, and stops on death and when
	the character leaves the world. Losing the spear does not end it. Not run in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local PoseSample = require(Eldoria:WaitForChild("PoseSample"))
local RangedPose = require(Eldoria:WaitForChild("RangedPose"))
local ThrowPoseData = require(Eldoria:WaitForChild("ThrowPoseData"))
local CharacterJointWriter = require(script.Parent:WaitForChild("CharacterJointWriter"))

local LAYER_ORDER = 100 -- the melee swing and the bow; after a refusal a click may swing during the 0.15 s fade
local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir"

local ThrowPoseView = {}

local function toCFrame(pose)
	return CFrame.new(pose.x, pose.y, pose.z)
		* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

local function isLiving(character)
	local humanoid = character.Parent and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function attackLocked(character)
	local lockUntil = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
	return character:GetAttribute(BLOCKING_ATTRIBUTE) == true
		or character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= nil
		or (type(lockUntil) == "number" and Workspace:GetServerTimeNow() < lockUntil)
end

local function cameraDistance(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	local camera = Workspace.CurrentCamera
	return if root and camera then (root.Position - camera.CFrame.Position).Magnitude else math.huge
end

local function jointRequests()
	local requests = {}
	for _, part in ipairs(MovementPose.PARTS) do
		if table.find(ThrowPoseData.PARTS, part.key) then
			table.insert(
				requests,
				{ key = part.key, part = part.key, joint = part.joint, optional = part.key == "Head" }
			)
		end
	end
	return requests
end

function ThrowPoseView.new()
	local markers = ThrowPoseData.markers()
	local running = {} -- [character] = run
	local view = {}

	function view.stop(character)
		local run = running[character]
		if run then
			running[character] = nil
			run.connection:Disconnect()
			run.writer:removeLayer(run.layer)
		end
	end

	-- Fades out the pose shown now. A pose that was never drawn is only removed.
	function view.fade(character)
		local run = running[character]
		if not run or run.fadedAt then
			return
		end
		if next(run.shown) == nil then
			view.stop(character)
			return
		end
		run.from = table.clone(run.shown)
		run.fadedAt = os.clock()
	end

	function view.accept(character)
		local run = running[character]
		if run and run.held and not run.fadedAt then
			run.held = false
			-- The follow-through starts now, however long the answer took.
			run.startedAt = math.max(run.startedAt, os.clock() - markers.Release)
		end
	end

	-- Every frame before the joints are written: ends, and the samples of this frame.
	local function step(character, run)
		if not isLiving(character) then
			view.stop(character)
			return
		end
		local tool = character:FindFirstChildOfClass("Tool")
		if
			attackLocked(character)
			or (tool and tool ~= run.tool)
			or (run.remote and not RangedPose.allowsRemote(0, cameraDistance(character)))
		then
			view.fade(character)
			if running[character] ~= run then
				return
			end
		end
		local now = os.clock()
		local samples
		if run.fadedAt then
			run.weight = 1 - (now - run.fadedAt) / ThrowPoseData.FADE_OUT
			samples = {}
			for part, pose in pairs(run.from) do
				table.insert(samples, PoseSample.make(part, pose, pose, 0))
			end
		else
			local elapsed = now - run.startedAt
			if run.held then
				elapsed = math.min(elapsed, markers.Release)
			end
			local shownFor = now - run.shownAt
			if run.from then
				samples = ThrowPoseData.blended(elapsed, run.from, shownFor)
			else
				samples = ThrowPoseData.sample(elapsed)
				-- The own throw starts at its neutral key, which is the pose below; another player's starts at the wind-up.
				run.weight = if run.remote then math.clamp(shownFor / ThrowPoseData.BLEND, 0, 1) else 1
			end
			if elapsed >= markers.End then
				view.stop(character)
				return
			end
		end
		if run.weight <= 0 and run.fadedAt then
			view.stop(character)
			return
		end
		table.clear(run.samples)
		for _, sample in ipairs(samples) do
			run.samples[sample.part] = sample
		end
	end

	local function mayShowRemote(character)
		local active = 0
		for other, run in pairs(running) do
			if run.remote and other ~= character then
				active += 1
			end
		end
		return RangedPose.allowsRemote(active, cameraDistance(character))
	end

	function view.start(character, remote)
		if
			not isLiving(character)
			or attackLocked(character)
			or (remote and not mayShowRemote(character))
		then
			return false
		end
		local writer = CharacterJointWriter.forCharacter(character)
		local joints = writer:resolve(jointRequests())
		if not joints then
			return false
		end
		-- A pose still shown (the fade of the last throw) is the start of the blend.
		local previous = running[character]
		local from = if previous and next(previous.shown) then table.clone(previous.shown) else nil
		view.stop(character)
		local now = os.clock()
		local run = {
			writer = writer,
			remote = remote == true,
			held = not remote, -- waits at the release for accept()
			tool = character:FindFirstChildOfClass("Tool"),
			startedAt = if remote then now - markers.Windup else now,
			shownAt = now,
			fadedAt = nil,
			from = from, -- [part] = pose shown when this phase began
			weight = 1,
			samples = {}, -- [part] = sample of this frame
			shown = {}, -- [part] = pose this layer gave last
		}
		run.layer = writer:addLayer({
			order = LAYER_ORDER,
			tag = "throw",
			joints = joints,
			step = function()
				step(character, run)
			end,
			skip = function(part)
				return run.samples[part] == nil
			end,
			apply = function(part, below)
				local under = PoseSample.fromComponents(below:GetComponents())
				local shown = RangedPose.resolve(run.samples[part], run.weight, under)
				run.shown[part] = shown
				return toCFrame(shown)
			end,
		})
		if not run.layer then
			return false
		end
		running[character] = run
		run.connection = character.AncestryChanged:Connect(function()
			if character.Parent == nil then
				view.stop(character)
			end
		end)
		return true
	end

	return view
end

return ThrowPoseView
