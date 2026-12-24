--[[
	Eldoria – dodge input and local dash (Movement 2b client slice, intent and presentation only).
	Press V (or the gamepad ButtonB) to ask the server to dodge: the payload-free DodgeIntent remote
	(SurvivorCoreRemotes folder, created by the server's vendor Movement) is fired with NO argument.
	The server decides cost, cooldown and i-frames. The dash is NOT started by the key press but by the
	server confirmation: the character attribute EldoriaDodgeSeq rises by one per ACCEPTED dodge and
	EldoriaDodgeUntil holds the end time (workspace:GetServerTimeNow()) and EldoriaDodgeDuration the
	configured dash length. The dash length is latency independent: the full published duration (capped)
	is used when the confirmation is fresh (within 0.5 s of Until), else the dash is skipped. Then a short LinearVelocity
	(Plane mode: X/Z only, Y stays free for gravity, finite MaxForce) moves the character along the
	move direction (backward from the look direction without input). No speed property writes, one dash at a
	time, everything is cleaned up on Died, respawn and character removal.
	Known gaps: dodging with a panel open is allowed (no shared panel state exists); the server does not
	verify the dash displacement; i-frames end at server T+0.35 while a latency-shifted dash ends at about
	T+2L+0.25, so i-frame coverage of the dash degrades beyond ~50 ms one-way latency (KNOWN GAP). Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DodgeDash = require(Eldoria:WaitForChild("DodgeDash"))

local player = Players.LocalPlayer

local DODGE_KEYS = {
	[Enum.KeyCode.V] = true,
	[Enum.KeyCode.ButtonB] = true,
}
local SEQ_ATTRIBUTE = "EldoriaDodgeSeq"
local UNTIL_ATTRIBUTE = "EldoriaDodgeUntil"
local DURATION_ATTRIBUTE = "EldoriaDodgeDuration"
local FORCE_PER_MASS = 1000

-- ========================= Dodge intent =========================

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local dodgeRemote = remotes and remotes:WaitForChild("DodgeIntent", 30)
if not (dodgeRemote and dodgeRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] DodgeIntent remote not found – dodging is unavailable.")
	dodgeRemote = nil
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not DODGE_KEYS[input.KeyCode] then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if dodgeRemote then
		dodgeRemote:FireServer()
	end
end)

-- ========================= Local dash =========================

-- All dash state is scoped to one character session, so a stale character's cleanup can never stop
-- the current dash or disconnect the current character's handlers.
type Session = {
	character: Model,
	connections: { RBXScriptConnection },
	dashVelocity: LinearVelocity?,
	dashTask: thread?,
}

local current: Session? = nil

local function stopDash(session: Session)
	if session.dashTask then
		task.cancel(session.dashTask)
		session.dashTask = nil
	end
	if session.dashVelocity then
		session.dashVelocity:Destroy()
		session.dashVelocity = nil
	end
end

local function cleanup(session: Session)
	stopDash(session)
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end
	table.clear(session.connections)
	if current == session then
		current = nil
	end
end

local function startDash(session: Session, humanoid: Humanoid, root: BasePart)
	local character = session.character
	-- The published duration is latency independent; the Until time only gates stale/replayed confirmations.
	local duration = DodgeDash.dashDuration(
		character:GetAttribute(UNTIL_ATTRIBUTE),
		workspace:GetServerTimeNow(),
		character:GetAttribute(DURATION_ATTRIBUTE),
		DodgeDash.DEFAULTS.maxDuration,
		DodgeDash.DEFAULTS.staleWindow
	)
	if duration <= 0 or humanoid.Health <= 0 then
		return
	end
	local attachment = root:FindFirstChild("RootAttachment")
	if not (attachment and attachment:IsA("Attachment")) then
		return
	end

	local move = humanoid.MoveDirection
	local look = root.CFrame.LookVector
	local direction = DodgeDash.dashDirection({ x = move.X, z = move.Z }, { x = look.X, z = look.Z })
	local speed = DodgeDash.DEFAULTS.speed

	stopDash(session) -- a newer accepted dodge replaces the old dash
	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "EldoriaDodgeDash"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	velocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	velocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	velocity.PlaneVelocity = Vector2.new(direction.x * speed, direction.z * speed)
	velocity.ForceLimitsEnabled = true
	velocity.MaxForce = math.max(root.AssemblyMass, 1) * FORCE_PER_MASS
	velocity.Parent = root
	session.dashVelocity = velocity
	session.dashTask = task.delay(duration, function()
		session.dashTask = nil
		stopDash(session)
	end)
end

local function onCharacter(character: Model)
	if current and current.character == character then
		return -- double call for the same model
	end
	if current then
		cleanup(current)
	end
	local session: Session = { character = character, connections = {}, dashVelocity = nil, dashTask = nil }
	current = session

	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if current ~= session or player.Character ~= character then
		cleanup(session) -- superseded or removed while waiting
		return
	end
	if not (humanoid and humanoid:IsA("Humanoid") and root and root:IsA("BasePart")) then
		cleanup(session)
		return
	end

	-- Record the current sequence so the first replication never triggers a dash.
	local lastSeq = character:GetAttribute(SEQ_ATTRIBUTE)
	if type(lastSeq) ~= "number" then
		lastSeq = 0
	end
	table.insert(
		session.connections,
		character:GetAttributeChangedSignal(SEQ_ATTRIBUTE):Connect(function()
			local seq = character:GetAttribute(SEQ_ATTRIBUTE)
			if type(seq) ~= "number" or seq ~= seq then
				return
			end
			if seq > lastSeq then
				lastSeq = seq
				startDash(session, humanoid, root)
			else
				lastSeq = seq -- server reset (respawn or leave)
			end
		end)
	)
	table.insert(
		session.connections,
		humanoid.Died:Connect(function()
			stopDash(session)
		end)
	)
	table.insert(
		session.connections,
		character.AncestryChanged:Connect(function(_, parent)
			if parent == nil then
				cleanup(session)
			end
		end)
	)
end

player.CharacterAdded:Connect(onCharacter)
player.CharacterRemoving:Connect(function(character)
	if current and current.character == character then
		cleanup(current)
	end
end)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
