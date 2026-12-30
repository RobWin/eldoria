--!strict
--[[
	Weapon and shield condition on the owned entries themselves (ADR 0027 slice 4b-2): reads, swing, wear and repair
	(step 5a), new rolls and the records of units that left the inventory (step 5b-1), wear of a thrown spear (step 5b-2),
	chest, travel and the pickup of a ground bag (step 5c-1).
	UNWIRED: nothing in the game loads this module, WeaponInstances still owns the live condition.

	It holds no state of OWNED items: rarity, roll and durability are the attributes of an entry of the player's record; a
	view is built from them on every read and written back as one batch. What it does hold, for this session only, are the
	pools of units that are no longer owned, the records of thrown spears in ground bags and the running number of the
	rolls (see "Pools" and "Throws"). Pure and server-only: no requires, no Roblox globals, no yields. All access is
	injected:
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
	  salt                              integer, the secret of the rolls
	  limits = { records, loose, shields, imports }    records: weapons with attributes that may be held before a new
	                                    roll is refused; loose: weapons in loose; imports: weapons in chest and custody
	                                    up to which importStash adds; shields: the same three limits for shields.
	                                    At the cutover 64/64/32/128, as in WeaponInstances
	  announce(player, view) (optional)       a unit was rolled new, came out of the chest or custody, or was adopted
	                                    from a ground bag. Not for one that comes back from loose
	  bindingsChanged(player) (optional)      a commit gave attributes to a unit or took a unit with them away

	Views. A view has the shape of a WeaponInstances record and is a fresh copy: changing it changes nothing. Its uid is
	only there to pass the validation (every unit of an item has the same one) and is NEVER an identity; that is the
	instance id of the entry, which is kept beside the view. Attributes of an older catalog are normalized for the view;
	the next wear or repair stores them that way. An entry without usable attributes has no record, which is no error.

	"Held" is carried or worn, never the chest.

	Difference to the live store: a swing remembers the instance id. A melee hit that lands after its sword was dropped
	and taken up again no longer wears it, because the sword that comes back is a new entry with a new id. A sword that
	was only put on, taken off or laid into the chest keeps its id and still wears.

	Throws. SurvivorCore Combat.luau commits the throw (~1304) before landHit (~1328), so the spear has left the inventory
	when wearHit runs. Its record is then in loose, or takeThrown has moved it to `bagged` under a handle for the ground
	bag. The hit wears it there, once: the entry if it still exists, else the bagged record, else the loose one with the
	thrown instance id. A melee hit never wears a record outside of the inventory.
	  * The handle is a frozen { itemId }, all that GroundBagService reads. `bagged` is weak-keyed: a record ends with the
	    last holder of its handle (the bag or the throw). releasePlayer and resetOutside leave it alone, the bag may
	    outlive the thrower.
	  * A thrower who left before the hit wears nothing, as in the live store.
	  * Difference to the live store: a record that was claimed between the throw and the hit is not worn. It belongs to a
	    new entry with a new id; the live store would still wear it.
	  * adopt runs the grant of a pickup. The ground bag service puts the SAME handle back on a refused pickup, so the
	    bagged record stays with the handle until a commit takes it. It also ends when the unit arrived without it or the
	    grant raised: a possible loss (warned), never a second holder. With the record go all throws that point at the
	    handle, of any player.

	Chest and travel. A unit in the chest of the settlement is an entry of the ledger and keeps its id and attributes; the
	stash of a run is outside of it, its records are in custody. The same functions serve both:
	  * stashRemoval, stashGrant and adopt run the caller's commit inside a context, as found does. The innermost context
	    counts, and a plan keeps the one in which it was made. An item without a row opens none.
	  * A unit that keeps its id does not depart, so a deposit into the chest puts nothing into custody.
	  * unstash keeps the order: the oldest of the moved records comes first in loose. The live store reverses them.
	  * The travel format is { rarity, damageRoll, durability }: the enchantment is dropped and rev starts at 0 again.
	    exportStash joins chest and custody; at the cutover, check that no realm exports a chest it does not mean to.
	  * An imported record has no former id (from = ""): no swing and no releaseWorn ever finds it.
	  * Whoever puts an older record of the player back into the ledger (restore) goes past the hook. He must call
	    resetOutside and discard the ground bags made since that snapshot, or a unit has two holders.

	Every change is all or nothing: a refused or raising plan or commit changes nothing, tells no notice and never
	raises. It is warned once per player, action and code until releasePlayer.

	Pools. `open` is the `instances` hook of the inventory gate (its contract: the header there, "Unit attributes"). A unit
	with attributes that leaves the record goes to the tail of `loose`, so a drop that is taken up again keeps its roll
	and wear; `custody` holds units that went to a stash outside of the record. Both are oldest first. A draft works
	on its own lists and only settle publishes them; published tables are never edited, which is how check finds a draft
	that is out of date. The serials survive releasePlayer, so no number is rolled twice.
	  * A claim takes the newest loose record of the item, else it rolls. Inside `found` it always rolls. For the item of
	    the context, stashGrant puts the newest records of custody first (at most n) and adopt the one of the bag. The cap
	    refuses only a new roll: the unit then arrives without attributes.
	  * A damaged record is dropped and rolled new. When only the definition is unusable (missing, or without a usable
	    Damage), the record stays where it is, nothing is rolled and the unit arrives without attributes.
	  * The cap ignores weapons in the chest, unlike the live store, whose cap counts its stash too (WeaponInstances
	    ensureForOwned, ~886).
	  * releaseWorn runs after the pieces went through loose. When loose is full, worn pieces on their way to custody can
	    therefore push out the oldest loose records.
	  * A withdrawal from the chest that mixes units with and without attributes can exceed the cap: units that bring
	    their attributes along are never shown to the hook, so a claim of the same plan cannot count them.
]]

