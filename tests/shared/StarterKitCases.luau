--!strict
-- Starter kit top-up and wearing (src/shared/Eldoria/StarterKit.luau): a fake port whose grid has room for one
-- tool at a time, as a restored grid has. Subject: { kit (StarterKit), adapter (SurvivorCoreAdapter), read }.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

-- free: free grid cells. grid/worn: itemId -> count; slots: slot -> worn itemId (taken by anything).
local function newPort(s: any, free: number, grid: any?, worn: any?): any
	local w: any =
		{ free = free, grid = grid or {}, worn = worn or {}, refusals = {}, equips = {}, adds = {} }
	local function owned(): any
		local held = table.clone(w.grid)
		for _, id in pairs(w.worn) do
			held[id] = (held[id] or 0) + 1
		end
		return held
	end
	w.port = {
		owned = owned,
		add = function(itemId: string, qty: number): (boolean, any)
			table.insert(w.adds, itemId)
			if w.free < qty then
				return false, "full"
			end
			w.free -= qty
			w.grid[itemId] = (w.grid[itemId] or 0) + qty
			return true, nil
		end,
		isWorn = function(itemId: string): boolean
			for _, id in pairs(w.worn) do
				if id == itemId then
					return true
				end
			end
			return false
		end,
		slotTaken = function(slot: string): boolean
			return w.worn[slot] ~= nil
		end,
		equip = function(slot: string, itemId: string)
			if w.grid[itemId] == nil or w.grid[itemId] < 1 then
				return -- the real port refuses a unit that is not in the grid
			end
			w.grid[itemId] -= 1
			if w.grid[itemId] == 0 then
				w.grid[itemId] = nil
			end
			w.free += 1
			w.worn[slot] = itemId
			table.insert(w.equips, slot .. "=" .. itemId)
		end,
		refused = function(itemId: string, code: any)
			table.insert(w.refusals, itemId .. ":" .. tostring(code))
		end,
	}
	w.config = {
		tools = s.adapter.STARTER_TOOLS,
		slots = s.adapter.STARTER_SLOTS,
		topUp = s.adapter.starterTopUp,
	}
	function w.run(addMissing: boolean)
		s.kit.apply(w.port, w.config, addMissing)
	end
	return w
end

local cases: { Case } = {
	{
		name = "starter kit: room for one tool at a time still yields sword and axe worn, pickaxe in the grid",
		run = function(s)
			local w = newPort(s, 1)
			w.run(true)
			check(w.worn.weapon1 == "OldSword" and w.worn.tool == "StoneAxe", "sword and axe worn")
			check(
				w.grid.StonePickaxe == 1 and w.grid.OldSword == nil and w.grid.StoneAxe == nil,
				"pickaxe in the grid"
			)
			check(#w.refusals == 0, "nothing refused: " .. table.concat(w.refusals, ","))
			check(
				table.concat(w.equips, " ") == "weapon1=OldSword tool=StoneAxe",
				"kit order, two slots only"
			)
		end,
	},
	{
		name = "starter kit: the pickaxe has no slot and is never worn; the tool slot is not taken by it",
		run = function(s)
			check(s.kit.slotOf(s.adapter.STARTER_SLOTS, "StonePickaxe") == nil, "no slot for the pickaxe")
			check(s.kit.slotOf(s.adapter.STARTER_SLOTS, "OldSword") == "weapon1", "sword slot")
			check(s.kit.slotOf(s.adapter.STARTER_SLOTS, "StoneAxe") == "tool", "axe slot")
			-- A free tool slot and only the pickaxe missing: it stays in the grid.
			local w = newPort(s, 5, nil, { weapon1 = "OldSword", tool = "StoneAxe" })
			w.run(true)
			check(w.grid.StonePickaxe == 1 and #w.equips == 0, "pickaxe added, nothing worn")
			local free = newPort(s, 5, { StonePickaxe = 1 }, { weapon1 = "OldSword" })
			free.run(true)
			check(
				free.worn.tool == "StoneAxe" and free.grid.StonePickaxe == 1,
				"the axe, not the pickaxe, takes the slot"
			)
		end,
	},
	{
		name = "starter kit: a grid with no free cell still refuses and wears nothing; no duplicate is made",
		run = function(s)
			local w = newPort(s, 0)
			w.run(true)
			check(#w.refusals == 3, "all three refused: " .. #w.refusals)
			check(next(w.worn) == nil and next(w.grid) == nil, "nothing granted, nothing worn")
			-- The refusal is by the port, and only one tool fits: the later ones are still tried.
			local one = newPort(s, 1, { Wood = 1 })
			one.free = 1
			one.run(true)
			check(
				one.worn.weapon1 == "OldSword" and one.worn.tool == "StoneAxe",
				"both worn through one cell"
			)
			-- Repeating adds nothing.
			local before = #one.adds
			one.run(true)
			check(#one.adds == before, "no second add")
			check(one.grid.StonePickaxe == 1 and one.worn.tool == "StoneAxe", "unchanged")
		end,
	},
	{
		name = "starter kit: wear-only mode adds nothing; an occupied slot or a worn unit is left alone",
		run = function(s)
			local w = newPort(s, 3, { OldSword = 1, StoneAxe = 1 })
			w.run(false)
			check(#w.adds == 0, "respawn adds nothing")
			check(w.worn.weapon1 == "OldSword" and w.worn.tool == "StoneAxe", "worn again")
			-- An own weapon in the slot is not pushed out.
			local own = newPort(s, 3, { OldSword = 1 }, { weapon1 = "Dagger" })
			own.run(false)
			check(
				own.worn.weapon1 == "Dagger" and own.grid.OldSword == 1,
				"own weapon kept, sword stays in the grid"
			)
			-- Nothing owned: no wear call is made for a missing tool.
			local none = newPort(s, 3)
			local called = 0
			none.port.equip = function()
				called += 1
			end
			none.run(false)
			check(called == 2, "wear-only asks the port for both slotted tools: " .. called)
		end,
	},
	{
		name = "starter kit: a refused tool is not worn; the next one is still tried",
		run = function(s)
			local w = newPort(s, 1)
			local real = w.port.add
			w.port.add = function(itemId: string, qty: number): (boolean, any)
				if itemId == "OldSword" then
					table.insert(w.adds, itemId)
					return false, "full"
				end
				return real(itemId, qty)
			end
			w.run(true)
			check(w.refusals[1] == "OldSword:full" and #w.refusals == 1, "told once")
			check(w.worn.weapon1 == nil and w.worn.tool == "StoneAxe", "the axe is worn")
		end,
	},
}

return cases
