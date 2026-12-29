--!strict
--[[
	Combat arena, server side (docs/COMBAT-ARENA.md). Studio-only test place, never published: it does nothing unless
	Studio, ServerStorage.EldoriaArena == true and an unsaved place (PlaceId 0, GameId 0). The client sends only an id;
	the id is checked against the allowlists of ArenaRules, then the existing bridges do the work:
	  race   -> ServerStorage.EldoriaSetRace (the persistence path), only while EldoriaLoadState is "Ready"
	  enemy  -> ServerStorage.EldoriaTestSpawnEnemy (the Studio spawner of EldoriaServer)
	Runtime UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local ArenaRules = require(ReplicatedStorage:WaitForChild("EldoriaArenaShared"):WaitForChild("ArenaRules"))
local LoadReadiness = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("LoadReadiness"))

if
	not ArenaRules.isActive(
		RunService:IsStudio(),
		ServerStorage:GetAttribute(ArenaRules.ATTRIBUTE),
		game.PlaceId,
		game.GameId
	)
then
	return
end

-- Created by scripts/build-arena.luau (the production code counts every RemoteEvent it creates).
local function remote(name: string): RemoteEvent
	return ReplicatedStorage:WaitForChild(name, 10) :: RemoteEvent
end

local raceRemote = remote(ArenaRules.REMOTE_RACE)
local enemyRemote = remote(ArenaRules.REMOTE_ENEMY)
local lastRequest: { [Player]: number } = {}

local function tell(player: Player, text: string, color: string)
	local remotes = ReplicatedStorage:FindFirstChild("Eldoria")
		and ReplicatedStorage.Eldoria:FindFirstChild("Remotes")
	local notify = remotes and remotes:FindFirstChild("Notify")
	if notify and notify:IsA("RemoteEvent") then
		notify:FireClient(player, text, color)
	end
end

local function accepted(player: Player): boolean
	local now = os.clock()
	if not ArenaRules.allowed(lastRequest[player], now) then
		return false
	end
	lastRequest[player] = now
	return true
end

raceRemote.OnServerEvent:Connect(function(player: Player, raceId: any)
	if not ArenaRules.isRace(raceId) or not accepted(player) then
		return
	end
	if not LoadReadiness.isReady(player:GetAttribute(LoadReadiness.ATTRIBUTE)) then
		tell(player, "Arena: the profile is not loaded yet, try again in a moment", "yellow")
		return
	end
	local setRace = ServerStorage:FindFirstChild("EldoriaSetRace")
	if not (setRace and setRace:IsA("BindableEvent")) then
		tell(player, "Arena: the race system is not ready", "red")
		return
	end
	-- The same flag a saved race sets: the race selection screen then never opens (LoadReadiness.raceSelector).
	player:SetAttribute("HasSavedRace", true)
	setRace:Fire(player, raceId)
end)

enemyRemote.OnServerEvent:Connect(function(player: Player, action: any)
	if not ArenaRules.isEnemyAction(action) or not accepted(player) then
		return
	end
	local spawner = ServerStorage:FindFirstChild("EldoriaTestSpawnEnemy")
	if not (spawner and spawner:IsA("BindableFunction")) then
		tell(player, "Arena: the enemy spawner is not ready", "red")
		return
	end
	local ok, err = pcall(function()
		spawner:Invoke(player, action)
	end)
	if not ok then
		warn("[EldoriaArena] spawn failed: " .. tostring(err))
	end
end)

Players.PlayerRemoving:Connect(function(player)
	lastRequest[player] = nil
end)
