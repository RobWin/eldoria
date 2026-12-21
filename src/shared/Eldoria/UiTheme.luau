--!strict
--[[
	Eldoria UI theme: pure data (no Roblox types). Colours are {r, g, b} integer tables (0-255);
	the client UiKit converts them. Rarity is display-only (borders and tooltip name colour).
]]

export type Rgb = { number }

local UiTheme = {}

UiTheme.palette = {
	background = { 35, 30, 25 }, -- dark wood
	backgroundDeep = { 24, 20, 16 },
	panel = { 42, 36, 30 },
	panelLight = { 58, 50, 41 },
	border = { 120, 112, 100 }, -- worn metal
	borderDark = { 70, 64, 56 },
	accent = { 200, 170, 90 }, -- gold
	text = { 235, 228, 215 },
	textDim = { 160, 150, 135 },
	danger = { 200, 70, 60 },
	success = { 110, 190, 100 },
	health = { 200, 60, 55 },
	hunger = { 210, 140, 60 },
	thirst = { 70, 150, 220 },
	energy = { 230, 200, 70 },
} :: { [string]: Rgb }

UiTheme.rarities = { "Common", "Uncommon", "Rare", "Epic" }

UiTheme.rarityColors = {
	Common = { 170, 165, 155 },
	Uncommon = { 110, 200, 90 },
	Rare = { 70, 150, 240 },
	Epic = { 175, 90, 230 },
} :: { [string]: Rgb }

UiTheme.sizes = {
	slot = 56,
	slotGap = 6,
	panelPadding = 10,
	titleBarHeight = 28,
	barHeight = 14,
	cornerSlot = 6,
	cornerPanel = 8,
	cornerBar = 4,
	strokeThin = 1,
	strokeSlot = 2,
	strokePanel = 2,
	tooltipWidth = 220,
	tooltipMargin = 12,
} :: { [string]: number }

UiTheme.fonts = {
	bold = "GothamBold",
	medium = "GothamMedium",
	regular = "Gotham",
} :: { [string]: string }

function UiTheme.rarityColor(rarity: any): Rgb
	if type(rarity) == "string" then
		local found = UiTheme.rarityColors[rarity]
		if found then
			return found
		end
	end
	return UiTheme.rarityColors.Common
end

local function linear(channel: number): number
	local c = channel / 255
	if c <= 0.03928 then
		return c / 12.92
	end
	return ((c + 0.055) / 1.055) ^ 2.4
end

local function luminance(rgb: Rgb): number
	return 0.2126 * linear(rgb[1]) + 0.7152 * linear(rgb[2]) + 0.0722 * linear(rgb[3])
end

-- WCAG contrast ratio, 1 (none) to 21 (black on white).
function UiTheme.contrastRatio(a: Rgb, b: Rgb): number
	local la, lb = luminance(a), luminance(b)
	local hi, lo = math.max(la, lb), math.min(la, lb)
	return (hi + 0.05) / (lo + 0.05)
end

return UiTheme
