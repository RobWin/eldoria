--!strict
--[[
	Equipment panel view model (slice S4a). Pure: no Instances, no services, no requires. Every
	dependency is injected: `core` is an EquipmentCore api (create(opts) or the default module), `defs`
	is the ItemData items table (itemId -> def). Nothing here decides anything durable: it only turns the
	server snapshot (`equipment` list of { slot, instanceId, itemId }) into cells, greyed-out hints and
	protocol commands (equip / unequip). The server stays the authority and answers with a snapshot.
	Bad, nil or NaN input never raises: it yields an empty/nil result.

	The armor summary is an ESTIMATE: wear and rarity multipliers are not part of the snapshot, so the
	client only sees the base armor numbers.
]]

local EquipmentView = {}

export type Cell = { slot: string, col: number, row: number, label: string }
export type SlotView = {
	slot: string,
	label: string,
	empty: boolean,
	itemId: string?,
	instanceId: string?,
	name: string?,
	armor: number?,
	disabled: string?,
}

local MAX_ID = 64 -- mirrors InventoryProtocol.MAX_ID_LENGTH
local MAX_REV = 9007199254740991 -- mirrors InventoryProtocol.MAX_REV
local PENDING_TTL = 5 -- seconds an equip/unequip waits for its answer before its reject text is not used

-- Character window: two columns (col 1 left, col 2 right) around the figure, WoW style. The pair is
-- { col, order }: order only ranks a slot inside its column; slotLayout turns the ranks into dense rows, so
-- a core without ring2 leaves no gap. Default core (8 slots): left head, neck, chest, hands; right legs,
-- feet, ring1, offhand (4 + 4). With ring2 (9 slots) the right column has 5. UiLayout.characterWindowLayout
-- turns these cells into pixels; it knows no slot name. col/row are 1-based.
local KNOWN_CELLS: { [string]: { number } } = {
	head = { 1, 1 },
	neck = { 1, 2 },
	chest = { 1, 3 },
	hands = { 1, 4 },
	legs = { 2, 1 },
	feet = { 2, 2 },
	ring1 = { 2, 3 },
	ring2 = { 2, 4 },
	offhand = { 2, 5 },
}
local LABELS: { [string]: string } = {
	head = "Head",
	neck = "Neck",
	hands = "Hands",
	chest = "Chest",
	offhand = "Offhand",
	ring1 = "Ring",
	ring2 = "Ring 2",
	legs = "Legs",
	feet = "Feet",
}
local COLS = 2
local FALLBACK_ORDER = 100 -- unknown slots rank after every known one, in core order
EquipmentView.COLS = COLS
EquipmentView.ROWS = 5 -- tallest column of the known slots (default core 4, with ring2 5)
EquipmentView.PENDING_TTL = PENDING_TTL

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function idOk(v: any): boolean
	return type(v) == "string" and #v >= 1 and #v <= MAX_ID
end

local function revOk(v: any): boolean
	return finite(v) and v >= 0 and v <= MAX_REV and v % 1 == 0
end

local function title(slot: string): string
	return LABELS[slot] or (string.upper(string.sub(slot, 1, 1)) .. string.sub(slot, 2))
end

