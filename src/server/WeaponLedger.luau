--!strict
--[[
	Weapon and shield condition on the owned entries themselves (ADR 0027 slice 4b-2, step 5a): reads, swing, wear and
	repair. UNWIRED: nothing in the game loads this module, WeaponInstances still owns the live condition.

	It holds no item state. Rarity, roll and durability are the attributes of an entry of the player's record; a view is
	built from them on every read and written back as one batch. Pure and server-only: no requires, no Roblox globals,
	no yields. All access is injected:
	  api                               the result of WeaponInstances.new
	  itemRules                         ItemRules
	  rows                              the weapon and shield rows (a row without `damage` is a shield)
	  getDef(itemId)                    the ItemData definition
	  lowDurability                     WeaponInstances.LOW_DURABILITY
	  slotOrder                         the slot ids in order, for a read without a stack id
	  record(player) -> record?         the current frozen record, nil when the player has none
	  userId(player) -> number
	  plan(player, request) -> (planned?, code?)    planAttributes of the inventory gate
	  commit(player, planned) -> (boolean, code?)   the commit of the owner of the slots, never that of the gate itself.
	                                    False or a raise must mean that nothing was changed
	  shieldWorn(player, notice?, record) (optional)    a block wore this shield; notice = "low" | "broken"
	  warn(text) (optional)

	Views. A view has the shape of a WeaponInstances record and is a fresh copy: changing it changes nothing. Its uid is
	only there to pass the validation (every unit of an item has the same one) and is NEVER an identity; that is the
	instance id of the entry, which is kept beside the view. Attributes of an older catalog are normalized for the view;
	the next wear or repair stores them that way. An entry without usable attributes has no record, which is no error.

	"Held" is carried or worn, never the chest.

	Difference to the live store: a swing remembers the instance id. A melee hit that lands after its sword was dropped
	and taken up again no longer wears it, because the sword that comes back is a new entry with a new id. A sword that
	was only put on, taken off or laid into the chest keeps its id and still wears.

	KNOWN CUTOVER BLOCKER, a thrown spear does not wear here. SurvivorCore Combat.luau commits the throw (~1304) before
	landHit (~1328), so the spear has left the inventory when wearHit runs and finds no entry; the live store wears the
	bag's record. Before the cutover parts B/C must wear the bag's record after `depart` has taken it, exactly once, and
	still tell the low/broken notice.

	Every change is all or nothing: a refused or raising plan or commit changes nothing, tells no notice and never
	raises. It is warned once per player, action and code until releasePlayer.
]]

type Unit = { instanceId: string, entry: any, view: any }

local WeaponLedger = {}

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isHeld(entry: any): boolean
	return entry.location == "carried" or entry.location == "equipped"
end

