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
	touch: boolean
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
	local needsHeight = 2 * UiLayout.NEEDS_BAR_HEIGHT + UiLayout.NEEDS_GAP
	local staminaBottom = UiLayout.NEEDS_BOTTOM + needsHeight + UiLayout.STAMINA_GAP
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
