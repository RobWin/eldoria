--[[
	Eldoria – Persistence System (READ-ONLY)
	Loads inventory, race, equipped tools, and position from DataStoreService when a player joins.

	SAVES ARE OFF until persistence v2 (#12). This script only reads existing v1 data; it writes
	nothing (no save on leave, no autosave, no save on shutdown). The build must NOT be released
	before persistence v2 lands, otherwise player progress is lost at the end of every session.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ServerStorage = game:GetService("ServerStorage")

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

local function applyData(player, data)
	if not data then
		return
	end

	-- Inventory
	if typeof(data.Inventory) == "table" and setInventoryBridge then
		setInventoryBridge:Fire(player, data.Inventory)
	end

	-- Race
	if data.Race and setRaceBridge then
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
	player:SetAttribute("HasSavedRace", data ~= nil and data.Race ~= nil)
	if data then
		applyData(player, data)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

print("[Eldoria] Persistence system online (read-only).")
