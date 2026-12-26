--[[
	Eldoria - Studio-only weapon picker, server side (docs/WEAPON-ITEM-DESIGN.md, "Weapon picker"). Rules: TestPicker.
	The guard below must stay ahead of every side effect: a live server stops here and has no remote.
	The client sends only an id; everything else is read from the server's own state.
	REMOVE this script before issue #12 enables save writes.
]]
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local TestPicker = require(Eldoria:WaitForChild("TestPicker"))
if not TestPicker.isEnabled(RunService:IsStudio()) then
	return
end

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local CooldownGate = require(Eldoria:WaitForChild("CooldownGate"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local RangedWeapon = require(Eldoria:WaitForChild("RangedWeapon"))
local HandTools = require(script.Parent.HandTools)
local Port = require(script.Parent.EldoriaSurvivorCorePort)

local grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
if not grantBridge then
	warn("[Eldoria] EldoriaGrantItem missing: no weapon picker")
	return
end

local entries = TestPicker.byId(TestPicker.catalog(ItemData.Items, Adapter.STARTER_TOOLS))
local gate = CooldownGate.new(TestPicker.MIN_INTERVAL)

local function humanoidOf(player)
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local deps = {
	wornPieces = Port.wornPieces,
	stackIds = Port.stackIds,
	dropWorn = Port.dropWorn,
	dropStack = Port.dropStack,
	fitCount = Port.fitCount,
	owned = Port.owned,
	addUpTo = Port.addUpTo,
	equip = function(player, instanceId, slot)
		local ok, code, limbo = Port.equip(player, instanceId, slot)
		if next(limbo) ~= nil then
			Port.publishInventory(player, limbo)
		end
		return ok, code
	end,
	heldPiece = function(player)
		local character = player.Character
		local tool = character and character:FindFirstChildOfClass("Tool")
		for _, piece in ipairs(if tool then Port.wornPieces(player) else {}) do
			if HandTools.matches(tool, piece) then
				return piece
			end
		end
		return nil
	end,
	publish = Port.publishInventory,
	grant = function(player, itemId, count)
		return grantBridge:Invoke(player, itemId, count) -- the handler never yields
	end,
	unequipTools = function(player)
		humanoidOf(player):UnequipTools()
	end,
	hold = function(player, piece)
		local backpack = player:FindFirstChildOfClass("Backpack")
		for _, tool in ipairs(if backpack then backpack:GetChildren() else {}) do
			if tool:IsA("Tool") and HandTools.matches(tool, piece) then
				humanoidOf(player):EquipTool(tool)
				return true
			end
		end
		return false
	end,
}

local function answer(player, id)
	if not TestPicker.isRequest(entries, id) then
		return false, "unknown_item"
	end
	if not CooldownGate.tryAcquire(gate, player, os.clock()) then
		return false, "too_fast"
	end
	if not Port.isLoaded(player) then
		return false, "not_loaded"
	end
	local humanoid = humanoidOf(player)
	if not humanoid or humanoid.Health <= 0 then
		return false, "dead"
	end
	local entry = entries[id]
	if entry == nil then
		local spawnFunction = ServerStorage:FindFirstChild(TestPicker.SPAWN_FUNCTION)
		if not spawnFunction then
			return false, "refused"
		end
		local called, code = pcall(spawnFunction.Invoke, spawnFunction, player, id)
		if not called or not table.find(TestPicker.CODES, code) then
			return false, "refused"
		end
		return code == "requested", code
	end
	if Port.grantsClosed(player) then
		return false, "closed"
	end
	local ok, code = TestPicker.give(deps, entries, player, entry)
	if ok and entry.kind == "ammo" then
		-- One choice for arrows and one for bolts: shot from now on by the weapons it fits.
		local attribute = RangedWeapon.AMMO_ATTRIBUTES[ItemData.Items[id].ammoFor]
		if attribute then
			player:SetAttribute(attribute, id)
		end
	end
	return ok, code
end

local remote = Instance.new("RemoteEvent")
remote.Name = TestPicker.REMOTE
remote.OnServerEvent:Connect(function(player, id)
	local ok, code = answer(player, id)
	-- Only a known id goes back: a client value is never echoed.
	remote:FireClient(player, ok, code, if code == "unknown_item" then nil else id)
end)
Players.PlayerRemoving:Connect(function(player)
	CooldownGate.forget(gate, player)
end)
remote.Parent = ReplicatedStorage