type Unit = { instanceId: string, entry: any, view: any }
-- A unit that left the record; `from` is the instance id it had there.
type Loose = { from: string, itemId: string, attributes: any }
type Pools = { loose: { Loose }, custody: { Loose } }

local WeaponLedger = {}

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isInt(n: any): boolean
	return isFinite(n) and n % 1 == 0
end

local function copyOf(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, child in pairs(value) do
		copy[key] = copyOf(child)
	end
	return copy
end

local function isHeld(entry: any): boolean
	return entry.location == "carried" or entry.location == "equipped"
end

function WeaponLedger.new(deps: any): any
	local api, itemRules = deps.api, deps.itemRules
	local limits = deps.limits
	assert(isInt(deps.salt), "WeaponLedger: the salt must be an integer")
	assert(type(limits) == "table", "WeaponLedger: limits are missing")
	for _, name in ipairs({ "records", "loose", "shields", "imports" }) do
		assert(isInt(limits[name]) and limits[name] >= 0, "WeaponLedger: bad limit " .. name)
	end
	local rules = api.attributeRules()
	local rowById: { [string]: any } = {}
	for _, row in ipairs(deps.rows) do
		rowById[row.id] = row
	end

	local store: any = {}
	local swung: { [any]: { itemId: string, instanceId: string, handle: any } } = {}
	local bagged: { [any]: Loose } = setmetatable({}, { __mode = "k" }) :: any -- by the handle of takeThrown
	local warned: { [any]: { [string]: boolean } } = {}
	local pools: { [any]: Pools } = {} -- nil = empty; replaced, never edited
	local serials: { [number]: number } = {} -- per user; kept over a leave
	-- Set while a wrapped grant or removal runs, nil = the default order: { kind = "found" }, { kind = "removal", itemId },
	-- { kind = "stash", itemId, left } or { kind = "adopt", itemId, handle, used }.
	local context: { [any]: any } = {}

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

	-- Tells the owner about a unit that is new for him. Never raises.
	local function announce(player: any, unit: any)
		if deps.announce then
			pcall(function()
				local view = viewOf(player, unit)
				if view ~= nil then
					deps.announce(player, view)
				end
			end)
		end
	end

	-- Runs `run` with this context (nil = the default order) and puts the one before back. Returns its results, passes
	-- its error on.
	local function withContext(player: any, inner: any, run: () -> ...any): ...any
		local before = context[player]
		context[player] = inner
		local results = table.pack(pcall(run))
		context[player] = before
		if not results[1] then
			error(results[2], 0)
		end
		return table.unpack(results, 2, results.n)
	end

	-- The record of a ground bag is gone, and with it every throw that could still wear it.
	local function dropBagged(handle: any)
		bagged[handle] = nil
		for other, throw in pairs(swung) do
			if throw.handle == handle then
				swung[other] = nil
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

	-- The attributes of a view if the entries take them, or nil plus a code and a detail.
	local function checkedAttributes(view: any, def: any): (any, any, any)
		local attributes, code, detail = api.toAttributes(view, def)
		if attributes == nil then
			return nil, code, detail
		end
		local fits, why = rules[view.itemId](attributes)
		if not fits then
			return nil, "invalid-attributes", why
		end
		return attributes, nil, nil
	end

	-- Wears the view itself. False when it was already broken; else true and the threshold that was just crossed.
	local function wearView(view: any, amount: number): (boolean, string?)
		local before = view.condition.durability
		local condition = itemRules.applyWear(view.condition, amount)
		local after, low = condition.durability, condition.maxDurability * deps.lowDurability
		if after == before then
			return false, nil
		end
		view.condition = condition
		if after == 0 then
			return true, "broken"
		elseif after <= low and before > low then
			return true, "low"
		end
		return true, nil
	end

	-- Wears one entry. Returns whether it was worn, the threshold that was just crossed and the new view.
	local function wear(player: any, entry: any, amount: number): (boolean, string?, any)
		local view = viewOf(player, entry)
		if view == nil then
			return false, nil, nil
		end
		local changed, notice = wearView(view, amount)
		-- Already broken: nothing to write.
		if not changed or not write(player, "wear", entry.instanceId, view, nil) then
			return false, nil, nil
		end
		return true, notice, view
	end

	-- One hit with a unit outside of the record: the record that replaces it (the old one is never edited), the threshold
	-- that was just crossed and the new view. Nil when nothing changes.
	local function wornOutside(player: any, record: Loose): (Loose?, string?, any)
		local view = viewOf(player, record)
		if view == nil then
			return nil, nil, nil
		end
		local changed, notice = wearView(view, itemRules.WEAR.hit)
		if not changed then
			return nil, nil, nil
		end
		local attributes, code, detail = checkedAttributes(view, deps.getDef(record.itemId))
		if attributes == nil then
			complain(player, "wear", code, detail)
			return nil, nil, nil
		end
		return { from = record.from, itemId = record.itemId, attributes = attributes }, notice, view
	end

	-- The place in loose of the unit that the last swing or throw used.
	local function looseIndex(player: any, swing: any): number?
		local now = pools[player]
		if now ~= nil then
			for index, record in ipairs(now.loose) do
				if record.from == swing.instanceId and record.itemId == swing.itemId then
					return index
				end
			end
		end
		return nil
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

	-- The record a melee swing or a throw uses. Its instance id is remembered, so that the wear lands on the same weapon;
	-- a thrown one has left the inventory by then (see "Throws").
	function store.swing(player: any, itemId: string, stackId: string?): any
		local unit = activeUnit(player, itemId, stackId)
		swung[player] = if unit ~= nil
			then { itemId = itemId, instanceId = unit.instanceId, handle = nil }
			else nil
		return if unit ~= nil then unit.view else nil
	end

	-- The record of the last throw, after its spear became a ground bag: it leaves loose and belongs to the returned handle.
	-- Nil when the spear had none (cap) or somebody has it already. The hit that follows still wears it.
	function store.takeThrown(player: any): any
		local throw = swung[player]
		local at = if throw ~= nil then looseIndex(player, throw) else nil
		if at == nil then
			return nil
		end
		local now = pools[player]
		local loose = table.clone(now.loose)
		local record = table.remove(loose, at) :: Loose
		local handle = table.freeze({ itemId = record.itemId })
		bagged[handle] = record
		throw.handle = handle
		pools[player] = { loose = loose, custody = now.custody }
		return handle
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
		if ctx.source ~= "throw" then
			return nil, nil
		end
		local handle = swing.handle
		local inBag = if handle ~= nil then bagged[handle] else nil
		if inBag ~= nil then
			local worn, notice, view = wornOutside(player, inBag)
			if worn ~= nil then
				bagged[handle] = worn
			end
			return notice, if notice then view else nil
		end
		local at = looseIndex(player, swing)
		if at ~= nil then
			local now = pools[player]
			local worn, notice, view = wornOutside(player, now.loose[at])
			if worn ~= nil then
				local loose = table.clone(now.loose)
				loose[at] = worn
				pools[player] = { loose = loose, custody = now.custody }
			end
			return notice, if notice then view else nil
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

	-- A copy of list with record at its tail. Beyond the limit of its class (weapon or shield) the oldest one leaves.
	local function withLoose(list: { Loose }, record: Loose): { Loose }
		local out = table.clone(list)
		table.insert(out, record)
		local shields = isShield(record.itemId)
		local n, oldest = 0, nil
		for index, other in ipairs(out) do
			if isShield(other.itemId) == shields then
				n += 1
				oldest = oldest or index
			end
		end
		if oldest and n > (if shields then limits.shields else limits.loose) then
			table.remove(out, oldest)
		end
		return out
	end

	-- Why the definition, not the record, keeps a loose record from being used; nil when it does not. normalize also says
	-- "invalid-damage" when its result breaks the rule of the row; only without a damage range does deriveRecord say it.
	local function definitionProblem(record: Loose, def: any, userId: number): string?
		local _, code = api.normalize(record.itemId, record.attributes, def)
		if code == "unknown-definition" then
			return code
		elseif code == "invalid-damage" then
			local _, why = api.deriveRecord(rowById[record.itemId], def, deps.salt, userId, 1)
			return if why == "invalid-damage" then code else nil
		end
		return nil
	end

	-- Whether a leaves for custody before b: the worse one, equals by the higher instance id.
	local function leavesFirst(a: Loose, b: Loose): boolean
		local function flat(record: Loose): any
			local entry = table.clone(record.attributes)
			entry.itemId = record.itemId
			return entry
		end
		local x, y = flat(a), flat(b)
		return api.worse(x, y) or (not api.worse(y, x) and a.from > b.from)
	end

	local function newestOf(list: { Loose }, itemId: string): number?
		for index = #list, 1, -1 do
			if list[index].itemId == itemId then
				return index
			end
		end
		return nil
	end

	-- One draft per plan of the gate (see "Pools"). The origin makes no difference.
	function store.open(player: any, _origin: string): any
		local userId = deps.userId(player)
		assert(isInt(userId), "WeaponLedger: the user id must be an integer")
		local base = pools[player]
		local baseSerial = serials[userId] or 0
		local ctx = context[player]
		local kind = if ctx ~= nil then ctx.kind else nil
		local custody: { Loose } = if base ~= nil then base.custody else {}
		local kept = #custody -- behind them are the departures of this draft
		local fromCustody = 0
		local inBag: Loose? = if kind == "adopt" then bagged[ctx.handle] else nil
		local bagUsed = false

		local loose: { Loose } = if base ~= nil then base.loose else {}
		local serial = baseSerial
		local departed: { [string]: boolean } = {}
		local claimed = { weapons = 0, shields = 0 }
		local fresh: { any } = {} -- to announce
		local problems: { { code: any, detail: any } } = {}
		local changed, settled = false, false
		local draft = {}

		local function atCap(shields: boolean, inCustody: { Loose }): boolean
			local n = if shields then claimed.shields else claimed.weapons
			for _, entry in ipairs(entriesOf(player)) do
				if
					rowById[entry.itemId] ~= nil
					and isShield(entry.itemId) == shields
					and isHeld(entry)
					and entry.attributes ~= nil
					and not departed[entry.instanceId]
				then
					n += 1
				end
			end
			for _, record in ipairs(inCustody) do
				if isShield(record.itemId) == shields then
					n += 1
				end
			end
			return n >= (if shields then limits.shields else limits.records)
		end

		function draft.depart(entry: any): boolean
			local ok, problem = pcall(function()
				if rowById[entry.itemId] == nil or type(entry.attributes) ~= "table" then
					return
				end
				local record: Loose = {
					from = entry.instanceId,
					itemId = entry.itemId,
					attributes = copyOf(entry.attributes),
				}
				if kind == "removal" and ctx.itemId == entry.itemId then
					local at = kept + 1
					while custody[at] ~= nil and not leavesFirst(record, custody[at]) do
						at += 1
					end
					local list = table.clone(custody)
					table.insert(list, at, record)
					custody = list
				else
					loose = withLoose(loose, record)
				end
				departed[entry.instanceId] = true
				changed = true
			end)
			if not ok then
				table.insert(problems, { code = "depart-raised", detail = problem })
			end
			return true
		end

		-- Where the record of a claim comes from: the list and the place in it, or nil for a new roll.
		local function sourceOf(itemId: string): (string?, { Loose }, number?)
			if kind == "found" then
				return nil, {}, nil
			elseif kind == "stash" and ctx.itemId == itemId and ctx.left > fromCustody then
				local at = newestOf(custody, itemId)
				if at ~= nil then
					return "custody", custody, at
				end
			elseif kind == "adopt" and ctx.itemId == itemId and inBag ~= nil and not bagUsed then
				return "bag", { inBag }, 1
			end
			local at = newestOf(loose, itemId)
			return if at ~= nil then "loose" else nil, loose, at
		end

		-- Everything that can raise comes before the first write to the draft.
		local function take(itemId: string): any
			local row = rowById[itemId]
			if row == nil then
				return nil
			end
			local shields = isShield(itemId)
			local def = deps.getDef(itemId)
			local source, rest, at = sourceOf(itemId)
			local found: { any } = {}
			local attributes: any, code: any, detail: any = nil, nil, nil
			local isNew = false
			local nextSerial = serial

			if at ~= nil then
				local record = rest[at]
				local problem = definitionProblem(record, def, userId)
				if problem ~= nil then
					-- The record stays for a later claim; a new roll would fail on the same definition.
					table.insert(
						problems,
						{ code = problem, detail = "the definition of " .. itemId .. " is not usable" }
					)
					return nil
				end
				local view = viewOf(player, record)
				if view ~= nil then
					attributes, code, detail = checkedAttributes(view, def)
				else
					code, detail = "invalid-record", "the attributes of a kept unit are not usable"
				end
				rest = table.clone(rest)
				table.remove(rest, at)
				if attributes == nil then
					table.insert(found, { code = code, detail = detail })
				end
			end
			if attributes == nil and not atCap(shields, if source == "custody" then rest else custody) then
				nextSerial += 1
				local view, why = api.deriveRecord(row, def, deps.salt, userId, nextSerial)
				if view ~= nil then
					attributes, code, detail = checkedAttributes(view, def)
				else
					code, detail = "not-rolled", why
				end
				if attributes ~= nil then
					isNew = true
				else
					table.insert(found, { code = code, detail = detail })
				end
			end
			local notice = if attributes ~= nil and (isNew or source ~= "loose")
				then { itemId = itemId, attributes = copyOf(attributes) }
				else nil

			serial = nextSerial
			if source == "loose" then
				loose = rest
			elseif source == "custody" then
				custody = rest
				fromCustody += 1
			elseif source == "bag" then
				bagUsed = true
			end
			for _, problem in ipairs(found) do
				table.insert(problems, problem)
			end
			if attributes ~= nil then
				if shields then
					claimed.shields += 1
				else
					claimed.weapons += 1
				end
				changed = true
			end
			if notice ~= nil then
				table.insert(fresh, notice)
			end
			return attributes
		end

		function draft.claim(itemId: string, _instanceId: string): any
			local ok, result = pcall(take, itemId)
			if not ok then
				table.insert(problems, { code = "claim-raised", detail = result })
				return nil
			end
			return result
		end

		function draft.check(): boolean
			return not settled
				and pools[player] == base
				and (serials[userId] or 0) == baseSerial
				and (kind ~= "adopt" or bagged[ctx.handle] == inBag)
		end

		-- The ledger has committed. The plain writes come first; a callback that raises can no longer undo them.
		function draft.settle()
			if settled then
				return
			end
			settled = true
			serials[userId] = serial
			pools[player] = { loose = loose, custody = custody }
			if fromCustody > 0 then
				ctx.left -= fromCustody
			end
			if bagUsed then
				ctx.used = true
				dropBagged(ctx.handle)
			end
			for _, problem in ipairs(problems) do
				pcall(complain, player, "unit", problem.code, problem.detail)
			end
			for _, unit in ipairs(fresh) do
				announce(player, unit)
			end
			if changed and deps.bindingsChanged then
				pcall(deps.bindingsChanged, player)
			end
		end

		return draft
	end

	-- Runs a grant from a world source: what is planned in it is rolled NEW. The grant must not yield. Returns its results.
	function store.found(player: any, grant: () -> ...any): ...any
		return withContext(player, { kind = "found" }, grant)
	end

	-- Runs a removal towards the stash: the records of the units of itemId that leave the ledger go to the tail of custody,
	-- worst first, so a grant brings the best one back first. A commit that happened stands, also when `remove` raises.
	function store.stashRemoval(player: any, itemId: string, remove: () -> ...any): ...any
		if rowById[itemId] == nil then
			return remove()
		end
		return withContext(player, { kind = "removal", itemId = itemId }, remove)
	end

	-- Runs a grant of up to n units out of the stash: they take the newest n records of custody. What does not arrive stays
	-- there untouched. A unit that comes out of the chest with its own attributes is only announced.
	function store.stashGrant(player: any, itemId: string, n: number, grant: () -> ...any): ...any
		if rowById[itemId] == nil then
			return grant()
		end
		local chest: { [string]: boolean } = {}
		for _, entry in ipairs(entriesOf(player)) do
			if entry.location == "stash" and entry.itemId == itemId and entry.attributes ~= nil then
				chest[entry.instanceId] = true
			end
		end
		local inner = { kind = "stash", itemId = itemId, left = if isInt(n) and n > 0 then n else 0 }
		local results = table.pack(pcall(withContext, player, inner, grant))
		for _, entry in ipairs(entriesOf(player)) do
			if chest[entry.instanceId] and isHeld(entry) then
				announce(player, entry)
			end
		end
		if not results[1] then
			error(results[2], 0)
		end
		return table.unpack(results, 2, results.n)
	end

	-- Runs grant() -> (arrived, ...) of one unit whose record belongs to the handle of a ground bag, for any player. Arrived
	-- is only a first result of true. Without a record (unknown or used handle) it is a grant in the default order.
	function store.adopt(player: any, handle: any, grant: () -> ...any): ...any
		local record = if handle ~= nil then bagged[handle] else nil
		if record == nil then
			return withContext(player, nil, grant)
		end
		local inner = { kind = "adopt", itemId = record.itemId, handle = handle, used = false }
		local results = table.pack(pcall(withContext, player, inner, grant))
		-- Refused: the bag keeps handle and record. Used: settle has cleared both, whatever the grant answers.
		if not inner.used and (not results[1] or results[2] == true) and bagged[handle] ~= nil then
			dropBagged(handle)
			local why = if results[1] then "arrived without it" else "the grant raised"
			pcall(complain, player, "adopt", "record-lost", record.itemId .. ": " .. why)
		end
		if not results[1] then
			error(results[2], 0)
		end
		return table.unpack(results, 2, results.n)
	end

	-- Runs the removal of one whole stack. The gate shows the unit to `open`, so nothing is left to do here; stackId is
	-- only there for the signature of the live store.
	function store.releaseStack(_player: any, _stackId: string, remove: () -> ...any): ...any
		return remove()
	end

	-- Runs a removal of several worn pieces. `remove` returns the instance ids that left; their loose records go, in that
	-- order, to the tail of custody (toStash) or of loose. An id without a record moves none.
	function store.releaseWorn(player: any, toStash: boolean, remove: () -> { string })
		local ids: any = remove()
		-- The removal is done: nothing below may raise, or the caller would take it for a failed one.
		if type(ids) ~= "table" then
			pcall(complain, player, "release-worn", "bad-result", "the removal returned no list")
			return
		end
		local now = pools[player]
		if now == nil then
			return
		end
		local loose = table.clone(now.loose)
		local moved: { Loose } = {}
		for _, id in ipairs(ids) do
			for index = #loose, 1, -1 do
				if id ~= "" and loose[index].from == id then
					table.insert(moved, table.remove(loose, index) :: Loose)
					break
				end
			end
		end
		if #moved == 0 then
			return
		end
		local custody = if toStash then table.clone(now.custody) else now.custody
		local target = if toStash then custody else loose
		for _, record in ipairs(moved) do
			table.insert(target, record)
		end
		pools[player] = { loose = loose, custody = custody }
	end

	-- The newest n records of an item leave custody without a grant (they become a ground bag): to the tail of loose, the
	-- oldest of them first. The live store turns that order around.
	function store.unstash(player: any, itemId: string, n: number)
		local now = pools[player]
		if now == nil or not isInt(n) or n < 1 then
			return
		end
		local custody = table.clone(now.custody)
		local moved: { Loose } = {}
		while #moved < n do
			local at = newestOf(custody, itemId)
			if at == nil then
				break
			end
			table.insert(moved, table.remove(custody, at) :: Loose)
		end
		if #moved == 0 then
			return
		end
		local loose = now.loose
		for index = #moved, 1, -1 do
			loose = withLoose(loose, moved[index])
		end
		pools[player] = { loose = loose, custody = custody }
	end

	-- Everything with attributes in the chest, in the order of the ledger, then custody.
	local function stashed(player: any): { any }
		local list: { any } = {}
		for _, entry in ipairs(entriesOf(player)) do
			if entry.location == "stash" and rowById[entry.itemId] ~= nil and entry.attributes ~= nil then
				table.insert(list, entry)
			end
		end
		local now = pools[player]
		for _, record in ipairs(if now ~= nil then now.custody else {}) do
			table.insert(list, record)
		end
		return list
	end

	-- The records of an item in the stash, chest first, then custody.
	function store.stashFor(player: any, itemId: string): { any }
		local views = {}
		for _, unit in ipairs(stashed(player)) do
			local view = if unit.itemId == itemId then viewOf(player, unit) else nil
			if view ~= nil then
				table.insert(views, view)
			end
		end
		return views
	end

	-- { [itemId] = { { rarity, damageRoll, durability }, ... } } of the stash in the order of stashFor; nil when empty.
	-- Changes nothing. Unusable records are left out.
	function store.exportStash(player: any): { [string]: { any } }?
		local out: { [string]: { any } } = {}
		local unusable: { string } = {}
		for _, unit in ipairs(stashed(player)) do
			local view = viewOf(player, unit)
			if view ~= nil then
				local list = out[unit.itemId] or {}
				out[unit.itemId] = list
				table.insert(list, {
					rarity = view.rarity,
					damageRoll = view.damageRoll,
					durability = view.condition.durability,
				})
			else
				table.insert(unusable, unit.itemId)
			end
		end
		if #unusable > 0 then
			pcall(complain, player, "export", "unusable-record", table.concat(unusable, ", "))
		end
		return if next(out) ~= nil then out else nil
	end

	-- The attributes of one arrived entry of the travel format, or nil when anything in it is not allowed. Uses no serial
	-- and never raises.
	function store.importedAttributes(itemId: any, raw: any): any
		local ok, result = pcall(function(): any
			local row = rowById[itemId]
			if row == nil or type(raw) ~= "table" then
				return nil
			end
			local condition = itemRules.newCondition(raw.rarity, row.baseDurability)
			local durability = raw.durability
			if
				condition == nil
				or not isInt(durability)
				or durability < 0
				or durability > condition.maxDurability
			then
				return nil
			end
			local def = deps.getDef(itemId)
			local attributes = {
				rarity = raw.rarity,
				damageRoll = raw.damageRoll,
				durability = durability,
				maxDurability = condition.maxDurability,
				rev = condition.rev,
			}
			-- The way over a view checks the exact ranges of the definition.
			local view = api.fromAttributes(itemId, attributes, def, "wi-0-" .. itemId .. "-1")
			return if view ~= nil then (api.toAttributes(view, def)) else nil
		end)
		return if ok then result else nil
	end

	-- Appends arrived entries to custody, weapons and shields each up to their own limit together with the chest. Bad
	-- entries are dropped: that unit rolls fresh later.
	function store.importStash(player: any, weapons: any)
		if type(weapons) ~= "table" then
			return
		end
		local room = { [false] = limits.imports, [true] = limits.shields }
		for _, unit in ipairs(stashed(player)) do
			room[isShield(unit.itemId)] -= 1
		end
		local now = pools[player]
		local custody = if now ~= nil then table.clone(now.custody) else {}
		local before = #custody
		for _, row in ipairs(deps.rows) do
			local shields = isShield(row.id)
			local list = weapons[row.id]
			for _, raw in ipairs(if type(list) == "table" then list else {}) do
				if room[shields] <= 0 then
					break
				end
				local attributes = store.importedAttributes(row.id, raw)
				if attributes ~= nil then
					room[shields] -= 1
					table.insert(custody, { from = "", itemId = row.id, attributes = attributes })
				end
			end
		end
		if #custody > before then
			pools[player] = { loose = if now ~= nil then now.loose else {}, custody = custody }
		end
	end

	-- Empties custody. The chest belongs to the ledger.
	function store.clearStash(player: any)
		local now = pools[player]
		if now ~= nil and #now.custody > 0 then
			pools[player] = { loose = now.loose, custody = {} }
		end
	end

	-- What the pools hold, oldest first, as copies.
	function store.outsideFor(player: any): { loose: { any }, custody: { any } }
		local function listOf(list: { Loose }): { any }
			local out = {}
			for _, record in ipairs(list) do
				table.insert(out, {
					instanceId = record.from,
					itemId = record.itemId,
					attributes = copyOf(record.attributes),
				})
			end
			return out
		end
		local now = pools[player]
		return {
			loose = listOf(if now ~= nil then now.loose else {}),
			custody = listOf(if now ~= nil then now.custody else {}),
		}
	end

	-- Forgets the pools and the last swing. The serials go on, and so do the records in ground bags. Required after a
	-- restore of the ledger (see "Chest and travel").
	function store.resetOutside(player: any)
		pools[player] = nil
		swung[player] = nil
	end

	function store.releasePlayer(player: any)
		swung[player] = nil
		warned[player] = nil
		pools[player] = nil
		context[player] = nil
	end

	return store
end

return WeaponLedger
