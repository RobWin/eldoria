--[[
	Eldoria – Quick-select hotbar (server)
	Session-only slice of issue #33, without SurvivorCore code. Slots 1-3 show the worn slots weapon1, weapon2 and tool
	(QuickSelect.view); selecting one draws or holsters its Tool. The equipment owner behind the Port is the authority and
	nothing is stored here. Slots 4 and 5 are placeholders. Nothing in the grid can be drawn: it has to be worn first.
	EldoriaServer creates and removes the Tools (HandTools.reconcile); the EldoriaEquipTool bridge asks for that again.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local QuickSelect = require(Eldoria:WaitForChild("QuickSelect"))
local CooldownGate = require(Eldoria:WaitForChild("CooldownGate"))

local REMOTE_INTERVAL = 0.1 -- seconds between accepted requests per player
local EQUIP_TIMEOUT = 1 -- seconds to wait for the bridge to create a Tool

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
local cycleRemote = remote("CycleSlot")
local requestRemote = remote("RequestState")
local stateRemote = remote("HotbarState")

local inventoryChanged = ServerStorage:WaitForChild("EldoriaInventoryChanged")
local equipTool = ServerStorage:WaitForChild("EldoriaEquipTool")
local Port = require(script.Parent.EldoriaSurvivorCorePort)
local HandTools = require(script.Parent.HandTools)
local notifyRemote = Eldoria:WaitForChild("Remotes"):WaitForChild("Notify")

local busy = {} -- [player] = true while an equip is in flight
local gate = CooldownGate.new(REMOTE_INTERVAL)

local function currentState(player)
	local held = player.Character and player.Character:FindFirstChildOfClass("Tool")
	return QuickSelect.view(Port.wornPieces(player), held and held:GetAttribute(HandTools.INSTANCE_ATTRIBUTE))
end

local function pushState(player)
	local state = currentState(player)
	local slots, ids = {}, {}
	for i = 1, state.size do
		local piece = state.slots[i]
		slots[i] = if piece then piece.itemId else ""
		ids[i] = if piece then piece.instanceId else ""
	end
	stateRemote:FireClient(player, {
		size = state.size,
		slots = slots,
		ids = ids, -- stack ids, for the condition of exactly these pieces
		selected = state.selected or 0,
	})
end

local function findTool(player, piece)
	for _, container in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and HandTools.matches(child, piece) then
					return child
				end
			end
		end
	end
	return nil
end

-- Draws a worn piece or holsters (nil). A refusal changes nothing.
local function applyEquip(player, piece)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	if piece == nil then
		humanoid:UnequipTools()
		return
	end
	-- S2b-2c reverse two-handed rule: refuse BEFORE any Tool is created or equipped. Allows when the Port is not ready.
	if not Port.weaponAllowed(player, piece.itemId) then
		notifyRemote:FireClient(player, "Two-handed weapon: take off your shield first", "yellow")
		return
	end
	local tool = findTool(player, piece)
	if not tool then
		-- Normally it exists already; a respawn may have replaced the Backpack after the Tools were made.
		equipTool:Fire(player)
		local deadline = os.clock() + EQUIP_TIMEOUT
		tool = findTool(player, piece)
		while not tool and os.clock() < deadline and player.Parent do
			task.wait(0.05)
			tool = findTool(player, piece)
		end
	end
	if tool and player.Character == character and humanoid.Health > 0 then
		humanoid:EquipTool(tool)
	end
end

local function handle(player, action)
	if busy[player] or not CooldownGate.tryAcquire(gate, player, os.clock()) then
		return
	end
	busy[player] = true
	local success, err = pcall(function()
		local nextState, ok = QuickSelect.reduce(currentState(player), action)
		if ok then
			applyEquip(player, QuickSelect.selectedPiece(nextState))
		end
		pushState(player)
	end)
	busy[player] = nil
	if not success then
		warn("[EldoriaHotbar] handler failed: " .. tostring(err))
	end
end

selectRemote.OnServerEvent:Connect(function(player, slot)
	if type(slot) == "number" then
		handle(player, { kind = "Select", slot = slot })
	end
end)

cycleRemote.OnServerEvent:Connect(function(player, direction)
	if direction == 1 or direction == -1 then
		handle(player, { kind = "Cycle", direction = direction })
	end
end)

requestRemote.OnServerEvent:Connect(function(player)
	if CooldownGate.tryAcquire(gate, player, os.clock()) then
		pushState(player)
	end
end)

-- Every inventory sync, also after equip, unequip, death and travel: EldoriaServer has reconciled the Tools before.
inventoryChanged.Event:Connect(function(player)
	if typeof(player) == "Instance" and player:IsA("Player") then
		pushState(player)
	end
end)

local function onPlayerAdded(player)
	player.CharacterAdded:Connect(function()
		pushState(player) -- a new character holds nothing
	end)
	if player.Character then
		pushState(player)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player)
	busy[player] = nil
	CooldownGate.forget(gate, player)
end)

print("[Eldoria] Hotbar online (" .. QuickSelect.SIZE .. " slots).")
