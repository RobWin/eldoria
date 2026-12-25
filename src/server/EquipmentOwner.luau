--!strict
--[[
	Eldoria equipment owner (slice S2b-2a of docs/INVENTORY-DESIGN.md, contract in
	docs/INVENTORY-PROTOCOL.md "Equipment mapping"). Server side, PURE: no top-level game or service
	access, no requires, no yields, no world objects, no persistence. Every dependency is injected and
	asserted. Wired in S2b-2b: EldoriaSurvivorCorePort builds it (Port.startEquipment) and is its
	only caller; InventoryCommands reaches it through Port.equip / Port.unequip.

	It holds the per-player equipped state (EquipmentCore state) in memory and moves whole stacks
	between the grid and the slots through the grants seam (takeEntry / insertEntry). Equipped items do
	not occupy grid cells and are NOT in the vendor count ledger, so the ledger invariant (vendor count
	== grid total) holds after every operation.

	deps (all required):
	  grants         takeEntry(p, instanceId) -> entry | false, code; insertEntry(p, entry) -> ok, code
	  gate           stackOf, canSwap, touch, snapshot, restore (the capacity gate of the grid)
	  defs           { [itemId] = def } (the catalog table EquipmentCore reads)
	  equipmentCore  an EquipmentCore api from EquipmentCore.create(cfg)
	  isLoaded(p) -> boolean     the inventory is loaded (else 'unavailable')
	  isAlive(p) -> boolean      equip/unequip only while alive (else 'not_allowed')
	  heldWeaponId(p) -> string? item id of the held Tool (two-handed rule)
	  mode() -> 'normal' | 'hardcore'
	  isStarter(entry) -> boolean   entry = { instanceId, itemId, extras } (death rule exemption)
	  warn(text)     diagnostics sink

	deps (optional):
	  onChanged(p)   S5b display hook: called (pcall'd) once after every state write, from touch,
	                 and once from forget. Never on a reject or a rollback. A raise is warned and
	                 changes no result. Display only: never authoritative.
	  observer       ADR 0027 slice 3a, evidence only (LedgerShadow): { worn(p, kind, deltas),
	                 limbo(p, itemId) }. worn runs once per state write with the change of the worn
	                 pieces, deltas = { [itemId] = change }, kind = equip | unequip | unequip-forward |
	                 take-worn | death | detach | forget; limbo runs per parked entry. pcall'd, must not
	                 yield, changes no result.

	API (player is opaque; every function is synchronous and bounded):
	  equip(p, instanceId, slot?) -> true | false, code
	      loaded, alive, stackOf (not_found, secured -> not_allowed), planEquip with
	      ctx.heldWeaponId. With a displaced piece: canSwap precheck (capacity codes -> 'full', any
	      other refusal such as duplicate-id or bad-entry -> 'unavailable' with a warning),
	      takeEntry(target), insertEntry(displaced); a failed insert re-inserts the target and
	      restores the grid snapshot ONLY after that re-insert succeeded (a displaced insert refused
	      as 'duplicate' placed nothing, so the grid stack with that id is never taken back); if both
	      fail the target is kept in the per-player limbo list (warn 'UNKNOWN'), never discarded. A
	      raising take with an unreadable grid also parks the entry in limbo. State write LAST, then
	      touch. The whole operation runs under pcall; a raise takes the same rollback path and
	      answers 'unavailable'.
	  equipArrived(p, instanceId, slot) -> true | false, code
	      SERVER ONLY, for equipment that comes back from a journey: equip without the isAlive rule, and
	      only into an EMPTY slot or one that holds a starter piece, which then goes into the grid (else
	      'not_allowed').
	  unequip(p, slot) -> true | false, code
	      planUnequip ('empty' -> 'not_found'), insertEntry first ('full'), then the state write, then
	      touch. A raise after the insert takes the piece back out of the grid; if that fails the
	      piece leaves the slot, and when the grid was unreadable it is parked in limbo.
	  takeWorn(p, instanceId) -> true, nil, { itemId, count = 1, extras = {} } | false, code
	      SERVER ONLY (a thrown weapon): exactly this worn piece leaves the slots and goes nowhere, the same
	      contract as grants.dropStack; the caller owns the basket. Refused before any change: not loaded
	      ('unavailable'), not worn ('not_found'), a starter piece or one with extras ('not_allowed').
	  deathDrop(p) -> { [itemId] = count }
	      deathOutcome(mode(), state, isStarter): normal keeps everything (empty basket); hardcore
	      removes the non-starter pieces from the state and returns them. Idempotent, works while dead.
	      Extras are stripped with a warning (bags store only { [itemId] = count }). Touches the gate
	      when the state changed.
	  view(p) -> { { slot, instanceId, itemId } } in SLOT_ORDER (snapshot payload, no extras)
	  reconcileReplace(p, keepSlots?) -> { { slot, instanceId, itemId, extras } } every piece removed
	      (those in keepSlots, { [slot] = true }, stay worn and are not returned) from the
	      state (the state is cleared, all or nothing). Port.replace spills them; Port.detachWorn
	      hands them to a departure or an extraction. Never silently lost.
	  limbo(p) -> copies of the limbo entries; takeLimbo(p) -> the entries, cleared on read
	  forget(p) clears the player (state and limbo; a non-empty limbo is warned about).

	Codes: bad_request, not_found, not_allowed, full, unavailable (closed protocol set).
]]

local EquipmentOwner = {}

-- Longest accepted instance id (the grants seam uses the same bound).
EquipmentOwner.MAX_ID_LENGTH = 64

export type Owner = {
	equip: (player: any, instanceId: any, slot: any) -> (boolean, string?),
	equipArrived: (player: any, instanceId: any, slot: any) -> (boolean, string?),
	unequip: (player: any, slot: any) -> (boolean, string?),
	takeWorn: (player: any, instanceId: any) -> (boolean, string?, any),
	weaponAllowed: (player: any, itemId: any) -> (boolean, string?),
	deathDrop: (player: any) -> { [string]: number },
	view: (player: any) -> { { slot: string, instanceId: string, itemId: string } },
	reconcileReplace: (player: any, keepSlots: any?) -> { any },
	limbo: (player: any) -> { any },
	takeLimbo: (player: any) -> { any },
	totalArmor: (player: any) -> number,
	forget: (player: any) -> (),
}

-- EquipmentCore codes -> protocol codes (docs/INVENTORY-PROTOCOL.md "Equipment mapping").
local CORE_CODES: { [string]: string } = {
	invalid = "bad_request",
	bad_slot = "bad_request",
	not_armor = "not_allowed",
	wrong_slot = "not_allowed",
	quantity = "not_allowed",
	two_handed = "not_allowed",
	empty = "not_found",
}

-- grants.takeEntry codes -> protocol codes.
local TAKE_CODES: { [string]: string } = {
	bad_request = "bad_request",
	not_found = "not_found",
	secured = "not_allowed",
	not_allowed = "not_allowed",
}

-- gate.canSwap codes that mean "no room" (answered 'full'). Every other refusal (duplicate-id,
-- bad-entry, unknown-instance, ...) is a server-state fault: 'unavailable' with a warning.
-- (GridOwner.insertEntry already reports the grid's own no-room code as 'full'.)
local CAPACITY_CODES: { [string]: boolean } = { full = true, ["no-space"] = true }

local GRID_CORE_KEYS = { instanceId = true, itemId = true, quantity = true, secured = true }

local function copyPlain(value: any, depth: number): any
	if type(value) ~= "table" then
		return value
	end
	assert(depth <= 8, "extras too deep")
	local out = {}
	for k, v in value do
		out[k] = copyPlain(v, depth + 1)
	end
	return out
end

-- Core entry -> grid entry for insertEntry (same id and extras, quantity 1, unsecured).
local function toGrid(coreEntry: any): any
	local out: any = {}
	if type(coreEntry.extras) == "table" then
		for k, v in coreEntry.extras do
			if not GRID_CORE_KEYS[k] then
				out[k] = copyPlain(v, 1)
			end
		end
	end
	out.instanceId = coreEntry.instanceId
	out.itemId = coreEntry.itemId
	out.quantity = 1
	out.secured = false
	return out
end

local function hasExtras(coreEntry: any): boolean
	return type(coreEntry.extras) == "table" and next(coreEntry.extras) ~= nil
end

function EquipmentOwner.new(deps: any): Owner
	assert(type(deps) == "table", "deps required")
	local grants = deps.grants
	assert(type(grants) == "table", "deps.grants required")
	for _, name in { "takeEntry", "insertEntry" } do
		assert(type(grants[name]) == "function", "deps.grants." .. name .. " required")
	end
	local gate = deps.gate
	assert(type(gate) == "table", "deps.gate required")
	for _, name in { "stackOf", "canSwap", "touch", "snapshot", "restore" } do
		assert(type(gate[name]) == "function", "deps.gate." .. name .. " required")
	end
	local defs = deps.defs
	assert(type(defs) == "table", "deps.defs required")
	local core = deps.equipmentCore
	assert(type(core) == "table", "deps.equipmentCore required")
	for _, name in { "new", "planEquip", "planUnequip", "deathOutcome" } do
		assert(type(core[name]) == "function", "deps.equipmentCore." .. name .. " required")
	end
	assert(type(core.SLOT_ORDER) == "table", "deps.equipmentCore.SLOT_ORDER required")
	for _, name in { "isLoaded", "isAlive", "heldWeaponId", "mode", "isStarter", "warn" } do
		assert(type(deps[name]) == "function", "deps." .. name .. " required")
	end
	local isLoaded, isAlive, heldWeaponId = deps.isLoaded, deps.isAlive, deps.heldWeaponId
	local mode, isStarter, warnSink = deps.mode, deps.isStarter, deps.warn
	local onChanged = deps.onChanged
	assert(onChanged == nil or type(onChanged) == "function", "deps.onChanged must be a function or nil")

	local observer = deps.observer
	if observer ~= nil then
		assert(type(observer) == "table", "deps.observer must be a table or nil")
		for _, name in { "worn", "limbo" } do
			assert(type(observer[name]) == "function", "deps.observer." .. name .. " required")
		end
	end

	local states: { [any]: any } = {}
	local limbos: { [any]: { any } } = {}

	local function report(text: string)
		pcall(warnSink, "[Eldoria] equipment: " .. text)
	end

	local function stateOf(player: any): any
		return states[player] or core.new()
	end

	-- The ONLY writer of `states`: every change of the worn pieces reaches the observer.
	local function writeState(player: any, state: any, kind: string)
		local before = states[player]
		states[player] = state
		if observer == nil then
			return
		end
		pcall(function()
			local deltas: { [string]: number } = {}
			for sign, side in { [-1] = before, [1] = state } :: { [number]: any } do
				for _, entry in side.slots do
					local n = (deltas[entry.itemId] or 0) + sign
					deltas[entry.itemId] = if n ~= 0 then n else nil
				end
			end
			if next(deltas) ~= nil then
				observer.worn(player, kind, deltas)
			end
		end)
	end

	-- S5b display hook (optional); a raise is warned, never propagated.
	local function notify(player: any)
		if onChanged == nil then
			return
		end
		local ok, err = pcall(onChanged, player)
		if not ok then
			report("onChanged raised: " .. tostring(err))
		end
	end

	local function touch(player: any)
		local ok, err = pcall(gate.touch, player)
		if not ok then
			report("touch raised: " .. tostring(err))
		end
		notify(player)
	end

	local function park(player: any, gridEntry: any, why: string)
		local list = limbos[player]
		if list == nil then
			list = {}
			limbos[player] = list
		end
		table.insert(list, gridEntry)
		report(
			string.format(
				"UNKNOWN: %s %s is in neither the grid nor a slot (%s); kept in limbo",
				tostring(gridEntry.itemId),
				tostring(gridEntry.instanceId),
				why
			)
		)
		if observer ~= nil then
			pcall(observer.limbo, player, gridEntry.itemId)
		end
	end

	local function inGrid(player: any, instanceId: string): boolean?
		local ok, stack = pcall(gate.stackOf, player, instanceId)
		if not ok then
			return nil
		end
		return stack ~= nil
	end

	local function callInsert(player: any, gridEntry: any): (boolean, string?)
		local ok, placed, code = pcall(grants.insertEntry, player, gridEntry)
		if not ok then
			report("insert raised: " .. tostring(placed))
			return false, "unavailable"
		end
		if placed ~= true then
			return false, if type(code) == "string" then code else "unavailable"
		end
		return true, nil
	end

	-- Equip rollback (idempotent through tx.resolved): takes a displaced piece back out of the grid if
	-- it went in, re-inserts the target and restores the grid snapshot only when every step was clean.
	local function rollback(player: any, tx: any)
		if tx.taken == nil or tx.resolved or tx.committed then
			return
		end
		tx.resolved = true
		local clean = true
		-- A displaced insert refused as 'duplicate' never placed anything: the grid stack with that id
		-- is a DIFFERENT item and must not be taken back out.
		if tx.displaced ~= nil and tx.displacedTried and tx.displacedCode ~= "duplicate" then
			local present = if tx.displacedIn then true else inGrid(player, tx.displaced.instanceId)
			if present ~= false then
				local okTake, back = pcall(grants.takeEntry, player, tx.displaced.instanceId)
				if not okTake or type(back) ~= "table" then
					clean = false
					report(
						"UNKNOWN: displaced "
							.. tostring(tx.displaced.instanceId)
							.. " may be in the grid and in its slot; left in place"
					)
				end
			end
		end
		local okBack = callInsert(player, tx.taken)
		if okBack then
			if clean then
				local okRestore, err = pcall(gate.restore, player, tx.snap)
				if not okRestore then
					report("equip rollback could not restore the grid: " .. tostring(err))
				end
			end
			return
		end
		if inGrid(player, tx.taken.instanceId) == true then
			report("equip rollback: " .. tostring(tx.taken.instanceId) .. " is already back in the grid")
			return
		end
		park(player, tx.taken, "equip rollback failed")
	end

	local function equipBody(
		player: any,
		instanceId: any,
		slot: any,
		tx: any,
		arrived: boolean
	): (boolean, string?)
		if type(instanceId) ~= "string" or instanceId == "" or #instanceId > EquipmentOwner.MAX_ID_LENGTH then
			return false, "bad_request"
		end
		if isLoaded(player) ~= true then
			return false, "unavailable"
		end
		if arrived then
			if type(slot) ~= "string" then
				return false, "bad_request"
			end
			local occupant = stateOf(player).slots[slot]
			if occupant ~= nil and isStarter(occupant) ~= true then
				return false, "not_allowed"
			end
		elseif isAlive(player) ~= true then
			return false, "not_allowed"
		end
		local stack = gate.stackOf(player, instanceId)
		if stack == nil then
			return false, "not_found"
		end
		if stack.secured == true then
			return false, "not_allowed"
		end
		local state = stateOf(player)
		local candidate = {
			instanceId = instanceId,
			itemId = stack.itemId,
			extras = stack.extras,
			quantity = stack.quantity,
		}
		local held = heldWeaponId(player)
		local plan, code = core.planEquip(state, defs, candidate, slot, { heldWeaponId = held })
		if type(plan) ~= "table" then
			return false, CORE_CODES[code or ""] or "unavailable"
		end
		local displaced = plan.displaced
		if displaced ~= nil then
			tx.displaced = toGrid(displaced)
			local fits, swapCode = gate.canSwap(player, instanceId, tx.displaced)
			if fits ~= true then
				if CAPACITY_CODES[swapCode or ""] then
					return false, "full"
				end
				report("swap precheck refused with " .. tostring(swapCode) .. " (not a capacity code)")
				return false, "unavailable"
			end
		end
		tx.snap = gate.snapshot(player)
		local okTake, taken, takeCode = pcall(grants.takeEntry, player, instanceId)
		if not okTake then
			-- A raise may come after the removal: if the stack is gone, rebuild the entry from the
			-- stack read above and put it back through the rollback path. If the grid cannot be read
			-- (inGrid nil) the entry is parked in limbo (UNKNOWN), never silently dropped.
			report("take raised: " .. tostring(taken))
			local present = inGrid(player, instanceId)
			if present == false then
				tx.taken = toGrid(candidate)
				rollback(player, tx)
			elseif present == nil then
				park(player, toGrid(candidate), "take raised and the grid is unreadable")
			end
			return false, "unavailable"
		end
		if type(taken) ~= "table" then
			return false, TAKE_CODES[takeCode or ""] or "unavailable"
		end
		tx.taken = taken
		if tx.displaced ~= nil then
			tx.displacedTried = true
			local okIn, inCode = callInsert(player, tx.displaced)
			if not okIn then
				tx.displacedCode = inCode
				rollback(player, tx)
				return false, if inCode == "full" then "full" else "unavailable"
			end
			tx.displacedIn = true
		end
		writeState(player, plan.state, "equip")
		tx.committed = true
		touch(player)
		return true, nil
	end

	local owner = {} :: Owner

	local function runEquip(player: any, instanceId: any, slot: any, arrived: boolean): (boolean, string?)
		local tx: any = {}
		local ok, result, code = pcall(equipBody, player, instanceId, slot, tx, arrived)
		if ok then
			return result, code
		end
		report("equip raised: " .. tostring(result))
		local okRollback, err = pcall(rollback, player, tx)
		if not okRollback then
			report("equip rollback raised: " .. tostring(err))
			if tx.taken ~= nil and not tx.committed and inGrid(player, tx.taken.instanceId) ~= true then
				park(player, tx.taken, "equip rollback raised")
			end
		end
		return false, "unavailable"
	end

	function owner.equip(player: any, instanceId: any, slot: any): (boolean, string?)
		return runEquip(player, instanceId, slot, false)
	end

	function owner.equipArrived(player: any, instanceId: any, slot: any): (boolean, string?)
		return runEquip(player, instanceId, slot, true)
	end

	local function unequipBody(player: any, slot: any, tx: any): (boolean, string?)
		if isLoaded(player) ~= true then
			return false, "unavailable"
		end
		if isAlive(player) ~= true then
			return false, "not_allowed"
		end
		local plan, code = core.planUnequip(stateOf(player), slot)
		if type(plan) ~= "table" then
			return false, CORE_CODES[code or ""] or "unavailable"
		end
		tx.entry = toGrid(plan.entry)
		tx.slot = slot
		-- Not pcall'd here: a raise reaches unequip's handler, which takes the piece back out.
		local okIn, inCode = grants.insertEntry(player, tx.entry)
		if okIn ~= true then
			return false, if inCode == "full" then "full" else "unavailable"
		end
		tx.inserted = true
		writeState(player, plan.state, "unequip")
		tx.committed = true
		touch(player)
		return true, nil
	end

	function owner.unequip(player: any, slot: any): (boolean, string?)
		local tx: any = {}
		local ok, result, code = pcall(unequipBody, player, slot, tx)
		if ok then
			return result, code
		end
		report("unequip raised: " .. tostring(result))
		if tx.entry ~= nil and not tx.committed then
			local present = if tx.inserted then true else inGrid(player, tx.entry.instanceId)
			if present ~= false then
				-- The piece may be in the grid AND still in its slot: take it back out.
				local okTake, back = pcall(grants.takeEntry, player, tx.entry.instanceId)
				if not okTake or type(back) ~= "table" then
					-- Cannot take it back: drop it from the slot so it is not held twice.
					local okPlan, plan = pcall(core.planUnequip, stateOf(player), tx.slot)
					if okPlan and type(plan) == "table" then
						writeState(player, plan.state, "unequip-forward")
						touch(player)
						if present == nil then
							-- The grid could not be read (stackOf raised): the piece may be in
							-- neither place now, so it is kept in limbo instead of being lost.
							park(player, tx.entry, "unequip raised and the grid is unreadable")
						end
					end
					report(
						"UNKNOWN: unequip of "
							.. tostring(tx.entry.instanceId)
							.. " finished forward after a raise"
					)
				end
			end
		end
		return false, "unavailable"
	end

	function owner.takeWorn(player: any, instanceId: any): (boolean, string?, any)
		if isLoaded(player) ~= true then
			return false, "unavailable", nil
		end
		local state = stateOf(player)
		for slot, entry in state.slots do
			if entry.instanceId == instanceId then
				-- Anything but a clear "no" counts as a starter piece. A bag stores counts only, so extras cannot leave.
				local okStarter, starter = pcall(isStarter, entry)
				if not okStarter or starter ~= false or hasExtras(entry) then
					return false, "not_allowed", nil
				end
				local basket = { itemId = entry.itemId, count = 1, extras = {} }
				local plan = core.planUnequip(state, slot)
				if type(plan) ~= "table" then
					return false, "unavailable", nil
				end
				writeState(player, plan.state, "take-worn")
				touch(player)
				return true, nil, basket
			end
		end
		return false, "not_found", nil
	end

	-- S2b-2c reverse two-handed rule: a held Tool whose def is two-handed is refused while an offhand
	-- item is worn. Read-only, synchronous; an error or a non-string id allows (with a warning) so a
	-- fault here never blocks play and changes no durable value.
	function owner.weaponAllowed(player: any, itemId: any): (boolean, string?)
		if type(itemId) ~= "string" then
			report("weaponAllowed got a non-string item id; allowed")
			return true, nil
		end
		local ok, allowed, code = pcall(core.weaponConflict, stateOf(player), defs, itemId)
		if not ok then
			report("weaponAllowed raised (allowed): " .. tostring(allowed))
			return true, nil
		end
		if allowed == false then
			return false, if type(code) == "string" then code else "offhand_blocked"
		end
		return true, nil
	end

	-- S3: total armor of the worn pieces, computed per call (no cache, no rarity/wear multiplier yet).
	-- An error or a non-finite or negative result warns and answers 0.
	function owner.totalArmor(player: any): number
		local ok, total = pcall(core.totalArmor, stateOf(player), defs)
		if not ok or type(total) ~= "number" or total ~= total or total < 0 or total == math.huge then
			report("totalArmor failed or invalid (0): " .. tostring(total))
			return 0
		end
		return total
	end

	local function deathBody(player: any): { [string]: number }
		local basket: { [string]: number } = {}
		local state = states[player]
		if state == nil or next(state.slots) == nil then
			return basket
		end
		local outcome = core.deathOutcome(mode(), state, isStarter)
		if type(outcome) ~= "table" or type(outcome.drop) ~= "table" or next(outcome.drop) == nil then
			return basket
		end
		for _, entry in outcome.drop do
			basket[entry.itemId] = (basket[entry.itemId] or 0) + 1
			if hasExtras(entry) then
				report(
					"death drop strips the extras of "
						.. tostring(entry.itemId)
						.. " "
						.. tostring(entry.instanceId)
						.. " (bags store counts only)"
				)
			end
		end
		writeState(player, outcome.state, "death")
		touch(player)
		return basket
	end

	function owner.deathDrop(player: any): { [string]: number }
		local ok, basket = pcall(deathBody, player)
		if not ok then
			report("death drop raised (state unchanged): " .. tostring(basket))
			return {}
		end
		return basket
	end

	function owner.view(player: any): { { slot: string, instanceId: string, itemId: string } }
		local out: { { slot: string, instanceId: string, itemId: string } } = {}
		local state = states[player]
		if state == nil then
			return out
		end
		for _, slot in core.SLOT_ORDER do
			local entry = state.slots[slot]
			if entry ~= nil then
				table.insert(out, { slot = slot, instanceId = entry.instanceId, itemId = entry.itemId })
			end
		end
		return out
	end

	function owner.reconcileReplace(player: any, keepSlots: any?): { any }
		local out: { any } = {}
		local keep: any = keepSlots or {}
		local kept: any = {}
		local state = states[player]
		if state == nil then
			return out
		end
		local seen: { [string]: boolean } = {}
		for _, slot in core.SLOT_ORDER do
			local entry = state.slots[slot]
			if entry ~= nil and keep[slot] then
				seen[slot] = true
				kept[slot] = entry
			elseif entry ~= nil then
				seen[slot] = true
				table.insert(out, {
					slot = slot,
					instanceId = entry.instanceId,
					itemId = entry.itemId,
					extras = copyPlain(entry.extras, 1),
				})
			end
		end
		-- A slot outside SLOT_ORDER (config change) is still returned, never lost.
		for slot, entry in state.slots do
			if not seen[slot] then
				table.insert(out, {
					slot = slot,
					instanceId = entry.instanceId,
					itemId = entry.itemId,
					extras = copyPlain(entry.extras, 1),
				})
			end
		end
		writeState(player, if next(kept) ~= nil then { slots = kept } else nil, "detach")
		if #out > 0 then
			touch(player)
		end
		return out
	end

	function owner.limbo(player: any): { any }
		local out: { any } = {}
		for _, entry in limbos[player] or {} do
			table.insert(out, copyPlain(entry, 1))
		end
		return out
	end

	function owner.takeLimbo(player: any): { any }
		local list = limbos[player] or {}
		limbos[player] = nil
		return list
	end

	function owner.forget(player: any)
		local list = limbos[player]
		if list ~= nil and #list > 0 then
			report(string.format("UNKNOWN: forget drops %d limbo entr(ies)", #list))
		end
		writeState(player, nil, "forget")
		limbos[player] = nil
		notify(player)
	end

	return owner
end

return EquipmentOwner
