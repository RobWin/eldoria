--[[
	Eldoria - Studio-only weapon picker, client side (docs/WEAPON-ITEM-DESIGN.md, "Weapon picker").
	U opens the panel: a tab per weapon type, a scrolling list, three enemy buttons and the last answer of the server.
	The client sends only an id. Outside Studio it stops at once, and there is no remote.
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

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local TestPicker = require(Eldoria:WaitForChild("TestPicker"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local UiKit = require(script.Parent:WaitForChild("UiKit"))
local remote = ReplicatedStorage:WaitForChild(TestPicker.REMOTE)

local player = Players.LocalPlayer
local palette = UiTheme.palette
local color = UiKit.color
local catalog = TestPicker.catalog(ItemData.Items, Adapter.STARTER_TOOLS)

local function text(key, args)
	return Loc.format("picker." .. key, args, player.LocaleId) or key
end

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaTestPicker"
gui.ResetOnSpawn = false
gui.DisplayOrder = 26 -- above the DevShop window
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function label(parent, name, position, size, rgb)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Position = position
	l.Size = size
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamMedium
	l.TextSize = 14
	l.TextColor3 = color(rgb)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Text = ""
	l.ZIndex = 5
	l.Parent = parent
	return l
end

local function button(parent, name, caption, size, onClick)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = size
	b.BackgroundColor3 = color(palette.panelLight)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextSize = 13
	b.TextColor3 = color(palette.text)
	b.Text = caption
	b.ZIndex = 5
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, UiTheme.sizes.cornerPanel)
	corner.Parent = b
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

local function area(class, parent, name, position, size)
	local frame = Instance.new(class)
	frame.Name = name
	frame.Position = position
	frame.Size = size
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = 4
	frame.Parent = parent
	return frame
end

local hint =
	label(gui, "Hint", UDim2.new(0, 14, 0.5, 0), UDim2.fromOffset(160, 20), palette.textDim or palette.text)
hint.TextSize = 12
hint.Text = text("hint", { key = TestPicker.KEY })

local panel, content = UiKit.panel({
	parent = gui,
	name = "TestPickerPanel",
	title = text("title"),
	size = UDim2.fromOffset(460, 470),
	position = UDim2.fromScale(0.5, 0.5),
	anchorPoint = Vector2.new(0.5, 0.5),
	visible = false,
})
panel.Active = true -- clicks on the panel do not reach the world
CollectionService:AddTag(panel, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)

local tabs = area("Frame", content, "Tabs", UDim2.fromOffset(12, 10), UDim2.new(1, -24, 0, 62))
local tabGrid = Instance.new("UIGridLayout")
tabGrid.CellSize = UDim2.new(0.2, -6, 0, 28)
tabGrid.CellPadding = UDim2.fromOffset(6, 6)
tabGrid.SortOrder = Enum.SortOrder.LayoutOrder
tabGrid.Parent = tabs

local list = area("ScrollingFrame", content, "List", UDim2.fromOffset(12, 80), UDim2.new(1, -24, 1, -160))
list.ScrollBarThickness = 6
list.CanvasSize = UDim2.new()
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 4)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = list

local status = label(content, "Status", UDim2.new(0, 14, 1, -74), UDim2.new(1, -28, 0, 20), palette.accent)

local enemies = area("Frame", content, "Enemies", UDim2.new(0, 12, 1, -46), UDim2.new(1, -24, 0, 34))
local enemyGrid = Instance.new("UIGridLayout")
enemyGrid.CellSize = UDim2.new(1 / 3, -6, 1, 0)
enemyGrid.CellPadding = UDim2.fromOffset(6, 0)
enemyGrid.SortOrder = Enum.SortOrder.LayoutOrder
enemyGrid.Parent = enemies

local function request(id)
	status.TextColor3 = color(palette.text)
	status.Text = "..."
	remote:FireServer(id)
end

local function nameOf(id)
	local item = ItemData.Get(id)
	return if item then item.Name else text("action_" .. id)
end

local tabButtons = {}
local function showGroup(group)
	for name, tab in pairs(tabButtons) do
		tab.TextColor3 = color(if name == group then palette.accent else palette.text)
	end
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("GuiButton") then
			child:Destroy()
		end
	end
	list.CanvasPosition = Vector2.zero
	for index, entry in ipairs(catalog) do
		if entry.group == group then
			local caption = nameOf(entry.id)
			if entry.unused then
				caption ..= " " .. text("unused")
			end
			local row = button(list, entry.id, "", UDim2.new(1, -10, 0, 38), function()
				request(entry.id)
			end)
			row.LayoutOrder = index
			local icon = area("Frame", row, "Icon", UDim2.fromOffset(4, 3), UDim2.fromOffset(32, 32))
			UiKit.drawIcon(icon, entry.id)
			label(row, "Name", UDim2.fromOffset(44, 0), UDim2.new(1, -50, 1, 0), palette.text).Text = caption
		end
	end
end

local firstGroup = nil
for index, group in ipairs(TestPicker.GROUPS) do
	local tab = button(tabs, group, text("group_" .. group), UDim2.new(), function()
		showGroup(group)
	end)
	tab.LayoutOrder = index
	tabButtons[group] = tab
	firstGroup = firstGroup or group
end
for index, action in ipairs(TestPicker.ACTIONS) do
	button(enemies, action, nameOf(action), UDim2.new(), function()
		request(action)
	end).LayoutOrder =
		index
end
showGroup(firstGroup)

remote.OnClientEvent:Connect(function(ok, code, id)
	status.TextColor3 = color(if ok then palette.success else palette.danger)
	status.Text = (if id then nameOf(id) .. ": " else "") .. text(code)
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.KeyCode ~= Enum.KeyCode[TestPicker.KEY] then
		return
	end
	panel.Visible = not panel.Visible
end)

gui.Parent = player:WaitForChild("PlayerGui")
