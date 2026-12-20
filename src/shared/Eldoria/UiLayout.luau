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
