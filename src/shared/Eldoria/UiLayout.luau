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
-- HUD layout (pixels). One pure bottom stack (bottomStack) places everything at the bottom centre, for mouse and
-- gamepad (hud) and for touch (touchHud), so the HUD scripts cannot drift into each other. docs/HUD-DESIGN.md.
---------------------------------------------------------------------------------------------------

-- The Inventory/Crafting toggle buttons are OWNED by EldoriaClient (two 120x36 buttons at x = 14 and
-- x = 142, 14 px above the bottom, default screen insets). These numbers only mirror them so the HUD
-- can keep clear; if EldoriaClient moves the buttons, update them here and the overlap test follows.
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

UiLayout.VITALS_WIDTH = 260
UiLayout.TOUCH_VITALS_WIDTH = 200
UiLayout.TOUCH_VITALS_BESIDE = 150 -- least panel width at which heal and weapon button stand right of it
UiLayout.ICON_COL = 24 -- icon column left of every vitals bar
UiLayout.TOUCH_ICON_COL = 15
UiLayout.SHORT_HEIGHT = 450 -- below: compact stack, healing bar and spell label share one row
UiLayout.TOUCH_SHORT_HEIGHT = 390 -- the same for touch
UiLayout.HEALING_WIDTH = 240
UiLayout.HEALING_HEIGHT = 18
UiLayout.AIR_WIDTH = 120 -- the air bar shares the row (and height) of the healing bar
UiLayout.SPELL_WIDTH = 320
UiLayout.SPELL_HEIGHT = 24
UiLayout.BOSS_MAX_WIDTH = 600
UiLayout.BOSS_SIDE_MARGIN = 16
UiLayout.BOSS_HEIGHT = 50 -- name, traits and bar of EnemyNameplateRules (a test checks the sum)
UiLayout.HINT_WIDTH = 90 -- heal key hint right of the vitals (mouse and gamepad)
UiLayout.TOUCH_MIN_BUTTON = 44

export type Block = { left: number, right: number, bottom: number, top: number }

-- Hotbar slot size: 54 (64 on touch), shrunk so the row fits 94% of the width, never below 32.
function UiLayout.hotbarSlotSize(viewW: number, count: number, touch: boolean): number
	local base = if touch then UiLayout.HOTBAR_BASE_TOUCH else UiLayout.HOTBAR_BASE
	local n = math.max(1, math.floor(if finite(count) then count else 1))
	local w = if finite(viewW) then math.max(0, viewW) else 0
	local fit = math.floor((w * 0.94 - UiLayout.HOTBAR_GAP * (n - 1)) / n)
	return math.max(UiLayout.HOTBAR_MIN, math.min(base, fit))
end

local function edges(left: number, width: number, bottom: number, height: number): Block
	return { left = left, right = left + width, bottom = bottom, top = bottom + height }
end

-- Default Roblox jump button and the action buttons around it (touch), as distances from the right and bottom edges.
local function touchMetrics(w: number, h: number)
	local small = math.min(w, h) <= 500
	local jumpSize = if small then 70 else 120
	local jumpRight = if small then 25 else 50
	local jumpBottom = if small then 20 else 90
	local attack = if small then 76 else 112
	local button = if small then 48 else 64
	local gap = if small then 6 else 10
	local inner = jumpRight + jumpSize + gap -- right edge of the attack column
	return {
		small = small,
		jumpSize = jumpSize,
		jumpRight = jumpRight,
		jumpBottom = jumpBottom,
		attack = attack,
		button = button,
		gap = gap,
		inner = inner,
		buttonsLeft = w - (inner + math.max(attack, 2 * button + gap)),
	}
end

export type BottomStack = {
	blocks: { [string]: Block }, -- always shown: vitals, health, stamina, hunger, thirst; hint or heal and weapon
	transients: { [string]: Block }, -- shown now and then: healing, air, spell, boss
	iconCol: number,
}