-- Cells for the core's slots: two columns, rows dense from 1 (ring2 exists only with ringSlots = 2 in the
-- core). An unknown slot goes to the columns alternately (left first), after the known ones, in core order.
-- Sorted by row, then col. Duplicate, empty or non-string slots are dropped. The core's HAND_SLOTS (weapons and
-- tool) are left out: the character window does not draw them yet.
function EquipmentView.slotLayout(core: any): { Cell }
	local order: { any } = {}
	if type(core) == "table" and type(core.SLOT_ORDER) == "table" then
		order = core.SLOT_ORDER
	end
	local columns: { { { slot: string, rank: number } } } = {}
	for c = 1, COLS do
		columns[c] = {}
	end
	local seen: { [string]: boolean } = {}
	if type(core) == "table" and type(core.HAND_SLOTS) == "table" then
		for _, slot in core.HAND_SLOTS do
			seen[slot] = true
		end
	end
	local unknown = 0
	for _, slot in order do
		if idOk(slot) and not seen[slot] then
			seen[slot] = true
			local known = KNOWN_CELLS[slot]
			if known ~= nil then
				table.insert(columns[known[1]], { slot = slot, rank = known[2] })
			else
				table.insert(columns[1 + unknown % COLS], { slot = slot, rank = FALLBACK_ORDER + unknown })
				unknown += 1
			end
		end
	end
	local cells: { Cell } = {}
	for c, column in columns do
		table.sort(column, function(a, b)
			return a.rank < b.rank
		end)
		for r, entry in column do
			table.insert(cells, { slot = entry.slot, col = c, row = r, label = title(entry.slot) })
		end
	end
	table.sort(cells, function(a, b)
		if a.row ~= b.row then
			return a.row < b.row
		end
		return a.col < b.col
	end)
	return cells
end

-- Pixel size of the whole doll for a cell size and gap (used for panel bounds checks).
function EquipmentView.layoutSize(cells: any, cell: any, gap: any): (number, number)
	if type(cells) ~= "table" or not finite(cell) or not finite(gap) or cell <= 0 or gap < 0 then
		return 0, 0
	end
	local maxCol, maxRow = 0, 0
	for _, c in cells do
		if type(c) == "table" and finite(c.col) and finite(c.row) then
			maxCol = math.max(maxCol, c.col)
			maxRow = math.max(maxRow, c.row)
		end
	end
	return maxCol * cell + math.max(0, maxCol - 1) * gap, maxRow * cell + math.max(0, maxRow - 1) * gap
end

-- Top-left pixel of a cell inside the doll. A nil or malformed cell, or bad sizes, give 0, 0.
function EquipmentView.cellOrigin(c: any, cell: any, gap: any): (number, number)
	if
		type(c) ~= "table"
		or not finite(c.col)
		or not finite(c.row)
		or not finite(cell)
		or not finite(gap)
	then
		return 0, 0
	end
	return (c.col - 1) * (cell + gap), (c.row - 1) * (cell + gap)
end

-- Clean { slot = Entry } state from the snapshot list; bad entries are dropped, first entry per slot wins.
local function toState(equipment: any): any
	local slots: { [string]: any } = {}
	if type(equipment) == "table" then
		for _, e in ipairs(equipment) do
			if type(e) == "table" and idOk(e.slot) and idOk(e.instanceId) and idOk(e.itemId) then
				if slots[e.slot] == nil then
					slots[e.slot] = { instanceId = e.instanceId, itemId = e.itemId, extras = {} }
				end
			end
		end
	end
	return { slots = slots }
end

local function defOf(defs: any, itemId: any): any
	if type(defs) ~= "table" or type(itemId) ~= "string" then
		return nil
	end
	local def = defs[itemId]
	if type(def) == "table" then
		return def
	end
	return nil
end

-- Offhand blocked by the held weapon: asked of the core rule itself, with an occupied offhand as probe
-- (weaponConflict refuses only while an offhand is worn; for an empty offhand this tells that equipping
-- one would be refused too).
local function offhandBlocked(core: any, defs: any, heldItemId: any): boolean
	if heldItemId == nil or type(core) ~= "table" or type(core.weaponConflict) ~= "function" then
		return false
	end
	local probe = { slots = { offhand = { instanceId = "-", itemId = "-", extras = {} } } }
	local ok, allowed = pcall(core.weaponConflict, probe, defs, heldItemId)
	return ok and allowed == false
end

function EquipmentView.slotsView(equipment: any, core: any, defs: any, heldItemId: any): { SlotView }
	local state = toState(equipment)
	local blocked = offhandBlocked(core, defs, heldItemId)
	local out: { SlotView } = {}
	for _, cell in EquipmentView.slotLayout(core) do
		local entry = state.slots[cell.slot]
		local v: SlotView = { slot = cell.slot, label = cell.label, empty = entry == nil }
		if entry ~= nil then
			v.itemId = entry.itemId
			v.instanceId = entry.instanceId
			local def = defOf(defs, entry.itemId)
			if def ~= nil then
				if type(def.Name) == "string" then
					v.name = def.Name
				end
				if finite(def.armor) then
					v.armor = def.armor
				end
			end
		end
		if cell.slot == "offhand" and blocked then
			v.disabled = "two_handed"
		end
		table.insert(out, v)
	end
	return out
