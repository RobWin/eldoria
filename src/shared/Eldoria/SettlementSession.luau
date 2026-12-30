--!strict
--[[
	Eldoria - Settlement session (issue #2): makes Settlement.luau usable in a running server.
	SESSION-ONLY and PROVISIONAL: nothing is saved (saves are OFF repo-wide, #12).

	The session keeps the revision, the workbench level, the capacity, the hideout stage and the list of applied
	request ids. It does NOT keep what lies in the chest: that are the "stash" entries of the item ledger (ADR 0027
	slice 4a), read through port.stash.entries for every calculation.

	Pure: no Roblox services. The server wiring (src/server/EldoriaSettlement.server.luau) injects:
	  projection(player) -> { [itemId] = count }   live inventory counts
	  stash = { ... }                               the chest content, see below
	  pay(player, { [itemId] = n }) -> (ok, code)   a whole price leaves the inventory, or nothing
	  isLoaded(player), alive(player), inRange(player), isStudio() -> boolean
	  clock() -> seconds, warn(text)
	  depositRule(itemId) -> boolean (optional)     which items may be stored in this place
	  keep(itemId) -> number (optional)             units of an item that must stay in the inventory
	  lootReady(player) -> boolean (optional)       arrived loot may go into the inventory now
	  notify(player, text, color) (optional)
	  order(basket) -> ids (optional)               delivery order of arrived loot; without it alphabetical
	  importWeapons(player, weapons), exportWeapons(player), clearWeapons(player) (optional)
	                                                the weapon records of the chest (the wiring's deposit and
	                                                withdraw move them with the units)
	  unitAttributes(itemId, raw) -> attributes or nil (optional, ADR 0027 slice 4b-2; no wiring passes it yet)
	                                                turns one arriving weapon record into the attributes of a chest
	                                                entry. With it importWeapons is not called, see "Weapon records"
	  stackIds(player) -> { [itemId] = { stackId } } (optional)
	                                                inventory cells of the items whose units each have an own rarity;
	                                                display only, for the inventory list of the panel
	  grid() -> { inventory, width, height, defs, classify, caps } (optional)
	                                                grid mode of the stash (Settlement header); deposits only
	  worn(player) -> { [slot] = itemId } or nil when unknown, detachWorn(player), equipArrived(player, slot, itemId)
	                                                (optional, all three or none) worn equipment, which the
	                                                projection does not show; detachWorn puts it into the chest
	  stash.entries(player) -> { { instanceId, itemId, quantity, attributes? } } or nil while the player has no item
	                                                record
	  stash.deposit(player, itemId, n, change), stash.withdraw(player, itemId, n, change) -> (ok, code)
	                                                n units between inventory and chest; change = Settlement.changeOf,
	                                                what happens to the entries
	  stash.import(player, change), stash.clear(player) -> (ok, code)    an arrival; everything goes
	No port function may yield. Every port call runs under pcall. Every change is ONE commit of the ledger: it
	happens as a whole or not at all, so there is nothing to give back after a refusal.

	Commit protocol
	  * Plan first (Settlement, on the content of the moment), then one commit, then the section takes the plan.
	  * What happened is decided ONLY by the state before and after a call (chest or inventory), never by return
	    values: a call may commit and then report failure or raise.
	  * upgrade and purchase: the next section is complete before the price is taken, so nothing can fail after it.
	  * If the state cannot be read after a call, the outcome is unknown: the answer is "unverified", the level or
	    stage does not rise and nothing is credited. The matching revision rises too (section revision for deposit,
	    withdraw, upgrade and packing; hideout revision for a purchase), so a request made against the old view is
	    "stale-revision" and no stale grid is served.
	  * A client request (deposit, withdraw, upgrade, purchase) that ends "unverified" is remembered with its opId and
	    parameters (kind, itemId, quantity, toStage, expectedRevision; the last MAX_UNVERIFIED per player). It is never
	    executed again: the exact resend answers "unverified" without a port call, the same opId with any other
	    parameter "op-id-reused". A new opId must carry the new revision. Session only: lost on rejoin (nothing is
	    saved, #12). Internal arrival-loot ids are not remembered.

	DEVIATION from "only secured loot may be deposited" (#1/#3): there is no extraction loop yet, so
	STUDIO_TEST_SECURED_ITEMS counts as secured, and ONLY while isStudio() is true. Everywhere else
	every deposit is refused. A port with depositRule replaces that rule (the hub place, ADR 0024).

	Arrived loot: import(player, stash, id, extras) stores the whole stash and remembers extras.loot (a part
	of it). As soon as the inventory is loaded and lootReady says so, those counts are withdrawn through the
	same path, at most one stack per call and without the range and alive checks (the server
	starts this, not the player). It is tried once per arrival; what cannot be moved stays in the chest.
	deliverLoot(player) is the wiring's "something changed" call.

	Waiting imports: an import waits (record.pending) during an operation or a freeze, while the player has no item
	record yet, and after a refused commit; the next call of deliverLoot, handle or release tries again. It is never
	given up; the end of the session ends it like the chest. Items this version does not know and malformed counts are
	the exception: they are reported and left out at once, or the import could never succeed. testSnapshot is nil
	while an import waits.

	Weapon records of an import, with port.unitAttributes: they become attributes of their units in the SAME commit as
	the units. Only items with maxStack 1 take them. A record that cannot be converted is dropped with one warning per
	import; its unit arrives without attributes. With more records than units the newest (last) ones stay, in their
	order. The chest takes new ones up to Settlement.MAX_IMPORT_UNITS entries with attributes, items in alphabetical
	order; the other units arrive without. extras.weapons stays as it came, because a waiting import may travel on.

	Travel (ADR 0024): freeze(player) first packs everything carried beyond keep(itemId) into the chest (one commit
	per item), then hands out a copy of the content with { loadout, weapons, equipped } and refuses every request until
	release(player, travelled). Imports that still wait travel along: their items, weapon records, stage and workbench
	level are part of that copy, and release(player, true) drops exactly them.
	travelled = true empties the chest, because the content now belongs to another server. When the ledger refuses
	that, the chest stays frozen for good (a second release tries again): nobody can take out what already arrived
	elsewhere. A player without an item record any more has nothing to empty. false returns the packed units to the
	backpack like arrived loot. If not everything can be packed, the departure is refused and what was packed goes back
	the same way. import(player, stash, id) adds an arrived stash, at most once per id (remembered for the whole
	section, not only in the operation list), also above the capacity.

	Worn equipment is packed too, after the last grid unit, all pieces in one commit. What
	happened is again read from the port (worn before and after). `equipped` names the slots; it is a hint: on
	delivery each named unit is taken out of the loot like any other, first, and then put into its slot if that
	is empty. A unit that cannot be put on stays in the backpack.

	Workbench level: session.workbenchLevel(player) -> number or nil (no section); port.workbenchChanged(player, level)
	(optional hook) fires at join and whenever the level differs from the last one announced.

	Hideout stage (slice B1, optional): port.hideout (the Hideout module), port.plots (HideoutPlots allocator),
	port.canPurchase(player) -> boolean (grant permission; absent or false = "purchases not available"),
	port.userId(player) (plot key; default the player), port.changed(player, stage, plot) (optional change hook,
	see announce: also silent imports; a plot change is announced as a removal first). Intent { kind = "purchase", opId, expectedRevision =
	the revision of the hideout state (view.hideout.revision), toStage } is handled like any request (busy, frozen,
	rate, loaded, alive, range) and runs: plan (Hideout.plan) -> price check (Hideout.cost, from the inventory) ->
	reserve the plot (first purchase only) -> build the next section (stage and stash.capacity = W*H) -> pay -> take
	it over. A refusal changes nothing and releases a plot that this purchase reserved. A replay pays and reserves
	nothing.
	The stage and the workbench level travel in the extras of freeze/import; on arrival they are applied BEFORE the
	stash import (also while that import waits) and the higher one wins. Without a stage the capacity stays 20.

	testSnapshot(player, importedId) is a pure read for the Studio-only test save of the hub (ADR 0028); live servers
	never call it.

	Lifetime: a section exists from join(player) to leave(player). It must not outlive the player. The content of
	the chest ends with the item record of the player (Port.forget).
]]

local SettlementSession = {}

SettlementSession.MIN_INTERVAL = 0.25 -- seconds between accepted requests per player
SettlementSession.MAX_QUANTITY = 99 -- limit of one world grant call
SettlementSession.PACK_STACKS = 128 -- more than a full backpack and every worn piece
SettlementSession.MAX_UNVERIFIED = 32 -- remembered requests with an unverified outcome per player
SettlementSession.MAX_STACK_IDS = 64 -- per item, and characters per id: the limits of the WeaponCondition message

SettlementSession.STUDIO_TEST_SECURED_ITEMS = {
	Wood = true,
	Stone = true,
	Herb = true,
	IronOre = true,
	Moonpetal = true,
	Glowcap = true,
}

local MESSAGES: { [string]: string } = {
	deposited = "Stored in the chest.",
	withdrawn = "Taken from the chest.",
	upgraded = "Workbench upgraded!",
	replayed = "Already done.",
	refreshed = "",
	busy = "Please wait a moment.",
	travelling = "The chest is locked while you are travelling.",
	["rate-limited"] = "Please wait a moment.",
	["not-loaded"] = "Your inventory is not loaded yet.",
	dead = "You cannot do that while dead.",
	["out-of-range"] = "You are too far away from the chest.",
	["unknown-item"] = "That item does not exist.",
	["invalid-quantity"] = "Invalid amount.",
	["stale-revision"] = "The chest has changed. Please try again.",
	["deposit-not-enabled"] = "This item cannot be stored (only secured loot is allowed).",
	["insufficient-inventory"] = "You do not have enough of that.",
	["insufficient-stash"] = "The chest does not hold that many.",
	["insufficient-material"] = "You lack the materials for that.",
	["stash-full"] = "The chest is full.",
	["purchases-unavailable"] = "Purchases are not available.",
	purchased = "Land improved!",
	["no-plot"] = "No free plot is available right now.",
	["op-id-reused"] = "That request was already used.",
	["stage-skip"] = "Build the previous stage first.",
	["stage-duplicate"] = "You already have that.",
	["invalid-stage"] = "That stage does not exist.",
	["max-level"] = "The workbench is already at its highest level.",
	["inventory-full"] = "Inventory full. Nothing was taken.",
	["remove-failed"] = "The items could not be removed. Nothing was changed.",
	["grant-failed"] = "The items could not be handed over. Nothing was changed.",
	["upgrade-failed"] = "Upgrade failed. Nothing was taken.",
	["purchase-failed"] = "Building failed. Nothing was taken.",
	unverified = "The result could not be checked. Please look at your inventory.",
}
local DEFAULT_MESSAGE = "That is not possible right now."

local function validInteger(n: any, min: number, max: number): boolean
	return type(n) == "number" and n == n and n >= min and n <= max and n % 1 == 0
end

-- Deep equality of two views, so an unchanged state is not sent (a redraw destroys the buttons).
function SettlementSession.sameView(a: any, b: any): boolean
	if a == b then
		return true
	elseif type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, value in pairs(a) do
		if not SettlementSession.sameView(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

-- view.cost -> true when every material is there. Display only: upgrade is checked again.
function SettlementSession.canAfford(cost: any): boolean
	if type(cost) ~= "table" then
		return false -- highest level
	end
	for _, entry in ipairs(cost) do
		if entry.have < entry.count then
			return false
		end
	end
	return true
end

-- settlement = the Settlement module, getItem = ItemData.Get, port = see the header.
function SettlementSession.new(settlement: any, getItem: (any) -> any, port: any): any
	local session: any = {}
	-- [player] = { section, busy, frozen, pending, readyAt }; created by join, dropped by leave. An operation keeps
	-- its own record, so one that is still running at leave cannot bring a section back.
	local records: { [any]: any } = {}

	local function warnText(text: string)
		pcall(port.warn, "[Eldoria] settlement: " .. text)
	end

	-- Port predicate: true only for an exact true (a raise fails closed).
	local function is(name: string, ...: any): boolean
		local ok, value = pcall(port[name], ...)
		return ok and value == true
	end

	-- Inventory counts in the shape Settlement expects, or nil when they cannot be read.
	local function readInventory(player: any): { [string]: number }?
		local ok, counts = pcall(port.projection, player)
		if not ok or type(counts) ~= "table" then
			return nil
		end
		local out: { [string]: number } = {}
		for itemId, count in pairs(counts) do
			if type(itemId) == "string" and type(count) == "number" and count > 0 then
				out[itemId] = count
			end
		end
		return out
	end

	-- Worn pieces { [slot] = itemId }, or nil when they cannot be read.
	local function readWorn(player: any): { [string]: string }?
		if port.worn == nil then
			return {}
		end
		local ok, worn = pcall(port.worn, player)
		return if ok and type(worn) == "table" then worn else nil
	end

	-- The entries of the chest, or nil while the player has no item record or they cannot be read.
	local function readChest(player: any): { any }?
		local ok, entries = pcall(port.stash.entries, player)
		if not ok or type(entries) ~= "table" then
			return nil
		end
		local record = records[player]
		if record ~= nil then
			record.hadChest = true
		end
		return entries
	end

	local function totalsOf(entries: { any }?): { [string]: number }
		local totals: { [string]: number } = {}
		for _, entry in ipairs(entries or {}) do
			totals[entry.itemId] = (totals[entry.itemId] or 0) + entry.quantity
		end
		return totals
	end

	-- The section with the content of the moment, for one calculation of Settlement.
	local function contentOf(player: any, record: any): any
		return settlement.withContent(record.section, readChest(player) or {})
	end

	-- The section after a calculation. Its content is dropped: the ledger has it.
	local function keepSection(record: any, section: any)
		record.section = settlement.withoutContent(section)
	end

	-- Runs port.stash.deposit (sign 1) or withdraw (sign -1) and answers "done", "none" or "unknown" from the chest
	-- before and after it, plus the code of the call, which is only a message hint.
	local function move(
		name: string,
		sign: number,
		player: any,
		itemId: string,
		n: number,
		before: any,
		after: any
	): (string, any)
		local held = readChest(player)
		if held == nil then
			return "none", nil -- not called, so nothing changed
		end
		local change = settlement.changeOf(before.stash.instances, after.stash.instances)
		local callOk, _, code = pcall(port.stash[name], player, itemId, n, change)
		local now = readChest(player)
		local outcome = "unknown"
		if now ~= nil then
			local delta = ((totalsOf(now)[itemId] or 0) - (totalsOf(held)[itemId] or 0)) * sign
			outcome = if delta == n then "done" elseif delta == 0 then "none" else "unknown"
		end
		if outcome == "unknown" then
			-- The chest may have changed: every request made against the old revision is stale from now on.
			local record = records[player]
			if record ~= nil then
				record.section.revision += 1
			end
		end
		return outcome, if callOk and now ~= nil then code else nil
	end

	local function depositsEnabled(): boolean
		return port.depositRule ~= nil or is("isStudio")
	end

	local function depositAllowed(itemId: string): boolean
		if port.depositRule ~= nil then
			return is("depositRule", itemId)
		end
		return SettlementSession.STUDIO_TEST_SECURED_ITEMS[itemId] == true and is("isStudio")
	end

	-- Units that must stay with the player; everything when the port cannot say.
	local function keepOf(itemId: string): number
		if port.keep == nil then
			return 0
		end
		local ok, value = pcall(port.keep, itemId)
		return if ok and type(value) == "number" and value >= 0 then value else math.huge
	end

	local function stageOf(record: any): string
		return if record.hideout then record.hideout.stage else "none"
	end

	local function policy(player: any, record: any, itemId: string): any
		if depositAllowed(itemId) then
			local rules: any = { securedItems = { [itemId] = true } }
			if port.grid ~= nil then
				-- The grid is per player and per stage; no stage = the port's default.
				local stage = stageOf(record)
				local ok, grid = pcall(port.grid, player, if stage == "none" then nil else stage)
				if ok and type(grid) == "table" then
					rules.grid = grid -- optional grid mode (Settlement header)
				end
			end
			return rules
		end
		return nil -- Settlement answers 'deposit-not-enabled'
	end

	-- Tells the wiring the workbench level when it differs from the last announced one (port.workbenchChanged).
	local function announceLevel(player: any, record: any)
		local level = record.section.workbenchLevel
		if port.workbenchChanged ~= nil and record.announcedLevel ~= level then
			record.announcedLevel = level
			pcall(port.workbenchChanged, player, level)
		end
	end

	-- A level above 1 that this version knows; anything else is dropped (1 is what every section starts with).
	local function validLevel(level: any): boolean
		return validInteger(level, 2, settlement.MAX_LEVEL)
	end

	-- Every operation returns (ok, code).
	local function deposit(player: any, record: any, request: any, inventory: any): (boolean, string)
		local base = contentOf(player, record)
		local rules = policy(player, record, request.itemId)
		local plan = settlement.deposit(inventory, base, request, getItem, rules)
		if plan.ok and plan.replayed then
			return true, "replayed"
		end
		local keep = keepOf(request.itemId)
		local surplus = (inventory[request.itemId] or 0) - keep
		if rules and keep > 0 and request.quantity > surplus then
			-- The kept units are never stored.
			return false, if surplus > 0 then "insufficient-inventory" else "deposit-not-enabled"
		elseif not plan.ok then
			return false, plan.reason
		end
		local outcome = move("deposit", 1, player, request.itemId, request.quantity, base, plan.section)
		if outcome == "none" then
			return false, "remove-failed"
		elseif outcome == "unknown" then
			warnText("deposit outcome unknown: " .. request.quantity .. "x " .. request.itemId)
			return false, "unverified"
		end
		keepSection(record, plan.section)
		return true, "deposited"
	end

	local function withdraw(player: any, record: any, request: any, inventory: any): (boolean, string)
		local base = contentOf(player, record)
		local plan = settlement.withdraw(inventory, base, request, getItem)
		if not plan.ok then
			return false, plan.reason
		elseif plan.replayed then
			return true, "replayed"
		end
		local outcome, code =
			move("withdraw", -1, player, request.itemId, request.quantity, base, plan.section)
		if outcome == "none" then
			return false, if code == "full" then "inventory-full" else "grant-failed"
		elseif outcome == "unknown" then
			warnText("withdraw outcome unknown: " .. request.quantity .. "x " .. request.itemId)
			return false, "unverified"
		end
		keepSection(record, plan.section)
		return true, "withdrawn"
	end

	-- Takes a whole price out of the inventory. true, or false plus the answer of the failed operation.
	local function pay(player: any, cost: { [string]: number }, failed: string): (boolean, string)
		local before = readInventory(player)
		if before == nil then
			return false, failed -- not called, so nothing changed
		end
		pcall(port.pay, player, table.clone(cost))
		local after = readInventory(player)
		local paid, touched = after ~= nil, after == nil
		for itemId, count in pairs(if after then cost else {}) do
			local gone = (before[itemId] or 0) - ((after :: any)[itemId] or 0)
			paid = paid and gone == count
			touched = touched or gone ~= 0
		end
		if paid then
			return true, ""
		elseif touched then
			warnText("payment outcome unknown: " .. failed)
			return false, "unverified"
		end
		return false, failed
	end

	local function upgrade(player: any, record: any, request: any, inventory: any): (boolean, string)
		local plan = settlement.upgrade(inventory, contentOf(player, record), request)
		if not plan.ok then
			return false, plan.reason
		elseif plan.replayed then
			return true, "replayed"
		end
		local paid, refusal =
			pay(player, settlement.UPGRADE_COSTS[record.section.workbenchLevel], "upgrade-failed")
		if not paid then
			if refusal == "unverified" then
				record.section.revision += 1 -- the price may be gone: the old revision is stale
			end
			return false, refusal
		end
		keepSection(record, plan.section)
		announceLevel(player, record)
		return true, "upgraded"
	end

	local function plotKey(player: any): any
		if port.userId ~= nil then
			local ok, id = pcall(port.userId, player)
			if ok and id ~= nil then
				return id
			end
		end
		return player
	end

	-- A stage the hideout module knows, never "none"; anything else is dropped.
	local function validStage(stage: any): boolean
		return port.hideout ~= nil
			and type(stage) == "string"
			and stage ~= "none"
			and table.find(port.hideout.STAGES, stage) ~= nil
	end

	local function rankOf(stage: string): number
		return table.find(port.hideout.STAGES, stage) or 0
	end

	-- Re-reserves a plot for a player that has a stage but none (arrival; a refusal keeps the stage and the grid).
	local function ensurePlot(player: any, record: any)
		if port.plots ~= nil and record.plot == nil and stageOf(record) ~= "none" then
			local ok, id = pcall(port.plots.reserve, plotKey(player))
			record.plot = if ok then id else nil
		end
	end

	-- Change hook (port.changed(player, stage, plot), optional): fires whenever the announced (stage, plot) differs from
	-- the record, also for players who never opened the chest. A changed plot is announced as a removal
	-- (stage, nil) first, so a consumer never holds two owners for one plot. Leave announces ("none", nil).
	local function announce(player: any, record: any)
		if port.changed == nil then
			return
		end
		local stage, plot = stageOf(record), record.plot
		local last = record.announced or { stage = "none", plot = nil }
		if last.stage == stage and last.plot == plot then
			return
		end
		if last.plot ~= nil and last.plot ~= plot then
			pcall(port.changed, player, last.stage, nil)
		end
		record.announced = { stage = stage, plot = plot }
		pcall(port.changed, player, stage, plot)
	end

	-- The section with the capacity (W*H) of a stage; its revision moves with it. It changes nothing.
	local function stagedSection(record: any, stage: string): any
		local section = settlement.normalize(record.section)
		local w, h = port.hideout.grid(stage)
		if w ~= nil and h ~= nil then
			section.stash.capacity = settlement.gridCapacity(w, h)
		end
		section.revision += 1
		return section
	end

	local function purchase(player: any, record: any, request: any, inventory: any): (boolean, string)
		if port.hideout == nil or record.hideout == nil or not is("canPurchase", player) then
			return false, "purchases-unavailable"
		end
		local plan = port.hideout.plan(record.hideout, {
			opId = request.opId,
			expectedRevision = request.expectedRevision,
			toStage = request.toStage,
		})
		if not plan.ok then
			return false, plan.reason
		elseif plan.replayed then
			return true, "replayed"
		end
		local cost = port.hideout.cost(plan.state.stage)
		if cost == nil then
			return false, "purchases-unavailable" -- a stage without a price is not free
		end
		for itemId, count in pairs(cost) do
			if (inventory[itemId] or 0) < count then
				return false, "insufficient-material"
			end
		end
		local first = record.hideout.stage == "none"
		local reserved = false
		if first and port.plots ~= nil then
			local ok, id = pcall(port.plots.reserve, plotKey(player))
			if not ok or id == nil then
				return false, "no-plot" -- nothing was changed
			end
			record.plot = id
			reserved = true
		end
		-- Complete before anything is paid: nothing can fail after the payment.
		local built, section = pcall(stagedSection, record, plan.state.stage)
		local paid, refusal = false, "purchase-failed"
		if built then
			paid, refusal = pay(player, cost, "purchase-failed")
		else
			warnText("purchase not applied: " .. tostring(section))
		end
		if not paid then
			if reserved then
				pcall(port.plots.release, plotKey(player))
				record.plot = nil
			end
			if refusal == "unverified" then
				record.hideout.revision += 1 -- the price may be gone: the old hideout revision is stale
			end
			return false, refusal
		end
		keepSection(record, section)
		record.hideout = plan.state
		if records[player] ~= record then
			return true, "purchased" -- left meanwhile: leave has already released the plot
		end
		-- An upgrade for a player with a stage but no plot: try to reserve now; no free plot never refuses it.
		ensurePlot(player, record)
		announce(player, record)
		return true, "purchased"
	end

	local operations: { [string]: any } =
		{ deposit = deposit, withdraw = withdraw, upgrade = upgrade, purchase = purchase }

	-- A sorted copy of the stack ids per item (sorted, so an unchanged state stays equal in sameView). An item with
	-- anything unexpected in its list is left out: its row then follows the rule per itemId.
	local function readStackIds(player: any): { [string]: { string } }
		local ok, byItem = false, nil
		if port.stackIds then
			ok, byItem = pcall(port.stackIds, player)
		end
		local out: { [string]: { string } } = {}
		for itemId, ids in pairs(if ok and type(byItem) == "table" then byItem else {}) do
			local valid = type(ids) == "table" and #ids >= 1 and #ids <= SettlementSession.MAX_STACK_IDS
			for _, id in ipairs(if valid then ids else {}) do
				valid = valid and type(id) == "string" and #id >= 1 and #id <= SettlementSession.MAX_STACK_IDS
			end
			if valid then
				out[itemId] = table.clone(ids)
				table.sort(out[itemId])
			end
		end
		return out
	end

	-- The stash as a grid for the panel: { width, height, cells = { { itemId, quantity, x, y, w, h } }, unplaced = {
	-- { itemId, quantity } } }, or nil without a stage or grid. Cached per section revision and stage.
	local function gridView(player: any, record: any, entries: { any }, readable: boolean): any?
		local stage = stageOf(record)
		if stage == "none" or port.grid == nil then
			return nil
		end
		local cache = if readable then record.gridCache else nil -- never trust a cache while the chest is unreadable
		if cache ~= nil and cache.revision == record.section.revision and cache.stage == stage then
			return cache.view
		end
		local ok, grid = pcall(port.grid, player, stage)
		local view = nil
		if ok and type(grid) == "table" then
			local laidOk, placed, unplaced = pcall(settlement.layout, entries, grid)
			if laidOk then
				local cells = {}
				for _, inst in ipairs(entries) do
					local spot = placed[inst.instanceId]
					local def = if spot then grid.defs(inst.itemId) else nil
					if spot and def then
						table.insert(cells, {
							itemId = inst.itemId,
							quantity = inst.quantity,
							x = spot.x,
							y = spot.y,
							w = if spot.rotated then def.height else def.width,
							h = if spot.rotated then def.width else def.height,
						})
					end
				end
				local rest = {}
				for _, inst in ipairs(unplaced) do
					table.insert(rest, { itemId = inst.itemId, quantity = inst.quantity })
				end
				view = { width = grid.width, height = grid.height, cells = cells, unplaced = rest }
			end
		end
		if readable then
			record.gridCache = { revision = record.section.revision, stage = stage, view = view }
		else
			record.gridCache = nil
		end
		return view
	end

	-- Everything the panel shows, or nil when the player is unknown or the inventory is unreadable.
	function session.view(player: any): any?
		local record = records[player]
		local inventory = if record then readInventory(player) else nil
		if inventory == nil then
			return nil
		end
		local section = record.section
		local read = readChest(player)
		local entries = read or {} -- empty while the player has no item record yet
		local function sorted(counts: { [string]: number }): { any }
			local list = {}
			for itemId, count in pairs(counts) do
				table.insert(list, { itemId = itemId, count = count })
			end
			table.sort(list, function(a, b)
				return a.itemId < b.itemId
			end)
			return list
		end
		local depositable: { [string]: number } = {}
		for itemId, count in pairs(inventory) do
			local surplus = count - keepOf(itemId)
			if surplus > 0 and depositAllowed(itemId) then
				depositable[itemId] = surplus
			end
		end
		local depositList = sorted(depositable)
		local stackIds = readStackIds(player)
		for _, entry in ipairs(depositList) do
			entry.stackIds = stackIds[entry.itemId]
		end
		-- A price as a sorted list { itemId, count, have }, or nil without one.
		local function priced(cost: any): { any }?
			if cost == nil then
				return nil
			end
			local list = sorted(cost)
			for _, entry in ipairs(list) do
				entry.have = inventory[entry.itemId] or 0
			end
			return list
		end
		return {
			revision = section.revision,
			workbenchLevel = section.workbenchLevel,
			maxLevel = settlement.MAX_LEVEL,
			cost = priced(settlement.UPGRADE_COSTS[section.workbenchLevel]),
			stash = sorted(totalsOf(entries)),
			stacks = #entries,
			capacity = section.stash.capacity,
			depositable = depositList,
			depositEnabled = depositsEnabled(),
			stashGrid = gridView(player, record, entries, read ~= nil),
			hideout = if record.hideout
				then {
					stage = record.hideout.stage,
					revision = record.hideout.revision,
					plot = record.plot,
					canPurchase = is("canPurchase", player),
					-- Price of the next stage; nil at the highest one.
					cost = priced(port.hideout.cost(port.hideout.STAGES[rankOf(record.hideout.stage) + 1])),
				}
				else nil,
		}
	end

	local function answer(player: any, request: any, ok: boolean, code: string, light: boolean?): any
		local message = MESSAGES[code] or DEFAULT_MESSAGE
		local opId = if type(request) == "table" then request.opId else nil
		if type(opId) ~= "string" or #opId > settlement.MAX_OP_ID_LENGTH then
			opId = nil
		end
		local state = nil
		if not light then
			local viewOk, view = pcall(session.view, player)
			state = if viewOk then view else nil
		end
		return { ok = ok, code = code, message = message, opId = opId, state = state }
	end

	-- Shape and bounds of an untrusted request; returns a clean copy or a refusal code.
	local function parse(request: any): (any?, string?)
		if type(request) ~= "table" or type(request.kind) ~= "string" then
			return nil, "invalid-request"
		end
		if request.kind == "refresh" then
			return { kind = "refresh" }, nil
		end
		if operations[request.kind] == nil then
			return nil, "invalid-request"
		end
		if
			type(request.opId) ~= "string"
			or request.opId == ""
			or #request.opId > settlement.MAX_OP_ID_LENGTH
		then
			return nil, "invalid-op-id"
		end
		if not validInteger(request.expectedRevision, 0, 1e9) then
			return nil, "invalid-revision"
		end
		local clean =
			{ kind = request.kind, opId = request.opId, expectedRevision = request.expectedRevision }
		if request.kind == "purchase" then
			if type(request.toStage) ~= "string" or #request.toStage > 16 then
				return nil, "invalid-stage"
			end
			clean.toStage = request.toStage
		elseif request.kind ~= "upgrade" then
			if type(request.itemId) ~= "string" or #request.itemId > 64 or getItem(request.itemId) == nil then
				return nil, "unknown-item"
			end
			if not validInteger(request.quantity, 1, SettlementSession.MAX_QUANTITY) then
				return nil, "invalid-quantity"
			end
			clean.itemId = request.itemId
			clean.quantity = request.quantity
		end
		return clean, nil
	end

	-- Same request as the one remembered: every parameter the ledgers compare.
	local function sameRequest(entry: any, request: any): boolean
		return entry.kind == request.kind
			and entry.expectedRevision == request.expectedRevision
			and entry.itemId == request.itemId
			and entry.quantity == request.quantity
			and entry.toStage == request.toStage
	end

	-- Client request ids whose outcome was "unverified" (session only), see the header.
	local function rememberUnverified(record: any, request: any)
		local list = record.unverified
		table.insert(list, {
			opId = request.opId,
			kind = request.kind,
			itemId = request.itemId,
			quantity = request.quantity,
			toStage = request.toStage,
			expectedRevision = request.expectedRevision,
		})
		while #list > SettlementSession.MAX_UNVERIFIED do
			table.remove(list, 1)
		end
	end

	local function execute(player: any, record: any, request: any): (boolean, string)
		if not is("isLoaded", player) then
			return false, "not-loaded"
		elseif not is("alive", player) then
			return false, "dead"
		elseif not is("inRange", player) then
			return false, "out-of-range"
		end
		local inventory = readInventory(player)
		if inventory == nil then
			return false, "not-loaded"
		end
		return operations[request.kind](player, record, request, inventory)
	end

	local function run(player: any, record: any, request: any): (boolean, string)
		for _, entry in ipairs(record.unverified) do
			if entry.opId == request.opId then
				-- Never executed again, whatever the chest looks like now.
				return false, if sameRequest(entry, request) then "unverified" else "op-id-reused"
			end
		end
		local ok, code = execute(player, record, request)
		if not ok and code == "unverified" then
			rememberUnverified(record, request)
		end
		return ok, code
	end

	local function maxStack(itemId: string): number
		local def = getItem(itemId)
		local stack = if type(def) == "table" then def.maxStack else nil
		if not validInteger(stack, 1, SettlementSession.MAX_QUANTITY) then
			stack = if type(def) == "table" and def.Type == "Tool" then 1 else SettlementSession.MAX_QUANTITY
		end
		return stack :: number
	end

	-- Moves one item's arrived loot, stack by stack, until it is through or a call moves less. Returns the units of
	-- the complete calls.
	local function moveLoot(player: any, record: any, itemId: string, wanted: number): number
		local total = math.min(wanted, totalsOf(readChest(player))[itemId] or 0)
		local left = total
		while left > 0 and records[player] == record do
			local inventory = readInventory(player)
			if inventory == nil then
				break
			end
			record.lootOps += 1
			local quantity = math.min(left, maxStack(itemId))
			local ok, code = withdraw(player, record, {
				kind = "withdraw",
				opId = "arrival-loot:" .. record.lootOps,
				expectedRevision = record.section.revision,
				itemId = itemId,
				quantity = quantity,
			}, inventory)
			if not ok or code ~= "withdrawn" then
				break
			end
			left -= quantity
		end
		return total - left
	end

	-- Hands out the units that were worn, one by one, and puts each into its empty slot. `rest` loses what was
	-- handed out, or the whole item once it is refused. Returns the units that are worn now.
	local function equipLoot(player: any, record: any, equipped: any, rest: any): { [string]: number }
		local slots: { string } = {}
		for slot in pairs(equipped) do
			table.insert(slots, slot)
		end
		table.sort(slots)
		local done: { [string]: number } = {}
		for _, slot in ipairs(slots) do
			local itemId = equipped[slot]
			local worn = readWorn(player)
			if worn == nil or worn[slot] ~= nil or (rest[itemId] or 0) < 1 then
				continue
			end
			local ok, moved = pcall(moveLoot, player, record, itemId, 1)
			if not ok or moved ~= 1 then
				rest[itemId] = 0
				continue
			end
			rest[itemId] -= 1
			if records[player] ~= record then
				break
			end
			pcall(port.equipArrived, player, slot, itemId)
			local after = readWorn(player)
			if after and after[slot] == itemId then
				done[itemId] = (done[itemId] or 0) + 1
			end
		end
		return done
	end

	local function deliverLoot(player: any, record: any)
		local loot = record.loot
		if loot == nil or record.busy or record.frozen then
			return
		end
		if not (is("lootReady", player) and is("isLoaded", player)) then
			return
		end
		local before = readInventory(player)
		if before == nil or readChest(player) == nil then
			return
		end
		local equipped = record.equipped or {}
		record.loot = nil -- taken first: nothing can deliver it a second time
		record.equipped = nil
		record.busy = true
		local wanted = 0
		for _, count in pairs(loot) do
			wanted += count
		end
		-- The inventory's own order (large first) keeps the grid from fragmenting.
		local ordered, ids = false, nil
		if port.order then
			ordered, ids = pcall(port.order, loot)
		end
		if not ordered or type(ids) ~= "table" then
			ids = {}
			for itemId in pairs(loot) do
				table.insert(ids, itemId)
			end
			table.sort(ids)
		end
		local rest = table.clone(loot)
		local worn = equipLoot(player, record, equipped, rest) -- first: a worn piece frees its cells again
		for _, itemId in ipairs(ids) do
			local ok, err = pcall(moveLoot, player, record, itemId, rest[itemId])
			if not ok then
				warnText("arrived loot stays in the chest: " .. itemId .. ": " .. tostring(err))
			end
		end
		record.busy = false
		local after = readInventory(player) or before
		local moved, wornCount = 0, 0
		for _, itemId in ipairs(ids) do
			local on = worn[itemId] or 0
			wornCount += on
			moved += math.clamp((after[itemId] or 0) - (before[itemId] or 0) + on, 0, loot[itemId])
		end
		if port.notify ~= nil and records[player] == record then
			local text, color = "Your items are in your backpack.", "green"
			if moved == 0 then
				text, color = "Your items are in the settlement chest.", "yellow"
			elseif moved < wanted then
				text, color =
					"Part of your items are in your backpack, the rest is in the settlement chest.", "yellow"
			elseif wornCount == wanted then
				text = "You wear your equipment again."
			end
			pcall(port.notify, player, text, color)
		end
	end

	local function addLoot(record: any, itemId: string, count: number)
		record.loot = record.loot or {}
		record.loot[itemId] = (record.loot[itemId] or 0) + count
	end

	-- Only for units that are waiting as loot; delivery checks the count and the slot again.
	local function addEquipped(record: any, equipped: any)
		for slot, itemId in pairs(equipped) do
			if record.loot and record.loot[itemId] then
				record.equipped = record.equipped or {}
				record.equipped[slot] = itemId
			end
		end
	end

	-- What this version can store of an arriving stash. The rest is reported: no later try could store it.
	local function storable(stash: any): { [string]: number }
		local out: { [string]: number } = {}
		local dropped: { string } = {}
		for itemId, count in pairs(stash) do
			local known, def = pcall(getItem, itemId)
			if known and type(def) == "table" and validInteger(count, 1, 1e9) then
				out[itemId] = count
			elseif count ~= 0 then
				table.insert(dropped, tostring(count) .. "x " .. tostring(itemId))
			end
		end
		if #dropped > 0 then
			table.sort(dropped)
			warnText("import without items this place cannot store, lost: " .. table.concat(dropped, ", "))
		end
		return out
	end

	-- One unit per entry and a size the ledger can check: only such an entry may carry attributes. Anything else would
	-- make the ledger refuse the whole import for ever.
	local function takesAttributes(itemId: string): boolean
		local def = getItem(itemId)
		return type(def) == "table"
			and def.maxStack == 1
			and validInteger(def.width, 1, 1e9)
			and validInteger(def.height, 1, 1e9)
	end

	-- The weapon records of an import as attributes { [itemId] = { attributes } }, in their order. Converted once per
	-- entry, so a retry does not warn again.
	local function convertedUnits(entry: any): { [string]: { any } }
		if entry.units ~= nil then
			return entry.units
		end
		local units: { [string]: { any } } = {}
		local dropped: { string } = {}
		for itemId, list in pairs(entry.extras.weapons) do
			if type(list) ~= "table" or entry.stash[itemId] == nil or not takesAttributes(itemId) then
				continue
			end
			local good, bad = {}, 0
			for _, raw in ipairs(list) do
				local ok, attributes = pcall(port.unitAttributes, itemId, raw)
				if ok and type(attributes) == "table" and next(attributes) ~= nil then
					table.insert(good, attributes)
				else
					bad += 1
				end
			end
			units[itemId] = good
			if bad > 0 then
				table.insert(dropped, bad .. "x " .. itemId)
			end
		end
		if #dropped > 0 then
			table.sort(dropped)
			warnText("import without unusable weapon records: " .. table.concat(dropped, ", "))
		end
		entry.units = units
		return units
	end

	-- Which of them the chest takes now (see the header), or nil without the port function or without records.
	local function importUnits(entry: any, held: { any }): { [string]: { any } }?
		if port.unitAttributes == nil or entry.extras == nil or type(entry.extras.weapons) ~= "table" then
			return nil
		end
		local converted = convertedUnits(entry)
		local room = settlement.MAX_IMPORT_UNITS
		for _, stack in ipairs(held) do
			if stack.attributes ~= nil then
				room -= 1
			end
		end
		local ids: { string } = {}
		for itemId in pairs(converted) do
			table.insert(ids, itemId)
		end
		table.sort(ids)
		local out: { [string]: { any } } = {}
		for _, itemId in ipairs(ids) do
			local list = converted[itemId]
			local n = math.min(#list, entry.stash[itemId], room)
			if n > 0 then
				out[itemId] = table.move(list, #list - n + 1, #list, 1, {})
				room -= n
			end
		end
		return out
	end

	-- Stores one arrived stash in one commit. false = it has to wait, nothing was changed.
	local function storeImport(player: any, record: any, entry: any): boolean
		local held = readChest(player)
		if held == nil then
			return false -- no item record yet
		end
		local base = settlement.withContent(record.section, held)
		local plan = settlement.import(base, entry.stash, entry.id, getItem, importUnits(entry, held))
		local reason = plan.reason
		if plan.ok and not plan.replayed and next(entry.stash) ~= nil then
			local change = settlement.changeOf(base.stash.instances, plan.section.stash.instances)
			local called, _, code = pcall(port.stash.import, player, change)
			local after = readChest(player)
			local now = totalsOf(after)
			local before = totalsOf(held)
			local complete, touched = true, after == nil
			for itemId, count in pairs(entry.stash) do
				local delta = (now[itemId] or 0) - (before[itemId] or 0)
				complete = complete and delta == count
				touched = touched or delta > 0
			end
			if not complete and not touched then
				plan = { ok = false }
				reason = if called then code else "error"
			elseif not complete then
				-- Never by one commit. Trying again could double what is there.
				warnText("import outcome unknown, not repeated: " .. entry.id)
			end
		end
		if not plan.ok then
			if not entry.warned then
				entry.warned = true
				warnText("import waits: " .. tostring(reason))
			end
			return false
		end
		keepSection(record, plan.section)
		record.imported[entry.id] = true
		local extras = entry.extras
		if extras and not plan.replayed then
			if extras.weapons and port.importWeapons and port.unitAttributes == nil then
				local ok, err = pcall(port.importWeapons, player, extras.weapons)
				if not ok then
					warnText("weapon records not imported: " .. tostring(err))
				end
			end
			for itemId, count in pairs(extras.loot or {}) do
				if validInteger(count, 1, 1e9) and count <= (entry.stash[itemId] or 0) then
					addLoot(record, itemId, count)
				end
			end
			addEquipped(record, extras.equipped or {})
		end
		return true
	end

	-- Applies waiting imports once nothing else holds the section.
	local function applyImports(player: any, record: any)
		if record.busy or record.frozen then
			return
		end
		local pending = record.pending
		record.pending = {}
		for _, entry in ipairs(pending) do
			-- The operation list forgets after 32 operations (loot delivery writes one per stack), so ids are kept here.
			if record.imported[entry.id] then
				continue
			end
			-- The stage first: it counts even while the stash below has to wait. The higher stage wins.
			local stage = if entry.extras then entry.extras.stage else nil
			if validStage(stage) and record.hideout ~= nil and rankOf(stage) > rankOf(stageOf(record)) then
				local state = table.clone(record.hideout)
				state.stage = stage
				state.revision += 1
				keepSection(record, stagedSection(record, stage))
				record.hideout = state
			end
			local level = if entry.extras then entry.extras.workbench else nil
			if validLevel(level) and level > record.section.workbenchLevel then
				local section = settlement.normalize(record.section)
				section.workbenchLevel = level
				section.revision += 1
				keepSection(record, section)
			end
			ensurePlot(player, record)
			announce(player, record)
			announceLevel(player, record)
			if not storeImport(player, record, entry) then
				table.insert(record.pending, entry)
			end
		end
	end

	-- Imports that waited, then the loot that came with them (which may queue further imports).
	local function settle(player: any, record: any)
		applyImports(player, record)
		deliverLoot(player, record)
		applyImports(player, record)
	end

	-- One client request: { kind = "deposit" | "withdraw" | "upgrade" | "refresh", opId,
	-- expectedRevision, itemId, quantity }. Never raises.
	function session.handle(player: any, raw: any): any
		local record = records[player]
		if record == nil then
			return answer(player, raw, false, "unavailable", true)
		end
		if record.busy then
			return answer(player, raw, false, "busy", true)
		end
		if record.frozen then
			return answer(player, raw, false, "travelling")
		end
		local clockOk, now = pcall(port.clock)
		if not clockOk or type(now) ~= "number" or now < record.readyAt then
			return answer(player, raw, false, "rate-limited", true)
		end
		record.readyAt = now + SettlementSession.MIN_INTERVAL

		record.busy = true
		local callOk, ok, code = pcall(function(): (boolean, string)
			local request, refusal = parse(raw)
			if request == nil then
				return false, refusal :: string
			elseif request.kind == "refresh" then
				return true, "refreshed"
			end
			return run(player, record, request)
		end)
		record.busy = false
		-- Loot taken by hand is not moved a second time.
		if callOk and ok and record.loot and type(raw) == "table" and raw.kind == "withdraw" then
			local held = record.loot[raw.itemId]
			if held then
				local rest = held - raw.quantity
				record.loot[raw.itemId] = if rest > 0 then rest else nil
				if next(record.loot) == nil then
					record.loot = nil
					record.equipped = nil
				end
			end
		end
		settle(player, record)
		if not callOk then
			warnText("request failed: " .. tostring(ok))
			return answer(player, raw, false, "internal-error")
		end
		return answer(player, raw, ok, code)
	end

	-- A NEW section starts with the live-tuned capacity (optional port.stashCapacity() -> integer, epic #1).
	-- A section that is loaded or imported keeps the capacity it was saved with, and lowering the value
	-- later never evicts anything (existing overflow rules apply). An invalid answer keeps the default.
	local function newSection(): any
		local section = settlement.normalize(nil)
		if port.stashCapacity ~= nil then
			local ok, capacity = pcall(port.stashCapacity)
			if ok and validInteger(capacity, 1, 1000) then
				section.stash.capacity = math.min(capacity, settlement.MAX_STACKS)
			end
		end
		return settlement.withoutContent(section)
	end

	function session.join(player: any)
		if records[player] == nil then
			records[player] = {
				section = newSection(),
				busy = false,
				frozen = false,
				pending = {},
				readyAt = -math.huge,
				imported = {}, -- [id] = true for every applied import
				hadChest = false, -- the item record of the player was seen
				departures = 0,
				travelling = nil, -- the waiting imports that are part of the running departure
				departed = nil, -- the content belongs to another server, but could not be taken out yet
				packed = nil, -- units taken out of the backpack and the slots for the running departure
				packedEquipped = nil, -- [slot] = item id: which of them were worn
				loot = nil, -- arrived or returned units that still have to reach the inventory
				equipped = nil, -- [slot] = item id: which of the loot goes back into a slot
				lootOps = 0,
				hideout = if port.hideout ~= nil then port.hideout.new() else nil,
				plot = nil,
				unverified = {}, -- the last client requests that ended "unverified", never executed again
			}
			announceLevel(player, records[player])
		end
	end

	-- The level of the player's workbench, or nil without a section (callers must refuse then).
	-- The hideout stage of this player ("none", "campfire", "tent", "house"), or nil for a player without a record.
	function session.stage(player: any): string?
		local record = records[player]
		if record == nil then
			return nil
		end
		return stageOf(record)
	end

	function session.workbenchLevel(player: any): number?
		local record = records[player]
		return if record then record.section.workbenchLevel else nil
	end

	-- Everything a departure takes along besides the chest: what the waiting imports hold. Adds their items to `counts`
	-- and answers their weapon records (before the ones of the chest, whose newest belong to the loadout), the higher
	-- stage and the higher workbench level.
	local function packImports(
		record: any,
		counts: { [string]: number },
		weapons: any
	): (any, string?, number?)
		local stage, level = stageOf(record), record.section.workbenchLevel
		local lists: { any } = {}
		local seen: { [string]: boolean } = {}
		for _, entry in ipairs(record.pending) do
			if record.imported[entry.id] or seen[entry.id] then
				continue
			end
			seen[entry.id] = true
			for itemId, count in pairs(entry.stash) do
				counts[itemId] = (counts[itemId] or 0) + count
			end
			local extras = entry.extras or {}
			table.insert(lists, extras.weapons)
			if
				validStage(extras.stage)
				and record.hideout ~= nil
				and rankOf(extras.stage) > rankOf(stage)
			then
				stage = extras.stage
			end
			level = math.max(level, extras.workbench or 1)
		end
		if #lists > 0 then
			table.insert(lists, weapons)
			weapons = {}
			for _, list in ipairs(lists) do
				for itemId, items in pairs(if type(list) == "table" then list else {}) do
					weapons[itemId] = weapons[itemId] or {}
					for _, item in ipairs(if type(items) == "table" then items else {}) do
						table.insert(weapons[itemId], item)
					end
				end
			end
		end
		return weapons, if stage ~= "none" then stage else nil, if validLevel(level) then level else nil
	end

	-- Moves everything carried beyond the starter kit and everything worn into the chest. Returns (packed, nil,
	-- slots of the worn units) or (nil, code); with a code, whatever had already moved is marked for the way back.
	local function pack(player: any, record: any): ({ [string]: number }?, string?, { [string]: string }?)
		local inventory, worn = readInventory(player), readWorn(player)
		if inventory == nil or worn == nil then
			return nil, "not_ready"
		end
		local wanted: { [string]: number } = {}
		local ids: { string } = {}
		for itemId, count in pairs(inventory) do
			local surplus = count - keepOf(itemId)
			if surplus > 0 then
				wanted[itemId] = surplus
				table.insert(ids, itemId)
			end
		end
		if #ids == 0 and next(worn) == nil then
			return {}, nil, {}
		end
		if readChest(player) == nil then
			return nil, "not_ready"
		end
		-- Next to the limit of the ledger the chest first makes room, or the player could never leave.
		local full = contentOf(player, record)
		if #full.stash.instances > settlement.MAX_STACKS - SettlementSession.PACK_STACKS then
			local after = settlement.makeRoom(full, SettlementSession.PACK_STACKS)
			pcall(port.stash.import, player, settlement.changeOf(full.stash.instances, after.stash.instances))
			record.section.revision += 1
		end
		table.sort(ids)
		record.departures += 1
		local moved: { [string]: number } = {}
		local short, code = false, "not_removed"
		for index, itemId in ipairs(ids) do
			local n = wanted[itemId]
			local base = contentOf(player, record)
			-- No capacity, cap or grid check: a departure always finds room.
			local plan = settlement.deposit(inventory, base, {
				opId = "departure:" .. record.departures .. ":" .. index,
				expectedRevision = base.revision,
				itemId = itemId,
				quantity = n,
			}, getItem, { securedItems = { [itemId] = true }, credit = true })
			if not plan.ok then
				warnText("departure refused, the chest cannot take the backpack: " .. tostring(plan.reason))
				short, code = true, "invalid"
				break
			end
			local outcome = move("deposit", 1, player, itemId, n, base, plan.section)
			if outcome ~= "done" then
				if outcome == "unknown" then
					warnText("packing outcome unknown, not credited: " .. n .. "x " .. itemId)
				end
				short = true
				break
			end
			keepSection(record, plan.section)
			moved[itemId] = n
		end
		local slots: { [string]: string } = {}
		if not short and next(worn) then
			pcall(port.detachWorn, player)
			record.section.revision += 1
			local left = readWorn(player)
			if left == nil then
				warnText("packing outcome of the worn equipment unknown, not credited")
				short = true
			else
				for slot, itemId in pairs(worn) do
					if left[slot] == nil then
						moved[itemId] = (moved[itemId] or 0) + 1
						slots[slot] = itemId
					else
						short = true
					end
				end
			end
		end
		if short then
			for itemId, n in pairs(moved) do
				addLoot(record, itemId, n)
			end
			addEquipped(record, slots)
			return nil, code
		end
		return moved, nil, slots
	end

	-- Copy of the content for a departure plus { loadout, weapons, equipped }, or (nil, code). Nothing can change the
	-- content until release.
	function session.freeze(player: any): ({ [string]: number }?, string?, any)
		local record = records[player]
		if record == nil then
			return nil, "not_ready"
		elseif record.busy then
			return nil, "busy"
		elseif record.frozen then
			return nil, "travelling"
		end
		record.busy = true
		local ok, packed, code, slots = pcall(pack, player, record)
		record.busy = false
		if not ok or packed == nil then
			if not ok then
				warnText("departure refused: " .. tostring(packed))
			end
			settle(player, record)
			return nil, if ok then code else "not_ready"
		end
		local entries = readChest(player)
		if entries == nil and record.hadChest then
			return nil, "not_ready" -- the item record is gone: the player is leaving
		end
		record.frozen = true
		record.packed = packed
		record.packedEquipped = slots
		record.travelling = table.clone(record.pending)
		local exported = nil
		if port.exportWeapons then
			local called, value = pcall(port.exportWeapons, player)
			exported = if called then value else nil
		end
		local items = totalsOf(entries)
		local weapons, stage, workbench = packImports(record, items, exported)
		return items,
			nil,
			{
				loadout = if next(packed :: any) then table.clone(packed :: any) else nil,
				weapons = weapons,
				equipped = if next(slots :: any) then table.clone(slots :: any) else nil,
				stage = stage,
				workbench = workbench,
			}
	end

	-- true = the chest is empty, or there is no item record any more.
	local function emptyChest(player: any): boolean
		local held = readChest(player)
		if held == nil or #held == 0 then
			return true
		end
		pcall(port.stash.clear, player)
		held = readChest(player)
		return held == nil or #held == 0
	end

	function session.release(player: any, travelled: boolean)
		local record = records[player]
		if record == nil or not record.frozen then
			return
		end
		if travelled or record.departed then
			-- Gone with the copy, whatever happens to the chest.
			for _, entry in ipairs(record.travelling or {}) do
				record.imported[entry.id] = true
			end
			local waiting = {}
			for _, entry in ipairs(record.pending) do
				if not record.imported[entry.id] then
					table.insert(waiting, entry)
				end
			end
			record.pending = waiting
			record.travelling = nil
			record.loot = nil
			record.equipped = nil
			record.departed = true
			if not emptyChest(player) then
				warnText("the chest could not be emptied after a departure; it stays locked")
				return
			end
			record.departed = nil
			record.section.revision += 1
			if port.clearWeapons then
				pcall(port.clearWeapons, player)
			end
		else
			for itemId, count in pairs(record.packed or {}) do
				addLoot(record, itemId, count)
			end
			addEquipped(record, record.packedEquipped or {})
		end
		record.travelling = nil
		record.packed = nil
		record.packedEquipped = nil
		record.frozen = false
		settle(player, record)
	end

	-- true = stored now or queued (see the header, waiting imports).
	function session.import(player: any, stash: { [string]: number }, id: string, extras: any): boolean
		local record = records[player]
		if record == nil then
			return false
		end
		table.insert(record.pending, {
			stash = storable(stash),
			id = id,
			extras = if extras
				then {
					loot = if extras.loot then table.clone(extras.loot) else nil,
					weapons = extras.weapons,
					equipped = if extras.equipped then table.clone(extras.equipped) else nil,
					stage = if validStage(extras.stage) then extras.stage else nil,
					workbench = if validLevel(extras.workbench) then extras.workbench else nil,
				}
				else nil,
		})
		settle(player, record)
		return true
	end

	-- One synchronous read of everything the test save keeps, or nil while the state is moving (operation, freeze,
	-- waiting import), unreadable, or while the import `importedId` (optional) has not arrived. Changes nothing.
	function session.testSnapshot(player: any, importedId: string?): any?
		local record = records[player]
		if record == nil or record.busy or record.frozen or #record.pending > 0 then
			return nil
		elseif importedId ~= nil and not record.imported[importedId] then
			return nil
		end
		local carried, worn, entries = readInventory(player), readWorn(player), readChest(player)
		if carried == nil or worn == nil or entries == nil then
			return nil
		end
		worn = table.clone(worn)
		local chest = totalsOf(entries)
		-- Pieces still waiting in the chest for the starter kit count as worn, or a save before it would undress them.
		local waiting = table.clone(record.loot or {})
		for slot, itemId in pairs(record.equipped or {}) do
			if worn[slot] == nil and (waiting[itemId] or 0) >= 1 and (chest[itemId] or 0) >= 1 then
				waiting[itemId] -= 1
				chest[itemId] = if chest[itemId] > 1 then chest[itemId] - 1 else nil
				worn[slot] = itemId
			end
		end
		return {
			carried = carried,
			worn = worn,
			chest = chest,
			stage = stageOf(record),
			workbench = record.section.workbenchLevel,
		}
	end

	-- Call when the inventory was loaded or the starter kit applied. Imports that waited for it are stored first.
	function session.deliverLoot(player: any)
		local record = records[player]
		if record then
			settle(player, record)
		end
	end

	-- Call once the plot positions are known: players with a stage but no plot (imports that arrived earlier) get a
	-- plot and the change is announced. A player without a stage or with a plot stays as it is.
	function session.refreshPlots()
		for player, record in pairs(records) do
			if not record.busy and stageOf(record) ~= "none" then
				ensurePlot(player, record)
				announce(player, record)
			end
		end
	end

	function session.leave(player: any)
		local record = records[player]
		if record ~= nil and port.changed ~= nil and record.announced ~= nil then
			-- The removal comes before the plot can be handed to anybody else.
			local last = record.announced
			record.announced = nil
			if last.stage ~= "none" or last.plot ~= nil then
				pcall(port.changed, player, "none", nil)
			end
		end
		if record ~= nil and port.plots ~= nil then
			pcall(port.plots.release, plotKey(player))
		end
		records[player] = nil
	end

	return session
end

return SettlementSession
