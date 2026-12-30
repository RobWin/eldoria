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
	  inventory   vendor systems/Inventory-like table: add, remove, exchange, clearAll, canAccept
	              (the capacity gate is already installed in it by the Port)
	  gate        the InventoryGate instance installed in that inventory (fitCount, canAcceptBasket,
	              addOrder, loadSplit, stackOf)
	  itemKnown(itemId) -> boolean   ids registered with the vendor (valid id, known definition)
	  warn(text)  optional diagnostics sink
	  isStarter(itemId) -> boolean   optional: starter tools, never droppable
	  mayLeave({ instanceId, itemId, quantity, extras }) -> boolean   optional: may this stack with extras
	              leave the player? Asked by dropStack before the removal, only for a whole non-starter stack
	              with non-empty extras. Only true allows; any other answer, a raise or no hook refuses. It must
	              not yield and must not change anything. The instance hook of the gate (ctx.instances,
	              depart) takes the record, not the basket. So pass mayLeave only together with that hook, or
	              the record is lost. The Port does so, only with its `weapons` option (off).

	API (player is opaque; every function is bounded and never yields):
	  add(player, itemId, n) -> (true) | (false, "full" | "invalid" | "unavailable")
	      fitCount must equal n BEFORE the vendor add (no partial placement, nothing recorded).
	  addBasket(player, basket) -> (true) | (false, code)
	      { [itemId] = n }: canAcceptBasket first, then ONE change of the ledger (inventory.exchange). Empty
	      basket -> true.
	  fitCount(player, itemId, wanted?) -> units that fit now (0..wanted; wanted defaults to FIT_PROBE).
	  replace(player, counts) -> load list { { itemId, qty, reason } } (sorted by itemId)
	      loadSplit(counts) -> (fitting, rest); inventory.clearAll; one gated vendor add per id in
	      addOrder(fitting); a refused add moves that id to the load list. A full reseed, NOT atomic:
	      only when clearAll raises has nothing changed.
	  craft(player, recipe, run) -> (true) | (false, "full" | "invalid" | "failed")
	      recipe in the vendor shape { ingredients = { { item, count } }, output = { item, count } };
	      inventory.canAccept(outputs, { alsoRemoving = ingredients }) BEFORE run() (the vendor craft).
	  harvestCheck(player, itemId, yield) -> (true) | (false, "full" | "invalid")
  dropStack(player, instanceId, n?) -> (true, nil, basket) | (false, code)       [G3a]
      The drop CORE without spawning: validates, then removes n (default: the whole stack) from
      exactly the stack instanceId through the vendor (Inventory.remove with the pinned id, which
      plans the gate's pinned remove). basket = { itemId, count, extras } of what really left.
      Codes (protocol): bad_request (malformed id/n), not_found (no such stack, n > stack),
      not_allowed (deps.isStarter(itemId): starter tools are never droppable, equipped or not;
      G3b-1: a stack with non-empty extras, refused before any removal because a ground bag
      stores only { [itemId] = count }, unless mayLeave allows it; a part of such a stack, or more
      than it holds, is always refused), unavailable (vendor refused/raised). basket.extras shows
      what the stack had; it does not carry the record (see mayLeave; EquipmentOwner.takeWorn
      returns none at all). Synchronous, no yields.
  restoreDropped(player, basket) -> (true) | (false, "full" | "invalid" | "unavailable")   [G3a]
      Puts a dropped basket back through addBasket (all or nothing). The units come back as a
      normal add (they may merge into other stacks, the instance id is new); basket.extras
      are ignored. Without mayLeave no stack with extras was dropped, so nothing is lost. With it
      the instance hook that took the record on the way out has to give one to the new unit.
]]