end

-- An inventory stack that may be equipped: an Armor def with an equipSlot, quantity 1, not secured.
function EquipmentView.isEquippable(stack: any, defs: any): boolean
	if type(stack) ~= "table" or stack.secured == true or stack.quantity ~= 1 then
		return false
	end
	local def = defOf(defs, stack.itemId)
	return def ~= nil and def.Type == "Armor" and type(def.equipSlot) == "string" and def.equipSlot ~= ""
end

-- An item the grid offers to use: Consumables only (Tools are equipped through the hotbar, not used here).
function EquipmentView.isUsable(itemId: any, defs: any): boolean
	local def = defOf(defs, itemId)
	return def ~= nil and def.Type == "Consumable"
end

-- An item the grid offers to take in hand (the server wields it through the hotbar).
function EquipmentView.isHoldable(itemId: any, defs: any): boolean
	local def = defOf(defs, itemId)
	return def ~= nil and def.Type == "Tool"
end

-- Commands (shape of InventoryProtocol equip / unequip). nil when anything is unusable.
function EquipmentView.equipCmd(model: any, stack: any, slot: any): { [string]: any }?
	if type(model) ~= "table" or not revOk(model.rev) then
		return nil
	end
	if type(stack) ~= "table" or not idOk(stack.instanceId) or stack.secured == true then
		return nil
	end
	if slot ~= nil and not idOk(slot) then
		return nil
	end
	local cmd: { [string]: any } = { op = "equip", id = stack.instanceId, rev = model.rev }
	if slot ~= nil then
		cmd.slot = slot
	end
	return cmd
end

function EquipmentView.unequipCmd(model: any, slot: any): { [string]: any }?
	if type(model) ~= "table" or not revOk(model.rev) or not idOk(slot) then
		return nil
	end
	return { op = "unequip", slot = slot, rev = model.rev }
end

local function selectedStack(model: any): any
	if type(model) ~= "table" or type(model.selectedId) ~= "string" or type(model.stacks) ~= "table" then
		return nil
	end
	for _, s in ipairs(model.stacks) do
		if type(s) == "table" and s.instanceId == model.selectedId then
			return s
		end
	end
	return nil
end

local function isWorn(model: any, slot: string): boolean
	if type(model.equipment) ~= "table" then
		return false
	end
	for _, e in ipairs(model.equipment) do
		if type(e) == "table" and e.slot == slot then
			return true
		end
	end
	return false
end

-- A click on a doll slot: with an equippable selected stack that fits the slot -> equip there; else a
-- worn slot -> unequip; else nothing.
function EquipmentView.slotClick(model: any, slot: any, core: any, defs: any): { [string]: any }?
	if type(model) ~= "table" or not idOk(slot) then
		return nil
	end
	local stack = selectedStack(model)
	if stack ~= nil and EquipmentView.isEquippable(stack, defs) then
		local def = defOf(defs, stack.itemId)
		local allowed = if type(core) == "table"
				and type(core.CATEGORY_SLOTS) == "table"
				and def ~= nil
			then core.CATEGORY_SLOTS[def.equipSlot]
			else nil
		if type(allowed) == "table" and table.find(allowed, slot) ~= nil then
			return EquipmentView.equipCmd(model, stack, slot)
		end
	end
	if isWorn(model, slot) then
		return EquipmentView.unequipCmd(model, slot)
	end
	return nil
end

