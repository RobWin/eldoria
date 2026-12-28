--!strict
-- Tests for slice S4a: src/shared/Eldoria/EquipmentView.luau (pure view model of the equipment panel).
-- Subject: { view, core, create, defs, layout, protocol, read }. `core` is the default EquipmentCore,
-- `create(opts)` builds a configured one, `defs` is the real ItemData.Items.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function worn(slot: string, id: string, itemId: string): any
	return { slot = slot, instanceId = id, itemId = itemId }
end

local function stackOf(id: string, itemId: string, qty: number?, secured: boolean?): any
	return {
		instanceId = id,
		itemId = itemId,
		quantity = qty or 1,
		secured = secured == true,
		x = 0,
		y = 0,
		rotated = false,
		w = 1,
		h = 1,
	}
end

local function model(s: any, stacks: { any }, selected: string?, equipment: { any }?): any
	local m = s.layout.invNewModel()
	local snap: any = { t = "snapshot", rev = 12, w = 10, h = 6, stacks = stacks, equipment = equipment }
	expect(s.layout.invApplySnapshot(m, snap), "snapshot applies")
	m.selectedId = selected
	return m
end

local function byslot(list: { any }, slot: string): any
	for _, v in list do
		if v.slot == slot then
			return v
		end
	end
	return nil
end

local function valid(s: any, cmd: any, op: string)
	expect(cmd ~= nil and cmd.op == op, "command " .. op .. " expected")
	local clean, err = s.protocol.validateCommand(cmd)
	expect(clean ~= nil, "validateCommand rejected " .. op .. ": " .. tostring(err))
end

