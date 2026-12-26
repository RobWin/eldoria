--[[
	Eldoria - Studio-only TEST save of the hub, wiring only (ADR 0028). The rules are in StudioTestSave.
	NOT the final save (#12): live saves stay OFF. The guard below must stay ahead of every store access.
	Its own store, never the store of the real profiles.
]]
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end
local StudioTestSave = require(script.Parent.StudioTestSave)
local Eldoria = game:GetService("ReplicatedStorage"):WaitForChild("Eldoria")
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local role = PlaceConfig.role(game.PlaceId, game.GameId)
if not StudioTestSave.isActive(RunService:IsStudio(), role) then
	return
end

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local TransitWorld = require(script.Parent.TransitWorld)

local testSave = StudioTestSave.new({
	isStudio = RunService:IsStudio(),
	role = role,
	placeId = game.PlaceId,
	-- GetDataStore raises without Studio API access, so it runs inside each guarded call.
	store = {
		read = function(key)
			return (DataStoreService:GetDataStore(StudioTestSave.STORE_NAME):GetAsync(key))
		end,
		write = function(key, record)
			DataStoreService:GetDataStore(StudioTestSave.STORE_NAME):SetAsync(key, record)
		end,
	},
	clock = os.time,
	sleep = task.wait,
	spawn = task.spawn,
	delay = task.delay,
	userId = function(player)
		return player.UserId
	end,
	nameOf = function(player)
		return player.Name
	end,
	publish = function(player, state)
		player:SetAttribute(StudioTestSave.ATTRIBUTE, state)
	end,
	-- Ready only once the inventory and the chest can take a restore as well.
	loadState = function(player)
		local state = player:GetAttribute(LoadReadiness.ATTRIBUTE)
		local session = StudioTestSave.port("session")
		if
			state == LoadReadiness.READY
			and (StudioTestSave.port("replace") == nil or session == nil or session.view(player) == nil)
		then
			return LoadReadiness.LOADING
		end
		return state
	end,
	isKnownItem = function(itemId)
		return ItemData.Get(itemId) ~= nil
	end,
	replace = function(player, counts)
		return StudioTestSave.port("replace")(player, counts)
	end,
	import = function(player, stash, id, extras)
		return StudioTestSave.port("session").import(player, stash, id, extras)
	end,
	view = function(player)
		return StudioTestSave.port("session").view(player)
	end,
	snapshot = function(player, importId)
		local session, hasInventory = StudioTestSave.port("session"), StudioTestSave.port("hasInventory")
		if session == nil or hasInventory == nil or player.Parent ~= Players or not hasInventory(player) then
			return nil
		end
		return session.testSnapshot(player, importId)
	end,
	log = function(text)
		print("[Eldoria] TEST SAVE " .. text)
	end,
	warn = function(text)
		warn("[Eldoria] TEST SAVE: " .. text)
	end,
})

local function onPlayerAdded(player)
	testSave.join(player, TransitWorld.joinNonce(player))
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(testSave.leave)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end
game:BindToClose(testSave.close)

local running = true
script.Destroying:Connect(function()
	running = false
end)
print("[Eldoria] TEST SAVE online (Studio hub only, separate test store; not the final save).")
while running do
	task.wait(StudioTestSave.SAMPLE_SECONDS)
	testSave.sample()
end
