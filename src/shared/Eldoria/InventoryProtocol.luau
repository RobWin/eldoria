--!strict
--[[
	Grid-inventory command protocol (slice P0 of G3/G4, see docs/INVENTORY-PROTOCOL.md). Pure and
	deterministic: no Instances, no services, no requires. The client sends intent only; the server
	validates it here, then decides. Server messages are whitelisted copies: an entry is never copied
	as a whole because it can carry private rule data (extras).
]]

local InventoryProtocol = {}

InventoryProtocol.OPS = {
	move = true,
	rotate = true,
	merge = true,
	split = true,
	drop = true,
	lootTake = true,
	lootTakeAll = true,
	lootClose = true,
	equip = true,
	unequip = true,
}

InventoryProtocol.REJECT_CODES = {
	bad_request = true,
	stale = true,
	rate_limited = true,
	not_found = true,
	no_room = true,
	not_allowed = true,
	full = true,
	busy = true,
	out_of_range = true,
	unavailable = true,
}

InventoryProtocol.MAX_ID_LENGTH = 64
InventoryProtocol.MAX_CELL = 63
InventoryProtocol.MAX_COUNT = 9999
InventoryProtocol.MAX_REV = 9007199254740991
InventoryProtocol.MAX_BAG_ID = 2147483647
InventoryProtocol.MAX_STACKS = 360
InventoryProtocol.MAX_EQUIPMENT = 16
InventoryProtocol.MAX_LOOT_ITEMS = 64
InventoryProtocol.MAX_GRID_SIDE = 64
InventoryProtocol.MAX_FOOTPRINT_SIDE = 16

local function isInt(v: any, lo: number, hi: number): boolean
	return type(v) == "number" and v == v and v >= lo and v <= hi and v % 1 == 0
end

local function isStr(v: any): boolean
	return type(v) == "string" and #v >= 1 and #v <= InventoryProtocol.MAX_ID_LENGTH
end

-- Field specs: kind -> checker.
local CHECK: { [string]: (any) -> boolean } = {
	id = isStr,
	itemId = isStr,
	slot = isStr,
	x = function(v)
		return isInt(v, 0, InventoryProtocol.MAX_CELL)
	end,
	y = function(v)
		return isInt(v, 0, InventoryProtocol.MAX_CELL)
	end,
	rot = function(v)
		return v == 0 or v == 1
	end,
	n = function(v)
		return isInt(v, 1, InventoryProtocol.MAX_COUNT)
	end,
	rev = function(v)
		return isInt(v, 0, InventoryProtocol.MAX_REV)
	end,
	bagId = function(v)
		return isInt(v, 1, InventoryProtocol.MAX_BAG_ID)
	end,
}

-- Required and optional fields per op.
local SPEC: { [string]: { required: { string }, optional: { string } } } = {
	move = { required = { "id", "x", "y", "rot", "rev" }, optional = {} },
	rotate = { required = { "id", "rev" }, optional = {} },
	merge = { required = { "id", "x", "y", "rev" }, optional = {} },
	split = { required = { "id", "n", "x", "y", "rot", "rev" }, optional = {} },
	drop = { required = { "id", "rev" }, optional = { "n" } },
	-- n absent = the whole entry; n present = exactly n units (more than the entry holds: not_found).
	lootTake = { required = { "bagId", "itemId" }, optional = { "n" } },
	lootTakeAll = { required = { "bagId" }, optional = {} },
	lootClose = { required = { "bagId" }, optional = {} },
	equip = { required = { "id", "rev" }, optional = { "slot" } },
	unequip = { required = { "slot", "rev" }, optional = {} },
}

-- Returns (command, nil) with only the whitelisted fields, or (nil, "bad_request").
function InventoryProtocol.validateCommand(raw: any): (any?, string?)
	if type(raw) ~= "table" then
		return nil, "bad_request"
	end
	local op = raw.op
	if type(op) ~= "string" or InventoryProtocol.OPS[op] ~= true then
		return nil, "bad_request"
	end
	local spec = SPEC[op]
	local cmd: { [string]: any } = { op = op }
	for _, field in ipairs(spec.required) do
		local v = raw[field]
		if v == nil or not CHECK[field](v) then
			return nil, "bad_request"
		end
		cmd[field] = v
	end
	for _, field in ipairs(spec.optional) do
		local v = raw[field]
		if v ~= nil then
			if not CHECK[field](v) then
				return nil, "bad_request"
			end
			cmd[field] = v
		end
	end
	return cmd, nil
end

function InventoryProtocol.encodeSnapshot(
	rev: number,
	w: number,
	h: number,
	stacks: { any },
	equipment: { any }?
): any
	local out = {}
	for i, s in ipairs(stacks) do
		if i > InventoryProtocol.MAX_STACKS then
			break
		end
		table.insert(out, {
			instanceId = s.instanceId,
			itemId = s.itemId,
			quantity = s.quantity,
			secured = s.secured == true,
			x = s.x,
			y = s.y,
			rotated = s.rotated == true,
			w = s.w,
			h = s.h,
		})
	end
	local eq = {}
	if equipment ~= nil then
		for i, e in ipairs(equipment) do
			if i > InventoryProtocol.MAX_EQUIPMENT then
				break
			end
			table.insert(eq, { slot = e.slot, instanceId = e.instanceId, itemId = e.itemId })
		end
	end
	return { t = "snapshot", rev = rev, w = w, h = h, stacks = out, equipment = eq }
