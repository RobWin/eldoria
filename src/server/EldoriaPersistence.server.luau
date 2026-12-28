--[[
	Eldoria – Persistence System (READ-ONLY)
	Loads inventory, race, equipped tools, and position from DataStoreService when a player joins.

	SAVES ARE OFF until persistence v2 (#12). This script only reads existing v1 data; it writes
	nothing (no save on leave, no autosave, no save on shutdown). The build must NOT be released
	before persistence v2 lands, otherwise player progress is lost at the end of every session.

	Load gate (#12 slice 1a): every join runs through PlayerLoadGate (Loading -> Ready | Failed),
	published as Player attributes EldoriaCanSave (bool) and EldoriaLoadState (set last). Reads
	are retried (bounded) and cut off by a watchdog; a result arriving after the deadline is
	discarded. A stored record with a malformed shape is invalid (Failed, never overwritten). If
	applying the data errors, also part-way, the gate fails closed (Failed). Failed kicks the
	player on live servers; in Studio the session continues without saves, and without the saved
	race only when the race bridge did not fire. Bridge fires are fire-and-forget, so Ready never
	claims the data was applied. Consumers do not read the gate yet (slice 1b).

	Hub and realm (ADR 0024): after a successful read and before Ready, the stash and race that travel
	with the player are claimed through Transit; a travelled race replaces the saved one.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local RaceData = require(ReplicatedStorage.Eldoria.RaceData)
local FallDamage = require(script.Parent.FallDamage)
local PlayerLoadGate = require(script.Parent.PlayerLoadGate)
local placeBoot = require(ReplicatedStorage.Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId)

local TransitWorld = if placeBoot.transit then require(script.Parent.TransitWorld) else nil
-- Ready waits at most this long for the transit claim; a later answer is still delivered.
local TRANSIT_WAIT_SECONDS = 4

warn("[Eldoria] Persistence is read-only – saves are off until persistence v2 (#12).")

local STORE_NAME = "EldoriaPlayerData_v1"
-- Watchdog: a load still Loading after this many seconds becomes Failed (timeout).
local LOAD_DEADLINE_SECONDS = 6
local IS_STUDIO = RunService:IsStudio()

-- Startup probe (existing detection): if the store cannot even be obtained in Studio, the
-- DataStore API is treated as known unavailable. Each load still obtains the store inside its own
-- retried attempt, so a brief startup failure on a live server is retried, not fatal.
local storeProbeOk = pcall(function()
	DataStoreService:GetDataStore(STORE_NAME)
end)
if not storeProbeOk then
	warn("[Eldoria] DataStore unavailable – persistence disabled (enable Studio API access to test loads).")
end

local gate = PlayerLoadGate.new({ isStudio = IS_STUDIO })

-- Bounded waits for the bridges applyLoadedProfile fires. They are created by EldoriaServer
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

-- Sender for one bridge, or nil when the bridge is missing. A fire only means "sent".
local function sender(bridge, player)
	if not bridge then
		return nil
	end
	return function(value)
		bridge:Fire(player, value)
	end
end

-- Real dependencies for PlayerLoadGate.applyLoadedProfile (pure; it prepares, checks and then
-- sends inventory, race, equipped tools and the teleport to the saved position). Fail safe: a
-- saved race is sent only with the EldoriaSetRace bridge and a valid RaceData id; otherwise
-- HasSavedRace stays false (the client offers race selection, which grants the starter kit).
-- A realm run always starts with the starter kit, so a realm applies no saved items; the saved
-- position belongs to the sandbox world and is applied only there. Nothing is written either way.
local function applyDeps(player)
	return {
		label = player.Name,
		warn = warn,
		fireInventory = if placeBoot.savedInventory then sender(setInventoryBridge, player) else nil,
		fireRace = sender(setRaceBridge, player),
		-- EldoriaServer draws nothing for it: saved equipped tools stay in the grid until they are worn.
		fireEquipped = if placeBoot.savedInventory then sender(equipToolBridge, player) else nil,
		isValidRace = function(race)
			return RaceData.Get(race) ~= nil
		end,
		setHasSavedRace = function(sent)
			player:SetAttribute("HasSavedRace", sent)
		end,
		makeVector = Vector3.new,
		connectCharacterAdded = function(handler)
			return player.CharacterAdded:Connect(handler)
		end,
		currentCharacter = function()
			return player.Character
		end,
		spawn = function(fn, character)
			task.spawn(fn, character)
		end,
		delay = function(seconds, fn)
			task.delay(seconds, fn)
		end,
		disconnect = function(connection)
			connection:Disconnect()
		end,
		awaitRoot = function(character)
			return character:WaitForChild("HumanoidRootPart", 5) ~= nil
		end,
		teleport = function(character, target)
			if not placeBoot.savedPosition then
				return
			end
			FallDamage.moved(character)
			character:PivotTo(CFrame.new(target + Vector3.new(0, 3, 0)))
		end,
	}
end

local function onPlayerAdded(player)
	local userKey = player.UserId
	local ticket = nil
	-- Connected FIRST: leaving mid-load releases the ticket, so a late read applies nothing.
	local leftConn
	leftConn = player.AncestryChanged:Connect(function()
		if player.Parent == nil then
			if ticket then
				gate.release(userKey, ticket)
			end
			leftConn:Disconnect()
		end
	end)
	ticket = gate.begin(userKey)
	if player.Parent == nil then
		-- Left before the first yield: cancelled, no transition.
		gate.release(userKey, ticket)
		leftConn:Disconnect()
		return
	end

	local travelledRace = nil
	local outcome = PlayerLoadGate.run(gate, userKey, ticket, {
		schedule = function(seconds, fn)
			task.delay(seconds, fn)
		end,
		deadlineSeconds = LOAD_DEADLINE_SECONDS,
		getAsync = function()
			local store = DataStoreService:GetDataStore(STORE_NAME)
			return store:GetAsync(key(player))
		end,
		sleep = function(seconds)
			task.wait(seconds)
		end,
		now = os.clock,
		isPresent = function()
			return player.Parent ~= nil
		end,
		isUnavailable = function()
			return IS_STUDIO and not storeProbeOk
		end,
		validate = PlayerLoadGate.validateProfileShape,
		publish = function(state, canSave)
			player:SetAttribute("EldoriaCanSave", canSave)
			player:SetAttribute("EldoriaLoadState", state)
		end,
		settle = if TransitWorld
			then function()
				local arrival = TransitWorld.get()
					.arrive(player, TransitWorld.joinNonce(player), TRANSIT_WAIT_SECONDS)
				travelledRace = arrival.race
			end
			else nil,
		apply = function(data)
			return PlayerLoadGate.applyLoadedProfile(data, applyDeps(player), travelledRace)
		end,
		noSavedData = function()
			player:SetAttribute("HasSavedRace", false)
		end,
		onFailed = function(reason, result)
			local detail = ""
			if result then
				detail = string.format(
					"; stage %s, sent inventory=%s race=%s equipped=%s: %s",
					tostring(result.stage),
					tostring(result.fired.inventory),
					tostring(result.fired.race),
					tostring(result.fired.equipped),
					tostring(result.err)
				)
			end
			warn("[Eldoria] Profile load failed for " .. player.Name .. " (" .. reason .. detail .. ").")
			if not RunService:IsStudio() then
				player:Kick("Eldoria could not load your saved data. Please rejoin in a moment.")
			end
		end,
	})
	if outcome == "invalid" then
		warn(
			"[Eldoria] Saved data for "
				.. player.Name
				.. " is not a table or has malformed fields – load failed, never overwritten."
		)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

print("[Eldoria] Persistence system online (read-only).")
