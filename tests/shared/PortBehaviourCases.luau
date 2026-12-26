--!strict
-- BEHAVIOUR tests (slice 1) for the REAL src/server/EldoriaSurvivorCorePort.luau, loaded in Lune against
-- tests/shared/RobloxFakes.luau. Real modules: the Port, its 21 Eldoria modules (GridOwner,
-- InventoryGate, InventoryGrants, LoadReadiness, ItemData, ...), the vendor systems/Inventory.luau and
-- systems/Crafting.luau, and src/server/EquipmentOwner.luau. Fakes: foundation Config / InventoryConfig
-- (override merged into get), ONE shared Registries table (Items + Recipes; the Port registers, the vendor
-- reads), Hooks/EventBridge/Remotes/ItemData.publish no-ops, EquipmentVisuals stub (display only).
-- Covered: the #12 load gate (EldoriaLoadState) on every reachable mutator with a positive "Ready" control and
-- an unchanged-state check after each refusal, the apply-path exemptions (replace, restoreDropped), all or
-- nothing grid capacity through the real gate. NOT covered here (slice 2): startMovement / IncomingDamage
-- composition, hit-slow Hooks, startCombat/Harvesting/Progression/Quests/Survival.
-- Slice 3a of ADR 0027: the cases at the end run the same Port with the Studio-only LedgerShadow.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module, Color3 }
type Case = { name: string, run: (any) -> () }

local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local ELDORIA = {
	"RangedWeapon", -- before SurvivorCoreAdapter, which requires it
	"SurvivorCoreAdapter",
	"BowConfig",
	"WeaponDefs", -- before ItemData, which requires it and merges its rows
	"WeaponStats", -- before ItemData, which passes it to WeaponDefs.toItem
	"ItemData",
	"AchievementDefs",
	"QuestDefs",
	"RaceData",
	"SurvivalDefs",
	"GameMode",
	"GroundBagCore",
	"GridInventory",
	"GridOwner",
	"InventoryGate",
	"InventoryGrants",
	"InventoryProtocol",
	"EnemyAttackProfiles",
	"LoadReadiness",
	"MovementModifiers",
	"DodgeRules",
	"BlockRules",
	"DirectionalMeleeConfig",
	"DirectionalMeleeRules", -- after BlockRules, which it requires
	"EquipmentCore",
}
local NOT_READY: { any } = { "nil", "Loading", "Failed" } -- "nil" = attribute absent

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