end

function InventoryProtocol.encodeReject(code: string, rev: number): any
	local c = code
	if InventoryProtocol.REJECT_CODES[c] ~= true then
		c = "bad_request"
	end
	return { t = "reject", code = c, rev = rev }
end

function InventoryProtocol.encodeLoot(bagId: number, items: { any }, rev: number): any
	local out = {}
	for i, it in ipairs(items) do
		if i > InventoryProtocol.MAX_LOOT_ITEMS then
			break
		end
		table.insert(out, { itemId = it.itemId, count = it.count, w = it.w, h = it.h })
	end
	return { t = "loot", bagId = bagId, items = out, rev = rev }
end

function InventoryProtocol.encodeLootClosed(bagId: number): any
	return { t = "lootClosed", bagId = bagId }
end

-- Client side shape check. Returns a cleaned copy (whitelisted fields) or (nil, "bad_request").
function InventoryProtocol.validateServerMessage(raw: any): (any?, string?)
	if type(raw) ~= "table" then
		return nil, "bad_request"
	end
	local t = raw.t
	local P = InventoryProtocol
	if t == "snapshot" then
		if
			not isInt(raw.rev, 0, P.MAX_REV)
			or not isInt(raw.w, 1, P.MAX_GRID_SIDE)
			or not isInt(raw.h, 1, P.MAX_GRID_SIDE)
			or type(raw.stacks) ~= "table"
			or #raw.stacks > P.MAX_STACKS
		then
			return nil, "bad_request"
		end
		local stacks = {}
		for _, s in ipairs(raw.stacks) do
			if
				type(s) ~= "table"
				or not isStr(s.instanceId)
				or not isStr(s.itemId)
				or not isInt(s.quantity, 1, P.MAX_COUNT)
				or type(s.secured) ~= "boolean"
				or not isInt(s.x, 0, P.MAX_CELL)
				or not isInt(s.y, 0, P.MAX_CELL)
				or type(s.rotated) ~= "boolean"
				or not isInt(s.w, 1, P.MAX_FOOTPRINT_SIDE)
				or not isInt(s.h, 1, P.MAX_FOOTPRINT_SIDE)
			then
				return nil, "bad_request"
			end
			table.insert(stacks, {
				instanceId = s.instanceId,
				itemId = s.itemId,
				quantity = s.quantity,
				secured = s.secured,
				x = s.x,
				y = s.y,
				rotated = s.rotated,
				w = s.w,
				h = s.h,
			})
		end
		if #stacks ~= #raw.stacks then
			return nil, "bad_request"
		end
		local equipment = {}
		if raw.equipment ~= nil then
			if type(raw.equipment) ~= "table" or #raw.equipment > P.MAX_EQUIPMENT then
				return nil, "bad_request"
			end
			local slots: { [string]: boolean } = {}
			local instances: { [string]: boolean } = {}
			for _, e in ipairs(raw.equipment) do
				if
					type(e) ~= "table"
					or not isStr(e.slot)
					or not isStr(e.instanceId)
					or not isStr(e.itemId)
				then
					return nil, "bad_request"
				end
				if slots[e.slot] or instances[e.instanceId] then
					return nil, "bad_request"
				end
				slots[e.slot] = true
				instances[e.instanceId] = true
				table.insert(equipment, { slot = e.slot, instanceId = e.instanceId, itemId = e.itemId })
			end
			if #equipment ~= #raw.equipment then
				return nil, "bad_request"
			end
		end
		return {
			t = "snapshot",
			rev = raw.rev,
			w = raw.w,
			h = raw.h,
			stacks = stacks,
			equipment = equipment,
		},
			nil
	elseif t == "reject" then
		if
			type(raw.code) ~= "string"
			or P.REJECT_CODES[raw.code] ~= true
			or not isInt(raw.rev, 0, P.MAX_REV)
		then
			return nil, "bad_request"
		end
		return { t = "reject", code = raw.code, rev = raw.rev }, nil
	elseif t == "loot" then
		if
			not isInt(raw.bagId, 1, P.MAX_BAG_ID)
			or not isInt(raw.rev, 0, P.MAX_REV)
			or type(raw.items) ~= "table"
			or #raw.items > P.MAX_LOOT_ITEMS
		then
			return nil, "bad_request"
		end
		local items = {}
		for _, it in ipairs(raw.items) do
			if
				type(it) ~= "table"
				or not isStr(it.itemId)
				or not isInt(it.count, 1, P.MAX_COUNT)
				or not isInt(it.w, 1, P.MAX_FOOTPRINT_SIDE)
				or not isInt(it.h, 1, P.MAX_FOOTPRINT_SIDE)
			then
				return nil, "bad_request"
			end
			table.insert(items, { itemId = it.itemId, count = it.count, w = it.w, h = it.h })
		end
		if #items ~= #raw.items then
			return nil, "bad_request"
		end
		return { t = "loot", bagId = raw.bagId, items = items, rev = raw.rev }, nil
	elseif t == "lootClosed" then
		if not isInt(raw.bagId, 1, P.MAX_BAG_ID) then
			return nil, "bad_request"
		end
		return { t = "lootClosed", bagId = raw.bagId }, nil
	end
	return nil, "bad_request"
end

return InventoryProtocol
