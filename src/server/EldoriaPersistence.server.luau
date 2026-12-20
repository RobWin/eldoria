--[[
	Eldoria – Persistence System
	Saves inventory, race, equipped tools, and position with DataStoreService.
	Players can leave at any time and resume where they left off.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ServerStorage = game:GetService("ServerStorage")

local store
pcall(function()
	store = DataStoreService:GetDataStore("EldoriaPlayerData_v1")
end)
if not store then
	warn("[Eldoria] DataStore unavailable – persistence disabled (enable Studio API access to test saves).")
end

local latestInv = {} -- [player] = inventory table (live reference)
local latestRace = {} -- [player] = raceId

local function key(player)
	return "p_" .. player.UserId
end

local function getEquippedTools(player)
	local ids = {}
	local function scan(container)
		if not container then
			return
		end
		for _, item in ipairs(container:GetChildren()) do
			if item:IsA("Tool") then
				local id = item:GetAttribute("ItemId")
				if id then
					table.insert(ids, id)
				end
			end
		end
	end
	scan(player:FindFirstChild("Backpack"))
	scan(player.Character)
	return ids
end

local function collectData(player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local pos = root and root.Position
	return {
		Inventory = latestInv[player],
		Race = latestRace[player],
		EquippedTools = getEquippedTools(player),
		Position = pos and { pos.X, pos.Y, pos.Z } or nil,
		SavedAt = os.time(),
	}
end

local function savePlayer(player)
	if not store then
		return
	end
	local data = collectData(player)
	if data.Inventory == nil and data.Race == nil then
		return
	end
	local ok, err = pcall(function()
		store:SetAsync(key(player), data)
	end)
	if not ok then
		warn("[Eldoria] Save failed for " .. player.Name .. ": " .. tostring(err))
	end
end

local function applyData(player, data)
	if not data then
		return
	end

	-- Inventory
	if typeof(data.Inventory) == "table" then
		local setInv = ServerStorage:FindFirstChild("EldoriaSetInventory")
		if setInv then
			setInv:Fire(player, data.Inventory)
			latestInv[player] = data.Inventory
		end
	end

	-- Race
	if data.Race then
		local setRace = ServerStorage:FindFirstChild("EldoriaSetRace")
		if setRace then
			setRace:Fire(player, data.Race)
			latestRace[player] = data.Race
		end
	end

	-- Equipped tools
	if typeof(data.EquippedTools) == "table" then
		local equipTool = ServerStorage:FindFirstChild("EldoriaEquipTool")
		if equipTool then
			for _, itemId in ipairs(data.EquippedTools) do
				equipTool:Fire(player, itemId)
			end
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

-- Track live inventory and race snapshots
local invChanged = ServerStorage:WaitForChild("EldoriaInventoryChanged", 10)
if invChanged then
	invChanged.Event:Connect(function(player, inv)
		latestInv[player] = inv
	end)
end

local raceChanged = ServerStorage:WaitForChild("EldoriaRaceChanged", 10)
if raceChanged then
	raceChanged.Event:Connect(function(player, raceId)
		latestRace[player] = raceId
	end)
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

Players.PlayerRemoving:Connect(function(player)
	savePlayer(player)
	latestInv[player] = nil
	latestRace[player] = nil
end)

-- Autosave every 60 seconds
task.spawn(function()
	while true do
		task.wait(60)
		for _, player in ipairs(Players:GetPlayers()) do
			task.spawn(savePlayer, player)
		end
	end
end)

-- Save everyone when the server shuts down
game:BindToClose(function()
	if not store then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		savePlayer(player)
	end
end)

print("[Eldoria] Persistence system online.")
