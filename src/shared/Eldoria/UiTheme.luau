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
	mana = { 92, 142, 236 }, -- same blue as the mana slot kind (SlotKinds)
	-- Frame ornaments (panel outer stroke, inner line, corner diamonds).
	bronze = { 150, 108, 58 },
	bronzeDark = { 84, 58, 30 },
	bronzeLight = { 205, 160, 92 },
} :: { [string]: Rgb }

-- Navy and gold of the race UI kit (inventory, equipment, loot and hideout windows; src/client/UiRaceSkin.luau).
-- window, cell and button are the opaque backgrounds under the art; the other colours are text on them.
UiTheme.kitPalette = {
	window = { 34, 39, 60 },
	cell = { 43, 48, 74 },
	button = { 38, 46, 84 },
	gold = { 240, 200, 110 },
	text = { 251, 240, 212 },
	textDim = { 192, 190, 204 },
	good = { 185, 220, 140 },
	bad = { 255, 150, 138 },
} :: { [string]: Rgb }

-- Same names, same order as src/server/ItemRules.luau Rarities (a test checks the parity).
UiTheme.rarities = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }

-- Border and glow colours: the exact WoW item-quality colours.
UiTheme.rarityColors = {
	Common = { 255, 255, 255 }, -- #ffffff
	Uncommon = { 30, 255, 0 }, -- #1eff00
	Rare = { 0, 112, 221 }, -- #0070dd
	Epic = { 163, 53, 238 }, -- #a335ee
	Legendary = { 255, 128, 0 }, -- #ff8000
} :: { [string]: Rgb }

-- Text (item names) uses lightened tokens: the exact border colours are too dark for text on dark panels.
UiTheme.rarityTextColors = {
	Common = { 255, 255, 255 },
	Uncommon = { 80, 255, 60 },
	Rare = { 95, 170, 255 },
	Epic = { 200, 130, 255 },
	Legendary = { 255, 150, 40 },
} :: { [string]: Rgb }

-- Pips (small squares in a cell corner) make the rarity readable without colour: 0 for Common up to 4.
UiTheme.rarityPips = {
	Common = 0,
	Uncommon = 1,
	Rare = 2,
	Epic = 3,
	Legendary = 4,
} :: { [string]: number }

-- Capacity bar fill per level (UiLayout.capacitySummary): normal, warning from 80%, full at 100%.
-- The bar text carries the level too ("FULL"), so colour is never the only signal.
UiTheme.capacityColors = {
	normal = { 110, 190, 100 },
	warning = { 230, 170, 60 },
	full = { 200, 70, 60 },
} :: { [string]: Rgb }

-- Unknown levels count as normal.
function UiTheme.capacityColor(level: any): Rgb
	if type(level) == "string" and UiTheme.capacityColors[level] ~= nil then
		return UiTheme.capacityColors[level]
	end
	return UiTheme.capacityColors.normal
end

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

-- Unknown or non-string rarities count as Common everywhere.
local function knownRarity(rarity: any): string
	if type(rarity) == "string" and UiTheme.rarityColors[rarity] ~= nil then
		return rarity
	end
	return "Common"
end

function UiTheme.rarityColor(rarity: any): Rgb
	return UiTheme.rarityColors[knownRarity(rarity)]
end

function UiTheme.rarityTextColor(rarity: any): Rgb
	return UiTheme.rarityTextColors[knownRarity(rarity)]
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

---------------------------------------------------------------------------------------------------
-- Cell styling (owner of the rarity cell look; UiKit.styleCell is the only applier)
---------------------------------------------------------------------------------------------------

UiTheme.cellStates = { "normal", "hover", "selected", "locked" }

local GLOW_THICKNESS = 2
local SELECTED_RING_THICKNESS = 1

-- State drives thickness, glow and the inner ring only; rarity drives colour and pips.
local stateStyles =
	{
		normal = { thickness = 2, glow = 0.88, inner = false, borderTransparency = 0 },
		hover = { thickness = 2, glow = 0.65, inner = false, borderTransparency = 0 },
		selected = { thickness = 3, glow = 0.55, inner = true, borderTransparency = 0 },
		locked = { thickness = 1, glow = 1, inner = false, borderTransparency = 0.6 },
	} :: { [string]: { thickness: number, glow: number, inner: boolean, borderTransparency: number } }

local function knownState(state: any): string
	if type(state) == "string" and stateStyles[state] ~= nil then
		return state
	end
	return "normal"
end

export type CellStyle = {
	rarity: string,
	state: string,
	borderColor: Rgb,
	glowColor: Rgb,
	innerColor: Rgb,
	textColor: Rgb,
	thickness: number,
	borderTransparency: number,
	glowTransparency: number,
	glowThickness: number,
	innerRing: boolean,
	pips: number,
}

function UiTheme.cellStyle(rarity: any, state: any): CellStyle
	local name = knownRarity(rarity)
	local stateName = knownState(state)
	local s = stateStyles[stateName]
	return {
		rarity = name,
		state = stateName,
		borderColor = UiTheme.rarityColors[name],
		glowColor = UiTheme.rarityColors[name],
		innerColor = UiTheme.palette.accent,
		textColor = UiTheme.rarityTextColors[name],
		thickness = s.thickness,
		borderTransparency = s.borderTransparency,
		glowTransparency = s.glow,
		glowThickness = GLOW_THICKNESS,
		innerRing = s.inner,
		pips = UiTheme.rarityPips[name],
	}
end

export type Ring = { name: string, inset: number, thickness: number }

-- Rings of a cell. Each ring is a transparent frame inset by `inset` px from the cell edge whose UIStroke
-- (Border mode) is drawn OUTSIDE that frame, so the ring occupies [inset - thickness, inset]. Every ring
-- therefore lies inside the cell footprint and never reaches the neighbouring cell.
function UiTheme.cellRings(state: any): { Ring }
	local s = UiTheme.cellStyle("Common", state)
	local rings: { Ring } = {
		{ name = "RarityBorder", inset = s.thickness, thickness = s.thickness },
		{ name = "RarityGlow", inset = s.thickness + s.glowThickness, thickness = s.glowThickness },
	}
	if s.innerRing then
		table.insert(rings, {
			name = "RaritySelected",
			inset = s.thickness + s.glowThickness + SELECTED_RING_THICKNESS,
			thickness = SELECTED_RING_THICKNESS,
		})
	end
	return rings
end

-- How far (px) the outermost ring pokes out of the cell; derived from the rings, 0 when they are inside.
function UiTheme.strokeOverflow(state: any): number
	local overflow = 0
	for _, ring in ipairs(UiTheme.cellRings(state)) do
		overflow = math.max(overflow, ring.thickness - ring.inset)
	end
	return overflow
end

export type Pip = { x: number, y: number, size: number }

local PIP_GAP = 1
local PIP_MARGIN = 4

-- Positions (px from the cell's top-left) of `count` pips in a 2x2 block in the top-right corner.
-- `side` sets the pip size (the cell's short side); `width` (default side) places the block.
function UiTheme.pipLayout(side: number, count: number, width: number?): { Pip }
	local pips: { Pip } = {}
	local size = math.max(3, math.floor(side / 10))
	local w = width or side
	local blockW = 2 * size + PIP_GAP
	local x0 = w - PIP_MARGIN - blockW
	local n = math.clamp(math.floor(count), 0, 4)
	for i = 0, n - 1 do
		table.insert(pips, {
			x = x0 + (i % 2) * (size + PIP_GAP),
			y = PIP_MARGIN + math.floor(i / 2) * (size + PIP_GAP),
			size = size,
		})
	end
	return pips
end

return UiTheme
