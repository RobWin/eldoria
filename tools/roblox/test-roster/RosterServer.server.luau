--!strict
-- Test place only: lets a player walk around as one of the roster presets.
-- Studio: Script ServerScriptService.RosterServer. The client sends a preset id and nothing else; the server decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local shared_ = ReplicatedStorage:WaitForChild("RosterTest")
local RosterRules = require(shared_:WaitForChild("RosterRules")) :: any
local manifest = require(shared_:WaitForChild("RosterManifest")) :: any
local roster = ServerStorage:WaitForChild("Roster")

local MARK = "RosterPreset" -- attribute on a swapped character; the default character has none
local SPAWN_TIMEOUT = 10
local FALL_CLEARANCE = 0.1

type Session = { gate: any, preset: string?, busy: boolean, connections: { RBXScriptConnection } }
local sessions: { [Player]: Session } = {}

local remote = Instance.new("RemoteEvent")
remote.Name = "RosterSelect"
remote.Parent = shared_

local allowed = RosterRules.whitelist(manifest, function(id: string): boolean
	return roster:FindFirstChild(id) ~= nil
end)

-- Animate and Health of a default character. The engine only adds them to characters it spawns itself.
local defaultScripts: { Instance } = {}
local function rememberScripts(character: Model): boolean
	local animate, health = character:FindFirstChild("Animate"), character:FindFirstChild("Health")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not animate or not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return false
	end
	defaultScripts = { animate:Clone() }
	if health then
		table.insert(defaultScripts, health:Clone())
	end
	return true
end

local function ensureScripts(character: Model)
	if #defaultScripts > 0 or rememberScripts(character) then
		return
	end
	local model = Players:CreateHumanoidModelFromDescriptionAsync(
		Instance.new("HumanoidDescription"),
		Enum.HumanoidRigType.R15
	)
	if not rememberScripts(model) then
		warn("RosterServer: no default Animate script found, characters will not animate")
	end
	model:Destroy()
end

-- Replaces the living character with the preset, feet at the same height. Returns why it did not.
local function swap(player: Player, id: string): string?
	local old = player.Character
	local oldRoot = old and old:FindFirstChild("HumanoidRootPart") :: BasePart?
	local oldHumanoid = old and old:FindFirstChildOfClass("Humanoid")
	if
		not old
		or not oldRoot
		or not oldHumanoid
		or oldHumanoid.Health <= 0
		or not old:IsDescendantOf(workspace)
	then
		return "no living character"
	end
	ensureScripts(old)
	-- ensureScripts may yield: the player can be gone, dead or respawned by now
	if not player:IsDescendantOf(Players) or player.Character ~= old or oldHumanoid.Health <= 0 then
		return "character changed"
	end

	local new = (roster:FindFirstChild(id) :: Model):Clone()
	local humanoid = new:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = new.PrimaryPart :: BasePart
	local position = oldRoot.Position
	local feet = position.Y - oldRoot.Size.Y / 2 - oldHumanoid.HipHeight
	local look = oldRoot.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
	local target =
		Vector3.new(position.X, feet + humanoid.HipHeight + root.Size.Y / 2 + FALL_CLEARANCE, position.Z)
	new.Name = player.Name
	new:SetAttribute(MARK, id)
	new:PivotTo(CFrame.lookAt(target, target + flat))
	for _, item in defaultScripts do
		item:Clone().Parent = new
	end
	player.Character = new
	new.Parent = workspace
	if old.Parent then
		old:Destroy()
	end
	root:SetNetworkOwner(player)
	return nil
end

local function trySwap(player: Player, session: Session, id: string): string?
	if session.busy then
		return "busy"
	end
	session.busy = true
	local ok, result = pcall(swap, player, id)
	session.busy = false
	if not ok then
		warn(`RosterServer: {id}: {result}`)
		return "error"
	end
	return result
end

-- The engine places a default character after CharacterAdded; the preset goes on once it stands in the world.
local function onDefaultCharacter(player: Player, session: Session, character: Model)
	local deadline = os.clock() + SPAWN_TIMEOUT
	while not (character:IsDescendantOf(workspace) and character:FindFirstChild("HumanoidRootPart")) do
		if os.clock() > deadline or player.Character ~= character then
			return
		end
		task.wait()
	end
	task.wait(0.2)
	local preset = session.preset
	if preset and sessions[player] == session and player.Character == character then
		trySwap(player, session, preset)
	end
end

local function watchDeath(player: Player, session: Session, character: Model)
	local humanoid = character:WaitForChild("Humanoid", SPAWN_TIMEOUT) :: Humanoid?
	if not humanoid then
		return
	end
	humanoid.Died:Once(function()
		-- The engine may respawn by itself; load a character only if it has not.
		task.wait(Players.RespawnTime + 1)
		if sessions[player] == session and player.Character == character then
			player:LoadCharacterAsync()
		end
	end)
end

local function onPlayer(player: Player)
	if sessions[player] then
		return
	end
	local session: Session = { gate = RosterRules.newGate(), preset = nil, busy = false, connections = {} }
	sessions[player] = session
	local function onCharacter(character: Model)
		if character:GetAttribute(MARK) then
			watchDeath(player, session, character)
		else
			onDefaultCharacter(player, session, character)
		end
	end
	table.insert(session.connections, player.CharacterAdded:Connect(onCharacter))
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end

remote.OnServerEvent:Connect(function(player: Player, raw: any)
	local session = sessions[player]
	if not session then
		return
	end
	local id, reason = RosterRules.check(session.gate, allowed, raw, os.clock())
	if id then
		reason = trySwap(player, session, id)
		if reason == nil then
			session.preset = id
		end
	end
	if sessions[player] == session then
		remote:FireClient(player, session.preset, reason)
	end
end)

Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(player: Player)
	local session = sessions[player]
	sessions[player] = nil
	if session then
		for _, connection in session.connections do
			connection:Disconnect()
		end
	end
	local character = player.Character
	if character and character:GetAttribute(MARK) then
		character:Destroy()
	end
end)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayer, player)
end
