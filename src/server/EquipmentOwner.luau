--!strict
--[[
	Eldoria equipment rules (slice S2b-2a of docs/INVENTORY-DESIGN.md, contract in docs/INVENTORY-PROTOCOL.md
	"Equipment mapping"). Server side, PURE: no top-level game or service access, no requires, no yields, no
	world objects, no persistence. Every dependency is injected and asserted. EldoriaSurvivorCorePort builds it
	(Port.startEquipment) and is its only caller; InventoryCommands reaches it through Port.equip / Port.unequip.

	It holds NO items (ADR 0027 slice 3b): what is worn is read from the item ledger through gate.worn, and every
	change is ONE ledger batch: decide (EquipmentCore) -> gate.planEquipment -> commit. A refusal or an error
	changes nothing, so there is no rollback and no piece can be in two places or in none. Worn pieces occupy no
	grid cells and are not part of the carried counts.

	deps (all required):
	  gate           stackOf, worn, planEquipment (InventoryGate)
	  commit(p, planned) -> ok, code   vendor Inventory.commitPlanned: projection, ledger commit, events
	  defs           { [itemId] = def } (the catalog table EquipmentCore reads)
	  equipmentCore  an EquipmentCore api from EquipmentCore.create(cfg), the one the ledger rules use
	  isLoaded(p) -> boolean     the inventory is loaded (else 'unavailable')
	  isAlive(p) -> boolean      equip/unequip only while alive (else 'not_allowed')
	  heldWeaponId(p) -> string? item id of the held Tool (two-handed rule)
	  mode() -> 'normal' | 'hardcore'
	  isStarter(entry) -> boolean   entry = { instanceId, itemId, extras } (death rule exemption)
	  warn(text)     diagnostics sink

	deps (optional):
	  onChanged(p)   S5b display hook: called (pcall'd) once after every committed change of the worn pieces and
	                 once from forget. Never on a reject. A raise is warned and changes no result. Display only.
	  mayLeave({ instanceId, itemId, quantity, extras }) -> boolean
	                 may this worn piece with extras leave the player? Asked before the change, only for a non-starter
	                 piece with non-empty extras. Only true allows; any other answer, a raise or no hook does not. It
	                 must not yield and must not change anything. The basket of takeWorn and deathDrop never carries
	                 the extras: the instance hook of the gate (ctx.instances, depart) takes the record. So pass
	                 mayLeave only together with that hook, or the record is lost. The Port does so, only with its
	                 `weapons` option (off).

	API (player is opaque; every function is synchronous and bounded):
	  equip(p, instanceId, slot?) -> true | false, code
	      loaded, alive, stackOf (not_found, secured -> not_allowed), planEquip with ctx.heldWeaponId. A
	      displaced piece goes into the grid in the same batch, after the target left it. No room -> 'full'; any
	      other refusal of the plan or the commit -> 'unavailable' with a warning. An error answers 'unavailable'.
	  equipArrived(p, instanceId, slot) -> true | false, code
	      SERVER ONLY, for equipment that comes back from a journey: equip without the isAlive rule, and
	      only into an EMPTY slot or one that holds a starter piece, which then goes into the grid (else
	      'not_allowed').
	  unequip(p, slot) -> true | false, code      'empty' -> 'not_found', no free cell -> 'full'
	  takeWorn(p, instanceId) -> true, nil, { itemId, count = 1, extras = {} } | false, code
	      SERVER ONLY (a thrown weapon): exactly this worn piece leaves the slots and goes nowhere, the same
	      contract as grants.dropStack; the caller owns the basket. Refused before any change: not loaded
	      ('unavailable'), not worn ('not_found'), a starter piece, or one with extras unless mayLeave allows it
	      ('not_allowed'). extras is always empty, also then: see mayLeave for who carries the record. (The basket
	      of grants.dropStack shows the extras, but does not carry the record either.)
	  deathDrop(p) -> { [itemId] = count }
	      deathOutcome(mode(), state, isStarter): normal keeps everything (empty basket); hardcore
	      removes the non-starter pieces and returns them. Idempotent, works while dead. The basket has no
	      extras (bags store only { [itemId] = count }): a piece with extras drops with a warning that they are
	      stripped, or without it when mayLeave allows it. When the ledger refuses, nothing drops.
	  view(p) -> { { slot, instanceId, itemId } } in SLOT_ORDER (snapshot payload, no extras)
	  reconcileReplace(p, keepSlots?, toStash?) -> { { slot, instanceId, itemId, extras } } every piece
	      removed (those in keepSlots, { [slot] = true }, stay worn and are not returned), all or nothing: when the ledger refuses,
	      nothing is removed and the list is empty. Port.replace spills them; Port.detachWorn hands them to an
	      extraction. With toStash = true they are not removed but lie in the stash afterwards (Port.stashWorn).
	  forget(p) tells the display that the player left; the ledger record is dropped by the Port.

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
	reconcileReplace: (player: any, keepSlots: any?, toStash: boolean?) -> { any },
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

-- gate.planEquipment codes that are not a server fault. (GridOwner.insertEntry already reports the grid's own
-- no-room code as 'full'.)
local PLAN_CODES: { [string]: string } = {
	full = "full",
	["no-space"] = "full",
	secured = "not_allowed",
	["unknown-instance"] = "not_found",
}

local function hasExtras(coreEntry: any): boolean
	return type(coreEntry.extras) == "table" and next(coreEntry.extras) ~= nil
end

function EquipmentOwner.new(deps: any): Owner
	assert(type(deps) == "table", "deps required")
	local gate = deps.gate
	assert(type(gate) == "table", "deps.gate required")
	for _, name in { "stackOf", "worn", "planEquipment" } do
		assert(type(gate[name]) == "function", "deps.gate." .. name .. " required")
	end
	local commit = deps.commit
	assert(type(commit) == "function", "deps.commit required")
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
	local mayLeave = deps.mayLeave
	assert(mayLeave == nil or type(mayLeave) == "function", "deps.mayLeave must be a function or nil")

	local function report(text: string)
		pcall(warnSink, "[Eldoria] equipment: " .. text)
	end

	-- Whether a worn piece may leave without its extras in the basket. Fails closed.
	local function leaves(entry: any): boolean
		if not hasExtras(entry) then
			return true
		end
		if mayLeave == nil then
			return false
		end
		local ok, allowed = pcall(mayLeave, {
			instanceId = entry.instanceId,
			itemId = entry.itemId,
			quantity = 1,
			extras = entry.extras,
		})
		return ok and allowed == true
	end

	-- The worn pieces as an EquipmentCore state, read from the ledger every time.
	local function stateOf(player: any): any
		return { slots = gate.worn(player) }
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

	-- One change of the worn pieces: plan, commit, display. (true) or (false, protocol code).
	local function change(player: any, what: string, request: any): (boolean, string?)
		local planned, code = gate.planEquipment(player, request)
		if planned == nil then
			local known = PLAN_CODES[code or ""]
			if known == nil then
				report(what .. " refused with " .. tostring(code))
			end
			return false, known or "unavailable"
		end
		local done, commitCode = commit(player, planned)
		if done ~= true then
			report(what .. " not committed: " .. tostring(commitCode))
			return false, "unavailable"
		end
		notify(player)
		return true, nil
	end

	-- Runs a body that may raise: nothing is half done, so an error is just a refusal.
	local function guarded(what: string, body: (...any) -> (boolean, string?), ...: any): (boolean, string?)
		local called, done, code = pcall(body, ...)
		if called then
			return done, code
		end
		report(what .. " raised: " .. tostring(done))
		return false, "unavailable"
	end

	local function equipBody(player: any, instanceId: any, slot: any, arrived: boolean): (boolean, string?)
		if type(instanceId) ~= "string" or instanceId == "" or #instanceId > EquipmentOwner.MAX_ID_LENGTH then
			return false, "bad_request"
		end
		if isLoaded(player) ~= true then
			return false, "unavailable"
		end
		local state = stateOf(player)
		if arrived then
			if type(slot) ~= "string" then
				return false, "bad_request"
			end
			local occupant = state.slots[slot]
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
		-- The plan names the slot when the caller did not.
		local target = nil
		for name, entry in plan.state.slots do
			if entry.instanceId == instanceId then
				target = name
			end
		end
		return change(player, "equip", {
			equip = { instanceId = instanceId, slot = target },
			unequip = if plan.displaced ~= nil then { plan.displaced.instanceId } else nil,
		})
	end

	local owner = {} :: Owner

	function owner.equip(player: any, instanceId: any, slot: any): (boolean, string?)
		return guarded("equip", equipBody, player, instanceId, slot, false)
	end

	function owner.equipArrived(player: any, instanceId: any, slot: any): (boolean, string?)
		return guarded("equip", equipBody, player, instanceId, slot, true)
	end

	local function unequipBody(player: any, slot: any): (boolean, string?)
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
		return change(player, "unequip", { unequip = { plan.entry.instanceId } })
	end

	function owner.unequip(player: any, slot: any): (boolean, string?)
		return guarded("unequip", unequipBody, player, slot)
	end

	function owner.takeWorn(player: any, instanceId: any): (boolean, string?, any)
		if isLoaded(player) ~= true then
			return false, "unavailable", nil
		end
		for _, entry in gate.worn(player) do
			if entry.instanceId == instanceId then
				-- Anything but a clear "no" counts as a starter piece.
				local okStarter, starter = pcall(isStarter, entry)
				if not okStarter or starter ~= false or not leaves(entry) then
					return false, "not_allowed", nil
				end
				local ok = guarded("take worn", change, player, "take worn", { remove = { instanceId } })
				if not ok then
					return false, "unavailable", nil
				end
				return true, nil, { itemId = entry.itemId, count = 1, extras = {} }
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
		local state = stateOf(player)
		if next(state.slots) == nil then
			return basket
		end
		local outcome = core.deathOutcome(mode(), state, isStarter)
		if type(outcome) ~= "table" or type(outcome.drop) ~= "table" or next(outcome.drop) == nil then
			return basket
		end
		local ids: { string } = {}
		for _, entry in outcome.drop do
			table.insert(ids, entry.instanceId)
			basket[entry.itemId] = (basket[entry.itemId] or 0) + 1
			if not leaves(entry) then
				report(
					"death drop strips the extras of "
						.. tostring(entry.itemId)
						.. " "
						.. tostring(entry.instanceId)
						.. " (bags store counts only)"
				)
			end
		end
		table.sort(ids)
		return if change(player, "death drop", { remove = ids }) then basket else {}
	end

	function owner.deathDrop(player: any): { [string]: number }
		local ok, basket = pcall(deathBody, player)
		if not ok then
			report("death drop raised (nothing dropped): " .. tostring(basket))
			return {}
		end
		return basket
	end

	function owner.view(player: any): { { slot: string, instanceId: string, itemId: string } }
		local out: { { slot: string, instanceId: string, itemId: string } } = {}
		local worn = gate.worn(player)
		for _, slot in core.SLOT_ORDER do
			local entry = worn[slot]
			if entry ~= nil then
				table.insert(out, { slot = slot, instanceId = entry.instanceId, itemId = entry.itemId })
			end
		end
		return out
	end

	function owner.reconcileReplace(player: any, keepSlots: any?, toStash: boolean?): { any }
		local out: { any } = {}
		local keep: any = keepSlots or {}
		local worn = gate.worn(player)
		local slots: { string } = table.clone(core.SLOT_ORDER)
		-- A slot outside SLOT_ORDER (config change) is still returned, never lost.
		for slot in worn do
			if not table.find(slots, slot) then
				table.insert(slots, slot)
			end
		end
		local ids: { string } = {}
		for _, slot in slots do
			local entry = worn[slot]
			if entry ~= nil and not keep[slot] then
				table.insert(ids, entry.instanceId)
				table.insert(out, {
					slot = slot,
					instanceId = entry.instanceId,
					itemId = entry.itemId,
					extras = entry.extras,
				})
			end
		end
		if #ids == 0 then
			return out
		end
		local request = if toStash == true then { stash = ids } else { remove = ids }
		return if guarded("detach", change, player, "detach", request) then out else {}
	end

	function owner.forget(player: any)
		notify(player)
	end

	return owner
end

return EquipmentOwner
