--[[
	Eldoria – Persistence System (READ-ONLY)
	Loads inventory, race, equipped tools, and position from DataStoreService when a player joins.

	SAVES ARE OFF until persistence v2 (#12). This script only reads existing v1 data; it writes
	nothing (no save on leave, no autosave, no save on shutdown). The build must NOT be released
	before persistence v2 lands, otherwise player progress is lost at the end of every session.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local RaceData = require(ReplicatedStorage.Eldoria.RaceData)

warn("[Eldoria] Persistence is read-only – saves are off until persistence v2 (#12).")

local store
pcall(function()
	store = DataStoreService:GetDataStore("EldoriaPlayerData_v1")
end)
if not store then
	warn("[Eldoria] DataStore unavailable – persistence disabled (enable Studio API access to test loads).")
end

-- Bounded waits for the bridges applyData fires. They are created by EldoriaServer
-- (EldoriaSetInventory, EldoriaEquipTool) and EldoriaRaceSystem (EldoriaSetRace) and must exist
-- before the first player is loaded: if EldoriaSetRace were missed, HasSavedRace would be true
-- but no race would be applied and the starter kit would never be granted.
local BRIDGE_TIMEOUT = 10
local setInventoryBridge = ServerStorage:WaitForChild("EldoriaSetInventory", BRIDGE_TIMEOUT)
local equipToolBridge = ServerStorage:WaitForChild("EldoriaEquipTool", BRIDGE_TIMEOUT)
local setRaceBridge = ServerStorage:WaitForChild("EldoriaSetRace", BRIDGE_TIMEOUT)
for name, bridge in pairs({
	EldoriaSetInventory = setInventoryBridge,
	EldoriaEquipTool = equipToolBridge,
	EldoriaSetRace = setRaceBridge,
}) do
	if not bridge then
		warn(
			"[Eldoria] Persistence bridge "
				.. name
				.. " not found – that part of saved data is not applied."
		)
	end
end

local function key(player)
	return "p_" .. player.UserId
end

-- Fail safe: a saved race counts as applied only if the EldoriaSetRace bridge exists and the race
-- id is valid in RaceData. Otherwise HasSavedRace stays false (the client offers race selection,
-- which also grants the starter kit) and a warning names the reason.
local function savedRaceApplicable(player, data)
	if type(data) ~= "table" or data.Race == nil then
		return false
	end
	if not setRaceBridge then
		warn("[Eldoria] Saved race for " .. player.Name .. " not applied: EldoriaSetRace bridge missing.")
		return false
	end
	if not RaceData.Get(data.Race) then
		warn(
			"[Eldoria] Saved race for " .. player.Name .. " not applied: invalid race " .. tostring(data.Race)
		)
		return false
	end
	return true
end

local function applyData(player, data, raceApplicable)
	if not data then
		return
	end

	-- Inventory
	if typeof(data.Inventory) == "table" and setInventoryBridge then
		setInventoryBridge:Fire(player, data.Inventory)
	end

	-- Race (only a valid race through the bridge; see savedRaceApplicable)
	if raceApplicable then
		setRaceBridge:Fire(player, data.Race)
	end

	-- Equipped tools
	if typeof(data.EquippedTools) == "table" and equipToolBridge then
		for _, itemId in ipairs(data.EquippedTools) do
			equipToolBridge:Fire(player, itemId)
		end
	end

	-- Position: teleport to the saved spot on the next spawn
	if typeof(data.Position) == "table" then
		local target = Vector3.new(data.Position[1], data.Position[2], data.Position[3])
		local applied = false
		local function tryTeleport(char)
			local root = char and char:WaitForChild("HumanoidRootPart", 5)
			if root and not applied then
				applied = true
				char:PivotTo(CFrame.new(target + Vector3.new(0, 3, 0)))
			end
		end
		local conn = player.CharacterAdded:Connect(function(char)
			if not applied then
				task.spawn(tryTeleport, char)
			end
		end)
		if player.Character then
			task.spawn(tryTeleport, player.Character)
		end
		task.delay(30, function()
			if conn then
				conn:Disconnect()
			end
		end)
	end
end

local function onPlayerAdded(player)
	local data = nil
	if store then
		local ok, result = pcall(function()
			return store:GetAsync(key(player))
		end)
		if ok then
			data = result
		end
	end
	if data ~= nil and type(data) ~= "table" then
		warn("[Eldoria] Saved data for " .. player.Name .. " is not a table – ignored.")
		data = nil
	end
	local raceApplicable = savedRaceApplicable(player, data)
	player:SetAttribute("HasSavedRace", raceApplicable)
	if data then
		applyData(player, data, raceApplicable)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

print("[Eldoria] Persistence system online (read-only).")
