--!strict
-- Tests for src/server/EquipmentOwner.luau on the REAL vendor Inventory, capacity gate, item ledger and grants
-- (G3a helper pattern). Subject: { equip, core, gate, owner, grid, grants, items, newVendor, read }.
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
-- grid only}), wrapGate(gate) -> gate proxy (owner only). e.fault = "refuse" or "raise" breaks the commit.
local function env(s: any, opts: any?): any
	local o = opts or {}
	local inv, newPlayer = s.newVendor()
	local core = s.core.create(o.cfg)
	local ctx = ctxFor(s, o.width, o.height, o.footprints)
	ctx.equipmentCore = core
	local gate = s.gate.new(ctx)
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
	local e: any = {}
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
	local eq = s.equip.new({
		onChanged = hook,
		mayLeave = o.mayLeave,
		gate = ownerGate,
		commit = function(player: any, planned: any): (boolean, string?)
			if e.fault == "raise" then
				error("commit boom")
			elseif e.fault == "refuse" then
				return false, "stale"
			end
			return inv.commitPlanned(player, planned)
		end,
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
	e.inv, e.gate, e.grants, e.p, e.eq = inv, gate, grants, p, eq
	e.world, e.warnings, e.changes = world, warnings, changes
	-- Ledger invariant plus "never equipped and in the grid at once".
	function e.check(label: string)
		local ok = gate.checkInvariant(p, function(id: string)
			return inv.getQty(p, id)
		end, ids)
		expect(ok, label .. ": vendor count differs from the grid total")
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
	-- A piece with extras, as an import will bring them: granted into the first free cell of the row.
	function e.seed(instanceId: string, itemId: string, extras: any)
		gate.seed(p, {
			{
				instanceId = instanceId,
				itemId = itemId,
				quantity = 1,
				secured = false,
				x = 7,
				y = 1,
				attributes = extras,
			},
		})
		expect(inv.reproject(p), "projection")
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
				gate = e.gate,
				commit = e.inv.commitPlanned,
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
			for _, name in { "stackOf", "worn", "planEquipment" } do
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
			e.seed("x1", "SpearHuman", { wear = 3 })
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
		name = "ADR 0027 mayLeave takeWorn: only true lets a piece with extras go, a starter never asks",
		run = function(s)
			local calls: { any } = {}
			local answer: any = nil
			local e = env(s, {
				mayLeave = function(piece: any): any
					table.insert(calls, piece)
					if answer == "raise" then
						error("mayLeave boom")
					end
					return answer
				end,
			})
			local p, eq, world = e.p, e.eq, e.world
			e.seed("x1", "SpearHuman", { wear = 3 })
			expect(eq.equip(p, "x1", "weapon1"), "worn")
			local rev, changes = e.gate.revision(p), e.changes.n
			local function refused(label: string)
				local ok, code, basket = eq.takeWorn(p, "x1")
				expect(ok == false and code == "not_allowed" and basket == nil, label)
				expect(
					e.slot("weapon1") == "x1" and e.gate.worn(p).weapon1.extras.wear == 3,
					label .. ": worn"
				)
				expect(e.gate.revision(p) == rev and e.changes.n == changes, label .. ": no state write")
				e.check(label)
			end
			local answers: { any } = { false, 1, "yes", {}, "raise" }
			for index, value in answers do
				answer = value
				refused("answer " .. tostring(value))
				expect(#calls == index, "asked once per call")
			end
			answer = nil
			refused("no answer")
			calls = {}
			answer = true
			world.starters.SpearHuman = true
			refused("starter")
			expect(#calls == 0, "a starter piece never asks")
			world.starters.SpearHuman = nil
			local ok, code, basket = eq.takeWorn(p, "x1")
			expect(ok == true and code == nil and e.slot("weapon1") == nil, "gone, got " .. tostring(code))
			expect(basket.count == 1 and next(basket.extras) == nil, "the basket carries no record")
			local piece = calls[1]
			expect(
				#calls == 1
					and piece.instanceId == "x1"
					and piece.itemId == "SpearHuman"
					and piece.quantity == 1
					and piece.extras.wear == 3,
				"what was asked"
			)
			local plain = e.add("SpearHuman")
			expect(eq.equip(p, plain, "weapon1"), "plain worn")
			answer = false
			expect(eq.takeWorn(p, plain) == true and #calls == 1, "without extras nobody asks")
			e.check("end")
		end,
	},
	{
		name = "ADR 0027 mayLeave deathDrop: every answer drops, only true drops without the warning",
		run = function(s)
			local answers: { any } = { "absent", false, "none", 1, "yes", "raise", true }
			for _, answer in answers do
				local label = "death with " .. tostring(answer)
				local calls: { any } = {}
				local function mayLeave(piece: any): any
					table.insert(calls, piece)
					if answer == "raise" then
						error("mayLeave boom")
					end
					return if answer == "none" then nil else answer
				end
				local e = env(s, { mayLeave = if answer == "absent" then nil else mayLeave })
				local p, eq = e.p, e.eq
				e.seed("glv", "LeatherGloves", { wear = 2 })
				expect(eq.equip(p, "glv"), "gloves on")
				-- A starter piece with extras stays and is not asked about; a plain piece goes without a question.
				e.seed("cap", "LeatherCap", { wear = 1 })
				expect(eq.equip(p, "cap") and eq.equip(p, e.add("LeatherJerkin")), "cap and jerkin on")
				e.world.starters.LeatherCap = true
				e.world.mode = "hardcore"
				e.world.alive = false
				local basket = eq.deathDrop(p)
				expect(
					basket.LeatherGloves == 1 and basket.LeatherJerkin == 1 and basket.LeatherCap == nil,
					label .. ": basket"
				)
				expect(#eq.view(p) == 1 and e.slot("head") == "cap", label .. ": the starter stays")
				expect(e.warned("strips the extras") == (answer ~= true), label .. ": warning")
				expect(#calls == (if answer == "absent" then 0 else 1), label .. ": questions")
				if calls[1] ~= nil then
					local piece = calls[1]
					expect(
						piece.instanceId == "glv"
							and piece.itemId == "LeatherGloves"
							and piece.quantity == 1
							and piece.extras.wear == 2,
						label .. ": what was asked"
					)
				end
				e.check(label)
			end
		end,
	},
	{
		name = "ADR 0027 mayLeave must be a function or absent",
		run = function(s)
			local bads: { any } = { true, "x", 5, {} }
			for _, bad in bads do
				expect(not pcall(env, s, { mayLeave = bad }), "asserts on " .. type(bad))
			end
			expect(pcall(env, s, {}), "absent accepted")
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
		name = "S2b-2a swap: displaced piece returns with the same id and extras",
		run = function(s)
			local e = env(s)
			local p, eq, gate = e.p, e.eq, e.gate
			e.seed("capX", "LeatherCap", { wear = 3 })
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
		name = "S2b-2a faults: a refusing or raising plan or commit changes nothing, answers a code and never notifies",
		run = function(s)
			local mode: string? = nil
			local e = env(s, {
				wrapGate = function(gate: any)
					return proxy(gate, {
						planEquipment = function(player: any, request: any): ...any
							if mode == "plan-raise" then
								error("plan boom")
							elseif mode ~= nil then
								return nil, mode
							end
							return gate.planEquipment(player, request)
						end,
					})
				end,
			})
			local p, eq, gate = e.p, e.eq, e.gate
			local cap, helm, ring = e.add("LeatherCap"), e.add("IronHelm"), e.add("CopperRing")
			expect(eq.equip(p, cap), "cap on")
			e.world.mode = "hardcore"
			local record, slots, notified = gate.mark(p), e.inv.getSlots(p), e.changes.n
			local calls: { [string]: () -> ...any } = {
				equip = function()
					return eq.equip(p, ring)
				end,
				swap = function()
					return eq.equip(p, helm)
				end,
				arrived = function()
					return eq.equipArrived(p, ring, "ring1")
				end,
				unequip = function()
					return eq.unequip(p, "head")
				end,
				takeWorn = function()
					return eq.takeWorn(p, cap)
				end,
				death = function()
					return next(eq.deathDrop(p)) ~= nil, "unavailable"
				end,
				detach = function()
					return #eq.reconcileReplace(p) > 0, "unavailable"
				end,
			}
			for _, fault in { "plan-raise", "full", "duplicate-id", "bad-entry", "refuse", "raise" } do
				if fault == "refuse" or fault == "raise" then
					e.fault = fault
				else
					mode = fault
				end
				for name, call in calls do
					local label = fault .. " " .. name
					local before = #e.warnings
					local ok, code = call()
					local want = if fault == "full"
							and name ~= "takeWorn"
							and name ~= "death"
							and name ~= "detach"
						then "full"
						else "unavailable"
					expect(ok == false and code == want, label .. ": got " .. tostring(code))
					expect(want == "full" or #e.warnings > before or fault == "full", label .. ": warned")
					expect(gate.mark(p) == record, label .. ": the ledger is as before")
					local now = e.inv.getSlots(p)
					expect(#now == #slots, label .. ": slots")
					expect(e.changes.n == notified, label .. ": no notification")
					e.check(label)
				end
				mode, e.fault = nil, nil
			end
			expect(eq.equip(p, helm) and e.slot("head") == helm, "works again")
			expect(gate.stackOf(p, cap) ~= nil, "the cap came back")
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
			local p, eq, world = e.p, e.eq, e.world
			e.seed("glv", "LeatherGloves", { wear = 2 })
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
			expect(e.gate.revision(p) > rev, "a new revision")
			expect(e.warned("extras"), "extras stripped with a warning")
			e.check("hardcore death")
			rev = e.gate.revision(p)
			local again = eq.deathDrop(p)
			expect(next(again) == nil and e.gate.revision(p) == rev, "second call: empty, no bump")
			e.check("idempotent")
		end,
	},
	{
		name = "S2b-2a reconcileReplace returns every piece and clears; without a record nothing is worn",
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
			e.gate.leave(p) -- the Port drops the record
			expect(#eq.view(p) == 0 and eq.totalArmor(p) == 0, "gone")
			expect(select(2, eq.unequip(p, "feet")) == "not_found", "no write without a record")
			expect(#eq.reconcileReplace(p) == 0 and next(eq.deathDrop(p)) == nil, "nothing to hand out")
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
				commit = noop,
				gate = {
					stackOf = noop,
					planEquipment = noop,
					worn = function(): any
						return {}
					end,
				},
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
					commit = noop,
					gate = {
						stackOf = noop,
						planEquipment = noop,
						worn = function(): any
							return {}
						end,
					},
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
				commit = noop,
				gate = {
					stackOf = noop,
					planEquipment = noop,
					worn = function(): any
						return {}
					end,
				},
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
