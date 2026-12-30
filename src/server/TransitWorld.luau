--!strict
-- Roblox wiring of Transit (ADR 0024): MemoryStore hash map, TeleportService and player events. One
-- instance per server, created by the first get() and shared by EldoriaPersistence (arrival), the
-- stash owner of the place (EldoriaSettlement or ExpeditionWorld) and HubGates. Hub and realm only.
-- MemoryStore is temporary by design: nothing here is a save, and no DataStore is used.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TeleportService = game:GetService("TeleportService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EquipmentCore = require(Eldoria:WaitForChild("EquipmentCore"))
local ItemData = require(Eldoria:WaitForChild("ItemData")) :: any
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local LookData = require(Eldoria:WaitForChild("LookData")) :: any
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local RaceData = require(Eldoria:WaitForChild("RaceData")) :: any
local ShieldDefs = require(Eldoria:WaitForChild("ShieldDefs"))
local StudioTestSave = require(script.Parent.StudioTestSave)
local Transit = require(script.Parent.Transit)
local TransitRecord = require(script.Parent.TransitRecord)
local TravelRules = require(script.Parent.TravelRules)

local MAP_NAME = "EldoriaTransit_v1"

local TransitWorld = {}

local instance: any = nil

local function nonceOf(data: any): string?
	local nonce = if type(data) == "table" then data.nonce else nil
	return if TransitRecord.isNonce(nonce) then nonce else nil
end

-- The nonce a player joined with. The client can forge it, so it only selects a record; it proves nothing.
function TransitWorld.joinNonce(player: Player): string?
	local ok, joinData = pcall(player.GetJoinData, player)
	return if ok and type(joinData) == "table" then nonceOf((joinData :: any).TeleportData) else nil
end

-- Must not yield before `instance` is set.
function TransitWorld.get(): any
	if instance ~= nil then
		return instance
	end
	instance = Transit.new({
		store = {
			update = function(key: string, transform: (any) -> any, ttlSeconds: number): any
				local map = MemoryStoreService:GetHashMap(MAP_NAME)
				return map:UpdateAsync(key, transform, ttlSeconds)
			end,
		},
		teleport = {
			send = function(player: Player, placeId: number, reserve: boolean, nonce: string)
				local options = Instance.new("TeleportOptions")
				options.ShouldReserveServer = reserve
				options:SetTeleportData({ nonce = nonce })
				TeleportService:TeleportAsync(placeId, { player }, options)
			end,
		},
		-- The Studio test save restores the hub itself; a second source would double the content.
		adopts = function(): boolean
			local role = PlaceConfig.role(game.PlaceId, game.GameId)
			return role == "hub" and not StudioTestSave.isActive(RunService:IsStudio(), role)
		end,
		clock = function(): number
			return DateTime.now().UnixTimestampMillis / 1000
		end,
		delay = function(seconds: number, fn: () -> ()): () -> ()
			local thread = task.delay(seconds, fn)
			return function()
				pcall(task.cancel, thread)
			end
		end,
		spawn = task.spawn,
		sleep = task.wait,
		newId = function(): string
			return HttpService:GenerateGUID(false)
		end,
		serverId = game.JobId,
		placeId = game.PlaceId,
		userId = function(player: Player): number
			return player.UserId
		end,
		isPresent = function(player: Player): boolean
			return player.Parent == Players
		end,
		canTeleport = function(player: Player): boolean
			local isHub = PlaceConfig.role(game.PlaceId, game.GameId) == "hub"
			return TravelRules.canTeleport(RunService:IsStudio(), isHub, TransitWorld.joinNonce(player))
		end,
		isStudio = function(): boolean
			return RunService:IsStudio()
		end,
		isKnownItem = function(itemId: string): boolean
			return ItemData.Get(itemId) ~= nil
		end,
		fitsSlot = function(itemId: string, slot: string): boolean
			local entry = { instanceId = "hint", itemId = itemId }
			return (EquipmentCore.canEquip(EquipmentCore.new(), ItemData.Items, entry, slot))
		end,
		isShield = function(itemId: string): boolean
			return ShieldDefs.byId[itemId] ~= nil
		end,
		isValidRace = function(race: string): boolean
			return RaceData.Get(race) ~= nil
		end,
		getRace = TransitWorld.raceOf,
		getLook = TransitWorld.lookOf,
		applyLook = TransitWorld.applyLook,
		setArrivalPending = function(player: Player, pending: boolean)
			player:SetAttribute(LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE, pending)
		end,
		applyRace = TransitWorld.applyRace,
		notify = function(player: Player, message: any, color: string)
			if player.Parent == Players then
				(Eldoria :: any).Remotes.Notify:FireClient(player, message, color)
			end
		end,
		warn = function(text: string)
			warn("[Eldoria] transit: " .. text)
		end,
	})
	TeleportService.TeleportInitFailed:Connect(function(player, result, message, _placeId, options)
		local ok, data = pcall(function(): any
			return (options :: any):GetTeleportData()
		end)
		instance.teleportFailed(
			player,
			if ok then nonceOf(data) else nil,
			tostring(result) .. " " .. tostring(message)
		)
	end)
	Players.PlayerRemoving:Connect(instance.leave)
	return instance
end

-- Race chosen in this session (EldoriaRaceSystem), or nil. That script may forget a leaving player before the
-- transit reads the race; the attribute it published stays on the player.
function TransitWorld.raceOf(player: Player): string?
	local bridge = ServerStorage:FindFirstChild("EldoriaGetRace")
	if bridge and bridge:IsA("BindableFunction") then
		local ok, race = pcall(bridge.Invoke, bridge, player)
		if ok and type(race) == "string" then
			return race
		end
	end
	local published = player:GetAttribute(LoadReadiness.RACE_ATTRIBUTE)
	return if type(published) == "string" then published else nil
end

-- The look chosen for that race in this session (EldoriaRaceSystem), or nil; the same fallback as raceOf.
function TransitWorld.lookOf(player: Player): { [string]: string }?
	local bridge = ServerStorage:FindFirstChild("EldoriaGetLook")
	if bridge and bridge:IsA("BindableFunction") then
		local ok, look = pcall(bridge.Invoke, bridge, player)
		if ok and type(look) == "table" then
			return look
		end
	end
	local published: { [string]: string } = {}
	for slot, attribute in pairs(LookData.ATTRIBUTES) do
		local id = player:GetAttribute(attribute)
		if type(id) == "string" then
			published[slot] = id
		end
	end
	return if next(published) then published else nil
end

-- A look that travelled with the player; EldoriaRaceSystem checks it and only fills unchosen slots.
function TransitWorld.applyLook(player: Player, race: string, look: { [string]: string })
	local bridge = ServerStorage:FindFirstChild("EldoriaSetLook")
	assert(bridge and bridge:IsA("BindableEvent"), "EldoriaSetLook bridge missing")
	bridge:Fire(player, race, look)
end

-- A race that arrived after the profile was applied; the same bridge as the profile load. HasSavedRace
-- then keeps the race selection closed.
function TransitWorld.applyRace(player: Player, race: string)
	local bridge = ServerStorage:FindFirstChild("EldoriaSetRace")
	assert(bridge and bridge:IsA("BindableEvent"), "EldoriaSetRace bridge missing")
	bridge:Fire(player, race)
	player:SetAttribute("HasSavedRace", true)
end

return TransitWorld
