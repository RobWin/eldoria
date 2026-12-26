--!strict
-- Tests for slice S2b-2a: src/server/EquipmentOwner.luau (pure equipment owner, NOT wired) on the REAL
-- vendor Inventory, capacity gate and grants (G3a helper pattern), plus the takeEntry undo guard in
-- the grants module. Subject: { equip, core, gate, owner, grid, grants, items, newVendor, read }.
-- The ledger invariant (vendor getQty == grid total for every catalog id) and "no instance both
-- equipped and in the grid" are checked after EVERY operation.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function allIds(s: any): { string }
	local ids: { string } = {}
	for id in s.items do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

local function ctxFor(s: any, width: number?, height: number?, overrides: { [string]: any }?): any
	local counter = 0
	return {
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = function(itemId: string)
			if overrides ~= nil and overrides[itemId] ~= nil then
				return overrides[itemId]
			end
			return s.items[itemId]
		end,
		newId = function(): string
			counter += 1
			return "g" .. counter
		end,
		width = width,
		height = height,
	}
end

-- opts: width, height, cfg (EquipmentCore.create opts), footprints ({ [itemId] = def override for the
-- grid only}), wrapGrants(grants) -> grants proxy, wrapGate(gate) -> gate proxy (owner only).
local function env(s: any, opts: any?): any
	local o = opts or {}
	local inv, newPlayer = s.newVendor()
	local gate = s.gate.new(ctxFor(s, o.width, o.height, o.footprints))
	inv.setCapacityGate(gate)
	local grants = s.grants.new({
		inventory = inv,
		gate = gate,
		itemKnown = function(itemId: string): boolean
			return s.items[itemId] ~= nil
		end,
	})
	local p = newPlayer(64)
	local world = { loaded = true, alive = true, held = nil :: string?, mode = "normal", starters = {} }
	local warnings: { string } = {}
	local core = s.core.create(o.cfg)
	local ownerGrants = if o.wrapGrants then o.wrapGrants(grants) else grants
	local ownerGate = if o.wrapGate then o.wrapGate(gate) else gate
	-- S5b: onChanged calls are counted in changes (o.noHook omits the hook, o.hookRaises raises).
	local changes = { n = 0 }
	local hook = nil
	if not o.noHook then
		hook = function(_: any)
			changes.n += 1
			if o.hookRaises then
				error("hook boom")
			end
		end
	end
	-- ADR 0027 slice 3a: the pieces the observer was told about; e.check compares them with the slots.
	local told: { [string]: any } = {}
	local parked = { n = 0 }
	local eq = s.equip.new({
		observer = {
			worn = function(_: any, _kind: string, deltas: { [string]: number })
				for itemId, delta in deltas do
					local n = (told[itemId] or 0) + delta
					told[itemId] = if n ~= 0 then n else nil
				end
				if o.hookRaises then
					error("observer boom")
				end
			end,
			limbo = function(_: any, _itemId: string)
				parked.n += 1
			end,
		},
		onChanged = hook,
		grants = ownerGrants,
		gate = ownerGate,
		defs = s.items,
		equipmentCore = core,
		isLoaded = function(_)
			return world.loaded
		end,
		isAlive = function(_)
			return world.alive
		end,
		heldWeaponId = function(_)
			return world.held
		end,
		mode = function()
			return world.mode
		end,
		isStarter = function(entry: any): boolean
			return world.starters[entry.itemId] == true
		end,
		warn = function(text: string)
			table.insert(warnings, text)
		end,
	})
	local ids = allIds(s)
	local e: any = {
		inv = inv,
		gate = gate,
		grants = grants,
		p = p,
		world = world,
		warnings = warnings,
		eq = eq,
		changes = changes,
	}
	-- Ledger invariant plus "never equipped and in the grid at once".
	function e.check(label: string)
		local ok = gate.checkInvariant(p, function(id: string)
			return inv.getQty(p, id)
		end, ids)
		expect(ok, label .. ": vendor count differs from the grid total")
		local left = table.clone(told)
		for _, v in eq.view(p) do
			left[v.itemId] = (left[v.itemId] or 0) - 1
		end
		for itemId, n in left do
			expect(n == 0, label .. ": the observer misses a change of " .. itemId)
		end
		expect(parked.n >= #eq.limbo(p), label .. ": the observer misses a limbo entry")
		for _, v in eq.view(p) do
			expect(
				gate.stackOf(p, v.instanceId) == nil,
				label .. ": " .. v.instanceId .. " equipped and in the grid"
			)
		end
	end
	function e.add(itemId: string): string
		local before: { [string]: boolean } = {}
		for _, st in gate.view(p).stacks do
			before[st.instanceId] = true
		end
		expect(inv.add(p, itemId, 1), "add " .. itemId)
		for _, st in gate.view(p).stacks do
			if not before[st.instanceId] and st.itemId == itemId then
				return st.instanceId
			end
		end
		error("no new stack for " .. itemId)
	end
	function e.slot(slot: string): string?
		for _, v in eq.view(p) do
			if v.slot == slot then
				return v.instanceId
			end
		end
		return nil
	end
	function e.warned(needle: string): boolean
		for _, w in warnings do
			if string.find(w, needle, 1, true) then
				return true
			end
		end
		return false
	end
	return e
end

-- Proxy with selected functions replaced.
local function proxy(base: any, replace: { [string]: any }): any
	local out = table.clone(base)
	for k, v in replace do
		out[k] = v
	end
	return out
end

local cases: { Case } = {
	{
		name = "S2b-2a new asserts every dependency",
		run = function(s)
			local e = env(s)
			local full: any = {
				grants = e.grants,
				gate = e.gate,
				defs = s.items,
				equipmentCore = s.core.create(nil),
				isLoaded = function()
					return true
				end,
				isAlive = function()
					return true
				end,
				heldWeaponId = function()
					return nil
				end,
				mode = function()
					return "normal"
				end,
				isStarter = function()
					return false
				end,
				warn = function() end,
			}
			expect(pcall(s.equip.new, full), "complete deps accepted")
			for key in full do
				local partial = table.clone(full)
				partial[key] = nil
				expect(not pcall(s.equip.new, partial), "missing " .. key .. " must assert")
			end
			for _, name in { "takeEntry", "insertEntry" } do
				local partial = table.clone(full)
				partial.grants = proxy(e.grants, { [name] = false })
				expect(not pcall(s.equip.new, partial), "missing grants." .. name)
			end
			for _, name in { "stackOf", "canSwap", "touch", "snapshot", "restore" } do
				local partial = table.clone(full)
				partial.gate = proxy(e.gate, { [name] = false })
				expect(not pcall(s.equip.new, partial), "missing gate." .. name)
			end
			expect(not pcall(s.equip.new, nil), "nil deps")
		end,
	},
	{
		name = "S2b-2a equip into an empty slot, unequip back: same id, revision bumps, ledger after every step",
		run = function(s)
			local e = env(s)
			local p, gate, inv, eq = e.p, e.gate, e.inv, e.eq
			local cap = e.add("LeatherCap")
			e.check("seed")
			local rev = gate.revision(p)
			local ok, code = eq.equip(p, cap)
			expect(ok == true and code == nil, "equip ok, got " .. tostring(code))
			e.check("after equip")
			expect(e.slot("head") == cap, "cap on the head")
			expect(inv.getQty(p, "LeatherCap") == 0 and gate.stackOf(p, cap) == nil, "cap left the grid")
			expect(gate.revision(p) > rev, "equip bumps the revision")
			local view = eq.view(p)
			expect(#view == 1 and view[1].itemId == "LeatherCap" and view[1].slot == "head", "view")
			rev = gate.revision(p)
			local ok2, code2 = eq.unequip(p, "head")
			expect(ok2 == true and code2 == nil, "unequip ok, got " .. tostring(code2))
			e.check("after unequip")
			expect(e.slot("head") == nil and gate.stackOf(p, cap) ~= nil, "same id back in the grid")
			expect(inv.getQty(p, "LeatherCap") == 1, "count back")
			expect(gate.revision(p) > rev, "unequip bumps the revision")
		end,
	},
	{
		name = "S2b-2a request codes: bad ids, unknown, Tool, wrong slot, bad slot, empty unequip",
		run = function(s)
			local e = env(s)
			local p, eq = e.p, e.eq
			local cap = e.add("LeatherCap")
			local sword = e.add("OldSword")
			e.check("seed")
			local function rejects(okv: any, code: any, want: string, label: string)
				expect(
					okv == false and code == want,
					label .. ": want " .. want .. ", got " .. tostring(code)
				)
				e.check(label)
			end
			local a, b = eq.equip(p, 5)
			rejects(a, b, "bad_request", "non-string id")
			a, b = eq.equip(p, "")
			rejects(a, b, "bad_request", "empty id")
			a, b = eq.equip(p, string.rep("x", 65))
			rejects(a, b, "bad_request", "long id")
			a, b = eq.equip(p, "nope")
			rejects(a, b, "not_found", "unknown id")
			a, b = eq.equip(p, sword, "tool")
			rejects(a, b, "not_allowed", "a weapon is no tool")
			a, b = eq.equip(p, cap, "chest")
			rejects(a, b, "not_allowed", "wrong slot")
			a, b = eq.equip(p, cap, "tail")
			rejects(a, b, "bad_request", "bad slot")
			a, b = eq.unequip(p, "head")
			rejects(a, b, "not_found", "empty slot")
			a, b = eq.unequip(p, "tail")
			rejects(a, b, "bad_request", "bad unequip slot")
			expect(#eq.view(p) == 0 and e.gate.stackOf(p, cap) ~= nil, "nothing moved")
		end,
	},
	{
		name = "S2b-2a not loaded -> unavailable; dead -> not_allowed (equip and unequip); nothing moves",
		run = function(s)
			local e = env(s)
			local p, eq, world = e.p, e.eq, e.world
			local cap = e.add("LeatherCap")
			local boots = e.add("TravelBoots")
			expect(eq.equip(p, boots), "boots on")
			e.check("boots")
			world.loaded = false
			local a, b = eq.equip(p, cap)
			expect(a == false and b == "unavailable", "not loaded equip, got " .. tostring(b))
			a, b = eq.unequip(p, "feet")
			expect(a == false and b == "unavailable", "not loaded unequip, got " .. tostring(b))
			e.check("not loaded")
			world.loaded = true
			world.alive = false
			a, b = eq.equip(p, cap)
			expect(a == false and b == "not_allowed", "dead equip, got " .. tostring(b))
			a, b = eq.unequip(p, "feet")
			expect(a == false and b == "not_allowed", "dead unequip, got " .. tostring(b))
			e.check("dead")
			expect(e.slot("feet") == boots and e.slot("head") == nil, "state unchanged")
			expect(e.gate.stackOf(p, cap) ~= nil, "cap still in the grid")
		end,
	},
	{
		name = "equipArrived: works without a living character, only while loaded and only into an empty slot",
		run = function(s)
			local e = env(s)
			local p, eq, world = e.p, e.eq, e.world
			local cap = e.add("LeatherCap")
			world.alive = false
			world.loaded = false
			local a, b = eq.equipArrived(p, cap, "head")
			expect(a == false and b == "unavailable", "not loaded, got " .. tostring(b))
			world.loaded = true
			expect(eq.equip(p, cap, "head") == false, "the player command still needs a living character")
			a, b = eq.equipArrived(p, cap, nil)
			expect(a == false and b == "bad_request", "a slot is required, got " .. tostring(b))
			a, b = eq.equipArrived(p, cap, "chest")
			expect(a == false and b == "not_allowed", "wrong slot, got " .. tostring(b))
			e.check("refusals")
			expect(eq.equipArrived(p, cap, "head") == true and e.slot("head") == cap, "worn")
			e.check("equipped")
			local helm = e.add("IronHelm")
			a, b = eq.equipArrived(p, helm, "head")
			expect(a == false and b == "not_allowed", "occupied, got " .. tostring(b))
			expect(e.slot("head") == cap and e.gate.stackOf(p, helm) ~= nil, "nothing is displaced")
			world.held = "ElderStaff"
			local shield = e.add("WoodenShield")
			expect(eq.equipArrived(p, shield, "offhand") == false, "the two-handed rule holds")
			expect(e.gate.stackOf(p, shield) ~= nil, "the shield stays in the backpack")
			e.check("end")
		end,
	},
	{
		name = "equipArrived: a starter piece makes room and goes into the grid; reconcileReplace can keep slots",
		run = function(s)
			local e = env(s)
			local p, eq = e.p, e.eq
			local sword, dagger = e.add("OldSword"), e.add("DaggerBanditBoot")
			expect(eq.equip(p, sword, "weapon1") == true, "starter worn")
			local ok, code = eq.equipArrived(p, dagger, "weapon1")
			expect(ok == false and code == "not_allowed", "no starter: nothing is displaced")
			e.world.starters.OldSword = true
			expect(eq.equipArrived(p, dagger, "weapon1") == true and e.slot("weapon1") == dagger, "swapped")
			expect(e.gate.stackOf(p, sword) ~= nil, "same id in the grid")
			e.check("swap")
			expect(eq.equip(p, sword, "weapon2") == true, "second slot")
			local out = eq.reconcileReplace(p, { weapon2 = true })
			expect(#out == 1 and out[1].instanceId == dagger, "only the other one leaves")
			expect(e.slot("weapon2") == sword and e.slot("weapon1") == nil, "kept")
			local changes = e.changes.n
			expect(#eq.reconcileReplace(p, { weapon2 = true }) == 0 and e.changes.n == changes, "no change")
			expect(eq.unequip(p, "weapon2") == true and e.gate.stackOf(p, sword) ~= nil, "still one item")
			e.check("end")
		end,
	},
	{
		name = "takeWorn: exactly one worn piece leaves with a basket; refusals change nothing",
		run = function(s)
			local e = env(s)
			local p, eq, world = e.p, e.eq, e.world
			local first, second, cap = e.add("SpearHuman"), e.add("SpearHuman"), e.add("LeatherCap")
			expect(
				eq.equip(p, first, "weapon1") and eq.equip(p, second, "weapon2") and eq.equip(p, cap),
				"worn"
			)
			local spare = e.add("SpearHuman")
			local rev, changes = e.gate.revision(p), e.changes.n
			local function refused(id: any, want: string, label: string)
				local ok, code, basket = eq.takeWorn(p, id)
				expect(ok == false and code == want and basket == nil, label .. ": got " .. tostring(code))
				expect(
					e.slot("weapon1") == first and e.slot("weapon2") == second and e.slot("head") == cap,
					label .. ": all still worn"
				)
				expect(e.gate.revision(p) == rev and e.changes.n == changes, label .. ": no state write")
				e.check(label)
			end
			refused("nope", "not_found", "unknown id")
			refused(nil, "not_found", "no id")
			refused(spare, "not_found", "a grid stack")
			world.loaded = false
			refused(second, "unavailable", "not loaded")
			world.loaded = true
			world.starters.SpearHuman = true
			refused(second, "not_allowed", "starter piece")
			world.starters.SpearHuman = nil
			local ok, code, basket = eq.takeWorn(p, second)
			expect(ok == true and code == nil, "taken, got " .. tostring(code))
			expect(
				basket.itemId == "SpearHuman" and basket.count == 1 and next(basket.extras) == nil,
				"basket"
			)
			expect(e.slot("weapon2") == nil, "its slot is empty")
			expect(e.slot("weapon1") == first and e.slot("head") == cap, "the other slots are untouched")
			expect(e.inv.getQty(p, "SpearHuman") == 1 and e.gate.stackOf(p, spare) ~= nil, "nor the grid")
			expect(e.gate.revision(p) > rev and e.changes.n == changes + 1, "one state write")
			e.check("taken")
			expect(eq.takeWorn(p, second) == false, "only once")
		end,
	},
	{
		name = "takeWorn: a piece with extras stays worn; an unreadable starter rule refuses",
		run = function(s)
			local e = env(s)
			local p, eq = e.p, e.eq
			expect(
				e.grants.insertEntry(
					p,
					{ instanceId = "x1", itemId = "SpearHuman", quantity = 1, secured = false, wear = 3 }
				),
				"with extras"
			)
			expect(eq.equip(p, "x1", "weapon1"), "worn")
			local ok, code = eq.takeWorn(p, "x1")
			expect(ok == false and code == "not_allowed" and e.slot("weapon1") == "x1", "extras")
			local plain = e.add("SpearHuman")
			expect(eq.equip(p, plain, "weapon2"), "worn")
			e.world.starters = nil -- isStarter raises
			ok, code = eq.takeWorn(p, plain)
			expect(ok == false and code == "not_allowed" and e.slot("weapon2") == plain, "fail closed")
			e.world.starters = {}
			expect(eq.takeWorn(p, plain) == true, "control")
		end,
	},
	{
		name = "S2b-2a secured stack refused with not_allowed before anything moves",
		run = function(s)
			local e = env(s, {
				wrapGate = function(gate: any)
					return proxy(gate, {
						stackOf = function(player: any, id: string)
							local st = gate.stackOf(player, id)
							if st ~= nil then
								st.secured = true
							end
							return st
						end,
					})
				end,
			})
			local cap = e.add("LeatherCap")
			local rev = e.gate.revision(e.p)
			local a, b = e.eq.equip(e.p, cap)
			expect(a == false and b == "not_allowed", "secured, got " .. tostring(b))
			e.check("secured")
			expect(e.gate.stackOf(e.p, cap) ~= nil and e.gate.revision(e.p) == rev, "untouched")
		end,
	},
	{
		name = "S2b-2a two-handed: a held staff blocks the offhand; a one-handed sword does not",
		run = function(s)
			local e = env(s)
			local p, eq, world = e.p, e.eq, e.world
			local shield = e.add("WoodenShield")
			world.held = "ElderStaff"
			local a, b = eq.equip(p, shield)
			expect(a == false and b == "not_allowed", "two_handed -> not_allowed, got " .. tostring(b))
			e.check("blocked")
			expect(e.gate.stackOf(p, shield) ~= nil and e.slot("offhand") == nil, "shield stays in the grid")
			world.held = "OldSword"
			expect(eq.equip(p, shield), "one-handed sword allows the shield")
			e.check("shield on")
			expect(e.slot("offhand") == shield, "shield equipped")
			-- Configurable: with the rule off the staff no longer blocks.
			local e2 = env(s, { cfg = { twoHandedBlocksOffhand = false } })
			local shield2 = e2.add("WoodenShield")
			e2.world.held = "ElderStaff"
			expect(e2.eq.equip(e2.p, shield2), "rule off: staff does not block")
			e2.check("rule off")
		end,
	},
	{
		name = "S2b-2a swap: displaced piece returns with the same id and extras; state written last",
		run = function(s)
			local e = env(s)
			local p, eq, gate, grants = e.p, e.eq, e.gate, e.grants
			expect(
				grants.insertEntry(
					p,
					{ instanceId = "capX", itemId = "LeatherCap", quantity = 1, secured = false, wear = 3 }
				),
				"seed cap with extras"
			)
			local helm = e.add("IronHelm")
			e.check("seed")
			expect(eq.equip(p, "capX"), "cap on")
			e.check("cap on")
			local a, b = eq.equip(p, helm)
			expect(a == true and b == nil, "swap ok, got " .. tostring(b))
			e.check("swapped")
			expect(e.slot("head") == helm, "helm on the head")
			local back = gate.stackOf(p, "capX")
			expect(back ~= nil and back.extras.wear == 3, "cap back with id and extras")
			expect(e.inv.getQty(p, "LeatherCap") == 1 and e.inv.getQty(p, "IronHelm") == 0, "counts")
		end,
	},
	{
		name = "S2b-2a full: swap precheck refuses with full (nothing moves); unequip into a full grid refuses",
		run = function(s)
			-- Grid-only footprint override: the helm is 1x1, the cap stays 2x2.
			local small = table.clone(s.items.IronHelm)
			small.width = 1
			small.height = 1
			local e = env(s, { width = 2, height = 2, footprints = { IronHelm = small } })
			local p, eq, gate, inv = e.p, e.eq, e.gate, e.inv
			local cap = e.add("LeatherCap")
			expect(eq.equip(p, cap), "cap on (grid now empty)")
			e.check("cap on")
			local helm = e.add("IronHelm")
			expect(inv.add(p, "Bread", 30), "three bread stacks fill the rest")
			e.check("filled")
			local rev = gate.revision(p)
			local a, b = eq.equip(p, helm)
			expect(a == false and b == "full", "swap full, got " .. tostring(b))
			e.check("swap refused")
			expect(
				gate.revision(p) == rev and e.slot("head") == cap and gate.stackOf(p, helm) ~= nil,
				"nothing moved"
			)
			a, b = eq.unequip(p, "head")
			expect(a == false and b == "full", "unequip full, got " .. tostring(b))
			e.check("unequip refused")
			expect(gate.revision(p) == rev and e.slot("head") == cap, "cap stays equipped")
		end,
	},
	{
		name = "S2b-2a swap rollback: displaced insert fails or raises -> target re-inserted, snapshot restored",
		run = function(s)
			for _, mode in { "fail", "raise" } do
				local fired, armed = false, false
				local e = env(s, {
					wrapGrants = function(g: any)
						return proxy(g, {
							insertEntry = function(player: any, entry: any)
								if entry.itemId == "LeatherCap" and not fired and armed then
									fired = true
									if mode == "raise" then
										error("boom")
									end
									return false, "unavailable"
								end
								return g.insertEntry(player, entry)
							end,
						})
					end,
				})
				local p, eq, gate = e.p, e.eq, e.gate
				local cap = e.add("LeatherCap")
				local helm = e.add("IronHelm")
				expect(eq.equip(p, cap), mode .. ": cap on")
				e.check(mode .. ": cap on")
				local before = gate.view(p)
				armed = true
				local a, b = eq.equip(p, helm)
				armed = false
				expect(fired, mode .. ": fault injected")
				expect(a == false and b == "unavailable", mode .. ": unavailable, got " .. tostring(b))
				e.check(mode .. ": rolled back")
				expect(e.slot("head") == cap, mode .. ": cap still equipped (state not written)")
				expect(
					gate.stackOf(p, helm) ~= nil and e.inv.getQty(p, "IronHelm") == 1,
					mode .. ": helm back"
				)
				local after = gate.view(p)
				expect(
					#after.stacks == #before.stacks
						and after.stacks[1].x == before.stacks[1].x
						and after.stacks[1].y == before.stacks[1].y,
					mode .. ": layout restored"
				)
				expect(#eq.limbo(p) == 0, mode .. ": no limbo")
			end
		end,
	},
	{
		name = "S2b-2a double failure: target kept in limbo with an UNKNOWN warning, never discarded",
		run = function(s)
			local armed = false
			local e = env(s, {
				wrapGrants = function(g: any)
					return proxy(g, {
						insertEntry = function(player: any, entry: any)
							if armed then
								return false, "unavailable"
							end
							return g.insertEntry(player, entry)
						end,
					})
				end,
			})
			local p, eq, gate = e.p, e.eq, e.gate
			local cap = e.add("LeatherCap")
			local helm = e.add("IronHelm")
			expect(eq.equip(p, cap), "cap on")
			armed = true
			local a, b = eq.equip(p, helm)
			armed = false
			expect(a == false and b == "unavailable", "unavailable, got " .. tostring(b))
			-- The snapshot must NOT be restored (the vendor no longer holds the helm).
			e.check("after double failure")
			expect(gate.stackOf(p, helm) == nil and e.inv.getQty(p, "IronHelm") == 0, "helm out of the grid")
			expect(e.slot("head") == cap, "cap still equipped")
			expect(e.warned("UNKNOWN"), "UNKNOWN warning")
			local limbo = eq.limbo(p)
			expect(
				#limbo == 1 and limbo[1].instanceId == helm and limbo[1].itemId == "IronHelm",
				"helm in limbo"
			)
			local taken = eq.takeLimbo(p)
			expect(#taken == 1 and #eq.limbo(p) == 0, "takeLimbo hands it on once")
		end,
	},
	{
		name = "S2b-2a raises: take raising after removal is undone; unequip raising after insert takes it back",
		run = function(s)
			local armTake, armInsert = false, false
			local e = env(s, {
				wrapGrants = function(g: any)
					return proxy(g, {
						takeEntry = function(player: any, id: any)
							local r, c = g.takeEntry(player, id)
							if armTake then
								error("take boom")
							end
							return r, c
						end,
						insertEntry = function(player: any, entry: any)
							local r, c = g.insertEntry(player, entry)
							if armInsert then
								error("insert boom")
							end
							return r, c
						end,
					})
				end,
			})
			local p, eq, gate = e.p, e.eq, e.gate
			local cap = e.add("LeatherCap")
			armTake = true
			local a, b = eq.equip(p, cap)
			armTake = false
			expect(a == false and b == "unavailable", "take raise -> unavailable, got " .. tostring(b))
			e.check("take raise")
			expect(
				gate.stackOf(p, cap) ~= nil and e.slot("head") == nil,
				"cap back in the grid, not equipped"
			)
			expect(e.changes.n == 0, "S5b: take-raise rollback does not notify")
			expect(eq.equip(p, cap), "cap on")
			e.check("cap on")
			armInsert = true
			a, b = eq.unequip(p, "head")
			armInsert = false
			expect(a == false and b == "unavailable", "insert raise -> unavailable, got " .. tostring(b))
			e.check("unequip raise")
			expect(e.slot("head") == cap and gate.stackOf(p, cap) == nil, "cap still equipped only")
			expect(e.changes.n == 1, "S5b: unequip-raise undo does not notify, got " .. e.changes.n)
		end,
	},
	{
		name = "S2b-2a death normal: everything kept, empty basket, no revision bump",
		run = function(s)
			local e = env(s)
			local p, eq = e.p, e.eq
			expect(eq.equip(p, e.add("LeatherCap")) and eq.equip(p, e.add("LeatherJerkin")), "two pieces on")
			e.check("on")
			local rev = e.gate.revision(p)
			e.world.alive = false
			local basket = eq.deathDrop(p)
			expect(next(basket) == nil, "normal keeps everything")
			expect(#eq.view(p) == 2 and e.gate.revision(p) == rev, "state and revision unchanged")
			e.check("normal death")
		end,
	},
	{
		name = "S2b-2a death hardcore: non-starter pieces dropped, starter kept, idempotent, works while dead",
		run = function(s)
			local e = env(s)
			local p, eq, world, grants = e.p, e.eq, e.world, e.grants
			expect(
				grants.insertEntry(
					p,
					{ instanceId = "glv", itemId = "LeatherGloves", quantity = 1, secured = false, wear = 2 }
				),
				"gloves with extras"
			)
			local cap = e.add("LeatherCap")
			expect(
				eq.equip(p, cap) and eq.equip(p, e.add("LeatherJerkin")) and eq.equip(p, "glv"),
				"three on"
			)
			e.check("on")
			world.mode = "hardcore"
			world.starters.LeatherCap = true
			world.alive = false
			local rev = e.gate.revision(p)
			local basket = eq.deathDrop(p)
			expect(
				basket.LeatherJerkin == 1 and basket.LeatherGloves == 1 and basket.LeatherCap == nil,
				"basket"
			)
			local count = 0
			for _ in basket do
				count += 1
			end
			expect(count == 2, "only two ids")
			expect(#eq.view(p) == 1 and e.slot("head") == cap, "starter cap kept")
			expect(e.gate.revision(p) > rev, "touched")
			expect(e.warned("extras"), "extras stripped with a warning")
			e.check("hardcore death")
			rev = e.gate.revision(p)
			local again = eq.deathDrop(p)
			expect(next(again) == nil and e.gate.revision(p) == rev, "second call: empty, no bump")
			e.check("idempotent")
		end,
	},
	{
		name = "S2b-2a reconcileReplace returns every piece and clears; forget clears state and limbo",
		run = function(s)
			local e = env(s)
			local p, eq = e.p, e.eq
			local cap = e.add("LeatherCap")
			local ring = e.add("CopperRing")
			expect(eq.equip(p, cap) and eq.equip(p, ring), "on")
			local out = eq.reconcileReplace(p)
			expect(#out == 2, "two pieces returned")
			expect(
				out[1].slot == "head" and out[1].instanceId == cap and out[2].slot == "ring1",
				"slot order"
			)
			expect(#eq.view(p) == 0 and #eq.reconcileReplace(p) == 0, "cleared")
			expect(eq.equip(p, e.add("TravelBoots")), "boots")
			eq.forget(p)
			expect(#eq.view(p) == 0 and #eq.limbo(p) == 0, "forgotten")
		end,
	},
	{
		name = "S2b-2a grants.takeEntry: a failed count check restores the grid only if putBack succeeded",
		run = function(s)
			local function fakeEnv(addOk: boolean)
				local log = { restores = 0, warnings = {} :: { string } }
				local inventory = {
					add = function()
						return addOk
					end,
					-- The vendor "removes" but the count does not move: the count check fails.
					remove = function()
						return true
					end,
					getQty = function()
						return 1
					end,
					clearAll = function() end,
					canAccept = function()
						return true
					end,
				}
				local gate = {
					fitCount = function()
						return 0
					end,
					canAcceptBasket = function()
						return true
					end,
					addOrder = function()
						return {}
					end,
					loadSplit = function()
						return {}, {}
					end,
					snapshot = function()
						return {}
					end,
					restore = function()
						log.restores += 1
					end,
					checkInvariant = function()
						return true, {}
					end,
					stackOf = function()
						return { itemId = "LeatherCap", quantity = 1, secured = false, extras = {} }
					end,
				}
				local grants = s.grants.new({
					inventory = inventory,
					gate = gate,
					itemKnown = function()
						return true
					end,
					warn = function(t: string)
						table.insert(log.warnings, t)
					end,
				})
				return grants, log
			end
			local g1, log1 = fakeEnv(false)
			local r1, c1 = g1.takeEntry({}, "c1")
			expect(r1 == false and c1 == "unavailable", "unavailable")
			expect(log1.restores == 0, "no restore when putBack failed")
			local unknown = false
			for _, w in log1.warnings do
				unknown = unknown or string.find(w, "UNKNOWN", 1, true) ~= nil
			end
			expect(unknown, "UNKNOWN warning")
			local g2, log2 = fakeEnv(true)
			local r2, c2 = g2.takeEntry({}, "c1")
			expect(r2 == false and c2 == "unavailable", "unavailable (control)")
			expect(log2.restores == 1, "restore after a successful putBack")
		end,
	},
	{
		name = "S2b-2b fix: a displaced insert refused as duplicate never takes the other grid stack back out",
		run = function(s)
			local e = env(s, {
				wrapGate = function(gate: any)
					return proxy(gate, {
						canSwap = function()
							return true
						end,
					})
				end,
			})
			local p, eq, gate, grants, inv = e.p, e.eq, e.gate, e.grants, e.inv
			local function cap(): any
				return { instanceId = "dup", itemId = "LeatherCap", quantity = 1, secured = false }
			end
			expect(grants.insertEntry(p, cap()), "seed cap dup")
			expect(eq.equip(p, "dup"), "cap dup on")
			-- Inconsistent world on purpose: another grid stack carries the equipped id.
			expect(grants.insertEntry(p, cap()), "second cap with the same id in the grid")
			local helm = e.add("IronHelm")
			local a, b = eq.equip(p, helm)
			expect(a == false and b == "unavailable", "duplicate -> unavailable, got " .. tostring(b))
			expect(
				gate.stackOf(p, "dup") ~= nil and inv.getQty(p, "LeatherCap") == 1,
				"grid stack dup untouched"
			)
			expect(gate.stackOf(p, helm) ~= nil and inv.getQty(p, "IronHelm") == 1, "helm back in the grid")
			expect(e.slot("head") == "dup" and #eq.limbo(p) == 0, "cap still equipped, no limbo")
			local ok = gate.checkInvariant(p, function(id: string)
				return inv.getQty(p, id)
			end, allIds(s))
			expect(ok, "ledger invariant")
		end,
	},
	{
		name = "S2b-2b fix: swap precheck maps only capacity codes to full; duplicate-id/bad-entry -> unavailable",
		run = function(s)
			local wanted: { [string]: string } =
				{ ["duplicate-id"] = "unavailable", ["bad-entry"] = "unavailable", full = "full" }
			for code: string, want: string in wanted do
				local e = env(s, {
					wrapGate = function(gate: any)
						return proxy(gate, {
							canSwap = function()
								return false, code
							end,
						})
					end,
				})
				local p, eq, gate = e.p, e.eq, e.gate
				local cap = e.add("LeatherCap")
				local helm = e.add("IronHelm")
				expect(eq.equip(p, cap), code .. ": cap on")
				local rev = gate.revision(p)
				local a, b = eq.equip(p, helm)
				expect(a == false and b == want, code .. ": want " .. want .. ", got " .. tostring(b))
				e.check(code)
				expect(gate.revision(p) == rev and e.slot("head") == cap, code .. ": nothing moved")
				expect(gate.stackOf(p, helm) ~= nil, code .. ": helm in the grid")
				if want == "unavailable" then
					expect(e.warned(code), code .. ": warned")
				end
			end
		end,
	},
	{
		name = "S2b-2b fix: take raising with an unreadable grid parks the entry in limbo (UNKNOWN)",
		run = function(s)
			local broken = false
			local e = env(s, {
				wrapGrants = function(g: any)
					return proxy(g, {
						takeEntry = function(player: any, id: any)
							local r, c = g.takeEntry(player, id)
							if r ~= false then
								broken = true
								error("take boom")
							end
							return r, c
						end,
					})
				end,
				wrapGate = function(gate: any)
					return proxy(gate, {
						stackOf = function(player: any, id: string)
							if broken then
								error("grid unreadable")
							end
							return gate.stackOf(player, id)
						end,
					})
				end,
			})
			local p, eq, gate = e.p, e.eq, e.gate
			local cap = e.add("LeatherCap")
			local a, b = eq.equip(p, cap)
			broken = false
			expect(a == false and b == "unavailable", "unavailable, got " .. tostring(b))
			e.check("after take raise")
			expect(gate.stackOf(p, cap) == nil and e.slot("head") == nil, "cap in neither place")
			local limbo = eq.limbo(p)
			expect(#limbo == 1 and limbo[1].instanceId == cap, "cap parked in limbo")
			expect(e.warned("UNKNOWN"), "UNKNOWN warning")
		end,
	},
	{
		name = "S2b-2b fix: unequip raising with an unreadable grid parks the piece in limbo",
		run = function(s)
			local armed = false
			local e = env(s, {
				wrapGrants = function(g: any)
					return proxy(g, {
						insertEntry = function(player: any, entry: any)
							if armed then
								error("insert boom")
							end
							return g.insertEntry(player, entry)
						end,
					})
				end,
				wrapGate = function(gate: any)
					return proxy(gate, {
						stackOf = function(player: any, id: string)
							if armed then
								error("grid unreadable")
							end
							return gate.stackOf(player, id)
						end,
					})
				end,
			})
			local p, eq, gate = e.p, e.eq, e.gate
			local cap = e.add("LeatherCap")
			expect(eq.equip(p, cap), "cap on")
			armed = true
			local a, b = eq.unequip(p, "head")
			armed = false
			expect(a == false and b == "unavailable", "unavailable, got " .. tostring(b))
			e.check("after unequip raise")
			expect(
				e.slot("head") == nil and gate.stackOf(p, cap) == nil,
				"cap left the slot, not in the grid"
			)
			local limbo = eq.limbo(p)
			expect(#limbo == 1 and limbo[1].instanceId == cap, "cap parked in limbo")
			expect(e.warned("UNKNOWN"), "UNKNOWN warning")
		end,
	},
	{
		name = "S2b-2c weaponAllowed: staff refused with a worn shield, sword and non-offhand states allowed",
		run = function(s)
			local e = env(s)
			local p, eq = e.p, e.eq
			expect(eq.weaponAllowed(p, "ElderStaff") == true, "nothing worn: staff allowed")
			local shield = e.add("WoodenShield")
			expect(eq.equip(p, shield), "shield on")
			local ok, code = eq.weaponAllowed(p, "ElderStaff")
			expect(ok == false and code == "offhand_blocked", "staff refused, got " .. tostring(code))
			expect(eq.weaponAllowed(p, "OldSword") == true, "one-handed sword allowed")
			expect(eq.unequip(p, "offhand"), "shield off")
			expect(eq.weaponAllowed(p, "ElderStaff") == true, "shield off: staff allowed")
			e.check("weaponAllowed")
			local e2 = env(s, { cfg = { twoHandedBlocksOffhand = false } })
			expect(e2.eq.equip(e2.p, e2.add("WoodenShield")), "shield on (rule off)")
			expect(e2.eq.weaponAllowed(e2.p, "ElderStaff") == true, "rule off: staff allowed")
		end,
	},
	{
		name = "S2b-2c weaponAllowed: a non-string id or a raising core allows with a warning",
		run = function(s)
			local e = env(s)
			expect(e.eq.weaponAllowed(e.p, 5) == true, "non-string id allowed")
			expect(e.warned("non-string"), "non-string warned")
			local function noop(): any
				return nil
			end
			local warned = 0
			local raising = s.equip.new({
				grants = { takeEntry = noop, insertEntry = noop },
				gate = { stackOf = noop, canSwap = noop, touch = noop, snapshot = noop, restore = noop },
				defs = {},
				equipmentCore = {
					new = function(): any
						return { slots = {} }
					end,
					planEquip = noop,
					planUnequip = noop,
					deathOutcome = noop,
					SLOT_ORDER = {},
					weaponConflict = function(): any
						error("boom")
					end,
				},
				isLoaded = noop,
				isAlive = noop,
				heldWeaponId = noop,
				mode = function()
					return "normal"
				end,
				isStarter = noop,
				warn = function(_: string)
					warned += 1
				end,
			})
			expect(raising.weaponAllowed({}, "ElderStaff") == true, "raising core allows")
			expect(warned == 1, "raising core warned once")
		end,
	},
	{
		name = "S2b-2c guards: Hotbar checks before Fire/EquipTool; Server backstop is deferred, disconnected, counts unchanged",
		run = function(s)
			local hotbar = s.read("src/server/EldoriaHotbar.server.luau")
			local server = s.read("src/server/EldoriaServer.server.luau")
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local function at(text: string, needle: string): number
				local i = string.find(text, needle, 1, true)
				expect(i ~= nil, "missing: " .. needle)
				return i :: number
			end
			local check = at(hotbar, "Port.weaponAllowed(player, piece.itemId)")
			expect(check < at(hotbar, "equipTool:Fire("), "check before equipTool:Fire")
			expect(check < at(hotbar, "humanoid:EquipTool("), "check before humanoid:EquipTool")
			expect(string.find(hotbar, "return\n", check, true) ~= nil, "refusal returns")
			expect(string.find(hotbar, "Two-handed weapon", 1, true), "refusal notifies")
			local guard = at(server, "character.ChildAdded:Connect(")
			local deferAt = at(server, "task.defer(function()")
			expect(
				guard < deferAt and deferAt < at(server, "humanoid:UnequipTools()"),
				"defer before unequip"
			)
			expect(string.find(server, "child.Parent ~= character", 1, true), "re-check parent")
			expect(
				string.find(server, "player.CharacterRemoving:Connect(", 1, true),
				"CharacterRemoving disconnect"
			)
			expect(
				string.find(server, "dropWeaponGuard(player)\n\tweaponNoticeAt[player] = nil", 1, true),
				"PlayerRemoving cleanup"
			)
			expect(
				string.find(server, "allowNotify(weaponNoticeAt, player, os.clock(), 1)", 1, true),
				"1 s throttle"
			)
			for _, needle in { "InventoryGate", "InventoryGrants", "EquipmentOwner" } do
				expect(not string.find(server, needle, 1, true), "server names " .. needle)
			end
			local _, binds = string.gsub(server, 'Instance.new%("BindableFunction"%)', "")
			-- The fourth is the Studio-only test enemy spawn of the weapon picker.
			expect(binds == 4, "four BindableFunctions")
			expect(
				string.find(port, "function Port.weaponAllowed(player, itemId)", 1, true),
				"Port.weaponAllowed"
			)
			for _, text in { hotbar, server, port } do
				for _, banned in { "SetAsync", "UpdateAsync", "RemoveAsync" } do
					expect(not string.find(text, banned, 1, true), "save write " .. banned)
				end
			end
		end,
	},
	{
		name = "S3 totalArmor: empty 0, shield 8, full set sums the defs, state change follows, per call",
		run = function(s)
			local e = env(s)
			expect(e.eq.totalArmor(e.p) == 0, "empty is 0")
			local shield = e.add("WoodenShield")
			expect(e.eq.equip(e.p, shield) == true, "equip shield")
			expect(e.eq.totalArmor(e.p) == s.items.WoodenShield.armor, "shield armor")
			local expected = s.items.WoodenShield.armor
			for _, id in
				{
					"LeatherCap",
					"LeatherJerkin",
					"PaddedTrousers",
					"TravelBoots",
					"LeatherGloves",
					"CopperRing",
					"WardAmulet",
				}
			do
				local inst = e.add(id)
				local ok, code = e.eq.equip(e.p, inst)
				expect(ok == true, "equip " .. id .. ": " .. tostring(code))
				expected += s.items[id].armor
			end
			expect(e.eq.totalArmor(e.p) == expected and expected > 0, "full set total")
			expect(e.eq.unequip(e.p, "offhand") == true, "unequip shield")
			expect(e.eq.totalArmor(e.p) == expected - s.items.WoodenShield.armor, "recomputed per call")
			expect(#e.warnings == 0, "no warnings on valid totals")
		end,
	},
	{
		name = "S3 totalArmor: a raising or invalid core answers 0 with a warning",
		run = function(s)
			local function noop(): any
				return nil
			end
			for _, bad in { "raise", "nan", "negative", "string" } do
				local warned = 0
				local owner = s.equip.new({
					grants = { takeEntry = noop, insertEntry = noop },
					gate = { stackOf = noop, canSwap = noop, touch = noop, snapshot = noop, restore = noop },
					defs = {},
					equipmentCore = {
						new = function(): any
							return { slots = {} }
						end,
						planEquip = noop,
						planUnequip = noop,
						deathOutcome = noop,
						SLOT_ORDER = {},
						totalArmor = function(): any
							if bad == "raise" then
								error("boom")
							elseif bad == "nan" then
								return 0 / 0
							elseif bad == "negative" then
								return -4
							end
							return "x"
						end,
					},
					isLoaded = noop,
					isAlive = noop,
					heldWeaponId = noop,
					mode = function()
						return "normal"
					end,
					isStarter = noop,
					warn = function(_: string)
						warned += 1
					end,
				})
				expect(owner.totalArmor({}) == 0, bad .. " -> 0")
				expect(warned == 1, bad .. " warned once")
			end
		end,
	},
	{
		name = "S5b onChanged: once per state write (equip, unequip, hardcore death, reconcileReplace, forget)",
		run = function(s)
			local e = env(s)
			local p, eq, world = e.p, e.eq, e.world
			local cap = e.add("LeatherCap")
			local jerkin = e.add("LeatherJerkin")
			expect(eq.equip(p, cap), "cap on")
			expect(e.changes.n == 1, "equip -> 1, got " .. e.changes.n)
			expect(eq.unequip(p, "head"), "cap off")
			expect(e.changes.n == 2, "unequip -> 2, got " .. e.changes.n)
			expect(eq.equip(p, cap) and eq.equip(p, jerkin), "two on")
			expect(e.changes.n == 4, "two equips -> 4, got " .. e.changes.n)
			-- Rejects write nothing and do not notify.
			eq.equip(p, "nope")
			eq.equip(p, 5)
			eq.unequip(p, "feet")
			eq.unequip(p, "tail")
			world.alive = false
			eq.equip(p, e.add("TravelBoots"))
			expect(e.changes.n == 4, "rejects -> unchanged, got " .. e.changes.n)
			-- Normal death keeps everything: no write, no call.
			eq.deathDrop(p)
			expect(e.changes.n == 4, "normal death -> unchanged")
			world.mode = "hardcore"
			local basket = eq.deathDrop(p)
			expect(basket.LeatherCap == 1 and basket.LeatherJerkin == 1, "hardcore drops both")
			expect(e.changes.n == 5, "hardcore death -> 5, got " .. e.changes.n)
			eq.deathDrop(p)
			expect(e.changes.n == 5, "idempotent death -> unchanged")
			world.alive = true
			world.mode = "normal"
			expect(eq.equip(p, e.add("CopperRing")), "ring on")
			expect(e.changes.n == 6, "equip -> 6")
			expect(#eq.reconcileReplace(p) == 1, "one piece returned")
			expect(e.changes.n == 7, "reconcileReplace -> 7, got " .. e.changes.n)
			expect(#eq.reconcileReplace(p) == 0, "empty reconcile")
			expect(e.changes.n == 7, "empty reconcile writes nothing -> unchanged")
			eq.forget(p)
			expect(e.changes.n == 8, "forget -> 8, got " .. e.changes.n)
			e.check("end")
		end,
	},
	{
		name = "S5b onChanged: never on rollbacks; once on the unequip raise path that writes the state",
		run = function(s)
			-- Swap rollback (displaced insert fails): state not written, no call.
			local armed = false
			local e = env(s, {
				wrapGrants = function(g: any)
					return proxy(g, {
						insertEntry = function(player: any, entry: any)
							if armed and entry.itemId == "LeatherCap" then
								return false, "unavailable"
							end
							return g.insertEntry(player, entry)
						end,
					})
				end,
			})
			local p, eq = e.p, e.eq
			local cap = e.add("LeatherCap")
			local helm = e.add("IronHelm")
			expect(eq.equip(p, cap), "cap on")
			expect(e.changes.n == 1, "one call")
			armed = true
			local a = eq.equip(p, helm)
			armed = false
			expect(a == false and e.slot("head") == cap, "swap rolled back")
			expect(e.changes.n == 1, "rollback -> unchanged, got " .. e.changes.n)
			e.check("rollback")

			-- Unequip raise with an unreadable grid: the forward write at the raise path notifies once.
			local armed2 = false
			local e2 = env(s, {
				wrapGrants = function(g: any)
					return proxy(g, {
						insertEntry = function(player: any, entry: any)
							if armed2 then
								error("insert boom")
							end
							return g.insertEntry(player, entry)
						end,
					})
				end,
				wrapGate = function(gate: any)
					return proxy(gate, {
						stackOf = function(player: any, id: string)
							if armed2 then
								error("grid unreadable")
							end
							return gate.stackOf(player, id)
						end,
					})
				end,
			})
			local cap2 = e2.add("LeatherCap")
			expect(e2.eq.equip(e2.p, cap2), "cap on")
			expect(e2.changes.n == 1, "one call")
			armed2 = true
			local b = e2.eq.unequip(e2.p, "head")
			armed2 = false
			expect(b == false and e2.slot("head") == nil, "slot cleared on the raise path")
			expect(e2.changes.n == 2, "raise-path write -> 2, got " .. e2.changes.n)
			e2.check("raise path")
		end,
	},
	{
		name = "S5b onChanged: a raising hook is warned and changes no result; absent is fine; non-function asserts",
		run = function(s)
			local e = env(s, { hookRaises = true })
			local p, eq = e.p, e.eq
			local cap = e.add("LeatherCap")
			local ok, code = eq.equip(p, cap)
			expect(ok == true and code == nil, "equip still ok")
			expect(e.slot("head") == cap and e.changes.n == 1, "state written, hook called")
			expect(e.warned("onChanged raised"), "warned")
			local ok2, code2 = eq.unequip(p, "head")
			expect(ok2 == true and code2 == nil and e.slot("head") == nil, "unequip still ok")
			eq.forget(p)
			expect(e.changes.n == 3, "forget called the hook")
			e.check("raising hook")

			local quiet = env(s, { noHook = true })
			local cap2 = quiet.add("LeatherCap")
			expect(quiet.eq.equip(quiet.p, cap2) and quiet.eq.unequip(quiet.p, "head"), "no hook works")
			quiet.eq.forget(quiet.p)
			expect(quiet.changes.n == 0 and not quiet.warned("onChanged"), "no calls without a hook")

			local noop = function(): any
				return nil
			end
			local base: any = {
				grants = { takeEntry = noop, insertEntry = noop },
				gate = { stackOf = noop, canSwap = noop, touch = noop, snapshot = noop, restore = noop },
				defs = {},
				equipmentCore = {
					new = noop,
					planEquip = noop,
					planUnequip = noop,
					deathOutcome = noop,
					SLOT_ORDER = {},
				},
				isLoaded = noop,
				isAlive = noop,
				heldWeaponId = noop,
				mode = noop,
				isStarter = noop,
				warn = noop,
			}
			expect(pcall(s.equip.new, base), "absent onChanged accepted")
			local bads: { any } = { true, "x", 5, {} }
			for _, bad in bads do
				local d = table.clone(base)
				d.onChanged = bad
				expect(not pcall(s.equip.new, d), "non-function onChanged asserts")
			end
		end,
	},
	{
		name = "S2b-2a EquipmentOwner source is pure: no services, yields, world objects, attributes or saves",
		run = function(s)
			local text = s.read("src/server/EquipmentOwner.luau")
			expect(string.sub(text, 1, 9) == "--!strict", "--!strict")
			for _, needle in
				{
					"require(",
					"game:",
					"game.",
					"GetService",
					"task.",
					"wait(",
					"coroutine",
					"Instance",
					"GetAttribute",
					"SetAttribute",
					"SetAsync",
					"UpdateAsync",
					"RemoveAsync",
					"RemoteEvent",
					"\r",
				}
			do
				expect(not string.find(text, needle, 1, true), "EquipmentOwner contains " .. needle)
			end
		end,
	},
}

return cases
