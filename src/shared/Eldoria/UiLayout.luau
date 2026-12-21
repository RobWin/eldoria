--!strict
-- Pure UI layout maths (no Roblox types): grid cells, bar fractions, tooltip placement, labels.

local UiLayout = {}

local function finite(x: any): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

-- 0..1, NaN/inf/non-number safe (NaN, -inf and negatives -> 0; +inf -> 1).
function UiLayout.clampFraction(x: any): number
	if type(x) ~= "number" or x ~= x then
		return 0
	end
	if x >= 1 then
		return 1
	end
	if x <= 0 then
		return 0
	end
	return x
end

function UiLayout.barFraction(value: any, max: any): number
	if not finite(value) or not finite(max) or (max :: number) <= 0 then
		return 0
	end
	return UiLayout.clampFraction((value :: number) / (max :: number))
end

-- index is 1-based; row-major. Columns below 1 are treated as 1.
function UiLayout.gridCell(
	index: number,
	columns: number,
	cellSize: number,
	gap: number
): { col: number, row: number, x: number, y: number }
	local cols = math.max(1, math.floor(if finite(columns) then columns else 1))
	local i = math.max(1, math.floor(if finite(index) then index else 1)) - 1
	local col = i % cols
	local row = i // cols
	local step = cellSize + gap
	return { col = col, row = row, x = col * step, y = row * step }
end

function UiLayout.gridRows(count: number, columns: number): number
	local cols = math.max(1, math.floor(if finite(columns) then columns else 1))
	local n = math.max(0, math.floor(if finite(count) then count else 0))
	return (n + cols - 1) // cols
end

-- Top-left position that keeps the tooltip fully inside the viewport. The tooltip sits right/below the
-- cursor and flips left/up near the right/bottom edges; the result is finally clamped inside the view.
function UiLayout.tooltipPosition(
	mouseX: number,
	mouseY: number,
	tipW: number,
	tipH: number,
	viewW: number,
	viewH: number,
	margin: number
): { x: number, y: number }
	local m = if finite(margin) then math.max(0, margin) else 0
	local mx = if finite(mouseX) then mouseX else 0
	local my = if finite(mouseY) then mouseY else 0
	-- Non-finite sizes are treated as empty so the result is always a finite position.
	local tw = if finite(tipW) then math.max(0, tipW) else 0
	local th = if finite(tipH) then math.max(0, tipH) else 0
	local vw = if finite(viewW) then math.max(0, viewW) else 0
	local vh = if finite(viewH) then math.max(0, viewH) else 0
	local x = mx + m
	local y = my + m
	if x + tw > vw then
		x = mx - m - tw
	end
	if y + th > vh then
		y = my - m - th
	end
	x = math.max(0, math.min(x, vw - tw))
	y = math.max(0, math.min(y, vh - th))
	return { x = x, y = y }
end

---------------------------------------------------------------------------------------------------
-- HUD layout (pixels from the bottom edge). One source for the hotbar, the Hunger/Thirst bars and the
-- stamina bar so the three HUD scripts cannot drift into each other.
---------------------------------------------------------------------------------------------------

-- The Inventory/Crafting toggle buttons are OWNED by EldoriaClient (two 120x36 buttons at x = 14 and
-- x = 142, 14 px above the bottom, default screen insets). These numbers only mirror them so the HUD
-- can keep clear; if EldoriaClient moves the buttons, update them here and the overlap test follows.
UiLayout.HUD_LEFT = 14
UiLayout.BUTTON_ROW_BOTTOM = 14
UiLayout.BUTTON_ROW_HEIGHT = 36
UiLayout.BUTTON_ROW_LEFT = 14
UiLayout.BUTTON_ROW_RIGHT = 262 -- 14 + 120 + 8 + 120

