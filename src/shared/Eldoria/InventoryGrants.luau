--!strict
--[[
	Eldoria InventoryGrants (slice G2b-2b-1 of docs/INVENTORY-DESIGN.md): the grant logic of the
	SurvivorCore Port on top of the capacity gate, as a PURE module with injected dependencies, so it
	runs in Lune against the REAL vendored Inventory. No Roblox types, no services, no remotes, no
	yields, no persistence. The Port (src/server/EldoriaSurvivorCorePort.luau) only wires the real
	dependencies and keeps the per-player load ledger.

	Rules (owner decisions): a full inventory REFUSES; adds are ALL OR NOTHING; there is NO hidden
	ledger for refused grants (the caller keeps the item in the world or reports it). The only place
	that returns counts which could not be placed is `replace` (the session/persistence load): those
	are returned to the Port, which keeps them until `Port.takeLoadOverflow` hands them on.

	deps:
	  inventory   vendor systems/Inventory-like table: add, remove, getQty, clearAll, canAccept
	              (the capacity gate is already installed in it by the Port)
	  gate        the InventoryGate instance installed in that inventory (fitCount, canAcceptBasket,
	              addOrder, loadSplit, snapshot, restore, checkInvariant)
	  itemKnown(itemId) -> boolean   ids registered with the vendor (valid id, known definition)
	  warn(text)  optional diagnostics sink

	API (player is opaque; every function is bounded and never yields):
	  add(player, itemId, n) -> (true) | (false, "full" | "invalid" | "unavailable")
	      fitCount must equal n BEFORE the vendor add (no partial placement, nothing recorded).
	  addBasket(player, basket) -> (true) | (false, code)
	      { [itemId] = n }: canAcceptBasket first, then one add per id in gate.addOrder; any failure
	      removes what was added and restores the gate snapshot. Empty basket -> true.
	  fitCount(player, itemId, wanted?) -> units that fit now (0..wanted; wanted defaults to FIT_PROBE).
	  replace(player, counts) -> load list { { itemId, qty, reason } } (sorted by itemId)
	      loadSplit(counts) -> (fitting, rest); inventory.clearAll (which resets the gate); one gated
	      vendor add per id in addOrder(fitting); a refused add moves that id to the load list. The
	      gate is never rebuilt here (rebuild plus gated adds would count every item twice).
	  craft(player, recipe, run) -> (true) | (false, "full" | "invalid" | "failed")
	      recipe in the vendor shape { ingredients = { { item, count } }, output = { item, count } };
	      inventory.canAccept(outputs, { alsoRemoving = ingredients }) BEFORE run() (the vendor craft).
	  harvestCheck(player, itemId, yield) -> (true) | (false, "full" | "invalid")
	  checkInvariant(player, ids?) -> boolean (grid total == getQty per id; warns on mismatch)
  dropStack(player, instanceId, n?) -> (true, nil, basket) | (false, code)       [G3a]
      The drop CORE without spawning: validates, then removes n (default: the whole stack) from
      exactly the stack instanceId through the vendor (Inventory.remove with the pinned id, which
      plans the gate's pinned remove). basket = { itemId, count, extras } of what really left.
      Codes (protocol): bad_request (malformed id/n), not_found (no such stack, n > stack),
      not_allowed (deps.isStarter(itemId): starter tools are never droppable, equipped or not;
      G3b-1: a stack with non-empty extras, refused before any removal because a ground bag
      stores only { [itemId] = count }), unavailable (vendor refused/raised, count delta wrong). Synchronous, no yields.
  restoreDropped(player, basket) -> (true) | (false, "full" | "invalid" | "unavailable")   [G3a]
      Puts a dropped basket back through addBasket (all or nothing). The units come back as a
      normal add (they may merge into other stacks, the instance id is new); extras are NOT
      restored, which is safe because dropStack refuses extras-bearing stacks (G3b-1).
  takeEntry(player, instanceId) -> (entry) | (false, code)                       [S2b-1]
      Takes ONE whole stack of quantity 1 out of the grid for equipment: gate.stackOf, then the
      vendor's pinned remove (Inventory.remove(player, itemId, 1, instanceId)). The returned entry
      keeps instanceId and extras (deep copies). Codes: bad_request, not_found, secured (a secured
      stack never leaves), not_allowed (quantity ~= 1), unavailable (vendor refused/raised or the
      count delta/invariant is wrong; the stack is put back).
  insertEntry(player, entry) -> (true) | (false, code)                           [S2b-1]
      All or nothing: gate.canSwap precheck, then Inventory.add(player, itemId, 1, entry) so the
      stack returns with the SAME instanceId and extras. Runs checkInvariant; on a mismatch the
      add is undone (pinned remove) and the gate snapshot restored. Codes: bad_request,
      duplicate (the id is already held), full, unavailable.
]]

export type LoadEntry = { itemId: string, qty: number, reason: string }
export type Deps = {
	inventory: any,
	gate: any,
	itemKnown: (itemId: string) -> boolean,
	warn: ((text: string) -> ())?,
	-- G3a: starter tools (Adapter.STARTER_TOOLS) are not droppable. Optional; nil = none.
	isStarter: ((itemId: string) -> boolean)?,
}
export type DropBasket = { itemId: string, count: number, extras: { [string]: any } }
export type Grants = {
	add: (player: any, itemId: any, n: any) -> (boolean, string?),
	addBasket: (player: any, basket: any) -> (boolean, string?),
	fitCount: (player: any, itemId: any, wanted: number?) -> number,
	replace: (player: any, counts: { [string]: number }) -> { LoadEntry },
	craft: (player: any, recipe: any, run: () -> boolean) -> (boolean, string?),
	harvestCheck: (player: any, itemId: any, yield: any) -> (boolean, string?),
	checkInvariant: (player: any, ids: { string }?) -> boolean,
	dropStack: (player: any, instanceId: any, n: any) -> (boolean, string?, DropBasket?),
	restoreDropped: (player: any, basket: any) -> (boolean, string?),
	takeEntry: (player: any, instanceId: any) -> (any, string?),
	insertEntry: (player: any, entry: any) -> (boolean, string?),
}

local InventoryGrants = {}

-- Largest count accepted in one grant (vendor quantities are stored as integers).
InventoryGrants.MAX_COUNT = 2147483647
-- Default probe size of fitCount (a bag holds at most 60 cells; no item stacks beyond 99).
InventoryGrants.FIT_PROBE = 9999
-- At most this many item ids per basket (the same bound as a ground bag).
InventoryGrants.MAX_BASKET_IDS = 64

local function isCount(n: any): boolean
	return type(n) == "number" and n == n and n >= 1 and n <= InventoryGrants.MAX_COUNT and n == math.floor(n)
end

local function sortedKeys(map: { [string]: any }): { string }
	local ids: { string } = {}
	for id in map do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

function InventoryGrants.new(deps: Deps): Grants
	assert(type(deps) == "table", "deps required")
	local inventory = deps.inventory
	assert(type(inventory) == "table", "deps.inventory required")
	for _, name in { "add", "remove", "getQty", "clearAll", "canAccept" } do
		assert(type(inventory[name]) == "function", "deps.inventory." .. name .. " required")
	end
	local gate = deps.gate
	assert(type(gate) == "table", "deps.gate required")
	for _, name in
		{ "fitCount", "canAcceptBasket", "addOrder", "loadSplit", "snapshot", "restore", "checkInvariant" }
	do
		assert(type(gate[name]) == "function", "deps.gate." .. name .. " required")
	end
	assert(type(deps.itemKnown) == "function", "deps.itemKnown required")
	local warnSink = deps.warn

	local function report(text: string)
		if warnSink ~= nil then
			pcall(warnSink, "[Eldoria] " .. text)
		end
	end

	local function known(itemId: any): boolean
		if type(itemId) ~= "string" then
			return false
		end
		local ok, result = pcall(deps.itemKnown, itemId)
		return ok and result == true
	end

	-- getQty that never raises (0 for an error or a non-number).
	local function qty(player: any, itemId: string): number
		local ok, n = pcall(inventory.getQty, player, itemId)
		if ok and type(n) == "number" and n == n then
			return n
		end
		return 0
	end

	local grants = {} :: Grants

	function grants.checkInvariant(player: any, ids: { string }?): boolean
		local ok, consistent, diffs = pcall(gate.checkInvariant, player, function(itemId: string): number
			return qty(player, itemId)
		end, ids)
		if not ok then
			report("grid invariant check failed: " .. tostring(consistent))
			return false
		end
		if consistent ~= true then
			local count = if type(diffs) == "table" then #diffs else 0
			report(string.format("grid and inventory counts differ for %d item id(s)", count))
			return false
		end
		return true
	end

	function grants.fitCount(player: any, itemId: any, wanted: number?): number
		if not known(itemId) then
			return 0
		end
		local want = if wanted == nil then InventoryGrants.FIT_PROBE else wanted
		if not isCount(want) then
			return 0
		end
		local ok, n = pcall(gate.fitCount, player, itemId, want)
		if not ok or type(n) ~= "number" or n ~= n then
			return 0
		end
		return math.clamp(math.floor(n), 0, want :: number)
	end

	-- One gated vendor add (all or nothing in the vendor since G2b-1). (true) or (false, code).
	local function vendorAdd(player: any, itemId: string, n: number): (boolean, string?)
		local before = qty(player, itemId)
		local ok, result = pcall(inventory.add, player, itemId, n)
		if not ok then
			report("inventory add raised for " .. itemId .. ": " .. tostring(result))
			return false, "unavailable"
		end
		local delta = qty(player, itemId) - before
		if result == true then
			if delta ~= n then
				report(string.format("inventory add of %d %s changed the count by %d", n, itemId, delta))
			end
			return true, nil
		end
		if delta ~= 0 then
			report(string.format("refused inventory add of %d %s changed the count by %d", n, itemId, delta))
		end
		return false, "full"
	end

	function grants.add(player: any, itemId: any, n: any): (boolean, string?)
		if not known(itemId) or not isCount(n) then
			return false, "invalid"
		end
		if grants.fitCount(player, itemId, n) ~= n then
			return false, "full"
		end
		return vendorAdd(player, itemId, n)
	end

	-- Removes `added` (reverse order) and puts the gate snapshot back. The snapshot is restored only
	-- when every removal succeeded; otherwise the grid keeps what the vendor really holds.
	local function rollback(player: any, added: { { itemId: string, n: number } }, snapshot: any)
		local clean = true
		for index = #added, 1, -1 do
			local part = added[index]
			local ok, removed = pcall(inventory.remove, player, part.itemId, part.n)
			if not ok or removed ~= true then
				clean = false
				report("basket rollback could not remove " .. part.n .. " " .. part.itemId)
			end
		end
		if clean then
			local ok, err = pcall(gate.restore, player, snapshot)
			if not ok then
				report("basket rollback could not restore the grid: " .. tostring(err))
			end
		end
		local ids: { string } = {}
		for _, part in added do
			table.insert(ids, part.itemId)
		end
		grants.checkInvariant(player, ids)
	end

	function grants.addBasket(player: any, basket: any): (boolean, string?)
		if type(basket) ~= "table" then
			return false, "invalid"
		end
		local clean: { [string]: number } = {}
		local entries = 0
		for itemId, n in basket do
			entries += 1
			if entries > InventoryGrants.MAX_BASKET_IDS or not known(itemId) or not isCount(n) then
				return false, "invalid"
			end
			clean[itemId] = n
		end
		if entries == 0 then
			return true, nil
		end
		local okFit, fits = pcall(gate.canAcceptBasket, player, clean)
		if not okFit then
			report("basket check raised: " .. tostring(fits))
			return false, "unavailable"
		end
		if fits ~= true then
			return false, "full"
		end
		local okSnap, snapshot = pcall(gate.snapshot, player)
		local okOrder, order = pcall(gate.addOrder, clean)
		if not okSnap or not okOrder or type(order) ~= "table" then
			return false, "unavailable"
		end
		local added: { { itemId: string, n: number } } = {}
		for _, itemId in order do
			local n = clean[itemId]
			local ok, code = vendorAdd(player, itemId, n)
			if not ok then
				rollback(player, added, snapshot)
				return false, code or "full"
			end
			table.insert(added, { itemId = itemId, n = n })
		end
		return true, nil
	end

	function grants.replace(player: any, counts: { [string]: number }): { LoadEntry }
		local load: { [string]: LoadEntry } = {}
		local function park(itemId: string, n: number, reason: string)
			local entry = load[itemId]
			if entry == nil then
				load[itemId] = { itemId = itemId, qty = n, reason = reason }
			else
				entry.qty += n
			end
		end

		local clean: { [string]: number } = {}
		if type(counts) == "table" then
			for itemId, n in counts do
				local integer = type(n) == "number" and n >= 1 and n < math.huge and n == math.floor(n)
				if type(itemId) == "string" and integer and not isCount(n) then
					park(itemId, n, "too-large")
				elseif type(itemId) ~= "string" or not isCount(n) then
					report("load skipped a malformed entry " .. tostring(itemId))
				elseif not known(itemId) then
					park(itemId, n, "unknown-item")
				else
					clean[itemId] = n
				end
			end
		end

		local okSplit, fitting, rest, code = pcall(gate.loadSplit, clean)
		if not okSplit or code ~= nil or type(fitting) ~= "table" or type(rest) ~= "table" then
			report("load split failed: " .. tostring(if okSplit then code else fitting))
			fitting = {}
			rest = clean
		end
		for itemId, n in rest :: { [string]: number } do
			park(itemId, n, "no-room")
		end

		-- clearAll resets the gate; raising here aborts the load (the Port re-raises it).
		inventory.clearAll(player, { equipment = false })

		local okOrder, order = pcall(gate.addOrder, fitting)
		if not okOrder or type(order) ~= "table" then
			report("load order failed: " .. tostring(order))
			order = sortedKeys(fitting :: { [string]: number })
		end
		for _, itemId in order :: { string } do
			local n = (fitting :: { [string]: number })[itemId]
			if not vendorAdd(player, itemId, n) then
				report("load could not place " .. n .. " " .. itemId)
				park(itemId, n, "load-refused")
			end
		end

		grants.checkInvariant(player, sortedKeys(clean))

		local out: { LoadEntry } = {}
		for _, itemId in sortedKeys(load) do
			table.insert(out, load[itemId])
		end
		return out
	end

	-- Vendor recipe shape -> ({ ingredients }, { outputs }), counts read like vendor Crafting
	-- (max(1, floor(count or 1))). nil for a malformed recipe.
	local function recipeBaskets(recipe: any): ({ [string]: number }?, { [string]: number }?)
		if type(recipe) ~= "table" then
			return nil, nil
		end
		local ingredients: { [string]: number } = {}
		if type(recipe.ingredients) == "table" then
			for _, ing in recipe.ingredients do
				if type(ing) == "table" and type(ing.item) == "string" then
					local n = math.max(1, math.floor(tonumber(ing.count) or 1))
					ingredients[ing.item] = (ingredients[ing.item] or 0) + n
				end
			end
		end
		local outputs: { [string]: number } = {}
		local output = recipe.output
		if type(output) == "table" and type(output.item) == "string" then
			outputs[output.item] = math.max(1, math.floor(tonumber(output.count) or 1))
		end
		return ingredients, outputs
	end

	function grants.craft(player: any, recipe: any, run: () -> boolean): (boolean, string?)
		local ingredients, outputs = recipeBaskets(recipe)
		if ingredients == nil or outputs == nil or type(run) ~= "function" then
			return false, "invalid"
		end
		if next(outputs) ~= nil then
			local removing = if next(ingredients) ~= nil then ingredients else nil
			local ok, accepted = pcall(inventory.canAccept, player, outputs, { alsoRemoving = removing })
			if not ok or accepted ~= true then
				return false, "full"
			end
		end
		local ids: { string } = {}
		local before: { [string]: number } = {}
		for _, map in { ingredients, outputs } do
			for itemId in map do
				if before[itemId] == nil then
					before[itemId] = qty(player, itemId)
					table.insert(ids, itemId)
				end
			end
		end
		local okRun, done = pcall(run)
		if not okRun then
			report("craft raised: " .. tostring(done))
		end
		grants.checkInvariant(player, ids)
		if okRun and done == true then
			return true, nil
		end
		for _, itemId in ids do
			if qty(player, itemId) ~= before[itemId] then
				report("craft returned false but changed " .. itemId)
			end
		end
		return false, "failed"
	end

	function grants.harvestCheck(player: any, itemId: any, yield: any): (boolean, string?)
		-- Nothing would be granted: the vendor decides alone (no grid claim).
		if type(yield) ~= "number" or yield ~= yield or yield < 1 or itemId == "" then
			return true, nil
		end
		if not known(itemId) then
			return false, "invalid"
		end
		local n = math.min(math.floor(yield), InventoryGrants.MAX_COUNT)
		if grants.fitCount(player, itemId, n) < n then
			return false, "full"
		end
		return true, nil
	end

	local function isStarter(itemId: string): boolean
		if deps.isStarter == nil then
			return false
		end
		local ok, result = pcall(deps.isStarter, itemId)
		-- Fail closed: a raising starter check refuses the drop.
		return not ok or result == true
	end

	-- G3a drop core (no spawn, no world objects, no yields between validation and commit).
	function grants.dropStack(player: any, instanceId: any, n: any): (boolean, string?, DropBasket?)
		if type(instanceId) ~= "string" or instanceId == "" or #instanceId > 64 then
			return false, "bad_request", nil
		end
		if n ~= nil and not isCount(n) then
			return false, "bad_request", nil
		end
		if type(gate.stackOf) ~= "function" then
			return false, "unavailable", nil
		end
		local okStack, stack = pcall(gate.stackOf, player, instanceId)
		if not okStack then
			report("drop stack lookup raised: " .. tostring(stack))
			return false, "unavailable", nil
		end
		if stack == nil then
			return false, "not_found", nil
		end
		local itemId = stack.itemId
		if isStarter(itemId) then
			return false, "not_allowed", nil
		end
		-- G3b-1: ground bags hold only { [itemId] = count }, so extras (wear, charges) could not
		-- survive a drop. A stack with non-empty extras is refused BEFORE anything is removed.
		if type(stack.extras) == "table" and next(stack.extras) ~= nil then
			return false, "not_allowed", nil
		end
		local amount = if n == nil then stack.quantity else n
		if amount > stack.quantity then
			return false, "not_found", nil
		end
		local before = qty(player, itemId)
		local ok, removed = pcall(inventory.remove, player, itemId, amount, instanceId)
		local delta = before - qty(player, itemId)
		if not ok or removed ~= true then
			if not ok then
				report("drop remove raised for " .. itemId .. ": " .. tostring(removed))
			end
			if delta ~= 0 then
				report(string.format("refused drop of %d %s changed the count by %d", amount, itemId, delta))
			end
			grants.checkInvariant(player, { itemId })
			return false, "unavailable", nil
		end
		if delta ~= amount then
			report(string.format("drop of %d %s changed the count by %d", amount, itemId, delta))
		end
		grants.checkInvariant(player, { itemId })
		return true, nil, { itemId = itemId, count = amount, extras = stack.extras }
	end

	function grants.restoreDropped(player: any, basket: any): (boolean, string?)
		if type(basket) ~= "table" or not known(basket.itemId) or not isCount(basket.count) then
			return false, "invalid"
		end
		return grants.addBasket(player, { [basket.itemId] = basket.count })
	end

	-- S2b-1: copy of a plain value (entries are bounded by the grid's own validation).
	local function copyDeep(value: any, depth: number): any
		if type(value) ~= "table" then
			return value
		end
		assert(depth <= 8, "extras too deep")
		local out = {}
		for k, v in value do
			out[k] = copyDeep(v, depth + 1)
		end
		return out
	end

	-- Puts a taken entry back after a failed take (no extras lost; same id). true when it went back.
	local function putBack(player: any, entry: any): boolean
		local ok, placed = pcall(inventory.add, player, entry.itemId, 1, entry)
		if not ok or placed ~= true then
			report("take rollback could not put back " .. tostring(entry.instanceId))
			return false
		end
		return true
	end

	function grants.takeEntry(player: any, instanceId: any): (any, string?)
		if type(instanceId) ~= "string" or instanceId == "" or #instanceId > 64 then
			return false, "bad_request"
		end
		if type(gate.stackOf) ~= "function" then
			return false, "unavailable"
		end
		local okStack, stack = pcall(gate.stackOf, player, instanceId)
		if not okStack then
			report("take stack lookup raised: " .. tostring(stack))
			return false, "unavailable"
		end
		if stack == nil then
			return false, "not_found"
		end
		if stack.secured == true then
			return false, "secured"
		end
		if stack.quantity ~= 1 then
			return false, "not_allowed"
		end
		local itemId = stack.itemId
		local entry: any = copyDeep(stack.extras, 1)
		entry.instanceId = instanceId
		entry.itemId = itemId
		entry.quantity = 1
		entry.secured = false
		local okSnap, snapshot = pcall(gate.snapshot, player)
		if not okSnap then
			return false, "unavailable"
		end
		local before = qty(player, itemId)
		local ok, removed = pcall(inventory.remove, player, itemId, 1, instanceId)
		if not ok or removed ~= true then
			if not ok then
				report("take remove raised for " .. itemId .. ": " .. tostring(removed))
			end
			grants.checkInvariant(player, { itemId })
			return false, "unavailable"
		end
		if before - qty(player, itemId) ~= 1 or not grants.checkInvariant(player, { itemId }) then
			report("take of " .. itemId .. " left the count inconsistent; putting it back")
			-- Restore the grid snapshot only when the entry really went back (same guard as
			-- insertEntry); otherwise the grid keeps what the vendor really holds.
			if putBack(player, entry) then
				pcall(gate.restore, player, snapshot)
			else
				report("UNKNOWN: take of " .. tostring(instanceId) .. " could not be undone")
			end
			grants.checkInvariant(player, { itemId })
			return false, "unavailable"
		end
		return entry, nil
	end

	function grants.insertEntry(player: any, entry: any): (boolean, string?)
		if
			type(entry) ~= "table"
			or not known(entry.itemId)
			or type(entry.instanceId) ~= "string"
			or entry.instanceId == ""
			or #entry.instanceId > 64
			or entry.quantity ~= 1
			or entry.secured == true
		then
			return false, "bad_request"
		end
		if type(gate.canSwap) ~= "function" then
			return false, "unavailable"
		end
		local itemId = entry.itemId :: string
		local okSwap, fits, code = pcall(gate.canSwap, player, nil, entry)
		if not okSwap then
			report("insert check raised: " .. tostring(fits))
			return false, "unavailable"
		end
		if fits ~= true then
			if code == "duplicate-id" then
				return false, "duplicate"
			elseif code == "full" then
				return false, "full"
			end
			return false, "bad_request"
		end
		local okSnap, snapshot = pcall(gate.snapshot, player)
		if not okSnap then
			return false, "unavailable"
		end
		local before = qty(player, itemId)
		local ok, added = pcall(inventory.add, player, itemId, 1, entry)
		if not ok then
			report("insert add raised for " .. itemId .. ": " .. tostring(added))
			grants.checkInvariant(player, { itemId })
			return false, "unavailable"
		end
		if added ~= true then
			-- The vendor (weight) refused: it changed nothing.
			grants.checkInvariant(player, { itemId })
			return false, "full"
		end
		if qty(player, itemId) - before ~= 1 or not grants.checkInvariant(player, { itemId }) then
			report("insert of " .. itemId .. " left the count inconsistent; undoing")
			local okUndo, undone = pcall(inventory.remove, player, itemId, 1, entry.instanceId)
			if okUndo and undone == true then
				pcall(gate.restore, player, snapshot)
			end
			grants.checkInvariant(player, { itemId })
			return false, "unavailable"
		end
		return true, nil
	end

	return grants
end

return InventoryGrants
