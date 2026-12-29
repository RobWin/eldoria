--!strict
--[[
	Combat arena, client side (docs/COMBAT-ARENA.md): a small panel at the top left with the four races, the enemies, the
	training dummy and "clear". The client sends only an id; the server checks it again. It stops at once outside Studio
	and in a place without the arena remotes. Weapons: the existing Studio picker (U).
	  N         hide or show the panel (the panel carries the tag EldoriaCursorPanel, set once; only Visible is
	            toggled, the game's own mechanism). While it is visible, gameplay input is off.
	Layout and runtime behaviour are UNVERIFIED in Studio.
]]
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local shared = ReplicatedStorage:WaitForChild("EldoriaArenaShared", 10)
if not shared then
	return
end
local ArenaRules = require(shared:WaitForChild("ArenaRules"))
local raceRemote = ReplicatedStorage:WaitForChild(ArenaRules.REMOTE_RACE, 15) :: RemoteEvent?
local enemyRemote = ReplicatedStorage:WaitForChild(ArenaRules.REMOTE_ENEMY, 15) :: RemoteEvent?
if not (raceRemote and enemyRemote) then
	return -- the server did not start the arena
end

local TOGGLE_KEY = Enum.KeyCode.N
local CURSOR_TAG = "EldoriaCursorPanel"
local WIDTH = 220
local ROW = 24

local RACE_LABELS: { [string]: string } = { Elf = "Elf", Human = "Mensch", Orc = "Ork", Dwarf = "Zwerg" }
local ENEMY_LABELS: { [string]: string } = {
	Goblin = "Goblin",
	Kobold = "Kobold",
	Bandit = "Bandit",
	Wolf = "Wolf",
	WildBoar = "Wildschwein",
	Skeleton = "Skelett",
	GiantRat = "Riesenratte",
	OrcRaider = "Ork-Plünderer",
	DwarfOutlaw = "Zwergen-Geächteter",
	ElfRogue = "Elfen-Schurke",
	CaveTroll = "Höhlentroll",
	Minotaur = "Minotaurus",
	dummy = "Trainingspuppe",
	clear = "Alle entfernen",
}

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaArena"
gui.ResetOnSpawn = false
gui.DisplayOrder = 27
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Position = UDim2.fromOffset(8, 60)
panel.Size = UDim2.new(0, WIDTH, 0.75, 0) -- left edge only, never the screen centre
panel.BackgroundColor3 = Color3.fromRGB(16, 24, 40)
panel.BackgroundTransparency = 0.15
panel.BorderSizePixel = 0
panel.Active = true -- clicks on the panel do not reach the world
panel.Parent = gui
CollectionService:AddTag(panel, CURSOR_TAG) -- set once; only Visible is toggled

local padding = Instance.new("UIPadding")
padding.PaddingTop = UDim.new(0, 6)
padding.PaddingBottom = UDim.new(0, 6)
padding.PaddingLeft = UDim.new(0, 6)
padding.PaddingRight = UDim.new(0, 6)
padding.Parent = panel

local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(1, 0, 0, 34)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.TextColor3 = Color3.fromRGB(214, 176, 80)
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextYAlignment = Enum.TextYAlignment.Top
title.TextWrapped = true
title.Text = "Kampf-Arena\nN: Menü ausblenden, dann kämpfen"
title.Parent = panel

local scroll = Instance.new("ScrollingFrame")
scroll.Name = "List"
scroll.Position = UDim2.fromOffset(0, 38)
scroll.Size = UDim2.new(1, 0, 1, -38)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 6
scroll.CanvasSize = UDim2.new()
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.Parent = panel

local list = Instance.new("UIListLayout")
list.Padding = UDim.new(0, 3)
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Parent = scroll

local order = 0
local function nextOrder(): number
	order += 1
	return order
end

local function heading(caption: string)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, 0, 0, 18)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextSize = 13
	l.TextColor3 = Color3.fromRGB(214, 176, 80)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = caption
	l.LayoutOrder = nextOrder()
	l.Parent = scroll
end

local function button(caption: string, onClick: () -> ())
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -8, 0, ROW)
	b.BackgroundColor3 = Color3.fromRGB(34, 48, 78)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 13
	b.TextColor3 = Color3.fromRGB(235, 235, 235)
	b.Text = caption
	b.LayoutOrder = nextOrder()
	b.Parent = scroll
	b.Activated:Connect(onClick)
end

heading("Volk")
for _, id in ArenaRules.RACES do
	button(RACE_LABELS[id] or id, function()
		(raceRemote :: RemoteEvent):FireServer(id)
	end)
end
heading("Gegner (vor dir)")
for _, id in ArenaRules.ENEMIES do
	button(ENEMY_LABELS[id] or id, function()
		(enemyRemote :: RemoteEvent):FireServer(id)
	end)
end
heading("Sonstiges")
for _, id in ArenaRules.ACTIONS do
	button(ENEMY_LABELS[id] or id, function()
		(enemyRemote :: RemoteEvent):FireServer(id)
	end)
end
heading("Waffen: Taste U")

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == TOGGLE_KEY then
		panel.Visible = not panel.Visible
	end
end)

gui.Parent = player:WaitForChild("PlayerGui")
