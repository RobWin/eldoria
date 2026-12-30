--!strict
--[[
	Combat test corner, client side (docs/COMBAT-ARENA.md): a small panel at the left edge with the way in and out, the four
	races, the enemies, the training dummy and "clear". The client sends only a kind and an id; the server checks both.
	It stops at once outside Studio, and quietly when the server did not create the remote (switch off, no realm place).
	Weapons: the existing Studio picker (U).
	  Home (Pos1)  show or hide the panel; it starts hidden. It carries the tag EldoriaCursorPanel, set once; only
	               Visible is toggled, the game's own mechanism. While it is visible, gameplay input is off.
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

local ArenaRules = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("ArenaRules"))
local found = ReplicatedStorage:WaitForChild(ArenaRules.REMOTE, 60) -- with a timeout: nil, no warning
if not (found and found:IsA("RemoteEvent")) then
	return -- the server did not start the test corner
end
local remote: RemoteEvent = found

local TOGGLE_KEY = Enum.KeyCode.Home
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
	Zombie = "Zombie",
	SkeletonArcher = "Skelett-Schütze",
	OrcShaman = "Ork-Schamane",
	ShadowCultist = "Schatten-Kultist",
	Necromancer = "Nekromant",
	AxeKnight = "Axt-Ritter",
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
panel.Visible = false
panel.Active = true -- clicks on the panel do not reach the world
panel.Parent = gui
CollectionService:AddTag(panel, CURSOR_TAG) -- set once; only Visible is toggled

-- Shown while the panel is hidden, below the hint of the weapon picker.
local hint = Instance.new("TextLabel")
hint.Name = "Hint"
hint.Position = UDim2.new(0, 14, 0.5, 20)
hint.Size = UDim2.fromOffset(160, 20)
hint.BackgroundTransparency = 1
hint.Font = Enum.Font.GothamMedium
hint.TextSize = 12
hint.TextColor3 = Color3.fromRGB(235, 235, 235)
hint.TextStrokeTransparency = 0.6
hint.TextXAlignment = Enum.TextXAlignment.Left
hint.Text = "Pos1: Testecke"
hint.Parent = gui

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
title.Text = "Kampf-Testecke\nPos1: Menü ausblenden, dann kämpfen"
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

local function send(caption: string, kind: string, id: string)
	button(caption, function()
		remote:FireServer(kind, id)
	end)
end

heading("Ort")
send("Zur Testecke", "travel", "enter")
send("Zurück", "travel", "back")
heading("Volk")
for _, id in ArenaRules.RACES do
	send(RACE_LABELS[id] or id, "race", id)
end
heading("Gegner (vor dir)")
for _, id in ArenaRules.ENEMIES do
	send(ENEMY_LABELS[id] or id, "enemy", id)
end
heading("Sonstiges")
for _, id in ArenaRules.ACTIONS do
	send(ENEMY_LABELS[id] or id, "enemy", id)
end
heading("Waffen: Taste U")

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == TOGGLE_KEY then
		panel.Visible = not panel.Visible
		hint.Visible = not panel.Visible
	end
end)

gui.Parent = player:WaitForChild("PlayerGui")
