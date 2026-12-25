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
local function harness(s: any): any
	local F = s.fakes
	local noop = function() end
	local world = F.newEnvironment(nil, { SurvivorCoreRemotes = true, SurvivorCoreRecipeData = true })
	local h: any = { warnings = {} }
	local function load(path: string, extra: any?): any
		local env = table.clone(world.env)
		env.Color3 = s.Color3
		env.warn = function(...: any)
			table.insert(h.warnings, table.concat({ ... }, " "))
		end
		env.print = noop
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
	h.port = load(PORT, {
		script = F.node({ "ServerScriptService", "EldoriaSurvivorCorePort" }),
		require = F.makeRequire(map, "Port"),
	})
	h.inventory = inventory
	h.player = F.newPlayer("PortTester")
	return h
end

-- Started Port (inventory + crafting + equipment) and a player whose ledger exists (replace done).
local function started(s: any, contents: { [string]: number }?, gameMode: string?): any
	local h = harness(s)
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
