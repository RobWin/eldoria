--!strict
-- Test fixture: a fake settlement chest with the one property the item ledger guarantees: every change is one commit.
-- The units leave the inventory and appear in the chest together, or neither happens. Not a test file. The real
-- ledger behind the session is in SettlementLedgerCases.
--   new({ inventory(player) -> live table { [itemId] = count }, take(player, itemId, n), give(player, itemId, n) })
-- take/give are the inventory half and may misbehave: a half that did not move exactly n units is undone (its commit
-- was refused) and what it returned or raised is passed on, so the caller sees a lying port. Members:
--   port               the stash port of SettlementSession; pay, worn(player, read, detach) for the other two calls
--   forget(player)     the item record ends (Port.forget); the next use starts a new, empty one
--   missing            true: no item record yet
--   refuse             { import = true, clear = true }: refused, nothing changes
--   imports, clears    how often the bulk calls ran
local Fixture = {}

function Fixture.new(deps: any): any
	local chests: { [any]: { any } } = {}
	local ids = 0
	local self: any = { missing = false, refuse = {}, imports = 0, clears = 0 }

	local function chestOf(player: any): { any }
		local chest = chests[player]
		if chest == nil then
			chest = {}
			chests[player] = chest
		end
		return chest
	end

	local function append(chest: { any }, itemId: string, quantity: number, attributes: any?)
		assert(attributes == nil or quantity == 1, "attributes on a stack")
		ids += 1
		table.insert(
			chest,
			{ instanceId = "s" .. ids, itemId = itemId, quantity = quantity, attributes = attributes }
		)
	end

	-- Applies a StashChange and returns the sum of its units (taken ones negative).
	local function apply(chest: { any }, change: any, itemId: string?): number
		local sum = 0
		local function move(line: any, sign: number)
			for index, entry in ipairs(chest) do
				if entry.instanceId == line.instanceId then
					assert(itemId == nil or entry.itemId == itemId, "another item in the change")
					entry.quantity += sign * line.quantity
					sum += sign * line.quantity
					assert(entry.quantity >= 0, "more than the entry holds")
					if entry.quantity == 0 then
						table.remove(chest, index)
					end
					return
				end
			end
			error("unknown entry " .. tostring(line.instanceId))
		end
		for _, line in ipairs(change.take) do
			move(line, -1)
		end
		for _, line in ipairs(change.grow) do
			move(line, 1)
		end
		for _, line in ipairs(change.new) do
			assert(itemId == nil or line.itemId == itemId, "another item in the change")
			append(chest, line.itemId, line.quantity, line.attributes)
			sum += line.quantity
		end
		return sum
	end

	-- Runs the inventory half; `cost` = units that must have left (negative: arrived) per item.
	local function commit(player: any, cost: { [string]: number }, run: () -> ...any, done: () -> ()): ...any
		local inventory = deps.inventory(player)
		local before = table.clone(inventory)
		local chest = chests[player]
		local result = table.pack(pcall(run))
		local exact = chests[player] == chest -- else the record ended in between
		for itemId, count in pairs(cost) do
			exact = exact and (before[itemId] or 0) - (inventory[itemId] or 0) == count
		end
		if exact then
			done()
		else
			table.clear(inventory)
			for itemId, count in pairs(before) do
				inventory[itemId] = count
			end
		end
		if not result[1] then
			error(result[2], 0)
		end
		return table.unpack(result, 2, result.n)
	end

	local function mover(half: string, sign: number): any
		return function(player: any, itemId: string, n: number, change: any): ...any
			local chest = chestOf(player)
			return commit(player, { [itemId] = sign * n }, function(): ...any
				return deps[half](player, itemId, n)
			end, function()
				assert(apply(chest, change, itemId) == sign * n, "the chest changes by another count")
			end)
		end
	end

	self.port = {
		entries = function(player: any): any
			if self.missing then
				return nil
			end
			local out = {}
			for index, entry in ipairs(chestOf(player)) do
				out[index] = table.clone(entry)
			end
			return out
		end,
		deposit = mover("take", 1),
		withdraw = mover("give", -1),
		import = function(player: any, change: any): (boolean, string?)
			self.imports += 1
			if self.refuse.import then
				return false, "unavailable"
			end
			apply(chestOf(player), change, nil)
			return true
		end,
		clear = function(player: any): (boolean, string?)
			self.clears += 1
			if self.refuse.clear then
				return false, "unavailable"
			end
			table.clear(chestOf(player))
			return true
		end,
	}

	function self.pay(player: any, cost: { [string]: number }): (boolean, string?)
		self.pays = (self.pays or 0) + 1
		commit(player, cost, function()
			local itemIds = {}
			for itemId in pairs(cost) do
				table.insert(itemIds, itemId)
			end
			table.sort(itemIds)
			for _, itemId in ipairs(itemIds) do
				deps.take(player, itemId, cost[itemId])
			end
		end, function() end)
		return true, nil
	end

	-- Worn pieces that `detach` takes off lie in the chest afterwards.
	function self.worn(player: any, read: () -> { [string]: string }?, detach: () -> ...any)
		local before = read()
		local ok, err = pcall(detach)
		local after = read()
		for slot, itemId in pairs(if before and after then before else {}) do
			if (after :: any)[slot] == nil then
				append(chestOf(player), itemId, 1)
			end
		end
		if not ok then
			error(err, 0)
		end
	end

	function self.forget(player: any)
		chests[player] = nil
	end

	return self
end

return Fixture
