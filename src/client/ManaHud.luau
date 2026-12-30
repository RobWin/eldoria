--[[
	Eldoria - is the mana bar shown (client presentation only). True while the local character holds a staff
	(SpellCastRules.isStaff of the held Tool's _ItemId, as in EldoriaTouchHud). The one shared signal of everything that
	places itself with UiLayout.bottomStack. There are no mana mechanics yet.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local SpellCastRules = require(Eldoria:WaitForChild("SpellCastRules"))

local ManaHud = {}

local player = Players.LocalPlayer
local shown = false
local listeners = {}
local connections = {}

local function set(value)
	if value == shown then
		return
	end
	shown = value
	for _, listener in ipairs(listeners) do
		local ok, err = pcall(listener) -- one broken HUD script must not stop the others
		if not ok then
			warn("[Eldoria] Mana HUD listener failed: " .. tostring(err))
		end
	end
end

local function refresh()
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	set(tool ~= nil and SpellCastRules.isStaff(tool:GetAttribute("_ItemId")))
end

local function unbind()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
end

local function bind(character)
	unbind()
	table.insert(connections, character.ChildAdded:Connect(refresh))
	table.insert(connections, character.ChildRemoved:Connect(refresh))
	refresh()
end

function ManaHud.visible(): boolean
	return shown
end

function ManaHud.onChanged(listener: () -> ())
	table.insert(listeners, listener)
end

player.CharacterAdded:Connect(bind) -- binding the new character also drops the old one's staff
if player.Character then
	bind(player.Character)
end

return ManaHud
