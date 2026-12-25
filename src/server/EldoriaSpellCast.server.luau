--[[
	Eldoria - Studio-only spell cast preview, server side (docs/CASTING-ANIMATION.md, "Cast preview").
	Checks a cast intent and tells the nearby players to show it. VISUAL ONLY: no damage, mana, item use or real cooldown;
	real spells need the ability model (ADR-0009, FR-022, BB-034). The rules are in SpellCastRules.
	The guard below must stay ahead of every side effect: a live server stops here and has no remotes.
]]
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local SpellCastConfig = require(Eldoria:WaitForChild("SpellCastConfig"))
if not SpellCastConfig.isEnabled(RunService:IsStudio()) then
	return
end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CooldownGate = require(Eldoria:WaitForChild("CooldownGate"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local SpellCastRules = require(Eldoria:WaitForChild("SpellCastRules"))
local SurvivorCorePort = require(script.Parent.EldoriaSurvivorCorePort)

local gate = CooldownGate.new(SpellCastRules.MIN_INTERVAL)
local random = Random.new()

local folder = Instance.new("Folder")
folder.Name = SpellCastRules.FOLDER
local castRemote = Instance.new("RemoteEvent")
castRemote.Name = SpellCastRules.CAST_REMOTE
castRemote.Parent = folder
local shownRemote = Instance.new("RemoteEvent")
shownRemote.Name = SpellCastRules.SHOWN_REMOTE
shownRemote.Parent = folder

local function rootPosition(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root and root.Position
end

-- Everything the rules need, read from the server's own state; only spellId and aim come from the client.
local function factsOf(player, spellId, aim)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local tool = character and character:FindFirstChildOfClass("Tool")
	return {
		spellId = spellId,
		aim = aim,
		origin = rootPosition(player),
		alive = humanoid ~= nil and humanoid.Health > 0,
		loaded = LoadReadiness.isReady(player:GetAttribute(LoadReadiness.ATTRIBUTE)),
		itemId = tool and tool:GetAttribute("_ItemId"),
		blocking = character and character:GetAttribute("EldoriaBlocking"),
		lockUntil = character and character:GetAttribute("EldoriaActionLockUntil"),
		serverTime = Workspace:GetServerTimeNow(),
	}
end

-- A refusal is silent: the client shows a cast only when it is broadcast.
castRemote.OnServerEvent:Connect(function(player, spellId, aim)
	local facts = factsOf(player, spellId, aim)
	if SpellCastRules.refusal(facts) or not CooldownGate.tryAcquire(gate, player, os.clock()) then
		return
	end
	local message = {
		userId = player.UserId,
		spellId = spellId,
		aim = aim,
		seed = random:NextInteger(1, SpellCastRules.MAX_SEED),
	}
	local candidates = {}
	for _, other in ipairs(Players:GetPlayers()) do
		table.insert(candidates, { player = other, position = rootPosition(other) })
	end
	for _, other in ipairs(SurvivorCorePort.shotRecipients(candidates, { facts.origin, aim }, player)) do
		shownRemote:FireClient(other, message)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	CooldownGate.forget(gate, player)
end)

folder.Parent = ReplicatedStorage -- last: a client that sees the folder finds both remotes