export type LoadEntry = { itemId: string, qty: number, reason: string }
export type Deps = {
	inventory: any,
	gate: any,
	itemKnown: (itemId: string) -> boolean,
	warn: ((text: string) -> ())?,
	-- G3a: starter tools (Adapter.STARTER_TOOLS) are not droppable. Optional; nil = none.
	isStarter: ((itemId: string) -> boolean)?,
	-- ADR 0027: may a whole stack with extras leave? Optional; nil = never. Only with ctx.instances.
	mayLeave: ((piece: Leaving) -> boolean)?,
}
export type Leaving = { instanceId: string, itemId: string, quantity: number, extras: { [string]: any } }
export type DropBasket = { itemId: string, count: number, extras: { [string]: any } }
export type Grants = {
	add: (player: any, itemId: any, n: any) -> (boolean, string?),
	addBasket: (player: any, basket: any) -> (boolean, string?),
	fitCount: (player: any, itemId: any, wanted: number?) -> number,
	replace: (player: any, counts: { [string]: number }) -> { LoadEntry },
	craft: (player: any, recipe: any, run: () -> boolean) -> (boolean, string?),
	harvestCheck: (player: any, itemId: any, yield: any) -> (boolean, string?),
	dropStack: (player: any, instanceId: any, n: any) -> (boolean, string?, DropBasket?),
	restoreDropped: (player: any, basket: any) -> (boolean, string?),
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
	for _, name in { "add", "remove", "exchange", "clearAll", "canAccept" } do
		assert(type(inventory[name]) == "function", "deps.inventory." .. name .. " required")
	end
	local gate = deps.gate
	assert(type(gate) == "table", "deps.gate required")
	for _, name in { "fitCount", "canAcceptBasket", "addOrder", "loadSplit", "stackOf" } do
		assert(type(gate[name]) == "function", "deps.gate." .. name .. " required")
	end
	assert(type(deps.itemKnown) == "function", "deps.itemKnown required")
	local warnSink = deps.warn
	local mayLeave = deps.mayLeave
	assert(mayLeave == nil or type(mayLeave) == "function", "deps.mayLeave must be a function or nil")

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

	local grants = {} :: Grants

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

	-- An inventory change that never raises: (true) or (false, "full" | "unavailable").
	local function change(what: string, run: (...any) -> (boolean, string?), ...: any): (boolean, string?)
		local called, done, code = pcall(run, ...)
		if not called then
			report("inventory " .. what .. " raised: " .. tostring(done))
			return false, "unavailable"
		end
		if done == true then
			return true, nil
		end
		return false, if code == "full" then "full" else "unavailable"
	end

	function grants.add(player: any, itemId: any, n: any): (boolean, string?)
		if not known(itemId) or not isCount(n) then
			return false, "invalid"
		end
		if grants.fitCount(player, itemId, n) ~= n then
			return false, "full"
		end
		return change("add", inventory.add, player, itemId, n)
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
		return change("basket", inventory.exchange, player, {}, clean)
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

		-- Raising here aborts the load with nothing changed (the Port re-raises it).
		inventory.clearAll(player, { equipment = false })

		local okOrder, order = pcall(gate.addOrder, fitting)
		if not okOrder or type(order) ~= "table" then
			report("load order failed: " .. tostring(order))
			order = sortedKeys(fitting :: { [string]: number })
		end
		for _, itemId in order :: { string } do
			local n = (fitting :: { [string]: number })[itemId]
			if not change("add", inventory.add, player, itemId, n) then
				report("load could not place " .. n .. " " .. itemId)
				park(itemId, n, "load-refused")
			end
		end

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
		local okRun, done = pcall(run)
		if not okRun then
			report("craft raised: " .. tostring(done))
		end
		if okRun and done == true then
			return true, nil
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

	-- Whether a whole stack with extras may go. Fails closed.
	local function leaves(instanceId: string, stack: any): boolean
		if mayLeave == nil then
			return false
		end
		local ok, allowed = pcall(mayLeave, {
			instanceId = instanceId,
			itemId = stack.itemId,
			quantity = stack.quantity,
			extras = stack.extras,
		})
		return ok and allowed == true
	end

	-- G3a drop core (no spawn, no world objects, no yields between validation and commit).
	function grants.dropStack(player: any, instanceId: any, n: any): (boolean, string?, DropBasket?)
		if type(instanceId) ~= "string" or instanceId == "" or #instanceId > 64 then
			return false, "bad_request", nil
		end
		if n ~= nil and not isCount(n) then
			return false, "bad_request", nil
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
		-- survive a drop. A stack with non-empty extras is refused BEFORE anything is removed, unless it
		-- goes as a whole and mayLeave allows it.
		local amount = if n == nil then stack.quantity else n
		if type(stack.extras) == "table" and next(stack.extras) ~= nil then
			if amount ~= stack.quantity or not leaves(instanceId, stack) then
				return false, "not_allowed", nil
			end
		end
		if amount > stack.quantity then
			return false, "not_found", nil
		end
		if not change("drop", inventory.remove, player, itemId, amount, instanceId) then
			return false, "unavailable", nil
		end
		return true, nil, { itemId = itemId, count = amount, extras = stack.extras }
	end

	function grants.restoreDropped(player: any, basket: any): (boolean, string?)
		if type(basket) ~= "table" or not known(basket.itemId) or not isCount(basket.count) then
			return false, "invalid"
		end
		return grants.addBasket(player, { [basket.itemId] = basket.count })
	end

	return grants
end

return InventoryGrants