UiLayout.HOTBAR_BOTTOM = 12
UiLayout.HOTBAR_GAP = 6
UiLayout.HOTBAR_BASE = 54
UiLayout.HOTBAR_BASE_TOUCH = 64
UiLayout.HOTBAR_MIN = 32
UiLayout.NAME_LABEL_WIDTH = 300
UiLayout.NAME_LABEL_HEIGHT = 20
UiLayout.NAME_LABEL_GAP = 6 -- between the hotbar top and the label bottom

UiLayout.NEEDS_BOTTOM = 58
UiLayout.NEEDS_BAR_WIDTH = 180
UiLayout.NEEDS_BAR_HEIGHT = 16
UiLayout.NEEDS_GAP = 4
UiLayout.STAMINA_GAP = 4 -- between the Hunger/Thirst block and the stamina bar
UiLayout.STAMINA_BAR_HEIGHT = 12

export type Block = { left: number, right: number, bottom: number, top: number }

-- Hotbar slot size: 54 (64 on touch), shrunk so the row fits 94% of the width, never below 32.
function UiLayout.hotbarSlotSize(viewW: number, count: number, touch: boolean): number
	local base = if touch then UiLayout.HOTBAR_BASE_TOUCH else UiLayout.HOTBAR_BASE
	local n = math.max(1, math.floor(if finite(count) then count else 1))
	local w = if finite(viewW) then math.max(0, viewW) else 0
	local fit = math.floor((w * 0.94 - UiLayout.HOTBAR_GAP * (n - 1)) / n)
	return math.max(UiLayout.HOTBAR_MIN, math.min(base, fit))
end

-- Bottom offsets and sizes for every HUD block at the given viewport width. `blocks` holds each
-- block's rectangle in pixels from the left/bottom edge (hotbar and name label are centred).
function UiLayout.hud(
	viewW: number,
	count: number,
	touch: boolean,
	survival: boolean
): {
	slotSize: number,
	hotbarBottom: number,
	hotbarWidth: number,
	nameBottom: number,
	needsBottom: number,
	needsHeight: number,
	staminaBottom: number,
	blocks: { [string]: Block },
}
	local n = math.max(1, math.floor(if finite(count) then count else 1))
	local w = if finite(viewW) then math.max(0, viewW) else 0
	local slot = UiLayout.hotbarSlotSize(w, n, touch)
	local hotbarW = n * slot + (n - 1) * UiLayout.HOTBAR_GAP
	local nameBottom = UiLayout.HOTBAR_BOTTOM + slot + UiLayout.NAME_LABEL_GAP
	-- Hunger/Thirst block: absent (height 0, stamina sits at NEEDS_BOTTOM) unless survival is on.
	local needsHeight = if survival then 2 * UiLayout.NEEDS_BAR_HEIGHT + UiLayout.NEEDS_GAP else 0
	local staminaBottom = UiLayout.NEEDS_BOTTOM + (if survival then needsHeight + UiLayout.STAMINA_GAP else 0)
	local centre = w / 2
	local blocks: { [string]: Block } = {
		buttons = {
			left = UiLayout.BUTTON_ROW_LEFT,
			right = UiLayout.BUTTON_ROW_RIGHT,
			bottom = UiLayout.BUTTON_ROW_BOTTOM,
			top = UiLayout.BUTTON_ROW_BOTTOM + UiLayout.BUTTON_ROW_HEIGHT,
		},
		needs = {
			left = UiLayout.HUD_LEFT,
			right = UiLayout.HUD_LEFT + UiLayout.NEEDS_BAR_WIDTH,
			bottom = UiLayout.NEEDS_BOTTOM,
			top = UiLayout.NEEDS_BOTTOM + needsHeight,
		},
		stamina = {
			left = UiLayout.HUD_LEFT,
			right = UiLayout.HUD_LEFT + UiLayout.NEEDS_BAR_WIDTH,
			bottom = staminaBottom,
			top = staminaBottom + UiLayout.STAMINA_BAR_HEIGHT,
		},
		hotbar = {
			left = centre - hotbarW / 2,
			right = centre + hotbarW / 2,
			bottom = UiLayout.HOTBAR_BOTTOM,
			top = UiLayout.HOTBAR_BOTTOM + slot,
		},
		nameLabel = {
			left = centre - UiLayout.NAME_LABEL_WIDTH / 2,
			right = centre + UiLayout.NAME_LABEL_WIDTH / 2,
			bottom = nameBottom,
			top = nameBottom + UiLayout.NAME_LABEL_HEIGHT,
		},
	}
	return {
		slotSize = slot,
		hotbarBottom = UiLayout.HOTBAR_BOTTOM,
		hotbarWidth = hotbarW,
		nameBottom = nameBottom,
		needsBottom = UiLayout.NEEDS_BOTTOM,
		needsHeight = needsHeight,
		staminaBottom = staminaBottom,
		blocks = blocks,
	}