-- Everything at the bottom centre, in pixels from the left and bottom edge of the view. From the bottom: (mouse and
-- gamepad: hotbar and item name), vitals panel, (touch without room beside it: heal and weapon button), healing and air
-- bar, spell label, boss bar. Short views share one row for healing, air and spell and set health beside stamina and
-- hunger beside thirst. With `mana` (a staff in the hand, client ManaHud) the mana bar stands under stamina; short views
-- and Hardcore give it no extra row. Anchored on the base slot size: the vitals scripts do not know the slot count.
function UiLayout.bottomStack(
	viewW: any,
	viewH: any,
	touch: boolean,
	survival: boolean,
	hotbarBase: number?,
	mana: boolean?
): BottomStack
	local w = if finite(viewW) then math.max(0, viewW :: number) else 0
	local h = if finite(viewH) then math.max(0, viewH :: number) else 0
	local centre = w / 2
	local short = h < (if touch then UiLayout.TOUCH_SHORT_HEIGHT else UiLayout.SHORT_HEIGHT)
	local gap = if short then 2 else 4
	local least = UiLayout.TOUCH_MIN_BUTTON
	local blocks: { [string]: Block } = {}

	-- Widest thing that stays centred and left of the action buttons (touch) or inside the view.
	local maxW = math.max(0, w - 2 * UiLayout.BOSS_SIDE_MARGIN)
	local vitalsW = math.min(UiLayout.VITALS_WIDTH, maxW)
	local beside = false
	local limit = 0 -- right edge for touch buttons
	if touch then
		limit = touchMetrics(w, h).buttonsLeft - 4
		maxW = math.max(0, math.floor(2 * (limit - centre)))
		local withButtons = math.floor(2 * (limit - 2 * (least + 4) - centre))
		beside = withButtons >= UiLayout.TOUCH_VITALS_BESIDE
		vitalsW = math.min(UiLayout.TOUCH_VITALS_WIDTH, if beside then withButtons else maxW)
	end

	-- Vitals panel: rows from the bottom.
	local iconCol = if touch then UiLayout.TOUCH_ICON_COL else UiLayout.ICON_COL
	local healthH = if touch then (if short then 12 else 13) else (if short then 14 else 16)
	local staminaH = if touch then 10 else 12
	local needsH = if touch then 10 else 14
	local pad = if short then 3 else 4
	local rows: { { { name: string, height: number } } } = {}
	local health = { name = "health", height = healthH }
	local stamina = { name = "stamina", height = staminaH }
	local hunger = { name = "hunger", height = needsH }
	local thirst = { name = "thirst", height = needsH }
	-- Rows from the bottom.
	local manaBar = { name = "mana", height = if survival and short then needsH else staminaH }
	if survival and short then
		rows = { if mana then { hunger, thirst, manaBar } else { hunger, thirst }, { health, stamina } }
	elseif survival and mana then
		rows = { { hunger, thirst }, { manaBar }, { stamina }, { health } }
	elseif survival then
		rows = { { thirst }, { hunger }, { stamina }, { health } }
	elseif mana and short then
		rows = { { stamina, manaBar }, { health } }
	elseif mana then
		rows = { { manaBar }, { stamina }, { health } }
	else
		rows = { { stamina }, { health } }
	end
	local floor = if touch
		then 0
		else UiLayout.HOTBAR_BOTTOM
			+ (hotbarBase or UiLayout.HOTBAR_BASE)
			+ UiLayout.NAME_LABEL_GAP
			+ UiLayout.NAME_LABEL_HEIGHT
			+ gap
	local left = centre - vitalsW / 2
	local inner = math.max(0, vitalsW - 10)
	local y = floor + pad
	for index, row in ipairs(rows) do
		if index > 1 then
			y += gap
		end
		local cell = math.max(0, (inner - gap * (#row - 1)) / #row)
		local height = 0
		for column, bar in ipairs(row) do
			blocks[bar.name] = edges(left + 5 + (column - 1) * (cell + gap), cell, y, bar.height)
			height = math.max(height, bar.height)
		end
		y += height
	end
	blocks.vitals = edges(left, vitalsW, floor, y + pad - floor)

	local top = blocks.vitals.top
	if not touch then
		local row = blocks.health
		blocks.hint = edges(blocks.vitals.right + 8, UiLayout.HINT_WIDTH, row.bottom, row.top - row.bottom)
	elseif beside then
		blocks.heal = edges(blocks.vitals.right + 4, least, 2, least)
		blocks.weapon = edges(blocks.heal.right + 4, least, 2, least)
		top = math.max(top, blocks.heal.top)
	else
		local rowW = 2 * least + 4
		local x = math.max(0, math.min(centre - rowW / 2, limit - rowW))
		blocks.heal = edges(x, least, top + gap, least)
		blocks.weapon = edges(x + least + 4, least, top + gap, least)
		top = blocks.heal.top
	end

	local transients: { [string]: Block } = {}
	local function centred(width: number, bottom: number, height: number): Block
		return edges(centre - width / 2, width, bottom, height)
	end
	-- One row with the healing bar on the view centre: tall views air (shown only while diving) to its right; short
	-- views three equal cells, air left, healing in the middle, spell right.
	local rowBottom = top + gap
	local function inRow(x: number, width: number): Block
		return edges(x, width, rowBottom, UiLayout.HEALING_HEIGHT)
	end
	if short then
		local cell = math.max(0, math.min(UiLayout.HEALING_WIDTH, (maxW - 8) / 3))
		local x = centre - (3 * cell + 8) / 2
		transients.air = inRow(x, cell)
		transients.healing = inRow(x + cell + 4, cell)
		transients.spell = inRow(x + 2 * (cell + 4), cell)
	else
		local air = math.max(0, math.min(UiLayout.AIR_WIDTH, (maxW - 4) / 3))
		-- The air bar's room is reserved on both sides so that the healing bar stays centred.
		local healing = math.max(0, math.min(UiLayout.HEALING_WIDTH, maxW - 2 * (air + 4)))
		transients.healing = centred(healing, rowBottom, UiLayout.HEALING_HEIGHT)
		transients.air = inRow(transients.healing.right + 4, air)
		transients.spell =
			centred(math.min(UiLayout.SPELL_WIDTH, maxW), transients.healing.top + gap, UiLayout.SPELL_HEIGHT)
	end
	transients.boss =
		centred(math.min(UiLayout.BOSS_MAX_WIDTH, maxW), transients.spell.top + gap, UiLayout.BOSS_HEIGHT)
	return { blocks = blocks, transients = transients, iconCol = iconCol }
end

-- Mouse and gamepad HUD at the given viewport. `blocks` holds everything always shown (hotbar and name label
-- included), `transients` what comes and goes; only `blocks` keeps the character sheet away.
function UiLayout.hud(
	viewW: number,
	count: number,
	touch: boolean,
	survival: boolean,
	viewH: number?,
	mana: boolean?
): {
	slotSize: number,
	hotbarBottom: number,
	hotbarWidth: number,
	nameBottom: number,
	blocks: { [string]: Block },
	transients: { [string]: Block },
}
	local n = math.max(1, math.floor(if finite(count) then count else 1))
	local w = if finite(viewW) then math.max(0, viewW) else 0
	local slot = UiLayout.hotbarSlotSize(w, n, touch)
	local hotbarW = n * slot + (n - 1) * UiLayout.HOTBAR_GAP
	local base = if touch then UiLayout.HOTBAR_BASE_TOUCH else UiLayout.HOTBAR_BASE
	local nameBottom = UiLayout.HOTBAR_BOTTOM + base + UiLayout.NAME_LABEL_GAP
	local stack = UiLayout.bottomStack(w, viewH or 720, false, survival, base, mana)
	local blocks = stack.blocks
	blocks.buttons = edges(
		UiLayout.BUTTON_ROW_LEFT,
		UiLayout.BUTTON_ROW_RIGHT - UiLayout.BUTTON_ROW_LEFT,
		UiLayout.BUTTON_ROW_BOTTOM,
		UiLayout.BUTTON_ROW_HEIGHT
	)
	blocks.hotbar = edges(w / 2 - hotbarW / 2, hotbarW, UiLayout.HOTBAR_BOTTOM, slot)
	blocks.nameLabel = edges(
		w / 2 - UiLayout.NAME_LABEL_WIDTH / 2,
		UiLayout.NAME_LABEL_WIDTH,
		nameBottom,
		UiLayout.NAME_LABEL_HEIGHT
	)
	return {
		slotSize = slot,
		hotbarBottom = UiLayout.HOTBAR_BOTTOM,
		hotbarWidth = hotbarW,
		nameBottom = nameBottom,
		blocks = blocks,
		transients = stack.transients,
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
-- stays above the highest block of UiLayout.hud, with or without the mana bar (+ gap). Clamped on small views, never negative.
-- screenH: height of the whole screen, which the HUD picks its stack mode from (the sheet's GUI starts below the top
-- bar, so its viewH is smaller). Without it: viewH.
function UiLayout.sheetRect(viewW: any, viewH: any, survival: boolean, screenH: any?): Rect
	local w = if finite(viewW) then math.max(0, viewW :: number) else 0
	local h = if finite(viewH) then math.max(0, viewH :: number) else 0
	local full = if finite(screenH) then math.max(h, screenH :: number) else h
	local highest = 0
	for _, mana in ipairs({ false, true }) do -- the mana row is always reserved
		for _, block in pairs(UiLayout.hud(w, 6, false, survival, full, mana).blocks) do
			highest = math.max(highest, block.top)
		end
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

-- Loc key and level of a recipe that the workbench does not allow yet, or nil when it is open. `level` is the player's
-- replicated workbench level, `hasSettlement` whether this place has a settlement (a realm has none). Display only; the
-- server refuses such a craft by itself.
function UiLayout.recipeLock(recipe: any, level: any, hasSettlement: boolean): (string?, number?)
	local needed = if type(recipe) == "table" then recipe.workbenchLevel else nil
	if type(needed) ~= "number" then
		return nil, nil
	elseif not hasSettlement then
		return "craft.hub_only", needed
	elseif not finite(level) or level < needed then
		return "craft.needs_level", needed
	end
	return nil, nil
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

--[[
	G4a: grid inventory layout maths and view model (pure, see docs/INVENTORY-PROTOCOL.md).
	Cells are 0-based (like the protocol). A stack is { instanceId, itemId, quantity, secured, x, y,
	rotated, w, h } where w, h are the EFFECTIVE footprint: the snapshot already swapped them when the
	stack is rotated, so nothing here swaps a drawn stack again. Only a rotate PREVIEW swaps once.
	Nothing here decides an outcome: the plan functions only say what the client would ASK the server.
]]

local function isCount(v: any): boolean
	return finite(v) and (v :: number) >= 1 and (v :: number) % 1 == 0
end

-- Cell under a point (px, py in the same space as originX/originY). Gaps and points outside give nil.
function UiLayout.cellFromPoint(
	originX: any,
	originY: any,
	cellSize: any,
	gap: any,
	px: any,
	py: any,
	cols: any,
	rows: any
): (number?, number?)
	if
		not (
			finite(originX)
			and finite(originY)
			and finite(cellSize)
			and finite(gap)
			and finite(px)
			and finite(py)
		)
		or not isCount(cols)
		or not isCount(rows)
		or (cellSize :: number) <= 0
		or (gap :: number) < 0
	then
		return nil, nil
	end
	local pitch = (cellSize :: number) + (gap :: number)
	local rx = (px :: number) - (originX :: number)
	local ry = (py :: number) - (originY :: number)
	if rx < 0 or ry < 0 then
		return nil, nil
	end
	local cx = math.floor(rx / pitch)
	local cy = math.floor(ry / pitch)
	if cx >= (cols :: number) or cy >= (rows :: number) then
		return nil, nil
	end
	if rx - cx * pitch >= (cellSize :: number) or ry - cy * pitch >= (cellSize :: number) then
		return nil, nil -- inside the gap between two cells
	end
	return cx, cy
end

-- Pixel rectangle (relative to the grid origin) of a fw x fh footprint whose top-left cell is (cx, cy).
function UiLayout.footprintRect(
	cx: number,
	cy: number,
	fw: number,
	fh: number,
	cellSize: number,
	gap: number
): { x: number, y: number, w: number, h: number }
	local pitch = cellSize + gap
	return {
		x = cx * pitch,
		y = cy * pitch,
		w = fw * cellSize + math.max(0, fw - 1) * gap,
		h = fh * cellSize + math.max(0, fh - 1) * gap,
	}
end

-- Would a fw x fh footprint at (x, y) lie inside the grid and clear of every other stack?
-- ignoreId is the stack being moved (it does not block itself). A preview only: the server decides.
function UiLayout.fitsPreview(
	stacks: any,
	cols: any,
	rows: any,
	x: any,
	y: any,
	fw: any,
	fh: any,
	ignoreId: any?
): boolean
	if
		not (isCount(cols) and isCount(rows) and isCount(fw) and isCount(fh))
		or not (finite(x) and finite(y) and (x :: number) % 1 == 0 and (y :: number) % 1 == 0)
		or type(stacks) ~= "table"
	then
		return false
	end
	local px, py = x :: number, y :: number
	if
		px < 0
		or py < 0
		or px + (fw :: number) > (cols :: number)
		or py + (fh :: number) > (rows :: number)
	then
		return false
	end
	for _, s in ipairs(stacks) do
		if s.instanceId ~= ignoreId then
			if
				px < s.x + s.w
				and px + (fw :: number) > s.x
				and py < s.y + s.h
				and py + (fh :: number) > s.y
			then
				return false
			end
		end
	end
	return true
end

-- Swapped footprint for a client-side rotate preview.
function UiLayout.rotateFootprint(fw: number, fh: number): (number, number)
	return fh, fw
end

-- Largest whole cell size that fits cols x rows into the available area, clamped to [minSize, maxSize].
function UiLayout.cellSizeFor(
	availW: any,
	availH: any,
	cols: any,
	rows: any,
	gap: any,
	minSize: number,
	maxSize: number
): number
	if not (finite(availW) and finite(availH) and finite(gap) and isCount(cols) and isCount(rows)) then
		return minSize
	end
	local g = math.max(0, gap :: number)
	local byW = ((availW :: number) - ((cols :: number) - 1) * g) / (cols :: number)
	local byH = ((availH :: number) - ((rows :: number) - 1) * g) / (rows :: number)
	return math.clamp(math.floor(math.min(byW, byH)), minSize, maxSize)
end

-- The stack covering cell (cx, cy), or nil.
function UiLayout.stackAt(stacks: any, cx: any, cy: any): any?
	if type(stacks) ~= "table" or not finite(cx) or not finite(cy) then
		return nil
	end
	for _, s in ipairs(stacks) do
		if
			(cx :: number) >= s.x
			and (cx :: number) < s.x + s.w
			and (cy :: number) >= s.y
			and (cy :: number) < s.y + s.h
		then
			return s
		end
	end
	return nil
end

-- Token bucket for the client command throttle. state = { tokens, last } (create with throttleNew).
function UiLayout.throttleNew(burst: number): { tokens: number, last: number? }
	return { tokens = burst, last = nil }
end

function UiLayout.throttleTake(state: any, now: any, ratePerSecond: number, burst: number): boolean
	if not finite(now) then
		return false
	end
	if state.last ~= nil then
		local dt = math.max(0, (now :: number) - state.last)
		state.tokens = math.min(burst, state.tokens + dt * ratePerSecond)
	end
	state.last = now
	if state.tokens >= 1 then
		state.tokens -= 1
		return true
	end
	return false
end

-- Short toast text for a server reject code; nil when nothing should be shown ('stale' only waits
-- for the fresh snapshot that follows it).
local REJECT_TEXT: { [string]: string } = {
	full = "Inventory full",
	no_room = "No room there",
	not_allowed = "Not allowed",
	rate_limited = "Too fast, slow down",
	out_of_range = "Too far away",
	unavailable = "Unavailable right now",
	not_found = "Item no longer there",
	busy = "Busy, try again",
	bad_request = "Action rejected",
}

function UiLayout.rejectText(code: any): string?
	if type(code) ~= "string" then
		return nil
	end
	return REJECT_TEXT[code]
end

-- ----- view model (no Instances): snapshot state, selection, rotate preview, command planning -----

export type InvModel = {
	hasSnapshot: boolean,
	rev: number,
	cols: number,
	rows: number,
	stacks: { any },
	selectedId: string?,
	pendingRot: boolean, -- rotate preview is on for the selected stack
	equipment: { any }, -- worn items { slot, instanceId, itemId } from the last snapshot
}

function UiLayout.invNewModel(): InvModel
	return {
		hasSnapshot = false,
		rev = 0,
		cols = 10,
		rows = 6,
		stacks = {},
		selectedId = nil,
		pendingRot = false,
		equipment = {},
	}
end

-- Whitelisted deep copy of the snapshot equipment list; entries without three string fields are dropped.
local function copyEquipment(list: any): { any }
	local out = {}
	if type(list) == "table" then
		for _, e in ipairs(list) do
			if
				type(e) == "table"
				and type(e.slot) == "string"
				and type(e.instanceId) == "string"
				and type(e.itemId) == "string"
			then
				table.insert(out, { slot = e.slot, instanceId = e.instanceId, itemId = e.itemId })
			end
		end
	end
	return out
end

-- Applies a snapshot that already passed InventoryProtocol.validateServerMessage. An older revision
-- than the current one is ignored. Selection survives only while the stack still exists; the rotate
-- preview is always cleared (the server layout is the truth). Returns true when applied.
function UiLayout.invApplySnapshot(model: InvModel, snap: any): boolean
	if type(snap) ~= "table" or snap.t ~= "snapshot" or type(snap.stacks) ~= "table" then
		return false
	end
	if model.hasSnapshot and snap.rev < model.rev then
		return false
	end
	model.hasSnapshot = true
	model.rev = snap.rev
	model.cols = snap.w
	model.rows = snap.h
	model.stacks = snap.stacks
	model.equipment = copyEquipment(snap.equipment)
	model.pendingRot = false
	if model.selectedId ~= nil then
		local keep = false
		for _, s in ipairs(model.stacks) do
			if s.instanceId == model.selectedId then
				keep = true
				break
			end
		end
		if not keep then
			model.selectedId = nil
		end
	end
	return true
end

export type CapacitySummary = {
	used: number,
	total: number,
	fraction: number,
	level: string, -- "normal" | "warning" (>= 80%) | "full" (100%)
	text: string, -- "12 / 60", or "FULL 60 / 60" at 100%: readable without colour
}

-- Distinct cells covered by stacks inside cols x rows: each stack's effective w x h from its x, y (so
-- multi-cell and rotated footprints count all their cells) is clipped to the grid and every cell is counted
-- once, so overlapping or out-of-bounds stacks cannot over-count. Bad input never throws: invalid grid size
-- -> 0 / 0, a stack with an invalid size or position covers 0 cells. Display only; the server owns placement.
function UiLayout.capacitySummary(stacks: any, cols: any, rows: any): CapacitySummary
	local total = 0
	local used = 0
	if isCount(cols) and isCount(rows) then
		local gridW, gridH = cols :: number, rows :: number
		total = gridW * gridH
		if type(stacks) == "table" then
			local covered: { [string]: boolean } = {}
			for _, s in ipairs(stacks) do
				if
					type(s) == "table"
					and isCount(s.w)
					and isCount(s.h)
					and finite(s.x)
					and finite(s.y)
					and (s.x :: number) % 1 == 0
					and (s.y :: number) % 1 == 0
				then
					local x0, y0 = s.x :: number, s.y :: number
					for cy = math.max(y0, 0), math.min(y0 + (s.h :: number), gridH) - 1 do
						for cx = math.max(x0, 0), math.min(x0 + (s.w :: number), gridW) - 1 do
							local key = tostring(cx) .. "," .. tostring(cy)
							if not covered[key] then
								covered[key] = true
								used += 1
							end
						end
					end
				end
			end
		end
	end
	used = math.min(used, total)
	local fraction = if total > 0 then used / total else 0
	local level = "normal"
	if total > 0 and used >= total then
		level = "full"
	elseif fraction >= 0.8 then
		level = "warning"
	end
	local text = tostring(used) .. " / " .. tostring(total)
	if level == "full" then
		text = "FULL " .. text
	end
	return { used = used, total = total, fraction = fraction, level = level, text = text }
end

function UiLayout.invSelected(model: InvModel): any?
	if model.selectedId == nil then
		return nil
	end
	for _, s in ipairs(model.stacks) do
		if s.instanceId == model.selectedId then
			return s
		end
	end
	return nil
end

-- The footprint the selected stack would have after the pending rotate preview.
function UiLayout.invPreviewSize(model: InvModel): (number?, number?)
	local s = UiLayout.invSelected(model)
	if not s then
		return nil, nil
	end
	if model.pendingRot then
		return UiLayout.rotateFootprint(s.w, s.h)
	end
	return s.w, s.h
end

-- Toggles the rotate preview of the selected stack. Returns false when nothing is selected or the
-- stack is square (a square stack looks the same rotated).
function UiLayout.invToggleRotate(model: InvModel): boolean
	local s = UiLayout.invSelected(model)
	if not s or s.w == s.h then
		return false
	end
	model.pendingRot = not model.pendingRot
	return true
end

function UiLayout.invDeselect(model: InvModel)
	model.selectedId = nil
	model.pendingRot = false
end

-- What a click on cell (cx, cy) would do. Never mutates the model. kind is one of:
--   select (stack = the stack to select), deselect, move, rotate, merge (cmd = the protocol command),
--   blocked (the selected stack cannot go there; rect = the previewed footprint), none.
-- rect = { x, y, w, h } in cells, for the green/red highlight.
function UiLayout.invPlan(model: InvModel, cx: any, cy: any): any
	if not model.hasSnapshot or not finite(cx) or not finite(cy) then
		return { kind = "none" }
	end
	local sel = UiLayout.invSelected(model)
	local hit = UiLayout.stackAt(model.stacks, cx, cy)
	if not sel then
		if hit then
			return { kind = "select", stack = hit, rect = { x = hit.x, y = hit.y, w = hit.w, h = hit.h } }
		end
		return { kind = "none" }
	end
	if hit and hit.instanceId ~= sel.instanceId then
		if hit.itemId == sel.itemId and hit.secured == sel.secured then
			return {
				kind = "merge",
				stack = hit,
				rect = { x = hit.x, y = hit.y, w = hit.w, h = hit.h },
				cmd = { op = "merge", id = sel.instanceId, x = hit.x, y = hit.y, rev = model.rev },
			}
		end
		return { kind = "select", stack = hit, rect = { x = hit.x, y = hit.y, w = hit.w, h = hit.h } }
	end
	local fw, fh = UiLayout.invPreviewSize(model)
	if hit then -- the selected stack itself
		if not model.pendingRot then
			return { kind = "deselect", rect = { x = sel.x, y = sel.y, w = sel.w, h = sel.h } }
		end
		local rect = { x = sel.x, y = sel.y, w = fw :: number, h = fh :: number }
		if
			UiLayout.fitsPreview(model.stacks, model.cols, model.rows, sel.x, sel.y, fw, fh, sel.instanceId)
		then
			return {
				kind = "rotate",
				rect = rect,
				cmd = { op = "rotate", id = sel.instanceId, rev = model.rev },
			}
		end
		return { kind = "blocked", rect = rect }
	end
	local rect = { x = cx, y = cy, w = fw :: number, h = fh :: number }
	if UiLayout.fitsPreview(model.stacks, model.cols, model.rows, cx, cy, fw, fh, sel.instanceId) then
		local rotated = sel.rotated
		if model.pendingRot then
			rotated = not rotated
		end
		return {
			kind = "move",
			rect = rect,
			cmd = {
				op = "move",
				id = sel.instanceId,
				x = cx,
				y = cy,
				rot = if rotated then 1 else 0,
				rev = model.rev,
			},
		}
	end
	return { kind = "blocked", rect = rect }
end

-- Applies the selection part of a plan (select, deselect) and returns the plan; a command (if any)
-- is left for the caller to send. Moving, merging and rotating keep the selection until the server
-- snapshot says what happened.
function UiLayout.invClick(model: InvModel, cx: any, cy: any): any
	local plan = UiLayout.invPlan(model, cx, cy)
	if plan.kind == "select" then
		model.selectedId = plan.stack.instanceId
		model.pendingRot = false
	elseif plan.kind == "deselect" then
		UiLayout.invDeselect(model)
	end
	return plan
end

-- Drop command for the whole selected stack (n absent = whole stack), or nil without a selection.
function UiLayout.invBuildDrop(model: InvModel): any?
	local sel = UiLayout.invSelected(model)
	if not sel or not model.hasSnapshot then
		return nil
	end
	return { op = "drop", id = sel.instanceId, rev = model.rev }
end

-- ----- loot window (G4b): pure view model; the panel only draws it and sends what it returns -----

-- Bandages up to this count belong to the starter kit (HealingUse.RATION_COUNT; this module requires nothing).
local LOOT_RATION_ITEM, LOOT_RATION_COUNT = "Bandage", 3
local LOOT_STARTER_TOOLS: { [string]: boolean } = { OldSword = true, StoneAxe = true, StonePickaxe = true }

local LOOT_REJECT_TEXT: { [string]: string } = {
	full = "Inventory full",
	not_found = "Item is gone",
	out_of_range = "Too far away",
	rate_limited = "Slow down",
	not_allowed = "Not allowed",
}

-- Toast text for a reject while a loot window is open or closing; nil falls back to rejectText.
function UiLayout.lootRejectText(code: any): string?
	if type(code) ~= "string" then
		return nil
	end
	return LOOT_REJECT_TEXT[code]
end

export type LootModel = {
	open: boolean,
	closing: boolean, -- lootClose was sent, the server answer (lootClosed) is pending
	bagId: number?,
	rev: number,
	items: { any },
}

function UiLayout.lootNewModel(): LootModel
	return { open = false, closing = false, bagId = nil, rev = 0, items = {} }
end

local function lootItemOk(it: any): boolean
	return type(it) == "table"
		and type(it.itemId) == "string"
		and it.itemId ~= ""
		and isCount(it.count)
		and isCount(it.w)
		and isCount(it.h)
end

-- Applies a {t="loot"} message. Malformed messages change nothing and return false. A push for the
-- bag that is open replaces the contents (and keeps a pending close); a different bag replaces the window.
function UiLayout.lootApply(model: LootModel, msg: any): boolean
	if type(msg) ~= "table" or msg.t ~= "loot" or type(msg.items) ~= "table" then
		return false
	end
	if not isCount(msg.bagId) or type(msg.rev) ~= "number" or not finite(msg.rev) then
		return false
	end
	local items = {}
	for _, it in ipairs(msg.items) do
		if not lootItemOk(it) then
			return false
		end
		table.insert(items, { itemId = it.itemId, count = it.count, w = it.w, h = it.h })
	end
	if #items ~= #msg.items then
		return false
	end
	if model.bagId ~= msg.bagId then
		model.closing = false
	end
	model.open = true
	model.bagId = msg.bagId
	model.rev = msg.rev
	model.items = items
	return true
end

-- Applies {t="lootClosed"}; only the open bag closes the window. Returns true when it closed.
function UiLayout.lootApplyClosed(model: LootModel, msg: any): boolean
	if type(msg) ~= "table" or msg.t ~= "lootClosed" or not model.open or msg.bagId ~= model.bagId then
		return false
	end
	model.open = false
	model.closing = false
	model.bagId = nil
	model.items = {}
	return true
end

-- lootTake for entry number `index` (no rev). `n` nil = the whole entry (no n field is sent); n = 1
-- takes exactly one unit (Shift-click, right-click or the [1] button). Any other n, or n larger than the
-- shown count, sends nothing. nil when closed, closing or out of range.
function UiLayout.lootTakeCmd(model: LootModel, index: any, n: any?): any?
	if not model.open or model.closing or model.bagId == nil then
		return nil
	end
	local it = if type(index) == "number" then model.items[index] else nil
	if not it then
		return nil
	end
	if n == nil then
		return { op = "lootTake", bagId = model.bagId, itemId = it.itemId }
	end
	if n ~= 1 or it.count < 1 then
		return nil
	end
	return { op = "lootTake", bagId = model.bagId, itemId = it.itemId, n = 1 }
end

-- Left click on an entry: plain = whole entry, with Shift held = one unit.
function UiLayout.lootClickCmd(model: LootModel, index: any, shiftDown: boolean): any?
	return UiLayout.lootTakeCmd(model, index, if shiftDown == true then 1 else nil)
end

-- True when the entry shows the separate [1] take-one button (only for a stack of more than one).
function UiLayout.lootShowTakeOne(item: any): boolean
	return type(item) == "table" and isCount(item.count) and item.count > 1
end

-- Hint line of the loot window.
UiLayout.LOOT_TAKE_HINT = "Click or drag to inventory: take stack. Shift, right-click or [1]: take one"

local function isNum(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- True once the pointer moved at least `thresholdPx` away from the press point (a click is not a drag).
function UiLayout.dragStarted(sx: any, sy: any, x: any, y: any, thresholdPx: any): boolean
	if not (isNum(sx) and isNum(sy) and isNum(x) and isNum(y) and isNum(thresholdPx)) or thresholdPx < 0 then
		return false
	end
	local dx, dy = x - sx, y - sy
	return dx * dx + dy * dy >= thresholdPx * thresholdPx
end

-- Point inside rect {x, y, w, h} (left/top edge inclusive, right/bottom edge exclusive).
function UiLayout.pointInRect(x: any, y: any, rect: any): boolean
	if not (isNum(x) and isNum(y)) or type(rect) ~= "table" then
		return false
	end
	if not (isNum(rect.x) and isNum(rect.y) and isNum(rect.w) and isNum(rect.h)) then
		return false
	end
	return x >= rect.x and y >= rect.y and x < rect.x + rect.w and y < rect.y + rect.h
end

-- Fallback for cellFromPoint: a point (px, py relative to the grid origin) in a gap INSIDE a multi-cell
-- stack's drawn footprint (same rectangle as footprintRect) returns that stack's top-left cell (s.x, s.y).
-- Gaps between different stacks or next to empty cells, bad stacks and non-finite points give nil.
function UiLayout.stackCellFromGapPoint(
	stacks: any,
	cellSize: any,
	gap: any,
	px: any,
	py: any
): (number?, number?)
	if type(stacks) ~= "table" or not (isNum(cellSize) and isNum(gap) and isNum(px) and isNum(py)) then
		return nil, nil
	end
	if cellSize <= 0 or gap < 0 then
		return nil, nil
	end
	for _, s in stacks do
		if type(s) == "table" and isNum(s.x) and isNum(s.y) and isNum(s.w) and isNum(s.h) then
			local r = UiLayout.footprintRect(s.x, s.y, s.w, s.h, cellSize, gap)
			if UiLayout.pointInRect(px, py, r) then
				return s.x, s.y
			end
		end
	end
	return nil, nil
end

-- lootTake for a loot entry that was dragged and released. `bagId`, `itemId` and `capturedCount` were
-- recorded at the press; the entry index is never used because the list can be re-sent while dragging.
-- nil unless released on the own inventory, the same bag is still open (not closing) and the entry still
-- exists. Plain drop = whole entry (no n: the SERVER's current count is taken, not capturedCount); Shift
-- at release = n = 1 (capturedCount must be a positive count). Delegates to lootTakeCmd.
function UiLayout.lootDropCmd(
	model: LootModel,
	bagId: any,
	itemId: any,
	capturedCount: any,
	droppedOnOwnInventory: any,
	shift: any
): any?
	if droppedOnOwnInventory ~= true or bagId == nil or model.bagId ~= bagId or type(itemId) ~= "string" then
		return nil
	end
	local index = nil
	for i, it in ipairs(model.items) do
		if it.itemId == itemId then
			index = i
			break
		end
	end
	if index == nil or model.items[index].count < 1 then
		return nil
	end
	if shift == true then
		if not isCount(capturedCount) then
			return nil
		end
		return UiLayout.lootTakeCmd(model, index, 1)
	end
	return UiLayout.lootTakeCmd(model, index, nil)
end

-- Left edge of the loot window: centred, unless the visible inventory grid (right edge `gridRight`)
-- would overlap it; then it sits 16 px right of the grid. Always inside [0, viewW - panelW].
function UiLayout.lootPanelX(viewW: any, panelW: any, gridRight: any, gridVisible: any): number
	if not (isNum(viewW) and isNum(panelW)) then
		return 0
	end
	local x = (viewW - panelW) / 2
	if gridVisible == true and isNum(gridRight) and x < gridRight + 16 then
		x = gridRight + 16
	end
	x = math.min(x, viewW - panelW)
	return math.max(x, 0)
end

-- Small screens (phone landscape): true when the view is shorter than 560 or narrower than 900.
-- Bad input (NaN, inf, non-number) is not compact, so desktop behaviour is the fallback.
function UiLayout.compactView(viewW: any, viewH: any): boolean
	if not (isNum(viewW) and isNum(viewH)) then
		return false
	end
	return viewH < 560 or viewW < 900
end

-- UIScale that fits a panel of panelW x panelH into availW x availH, never enlarging: result in (0, 1].
-- Bad input gives 1 (no change); an area that is not positive gives the smallest scale 0.1.
function UiLayout.fitScale(availW: any, availH: any, panelW: any, panelH: any): number
	if not (isNum(availW) and isNum(availH) and isNum(panelW) and isNum(panelH)) then
		return 1
	end
	if panelW <= 0 or panelH <= 0 then
		return 1
	end
	local s = math.min(1, availW / panelW, availH / panelH)
	return math.max(0.1, s)
end

-- Touch: design height h of a button row so that the button is at least minPx tall ON SCREEN after the panel
-- (panelW wide, baseH + h tall) is scaled by fitScale into the view minus a 16 px margin. h is the fixed point of
-- h = max(minPx, minPx / fitScale(view - 16, panelW, baseH + h)). Returns nil without a solution: bad input, no
-- room (available height <= minPx) or no convergence within the iteration limit.
function UiLayout.touchButtonHeight(viewW: any, viewH: any, panelW: any, baseH: any, minPx: any): number?
	if not (isNum(viewW) and isNum(viewH) and isNum(panelW) and isNum(baseH) and isNum(minPx)) then
		return nil
	end
	if panelW <= 0 or baseH < 0 or minPx <= 0 then
		return nil
	end
	local availW, availH = viewW - 16, viewH - 16
	if availW <= 0 or availH <= minPx then
		return nil
	end
	local h = minPx
	for _ = 1, 60 do
		local scale = UiLayout.fitScale(availW, availH, panelW, baseH + h)
		local nextH = math.max(minPx, minPx / scale)
		if math.abs(nextH - h) < 0.25 then
			return math.ceil(nextH)
		end
		h = nextH
		if h > 4 * availH then
			return nil
		end
	end
	return nil
end

-- Only a hint: the server decides. True when the own inventory holds nothing but starter tools
-- and at most the bandage ration.
function UiLayout.lootTakeAllHint(stacks: any): boolean
	if type(stacks) ~= "table" then
		return false
	end
	local bandages = 0
	for _, s in ipairs(stacks) do
		if type(s) ~= "table" then
			return false
		end
		if s.itemId == LOOT_RATION_ITEM and isNum(s.quantity) then
			bandages += s.quantity
		elseif not LOOT_STARTER_TOOLS[s.itemId] then
			return false
		end
	end
	return bandages <= LOOT_RATION_COUNT
end

function UiLayout.lootTakeAllCmd(model: LootModel): any?
	if not model.open or model.closing or model.bagId == nil or #model.items == 0 then
		return nil
	end
	return { op = "lootTakeAll", bagId = model.bagId }
end

-- Close (button or Escape). Marks the close as pending: the window stays until lootClosed arrives, and
-- a second press sends the command again in case the first was dropped.
function UiLayout.lootCloseCmd(model: LootModel): any?
	if not model.open or model.bagId == nil then
		return nil
	end
	model.closing = true
	return { op = "lootClose", bagId = model.bagId }
end

-- What the panel shows: entry count, button states and the status line.
function UiLayout.lootView(model: LootModel, ownStacks: any, hasSnapshot: boolean): any
	local empty = #model.items == 0
	local interactive = model.open and not model.closing
	local status = ""
	if model.closing then
		status = "Closing..."
	elseif empty then
		status = "Empty"
	end
	return {
		open = model.open,
		entries = #model.items,
		canTake = interactive and not empty,
		takeAllEnabled = interactive and not empty and hasSnapshot and UiLayout.lootTakeAllHint(ownStacks),
		status = status,
	}
end

-- First-fit packing of container entries (footprints w x h) into `cols` columns, rows grow as needed.
-- An entry wider than cols is shown cols wide. Returns { { index, x, y, w, h } }, rows.
function UiLayout.lootPack(items: any, cols: any): ({ any }, number)
	local c = if isCount(cols) then math.min(cols :: number, 64) else 1
	local used: { [number]: boolean } = {}
	local placed = {}
	local rows = 0
	if type(items) ~= "table" then
		return placed, rows
	end
	for i, it in ipairs(items) do
		if lootItemOk(it) then
			local w = math.min(it.w, c)
			local h = math.min(it.h, 64)
			local done = false
			local y = 0
			while not done and y < 4096 do
				for x = 0, c - w do
					local free = true
					for dy = 0, h - 1 do
						for dx = 0, w - 1 do
							if used[(y + dy) * c + x + dx] then
								free = false
							end
						end
					end
					if free then
						for dy = 0, h - 1 do
							for dx = 0, w - 1 do
								used[(y + dy) * c + x + dx] = true
							end
						end
						table.insert(placed, { index = i, x = x, y = y, w = w, h = h })
						rows = math.max(rows, y + h)
						done = true
						break
					end
				end
				y += 1
			end
		end
	end
	return placed, rows
end

-- Width of the equipment panel: the inner width (columns and figure, see characterWindowLayout) plus
-- padding on both sides. The only owner of that formula.
function UiLayout.equipPanelWidth(dollW: any, pad: any): number
	local d = if finite(dollW) and (dollW :: number) > 0 then dollW :: number else 0
	local p = if finite(pad) and (pad :: number) > 0 then pad :: number else 0
	return d + 2 * p
end

export type CharacterCellRect = {
	slot: string,
	col: number,
	row: number,
	x: number,
	y: number,
	w: number,
	h: number,
}
export type CharacterWindow = {
	w: number,
	h: number,
	figure: Rect, -- empty backdrop between the two columns (the portrait is not inside it yet)
	footer: Rect, -- the armor line under the columns
	columnH: number, -- height of the taller column (0 without cells)
	cells: { CharacterCellRect },
}

-- Character window: turns the cells EquipmentView decided (slot, col, row; col 1 = left column, any
-- other col = right column; row 1-based) into pixel rects around a central figure area. It knows no slot
-- name: EquipmentView stays the single owner of which slot sits where. All numbers are relative to the
-- panel's top-left. Width = pad + cell + figureGap + figureW + figureGap + cell + pad (columns symmetric
-- around the figure); height = headerH + pad + max(figureH, taller column) + footerH + pad, so a column of
-- five cells never leaves the panel. The shorter of figure and columns is not stretched: columns are
-- top-aligned, the figure is centred in the body. Never throws: a malformed cell (not a table, bad slot,
-- non-integer col or row, row < 1) or a repeated slot is dropped, two cells on the same (column, row)
-- slide down to the next free row so nothing overlaps; bad sizes give an empty 0 x 0 layout.
-- extra (optional): headerH (title bar, default 0), footerH (armor line, default 0), figureGap (default gap).
function UiLayout.characterWindowLayout(
	cells: any,
	figureW: any,
	figureH: any,
	cell: any,
	gap: any,
	pad: any,
	extra: any
): CharacterWindow
	local empty: CharacterWindow = {
		w = 0,
		h = 0,
		figure = { x = 0, y = 0, w = 0, h = 0 },
		footer = { x = 0, y = 0, w = 0, h = 0 },
		columnH = 0,
		cells = {},
	}
	local function nonNeg(v: any, default: number): number
		if finite(v) and (v :: number) >= 0 then
			return v :: number
		end
		return default
	end
	if not (finite(figureW) and finite(figureH) and finite(cell) and finite(gap) and finite(pad)) then
		return empty
	end
	local fw, fh, c, g, p = figureW :: number, figureH :: number, cell :: number, gap :: number, pad :: number
	if fw < 0 or fh < 0 or c <= 0 or g < 0 or p < 0 then
		return empty
	end
	local opts: any = if type(extra) == "table" then extra else {}
	local headerH = nonNeg(opts.headerH, 0)
	local footerH = nonNeg(opts.footerH, 0)
	local figureGap = nonNeg(opts.figureGap, g)

	local accepted: { CharacterCellRect } = {}
	local seenSlot: { [string]: boolean } = {}
	local taken: { [string]: boolean } = {}
	local maxRow = { 0, 0 }
	if type(cells) == "table" then
		for _, raw in ipairs(cells) do
			if
				type(raw) == "table"
				and type(raw.slot) == "string"
				and raw.slot ~= ""
				and not seenSlot[raw.slot]
				and finite(raw.col)
				and finite(raw.row)
				and (raw.col :: number) % 1 == 0
				and (raw.row :: number) % 1 == 0
				and (raw.row :: number) >= 1
				and (raw.row :: number) <= 64
			then
				seenSlot[raw.slot] = true
				local side = if (raw.col :: number) <= 1 then 1 else 2
				local row = raw.row :: number
				while taken[side .. ":" .. row] do
					row += 1
				end
				taken[side .. ":" .. row] = true
				maxRow[side] = math.max(maxRow[side], row)
				table.insert(accepted, {
					slot = raw.slot,
					col = side,
					row = row,
					x = 0,
					y = 0,
					w = c,
					h = c,
				})
			end
		end
	end
	local function columnHeight(rows: number): number
		if rows <= 0 then
			return 0
		end
		return rows * c + (rows - 1) * g
	end
	local columnH = math.max(columnHeight(maxRow[1]), columnHeight(maxRow[2]))
	local body = math.max(fh, columnH)
	local top = headerH + p
	local leftX = p
	local figureX = p + c + figureGap
	local rightX = figureX + fw + figureGap
	local w = UiLayout.equipPanelWidth(2 * c + 2 * figureGap + fw, p)
	local h = top + body + footerH + p
	for _, r in ipairs(accepted) do
		r.x = if r.col == 1 then leftX else rightX
		r.y = top + (r.row - 1) * (c + g)
	end
	return {
		w = w,
		h = h,
		figure = { x = figureX, y = top + (body - fh) / 2, w = fw, h = fh },
		footer = { x = p, y = top + body, w = w - 2 * p, h = footerH },
		columnH = columnH,
		cells = accepted,
	}
end

UiLayout.PORTRAIT_ASPECT = 0.6
UiLayout.PORTRAIT_PREF_H = 250
UiLayout.PORTRAIT_MIN_H = 96
UiLayout.PORTRAIT_MIN_W = 64 -- narrower is a sliver
UiLayout.PORTRAIT_MARGIN = 8
UiLayout.PORTRAIT_GAP = 12

local function portraitRectOk(r: any): boolean
	return type(r) == "table"
		and finite(r.x)
		and finite(r.y)
		and finite(r.w)
		and finite(r.h)
		and r.w >= 0
		and r.h >= 0
end

-- Placement of the avatar portrait next to the open windows. Rects are { x, y, w, h } in screen pixels;
-- every non-nil one is an obstacle (grid only when visible, equipment only when visible, loot only when
-- open). Candidates in order: right of the rightmost obstacle, left of the loot window, the free band
-- above the obstacles, the free band below. Each lies fully inside the screen with an 8 px margin and a
-- 12 px gap to EVERY obstacle, is at least minH tall and PORTRAIT_MIN_W wide (no slivers). All fitting
-- candidates are compared and the one with the largest area wins (ties: the earlier). Returns { x, y, w, h } or nil (portrait hidden:
-- no obstacle, invalid input, or no room). Never overlaps an obstacle, never leaves the screen.
function UiLayout.portraitRect(
	viewW: any,
	viewH: any,
	aspect: any,
	prefH: any,
	minH: any,
	gridRect: any?,
	equipRect: any?,
	lootRect: any?
): Rect?
	if not (finite(viewW) and finite(viewH) and finite(aspect) and finite(prefH) and finite(minH)) then
		return nil
	end
	local vw, vh, asp, pref, minimum =
		viewW :: number, viewH :: number, aspect :: number, prefH :: number, minH :: number
	if vw <= 0 or vh <= 0 or asp <= 0 or pref <= 0 or minimum <= 0 then
		return nil
	end
	local margin, gap = UiLayout.PORTRAIT_MARGIN, UiLayout.PORTRAIT_GAP
	local obstacles: { Rect } = {}
	local function addObstacle(r: any): boolean
		if r == nil then
			return true -- absent obstacle (window hidden)
		end
		if not portraitRectOk(r) then
			return false
		end
		table.insert(obstacles, r :: Rect)
		return true
	end
	if not (addObstacle(gridRect) and addObstacle(equipRect) and addObstacle(lootRect)) then
		return nil
	end
	if #obstacles == 0 then
		return nil
	end
	local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
	for _, o in ipairs(obstacles) do
		left = math.min(left, o.x)
		top = math.min(top, o.y)
		right = math.max(right, o.x + o.w)
		bottom = math.max(bottom, o.y + o.h)
	end
	local maxW, maxH = vw - 2 * margin, vh - 2 * margin

	local function accept(x: number, y: number, w: number, h: number): Rect?
		if
			h < minimum
			or w <= 0
			or x < margin
			or y < margin
			or x + w > vw - margin
			or y + h > vh - margin
		then
			return nil
		end
		for _, o in ipairs(obstacles) do
			local apart = x + w + gap <= o.x
				or o.x + o.w + gap <= x
				or y + h + gap <= o.y
				or o.y + o.h + gap <= y
			if not apart then
				return nil
			end
		end
		return { x = x, y = y, w = w, h = h }
	end

	-- Every candidate that fits is collected; the one with the LARGEST area wins (ties: the earlier).
	local best: Rect? = nil
	local bestArea = 0
	local function consider(found: Rect?)
		if found then
			local area = found.w * found.h
			if best == nil or area > bestArea * (1 + 1e-9) then
				best, bestArea = found, area
			end
		end
	end

	-- (a) right of the rightmost obstacle, vertically centred
	do
		local x = right + gap
		local h = math.min(pref, maxH, (vw - margin - x) / asp)
		consider(accept(x, (vh - h) / 2, h * asp, h))
	end
	-- (b) left of the loot window
	if lootRect ~= nil then
		local edge = (lootRect :: Rect).x - gap
		local h = math.min(pref, maxH, (edge - margin) / asp)
		consider(accept(edge - h * asp, (vh - h) / 2, h * asp, h))
	end
	-- (c) free band above the union of the obstacles, (d) free band below
	local centre = (left + right) / 2
	for _, above in ipairs({ true, false }) do
		local band = if above then top - gap - margin else vh - margin - (bottom + gap)
		local h = math.min(pref, band, maxH, maxW / asp)
		local w = h * asp
		if h >= minimum then
			local x = math.max(margin, math.min(centre - w / 2, vw - margin - w))
			consider(accept(x, if above then top - gap - h else bottom + gap, w, h))
		end
	end
	return best
end

---------------------------------------------------------------------------------------------------
-- Top-centre stack (pixels below the top bar, default screen insets): run panel, abort progress and
-- the notifications, which start below whichever of the two is showing.
---------------------------------------------------------------------------------------------------
UiLayout.NOTIFY_TOP = 12
UiLayout.TOP_GAP = 8
UiLayout.RUN_PANEL_TOP = 62
UiLayout.RUN_PANEL_HEIGHT = 52
UiLayout.EXIT_PROGRESS_TOP = 114
UiLayout.EXIT_PROGRESS_HEIGHT = 84

function UiLayout.notificationTop(runActive: boolean, aborting: boolean): number
	if aborting then
		return UiLayout.EXIT_PROGRESS_TOP + UiLayout.EXIT_PROGRESS_HEIGHT + UiLayout.TOP_GAP
	end
	if runActive then
		return UiLayout.RUN_PANEL_TOP + UiLayout.RUN_PANEL_HEIGHT + UiLayout.TOP_GAP
	end
	return UiLayout.NOTIFY_TOP
end

---------------------------------------------------------------------------------------------------
-- Starter mission lines (EldoriaFirstSuccess): objective line and success banner share the run panel's free
-- band (RUN_PANEL_TOP, RUN_PANEL_HEIGHT; the gated run HUD is a chip at the right edge instead). The mission GUI
-- uses default screen insets, the run chip (EldoriaExpedition) DeviceSafeInsets, so on touch devices the chip's
-- left edge is converted into mission coordinates: viewW + rightExtra - chip width, where rightExtra is how far the
-- device-safe right edge lies beyond the mission GUI's right edge (0 when unknown: that only reserves more).
---------------------------------------------------------------------------------------------------
UiLayout.MISSION_MAX_WIDTH = 340
UiLayout.MISSION_MIN_WIDTH = 120
UiLayout.MISSION_MARGIN = 8
UiLayout.RUN_CHIP_RESERVE = 206 -- the chip is 190 wide at 16 px from the right edge
UiLayout.RUN_CHIP_GAP = 8
UiLayout.MISSION_OBJECTIVE_HEIGHT = 36
UiLayout.MISSION_OBJECTIVE_TEXT = 18
UiLayout.MISSION_TITLE_HEIGHT = 22
UiLayout.MISSION_TITLE_TEXT = 20
UiLayout.MISSION_DETAIL_TEXT = 13
UiLayout.MISSION_CARD_NARROW = 260 -- below this width a card shows its title and one wrapped line
UiLayout.MISSION_SWITCH_HEIGHT = 44 -- the tutorial switch on the objective card: a finger's size
UiLayout.MISSION_SWITCH_WIDTH = 76
UiLayout.MISSION_SWITCH_WIDTH_NARROW = 44

export type MissionLayout = {
	objective: Rect,
	banner: Rect,
	titleHeight: number, -- the banner's first line; the detail text takes the rest, wrapped and scaled down
}

function UiLayout.missionLayout(viewW: any, touch: any, rightExtra: any): MissionLayout
	local w = if finite(viewW) then math.max(0, viewW :: number) else 0
	local extra = if finite(rightExtra) then math.max(0, rightExtra :: number) else 0
	local margin = UiLayout.MISSION_MARGIN
	local rightLimit = w - margin
	if touch == true then
		rightLimit = math.min(rightLimit, w + extra - UiLayout.RUN_CHIP_RESERVE - UiLayout.RUN_CHIP_GAP)
	end
	local width = math.min(UiLayout.MISSION_MAX_WIDTH, math.max(0, rightLimit - margin))
	width = math.max(width, math.min(UiLayout.MISSION_MIN_WIDTH, math.max(0, w - 2 * margin)))
	local x = math.min((w - width) / 2, rightLimit - width)
	x = math.max(margin, x)
	if x + width > w then -- a tiny view: never leave it
		x = math.max(0, w - width)
	end
	local top = UiLayout.RUN_PANEL_TOP
	local height = UiLayout.RUN_PANEL_HEIGHT
	local objectiveH = math.min(UiLayout.MISSION_OBJECTIVE_HEIGHT, height)
	return {
		objective = { x = x, y = top + (height - objectiveH) / 2, w = width, h = objectiveH },
		banner = { x = x, y = top, w = width, h = height },
		titleHeight = UiLayout.MISSION_TITLE_HEIGHT,
	}
end

-- Rows of a mission card (objective and result) inside the full band: a title and two lines. A narrow card has no
-- room for three rows, so `sub` is nil there and the last line may wrap. y and h are relative to the card.
export type MissionCard = {
	title: { y: number, h: number },
	sub: { y: number, h: number }?,
	last: { y: number, h: number },
}

function UiLayout.missionCard(width: any): MissionCard
	if finite(width) and (width :: number) >= UiLayout.MISSION_CARD_NARROW then
		return { title = { y = 1, h = 20 }, sub = { y = 21, h = 15 }, last = { y = 36, h = 15 } }
	end
	return { title = { y = 1, h = 25 }, sub = nil, last = { y = 26, h = 25 } }
end

---------------------------------------------------------------------------------------------------
-- Touch HUD (docs/HUD-DESIGN.md section 7): rectangles in pixels from the top left corner of a DeviceSafeInsets GUI of
-- this size, landscape. `thumbstick` and `jump` are the zones of the default Roblox controls, taken from the
-- PlayerModule (dynamic thumbstick: left 40 %, lower two thirds; jump button: 70 px up to 500 px height, else 120) and
-- not measured on a device. The action buttons stand around the jump button. The bottom centre is bottomStack: the
-- centred vitals panel (display only, touches pass through it, so it may lie on the thumbstick zone), heal and weapon
-- button right of it or above it, and the transient healing and air bar, spell label and boss bar.
---------------------------------------------------------------------------------------------------
UiLayout.TOUCH_TOP = 70 -- below the Roblox top bar and the compass
UiLayout.TOP_BAR = 58 -- Roblox top bar: default-inset GUIs (mission banner, notifications) start below it

export type TouchHud = { [string]: Rect }

function UiLayout.touchHud(viewW: any, viewH: any, survival: boolean?, mana: boolean?): TouchHud
	local w = if finite(viewW) then math.max(0, viewW :: number) else 0
	local h = if finite(viewH) then math.max(0, viewH :: number) else 0
	local m = touchMetrics(w, h)
	local jumpSize, jumpRight, jumpBottom = m.jumpSize, m.jumpRight, m.jumpBottom
	local attack, button, gap, inner = m.attack, m.button, m.gap, m.inner
	local least = UiLayout.TOUCH_MIN_BUTTON

	-- From the right and bottom edges, as the default jump button is placed.
	local function corner(right: number, bottom: number, size: number): Rect
		return { x = w - right - size, y = h - bottom - size, w = size, h = size }
	end
	local low = if m.small then 8 else jumpBottom
	local attackBottom = low + button + gap
	local blockRight = inner - gap - button
	local blockBottom = jumpBottom + jumpSize + gap
	local upper = attackBottom + attack + gap

	local thumbW = 0.4 * w
	local menuW = math.clamp((w - 520) / 2 - 10, least, 60) -- right of the compass, which is 520 wide
	local special = corner(blockRight, blockBottom + button + gap, button)
	local sneak = corner(inner, upper, button)
	-- Run chip (EldoriaExpedition): right under the Studio shop buttons, clear of the sneak button. On a very low screen
	-- the action buttons reach up to it; there it stands left of the shop buttons, above the thumbstick zone.
	local runChip = { x = w - 16 - 190, y = 114, w = 190, h = 44 }
	if runChip.y + runChip.h > math.min(special.y, sneak.y) then
		runChip = { x = math.max(0, w - 8 - 2 * 84 - 2 * 6 - 190), y = 72, w = 190, h = 34 }
	end
	local rects: TouchHud = {
		thumbstick = { x = 0, y = h / 3, w = thumbW, h = h * 2 / 3 },
		jump = corner(jumpRight, jumpBottom, jumpSize),
		attack = corner(inner, attackBottom, attack),
		dodge = corner(inner, low, button),
		sprint = corner(inner + button + gap, low, button),
		block = corner(blockRight, blockBottom, button),
		special = special,
		sneak = sneak,
		nextSpell = corner(inner + button + gap, upper, button),
		objective = { x = 8, y = UiLayout.TOUCH_TOP, w = math.max(120, math.min(170, thumbW - 16)), h = 36 },
		menu = { x = w - 8 - menuW, y = 8, w = menuW, h = least },
		-- Studio test shop buttons (DevShopView): a row under the compass, right of the Menu button's column.
		devShop = { x = w - 8 - 2 * 84 - 6, y = 72, w = 84, h = 38 },
		devTools = { x = w - 8 - 84, y = 72, w = 84, h = 38 },
		runChip = runChip,
	}
	local function rect(b: Block): Rect
		return { x = b.left, y = h - b.top, w = b.right - b.left, h = b.top - b.bottom }
	end
	local stack = UiLayout.bottomStack(w, h, true, survival == true, nil, mana == true)
	for name, b in pairs(stack.blocks) do
		rects[name] = rect(b)
	end
	rects.healingUse = rect(stack.transients.healing)
	rects.air = rect(stack.transients.air)
	rects.spellName = rect(stack.transients.spell)
	rects.bossBar = rect(stack.transients.boss)
	return rects
end

-- Two short lines for the weapon button: the last two words of an item name ("Dwarven Heavy Crossbow" -> Heavy, Crossbow).
function UiLayout.shortItemName(name: any): string
	local words = {}
	for word in string.gmatch(if type(name) == "string" then name else "", "%S+") do
		table.insert(words, word)
	end
	return table.concat(words, "\n", math.max(1, #words - 1))
end

-- The list behind the button "Menü": centred, two columns of buttons under a title. count = number of buttons.
UiLayout.TOUCH_MENU_TITLE = 34

function UiLayout.touchMenu(viewW: any, viewH: any, count: number): { panel: Rect, cells: { Rect } }
	local w = if finite(viewW) then math.max(0, viewW :: number) else 0
	local h = if finite(viewH) then math.max(0, viewH :: number) else 0
	local pad, gap, cellW, cellH = 12, 8, 150, UiLayout.TOUCH_MIN_BUTTON
	local rows = math.ceil(math.max(0, count) / 2)
	local width = 2 * pad + 2 * cellW + gap
	local height = UiLayout.TOUCH_MENU_TITLE + pad + rows * (cellH + gap) - gap + pad
	local cells = {}
	for index = 1, count do
		table.insert(cells, {
			x = pad + ((index - 1) % 2) * (cellW + gap),
			y = UiLayout.TOUCH_MENU_TITLE + pad + math.floor((index - 1) / 2) * (cellH + gap),
			w = cellW,
			h = cellH,
		})
	end
	return { panel = { x = (w - width) / 2, y = (h - height) / 2, w = width, h = height }, cells = cells }
end

-- The objective card with the tutorial switch at its right end: the switch and the width left for the text beside it.
-- With `hints` the tutorial hint takes the room of the two smaller lines, so it can wrap. Relative to the card.
export type MissionObjective = { rows: MissionCard, switch: Rect, textWidth: number }

function UiLayout.missionObjective(width: any, hints: boolean): MissionObjective
	local w = if finite(width) then math.max(0, width :: number) else 0
	local wide = w >= UiLayout.MISSION_CARD_NARROW
	local switchW = if wide then UiLayout.MISSION_SWITCH_WIDTH else UiLayout.MISSION_SWITCH_WIDTH_NARROW
	switchW = math.min(switchW, w)
	local switchH = UiLayout.MISSION_SWITCH_HEIGHT
	local x = math.max(0, w - switchW - 4)
	return {
		rows = if wide and hints
			then { title = { y = 1, h = 20 }, sub = nil, last = { y = 21, h = 30 } }
			else UiLayout.missionCard(w),
		switch = { x = x, y = (UiLayout.RUN_PANEL_HEIGHT - switchH) / 2, w = switchW, h = switchH },
		textWidth = math.max(0, x - 6 - 4), -- 6 px left of the text, 4 px between the text and the switch
	}
end

return UiLayout
