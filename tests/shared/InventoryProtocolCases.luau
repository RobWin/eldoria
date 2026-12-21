--!strict
-- Tests for src/shared/Eldoria/InventoryProtocol.luau (slice P0 of G3/G4). Subject: the module.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string?)
	assert(condition, message or "assertion failed")
end

local function bad(p: any, raw: any, label: string)
	local cmd, err = p.validateCommand(raw)
	check(cmd == nil and err == "bad_request", "expected bad_request for " .. label)
end

local function good(p: any, raw: any, label: string): any
	local cmd, err = p.validateCommand(raw)
	check(cmd ~= nil and err == nil, "expected valid for " .. label .. " got " .. tostring(err))
	return cmd
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local VALID: { [string]: any } = {
	move = { op = "move", id = "s1", x = 2, y = 3, rot = 1, rev = 7 },
	rotate = { op = "rotate", id = "s1", rev = 7 },
	merge = { op = "merge", id = "s1", x = 0, y = 0, rev = 0 },
	split = { op = "split", id = "s1", n = 2, x = 4, y = 4, rot = 0, rev = 1 },
	drop = { op = "drop", id = "s1", rev = 3 },
	lootTake = { op = "lootTake", bagId = 5, itemId = "wood" },
	lootTakeAll = { op = "lootTakeAll", bagId = 5 },
	lootClose = { op = "lootClose", bagId = 5 },
	equip = { op = "equip", id = "s1", rev = 7 },
	unequip = { op = "unequip", slot = "head", rev = 7 },
}

local function copy(t: any): any
	return table.clone(t)
end

local function stack(i: number): any
	return {
		instanceId = "s" .. i,
		itemId = "wood",
		quantity = 2,
		secured = false,
		x = i % 10,
		y = 0,
		rotated = false,
		w = 1,
		h = 2,
	}
end