local cases: { Case } = {
	{
		name = "s4a slotLayout: default slots, ring2 only with ringSlots=2, fallback for unknown slots",
		run = function(s)
			local V = s.view
			local cells = V.slotLayout(s.core)
			local slots = {}
			for _, c in cells do
				slots[c.slot] = c
			end
			for _, name in
				{
					"head",
					"chest",
					"legs",
					"feet",
					"hands",
					"offhand",
					"ring1",
					"neck",
					"weapon1",
					"weapon2",
					"tool",
				}
			do
				expect(slots[name] ~= nil, "default slot " .. name)
			end
			expect(slots.ring2 == nil and #cells == 11, "no ring2 by default")
			expect(slots.head.col == 1 and slots.head.row == 1, "head top of the left column")
			expect(
				slots.chest.col == 1 and slots.hands.col == 1 and slots.hands.row > slots.chest.row,
				"hands below chest in the left column"
			)
			expect(slots.neck.col == 1 and slots.neck.row == 2, "neck under head")
			expect(slots.legs.col == 2 and slots.feet.col == 2, "legs and feet in the right column")
			expect(
				slots.offhand.col == 2 and slots.offhand.row > slots.ring1.row,
				"offhand right, below the ring"
			)
			expect(slots.legs.row == 1 and slots.feet.row > slots.legs.row, "legs then feet")
			expect(slots.ring1.col == 2, "ring right")
			expect(
				slots.weapon1.col == 1 and slots.weapon2.row == slots.weapon1.row + 1 and slots.tool.col == 2,
				"weapons left, tool right, below the armor"
			)
			expect(
				slots.weapon1.label == "Weapon 1"
					and slots.weapon2.label == "Weapon 2"
					and slots.tool.label == "Tool",
				"hand labels"
			)
			expect(slots.head.label == "Head" and slots.ring1.label == "Ring", "labels")
			local two = s.create({ ringSlots = 2 })
			local c2 = V.slotLayout(two)
			expect(#c2 == 12 and byslot(c2, "ring2") ~= nil, "ring2 with ringSlots=2")
			expect(V.slotLayout(nil) ~= nil and #V.slotLayout(nil) == 0, "nil core = empty layout")
			expect(#V.slotLayout({ SLOT_ORDER = "x" }) == 0, "bad SLOT_ORDER = empty")
			local fake: any = { SLOT_ORDER = { "head", "trinket", "charm", "relic", "gem", "", 5 :: any } }
			local f1 = V.slotLayout(fake)
			local f2 = V.slotLayout(fake)
			expect(#f1 == 5, "empty and non-string slots dropped")
			local seen = {}
			for i, c in f1 do
				expect(c.slot == f2[i].slot and c.col == f2[i].col and c.row == f2[i].row, "deterministic")
				local key = c.col .. ":" .. c.row
				expect(not seen[key], "no overlap")
				seen[key] = true
			end
			local trinket = byslot(f1, "trinket")
			expect(
				trinket.col == 1 and trinket.row == 2 and trinket.label == "Trinket",
				"unknown slots go after the known ones, alternating columns (left first)"
			)
			expect(byslot(f1, "charm").col == 2 and byslot(f1, "charm").row == 1, "second unknown: right")
			for _, c in f1 do
				expect(c.col >= 1 and c.col <= V.COLS and c.row >= 1 and c.row <= 3, "dense rows")
			end
		end,
	},
	{
		name = "slice3a characterWindowLayout: both cores, every slot once, no overlap, inside, symmetric",
		run = function(s)
			local V, L = s.view, s.layout
			local CELL, GAP, PAD, HEADER, FOOTER, FIG_GAP = 56, 6, 10, 28, 22, 8
			local FIG_W, FIG_H = 190, 300
			local cores = {
				{ core = s.core, slots = 11, left = 6, right = 5 },
				{ core = s.create({ ringSlots = 2 }), slots = 12, left = 6, right = 6 },
			}
			local extra = { headerH = HEADER, footerH = FOOTER, figureGap = FIG_GAP }
			for _, entry in cores do
				local cells = V.slotLayout(entry.core)
				local win = L.characterWindowLayout(cells, FIG_W, FIG_H, CELL, GAP, PAD, extra)
				local name = entry.slots .. " slots"
				expect(#cells == entry.slots and #win.cells == entry.slots, name .. ": count")
				local seen: { [string]: boolean } = {}
				local perCol = { 0, 0 }
				for _, c in win.cells do
					expect(not seen[c.slot], name .. ": slot twice " .. c.slot)
					seen[c.slot] = true
					perCol[c.col] += 1
				end
				for _, c in cells do
					expect(seen[c.slot] == true, name .. ": slot missing " .. c.slot)
				end
				expect(
					perCol[1] == entry.left and perCol[2] == entry.right,
					name .. ": columns " .. perCol[1] .. " + " .. perCol[2]
				)
				-- No overlap among cells, figure and armor line; everything inside the panel below the header.
				local rects: { any } = {
					{
						name = "figure",
						x = win.figure.x,
						y = win.figure.y,
						w = win.figure.w,
						h = win.figure.h,
					},
					{
						name = "footer",
						x = win.footer.x,
						y = win.footer.y,
						w = win.footer.w,
						h = win.footer.h,
					},
				}
				for _, c in win.cells do
					table.insert(rects, { name = c.slot, x = c.x, y = c.y, w = c.w, h = c.h })
				end
				for i, a in rects do
					expect(a.x >= PAD and a.x + a.w <= win.w - PAD, name .. ": " .. a.name .. " inside (x)")
					expect(
						a.y >= HEADER + PAD and a.y + a.h <= win.h - PAD,
						name .. ": " .. a.name .. " inside (y)"
					)
					for j = i + 1, #rects do
						local b = rects[j]
						local apart = a.x + a.w <= b.x
							or b.x + b.w <= a.x
							or a.y + a.h <= b.y
							or b.y + b.h <= a.y
						expect(apart, name .. ": overlap " .. a.name .. " / " .. b.name)
					end
				end
				-- Columns symmetric around the figure, and a minimum gap to it.
				local leftX, rightX = math.huge, -math.huge
				for _, c in win.cells do
					leftX = math.min(leftX, c.x)
					rightX = math.max(rightX, c.x)
				end
				expect(leftX == PAD, name .. ": left column at the pad")
				expect(win.w - (rightX + CELL) == leftX, name .. ": right column mirrors the left one")
				expect(
					win.figure.x - (leftX + CELL) == rightX - (win.figure.x + win.figure.w),
					name .. ": figure gap equal on both sides"
				)
				expect(win.figure.x - (leftX + CELL) >= FIG_GAP, name .. ": figure gap at least the minimum")
				expect(
					math.abs(win.figure.x + win.figure.w / 2 - win.w / 2) < 1e-9,
					name .. ": figure centred"
				)
				-- Height covers the taller column (6 x 56 + 5 x 6 = 366 > the 300 figure).
				local rows = math.max(entry.left, entry.right)
				local tallest = rows * CELL + (rows - 1) * GAP
				expect(win.columnH == tallest, name .. ": column height " .. win.columnH)
				expect(
					win.h == HEADER + PAD + math.max(FIG_H, tallest) + FOOTER + PAD,
					name .. ": panel height " .. win.h
				)
				for _, c in win.cells do
					expect(c.y + c.h <= win.footer.y, name .. ": " .. c.slot .. " ends above the armor line")
				end
				expect(
					win.w == L.equipPanelWidth(2 * CELL + 2 * FIG_GAP + FIG_W, PAD),
					name .. ": width through equipPanelWidth"
				)
			end
			-- The 6-cell column is taller than the figure: 366 > 300 pushes the height, with and without ring2.
			for _, entry in cores do
				local win =
					L.characterWindowLayout(V.slotLayout(entry.core), FIG_W, FIG_H, CELL, GAP, PAD, extra)
				expect(win.w == 338 and win.h == 436 and win.columnH == 366, "338 x 436, columns 366")
			end
		end,
	},
	{
		name = "s4a slotLayout: cells fit a 1280x720 panel without overlap",
		run = function(s)
			local V = s.view
			local ringTwo = s.create({ ringSlots = 2 })
			for _, core in { s.core, ringTwo } do
				local cells = V.slotLayout(core)
				local cell, gap = 56, 6
				local w, h = V.layoutSize(cells, cell, gap)
				expect(w > 0 and h > 0 and w <= 1280 / 2 and h <= 720 - 80, "doll fits the screen")
				local rects: { any } = {}
				for _, c in cells do
					local x, y = V.cellOrigin(c, cell, gap)
					expect(
						x >= 0 and y >= 0 and x + cell <= w and y + cell <= h,
						"cell inside the doll " .. c.slot
					)
					for _, r in rects do
						local apart = x + cell <= r.x or r.x + cell <= x or y + cell <= r.y or r.y + cell <= y
						expect(apart, "cells overlap: " .. c.slot .. " / " .. r.slot)
					end
					table.insert(rects, { x = x, y = y, slot = c.slot })
				end
			end
			local w0, h0 = V.layoutSize({}, 0 / 0, 4)
			expect(w0 == 0 and h0 == 0, "NaN cell size = 0")
			local w1 = V.layoutSize(V.slotLayout(s.core), -1, 4)
			expect(w1 == 0, "negative cell size = 0")
		end,
	},
	{
		name = "s4a slotsView: snapshot without equipment, worn slots, bad entries",
		run = function(s)
			local V = s.view
			local empty = V.slotsView(nil, s.core, s.defs, nil)
			expect(#empty == 11, "all slots listed")
			for _, v in empty do
				expect(v.empty == true and v.itemId == nil and v.disabled == nil, "empty cell " .. v.slot)
			end
			local view = V.slotsView({
				worn("head", "i1", "IronHelm"),
				worn("chest", "i2", "NoSuchItem"),
				{ slot = "legs" },
				"junk",
				worn("head", "i9", "LeatherCap"),
			}, s.core, s.defs, nil)
			local head = byslot(view, "head")
			expect(head.empty == false and head.itemId == "IronHelm" and head.instanceId == "i1", "head worn")
			expect(head.name == "Iron Helm" and head.armor == 8, "name and armor from defs; first entry wins")
			local chest = byslot(view, "chest")
			expect(chest.empty == false and chest.name == nil and chest.armor == nil, "unknown def tolerated")
			expect(byslot(view, "legs").empty == true, "incomplete entry dropped")
			expect(#V.slotsView("nope", s.core, nil, nil) == 11, "bad equipment and defs do not raise")
			expect(#V.slotsView(nil, nil, nil, nil) == 0, "no core = no cells")
		end,
	},
	{
		name = "s4a slotsView: two-handed weapon disables the offhand",
		run = function(s)
			local V = s.view
			local held2h = V.slotsView(nil, s.core, s.defs, "ElderStaff")
			expect(
				byslot(held2h, "offhand").disabled == "two_handed",
				"offhand disabled by a two-handed weapon"
			)
			expect(byslot(held2h, "head").disabled == nil, "other slots unaffected")
			local withShield =
				V.slotsView({ worn("offhand", "o1", "WoodenShield") }, s.core, s.defs, "ElderStaff")
			local off = byslot(withShield, "offhand")
			expect(off.disabled == "two_handed" and off.empty == false, "worn offhand is flagged too")
			expect(
				byslot(V.slotsView(nil, s.core, s.defs, "WoodenSword"), "offhand").disabled == nil,
				"one-handed"
			)
			expect(byslot(V.slotsView(nil, s.core, s.defs, nil), "offhand").disabled == nil, "nothing held")
			expect(byslot(V.slotsView(nil, s.core, s.defs, 0 / 0), "offhand").disabled == nil, "NaN held id")
			expect(
				byslot(V.slotsView(nil, s.core, s.defs, "Unknown"), "offhand").disabled == nil,
				"unknown held id"
			)
			local off2 = s.create({ twoHandedBlocksOffhand = false })
			expect(
				byslot(V.slotsView(nil, off2, s.defs, "ElderStaff"), "offhand").disabled == nil,
				"rule off"
			)
		end,
	},
	{
		name = "s4a isEquippable: armor, weapons and tools, quantity 1, not secured",
		run = function(s)
			local V, d = s.view, s.defs
			expect(V.isEquippable(stackOf("a", "LeatherCap"), d), "armor is equippable")
			expect(not V.isEquippable(stackOf("a", "LeatherCap", 1, true), d), "secured is greyed out")
			expect(not V.isEquippable(stackOf("a", "LeatherCap", 2), d), "quantity 2")
			expect(not V.isEquippable(stackOf("a", "Wood"), d), "material")
			expect(V.isEquippable(stackOf("a", "OldSword"), d), "weapon")
			expect(V.isEquippable(stackOf("a", "StoneAxe"), d), "tool")
			expect(not V.isEquippable(stackOf("a", "OldSword", 1, true), d), "secured weapon")
			for itemId, def in pairs(d) do
				if def.Type == "Tool" then
					expect(V.isEquippable(stackOf("a", itemId), d), itemId .. " has a hand slot")
				end
			end
			expect(not V.isEquippable(stackOf("a", "Nope"), d), "unknown item")
			expect(
				not V.isEquippable(nil, d) and not V.isEquippable({}, d) and not V.isEquippable("x", d),
				"bad stack"
			)
			expect(not V.isEquippable(stackOf("a", "LeatherCap"), nil), "no defs")
			expect(not V.isEquippable({ itemId = "LeatherCap", quantity = 0 / 0 }, d), "NaN quantity")
		end,
	},
	{
		name = "s4a equipCmd and unequipCmd build valid protocol commands; bad input is nil",
		run = function(s)
			local V = s.view
			local m = model(s, { stackOf("a", "LeatherCap") }, "a")
			local e1 = V.equipCmd(m, m.stacks[1], nil)
			valid(s, e1, "equip")
			expect(e1.id == "a" and e1.rev == 12 and e1.slot == nil, "equip without slot")
			local e2 = V.equipCmd(m, m.stacks[1], "head")
			valid(s, e2, "equip")
			expect(e2.slot == "head", "equip with slot")
			local u = V.unequipCmd(m, "chest")
			valid(s, u, "unequip")
			expect(u.slot == "chest" and u.rev == 12, "unequip fields")
			expect(V.equipCmd(nil, m.stacks[1]) == nil and V.unequipCmd(nil, "head") == nil, "nil model")
			expect(V.equipCmd({}, m.stacks[1]) == nil, "model without rev")
			expect(V.equipCmd({ rev = 0 / 0 }, m.stacks[1]) == nil, "NaN rev")
			expect(V.equipCmd({ rev = math.huge }, m.stacks[1]) == nil, "inf rev")
			expect(V.equipCmd({ rev = -1 }, m.stacks[1]) == nil, "negative rev")
			expect(V.equipCmd({ rev = 1.5 }, m.stacks[1]) == nil, "fractional rev")
			expect(
				V.equipCmd(m, nil) == nil
					and V.equipCmd(m, {}) == nil
					and V.equipCmd(m, { instanceId = 5 }) == nil,
				"bad stack"
			)
			expect(V.equipCmd(m, stackOf("a", "LeatherCap", 1, true)) == nil, "secured stack")
			expect(V.equipCmd(m, m.stacks[1], 5) == nil and V.equipCmd(m, m.stacks[1], "") == nil, "bad slot")
			expect(
				V.unequipCmd(m, nil) == nil and V.unequipCmd(m, "") == nil and V.unequipCmd(m, 3) == nil,
				"bad unequip slot"
			)
			expect(V.unequipCmd(m, string.rep("x", 65)) == nil, "slot too long")
			local zero = V.unequipCmd({ rev = 0 }, "head")
			valid(s, zero, "unequip")
		end,
	},
	{
		name = "s4a slotClick: equip, unequip and nothing",
		run = function(s)
			local V = s.view
			local stacks = {
				stackOf("cap", "LeatherCap"),
				stackOf("ring", "CopperRing"),
				stackOf("wood", "Wood", 5),
				stackOf("sec", "IronHelm", 1, true),
			}
			local m = model(s, stacks, "cap", { worn("chest", "w1", "LeatherJerkin") })
			local c = V.slotClick(m, "head", s.core, s.defs)
			valid(s, c, "equip")
			expect(c.id == "cap" and c.slot == "head", "equip into the matching slot")
			local wrong = V.slotClick(m, "legs", s.core, s.defs)
			expect(wrong == nil, "selected armor does not fit legs and legs are empty")
			local over = V.slotClick(m, "chest", s.core, s.defs)
			valid(s, over, "unequip")
			expect(over.slot == "chest", "wrong-slot click on a worn slot unequips")
			expect(V.slotClick(m, "feet", s.core, s.defs) == nil, "empty slot, no fit")
			m.selectedId = "ring"
			expect(V.slotClick(m, "ring1", s.core, s.defs).slot == "ring1", "ring into ring1")
			expect(V.slotClick(m, "ring2", s.core, s.defs) == nil, "no ring2 in the default core")
			local two = s.create({ ringSlots = 2 })
			expect(V.slotClick(m, "ring2", two, s.defs).slot == "ring2", "ring into ring2 with ringSlots=2")
			m.selectedId = "wood"
			expect(V.slotClick(m, "head", s.core, s.defs) == nil, "material is not equippable")
			expect(
				V.slotClick(m, "chest", s.core, s.defs).op == "unequip",
				"not equippable: worn slot unequips"
			)
			m.selectedId = "sec"
			expect(V.slotClick(m, "head", s.core, s.defs) == nil, "secured stack is not equipped")
			m.selectedId = nil
			expect(
				V.slotClick(m, "chest", s.core, s.defs).op == "unequip",
				"no selection: worn slot unequips"
			)
			expect(V.slotClick(m, "head", s.core, s.defs) == nil, "no selection, empty slot")
			m.selectedId = "gone"
			expect(V.slotClick(m, "head", s.core, s.defs) == nil, "selection no longer exists")
			expect(V.slotClick(nil, "head", s.core, s.defs) == nil, "nil model")
			expect(
				V.slotClick(m, nil, s.core, s.defs) == nil and V.slotClick(m, 7, s.core, s.defs) == nil,
				"bad slot"
			)
			expect(V.slotClick(m, "chest", nil, nil).op == "unequip", "no core still unequips")
			m.rev = 0 / 0
			expect(V.slotClick(m, "chest", s.core, s.defs) == nil, "NaN rev gives nothing")
		end,
	},
	{
		name = "s4a armorSummary: estimated total and reduction fraction",
		run = function(s)
			local V = s.view
			local none = V.armorSummary(nil, s.core, s.defs)
			expect(none.total == 0 and none.reduction == 0 and none.estimated == true, "no equipment")
			local sum = V.armorSummary({
				worn("head", "i1", "IronHelm"),
				worn("chest", "i2", "LeatherJerkin"),
				worn("neck", "i3", "WardAmulet"),
			}, s.core, s.defs)
			expect(sum.total == 20, "8 + 10 + 2")
			local expected = 1 - s.core.mitigate(100, 20) / 100
			expect(math.abs(sum.reduction - expected) < 1e-9, "reduction from mitigate")
			expect(sum.reduction > 0 and sum.reduction < 0.8, "fraction below the cap")
			local custom = s.create({ armorFormula = { maxReduction = 0.5, halfPoint = 10 } })
			local c = V.armorSummary({ worn("head", "i1", "IronHelm") }, custom, s.defs)
			expect(math.abs(c.reduction - 0.5 * 8 / 18) < 1e-9, "bound config is used")
			local bad = V.armorSummary("x", nil, nil)
			expect(bad.total == 0 and bad.reduction == 0 and bad.estimated == true, "bad input")
			local unknown = V.armorSummary({ worn("head", "i1", "Nope") }, s.core, s.defs)
			expect(unknown.total == 0 and unknown.reduction == 0, "unknown def counts as 0")
		end,
	},
	{
		name = "s4a pending tracker and rejectText: every code, stale silent, precedence",
		run = function(s)
			local V = s.view
			local st = V.newPending()
			local generic = function(code: string): string?
				return ({ no_room = "No room there", busy = "Busy, try again" })[code]
			end
			local lootText = function(code: string): string?
				return ({ full = "Loot: full", not_allowed = "Loot: no" })[code]
			end
			local opts = { genericText = generic }
			expect(not V.isPending(st, 0), "nothing pending")
			V.pendingMark(st, "equip", 10)
			expect(V.isPending(st, 10) and V.isPending(st, 15), "pending within the window")
			expect(not V.isPending(st, 15.01) and not V.isPending(st, 9), "expired / clock went back")
			expect(not V.isPending(st, 0 / 0), "NaN clock")
			local expectedTexts: { [string]: string } = {
				not_allowed = "Cannot equip that",
				full = "Inventory full, nothing to swap into",
				unavailable = "Unavailable right now",
				rate_limited = "Too fast, slow down",
				bad_request = "Action rejected",
				not_found = "Item no longer there",
			}
			for code, text in expectedTexts do
				V.pendingMark(st, "equip", 10)
				expect(V.rejectText(code, st, 11, opts) == text, "equip text for " .. code)
				expect(not V.isPending(st, 11), "answer consumes the mark: " .. code)
			end
			V.pendingMark(st, "unequip", 20)
			expect(V.rejectText("full", st, 21, opts) == expectedTexts.full, "unequip full")
			V.pendingMark(st, "equip", 30)
			expect(V.rejectText("stale", st, 31, opts) == nil, "stale is silent")
			expect(V.isPending(st, 31), "stale keeps the mark")
			expect(V.rejectText("no_room", st, 31, opts) == "No room there", "no_room falls to generic")
			expect(V.rejectText("busy", st, 31, opts) == "Busy, try again", "busy falls to generic")
			V.pendingMark(st, "equip", 40)
			expect(V.rejectText("not_allowed", st, 50, nil) == nil, "expired mark, no generic: nil")
			expect(
				V.rejectText("not_allowed", V.newPending(), 50, opts) == nil,
				"no pending, generic has none"
			)
			local both = { genericText = generic, lootText = lootText, lootOpen = true }
			V.pendingMark(st, "equip", 60)
			expect(
				V.rejectText("full", st, 61, both) == "Loot: full",
				"loot text wins while the loot window is open"
			)
			expect(V.isPending(st, 61), "loot text does not consume the equip mark")
			expect(
				V.rejectText("unavailable", st, 61, both) == expectedTexts.unavailable,
				"no loot text: equip text"
			)
			V.pendingMark(st, "equip", 70)
			local closed = { genericText = generic, lootText = lootText, lootOpen = false }
			expect(V.rejectText("full", st, 71, closed) == expectedTexts.full, "loot closed: equip text")
			expect(V.rejectText("stale", st, 71, both) == nil, "stale silent with loot open")
			expect(
				V.rejectText(nil, st, 71, both) == nil and V.rejectText(5, st, 71, both) == nil,
				"bad code"
			)
			expect(V.rejectText("full", nil, nil, nil) == nil, "bad state and clock")
			expect(V.rejectText("full", st, 71, {
				genericText = function(): string
					error("boom")
				end,
			}) == nil, "erroring callback")
			V.pendingMark(st, "move", 80)
			expect(not V.isPending(st, 80), "other ops are not tracked")
			V.pendingMark(nil, "equip", 1)
			V.pendingMark(st, "equip", 0 / 0)
			expect(not V.isPending(st, 1), "bad mark input ignored")
		end,
	},
	{
		name = "s4b layoutSize/cellOrigin never raise on nil or malformed cells; isPending checks state.at",
		run = function(s)
			local V = s.view
			local w, h = V.layoutSize(nil, 56, 6)
			expect(w == 0 and h == 0, "nil cells give 0, 0")
			local mixed: { any } = { false, { col = "x", row = 2 }, {}, { col = 3, row = 5 } }
			w, h = V.layoutSize(mixed, 56, 6)
			expect(w == 180 and h == 304, "malformed entries are skipped, the doll is 180 x 304")
			local x, y = V.cellOrigin(nil, 56, 6)
			expect(x == 0 and y == 0, "nil cell origin")
			x, y = V.cellOrigin({ col = "a", row = 1 }, 56, 6)
			expect(x == 0 and y == 0, "bad col")
			x, y = V.cellOrigin({ col = 2, row = 3 }, 0 / 0, 6)
			expect(x == 0 and y == 0, "bad size")
			x, y = V.cellOrigin({ col = 2, row = 3 }, 56, 6)
			expect(x == 62 and y == 124, "normal origin")
			local st: any = { op = "equip", at = "soon" }
			expect(V.isPending(st, 5) == false, "non-number at is not pending")
			st.at = nil
			expect(V.isPending(st, 5) == false, "nil at is not pending")
			st.at = 0 / 0
			expect(V.isPending(st, 5) == false, "NaN at is not pending")
		end,
	},
	{
		name = "s4b isDoubleClick: same instance within 0.35 s, fake clock, state resets",
		run = function(s)
			local V = s.view
			local st: any = { id = nil, at = 0 }
			expect(V.isDoubleClick(st, "a", 10) == false, "first click")
			expect(V.isDoubleClick(st, "a", 10.2) == true, "second click inside the window")
			expect(V.isDoubleClick(st, "a", 10.3) == false, "a third click starts a new pair")
			expect(V.isDoubleClick(st, "a", 10.6) == true, "inside the window after a reset")
			expect(V.isDoubleClick(st, "a", 20) == false, "arm")
			expect(V.isDoubleClick(st, "a", 20.36) == false, "too late")
			expect(V.isDoubleClick(st, "b", 20.5) == false, "other instance")
			expect(V.isDoubleClick(st, "a", 20.6) == false, "back to the first instance is no pair")
			expect(V.isDoubleClick(st, "a", 30) == false, "arm again")
			expect(V.isDoubleClick(st, "a", 29) == false, "a clock that went back is no pair")
			expect(V.isDoubleClick(nil, "a", 1) == false, "nil state")
			expect(V.isDoubleClick(st, nil, 1) == false and V.isDoubleClick(st, "", 1) == false, "bad id")
			expect(
				V.isDoubleClick(st, "a", 0 / 0) == false and V.isDoubleClick(st, "a", "x") == false,
				"bad clock"
			)
			expect(V.DOUBLE_CLICK_WINDOW == 0.35, "window constant")
		end,
	},
	{
		name = "s4b panel source guard: allowlists, no remotes or frame loops, timeouts, theme colours",
		run = function(s)
			local panel = s.read("src/client/EldoriaEquipmentPanel.luau")
			local function has(needle: string): boolean
				return string.find(panel, needle, 1, true) ~= nil
			end
			for _, bad in
				{
					"OnClientEvent",
					"FireServer",
					"RemoteEvent",
					"rbxassetid",
					"RunService",
					"Heartbeat",
					"RenderStepped",
					"SetAsync",
					"UpdateAsync",
					"RemoveAsync",
					"\r",
				}
			do
				expect(not has(bad), "forbidden text in the panel: " .. bad)
			end
			expect(has("Disconnect") and has("CharacterRemoving"), "connections dropped on character removal")
			expect(has("CharacterAdded") and has('FindFirstChildOfClass("Tool")'), "held item hook")
			expect(
				has("{ Disconnect = conditionClient.onChanged(redraw) }"),
				"onChanged returns a function: wrapped for destroy()"
			)
			expect(
				has("EquipmentView.slotsView") and has("EquipmentView.slotClick"),
				"uses slotsView and slotClick"
			)
			expect(
				has("CharacterStats.compute")
					and has("CharacterStats.compare")
					and has("EquipmentCore.create(nil)"),
				"stats lines and core"
			)
			local waits = 0
			for args in string.gmatch(panel, "WaitForChild%(([^)]*)%)") do
				waits += 1
				expect(string.find(args, ",", 1, true) ~= nil, "WaitForChild without a timeout: " .. args)
			end
			expect(waits >= 1, "the scan found WaitForChild calls")
			expect(
				string.find(panel, "Color3%.fromRGB%(%s*[%d%-%.]") == nil,
				"colours come from UiTheme.palette, no literal numbers"
			)
			expect(has("UiTheme.palette"), "palette")
			local classes = {
				Frame = true,
				TextLabel = true,
				TextButton = true,
				UICorner = true,
				UIGradient = true, -- slice 3a: figure backdrop fill and vignette edges (no enum needed: Rotation is a number)
				UIScale = true, -- small screens: fitted into the view (UiLayout.fitScale)
			}
			local enums = {
				Font = true,
				TextXAlignment = true,
				TextYAlignment = true,
			}
			expect(
				not has("UIStroke"),
				"no stroke anywhere in the panel (cell rings come from kit.styleCell)"
			)
			expect(
				not has("ImageLabel") and not has("ViewportFrame"),
				"no image, no portrait code inside the panel"
			)
			expect(
				has("UiLayout.characterWindowLayout(") and has("layout.w") and has("layout.h"),
				"one pure layout for the size and the cells"
			)
			expect(
				not has("EquipmentView.cellOrigin") and not has("DOLL_W") and not has("PANEL_W"),
				"no second pixel formula in the panel"
			)
			local _, gradients = string.gsub(panel, 'Instance%.new%("UIGradient"%)', "")
			expect(gradients == 2, "one fill gradient and one gradient for the four vignette edges")
			expect(has("VignetteTop") and has("VignetteRight"), "vignette edges")
			local seen = 0
			for name in string.gmatch(panel, 'Instance%.new%("(%w+)"') do
				seen += 1
				expect(classes[name] == true, "class not on the allowlist: " .. name)
			end
			for name in string.gmatch(panel, "Enum%.(%w+)%.") do
				seen += 1
				expect(enums[name] == true, "enum not on the allowlist: " .. name)
			end
			expect(seen >= 8, "the scan found the Instance and enum uses")
		end,
	},
	{
		name = "s4b grid wiring guard: one consumer, panel load, right-click, reject text, pending mark",
		run = function(s)
			local grid = s.read("src/client/EldoriaInventoryGrid.luau")
			local function has(needle: string): boolean
				return string.find(grid, needle, 1, true) ~= nil
			end
			local _, n = string.gsub(grid, "OnClientEvent:Connect", "")
			expect(n == 1, "exactly one OnClientEvent consumer")
			expect(has("EldoriaEquipmentPanel") and has("pcall"), "panel loaded with pcall")
			expect(has('"MouseButton2"'), "right-click by name")
			expect(
				has("EquipmentView.rejectText") and has("pendingMark") and has("pendingClear"),
				"pending state"
			)
			expect(has("EquipmentView.isDoubleClick") and has("EquipmentView.equipCmd"), "double-click equip")
			expect(has("equipPanel.onOwnModel(model)") and has("equipPanel.place(rootFrame)"), "panel fed")
			expect(has("lootPanel.isOpen()") and has("syncEquip()"), "panel yields to the loot window")
			expect(not has("Enum.UserInputType"), "Enum.UserInputType is not on the enum allowlist")
		end,
	},
	{
		name = "equip from grid: weapons and tools go through the equip command; no path draws them",
		run = function(s)
			local function has(path: string, needle: string): boolean
				return string.find(s.read(path), needle, 1, true) ~= nil
			end
			for _, path in ipairs({
				"src/client/EldoriaInventoryGrid.luau",
				"src/client/EldoriaClient.client.luau",
				"src/server/EldoriaHotbar.server.luau",
			}) do
				for _, gone in ipairs({ "onEquipTool", "isHoldable", "EquipItem", "AssignSlot" }) do
					expect(not has(path, gone), path .. " still has " .. gone)
				end
			end
			expect(has("src/client/EldoriaInventoryGrid.luau", "EquipmentView.equipCmd"), "equip command")
		end,
	},
	{
		name = "use: isUsable is true for Consumables only",
		run = function(s)
			local V = s.view
			for _, itemId in ipairs({ "Bandage", "HealingSalve", "MoonSalve", "Bread", "WaterFlask" }) do
				expect(V.isUsable(itemId, s.defs), itemId .. " is usable")
			end
			for _, itemId in ipairs({ "OldSword", "StoneAxe", "Wood", "NoSuchItem" }) do
				expect(not V.isUsable(itemId, s.defs), itemId .. " is not usable")
			end
			for itemId, def in pairs(s.defs) do
				expect(V.isUsable(itemId, s.defs) == (def.Type == "Consumable"), itemId)
			end
			expect(not V.isUsable(nil, s.defs) and not V.isUsable("Bandage", nil), "bad input")
		end,
	},
	{
		name = "use wiring guard: right-click, Use button, onUse fires UseItemRequest, own grid only",
		run = function(s)
			local function has(path: string, needle: string): boolean
				return string.find(s.read(path), needle, 1, true) ~= nil
			end
			local grid = "src/client/EldoriaInventoryGrid.luau"
			expect(has(grid, "EquipmentView.isUsable(stack.itemId, ItemDefs)"), "usable check")
			expect(has(grid, "onUse(stack.itemId)"), "right-click")
			expect(has(grid, 'makeButton("Use"') and has(grid, "onUse(sel.itemId)"), "Use button")
			expect(has(grid, "right-click or Use"), "hint")
			local client = s.read("src/client/EldoriaClient.client.luau")
			expect(
				string.find(
					client,
					"onUse = function%(itemId%)%s+Remotes%.UseItemRequest:FireServer%(itemId%)"
				) ~= nil,
				"client callback"
			)
			for _, panel in ipairs({ "EldoriaLootPanel", "EldoriaEquipmentPanel" }) do
				expect(not has("src/client/" .. panel .. ".luau", "onUse"), panel .. " cannot use items")
			end
		end,
	},
	{
		name = "s4a EquipmentView source: pure, no requires, no asset ids or datastore",
		run = function(s)
			local src = s.read("src/shared/Eldoria/EquipmentView.luau")
			expect(string.find(src, "require(", 1, true) == nil, "no require")
			expect(
				string.find(src, "game:", 1, true) == nil and string.find(src, "Instance.new", 1, true) == nil,
				"no engine access"
			)
			expect(string.find(src, "rbxassetid", 1, true) == nil, "no asset ids")
			expect(
				string.find(src, "SetAsync", 1, true) == nil
					and string.find(src, "UpdateAsync", 1, true) == nil,
				"no datastore"
			)
			expect(string.find(src, "\r", 1, true) == nil, "LF only")
			expect(string.find(src, "--!strict", 1, true) == 1, "strict")
		end,
	},
}

return cases