function WeaponLedger.new(deps: any): any
	local api, itemRules = deps.api, deps.itemRules
	local rowById: { [string]: any } = {}
	for _, row in ipairs(deps.rows) do
		rowById[row.id] = row
	end

	local store: any = {}
	local swung: { [any]: { itemId: string, instanceId: string } } = {}
	local warned: { [any]: { [string]: boolean } } = {}

	local function entriesOf(player: any): { any }
		local record = deps.record(player)
		return if record ~= nil then record.entries else {}
	end

	local function isShield(itemId: string): boolean
		return rowById[itemId].damage == nil
	end

	local function viewOf(player: any, entry: any): any
		if rowById[entry.itemId] == nil or entry.attributes == nil then
			return nil
		end
		local def = deps.getDef(entry.itemId)
		local attributes = api.normalize(entry.itemId, entry.attributes, def)
		if attributes == nil then
			return nil
		end
		local uid = string.format("wi-%.0f-%s-1", deps.userId(player), entry.itemId)
		return (api.fromAttributes(entry.itemId, attributes, def, uid))
	end

	-- The held units with a record, by ascending instance id; of one item when itemId is given.
	local function heldUnits(player: any, itemId: string?): { Unit }
		local units: { Unit } = {}
		for _, entry in ipairs(entriesOf(player)) do
			if isHeld(entry) and (itemId == nil or entry.itemId == itemId) then
				local view = viewOf(player, entry)
				if view ~= nil then
					table.insert(units, { instanceId = entry.instanceId, entry = entry, view = view })
				end
			end
		end
		table.sort(units, function(a, b)
			return a.instanceId < b.instanceId
		end)
		return units
	end

	-- The best of units in ascending id order: the first of equals wins, so the lower id does.
	local function bestUnit(units: { Unit }): Unit?
		local views = {}
		for _, unit in ipairs(units) do
			table.insert(views, unit.view)
		end
		local best = api.best(views)
		for _, unit in ipairs(units) do
			if unit.view == best then
				return unit
			end
		end
		return nil
	end

	local function complain(player: any, action: string, code: any, detail: any)
		local seen = warned[player]
		if seen == nil then
			seen = {}
			warned[player] = seen
		end
		local key = action .. " " .. tostring(code)
		if not seen[key] then
			seen[key] = true
			if deps.warn then
				deps.warn(string.format("[weapon-ledger] %s refused: %s", key, tostring(detail or code)))
			end
		end
	end

	-- Writes the view back to its entry, with the removal in the same batch. True, or false and a code.
	local function write(
		player: any,
		action: string,
		instanceId: string,
		view: any,
		remove: any
	): (boolean, any)
		local attributes, code, detail = api.toAttributes(view, deps.getDef(view.itemId))
		if attributes == nil then
			complain(player, action, code, detail)
			return false, code
		end
		local request = { set = { { instanceId = instanceId, attributes = attributes } }, remove = remove }
		local ran, planned, planCode = pcall(deps.plan, player, request)
		if not ran then
			complain(player, action, "plan-raised", planned)
			return false, "plan-raised"
		elseif planned == nil then
			-- Without a kit there is nothing wrong with the batch: the caller answers that.
			if remove == nil or planCode ~= "insufficient" then
				complain(player, action, planCode, nil)
			end
			return false, planCode
		end
		local committed, ok, commitCode = pcall(deps.commit, player, planned)
		if not committed then
			complain(player, action, "commit-raised", ok)
			return false, "commit-raised"
		elseif ok ~= true then
			complain(player, action, commitCode, nil)
			return false, commitCode
		end
		return true, nil
	end

	-- Wears one entry. Returns whether it was worn, the threshold that was just crossed and the new view.
	local function wear(player: any, entry: any, amount: number): (boolean, string?, any)
		local view = viewOf(player, entry)
		if view == nil then
			return false, nil, nil
		end
		local before = view.condition.durability
		local condition = itemRules.applyWear(view.condition, amount)
		if condition.durability == before then
			return false, nil, nil -- already broken: nothing to write
		end
		view.condition = condition
		if not write(player, "wear", entry.instanceId, view, nil) then
			return false, nil, nil
		end
		local after, low = condition.durability, condition.maxDurability * deps.lowDurability
		if after == 0 then
			return true, "broken", view
		elseif after <= low and before > low then
			return true, "low", view
		end
		return true, nil, view
	end

	-- What the owner sees of a record: plain values without uid and roll.
	local function payloadOf(view: any): any
		local resolved = api.resolve(view, deps.getDef(view.itemId))
		return {
			rarity = view.rarity,
			durability = view.condition.durability,
			maxDurability = view.condition.maxDurability,
			broken = itemRules.isBroken(view.condition),
			damage = if resolved then resolved.damage else 0,
		}
	end

	-- The held records of an item by ascending instance id, empty when there are none.
	function store.recordsFor(player: any, itemId: string): { any }
		local records = {}
		for _, unit in ipairs(heldUnits(player, itemId)) do
			table.insert(records, unit.view)
		end
		return records
	end

	function store.bestFor(player: any, itemId: string): any
		return api.best(store.recordsFor(player, itemId))
	end

	-- { [itemId] = payloads }, best first, equals by the lower instance id. A unit without a record is missing.
	function store.conditionsFor(player: any): { [string]: { any } }
		local byItem: { [string]: { Unit } } = {}
		for _, unit in ipairs(heldUnits(player, nil)) do
			local list = byItem[unit.entry.itemId] or {}
			byItem[unit.entry.itemId] = list
			table.insert(list, unit)
		end
		local out: { [string]: { any } } = {}
		for itemId, units in pairs(byItem) do
			-- api.best answers the first of equals, so asking in both orders tells "better" from "equal".
			table.sort(units, function(a, b)
				if a == b then
					return false -- the sort may compare the pivot with itself
				end
				if api.best({ b.view, a.view }) == a.view then
					return true
				end
				return api.best({ a.view, b.view }) == a.view and a.instanceId < b.instanceId
			end)
			local list = {}
			for _, unit in ipairs(units) do
				table.insert(list, payloadOf(unit.view))
			end
			out[itemId] = list
		end
		return out
	end

	-- { [instanceId] = payload } of everything carried and worn. A unit without a record is missing.
	function store.stacksFor(player: any): { [string]: any }
		local out: { [string]: any } = {}
		for _, unit in ipairs(heldUnits(player, nil)) do
			out[unit.instanceId] = payloadOf(unit.view)
		end
		return out
	end

	local function activeUnit(player: any, itemId: string, stackId: string?): Unit?
		local worn: any = nil
		local bySlot: { [string]: any } = {}
		for _, entry in ipairs(entriesOf(player)) do
			if entry.location == "equipped" and entry.itemId == itemId then
				bySlot[entry.slot] = entry
				if entry.instanceId == stackId then
					worn = entry
				end
			end
		end
		if stackId == nil then
			for _, slot in ipairs(deps.slotOrder) do
				if bySlot[slot] ~= nil then
					worn = bySlot[slot]
					break
				end
			end
			if worn == nil then
				return bestUnit(heldUnits(player, itemId))
			end
		end
		local view = if worn ~= nil then viewOf(player, worn) else nil
		return if view ~= nil then { instanceId = worn.instanceId, entry = worn, view = view } else nil
	end

	-- The record in use when itemId is in the hand: that of the worn piece stackId. Without a stackId (displays) that of
	-- the first worn one, else the best held one. Nil for a piece without a record or one that is not worn: it never
	-- borrows another record.
	function store.activeFor(player: any, itemId: string, stackId: string?): any
		local unit = activeUnit(player, itemId, stackId)
		return if unit ~= nil then unit.view else nil
	end

	-- The record a melee swing or a throw uses. Its instance id is remembered, so that a melee wear lands on the same
	-- weapon. This does NOT hold for a real throw: the vendor commits the throw (Combat.luau ~1304, the spear leaves the
	-- inventory) before landHit (~1328), so by then no entry has that id and wearHit wears nothing (known gap, see the
	-- header).
	function store.swing(player: any, itemId: string, stackId: string?): any
		local unit = activeUnit(player, itemId, stackId)
		swung[player] = if unit ~= nil then { itemId = itemId, instanceId = unit.instanceId } else nil
		return if unit ~= nil then unit.view else nil
	end

	-- The vendor "combat:hit" context. Returns ("low" | "broken", record) when a threshold was just crossed.
	function store.wearHit(ctx: any): (string?, any)
		local swing = if type(ctx) == "table" and ctx.attacker ~= nil then swung[ctx.attacker] else nil
		if
			swing == nil
			or (ctx.source ~= "melee" and ctx.source ~= "throw")
			or ctx.weapon ~= swing.itemId
			or not (isFinite(ctx.damage) and ctx.damage > 0)
		then
			return nil, nil
		end
		local player = ctx.attacker
		if ctx.source == "throw" then
			swung[player] = nil -- one throw, one hit: the spear is out of the hand
		end
		for _, entry in ipairs(entriesOf(player)) do
			-- Any location: a sword that was laid into the chest after the swing is still the one that hit.
			if entry.instanceId == swing.instanceId and entry.itemId == swing.itemId then
				local _, notice, view = wear(player, entry, itemRules.WEAR.hit)
				return notice, if notice then view else nil
			end
		end
		return nil, nil
	end

	-- One successful block with the worn shield stackId. A carried shield, or one without a record, does not wear.
	function store.wearBlock(player: any, itemId: string, stackId: string): string?
		for _, entry in ipairs(entriesOf(player)) do
			if entry.instanceId == stackId and entry.itemId == itemId and entry.location == "equipped" then
				local worn, notice, view = wear(player, entry, itemRules.WEAR.blocked)
				if worn and deps.shieldWorn then
					pcall(deps.shieldWorn, player, notice, view)
				end
				return notice
			end
		end
		return nil
	end

	-- What a repair kit works on: the damaged unit with the lowest share of its durability among all held weapons and the
	-- WORN shields. Equal shares: weapon before shield, then itemId, then the lower instance id.
	local function repairTarget(player: any): Unit?
		local function precedes(a: Unit, b: Unit): boolean
			local x, y = a.view.condition, b.view.condition
			local left, right = x.durability * y.maxDurability, y.durability * x.maxDurability
			if left ~= right then
				return left < right
			end
			local idA, idB = a.entry.itemId, b.entry.itemId
			if isShield(idA) ~= isShield(idB) then
				return isShield(idB)
			elseif idA ~= idB then
				return idA < idB
			end
			return a.instanceId < b.instanceId
		end
		local target: Unit? = nil
		for _, unit in ipairs(heldUnits(player, nil)) do
			local condition = unit.view.condition
			if
				condition.durability < condition.maxDurability
				and (unit.entry.location == "equipped" or not isShield(unit.entry.itemId))
				and (target == nil or precedes(unit, target))
			then
				target = unit
			end
		end
		return target
	end

	-- One repair kit: the kit leaves and the durability rises in one batch, or nothing changes. Returns the record and the
	-- restored durability, or nil plus "nothing" (nothing damaged), "not-consumed" (no kit), a rule code or "failed".
	function store.repair(player: any, kitItemId: string): (any, any)
		local unit = repairTarget(player)
		if unit == nil then
			return nil, "nothing"
		end
		local view = unit.view
		local before = view.condition
		local baseValue = rowById[view.itemId].baseValue
		local quote, quoteCode = itemRules.repairQuote(before, "kit", baseValue)
		if quote == nil then
			return nil, quoteCode
		end
		local op = { id = string.format("repair-%.0f", before.rev), rev = before.rev }
		local repaired, ok, code, effect = itemRules.applyRepair(before, quote, baseValue, op)
		if not ok or code == "replayed" or effect == nil or effect.kits ~= 1 then
			return nil, code or "failed"
		end
		-- The operation list has no place in the attributes; the view shows what is stored.
		repaired.ops = {}
		view.condition = repaired
		local written, why = write(player, "repair", unit.instanceId, view, { itemId = kitItemId, n = 1 })
		if not written then
			return nil, if why == "insufficient" then "not-consumed" else "failed"
		end
		return view, effect.restored
	end

	-- Whether this held unit is broken; false without a durability. Cheap: asked every tick while blocking.
	function store.isStackBroken(player: any, itemId: string, stackId: string): boolean
		for _, entry in ipairs(entriesOf(player)) do
			if entry.instanceId == stackId then
				local attributes = entry.attributes
				local durability = if type(attributes) == "table" then attributes.durability else nil
				return entry.itemId == itemId
					and isHeld(entry)
					and type(durability) == "number"
					and durability <= 0
			end
		end
		return false
	end

	function store.releasePlayer(player: any)
		swung[player] = nil
		warned[player] = nil
	end

	return store
end

return WeaponLedger