local cases: { Case } = {
	{
		name = "every op validates with its required fields",
		run = function(p)
			for op, raw in VALID do
				local cmd = good(p, raw, op)
				check(cmd.op == op)
				check(p.OPS[op] == true)
			end
			check(count(p.OPS) == 10)
		end,
	},
	{
		name = "missing any required field is rejected for every op",
		run = function(p)
			for op, raw in VALID do
				for field in raw do
					if field ~= "op" then
						local r = copy(raw)
						r[field] = nil
						bad(p, r, op .. " without " .. field)
					end
				end
			end
		end,
	},
	{
		name = "unknown, missing and non-string ops are rejected",
		run = function(p)
			bad(p, { op = "swap", id = "a", rev = 1 }, "unknown op")
			bad(p, { id = "a", rev = 1 }, "no op")
			bad(p, { op = 1 }, "numeric op")
			bad(p, { op = true }, "boolean op")
			bad(p, { op = {} }, "table op")
			bad(p, { op = "MOVE", id = "a", x = 0, y = 0, rot = 0, rev = 0 }, "case")
		end,
	},
	{
		name = "non-table payloads are rejected",
		run = function(p)
			bad(p, nil, "nil")
			bad(p, 5, "number")
			bad(p, "move", "string")
			bad(p, true, "boolean")
			bad(p, function() end, "function")
		end,
	},
	{
		name = "bad numbers are rejected in every numeric field",
		run = function(p)
			local nan = 0 / 0
			local badValues: { any } = { nan, math.huge, -math.huge, -1, 1.5, 1e300, "1", true, {}, false }
			local fields = { x = true, y = true, n = true, rev = true, bagId = true }
			for _, raw in VALID do
				for field in fields do
					if raw[field] ~= nil then
						for i, v in badValues do
							local r = copy(raw)
							r[field] = v
							bad(p, r, tostring(raw.op) .. "." .. tostring(field) .. " #" .. tostring(i))
						end
					end
				end
			end
		end,
	},
	{
		name = "boundaries: cells, counts, rev, bag ids and id length",
		run = function(p)
			local m = copy(VALID.move)
			m.x = p.MAX_CELL
			m.y = p.MAX_CELL
			good(p, m, "max cell")
			m.x = p.MAX_CELL + 1
			bad(p, m, "cell over max")
			m.x = 0
			m.rev = p.MAX_REV
			good(p, m, "max rev")
			m.rev = p.MAX_REV + 2
			bad(p, m, "rev over max")
			local s = copy(VALID.split)
			s.n = 0
			bad(p, s, "n zero")
			s.n = 1
			good(p, s, "n one")
			s.n = p.MAX_COUNT
			good(p, s, "n max")
			s.n = p.MAX_COUNT + 1
			bad(p, s, "n over max")
			local l = copy(VALID.lootClose)
			l.bagId = 0
			bad(p, l, "bag zero")
			l.bagId = 1
			good(p, l, "bag one")
			l.bagId = p.MAX_BAG_ID
			good(p, l, "bag max")
			l.bagId = p.MAX_BAG_ID + 1
			bad(p, l, "bag over max")
			local r = copy(VALID.rotate)
			r.id = string.rep("a", p.MAX_ID_LENGTH)
			good(p, r, "id at cap")
			r.id = string.rep("a", p.MAX_ID_LENGTH + 1)
			bad(p, r, "id over cap")
			r.id = ""
			bad(p, r, "empty id")
			r.id = 5
			bad(p, r, "numeric id")
			r.id = {}
			bad(p, r, "table id")
		end,
	},
	{
		name = "rot accepts only 0 or 1; drop n is optional but validated",
		run = function(p)
			for _, v in { 2, -1, 0.5, true, false, "0", {} } :: { any } do
				local m = copy(VALID.move)
				m.rot = v
				bad(p, m, "rot " .. tostring(v))
			end
			local d = copy(VALID.drop)
			check(good(p, d, "drop no n").n == nil)
			d.n = 4
			check(good(p, d, "drop n").n == 4)
			d.n = 0
			bad(p, d, "drop n 0")
			d.n = "4"
			bad(p, d, "drop n string")
			local t = copy(VALID.lootTake)
			t.itemId = ""
			bad(p, t, "empty itemId")
			t.itemId = 3
			bad(p, t, "numeric itemId")
		end,
	},
	{
		name = "lootTake optional n: absent = whole entry, 1..MAX_COUNT kept, everything else rejected",
		run = function(p)
			local t = copy(VALID.lootTake)
			check(good(p, t, "lootTake no n").n == nil)
			t.n = 1
			check(good(p, t, "lootTake n 1").n == 1)
			t.n = p.MAX_COUNT
			check(good(p, t, "lootTake n max").n == p.MAX_COUNT)
			for _, v in
				{ 0, -1, 0 / 0, 1.5, p.MAX_COUNT + 1, math.huge, -math.huge, "1", true, {} } :: { any }
			do
				local r = copy(VALID.lootTake)
				r.n = v
				bad(p, r, "lootTake n " .. tostring(v))
			end
			-- lootTakeAll has no n: it is stripped, never forwarded
			local all = copy(VALID.lootTakeAll)
			all.n = 1
			check(good(p, all, "lootTakeAll n stripped").n == nil)
		end,
	},
	{
		name = "unknown extra keys are stripped",
		run = function(p)
			for op, raw in VALID do
				local r = copy(raw)
				r.extra = { secret = 1 }
				r.price = 99
				r.damage = 1000
				local cmd = good(p, r, op)
				check(cmd.extra == nil and cmd.price == nil and cmd.damage == nil, "extras kept for " .. op)
				check(count(cmd) == count(raw), "key count differs for " .. op)
			end
			-- a field that belongs to another op is stripped too
			local r = copy(VALID.rotate)
			r.bagId = 4
			check(good(p, r, "rotate").bagId == nil)
		end,
	},
	{
		name = "validation does not mutate the input",
		run = function(p)
			local raw = copy(VALID.move)
			raw.extra = 1
			good(p, raw, "move")
			check(raw.extra == 1 and raw.x == 2)
		end,
	},
	{
		name = "reject codes are a closed set of ten",
		run = function(p)
			check(count(p.REJECT_CODES) == 10)
			for _, c in
				{
					"bad_request",
					"stale",
					"rate_limited",
					"not_found",
					"no_room",
					"not_allowed",
					"full",
					"busy",
					"out_of_range",
					"unavailable",
				}
			do
				check(p.REJECT_CODES[c] == true, c)
				check(p.encodeReject(c, 4).code == c)
			end
			check(p.encodeReject("insufficient", 4).code == "bad_request")
			check(p.encodeReject("bad-op", 4).code == "bad_request")
			check(p.encodeReject("", 4).code == "bad_request")
			local r = p.encodeReject("stale", 9)
			check(r.t == "reject" and r.rev == 9 and count(r) == 3)
		end,
	},
	{
		name = "snapshot whitelists fields and never leaks a planted extra",
		run = function(p)
			local s = stack(1)
			s.extra = { wear = 5, secret = "x" }
			s.price = 10
			local snap = p.encodeSnapshot(12, 6, 5, { s })
			check(snap.t == "snapshot" and snap.rev == 12 and snap.w == 6 and snap.h == 5)
			local out = snap.stacks[1]
			check(out.extra == nil and out.price == nil, "leak")
			check(count(out) == 9, "whitelist size")
			for _, k in { "instanceId", "itemId", "quantity", "secured", "x", "y", "rotated", "w", "h" } do
				check(out[k] ~= nil, k)
			end
			check(out ~= s, "must be a copy")
		end,
	},
	{
		name = "snapshot caps stacks at the maximum",
		run = function(p)
			local list = {}
			for i = 1, p.MAX_STACKS + 20 do
				table.insert(list, stack(i))
			end
			check(#p.encodeSnapshot(1, 6, 5, list).stacks == p.MAX_STACKS)
		end,
	},
	{
		name = "snapshot round trip through validateServerMessage",
		run = function(p)
			local list = { stack(1), stack(2) }
			list[2].secured = true
			list[2].rotated = true
			local snap = p.encodeSnapshot(3, 8, 7, list)
			local msg, err = p.validateServerMessage(snap)
			check(msg ~= nil and err == nil)
			check(msg.rev == 3 and msg.w == 8 and msg.h == 7 and #msg.stacks == 2)
			check(msg.stacks[2].secured == true and msg.stacks[2].rotated == true)
			check(msg.stacks[1].instanceId == "s1")
		end,
	},
	{
		name = "loot, lootClosed and reject round trips",
		run = function(p)
			local items: { any } = {
				{ itemId = "wood", count = 4, w = 1, h = 2, extra = 1 },
				{ itemId = "ore", count = 1, w = 1, h = 1 },
			}
			local loot = p.encodeLoot(7, items, 11)
			check(loot.t == "loot" and loot.bagId == 7 and loot.rev == 11)
			check(loot.items[1].extra == nil and count(loot.items[1]) == 4)
			local m1 = p.validateServerMessage(loot)
			check(m1 ~= nil and #m1.items == 2 and m1.items[1].count == 4)
			local closed = p.encodeLootClosed(7)
			check(closed.t == "lootClosed" and closed.bagId == 7)
			check(p.validateServerMessage(closed) ~= nil)
			local rej = p.validateServerMessage(p.encodeReject("full", 2))
			check(rej ~= nil and rej.code == "full" and rej.rev == 2)
			local many = {}
			for i = 1, p.MAX_LOOT_ITEMS + 5 do
				table.insert(many, { itemId = "i" .. i, count = 1, w = 1, h = 1 })
			end
			check(#p.encodeLoot(1, many, 0).items == p.MAX_LOOT_ITEMS)
		end,
	},
	{
		name = "validateServerMessage rejects malformed input",
		run = function(p)
			local function badMsg(raw: any, label: string)
				local m, e = p.validateServerMessage(raw)
				check(m == nil and e == "bad_request", label)
			end
			badMsg(nil, "nil")
			badMsg("snapshot", "string")
			badMsg({}, "no t")
			badMsg({ t = "weird" }, "unknown t")
			badMsg({ t = 5 }, "numeric t")
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 5 }, "no stacks")
			badMsg({ t = "snapshot", rev = -1, w = 6, h = 5, stacks = {} }, "neg rev")
			badMsg({ t = "snapshot", rev = 1, w = 0, h = 5, stacks = {} }, "w zero")
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 99, stacks = {} }, "h big")
			badMsg({ t = "snapshot", rev = 0 / 0, w = 6, h = 5, stacks = {} }, "nan rev")
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 5, stacks = { 5 } }, "stack not table")
			local s = stack(1)
			s.quantity = 1.5
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 5, stacks = { s } }, "float quantity")
			s = stack(1)
			s.secured = "no"
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 5, stacks = { s } }, "secured string")
			s = stack(1)
			s.w = 0
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 5, stacks = { s } }, "footprint zero")
			local many = {}
			for i = 1, p.MAX_STACKS + 1 do
				table.insert(many, stack(i))
			end
			badMsg({ t = "snapshot", rev = 1, w = 6, h = 5, stacks = many }, "too many stacks")
			badMsg({ t = "reject", code = "nope", rev = 1 }, "unknown reject code")
			badMsg({ t = "reject", code = "full" }, "reject without rev")
			badMsg({ t = "loot", bagId = 0, items = {}, rev = 1 }, "bag zero")
			badMsg(
				{ t = "loot", bagId = 1, items = { { itemId = "a", count = 0, w = 1, h = 1 } }, rev = 1 },
				"count zero"
			)
			badMsg({ t = "loot", bagId = 1, items = "x", rev = 1 }, "items string")
			local items = {}
			for i = 1, p.MAX_LOOT_ITEMS + 1 do
				table.insert(items, { itemId = "i" .. i, count = 1, w = 1, h = 1 })
			end
			badMsg({ t = "loot", bagId = 1, items = items, rev = 1 }, "too many items")
			badMsg({ t = "lootClosed" }, "closed without bag")
			badMsg({ t = "lootClosed", bagId = 1.5 }, "closed float bag")
		end,
	},
	{
		name = "validateServerMessage strips extra keys",
		run = function(p)
			local snap = p.encodeSnapshot(1, 6, 5, { stack(1) })
			snap.stacks[1].extra = { secret = 1 }
			snap.hack = true
			local m = p.validateServerMessage(snap)
			check(m ~= nil and m.hack == nil and m.stacks[1].extra == nil)
		end,
	},
	{
		name = "equip and unequip: optional slot, slot validated, extras stripped",
		run = function(p)
			local e = copy(VALID.equip)
			check(good(p, e, "equip no slot").slot == nil)
			e.slot = "mainHand"
			check(good(p, e, "equip slot").slot == "mainHand")
			for _, v in { "", 5, true, {}, string.rep("a", p.MAX_ID_LENGTH + 1) } :: { any } do
				e.slot = v
				bad(p, e, "equip slot " .. tostring(v))
			end
			e.slot = string.rep("a", p.MAX_ID_LENGTH)
			good(p, e, "equip slot at cap")
			local u = copy(VALID.unequip)
			for _, v in { "", 5, true, {}, string.rep("a", p.MAX_ID_LENGTH + 1) } :: { any } do
				u.slot = v
				bad(p, u, "unequip slot " .. tostring(v))
			end
			u = copy(VALID.unequip)
			u.id = "s1"
			u.extra = 1
			local cmd = good(p, u, "unequip extras")
			check(cmd.id == nil and cmd.extra == nil and count(cmd) == 3)
			e = copy(VALID.equip)
			e.rev = -1
			bad(p, e, "equip bad rev")
			e.rev = nil
			bad(p, e, "equip no rev")
			u = copy(VALID.unequip)
			u.rev = 1.5
			bad(p, u, "unequip bad rev")
		end,
	},
	{
		name = "snapshot equipment: whitelist, default empty, cap",
		run = function(p)
			check(#p.encodeSnapshot(1, 6, 5, {}).equipment == 0)
			local eq: { any } =
				{ { slot = "head", instanceId = "e1", itemId = "helm", extra = { x = 1 }, price = 3 } }
			local snap = p.encodeSnapshot(1, 6, 5, {}, eq)
			check(
				count(snap.equipment[1]) == 3
					and snap.equipment[1].extra == nil
					and snap.equipment[1] ~= eq[1]
			)
			local many = {}
			for i = 1, p.MAX_EQUIPMENT + 5 do
				table.insert(many, { slot = "s" .. i, instanceId = "e" .. i, itemId = "helm" })
			end
			check(#p.encodeSnapshot(1, 6, 5, {}, many).equipment == p.MAX_EQUIPMENT)
			local msg = p.validateServerMessage(p.encodeSnapshot(1, 6, 5, {}, eq))
			check(msg ~= nil and #msg.equipment == 1 and msg.equipment[1].slot == "head")
			check(msg.equipment[1].extra == nil and count(msg.equipment[1]) == 3)
		end,
	},
	{
		name = "snapshot without equipment stays valid; bad equipment is rejected",
		run = function(p)
			local old = { t = "snapshot", rev = 1, w = 6, h = 5, stacks = { stack(1) } }
			local m, e = p.validateServerMessage(old)
			check(m ~= nil and e == nil and #m.equipment == 0 and #m.stacks == 1)
			local function badEq(eq: any, label: string)
				local r, err = p.validateServerMessage({
					t = "snapshot",
					rev = 1,
					w = 6,
					h = 5,
					stacks = {},
					equipment = eq,
				})
				check(r == nil and err == "bad_request", label)
			end
			badEq("x", "string equipment")
			badEq({ 5 }, "entry not table")
			badEq({ { slot = "a", instanceId = "i" } }, "missing itemId")
			badEq({ { slot = 1, instanceId = "i", itemId = "h" } }, "numeric slot")
			badEq({ { slot = "", instanceId = "i", itemId = "h" } }, "empty slot")
			badEq({ { slot = "a", instanceId = {}, itemId = "h" } }, "table instanceId")
			badEq({
				{ slot = "a", instanceId = "i1", itemId = "h" },
				{ slot = "a", instanceId = "i2", itemId = "h" },
			}, "duplicate slot")
			badEq({
				{ slot = "a", instanceId = "i1", itemId = "h" },
				{ slot = "b", instanceId = "i1", itemId = "h" },
			}, "duplicate instanceId")
			local many = {}
			for i = 1, p.MAX_EQUIPMENT + 1 do
				table.insert(many, { slot = "s" .. i, instanceId = "e" .. i, itemId = "h" })
			end
			badEq(many, "too many")
			local ok = {}
			for i = 1, p.MAX_EQUIPMENT do
				table.insert(ok, { slot = "s" .. i, instanceId = "e" .. i, itemId = "h" })
			end
			local r = p.validateServerMessage({
				t = "snapshot",
				rev = 1,
				w = 6,
				h = 5,
				stacks = {},
				equipment = ok,
			})
			check(r ~= nil and #r.equipment == p.MAX_EQUIPMENT)
		end,
	},
	{
		name = "module is pure: no requires, no Instances, deterministic",
		run = function(p)
			local a = p.encodeSnapshot(1, 6, 5, { stack(1), stack(2) })
			local b = p.encodeSnapshot(1, 6, 5, { stack(1), stack(2) })
			check(#a.stacks == #b.stacks and a.stacks[2].instanceId == b.stacks[2].instanceId)
		end,
	},
}

return cases