end

-- '' for 1 (or less), '2'..'999', then '1k' style (floor to one decimal below 10k, e.g. 1500 -> '1.5k').
function UiLayout.formatCount(n: any): string
	if not finite(n) then
		return ""
	end
	local v = math.floor(n :: number)
	if v <= 1 then
		return ""
	end
	if v <= 999 then
		return tostring(v)
	end
	if v < 10000 then
		local tenths = v // 100 -- 10..99
		if tenths % 10 == 0 then
			return string.format("%dk", tenths // 10)
		end
		return string.format("%d.%dk", tenths // 10, tenths % 10)
	end
	if v < 1000000 then
		return string.format("%dk", v // 1000)
	end
	return string.format("%dm", v // 1000000)
end

---------------------------------------------------------------------------------------------------
-- Character sheet and crafting (U3). Pure: no Roblox types.
---------------------------------------------------------------------------------------------------

UiLayout.SHEET_WIDTH = 480
UiLayout.SHEET_HEIGHT = 380
UiLayout.SHEET_MARGIN = 16
UiLayout.SHEET_HUD_GAP = 8 -- clear space between the sheet bottom and the highest HUD block

local MISSING_TEXT = "--"

-- Trimmed decimal text (at most 2 decimals) for a finite number, nil otherwise.
local function numberText(x: any): string?
	if not finite(x) then
		return nil
	end
	local text = string.format("%.2f", x :: number)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	return text
end

export type StatLine = { label: string, value: string }

-- Ordered label/value rows for the character sheet. A nil, NaN, infinite or wrongly typed field shows
-- '--', never an invented number. Fields: health, maxHealth, race (string), walkSpeed, damageMult,
-- harvestBonus, hunger, thirst, energy (the last three are percentages 0-100). Hunger and Thirst rows
-- exist only when `survival` is true (hardcore mode); Energy is always shown.
function UiLayout.statLines(fields: any, survival: boolean): { StatLine }
	local f: { [string]: any } = if type(fields) == "table" then fields else {}
	local function percent(x: any): string
		local t = numberText(if finite(x) then math.floor((x :: number) + 0.5) else nil)
		return if t then t .. "%" else MISSING_TEXT
	end
	local health = MISSING_TEXT
	if finite(f.health) and finite(f.maxHealth) and (f.maxHealth :: number) > 0 then
		health = (numberText(math.floor((f.health :: number) + 0.5)) :: string)
			.. " / "
			.. numberText(math.floor((f.maxHealth :: number) + 0.5)) :: string
	end
	local race = if type(f.race) == "string" and f.race ~= "" then f.race else MISSING_TEXT
	local speed = numberText(f.walkSpeed)
	local damage = numberText(f.damageMult)
	local harvest = numberText(f.harvestBonus)
	local lines: { StatLine } = {
		{ label = "Health", value = health },
		{ label = "Race", value = race },
		{ label = "Walk speed (base)", value = speed or MISSING_TEXT },
		{ label = "Damage", value = if damage then "x" .. damage else MISSING_TEXT },
		{ label = "Harvest bonus", value = if harvest then "+" .. harvest else MISSING_TEXT },
	}
	if survival then
		table.insert(lines, { label = "Hunger", value = percent(f.hunger) })
		table.insert(lines, { label = "Thirst", value = percent(f.thirst) })
	end
	table.insert(lines, { label = "Energy", value = percent(f.energy) })
	return lines
end

export type Rect = { x: number, y: number, w: number, h: number }

-- Centred character-sheet rectangle (top-left pixels) that keeps clear of every HUD block: its bottom
-- stays above the highest block of UiLayout.hud (+ gap). Clamped on small views, never negative.
function UiLayout.sheetRect(viewW: any, viewH: any, survival: boolean): Rect
	local w = if finite(viewW) then math.max(0, viewW :: number) else 0
	local h = if finite(viewH) then math.max(0, viewH :: number) else 0
	local blocks = UiLayout.hud(w, 6, false, survival).blocks
	local highest = 0
	for _, block in pairs(blocks) do
		highest = math.max(highest, block.top)
	end
	local margin = UiLayout.SHEET_MARGIN
	local availH = math.max(0, h - highest - UiLayout.SHEET_HUD_GAP - margin)
	local sheetH = math.min(UiLayout.SHEET_HEIGHT, availH)
	local sheetW = math.max(0, math.min(UiLayout.SHEET_WIDTH, w - 2 * margin))
	return {
		x = (w - sheetW) / 2,
		y = margin + (availH - sheetH) / 2,
		w = sheetW,
		h = sheetH,
	}
end

-- Camera distance (studs) that frames a box of sizeX x sizeY at the field of view (degrees). Always
-- finite and positive: bad sizes fall back to a person-sized box, bad fov to 35 degrees.
function UiLayout.viewportCameraDistance(sizeX: any, sizeY: any, fov: any): number
	local sx = if finite(sizeX) and (sizeX :: number) > 0 then sizeX :: number else 4
	local sy = if finite(sizeY) and (sizeY :: number) > 0 then sizeY :: number else 6
	local degrees = if finite(fov) then math.clamp(fov :: number, 10, 120) else 35
	local half = math.max(sx, sy) / 2
	return half / math.tan(math.rad(degrees) / 2) * 1.2 + 1
end

-- Recipe ids ordered by display name (ties by id). nameOf may return nil; the id is used then.
function UiLayout.recipeOrder(recipes: any, nameOf: any): { string }
	local order: { string } = {}
	if type(recipes) ~= "table" then
		return order
	end
	local names: { [string]: string } = {}
	for id in pairs(recipes :: { [any]: any }) do
		if type(id) == "string" then
			local name: any = nil
			if type(nameOf) == "function" then
				local ok, result = pcall(nameOf :: (string) -> any, id)
				if ok then
					name = result
				end
			end
			names[id] = if type(name) == "string" then name else id
			table.insert(order, id)
		end
	end
	table.sort(order, function(a: string, b: string): boolean
		if names[a] ~= names[b] then
			return names[a] < names[b]
		end
		return a < b
	end)
	return order
end

-- True only when the recipe has at least one valid ingredient and counts[id] covers each need.
-- Missing, NaN or non-number owned counts count as 0; a NaN/non-positive need makes it uncraftable.
function UiLayout.canCraft(recipe: any, counts: any): boolean
	if type(recipe) ~= "table" then
		return false
	end
	local ingredients = (recipe :: { [string]: any }).Ingredients
	if type(ingredients) ~= "table" then
		return false
	end
	local have: { [any]: any } = if type(counts) == "table" then counts else {}
	local any_ = false
	for id, need in pairs(ingredients :: { [any]: any }) do
		if not finite(need) or (need :: number) <= 0 then
			return false
		end
		local owned = have[id]
		if not finite(owned) or (owned :: number) < (need :: number) then
			return false
		end
		any_ = true
	end
	return any_
end

-- 1..9 -> '1'..'9', 10 -> '0', anything else ''.
function UiLayout.slotKeyLabel(index: number): string
	if not finite(index) then
		return ""
	end
	local i = math.floor(index)
	if i >= 1 and i <= 9 then
		return tostring(i)
	end
	if i == 10 then
		return "0"
	end
	return ""
end

return UiLayout