-- Deterministic serialisation (sorted keys) for byte-identical state comparisons.
local function serialize(value: any): string
	if type(value) ~= "table" then
		return typeof(value) .. ":" .. tostring(value)
	end
	local keys = {}
	for k in pairs(value) do
		table.insert(keys, k)
	end
	table.sort(keys, function(a: any, b: any): boolean
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, k in ipairs(keys) do
		table.insert(parts, tostring(k) .. "=" .. serialize(value[k]))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function setState(player: any, state: any)
	player:SetAttribute("EldoriaLoadState", if state == "nil" then nil else state)
end

-- Fresh world + Port per case: module-level Port state (started, ledgers, gate) never leaks between cases.
-- opts (ledger shadow cases): studio = true runs the Port as in Studio; shadowModule replaces LedgerShadow;
-- ledgerModule replaces the ItemLedger it requires. h.flush() runs deferred work, h.tick() due timers.
local function harness(s: any, opts: any?): any
	local F = s.fakes
	local o: any = opts or {}
	local noop = function() end
	local world = F.newEnvironment(nil, { SurvivorCoreRemotes = true, SurvivorCoreRecipeData = true })
	local h: any = { warnings = {}, prints = {}, timers = {} }
	world.runService.studio = o.studio == true
	world.env.task.delay = function(seconds: number, fn: () -> ()): any
		local handle = { seconds = seconds, fn = fn }
		table.insert(h.timers, handle)
		return handle
	end
	world.env.task.cancel = function(handle: any)
		local index = table.find(h.timers, handle)
		assert(index ~= nil, "cancel of an unknown timer")
		table.remove(h.timers, index)
	end
	function h.flush()
		local queue = world.env.task.deferred
		while #queue > 0 do
			(table.remove(queue, 1) :: any)()
		end
	end
	function h.tick()
		local due: { any } = table.clone(h.timers)
		table.clear(h.timers)
		for _, handle in due do
			handle.fn()
		end
	end
	local function load(path: string, extra: any?): any
		local env = table.clone(world.env)
		env.Color3 = s.Color3
		env.warn = function(...: any)
			table.insert(h.warnings, table.concat({ ... }, " "))
		end
		env.print = function(...: any)
			table.insert(h.prints, table.concat({ ... }, " "))
		end
		for k, v in pairs(extra or {}) do
			env[k] = v
		end
		return s.load(path, env)
	end
	local map: { [string]: any } = {}
	for _, name in ipairs(ELDORIA) do
		map["Eldoria/" .. name] = load("src/shared/Eldoria/" .. name .. ".luau", {
			script = F.node({ "Eldoria", name }),
			require = F.makeRequire(map, "Eldoria " .. name),
		})
	end
	h.mods = map
	-- ONE registry table shared by the Port (register) and the vendor Inventory/Crafting (get).
	local function registry(): any
		local defs: { [string]: any } = {}
		return {
			register = function(def: any)
				defs[def.id] = def
			end,
			get = function(id: string): any
				return defs[id]
			end,
			getAll = function(): any
				return defs
			end,
		}
	end
	local registries = { Items = registry(), Recipes = registry() }
	local overrides: { [string]: any } = {}
	local config = {
		override = function(section: string, delta: any)
			overrides[section] = delta
		end,
	}
	local inventoryConfig = {
		get = function(): any
			local cfg: { [string]: any } =
				{ BasePocketSlots = 5, BasePocketWeight = 5, HotbarSize = 9, UseCooldownSeconds = 0 }
			for k, v in pairs(overrides.Inventory or {}) do
				cfg[k] = v
			end
			return cfg
		end,
	}
	local vendorMap: { [string]: any } = {
		registries = registries,
		["systems/SurvivalStats"] = {},
		["shared/InventoryConfig"] = inventoryConfig,
		["shared/InventoryTypes"] = load("src/shared/SurvivorCore/shared/InventoryTypes.luau"),
		["shared/ItemData"] = { publish = noop },
		["shared/RecipeData"] = { publish = noop },
		["shared/CraftingConfig"] = {
			get = function(): any
				return {}
			end,
		},
		["shared/Remotes"] = {
			event = function(): any
				return F.newRemoteEvent()
			end,
		},
		["foundation/Hooks"] = { run = noop },
		["foundation/EventBridge"] = { fire = noop },
	}
	local inventory = load("src/shared/SurvivorCore/systems/Inventory.luau", {
		script = F.node({ "systems", "Inventory" }),
		require = F.makeRequire(vendorMap, "vendor Inventory"),
	})
	vendorMap["systems/Inventory"] = inventory
	local craftGame = {
		GetService = function(_self: any, name: string): any
			if name == "TweenService" then
				return {}
			end
			return world.env.game:GetService(name)
		end,
	}
	local crafting = load("src/shared/SurvivorCore/systems/Crafting.luau", {
		game = craftGame,
		script = F.node({ "systems", "Crafting" }),
		require = F.makeRequire(vendorMap, "vendor Crafting"),
	})
	map["SurvivorCore/foundation/Config"] = config
	map["SurvivorCore/shared/InventoryConfig"] = inventoryConfig
	map["SurvivorCore/registries"] = registries
	map["SurvivorCore/systems/Inventory"] = inventory
	map["SurvivorCore/systems/Crafting"] = crafting
	map["ServerScriptService/EquipmentOwner"] = load("src/server/EquipmentOwner.luau")
	map["ServerScriptService/EquipmentVisuals"] = {
		start = function(): any
			return { markDirty = noop }
		end,
	}
	if o.studio then
		map["Eldoria/ItemLedger"] = o.ledgerModule or load("src/shared/Eldoria/ItemLedger.luau")
		map["ServerScriptService/LedgerShadow"] = o.shadowModule
			or load("src/server/LedgerShadow.luau", { require = F.makeRequire(map, "LedgerShadow") })
	end
	h.port = load(PORT, {
		script = F.node({ "ServerScriptService", "EldoriaSurvivorCorePort" }),
		require = F.makeRequire(map, "Port"),
	})
	h.inventory = inventory
	-- The observer the Port installed (the shadow's), to feed or bypass it by hand.
	local installed: any = nil
	local install = inventory.setMutationObserver
	inventory.setMutationObserver = function(observer: any)
		installed = installed or observer
		install(observer)
	end
	function h.observer(): any
		return installed
	end
	h.player = F.newPlayer("PortTester")
	h.storage = world.env.game:GetService("ServerStorage")
	return h
end

-- Started Port (inventory + crafting + equipment) and a player whose ledger exists (replace done).
local function started(s: any, contents: { [string]: number }?, gameMode: string?, opts: any?): any
	local h = harness(s, opts)
	local modeName = gameMode or "normal"
	expect(h.port.start() == true, "Port.start failed: " .. table.concat(h.warnings, " | "))
	expect(h.port.startCrafting() == true, "Port.startCrafting failed: " .. table.concat(h.warnings, " | "))
	expect(h.port.startEquipment({
		isAlive = function()
			return h.dead ~= true
		end,
		heldWeaponId = function()
			return nil
		end,
		mode = function()
			return modeName
		end,
		isStarter = function()
			return false
		end,
		warn = function(msg: any)
			table.insert(h.warnings, tostring(msg))
		end,
	}) == true, "Port.startEquipment failed: " .. table.concat(h.warnings, " | "))
	setState(h.player, "Loading")
	h.port.replace(h.player, contents or {})
	expect(h.port.ledger(h.player) ~= nil, "replace must create the ledger")
	return h
end

-- Everything a refused mutation must leave untouched (EldoriaLoadState itself excluded).
local function fingerprint(h: any): string
	local attrs = h.player:GetAttributes()
	attrs.EldoriaLoadState = nil
	return serialize({
		snap = h.port.gridSnapshot(h.player),
		rev = h.port.revision(h.player),
		proj = h.port.projection(h.player),
		attrs = attrs,
	})
end

local function firstStack(h: any, itemId: string): any
	local snap = h.port.gridSnapshot(h.player)
	for _, stack in ipairs(snap.stacks) do
		if stack.itemId == itemId then
			return stack
		end
	end
	return nil
end

local function qty(h: any, itemId: string): number
	return h.inventory.getQty(h.player, itemId)
end

-- Ledger shadow (ADR 0027 slice 3a) ---------------------------------------------------------------

local STUDIO = { studio = true }

local function lines(list: { string }, needle: string): { string }
	local out = {}
	for _, text in ipairs(list) do
		if string.find(text, needle, 1, true) then
			table.insert(out, text)
		end
	end
	return out
end

-- The last summary line as { [field] = text }.
local function lastSummary(h: any): any
	local all = lines(h.prints, "[ledger-shadow] player=")
	expect(#all > 0, "no summary line")
	local fields: { [string]: string } = {}
	for key, value in string.gmatch(all[#all], "(%w+)=(%S+)") do
		if key ~= nil and value ~= nil then
			fields[key] = value
		end
	end
	return fields
end

local RANDOM_ITEMS = {
	"Wood",
	"Stone",
	"Bandage",
	"WoodenSword",
	"LeatherCap",
	"LeatherJerkin",
	"CopperRing",
	"WoodenShield",
	"HealingSalve",
}
local SLOTS = { "head", "chest", "offhand", "ring1", "ring2", "weapon1", "weapon2" }

-- One seeded sequence over every Port function that changes items, plus the direct vendor calls. Returns
-- everything the game answered and the final state. Deferred work runs only between two operations.
local function playRandom(s: any, seed: number, steps: number, opts: any?): (string, any, any)
	local state = seed
	local function roll(n: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % n + 1
	end
	local h = started(s, { Wood = 30, LeatherCap = 1, NoSuchItem = 3 }, "hardcore", opts)
	local p, port = h.player, h.port
	setState(p, "Ready")
	local answers: { string } = {}
	local done: { [string]: number } = {}
	local function item(): string
		return RANDOM_ITEMS[roll(#RANDOM_ITEMS)]
	end
	local function stackId(): string
		local stacks = port.gridSnapshot(p).stacks
		return if #stacks == 0 then "none" else stacks[roll(#stacks)].instanceId
	end
	local actions: { { any } } = {
		{
			"add",
			function()
				return port.add(p, item(), roll(12))
			end,
		},
		{
			"addBasket",
			function()
				return port.addBasket(p, { [item()] = roll(4), Stone = roll(9) })
			end,
		},
		{
			"addUpTo",
			function()
				return port.addUpTo(p, item(), roll(60)) > 0
			end,
		},
		{
			"remove",
			function()
				return port.remove(p, item(), roll(9))
			end,
		},
		{
			"dropStack",
			function()
				local ok, code, basket = port.dropStack(p, stackId(), nil)
				if ok and roll(2) == 1 then
					return port.restoreDropped(p, { [basket.itemId] = basket.count })
				end
				return ok, code
			end,
		},
		{
			"equip",
			function()
				return port.equip(p, stackId(), nil)
			end,
		},
		{
			"equip",
			function()
				local stack =
					firstStack(h, ({ "LeatherCap", "WoodenShield", "WoodenSword", "CopperRing" })[roll(4)])
				return port.equip(p, if stack then stack.instanceId else "none", nil)
			end,
		},
		{
			"unequip",
			function()
				return port.unequip(p, SLOTS[roll(#SLOTS)])
			end,
		},
		{
			"dropWorn",
			function()
				local worn = port.wornPieces(p)
				return port.dropWorn(p, if #worn > 0 then worn[roll(#worn)].instanceId else "none")
			end,
		},
		{
			"layout",
			function()
				return port.layout(
					p,
					{ kind = "split", id = stackId(), n = 1, x = roll(10) - 1, y = roll(6) - 1, rot = 0 }
				)
			end,
		},
		{
			"craft",
			function()
				return port.craft(p, "WoodenSword")
			end,
		},
		{
			"stash",
			function()
				local id, n = item(), roll(5)
				local out = port.stashRemove(p, id, n)
				return out,
					out and port.stashGrant(p, id, n, function()
						return port.addUpTo(p, id, roll(n))
					end)
			end,
		},
		{
			"newFind",
			function()
				return port.newFind(p, function()
					return port.add(p, item(), 1)
				end)
			end,
		},
		{
			"vendor",
			function()
				return h.inventory.remove(p, item(), 1)
			end,
		},
		{
			"vendor",
			function()
				return h.inventory.add(p, item(), 1)
			end,
		},
		{
			"journey",
			function()
				local worn = port.wornItems(p)
				port.detachWorn(p)
				for slot, itemId in pairs(worn) do
					port.add(p, itemId, 1)
					port.equipArrived(p, slot, itemId)
				end
				return next(worn) ~= nil
			end,
		},
		{
			"overflow",
			function()
				return #port.takeLoadOverflow(p) > 0
			end,
		},
	}
	for step = 1, steps do
		local rare = roll(40)
		local name, results
		if rare == 1 then
			name = "death"
			h.dead = true
			results = table.pack(next(port.drainForDeath(p, nil)) ~= nil)
			h.dead = false
		elseif rare == 2 then
			name = "replace"
			-- More than the grid holds, an unknown id and a broken count: overflow and quarantine.
			results =
				table.pack(true, port.replace(p, { Wood = 5000, LeatherCap = 2, Gone = 4, Stone = 0.5 }))
		else
			local action = actions[roll(#actions)]
			name = action[1]
			results = table.pack(action[2]())
		end
		if results[1] == true then
			done[name] = (done[name] or 0) + 1
		end
		table.insert(answers, step .. name .. serialize(results))
		if roll(3) == 1 then
			h.flush()
		end
		if roll(50) == 1 then
			h.tick()
		end
	end
	h.flush()
	return table.concat(answers, "\n") .. fingerprint(h) .. serialize(port.wornPieces(p)), h, done
end

-- Gate matrix: setup(h) prepares (state "Ready" while preparing, if needed); call(h) mutates and returns
-- results; refused(...) / accepted(h, ...) judge the results.
type Mutator = {
	name: string,
	contents: { [string]: number },
	prepare: ((any) -> ())?,
	call: (any) -> ...any,
	refused: (...any) -> boolean,
	accepted: (any, ...any) -> boolean,
}

local function refusedCode(ok: any, code: any): boolean
	return ok == false and code == "unavailable"
end

local MUTATORS: { Mutator } = {
	{
		name = "add",
		contents = {},
		call = function(h: any): ...any
			return h.port.add(h.player, "Wood", 1)
		end,
		refused = refusedCode,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 1
		end,
	},
	{
		name = "addBasket",
		contents = {},
		call = function(h: any): ...any
			return h.port.addBasket(h.player, { Wood = 2, Stone = 1 })
		end,
		refused = refusedCode,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 2 and qty(h, "Stone") == 1
		end,
	},
	{
		name = "addUpTo",
		contents = {},
		call = function(h: any): ...any
			return h.port.addUpTo(h.player, "Wood", 3)
		end,
		refused = function(n: any): boolean
			return n == 0
		end,
		accepted = function(h: any, n: any): boolean
			return n == 3 and qty(h, "Wood") == 3
		end,
	},
	{
		name = "remove",
		contents = { Wood = 5 },
		call = function(h: any): ...any
			return h.port.remove(h.player, "Wood", 2)
		end,
		refused = function(ok: any): boolean
			return ok == false
		end,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 3
		end,
	},
	{
		name = "drainForDeath",
		contents = { Wood = 5 },
		call = function(h: any): ...any
			return h.port.drainForDeath(h.player, {})
		end,
		refused = function(basket: any): boolean
			return type(basket) == "table" and next(basket) == nil
		end,
		accepted = function(h: any, basket: any): boolean
			return type(basket) == "table" and basket.Wood == 5 and qty(h, "Wood") == 0
		end,
	},
	{
		name = "layout",
		contents = { Wood = 5 },
		call = function(h: any): ...any
			local stack = firstStack(h, "Wood")
			return h.port.layout(h.player, { kind = "move", id = stack.instanceId, x = 7, y = 4, rot = 0 })
		end,
		refused = refusedCode,
		accepted = function(_h: any, ok: any): boolean
			return ok == true
		end,
	},
	{
		name = "dropStack",
		contents = { Wood = 5 },
		call = function(h: any): ...any
			return h.port.dropStack(h.player, firstStack(h, "Wood").instanceId, nil)
		end,
		refused = function(ok: any, code: any, basket: any): boolean
			return ok == false and code == "unavailable" and basket == nil
		end,
		accepted = function(h: any, ok: any, _code: any, basket: any): boolean
			return ok == true and type(basket) == "table" and qty(h, "Wood") == 0
		end,
	},
	{
		name = "craft",
		contents = { Wood = 4 },
		call = function(h: any): ...any
			return h.port.craft(h.player, "WoodenSword")
		end,
		refused = refusedCode,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "WoodenSword") == 1 and qty(h, "Wood") == 0
		end,
	},
	{
		name = "equip",
		contents = { LeatherCap = 1 },
		call = function(h: any): ...any
			return h.port.equip(h.player, firstStack(h, "LeatherCap").instanceId, nil)
		end,
		refused = refusedCode,
		accepted = function(h: any, ok: any): boolean
			return ok == true and firstStack(h, "LeatherCap") == nil
		end,
	},
	{
		name = "unequip",
		contents = { LeatherCap = 1 },
		prepare = function(h: any)
			setState(h.player, "Ready")
			local ok, code = h.port.equip(h.player, firstStack(h, "LeatherCap").instanceId, nil)
			expect(ok == true, "unequip setup: equip failed: " .. tostring(code))
		end,
		call = function(h: any): ...any
			return h.port.unequip(h.player, "head")
		end,
		refused = refusedCode,
		accepted = function(h: any, ok: any): boolean
			return ok == true and firstStack(h, "LeatherCap") ~= nil
		end,
	},
}

local cases: { Case } = {
	{
		name = "PortBehaviour: real Port loads; start/startCrafting/startEquipment succeed and are idempotent",
		run = function(s: any)
			local h = started(s)
			expect(h.port.start() == true, "second start must answer true")
			expect(h.inventory.hasCapacityGate() == true, "vendor Inventory must run with the grid gate")
			expect(h.port.revision(h.player) >= 0, "revision readable")
		end,
	},
	{
		name = "PortBehaviour: Port.isLoaded is true only for EldoriaLoadState exactly 'Ready'",
		run = function(s: any)
			local h = harness(s)
			for _, state in ipairs({ "nil", "Loading", "Failed", "ready", "READY", "Ready" }) do
				setState(h.player, state)
				local want = state == "Ready"
				expect(
					h.port.isLoaded(h.player) == want,
					"isLoaded(" .. state .. ") must be " .. tostring(want)
				)
			end
		end,
	},
	{
		name = "PortBehaviour: Port.replace applies while nil/Loading/Failed (apply path exempt from the gate)",
		run = function(s: any)
			for _, state in ipairs(NOT_READY) do
				local h = started(s)
				setState(h.player, state)
				local projection = h.port.replace(h.player, { Wood = 5, Stone = 2 })
				expect(projection.Wood == 5 and projection.Stone == 2, state .. ": replace projection wrong")
				expect(qty(h, "Wood") == 5 and qty(h, "Stone") == 2, state .. ": vendor counts not applied")
				expect(#h.port.gridSnapshot(h.player).stacks >= 2, state .. ": grid not rebuilt by replace")
			end
		end,
	},
	{
		name = "PortBehaviour: grid snapshot and revision readable in every load state (ready() not gated)",
		run = function(s: any)
			local h = started(s, { Wood = 5 })
			setState(h.player, "Ready")
			local reference = serialize(h.port.gridSnapshot(h.player))
			for _, state in ipairs(NOT_READY) do
				setState(h.player, state)
				local snap = h.port.gridSnapshot(h.player)
				expect(snap ~= nil and snap.t == "snapshot", state .. ": snapshot must be readable")
				expect(serialize(snap) == reference, state .. ": snapshot must not depend on the load state")
			end
		end,
	},
	{
		name = "PortBehaviour: restoreDropped puts a drop back while Loading (exempt), all or nothing",
		run = function(s: any)
			local h = started(s, { Wood = 5 })
			setState(h.player, "Ready")
			local ok, _code, basket = h.port.dropStack(h.player, firstStack(h, "Wood").instanceId, nil)
			expect(ok == true and type(basket) == "table", "drop must succeed while Ready")
			expect(qty(h, "Wood") == 0, "drop must remove the stack")
			setState(h.player, "Loading")
			-- A malformed basket is refused without change (bad_request), the real drop basket is restored.
			local bad = fingerprint(h)
			local okBad, codeBad = h.port.restoreDropped(h.player, { Wood = 5 })
			expect(okBad == false and codeBad == "bad_request", "malformed basket must be bad_request")
			expect(fingerprint(h) == bad, "a refused restore must change nothing")
			local okR, codeR = h.port.restoreDropped(h.player, basket)
			expect(okR == true, "restoreDropped must work while Loading: " .. tostring(codeR))
			expect(qty(h, "Wood") == 5, "restoreDropped must put the 5 Wood back")
			setState(h.player, "Failed")
			local ok2, _c2, basket2 = h.port.dropStack(h.player, firstStack(h, "Wood").instanceId, nil)
			expect(
				ok2 == false and basket2 == nil and qty(h, "Wood") == 5,
				"drop while Failed must be refused"
			)
		end,
	},
	{
		name = "PortBehaviour: refusals before start / without a ledger answer 'unavailable' (not the load gate)",
		run = function(s: any)
			local h = harness(s)
			setState(h.player, "Ready")
			local ok, code = h.port.add(h.player, "Wood", 1)
			expect(ok == false and code == "unavailable", "add before start must be unavailable")
			expect(h.port.gridSnapshot(h.player) == nil, "no snapshot before start")
			expect(h.port.startEquipment({}) == false, "startEquipment before start must fail")
			expect(h.port.start() == true, "start")
			local ok2, code2 = h.port.add(h.player, "Wood", 1)
			expect(
				ok2 == false and code2 == "unavailable",
				"add without replace (no ledger) must be unavailable"
			)
			expect(h.port.addUpTo(h.player, "Wood", 1) == 0, "addUpTo without ledger must place 0")
		end,
	},
	{
		name = "PortBehaviour: Port.add is all or nothing at grid capacity (byte-identical on 'full')",
		run = function(s: any)
			local h = started(s)
			setState(h.player, "Ready")
			local fit = h.port.fitCount(h.player, "Wood")
			expect(fit >= 1, "an empty grid must fit Wood")
			local before = fingerprint(h)
			local ok, code = h.port.add(h.player, "Wood", fit + 1)
			expect(
				ok == false and code == "full",
				"over-capacity add must be refused 'full', got " .. tostring(code)
			)
			expect(fingerprint(h) == before, "a refused pickup must leave the inventory byte-identical")
			local rev = h.port.revision(h.player)
			local okFit, codeFit = h.port.add(h.player, "Wood", fit)
			expect(okFit == true, "exactly fitting add must be granted: " .. tostring(codeFit))
			expect(qty(h, "Wood") == fit, "vendor count must equal the granted amount")
			expect(h.port.revision(h.player) > rev, "a grant must bump the revision")
			expect(h.port.fitCount(h.player, "Wood") == 0, "grid must now be full for Wood")
			local full = fingerprint(h)
			local okMore, codeMore = h.port.add(h.player, "Wood", 1)
			expect(okMore == false and codeMore == "full", "add into a full grid must be 'full'")
			expect(fingerprint(h) == full, "refused add on a full grid must change nothing")
		end,
	},
	{
		name = "PortBehaviour: Port.addBasket is all or nothing (one part not fitting adds nothing)",
		run = function(s: any)
			local h = started(s)
			setState(h.player, "Ready")
			local fit = h.port.fitCount(h.player, "Wood")
			local before = fingerprint(h)
			local ok, code = h.port.addBasket(h.player, { Stone = 1, Wood = fit })
			expect(
				ok == false and code == "full",
				"basket that cannot fit as a whole must be 'full': " .. tostring(code)
			)
			expect(qty(h, "Stone") == 0 and qty(h, "Wood") == 0, "no part of a refused basket may land")
			expect(fingerprint(h) == before, "a refused basket must leave the inventory byte-identical")
		end,
	},
	{
		name = "PortBehaviour: drainForDeath's own load gate keeps worn armor in hardcore (isolated from Port.remove)",
		run = function(s: any)
			-- Positive control, hardcore + Ready: the worn non-starter cap joins the death basket.
			local c = started(s, { LeatherCap = 1 }, "hardcore")
			setState(c.player, "Ready")
			expect(
				c.port.equip(c.player, firstStack(c, "LeatherCap").instanceId, nil) == true,
				"control: equip failed"
			)
			local drained = c.port.drainForDeath(c.player, {})
			expect(
				drained.LeatherCap == 1,
				"hardcore + Ready must drain the worn cap: " .. serialize(drained)
			)
			-- Normal mode keeps the worn gear.
			local n = started(s, { LeatherCap = 1 }, "normal")
			setState(n.player, "Ready")
			expect(
				n.port.equip(n.player, firstStack(n, "LeatherCap").instanceId, nil) == true,
				"normal: equip failed"
			)
			local kept = n.port.drainForDeath(n.player, {})
			expect(kept.LeatherCap == nil, "normal mode must keep worn gear: " .. serialize(kept))
			n.dead = true
			expect(n.port.wornItems(n.player).head == "LeatherCap", "readable after the death")
			n.port.detachWorn(n.player)
			expect(next(n.port.wornItems(n.player)) == nil, "and it comes off without a living player")
			-- Hardcore, not Ready: refused, no basket, and the armor is still worn afterwards.
			for _, state in ipairs(NOT_READY) do
				local h = started(s, { LeatherCap = 1 }, "hardcore")
				setState(h.player, "Ready")
				expect(
					h.port.equip(h.player, firstStack(h, "LeatherCap").instanceId, nil) == true,
					state .. ": equip failed"
				)
				setState(h.player, state)
				local refused = h.port.drainForDeath(h.player, {})
				expect(
					type(refused) == "table" and next(refused) == nil,
					state .. ": drain must return an empty basket: " .. serialize(refused)
				)
				setState(h.player, "Ready")
				local later = h.port.drainForDeath(h.player, {})
				expect(
					later.LeatherCap == 1,
					state .. ": the refused drain must not have taken the worn armor: " .. serialize(later)
				)
			end
		end,
	},
	{
		name = "PortBehaviour: worn equipment comes off with a full grid and goes on again without a living player",
		run = function(s: any)
			local h = started(s, { LeatherCap = 1, CopperRing = 1 })
			local p = h.player
			setState(p, "Ready")
			local moves = {}
			h.port.setEquipmentMoved(function(who: any, limbo: any)
				expect(who == p and next(limbo) == nil, "who, and nothing to spill")
				table.insert(moves, h.port.revision(p))
			end)
			expect(h.port.equip(p, firstStack(h, "LeatherCap").instanceId, "head") == true, "cap")
			expect(h.port.equip(p, firstStack(h, "CopperRing").instanceId, "ring1") == true, "ring")
			expect(#moves == 0, "player commands are published by their own handler")
			expect(h.port.addUpTo(p, "Wood", h.port.fitCount(p, "Wood")) > 0, "fill the grid")
			expect(h.port.fitCount(p, "CopperRing") == 0, "no free cell")
			local grid = serialize(h.port.projection(p))
			setState(p, "Loading")
			h.port.detachWorn(p)
			expect(h.port.wornItems(p).head == "LeatherCap" and #moves == 0, "not while loading")
			setState(p, "Ready")
			local rev = h.port.revision(p)
			h.port.detachWorn(p)
			expect(next(h.port.wornItems(p)) == nil and h.port.wornCount(p) == 0, "all off")
			expect(serialize(h.port.projection(p)) == grid, "the projection does not show it")
			expect(#moves == 1 and moves[1] > rev, "so it is published once, with a new revision")
			h.port.detachWorn(p)
			expect(#moves == 1, "nothing worn, nothing published")

			h.dead = true
			expect(h.port.equipArrived(p, "head", "LeatherCap") == false, "nothing to put on")
			expect(#moves == 1 and next(h.port.wornItems(p)) == nil, "and nothing is created")
			expect(h.port.remove(p, "Wood", 10) and h.port.add(p, "CopperRing", 2), "two equal rings")
			expect(h.port.equipArrived(p, "ring1", "CopperRing") == true, "without a living character")
			expect(h.port.wornItems(p).ring1 == "CopperRing" and qty(h, "CopperRing") == 1, "one unit moved")
			expect(#moves == 2, "published")
			expect(h.port.equipArrived(p, "ring1", "CopperRing") == false, "the slot is taken")
			expect(qty(h, "CopperRing") == 1 and #moves == 2, "unchanged")
		end,
	},
	{
		name = "PortBehaviour: the worn bridge answers per slot; a change is announced once per burst, deferred",
		run = function(s: any)
			local h = started(s, { LeatherCap = 1, LeatherJerkin = 1 })
			local p = h.player
			setState(p, "Ready")
			local bridge = h.storage:FindFirstChild("EldoriaGetWorn")
			expect(next(bridge.OnInvoke(p)) == nil, "nothing worn")
			h.flush() -- the race system is not there yet: no error
			local fired = {}
			h.storage.FindFirstChild = function(_self: any, name: string): any
				return if name == "EldoriaWornChanged"
					then {
						Fire = function(_event: any, who: any)
							table.insert(fired, who)
						end,
					}
					else nil
			end
			expect(h.port.equip(p, firstStack(h, "LeatherCap").instanceId, "head") == true, "cap")
			expect(h.port.equip(p, firstStack(h, "LeatherJerkin").instanceId, "chest") == true, "jerkin")
			expect(#fired == 0, "deferred")
			h.flush()
			expect(#fired == 1 and fired[1] == p, "once")
			expect(
				serialize(bridge.OnInvoke(p)) == "{chest=string:LeatherJerkin,head=string:LeatherCap}",
				"slots"
			)
			expect(h.port.unequip(p, "head") == true, "off")
			h.flush()
			expect(#fired == 2 and bridge.OnInvoke(p).head == nil, "again after the burst")
			-- An arrival puts pieces on through the same hook.
			h.port.detachWorn(p)
			expect(h.port.add(p, "TravelBoots", 1), "boots")
			expect(h.port.equipArrived(p, "feet", "TravelBoots") == true, "arrived")
			h.flush()
			expect(#fired == 3 and serialize(bridge.OnInvoke(p)) == "{feet=string:TravelBoots}", "arrival")
		end,
	},
	{
		name = "PortBehaviour: Port.add rejects invalid ids and counts without any state change",
		run = function(s: any)
			local h = started(s)
			setState(h.player, "Ready")
			local before = fingerprint(h)
			local badArgs: { { any } } =
				{ { "NoSuchItem", 1 }, { "Wood", 0 }, { "Wood", 1.5 }, { "Wood", -2 } }
			for _, args in ipairs(badArgs) do
				local ok, code = h.port.add(h.player, args[1], args[2])
				expect(ok == false and code == "invalid", "add(" .. serialize(args) .. ") must be 'invalid'")
			end
			expect(fingerprint(h) == before, "invalid adds must change nothing")
		end,
	},
}

local function addCase(name: string, run: (any) -> ())
	table.insert(cases, { name = "LedgerShadow: " .. name, run = run })
end

-- Workbench gate (#2) ------------------------------------------------------------------------------

table.insert(cases, {
	name = "Port workbench gate: a gated recipe needs the injected level, unknown refuses, nothing is consumed",
	run = function(s: any)
		local h = started(s, { WolfPelt = 1, BanditCoin = 1, Wood = 4 })
		setState(h.player, "Ready")
		local before = fingerprint(h)
		local answer: any = nil
		local function refused(label: string)
			local ok, code, level = h.port.craft(h.player, "LeatherCap")
			expect(ok == false and code == "workbench" and level == 2, label .. ": " .. tostring(code))
			expect(fingerprint(h) == before, label .. " must change nothing")
		end
		refused("no level source (a realm)")
		h.port.setWorkbenchLevel(function(player: any): any
			expect(player == h.player, "asked for the crafter")
			if answer == "raise" then
				error("no session")
			end
			return answer
		end)
		for _, unknown in ipairs({ 1, "raise", "2", false, 0 / 0 } :: { any }) do
			answer = unknown
			refused(tostring(unknown))
		end
		answer = nil
		refused("no section")
		local ok, code = h.port.craft(h.player, "WoodenSword")
		expect(ok == true, "an ungated recipe never needs a level: " .. tostring(code))
		answer = 2
		ok, code = h.port.craft(h.player, "LeatherCap")
		expect(ok == true and qty(h, "LeatherCap") == 1, "level 2 crafts it: " .. tostring(code))
		expect(qty(h, "WolfPelt") == 0 and qty(h, "BanditCoin") == 0, "paid once")
		expect(select(2, h.port.craft(h.player, "LeatherCap")) == "ingredients", "then the materials decide")
		expect(select(2, h.port.craft(h.player, "NoSuchRecipe")) ~= "workbench", "unknown recipe")
	end,
})

addCase("random play finds no difference, no refusal and no error on any path", function(s: any)
	local total: { [string]: number } = {}
	for seed = 1, 8 do
		local _, h, done = playRandom(s, seed * 7919, 400, STUDIO)
		for name, n in pairs(done) do
			total[name] = (total[name] or 0) + n
		end
		h.port.forget(h.player)
		local got = lastSummary(h)
		local shadowWarnings = lines(h.warnings, "[ledger-")
		for _, field in ipairs({ "mismatches", "refusals", "errors", "limbo" }) do
			expect(
				got[field] == "0",
				seed .. ": " .. field .. "=" .. got[field] .. " " .. serialize(shadowWarnings)
			)
		end
		expect(got.disabled == "none", "still on")
		expect((tonumber(got.ops) :: number) > 100, "observed operations: " .. got.ops)
		expect((tonumber(got.compares) :: number) >= 200, "compares: " .. got.compares)
		expect(#lines(h.warnings, "[ledger-parity]") == 0, "no parity warning")
		expect(#h.timers == 0, "forget stops the timer")
	end
	for _, name in ipairs({
		"add",
		"addBasket",
		"addUpTo",
		"remove",
		"dropStack",
		"equip",
		"unequip",
		"dropWorn",
		"layout",
		"craft",
		"stash",
		"newFind",
		"vendor",
		"journey",
		"overflow",
		"death",
		"replace",
	}) do
		expect((total[name] or 0) > 0, "never succeeded: " .. name)
	end
end)

addCase(
	"the same play with, without and with a broken shadow gives the same answers and state",
	function(s: any)
		local function boom()
			error("shadow boom")
		end
		local raising: any = {}
		for _, name in ipairs({
			"mutated",
			"worn",
			"limbo",
			"moved",
			"enter",
			"leave",
			"beginReplace",
			"endReplace",
			"forget",
		}) do
			raising[name] = boom
		end
		local variants: { [string]: any } = {
			on = STUDIO,
			raisingModule = {
				studio = true,
				shadowModule = {
					new = function(): any
						return table.clone(raising)
					end,
				},
			},
			failingStart = { studio = true, shadowModule = { new = boom } },
			raisingLedger = {
				studio = true,
				ledgerModule = {
					MAX_OPS = 16,
					MAX_COUNT = 1000000000,
					new = boom,
					apply = boom,
					counts = boom,
				},
			},
			yieldingLedger = {
				studio = true,
				ledgerModule = {
					MAX_OPS = 16,
					MAX_COUNT = 1000000000,
					new = function(): any
						return { entries = {} }
					end,
					apply = function(): any
						return coroutine.yield()
					end,
					counts = boom,
				},
			},
		}
		for seed = 1, 3 do
			local plain = playRandom(s, seed * 104729, 250, nil)
			for name, opts in pairs(variants) do
				local got, h = playRandom(s, seed * 104729, 250, opts)
				expect(got == plain, name .. ": the shadow changed the game, seed " .. seed)
				h.port.forget(h.player)
				if name == "yieldingLedger" then
					expect(#lines(h.warnings, "it yielded") > 0, "a yield is reported")
					expect(lastSummary(h).disabled == "all", "and switches the shadow off")
				end
				if name == "failingStart" then
					expect(#lines(h.warnings, "[ledger-shadow] not started") == 1, "a failed start is warned")
				end
			end
		end
	end
)

addCase("runs in Studio only", function(s: any)
	local h = started(s, { Wood = 5 }, nil, { studio = false })
	setState(h.player, "Ready")
	expect(h.port.add(h.player, "Wood", 1) == true, "add")
	h.flush()
	h.port.forget(h.player)
	expect(#lines(h.prints, "[ledger-") == 0 and #lines(h.warnings, "[ledger-") == 0, "silent")
	expect(#h.timers == 0, "no timer")
end)

addCase("log lines: ready at the seed, a summary per active period and on leave", function(s: any)
	local h = started(s, { Wood = 5, Gone = 3 }, nil, STUDIO)
	setState(h.player, "Ready")
	local ready = lines(h.prints, "[ledger-shadow] ready")
	expect(#ready == 1, "one ready line")
	expect(string.find(ready[1], "items=2 units=8 disabled=none", 1, true), ready[1])
	expect(#h.timers == 1 and h.timers[1].seconds == 60, "one timer")
	h.tick()
	expect(#lines(h.prints, "[ledger-shadow] player=") == 0, "silent without activity")
	expect(h.port.add(h.player, "Wood", 2) == true, "add")
	expect(h.inventory.remove(h.player, "Wood", 1) == true, "a vendor system")
	h.flush()
	h.tick()
	local got = lastSummary(h)
	expect(got.ops == "2", "two operations")
	local text = lines(h.prints, "[ledger-shadow] player=")[1]
	expect(string.find(text, "byOrigin=add:add=1,vendor:remove=1 ", 1, true), text)
	expect(#h.timers == 1, "armed again")
	h.port.forget(h.player)
	expect(#h.timers == 0, "cancelled on leave")
	expect(#lines(h.prints, "[ledger-shadow] player=") == 2, "summary on leave")
	h.port.forget(h.player)
	expect(#lines(h.prints, "[ledger-shadow] player=") == 2, "once")
end)

addCase("an unobserved change is found, reseeded, and does not hide the next one", function(s: any)
	local h = started(s, { Wood = 10, LeatherCap = 1 }, nil, STUDIO)
	local p = h.player
	setState(p, "Ready")
	local vendor = h.inventory
	local observer = h.observer()
	local function bypass(n: number)
		vendor.setMutationObserver(nil)
		expect(vendor.remove(p, "Wood", n) == true, "bypass")
		vendor.setMutationObserver(observer)
	end
	bypass(3)
	expect(#lines(h.warnings, "[ledger-parity]") == 0, "not compared yet")
	expect(h.port.add(p, "Stone", 1) == true, "the next operation compares")
	local found = lines(h.warnings, "[ledger-parity]")
	expect(#found == 1, "one item differs: " .. serialize(found))
	expect(
		string.find(found[1], "item=Wood expected=10 actual=7 grid=7 ledger=10 after=add:add", 1, true),
		found[1]
	)
	expect(h.port.remove(p, "Wood", 7) == true, "everything that is really there")
	expect(#lines(h.warnings, "[ledger-parity]") == 1, "the reseed took the real count")
	expect(h.port.add(p, "Wood", 4) == true, "add")
	bypass(4)
	expect(h.port.remove(p, "Wood", 1) == false, "nothing left; a refused call compares too")
	expect(#lines(h.warnings, "[ledger-parity]") == 2, "the second bypass is found")
	-- Without any further operation the timer finds it.
	bypass(h.port.addUpTo(p, "Wood", 2))
	h.tick()
	expect(#lines(h.warnings, "[ledger-parity]") == 3, "found by the timer")
	h.port.forget(p)
	local got = lastSummary(h)
	expect(got.mismatches == "3" and got.reseeds == "3", "counted: " .. serialize(got))
	expect(got.disabled == "none" and got.errors == "0", "still on")
end)

addCase("a ledger refusal stops only the ledger compare until the next seed", function(s: any)
	local h = started(s, { Wood = 5 }, nil, STUDIO)
	local p = h.player
	setState(p, "Ready")
	h.observer()(p, "remove", { Stone = -1 }) -- an operation on units nobody has
	expect(#lines(h.warnings, "[ledger-shadow] refused") == 1, "refused")
	expect(#lines(h.warnings, "code=underflow at=vendor:remove") == 1, "names code and origin")
	h.flush()
	local found = lines(h.warnings, "[ledger-parity]")
	expect(#found == 1, "the count map still compares")
	expect(string.find(found[1], "item=Stone expected=-1 actual=0 grid=0 ledger=off", 1, true), found[1])
	expect(h.port.add(p, "Wood", 1) == true, "add")
	h.port.forget(p)
	local got = lastSummary(h)
	expect(got.refusals == "1" and got.mismatches == "1" and got.disabled == "none", serialize(got))
end)

addCase("warnings are limited per period and all counted", function(s: any)
	local h = started(s, { Wood = 5 }, nil, STUDIO)
	setState(h.player, "Ready")
	for _ = 1, 40 do
		h.observer()(h.player, "add", { Stone = 1 })
		h.flush()
	end
	expect(#lines(h.warnings, "[ledger-") == 20, "20 lines")
	h.port.forget(h.player)
	local got = lastSummary(h)
	expect(got.mismatches == "40" and got.reseeds == "40" and got.silenced == "60", serialize(got))
end)

addCase("replace seeds again, also when it raises halfway", function(s: any)
	local h = started(s, { Wood = 5 }, nil, STUDIO)
	local p = h.player
	setState(p, "Ready")
	h.port.replace(p, { Stone = 4 })
	expect(#lines(h.warnings, "reseed player=" .. p.UserId .. " reason=replace") == 1, "logged")
	-- Raise in the last step: the grid is filled already.
	local slots = h.inventory.getSlots
	local calls = 0
	h.inventory.getSlots = function(...: any): any
		calls += 1
		if calls == 1 then
			error("projection boom")
		end
		return slots(...)
	end
	expect(not pcall(h.port.replace, p, { Wood = 7, LeatherCap = 1 }), "the error still reaches the caller")
	h.inventory.getSlots = slots
	expect(h.port.add(p, "Wood", 1) == true and h.port.remove(p, "Wood", 8) == true, "goes on")
	h.port.forget(p)
	local got = lastSummary(h)
	expect(got.mismatches == "0" and got.reseeds == "2" and got.errors == "0", serialize(got))
end)

for _, m in ipairs(MUTATORS) do
	table.insert(cases, {
		name = "PortBehaviour: load gate on Port."
			.. m.name
			.. " (refused + unchanged while not Ready; Ready control)",
		run = function(s: any)
			for _, state in ipairs(NOT_READY) do
				local h = started(s, m.contents)
				if m.prepare then
					m.prepare(h)
				end
				setState(h.player, state)
				local before = fingerprint(h)
				local results = table.pack(m.call(h))
				expect(
					m.refused(table.unpack(results, 1, results.n)),
					m.name .. " while " .. state .. " must be refused, got " .. serialize(results)
				)
				expect(
					fingerprint(h) == before,
					m.name .. " while " .. state .. " must leave state unchanged"
				)
				-- Positive control on the SAME prepared harness: Ready makes the identical call succeed.
				setState(h.player, "Ready")
				local okResults = table.pack(m.call(h))
				expect(
					m.accepted(h, table.unpack(okResults, 1, okResults.n)),
					m.name .. " while Ready must succeed, got " .. serialize(okResults)
				)
				expect(fingerprint(h) ~= before, m.name .. " while Ready must change state")
			end
		end,
	})
end

return cases
