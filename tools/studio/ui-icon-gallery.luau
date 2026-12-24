--[[
	Studio-only UI icon gallery (paste-in script; not shipped and not part of the Rojo tree).

	How to run: start a Play session in a DISPOSABLE test place (never the live place) so the code
	synced from Rojo exists, then execute this script in the CLIENT datamodel (for example with the
	Studio MCP execute_luau tool targeting the client). It requires the UiKit ModuleScript from
	StarterPlayerScripts (PlayerScripts) and builds a ScreenGui "UiIconGallery" in PlayerGui showing
	every item icon at 64px, a few icons at 32/48/96, the five rarity borders with pips, the cell states, a 3x3 block of adjacent cells, a sample tooltip and
	sample bars. Run it again to rebuild; delete the ScreenGui to remove it.
	It draws only with Frames: no asset ids, no uploads, no remotes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
assert(player, "Run this in the client datamodel.")
local playerGui = player:WaitForChild("PlayerGui")
local playerScripts = player:WaitForChild("PlayerScripts")

local kitModule = playerScripts:WaitForChild("UiKit", 10)
assert(kitModule, "UiKit not found in PlayerScripts; is the Rojo code synced?")
local UiKit = require(kitModule)

local shared = ReplicatedStorage:WaitForChild("Eldoria", 10)
local ItemData = require(shared:WaitForChild("ItemData", 10))
local UiTheme = require(shared:WaitForChild("UiTheme", 10))

local old = playerGui:FindFirstChild("UiIconGallery")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "UiIconGallery"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 50
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- UiKit layers (icon, cooldown, count) rely on Sibling ordering
gui.Parent = playerGui

local panel, content = UiKit.panel({
	parent = gui,
	name = "GalleryPanel",
	title = "Eldoria UI icon gallery",
	size = UDim2.fromOffset(980, 760),
	position = UDim2.fromScale(0.5, 0.5),
	anchorPoint = Vector2.new(0.5, 0.5),
})

local function caption(parent, text, x, y, w)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamMedium
	l.TextSize = 11
	l.TextColor3 = UiKit.color(UiTheme.palette.textDim)
	l.TextWrapped = true
	l.Text = text
	l.Size = UDim2.fromOffset(w, 28)
	l.Position = UDim2.fromOffset(x, y)
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.Parent = parent
	return l
end

-- Section 1: all items at 64px.
local ids = {}
for id in pairs(ItemData.Items) do
	table.insert(ids, id)
end
table.sort(ids)

local cellW, cellH = 84, 104
local columns = 8
for i, id in ipairs(ids) do
	local col = (i - 1) % columns
	local row = (i - 1) // columns
	local x = 12 + col * cellW
	local y = 10 + row * cellH
	local def = ItemData.Items[id]
	local slot = UiKit.slot({
		parent = content,
		name = id,
		size = UDim2.fromOffset(64, 64),
		position = UDim2.fromOffset(x, y),
	})
	slot.setItem(id, def.rarity)
	slot.setCount(i * 7)
	caption(content, id, x - 6, y + 68, 76)
end

-- Section 2: size study (32/48/96) on the right.
local sx = 690
caption(content, "Sizes 32 / 48 / 96", sx, 6, 200)
local studyIds = { "IronSword", "StoneAxe", "WaterFlask" }
for r, id in ipairs(studyIds) do
	local y = 34 + (r - 1) * 110
	local px = sx
	for _, size in ipairs({ 32, 48, 96 }) do
		local slot = UiKit.slot({
			parent = content,
			name = id .. size,
			size = UDim2.fromOffset(size, size),
			position = UDim2.fromOffset(px, y),
		})
		slot.setItem(id)
		px += size + 10
	end
end

-- Section 3: rarity borders, selected, cooldown and key label.
local ry = 560
caption(content, "Rarity borders / selected / cooldown", 12, ry - 24, 400)
for i, rarity in ipairs(UiTheme.rarities) do
	local slot = UiKit.slot({
		parent = content,
		name = "Rarity" .. rarity,
		size = UDim2.fromOffset(64, 64),
		position = UDim2.fromOffset(12 + (i - 1) * 76, ry),
		keyLabel = tostring(i),
	})
	slot.setItem("IronSword", rarity)
	caption(content, rarity, 6 + (i - 1) * 76, ry + 68, 76)
end
local selectedSlot = UiKit.slot({
	parent = content,
	size = UDim2.fromOffset(64, 64),
	position = UDim2.fromOffset(12 + 5 * 76, ry),
	keyLabel = "6",
})
selectedSlot.setItem("Bread", "Common")
selectedSlot.setCount(12)
selectedSlot.setSelected(true)
caption(content, "Selected", 6 + 5 * 76, ry + 68, 76)
local cooldownSlot = UiKit.slot({
	parent = content,
	size = UDim2.fromOffset(64, 64),
	position = UDim2.fromOffset(12 + 6 * 76, ry),
	keyLabel = "7",
})
cooldownSlot.setItem("ElderStaff", "Rare")
cooldownSlot.setCooldown(0.6)
caption(content, "Cooldown 60%", 6 + 6 * 76, ry + 68, 76)

-- Cell states on plain frames (UiKit.styleCell): the same Rare cell in each state.
local function cell(parent, name, x, y, side)
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = UDim2.fromOffset(side, side)
	f.Position = UDim2.fromOffset(x, y)
	f.BackgroundColor3 = UiKit.color(UiTheme.palette.panel)
	f.BorderSizePixel = 0
	f.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = f
	return f
end
caption(content, "States: normal / hover / selected / locked (Rare)", 700, 372, 260)
for i, state in ipairs(UiTheme.cellStates) do
	local f = cell(content, "State" .. state, 700 + (i - 1) * 62, 404, 52)
	UiKit.styleCell(f, "Rare", state, { corner = 5 })
end

-- Pips 0..4 by rarity and a 3x3 block of adjacent cells (gap 2) with mixed rarities and states.
caption(content, "3x3 adjacent cells, gap 2: the rings stay inside each cell", 700, 470, 260)
local mixed = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Rare", "Epic", "Common", "Legendary" }
local mixedStates =
	{ "normal", "normal", "hover", "selected", "normal", "locked", "normal", "normal", "normal" }
for i = 1, 9 do
	local col = (i - 1) % 3
	local row = (i - 1) // 3
	local f = cell(content, "Mixed" .. i, 700 + col * 54, 502 + row * 54, 52)
	UiKit.styleCell(f, mixed[i], mixedStates[i], { corner = 5 })
end

-- Section 4: tooltip and bars.
local tip = UiKit.tooltip({ parent = content, width = 220 })
tip.setItem("ElderStaff", { "Sample extra line" })
tip.frame.Position = UDim2.fromOffset(470, 430)
tip.show()

local bars = {
	{ "Health", UiTheme.palette.health, 0.8, "80 / 100" },
	{ "Hunger", UiTheme.palette.hunger, 0.55, "55" },
	{ "Thirst", UiTheme.palette.thirst, 0.3, "30" },
	{ "Energy", UiTheme.palette.energy, 1, "100" },
}
for i, spec in ipairs(bars) do
	local bar = UiKit.bar({
		parent = content,
		label = spec[1],
		color = spec[2],
		size = UDim2.fromOffset(190, 18),
		position = UDim2.fromOffset(545, 600 + (i - 1) * 26),
	})
	bar.setFraction(spec[3], spec[4])
end

print(string.format("[UiIconGallery] built with %d icons; panel %s", #ids, panel.Name))
