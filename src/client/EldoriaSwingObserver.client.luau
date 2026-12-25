--[[
	Eldoria - visible melee swings of OTHER players (client presentation only).
	Joint Transforms do not replicate, so the server counts every accepted swing in the character attribute
	EldoriaSwingSeq (SurvivorCore Combat) and each client plays the procedural swing itself on that character.
	Nothing is sent and no gameplay value is changed. The own character is skipped: EldoriaCombat animates it.

	Directional melee prototype (docs/DIRECTIONAL-MELEE.md): the attribute EldoriaDirSwing starts the wind-up at the server
	time that already passed and ends it when the server cancelled the swing. Without the prototype it is never set.

	Which swing is shown is decided by shared/Eldoria/SwingObserver; the pose is the one MeleeAnimator writes through
	the character's shared CharacterJointWriter. Authored animation tracks replicate by themselves and are not played.
	A swing ends like the owner's: Tool gone, shield up, action lock, death (checked every frame by MeleeAnimator).
	Not verified in Studio. See docs/MELEE-ANIMATION.md (Replication).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local DirectionalSwing = require(Eldoria:WaitForChild("DirectionalSwing"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local SwingObserver = require(Eldoria:WaitForChild("SwingObserver"))
local animatorModule = script.Parent:WaitForChild("MeleeAnimator", 10)
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
if not animatorModule or not writerModule then
	warn("[Eldoria] MeleeAnimator or CharacterJointWriter not found; swings of other players are not shown")
	return
end
local MeleeAnimator = require(animatorModule)
local CharacterJointWriter = require(writerModule)

local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir"

local sessions = setmetatable({}, { __mode = "k" }) -- [character] = { state, directional, animator, connections }
local playerConnections = {} -- [player] = { RBXScriptConnection }
local characterOf = {} -- [player] = character with a session

local function noop() end

local function attackLocked(character)
	local lockUntil = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
	return character:GetAttribute(BLOCKING_ATTRIBUTE) == true
		or character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= nil
		or (type(lockUntil) == "number" and Workspace:GetServerTimeNow() < lockUntil)
end

-- MoveDirection of a remote Humanoid is not dependable; the root velocity is (as in EldoriaMovementPose).
local function isMoving(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return false
	end
	local velocity = root.AssemblyLinearVelocity
	local move = MovementPose.remoteMove(velocity.X, velocity.Z)
	return move.x ~= 0 or move.z ~= 0
end

local function visible(character)
	local camera = Workspace.CurrentCamera
	local root = character:FindFirstChild("HumanoidRootPart")
	return camera ~= nil
		and root ~= nil
		and SwingObserver.inRange((root.Position - camera.CFrame.Position).Magnitude)
end

local function canShow(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return character.Parent ~= nil
		and humanoid ~= nil
		and humanoid.Health > 0
		and not attackLocked(character)
		and visible(character)
end

local function onSwing(character, session)
	if not SwingObserver.observe(session.state, character:GetAttribute(SwingObserver.SEQ_ATTRIBUTE)) then
		return
	end
	local tool = character:FindFirstChildOfClass("Tool")
	local itemId = tool and tool:GetAttribute("_ItemId")
	local weaponType = SwingObserver.weaponType(itemId, itemId and ItemData.Get(itemId))
	if not weaponType then
		return
	end
	local step = SwingObserver.nextStep(session.state, weaponType, os.clock())
	if not step or not SwingObserver.isProcedural(weaponType, step) or not canShow(character) then
		return
	end
	-- The writer is asked for per swing: streaming out destroys it and a returning character gets a new one.
	session.animator:playRemote(tool, weaponType, step, CharacterJointWriter.forCharacter(character))
end

local function onDirectionalSwing(character, session)
	local now = Workspace:GetServerTimeNow()
	local event, swing =
		DirectionalSwing.observe(session.directional, character:GetAttribute(DirectionalSwing.ATTRIBUTE), now)
	if event == "cancel" then
		session.animator:cancelDirectional()
	end
	if event ~= "start" then
		return
	end
	local tool = character:FindFirstChildOfClass("Tool")
	local itemId = tool and tool:GetAttribute("_ItemId")
	if
		not DirectionalMeleeRules.isOneHandedSword(itemId and ItemData.Get(itemId)) or not canShow(character)
	then
		return
	end
	session.animator:playDirectional(
		tool,
		swing.direction,
		math.max(now - swing.startTime, 0),
		swing.windup,
		CharacterJointWriter.forCharacter(character)
	)
end

local function endSession(player)
	local character = characterOf[player]
	characterOf[player] = nil
	local session = character and sessions[character]
	if not session then
		return
	end
	sessions[character] = nil
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end
	session.animator:destroy()
end

local function onCharacter(player, character)
	if characterOf[player] == character then
		return
	end
	endSession(player)
	local animator = MeleeAnimator.new(character, noop, noop, nil, {
		report = noop,
		isMoving = function()
			return isMoving(character)
		end,
	})
	local session = {
		state = SwingObserver.newState(character:GetAttribute(SwingObserver.SEQ_ATTRIBUTE)),
		directional = DirectionalSwing.newState(character:GetAttribute(DirectionalSwing.ATTRIBUTE)),
		animator = animator,
		connections = {},
	}
	sessions[character] = session
	characterOf[player] = character
	local function cancelWhenLocked()
		if attackLocked(character) then
			animator:cancel()
		end
	end
	session.connections = {
		character:GetAttributeChangedSignal(SwingObserver.SEQ_ATTRIBUTE):Connect(function()
			onSwing(character, session)
		end),
		character:GetAttributeChangedSignal(DirectionalSwing.ATTRIBUTE):Connect(function()
			onDirectionalSwing(character, session)
		end),
		character:GetAttributeChangedSignal(ACTION_LOCK_ATTRIBUTE):Connect(cancelWhenLocked),
		character:GetAttributeChangedSignal(BLOCKING_ATTRIBUTE):Connect(cancelWhenLocked),
		character:GetAttributeChangedSignal(GUARD_DIRECTION_ATTRIBUTE):Connect(cancelWhenLocked),
		character.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				animator:cancel()
			end
		end),
		character.AncestryChanged:Connect(function()
			if character.Parent == nil then
				animator:cancel() -- streamed out; the session stays until the character is removed
			end
		end),
	}
end

local function onPlayer(player)
	if player == Players.LocalPlayer or playerConnections[player] then
		return
	end
	playerConnections[player] = {
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end),
		player.CharacterRemoving:Connect(function(character)
			if characterOf[player] == character then
				endSession(player)
			end
		end),
	}
	if player.Character then
		onCharacter(player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(player)
	for _, connection in ipairs(playerConnections[player] or {}) do
		connection:Disconnect()
	end
	playerConnections[player] = nil
	endSession(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
