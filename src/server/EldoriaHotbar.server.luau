--[[
	Eldoria – Quick-select hotbar (server)
	INTERIM slice toward issue #33, session-only (not persisted). Re-implements the numbered-hotbar
	concept without SurvivorCore code. The server inventory in EldoriaServer stays the single
	authority: slots only hold item ids and every request is validated against it.
	Tools are (re)created through the existing EldoriaEquipTool bridge; melee logic is not duplicated.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local QuickSelect = require(Eldoria:WaitForChild("QuickSelect"))
local CooldownGate = require(Eldoria:WaitForChild("CooldownGate"))

local SLOT_COUNT = QuickSelect.DEFAULT_SIZE
local REMOTE_INTERVAL = 0.1 -- seconds between accepted requests per player
local EQUIP_TIMEOUT = 1 -- seconds to wait for the equip bridge to create a Tool

-- Remotes are created at runtime in their own folder (the Remotes folder is Studio-authored).
local folder = Eldoria:FindFirstChild("HotbarRemotes")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "HotbarRemotes"
	folder.Parent = Eldoria
end
local function remote(name)
	local r = folder:FindFirstChild(name)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = folder
	end
	return r
end
local selectRemote = remote("SelectSlot")
local assignRemote = remote("AssignSlot")
local cycleRemote = remote("CycleSlot")
local requestRemote = remote("RequestState")
local equipRemote = remote("EquipItem")
local stateRemote = remote("HotbarState")

local getInventory = ServerStorage:WaitForChild("EldoriaGetInventory")
local inventoryChanged = ServerStorage:WaitForChild("EldoriaInventoryChanged")
local equipTool = ServerStorage:WaitForChild("EldoriaEquipTool")
local Port = require(script.Parent.EldoriaSurvivorCorePort) -- S2b-2c: read-only weaponAllowed check
local notifyRemote = Eldoria:WaitForChild("Remotes"):WaitForChild("Notify")

local states = {} -- [player] = QuickSelect.State
local busy = {} -- [player] = true while an equip is in flight
local gate = CooldownGate.new(REMOTE_INTERVAL)

local function ownedToolIds(inv)
	local ids = {}
	for itemId, count in pairs(inv) do
		local data = ItemData.Get(itemId)
		if data and data.Type == "Tool" and count > 0 then
			table.insert(ids, itemId)
		end
	end
	table.sort(ids) -- deterministic slot order; ItemData has no ordering
	return ids
end

local function makeContext(inv)
	return {
		owns = function(itemId)
			local data = ItemData.Get(itemId)
			return data ~= nil and data.Type == "Tool" and (inv[itemId] or 0) > 0
		end,
	}
end

local materialiseOverflowImpl -- assigned below findTool

local function pushState(player, inv)
	materialiseOverflowImpl(player, inv)
	local state = states[player]
	if not state then
		return
	end
	local slots = {}
	for i = 1, state.size do
		slots[i] = state.slots[i] or ""
	end
	stateRemote:FireClient(player, {
		size = state.size,
		slots = slots,
		selected = state.selected or 0,
		overflow = inv ~= nil and QuickSelect.hasOverflow(state, ownedToolIds(inv), makeContext(inv)),
	})
end

-- Prune lost items, pin new owned tools into free slots.
local function refresh(player, inv)
	local state = states[player] or QuickSelect.new(SLOT_COUNT)
	local ctx = makeContext(inv)
	state = QuickSelect.prune(state, ctx)
	state = QuickSelect.autoAssign(state, ownedToolIds(inv), ctx)
	states[player] = state
end

local function findTool(player, itemId)
	for _, container in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and child:GetAttribute("ItemId") == itemId then
					return child
				end
			end
		end
	end
	return nil
end

-- Equip (itemId) or holster (nil). Returns false when it could not be done.
local function applyEquip(player, itemId)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end
	if itemId == nil then
		humanoid:UnequipTools()
		return true
	end
	-- S2b-2c reverse two-handed rule: refuse BEFORE any Tool is created or equipped; the caller keeps
	-- the previous selection on false. Allows when the Port is not ready (no durable change).
	if not Port.weaponAllowed(player, itemId) then
		notifyRemote:FireClient(player, "Two-handed weapon: take off your shield first", "yellow")
		return false
	end
	local tool = findTool(player, itemId)
	if not tool then
		equipTool:Fire(player, itemId) -- existing path: makeToolInstance
		local deadline = os.clock() + EQUIP_TIMEOUT
		while not tool and os.clock() < deadline and player.Parent do
			task.wait(0.05)
			tool = findTool(player, itemId)
		end
	end
	if not tool or humanoid.Health <= 0 then
		return false
	end
	humanoid:EquipTool(tool)
	return true
end

-- Owned tools that did not get a slot (more tools than slots) are materialised into the Backpack so the
-- default Backpack UI, which the client re-enables while the server reports overflow, can equip them.
-- No client assign path exists yet (issue #93); this keeps every obtainable weapon usable. Uses the same
-- ledger-gated EldoriaEquipTool bridge; an existing Tool is never duplicated.
materialiseOverflowImpl = function(player, inv)
	local state = states[player]
	if not state or not player.Character or not player:FindFirstChildOfClass("Backpack") then
		return
	end
	local pinned = {}
	for _, id in pairs(state.slots) do
		pinned[id] = true
	end
	for _, itemId in ipairs(ownedToolIds(inv)) do
		if not pinned[itemId] and not findTool(player, itemId) then
			equipTool:Fire(player, itemId, true) -- spare: silent, not counted as equipped until used
		end
	end
end

local function handle(player, action)
	if busy[player] or not CooldownGate.tryAcquire(gate, player, os.clock()) then
		return
	end
	local inv = getInventory:Invoke(player)
	if type(inv) ~= "table" then
		return
	end
	busy[player] = true
	local success, err = pcall(function()
		refresh(player, inv)
		local state = states[player]
		local nextState, ok = QuickSelect.reduce(state, action, makeContext(inv))
		if ok then
			-- Compare the ITEM in hand, not the slot index: Equip may replace the item of the selected slot.
			-- Equip also re-equips when the Tool in hand drifted from the selection (or there is none).
			local drifted = false
			if action.kind == "Equip" then
				local held = player.Character and player.Character:FindFirstChildOfClass("Tool")
				drifted = held == nil or held:GetAttribute("ItemId") ~= action.itemId
			end
			if QuickSelect.selectedItem(nextState) ~= QuickSelect.selectedItem(state) or drifted then
				if applyEquip(player, QuickSelect.selectedItem(nextState)) then
					states[player] = nextState
				end
			else
				states[player] = nextState
			end
		end
	end)
	busy[player] = nil
	if not success then
		warn("[EldoriaHotbar] handler failed: " .. tostring(err))
	end
	pushState(player, inv)
end

selectRemote.OnServerEvent:Connect(function(player, slot)
	if type(slot) == "number" then
		handle(player, { kind = "Select", slot = slot })
	end
end)

assignRemote.OnServerEvent:Connect(function(player, slot, itemId)
	if type(slot) == "number" and type(itemId) == "string" then
		handle(player, { kind = "Assign", slot = slot, itemId = itemId })
	end
end)

cycleRemote.OnServerEvent:Connect(function(player, direction)
	if direction == 1 or direction == -1 then
		handle(player, { kind = "Cycle", direction = direction })
	end
end)

equipRemote.OnServerEvent:Connect(function(player, itemId)
	if type(itemId) == "string" and #itemId <= 64 then
		handle(player, { kind = "Equip", itemId = itemId })
	end
end)

requestRemote.OnServerEvent:Connect(function(player)
	if not CooldownGate.tryAcquire(gate, player, os.clock()) then
		return
	end
	local inv = getInventory:Invoke(player)
	if type(inv) == "table" then
		refresh(player, inv)
		pushState(player, inv)
	end
end)

-- Inventory changes (pickup, craft, load): keep slots in step and auto-assign new tools.
inventoryChanged.Event:Connect(function(player, inv)
	if typeof(player) == "Instance" and player:IsA("Player") and type(inv) == "table" then
		refresh(player, inv)
		pushState(player, inv)
	end
end)

-- The Backpack is emptied on respawn: nothing is equipped, tools are recreated on demand.
local function onCharacterAdded(player)
	if states[player] then
		states[player] = QuickSelect.clearSelection(states[player])
	end
	local inv = getInventory:Invoke(player)
	if type(inv) == "table" then
		refresh(player, inv)
		pushState(player, inv)
	end
end

local function onPlayerAdded(player)
	states[player] = QuickSelect.new(SLOT_COUNT)
	player.CharacterAdded:Connect(function()
		onCharacterAdded(player)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
	if player.Character then
		onCharacterAdded(player)
	end
end

Players.PlayerRemoving:Connect(function(player)
	states[player] = nil
	busy[player] = nil
	CooldownGate.forget(gate, player)
end)

print("[Eldoria] Hotbar online (interim #33 slice, " .. SLOT_COUNT .. " slots).")
