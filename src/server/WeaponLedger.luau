--!strict
--[[
	Weapon and shield condition on the owned entries themselves (ADR 0027 slice 4b-2): reads, swing, wear and repair
	(step 5a), new rolls and the records of units that left the inventory (step 5b-1), wear of a thrown spear (step 5b-2).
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
	  limits = { records, loose, shields }    records: weapons with attributes that may be held before a new roll is
	                                    refused; loose: weapons in loose; shields: the same two limits for shields.
	                                    At the cutover 64/64/32, as in WeaponInstances
	  announce(player, view) (optional)       a unit was rolled new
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
	  * Open for the wiring (part C, `adopt`): GroundBagService:_withRecord puts the SAME handle back on a refused pickup.
	    adopt may therefore delete bagged[handle] only when the unit arrived or the grant raised; on a refusal it removes
	    its own loose copy and keeps the bagged record. When it deletes, it must clear the older throws that point at the
	    handle.

	Every change is all or nothing: a refused or raising plan or commit changes nothing, tells no notice and never
	raises. It is warned once per player, action and code until releasePlayer.

	Pools. `open` is the `instances` hook of the inventory gate (its contract: the header there, "Unit attributes"). A unit
	with attributes that leaves the record goes to the tail of `loose`, so a drop that is taken up again keeps its roll
	and wear; `custody` holds worn pieces that went to a stash outside of the record. Both are oldest first. A draft works
	on its own lists and only settle publishes them; published tables are never edited, which is how check finds a draft
	that is out of date. The serials survive releasePlayer, so no number is rolled twice.
	  * A claim takes the newest loose record of the item, inside `found` never; otherwise it rolls. The cap refuses only
	    a new roll: the unit then arrives without attributes.
	  * A damaged loose record is dropped and rolled new. When only the definition is unusable (missing, or without a
	    usable Damage), the record stays in loose, nothing is rolled and the unit arrives without attributes.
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
	for _, name in ipairs({ "records", "loose", "shields" }) do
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
	local finding: { [any]: boolean } = {} -- set while a world source grants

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

	-- One draft per plan of the gate (see "Pools"). The origin makes no difference.
	function store.open(player: any, _origin: string): any
		local userId = deps.userId(player)
		assert(isInt(userId), "WeaponLedger: the user id must be an integer")
		local base = pools[player]
		local baseSerial = serials[userId] or 0
		local isFound = finding[player] == true
		local custody: { Loose } = if base ~= nil then base.custody else {}

		local loose: { Loose } = if base ~= nil then base.loose else {}
		local serial = baseSerial
		local departed: { [string]: boolean } = {}
		local claimed = { weapons = 0, shields = 0 }
		local minted: { any } = {}
		local problems: { { code: any, detail: any } } = {}
		local changed, settled = false, false
		local draft = {}

		local function atCap(shields: boolean): boolean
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
			for _, record in ipairs(custody) do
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
				loose = withLoose(loose, {
					from = entry.instanceId,
					itemId = entry.itemId,
					attributes = copyOf(entry.attributes),
				})
				departed[entry.instanceId] = true
				changed = true
			end)
			if not ok then
				table.insert(problems, { code = "depart-raised", detail = problem })
			end
			return true
		end

		-- Everything that can raise comes before the first write to the draft.
		local function take(itemId: string): any
			local row = rowById[itemId]
			if row == nil then
				return nil
			end
			local shields = isShield(itemId)
			local def = deps.getDef(itemId)
			local rest, found: { any } = loose, {}
			local attributes: any, code: any, detail: any = nil, nil, nil
			local isNew = false
			local nextSerial = serial

			local at: number? = nil
			if not isFound then
				for index = #loose, 1, -1 do
					if loose[index].itemId == itemId then
						at = index
						break
					end
				end
			end
			if at ~= nil then
				local problem = definitionProblem(loose[at], def, userId)
				if problem ~= nil then
					-- The record stays for a later claim; a new roll would fail on the same definition.
					table.insert(
						problems,
						{ code = problem, detail = "the definition of " .. itemId .. " is not usable" }
					)
					return nil
				end
				local view = viewOf(player, loose[at])
				if view ~= nil then
					attributes, code, detail = checkedAttributes(view, def)
				else
					code, detail = "invalid-record", "the attributes of a dropped unit are not usable"
				end
				rest = table.clone(loose)
				table.remove(rest, at)
				if attributes == nil then
					table.insert(found, { code = code, detail = detail })
				end
			end
			if attributes == nil and not atCap(shields) then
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
			local kept = if isNew then { itemId = itemId, attributes = copyOf(attributes) } else nil

			loose, serial = rest, nextSerial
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
			if kept ~= nil then
				table.insert(minted, kept)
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
			return not settled and pools[player] == base and (serials[userId] or 0) == baseSerial
		end

		-- The ledger has committed. The two writes come first; a callback that raises can no longer undo them.
		function draft.settle()
			if settled then
				return
			end
			settled = true
			serials[userId] = serial
			pools[player] = { loose = loose, custody = custody }
			for _, problem in ipairs(problems) do
				pcall(complain, player, "unit", problem.code, problem.detail)
			end
			if deps.announce then
				for _, unit in ipairs(minted) do
					pcall(function()
						local view = viewOf(player, unit)
						if view ~= nil then
							deps.announce(player, view)
						end
					end)
				end
			end
			if changed and deps.bindingsChanged then
				pcall(deps.bindingsChanged, player)
			end
		end

		return draft
	end

	-- Runs a grant from a world source: what is planned in it is rolled NEW. The grant must not yield. Returns its results.
	function store.found(player: any, grant: () -> ...any): ...any
		local before = finding[player]
		finding[player] = true
		local results = table.pack(pcall(grant))
		finding[player] = before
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
				if loose[index].from == id then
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

	-- Forgets the pools and the last swing. The serials go on, and so do the records in ground bags.
	function store.resetOutside(player: any)
		pools[player] = nil
		swung[player] = nil
	end

	function store.releasePlayer(player: any)
		swung[player] = nil
		warned[player] = nil
		pools[player] = nil
		finding[player] = nil
	end

	return store
end

return WeaponLedger