-- Total worn armor and the damage reduction fraction it gives against a raw hit (ESTIMATE: base numbers
-- only, see the header). estimated is always true.
function EquipmentView.armorSummary(
	equipment: any,
	core: any,
	defs: any
): { total: number, reduction: number, estimated: boolean }
	local empty = { total = 0, reduction = 0, estimated = true }
	if type(core) ~= "table" or type(core.totalArmor) ~= "function" or type(core.mitigate) ~= "function" then
		return empty
	end
	local okTotal, total = pcall(core.totalArmor, toState(equipment), defs)
	if not okTotal or not finite(total) or total < 0 then
		return empty
	end
	local okMit, after = pcall(core.mitigate, 100, total)
	if not okMit or not finite(after) then
		return { total = total, reduction = 0, estimated = true }
	end
	return { total = total, reduction = math.clamp(1 - after / 100, 0, 1), estimated = true }
end

-- ----- pending-op tracker and reject texts (the server reject carries no op) -----

export type Pending = { op: string?, at: number }

function EquipmentView.newPending(): Pending
	return { op = nil, at = 0 }
end

-- Remembers the equip/unequip that was just sent. now is an injected clock reading (seconds).
function EquipmentView.pendingMark(state: any, op: any, now: any)
	if type(state) ~= "table" or not finite(now) then
		return
	end
	if op == "equip" or op == "unequip" then
		state.op = op
		state.at = now
	else
		state.op = nil
	end
end

function EquipmentView.pendingClear(state: any)
	if type(state) == "table" then
		state.op = nil
	end
end

-- True while an equip/unequip waits for its answer.
function EquipmentView.isPending(state: any, now: any): boolean
	if type(state) ~= "table" or (state.op ~= "equip" and state.op ~= "unequip") or not finite(now) then
		return false
	end
	if not finite(state.at) then
		return false
	end
	local age = now - state.at
	return age >= 0 and age <= PENDING_TTL
end

-- ----- double-click detection (pure; the caller owns the state table and the clock) -----

local DOUBLE_CLICK_WINDOW = 0.35 -- seconds
EquipmentView.DOUBLE_CLICK_WINDOW = DOUBLE_CLICK_WINDOW

-- state: { id: string?, at: number } (a plain table the caller keeps). True when this click on
-- instanceId follows a click on the SAME instance within the window; the state is then cleared so a
-- third click starts a new pair. Any other click records itself and returns false. Bad input: false.
function EquipmentView.isDoubleClick(state: any, instanceId: any, now: any): boolean
	if type(state) ~= "table" or not idOk(instanceId) or not finite(now) then
		return false
	end
	local prevAt = state.at
	if
		state.id == instanceId
		and finite(prevAt)
		and now - prevAt >= 0
		and now - prevAt <= DOUBLE_CLICK_WINDOW
	then
		state.id = nil
		state.at = 0
		return true
	end
	state.id = instanceId
	state.at = now
	return false
end

local EQUIP_TEXT: { [string]: string } = {
	not_allowed = "Cannot equip that",
	full = "Inventory full, nothing to swap into",
	unavailable = "Unavailable right now",
	rate_limited = "Too fast, slow down",
	bad_request = "Action rejected",
	not_found = "Item no longer there",
}

-- Text for a reject code. `stale` is silent (a fresh snapshot follows). Precedence: loot text (when
-- opts.lootText is a function and opts.lootOpen is true), then the equip text while an equip/unequip is
-- pending, then opts.genericText (a function code -> string?). A matched equip answer consumes the
-- pending mark. `no_room` has no equip text and falls through to the generic one.
function EquipmentView.rejectText(code: any, state: any, now: any, opts: any): string?
	if type(code) ~= "string" or code == "stale" then
		return nil
	end
	local o: any = if type(opts) == "table" then opts else {}
	if o.lootOpen == true and type(o.lootText) == "function" then
		local ok, text = pcall(o.lootText, code)
		if ok and type(text) == "string" then
			return text
		end
	end
	if EquipmentView.isPending(state, now) then
		local text = EQUIP_TEXT[code]
		if text ~= nil then
			EquipmentView.pendingClear(state)
			return text
		end
	end
	if type(o.genericText) == "function" then
		local ok, text = pcall(o.genericText, code)
		if ok and type(text) == "string" then
			return text
		end
	end
	return nil
end

return EquipmentView
