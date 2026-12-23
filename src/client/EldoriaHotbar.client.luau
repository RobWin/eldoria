--[[
	Eldoria – Quick-select hotbar (client presentation)
	INTERIM slice toward issue #33. Keys 1-N select a slot, R / F cycle backwards / forwards
	(B is the inventory, E a world prompt, the mouse wheel zooms the camera), tap a slot on touch.
	The server owns the state; this script only sends intents and renders what the server syncs.
	The default CoreGui Backpack is disabled because this hotbar replaces it and the server
	auto-assigns every owned Tool; it is re-enabled if the server reports more tools than slots.

	Restyle (UI slice U2): slots are UiKit slots (code-drawn icon, rarity border, key label, selected
	highlight) with a transparent TextButton on top for clicks and a hover tooltip. The payload has
	no counts and the client has no cooldown source, so neither is shown.

	Load order: inputs, the state handler and the Backpack tail run synchronously as before. UiKit is
	loaded afterwards in a task.spawn; the latest payload is stored and drawn once UiKit is ready.
	Fallback: if UiKit cannot load (kitFailed) the CoreGui Backpack is re-enabled, the state handler and
	the tail never hide it again, and the 1-9 keys are not bound here, so the Backpack keeps its own
	keys and they are not doubled. R/F cycling still works.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local UiLayout = require(ReplicatedStorage.Eldoria.UiLayout)
local GameMode = require(ReplicatedStorage.Eldoria.GameMode)
local SURVIVAL = GameMode.rules(GameMode.CURRENT).survival
local remotes = ReplicatedStorage.Eldoria:WaitForChild("HotbarRemotes")
local selectRemote = remotes:WaitForChild("SelectSlot")
local cycleRemote = remotes:WaitForChild("CycleSlot")
local requestRemote = remotes:WaitForChild("RequestState")
local stateRemote = remotes:WaitForChild("HotbarState")

local player = Players.LocalPlayer

local ACCENT = Color3.fromRGB(200, 170, 90)

local KEY_CODES = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
	Enum.KeyCode.Nine,
}

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaHotbar"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same setting as the Survival and Sprint HUD
gui.Parent = player:WaitForChild("PlayerGui")

local bar = Instance.new("Frame")
bar.Name = "Bar"
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.BackgroundTransparency = 1
bar.Parent = gui
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.Padding = UDim.new(0, UiLayout.HOTBAR_GAP)
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = bar

local nameLabel = Instance.new("TextLabel")
nameLabel.Name = "SelectedName"
nameLabel.AnchorPoint = Vector2.new(0.5, 1)
nameLabel.BackgroundTransparency = 1
nameLabel.TextColor3 = ACCENT
nameLabel.TextStrokeTransparency = 0.5
nameLabel.Font = Enum.Font.GothamBold
nameLabel.Text = ""
nameLabel.Parent = gui

-- UiKit state. Nothing below may index UiKit unless kitReady is true.
local UiKit = nil
local kitReady = false
local kitFailed = false
local tooltip = nil

local slots = {} -- UiKit slot objects, [index] = slot
local shownItem = {} -- [index] = item id currently drawn in that slot (nil = empty)
local current = { size = 0, slots = {}, selected = 0, overflow = false }
local hovered = 0 -- slot index under the mouse, 0 = none

local function viewportSize()
	local camera = Workspace.CurrentCamera
	return camera and camera.ViewportSize or Vector2.new(1280, 720)
end

local function layoutBar()
	local hud =
		UiLayout.hud(viewportSize().X, math.max(current.size, 1), UserInputService.TouchEnabled, SURVIVAL)
	bar.Size = UDim2.fromOffset(hud.hotbarWidth, hud.slotSize)
	bar.Position = UDim2.new(0.5, 0, 1, -hud.hotbarBottom)
	nameLabel.Size = UDim2.fromOffset(UiLayout.NAME_LABEL_WIDTH, UiLayout.NAME_LABEL_HEIGHT)
	nameLabel.TextSize = UserInputService.TouchEnabled and 18 or 15
	nameLabel.Position = UDim2.new(0.5, 0, 1, -hud.nameBottom)
	for _, slot in ipairs(slots) do
		slot.frame.Size = UDim2.fromOffset(hud.slotSize, hud.slotSize)
	end
end

-- Item id for a payload slot value, or nil for an empty ("") / unknown entry.
local function itemAt(index)
	local itemId = current.slots[index]
	if type(itemId) == "string" and itemId ~= "" and ItemData.Get(itemId) then
		return itemId
	end
	return nil
end

local function updateTooltip()
	if not tooltip then
		return
	end
	local itemId = hovered > 0 and itemAt(hovered) or nil
	if itemId then
		tooltip.setItem(itemId)
		tooltip.show()
	else
		tooltip.hide()
	end
end

local function render()
	if not kitReady then
		return
	end
	for i, slot in ipairs(slots) do
		local itemId = itemAt(i)
		if shownItem[i] ~= itemId then
			shownItem[i] = itemId
			slot.setItem(itemId)
		end
		slot.setSelected(current.selected == i)
	end
	local selectedId = itemAt(current.selected)
	local selectedData = selectedId and ItemData.Get(selectedId) or nil
	nameLabel.Text = selectedData and selectedData.Name or ""
	updateTooltip()
end

local function moveTooltip()
	if not tooltip then
		return
	end
	local origin = gui.AbsolutePosition
	local view = gui.AbsoluteSize
	if view.X <= 0 or view.Y <= 0 then
		view = viewportSize()
	end
	-- GetMouseLocation is in full-screen pixels; the GUI origin sits below the top bar (DeviceSafeInsets
	-- makes AbsolutePosition negative by the inset), so remove the inset before subtracting the origin.
	local mouse = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
	tooltip.moveTo(mouse.X - origin.X, mouse.Y - origin.Y, view.X, view.Y)
end

local function rebuild()
	for _, slot in ipairs(slots) do
		slot.destroy()
	end
	table.clear(slots)
	table.clear(shownItem)
	hovered = 0
	for i = 1, current.size do
		local slot = UiKit.slot({
			parent = bar,
			name = "Slot" .. i,
			layoutOrder = i,
			keyLabel = UiLayout.slotKeyLabel(i),
		})
		-- Transparent click/hover surface above the slot's own children (their ZIndex is at most 8).
		local button = Instance.new("TextButton")
		button.Name = "Hit"
		button.Size = UDim2.fromScale(1, 1)
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.AutoButtonColor = false
		button.Text = ""
		button.ZIndex = 9
		button.Parent = slot.frame
		button.Activated:Connect(function()
			selectRemote:FireServer(i)
			-- Touch has no MouseLeave: drop the tooltip on tap so it cannot stay up.
			if UserInputService.TouchEnabled then
				hovered = 0
				updateTooltip()
			end
		end)
		button.MouseEnter:Connect(function()
			hovered = i
			updateTooltip()
			moveTooltip()
		end)
		button.MouseMoved:Connect(function()
			if hovered == i then
				moveTooltip()
			end
		end)
		button.MouseLeave:Connect(function()
			if hovered == i then
				hovered = 0
				updateTooltip()
			end
		end)
		slots[i] = slot
	end
	layoutBar()
end

stateRemote.OnClientEvent:Connect(function(newState)
	if type(newState) ~= "table" or type(newState.slots) ~= "table" or type(newState.size) ~= "number" then
		return
	end
	local resized = newState.size ~= current.size
	current = newState
	if resized and kitReady then
		local ok, err = pcall(rebuild)
		if not ok then
			warn("[EldoriaHotbar] rebuild failed: " .. tostring(err))
		end
	end
	-- Hide the default Backpack only while every tool fits on the hotbar (never in fallback mode).
	if not kitFailed then
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, newState.overflow == true)
	end
	render()
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	-- In fallback mode the re-enabled Backpack owns the 1-9 keys; do not double them.
	if not kitFailed then
		for slot, keyCode in ipairs(KEY_CODES) do
			if input.KeyCode == keyCode and slot <= current.size then
				selectRemote:FireServer(slot)
				return
			end
		end
	end
	-- R/F on keyboard, shoulder buttons on gamepad (replaces the CoreGui Backpack gamepad switching).
	if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonL1 then
		cycleRemote:FireServer(-1)
	elseif input.KeyCode == Enum.KeyCode.F or input.KeyCode == Enum.KeyCode.ButtonR1 then
		cycleRemote:FireServer(1)
	end
end)

local function watchCamera()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutBar)
	end
end
watchCamera()
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	watchCamera()
	layoutBar()
end)

-- The default Backpack stays hidden until the server confirms there is no overflow.
if not kitFailed then
	pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, false)
end
requestRemote:FireServer()

-- UiKit loads last and asynchronously, so a slow or failed UI module can never delay input or the
-- state handler. On any failure the hotbar falls back to the default Backpack.
task.spawn(function()
	local ok, err = pcall(function()
		local module = script.Parent:WaitForChild("UiKit", 10)
		if not module then
			error("UiKit not found within 10s")
		end
		UiKit = require(module)
		tooltip = UiKit.tooltip({ parent = gui })
		rebuild()
		kitReady = true
		render()
	end)
	if not ok then
		kitFailed = true
		kitReady = false
		for _, slot in ipairs(slots) do
			slot.destroy()
		end
		table.clear(slots)
		if tooltip then
			tooltip.destroy()
			tooltip = nil
		end
		nameLabel.Text = ""
		warn("[Eldoria] Hotbar UI kit unavailable, using the default Backpack: " .. tostring(err))
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, true)
	end
end)
