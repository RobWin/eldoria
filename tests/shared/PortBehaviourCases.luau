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
-- Slice 3b of ADR 0027: behaviour parity with the code before the item ledger, lifecycle, faults, limits.
-- Slice 4a: SettlementLedger, the real SettlementSession and Settlement on this Port.
-- Slice 4b-2 step 6: PortWeapons, the `weapons` option with the real WeaponInstances and WeaponLedger.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module, read, Color3 }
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
	"ItemLedger",
	"InventoryGrants",
	"InventoryProtocol",
	"EnemyAttackProfiles",
	"LoadReadiness",
	"MovementModifiers",
	"DodgeRules",
	"BlockRules",
	"DirectionalMeleeConfig",
	"DirectionalMeleeRules", -- after BlockRules, which it requires
	"ComboRules",
	"HitReaction",
	"EquipmentCore",
	"FirstSuccessConfig",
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
-- opts: studio = true runs the Port as in Studio (parity check); start(h) -> options of Port.start (see `started`). h.flush() runs deferred work, h.tick() due timers.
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
	h.mods, h.load, h.fakes = map, load, F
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
	for _, name in ipairs({ "EquipmentOwner", "LedgerStore", "LedgerGridOps", "ItemRules" }) do
		map["ServerScriptService/" .. name] = load("src/server/" .. name .. ".luau")
	end
	-- h.store is the live LedgerStore; h.fault breaks it on purpose (see FAULTS); h.largest = most operations asked for.
	local storeModule = map["ServerScriptService/LedgerStore"]
	h.largest = 0
	map["ServerScriptService/LedgerStore"] = {
		new = function(deps: any): any
			local real, bulk = storeModule.new(deps)
			local store = table.clone(real)
			function store.plan(player: any, ops: any): ...any
				h.largest = math.max(h.largest, #ops)
				if h.fault == "plan refuses" then
					return nil, "rule-refused", "test", 1
				elseif h.fault == "plan raises" then
					error("plan boom")
				end
				return real.plan(player, ops)
			end
			function store.commit(player: any, token: any): ...any
				if h.fault == "commit refuses" then
					return false, "stale"
				elseif h.fault == "commit raises" then
					error("commit boom")
				end
				return real.commit(player, token)
			end
			h.store = store
			-- The bulk half commits on the real store, so it has its own faults.
			return store,
				{
					apply = function(player: any, ops: any): ...any
						h.largestBulk = math.max(h.largestBulk or 0, #ops)
						if string.match(h.fault or "", "refuses$") then
							return false, "stale"
						elseif string.match(h.fault or "", "raises$") then
							error("bulk boom")
						end
						return bulk.apply(player, ops)
					end,
				}
		end,
	}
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
	-- h.breakWrite = n: the n-th slot write from now on raises, once.
	function h.newPlayer(name: string): any
		local player = F.newPlayer(name)
		local set = player.SetAttribute
		function player.SetAttribute(self: any, key: string, value: any)
			if h.breakWrite ~= nil and string.match(key, "^Inv[SQ]") ~= nil then
				h.breakWrite -= 1
				if h.breakWrite == 0 then
					h.breakWrite = nil
					h.broke = true
					error("write boom")
				end
			end
			set(self, key, value)
		end
		-- The vendor's own setup of a player ends with this connection.
		local connect = player.AttributeChanged.Connect
		function player.AttributeChanged.Connect(...: any): any
			h.setups = (h.setups or 0) + 1
			return connect(...)
		end
		return player
	end
	h.player = h.newPlayer("PortTester")
	h.players = world.players or world.env.game:GetService("Players")
	h.player.Parent = h.players -- joined; the Port refuses an inventory for a player who is not
	h.storage = world.env.game:GetService("ServerStorage")
	return h
end

-- The production prefix is a GUID; tests take a fixed one, so every id and every tie-break by id repeats.
local IDS = { idPrefix = "g" }

-- Started Port (inventory + crafting + equipment) and a player whose ledger exists (replace done).
local function started(s: any, contents: { [string]: number }?, gameMode: string?, opts: any?): any
	local h = harness(s, opts)
	local modeName = gameMode or "normal"
	local options = if opts ~= nil and opts.start ~= nil then opts.start(h) else IDS
	expect(h.port.start(options) == true, "Port.start failed: " .. table.concat(h.warnings, " | "))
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
	expect(h.port.loadRest(h.player) ~= nil, "replace must finish the load")
	return h
end

-- Everything a refused mutation must leave untouched (EldoriaLoadState itself excluded).
-- anySlot: which vendor slot holds an item does not count (a repaired projection may use another one).
local function fingerprint(h: any, anySlot: boolean?): string
	local attrs = h.player:GetAttributes()
	attrs.EldoriaLoadState = nil
	if anySlot then
		for key in pairs(table.clone(attrs)) do
			if string.match(key, "^Inv[SQ]") then
				attrs[key] = nil
			end
		end
	end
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
	"ElderStaff",
	"OldSword",
}
local SLOTS = { "head", "chest", "offhand", "ring1", "ring2", "weapon1", "weapon2" }

-- What a player can notice, without ids and revision numbers: counts, grid cells, worn pieces.
local function visible(h: any): string
	local cells = {}
	for _, stack in ipairs(h.port.gridSnapshot(h.player).stacks) do
		table.insert(
			cells,
			string.format(
				"%02d,%02d %s x%d %dx%d %s",
				stack.y,
				stack.x,
				stack.itemId,
				stack.quantity,
				stack.w,
				stack.h,
				tostring(stack.secured)
			)
		)
	end
	table.sort(cells)
	local worn: { [string]: string } = {}
	for _, piece in ipairs(h.port.wornPieces(h.player)) do
		worn[piece.slot] = piece.itemId
	end
	local slots: { [string]: number } = {}
	for _, slot in ipairs(h.inventory.getSlots(h.player)) do
		slots[slot.itemId] = (slots[slot.itemId] or 0) + slot.qty
	end
	return serialize({ counts = h.port.projection(h.player), slots = slots, cells = cells, worn = worn })
end

local function digest(text: string): number
	local sum = 7
	for i = 1, #text do
		sum = (sum * 31 + string.byte(text, i)) % 2147483648
	end
	return sum
end

-- One seeded sequence over every Port function that changes items, plus the direct vendor calls. Returns
-- one line per step: what the game answered and what the player has afterwards. Deferred work runs only
-- between two operations.
local function playRandom(s: any, seed: number, steps: number, opts: any?): ({ string }, any, any)
	local state = seed
	local function roll(n: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % n + 1
	end
	local h = started(s, { Wood = 30, LeatherCap = 1, NoSuchItem = 3 }, "hardcore", opts)
	local p, port = h.player, h.port
	setState(p, "Ready")
	local answers: { string } = { visible(h) }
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
				local ok, code = port.equip(p, stackId(), nil)
				return ok, code
			end,
		},
		{
			"equip",
			function()
				local stack =
					firstStack(h, ({ "LeatherCap", "WoodenShield", "WoodenSword", "CopperRing" })[roll(4)])
				local ok, code = port.equip(p, if stack then stack.instanceId else "none", nil)
				return ok, code
			end,
		},
		{
			"unequip",
			function()
				local ok, code = port.unequip(p, SLOTS[roll(#SLOTS)])
				return ok, code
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
			"rearrange",
			function()
				local stacks = port.gridSnapshot(p).stacks
				local other = if #stacks > 0 then stacks[roll(#stacks)] else { x = 0, y = 0 }
				return port.layout(p, {
					kind = ({ "move", "rotate", "merge" })[roll(3)],
					id = stackId(),
					x = if roll(2) == 1 then other.x else roll(10) - 1,
					y = other.y,
					rot = roll(2) - 1,
				})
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
				return (h.inventory.remove(p, item(), 1))
			end,
		},
		{
			"vendor",
			function()
				return (h.inventory.add(p, item(), 1))
			end,
		},
		{
			"journey",
			function()
				local worn = port.wornItems(p)
				port.detachWorn(p)
				for _, slot in ipairs(SLOTS) do
					if worn[slot] ~= nil then
						port.add(p, worn[slot], 1)
						port.equipArrived(p, slot, worn[slot])
					end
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
		table.insert(answers, step .. name .. serialize(results) .. visible(h))
		if roll(3) == 1 then
			h.flush()
		end
		if roll(50) == 1 then
			h.tick()
		end
	end
	h.flush()
	return answers, h, done
end

-- Behaviour parity (ADR 0027 slice 3b part B). Digests of the lines of playRandom, one per 50 steps, recorded
-- from the code BEFORE the ledger became the authority (origin/main 8430020f). A deliberate change of what a
-- player can notice, or of the item catalog, needs a new recording; anything else that differs is a bug.
local PARITY_STEPS = 400
local PARITY: { [number]: { number } } = {
	{ 1167033331, 247943150, 1929427511, 636825278, 356763819, 1511192500, 990565625, 149926817, 404997470 },
	{ 927598328, 630416864, 1463174416, 1722825783, 76763832, 1679733106, 524621438, 1284471011, 327985601 },
	{
		673676707,
		1654142789,
		1168134097,
		1582846125,
		682740263,
		338123556,
		518987790,
		1459837426,
		1517967949,
	},
	{
		1760191536,
		1756622381,
		1572852747,
		1181820124,
		344751218,
		1581924836,
		1264340386,
		1204146050,
		296191681,
	},
	{ 394412221, 1682447508, 68140702, 674291038, 472790393, 1169294657, 985991454, 453085949, 1145059320 },
	{
		427395276,
		1744436256,
		939313883,
		1930772709,
		1464057626,
		2068731158,
		259370453,
		1077507450,
		1698844572,
	},
}

local function parityDigests(answers: { string }): { number }
	local out = {}
	for first = 1, #answers, 50 do
		local last = math.min(#answers, first + 49)
		table.insert(out, digest(table.concat(answers, "\n", first, last)))
	end
	return out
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

local function isRefused(ok: any): boolean
	return ok == false
end

-- The chest of the player as text, "3xWood 1xHerb", in ledger order.
local function chestText(h: any): string
	local out = {}
	for _, entry in ipairs(h.port.stashEntries(h.player) or {}) do
		table.insert(out, entry.quantity .. "x" .. entry.itemId)
	end
	return table.concat(out, " ")
end

local function fillChest(h: any, items: { any })
	local ok, code = h.port.stashImport(h.player, { grow = {}, take = {}, new = items })
	expect(ok == true, "chest setup: " .. tostring(code))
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
		refused = function(ok: any, code: any): boolean
			return ok == false and (code == "unavailable" or code == "failed")
		end,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "WoodenSword") == 1 and qty(h, "Wood") == 0
		end,
	},
	{
		name = "stashDeposit",
		contents = { Wood = 5 },
		call = function(h: any): ...any
			return h.port.stashDeposit(h.player, "Wood", 2, { new = { { itemId = "Wood", quantity = 2 } } })
		end,
		refused = isRefused,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 3 and chestText(h) == "2xWood"
		end,
	},
	{
		name = "stashWithdraw",
		contents = {},
		prepare = function(h: any)
			fillChest(h, { { itemId = "Wood", quantity = 4 } })
		end,
		call = function(h: any): ...any
			local entry = h.port.stashEntries(h.player)[1]
			local take = { { instanceId = entry.instanceId, quantity = 3 } }
			return h.port.stashWithdraw(h.player, "Wood", 3, { take = take })
		end,
		refused = isRefused,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 3 and chestText(h) == "1xWood"
		end,
	},
	{
		name = "stashPay",
		contents = { Wood = 5, Stone = 2 },
		call = function(h: any): ...any
			return h.port.stashPay(h.player, { Wood = 4, Stone = 2 })
		end,
		refused = isRefused,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 1 and qty(h, "Stone") == 0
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
			h.port.setEquipmentMoved(function(who: any)
				expect(who == p, "who")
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

table.insert(cases, {
	name = "PortParity: the recorded play gives the same answers, counts, cells and worn pieces",
	run = function(s: any)
		for seed = 1, 6 do
			local got = parityDigests((playRandom(s, seed * 7919, PARITY_STEPS, nil)))
			local want = PARITY[seed] or {}
			for index, value in ipairs(got) do
				expect(
					value == want[index],
					string.format(
						"seed %d differs from line %d on: { %s }",
						seed,
						index * 50 - 49,
						table.concat(got, ", ")
					)
				)
			end
		end
	end,
})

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

-- ADR 0027 slice 3b: the ledger is the only authority -------------------------------------------------------
local function addCase(name: string, run: (any) -> ())
	table.insert(cases, { name = "PortLedger: " .. name, run = run })
end

-- The vendor slots show exactly the carried entries of the record; every entry is accounted for.
local function checkProjection(h: any, player: any, label: string)
	local held: { [string]: number } = {}
	local record = h.store.record(player)
	for _, entry in ipairs(if record then record.entries else {}) do
		if entry.location == "carried" then
			held[entry.itemId] = (held[entry.itemId] or 0) + entry.quantity
		end
	end
	local shown: { [string]: number } = {}
	for _, slot in ipairs(h.inventory.getSlots(player)) do
		shown[slot.itemId] = (shown[slot.itemId] or 0) + slot.qty
	end
	expect(
		serialize(shown) == serialize(held),
		label .. ": slots " .. serialize(shown) .. " " .. serialize(held)
	)
	expect(serialize(h.port.projection(player)) == serialize(held), label .. ": Port.projection")
end

local function wear(h: any, itemId: string, slot: string)
	setState(h.player, "Ready")
	local ok, code = h.port.equip(h.player, firstStack(h, itemId).instanceId, slot)
	expect(ok == true, "wear " .. itemId .. ": " .. tostring(code))
end

local function isFalse(ok: any): boolean
	return ok == false
end

-- The other changes of items, next to MUTATORS.
local MORE: { Mutator } = {
	{
		name = "equip (swap)",
		contents = { LeatherCap = 1, IronHelm = 1 },
		prepare = function(h: any)
			wear(h, "LeatherCap", "head")
		end,
		call = function(h: any): ...any
			return h.port.equip(h.player, firstStack(h, "IronHelm").instanceId, nil)
		end,
		refused = refusedCode,
		accepted = function(h: any): boolean
			return h.port.wornItems(h.player).head == "IronHelm" and qty(h, "LeatherCap") == 1
		end,
	},
	{
		name = "equipArrived",
		contents = { LeatherCap = 1 },
		call = function(h: any): ...any
			return h.port.equipArrived(h.player, "head", "LeatherCap")
		end,
		refused = isFalse,
		accepted = function(h: any, ok: any): boolean
			return ok == true and h.port.wornItems(h.player).head == "LeatherCap"
		end,
	},
	{
		name = "dropWorn",
		contents = { LeatherCap = 1 },
		prepare = function(h: any)
			wear(h, "LeatherCap", "head")
		end,
		call = function(h: any): ...any
			return h.port.dropWorn(h.player, h.port.wornPieces(h.player)[1].instanceId)
		end,
		refused = function(ok: any, code: any, basket: any): boolean
			return ok == false and code == "unavailable" and basket == nil
		end,
		accepted = function(h: any, ok: any, _code: any, basket: any): boolean
			return ok == true and basket.itemId == "LeatherCap" and h.port.wornCount(h.player) == 0
		end,
	},
	{
		name = "restoreDropped",
		contents = {},
		call = function(h: any): ...any
			return h.port.restoreDropped(h.player, { itemId = "Wood", count = 3 })
		end,
		refused = refusedCode,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 3
		end,
	},
	{
		name = "detachWorn",
		contents = { LeatherCap = 1, CopperRing = 1 },
		prepare = function(h: any)
			wear(h, "LeatherCap", "head")
			wear(h, "CopperRing", "ring1")
		end,
		call = function(h: any): ...any
			h.port.detachWorn(h.player)
		end,
		refused = function(): boolean
			return true
		end,
		accepted = function(h: any): boolean
			return h.port.wornCount(h.player) == 0
		end,
	},
	{
		name = "stashWorn",
		contents = { LeatherCap = 1, CopperRing = 1 },
		prepare = function(h: any)
			wear(h, "LeatherCap", "head")
			wear(h, "CopperRing", "ring1")
		end,
		call = function(h: any): ...any
			h.port.stashWorn(h.player)
		end,
		refused = function(): boolean
			return true
		end,
		accepted = function(h: any): boolean
			local chest = chestText(h)
			return h.port.wornCount(h.player) == 0
				and (chest == "1xLeatherCap 1xCopperRing" or chest == "1xCopperRing 1xLeatherCap")
		end,
	},
	{
		name = "stashImport",
		contents = { Wood = 1 },
		call = function(h: any): ...any
			local change =
				{ new = { { itemId = "Wood", quantity = 500 }, { itemId = "Herb", quantity = 2 } } }
			local called, ok = pcall(h.port.stashImport, h.player, change)
			return called and ok
		end,
		refused = isRefused,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 1 and chestText(h) == "500xWood 2xHerb"
		end,
	},
	{
		name = "stashClear",
		contents = { Wood = 1 },
		prepare = function(h: any)
			fillChest(h, { { itemId = "Wood", quantity = 500 }, { itemId = "Herb", quantity = 2 } })
		end,
		call = function(h: any): ...any
			local called, ok = pcall(h.port.stashClear, h.player)
			return called and ok
		end,
		refused = isRefused,
		accepted = function(h: any, ok: any): boolean
			return ok == true and qty(h, "Wood") == 1 and chestText(h) == ""
		end,
	},
	{
		name = "drainForDeath (worn, hardcore)",
		contents = { LeatherCap = 1, LeatherJerkin = 1 },
		prepare = function(h: any)
			wear(h, "LeatherCap", "head")
			wear(h, "LeatherJerkin", "chest")
		end,
		call = function(h: any): ...any
			return h.port.drainForDeath(h.player, {})
		end,
		refused = function(basket: any): boolean
			return next(basket) == nil
		end,
		accepted = function(h: any, basket: any): boolean
			return basket.LeatherCap == 1 and basket.LeatherJerkin == 1 and h.port.wornCount(h.player) == 0
		end,
	},
	{
		name = "replace",
		contents = { LeatherCap = 1, Wood = 5 },
		prepare = function(h: any)
			wear(h, "LeatherCap", "head")
		end,
		call = function(h: any): ...any
			return (pcall(h.port.replace, h.player, { Stone = 2 }))
		end,
		refused = isFalse,
		accepted = function(h: any, ok: any): boolean
			local rest = h.port.loadRest(h.player).overflow
			return ok == true
				and qty(h, "Wood") == 0
				and qty(h, "Stone") == 2
				and h.port.wornCount(h.player) == 0
				and #rest == 1
				and rest[1].itemId == "LeatherCap"
		end,
	},
}

local FAULTS = { "plan refuses", "plan raises", "commit refuses", "commit raises", "write 1", "write 2" }

for _, list in ipairs({ MUTATORS, MORE }) do
	for _, m in ipairs(list) do
		addCase(
			"faults in " .. m.name .. ": nothing changes, slots and ledger agree, then it works",
			function(s: any)
				for _, fault in ipairs(FAULTS) do
					local label = m.name .. ", " .. fault
					local h = started(s, m.contents, "hardcore")
					if m.prepare then
						m.prepare(h)
					end
					setState(h.player, "Ready")
					local before, record = fingerprint(h, true), h.store.record(h.player)
					local write = string.match(fault, "^write (%d)$")
					h.broke = write == nil
					if write ~= nil then
						h.breakWrite = tonumber(write)
					else
						h.fault = fault
					end
					local results = table.pack(m.call(h))
					h.fault, h.breakWrite = nil, nil
					checkProjection(h, h.player, label)
					if not h.broke then
						-- This change writes no (second) slot, so there was nothing to break.
						expect(m.accepted(h, table.unpack(results, 1, results.n)), label .. ": control")
						continue
					end
					expect(
						m.refused(table.unpack(results, 1, results.n)),
						label .. ": must be refused, got " .. serialize(results)
					)
					expect(h.store.record(h.player) == record, label .. ": the record is another one")
					expect(
						fingerprint(h, true) == before,
						label .. ": " .. before .. " -> " .. fingerprint(h, true)
					)
					expect(#h.warnings > 0, label .. ": warned")
					results = table.pack(m.call(h))
					expect(
						m.accepted(h, table.unpack(results, 1, results.n)),
						label .. ": must work again, got " .. serialize(results)
					)
					checkProjection(h, h.player, label .. ", again")
				end
			end
		)
	end
end

addCase(
	"random play in Studio: the parity check never speaks and nothing is refused by the ledger",
	function(s: any)
		local played: { [string]: number } = {}
		for seed = 11, 13 do
			local _, h, done = playRandom(s, seed * 7919, 300, STUDIO)
			for _, needle in ipairs({ "[ledger", "not made", "not rebuilt", "refused with", "not committed" }) do
				local found = lines(h.warnings, needle)
				expect(#found == 0, "seed " .. seed .. ": " .. tostring(found[1]))
			end
			checkProjection(h, h.player, "seed " .. seed)
			for name, n in pairs(done) do
				played[name] = (played[name] or 0) + n
			end
		end
		for _, name in ipairs({ "add", "remove", "equip", "unequip", "dropWorn", "layout", "dropStack" }) do
			expect((played[name] or 0) > 0, "never happened: " .. name .. " " .. serialize(played))
		end
	end
)

addCase(
	"Studio parity check: a slot changed behind the ledger is reported and repaired; not outside Studio",
	function(s: any)
		for _, studio in ipairs({ true, false }) do
			local h = started(s, { Wood = 5 }, nil, { studio = studio })
			setState(h.player, "Ready")
			local slot = nil
			for key, value in pairs(h.player:GetAttributes()) do
				if value == "Wood" and string.match(key, "^InvSlot_") then
					slot = string.gsub(key, "^InvSlot_", "")
				end
			end
			h.player:SetAttribute("InvQty_" .. slot, 9)
			expect(qty(h, "Wood") == 9, "forged")
			expect(h.port.projection(h.player).Wood == 5, "the server reads the ledger")
			expect(h.port.add(h.player, "Stone", 1) == true, "next change")
			expect(#lines(h.warnings, "[ledger-parity]") == (if studio then 1 else 0), "reported in Studio")
			expect(qty(h, "Wood") == (if studio then 5 else 9), "repaired in Studio")
		end
	end
)

addCase(
	"lifecycle: replace before or after the vendor's own player setup gives the same inventory",
	function(s: any)
		local contents = { Wood = 30, LeatherCap = 1, Bandage = 4 }
		local early = started(s, contents) -- the vendor has not seen this player yet
		expect(early.setups == nil, "no setup so far")
		checkProjection(early, early.player, "before the setup")
		early.players:join(early.player)
		early.flush()
		expect(early.setups == 1, "the REAL initPlayer ran")
		checkProjection(early, early.player, "after the setup")

		local late = harness(s)
		expect(late.port.start(IDS), "start")
		late.players:join(late.player)
		late.flush()
		expect(late.setups == 1, "the REAL initPlayer ran")
		expect(late.store.record(late.player) == nil, "and created nothing")
		setState(late.player, "Loading")
		expect(late.port.replace(late.player, contents) ~= nil, "replace")
		checkProjection(late, late.player, "replace last")
		expect(
			serialize(early.port.projection(early.player)) == serialize(late.port.projection(late.player)),
			"same"
		)
		setState(early.player, "Ready")
		expect(early.port.add(early.player, "Stone", 2) == true, "writes go on")
		checkProjection(early, early.player, "and stay equal")
	end
)

-- Every write refuses, every read is empty, and no record appears.
local function expectNobody(h: any, p: any, label: string)
	setState(p, "Ready")
	local port = h.port
	local cell = { kind = "move", id = "g1", x = 0, y = 0, rot = 0 }
	for name, answer in pairs({
		add = port.add(p, "Wood", 1),
		addBasket = port.addBasket(p, { Wood = 1 }),
		remove = port.remove(p, "Wood", 1),
		craft = port.craft(p, "WoodenSword"),
		layout = port.layout(p, cell),
		dropStack = port.dropStack(p, "g1"),
		dropWorn = port.dropWorn(p, "g1"),
		restoreDropped = port.restoreDropped(p, { itemId = "Wood", count = 1 }),
		equip = port.equip(p, "g1", "head"),
		unequip = port.unequip(p, "head"),
		equipArrived = port.equipArrived(p, "head", "LeatherCap"),
		["vendor add"] = h.inventory.add(p, "Wood", 1),
		["vendor remove"] = h.inventory.remove(p, "Wood", 1),
	}) do
		expect(answer == false, label .. ": " .. tostring(name) .. " must refuse")
	end
	expect(port.addUpTo(p, "Wood", 1) == 0, label .. ": addUpTo")
	expect(next(port.drainForDeath(p, {})) == nil, label .. ": drainForDeath")
	port.detachWorn(p)
	expect(next(port.projection(p)) == nil and port.wornCount(p) == 0, label .. ": reads are empty")
	expect(port.loadRest(p) == nil and h.store.record(p) == nil, label .. ": nothing was created")
	expect(#h.inventory.getSlots(p) == 0, label .. ": no slot written")
end

addCase("lifecycle: without a record nothing can be written; only Port.replace creates one", function(s: any)
	local h = started(s, { Wood = 5 })
	local other = h.newPlayer("Other")
	h.players:join(other)
	h.flush()
	expectNobody(h, other, "before the load")
	expect(h.port.replace(other, { Stone = 1 }).Stone == 1, "loaded")
	checkProjection(h, other, "loaded")
	expect(h.port.projection(h.player).Wood == 5, "the first player is untouched")
end)

addCase(
	"lifecycle: gone is gone - forget with and without a record, no parent, late plans, a new Player object",
	function(s: any)
		local h = started(s, { Wood = 5, LeatherCap = 1 })
		wear(h, "LeatherCap", "head")
		local token = h.store.plan(h.player, {
			{ op = "consume", instanceId = firstStack(h, "Wood").instanceId, quantity = 1 },
		})
		expect(token ~= nil, "a plan")
		h.port.forget(h.player)
		expect(h.store.commit(h.player, token) == false, "a late commit is refused")
		expect(h.port.replace(h.player, { Wood = 1 }) == nil, "a late load answers nil")
		expect(h.port.loadRest(h.player) == nil and h.store.record(h.player) == nil, "nothing came back")
		expect(h.port.projection(h.player).Wood == nil, "reads empty")

		local ghost = h.newPlayer("Ghost") -- left before the load began
		ghost.Parent = h.players
		h.port.forget(ghost)
		expect(h.port.replace(ghost, { Wood = 1 }) == nil, "forgotten without a record")
		expectNobody(h, ghost, "ghost")

		local orphan = h.newPlayer("Orphan")
		expect(h.port.replace(orphan, { Wood = 1 }) == nil and h.store.record(orphan) == nil, "no parent")
		h.players:join(orphan)
		expect(h.port.replace(orphan, { Wood = 1 }).Wood == 1, "later it can load")

		local again = h.newPlayer("PortTester") -- the same person, a new Player object
		again.UserId = h.player.UserId
		h.players:join(again)
		expect(h.port.replace(again, { Stone = 2 }).Stone == 2, "a new visit")
		expect(
			h.port.projection(again).Wood == nil and h.port.wornCount(again) == 0,
			"nothing of the last one"
		)
	end
)

addCase(
	"lifecycle: a refused replace reaches neither the inventory sync nor the player's client",
	function(s: any)
		local h = harness(s)
		expect(h.port.start(IDS), "start")
		local calls = {}
		h.mods["SurvivorCore/foundation/Hooks"] = {
			on = function(): any
				return function() end
			end,
		}
		local adapter = h.mods["Eldoria/SurvivorCoreAdapter"]
		local make = adapter.newInventorySync
		adapter.newInventorySync = function(deps: any): any
			local sync = table.clone(make(deps))
			local begin = sync.beginReplace
			function sync.beginReplace(player: any): any
				table.insert(calls, player)
				return begin(player)
			end
			return sync
		end
		expect(h.port.onInventoryChanged(function() end) == true, table.concat(h.warnings, " "))
		h.port.forget(h.player)
		expect(h.port.replace(h.player, {}) == nil and #calls == 0, "refused before the sync")
		local other = h.newPlayer("Other")
		other.Parent = h.players
		expect(h.port.replace(other, {}) ~= nil and #calls == 1, "control")
	end
)

addCase(
	"every item in every slot, alone and next to another piece: the ledger accepts what EquipmentCore accepts",
	function(s: any)
		local h = started(s)
		local p, port = h.player, h.port
		local items = h.mods["Eldoria/ItemData"].Items
		local core = h.mods["Eldoria/EquipmentCore"].create(nil)
		setState(p, "Ready")
		local slots: { any } = table.clone(core.SLOT_ORDER)
		table.insert(slots, "tail")
		local ids, kinds, seen = {}, {}, {}
		for id in pairs(items) do
			table.insert(ids, id)
		end
		table.sort(ids)
		for _, id in ipairs(ids) do
			local def = items[id]
			local key = tostring(def.equipSlot) .. "/" .. tostring(def.type) .. "/" .. tostring(def.twoHanded)
			if not seen[key] then
				seen[key] = true
				table.insert(kinds, id)
			end
		end
		local function try(state: any, itemId: string, slot: any, label: string): (boolean, any)
			local stack = firstStack(h, itemId)
			expect(stack ~= nil, label .. ": in the grid")
			local plan = core.planEquip(
				state,
				items,
				{ instanceId = stack.instanceId, itemId = itemId, extras = {}, quantity = stack.quantity },
				slot,
				{}
			)
			local ok, code = port.equip(p, stack.instanceId, slot)
			expect(
				ok == (type(plan) == "table"),
				string.format("%s: core %s, port %s", label, type(plan), tostring(code))
			)
			return ok, if type(plan) == "table" then plan.state else state
		end
		local single, pairsDone = 0, 0
		for _, id in ipairs(ids) do
			for i = 1, #slots + 1 do -- the last one: no slot named
				port.replace(p, { [id] = 1 })
				if try(core.new(), id, slots[i], id .. " in " .. tostring(slots[i])) then
					single += 1
				end
			end
		end
		for _, first in ipairs(kinds) do
			for _, slot in ipairs(slots) do
				for _, second in ipairs(kinds) do
					port.replace(
						p,
						if first == second then { [first] = 1 } else { [first] = 1, [second] = 1 }
					)
					local label = first .. " in " .. slot .. ", then " .. second
					local ok, state = try(core.new(), first, slot, label)
					if not ok then
						break -- this first piece does not go there
					end
					if first ~= second then
						for _, other in ipairs(slots) do
							if try(state, second, other, label .. " in " .. other) then
								pairsDone += 1
								break
							end
						end
					end
				end
			end
		end
		expect(single > 20 and pairsDone > 20, "combinations: " .. single .. ", " .. pairsDone)
		expect(
			#lines(h.warnings, "[ledger]") == 0,
			"no ledger refusal: " .. tostring(lines(h.warnings, "[ledger]")[1])
		)
	end
)

addCase("the largest batches stay far below the operation limit", function(s: any)
	local limit = s.fakes ~= nil and harness(s).mods["Eldoria/ItemLedger"].LIVE_MAX_OPS
	local h = started(s, {}, "hardcore")
	local p, port = h.player, h.port
	setState(p, "Ready")
	for slot, itemId in pairs({
		head = "LeatherCap",
		chest = "LeatherJerkin",
		legs = "PaddedTrousers",
		feet = "TravelBoots",
		hands = "LeatherGloves",
		ring1 = "CopperRing",
		neck = "WardAmulet",
		offhand = "WoodenShield",
	}) do
		expect(port.add(p, itemId, 1), "add " .. itemId)
		wear(h, itemId, slot)
	end
	expect(port.wornCount(p) == 8, "dressed")
	local coins = port.fitCount(p, "BanditCoin")
	local size = port.gridSnapshot(p)
	expect(port.addBasket(p, { BanditCoin = coins }) == true, "one basket fills the grid")
	expect(#port.gridSnapshot(p).stacks == size.w * size.h, "every cell is a stack")
	expect(h.largest >= size.w * size.h, "one batch: " .. h.largest)
	-- Everything goes and as much comes back in one batch: the most that a grid can ask for.
	local ok, code = h.inventory.exchange(p, { BanditCoin = coins }, { Herb = 1 })
	expect(ok == true, "exchange: " .. tostring(code))
	expect(port.remove(p, "Herb", 1) and port.addBasket(p, { BanditCoin = coins }), "full again")
	local basket = port.drainForDeath(p, {})
	expect(basket.BanditCoin == coins and basket.LeatherCap == 1 and port.wornCount(p) == 0, "hardcore death")
	expect(#port.gridSnapshot(p).stacks == 0, "nothing left")
	expect(port.addBasket(p, { BanditCoin = coins }) == true, "full")
	expect(next(port.replace(p, {})) == nil, "a full clear")
	print(string.format("ledger batches: largest %d of %d operations", h.largest, limit))
	expect(h.largest <= limit / 2, "largest batch: " .. h.largest)
	expect(#lines(h.warnings, "[ledger]") == 0, "none refused")
end)

addCase(
	"instance ids: a fresh prefix per server, never longer than 64, unique over a long play",
	function(s: any)
		local h = harness(s)
		expect(h.port.start() == true, "the production prefix")
		h.port.replace(h.player, { Wood = 1 })
		local id = firstStack(h, "Wood").instanceId
		expect(string.match(id, "^00000000111122223333444444444444%-%d+$") ~= nil, "GUID and counter: " .. id)
		expect(#id + 12 <= 64, "room for the counter")
		expect(
			harness(s).port.start({ idPrefix = string.rep("x", 41) }) == false,
			"a prefix that is too long"
		)
	end
)

-- Not a limit: prints what the whole way costs in Lune (derive the grid, translate, plan, slots, commit).
addCase("cost of one change in Lune (printed only)", function(s: any)
	for _, stacks in ipairs({ 10, 30, 59 }) do
		local h = started(s)
		local p, port = h.player, h.port
		setState(p, "Ready")
		local size = harness(s).mods["Eldoria/ItemData"].Get("BanditCoin").maxStack
		expect(port.add(p, "BanditCoin", stacks * size), "fill")
		local times = {}
		for i = 1, 60 do
			local from = os.clock()
			local ok = if i % 2 == 1 then port.add(p, "Herb", 1) else port.remove(p, "Herb", 1)
			table.insert(times, (os.clock() - from) * 1000)
			expect(ok == true, "change " .. i)
		end
		table.sort(times)
		print(
			string.format(
				"ledger cost with %d stacks: median %.2f ms, p95 %.2f ms",
				stacks,
				times[30],
				times[57]
			)
		)
	end
end)

-- ADR 0027 slice 4a: the REAL SettlementSession on the real Port, gate and LedgerStore -----------------------------
-- options: capacity; hideout = true (stages, one plot); noRecord = true (joined, but Port.replace has not run yet).
-- Weapon records are a plain list here; the real ones travel in PortMovementCases.
local function chestWorld(s: any, contents: { [string]: number }, options: any?): any
	local o: any = options or {}
	local h: any
	if o.noRecord then
		h = harness(s)
		expect(h.port.start(IDS), "start")
	else
		h = started(s, contents)
	end
	setState(h.player, "Ready")
	local settlement = s.load("src/shared/Eldoria/Settlement.luau")
	local hideout = s.load("src/shared/Eldoria/Hideout.luau")
	local items = h.mods["Eldoria/ItemData"]
	local now, ops = 0, 0
	h.weapons = {} -- { [itemId] = { record } }, what lies in the chest
	h.weaponClears = 0
	local function yes(): boolean
		return true
	end
	h.session = s.load("src/shared/Eldoria/SettlementSession.luau").new(settlement, items.Get, {
		projection = h.port.projection,
		pay = h.port.stashPay,
		stash = {
			entries = h.port.stashEntries,
			deposit = h.port.stashDeposit,
			withdraw = h.port.stashWithdraw,
			import = h.port.stashImport,
			clear = h.port.stashClear,
		},
		worn = h.port.wornItems,
		detachWorn = h.port.stashWorn,
		equipArrived = h.port.equipArrived,
		exportWeapons = function(): any
			return if next(h.weapons) then h.weapons else nil
		end,
		importWeapons = function(_: any, weapons: any)
			for itemId, list in pairs(weapons) do
				h.weapons[itemId] = h.weapons[itemId] or {}
				table.move(list, 1, #list, #h.weapons[itemId] + 1, h.weapons[itemId])
			end
		end,
		clearWeapons = function()
			h.weaponClears += 1
			h.weapons = {}
		end,
		unitAttributes = o.unitAttributes,
		isLoaded = h.port.isLoaded,
		alive = yes,
		inRange = yes,
		isStudio = yes,
		depositRule = yes,
		lootReady = function(): boolean
			return h.lootReady == true
		end,
		stashCapacity = function(): number
			return o.capacity or 20
		end,
		clock = function(): number
			now += 1
			return now
		end,
		hideout = if o.hideout then hideout else nil,
		plots = if o.hideout
			then s.load("src/shared/Eldoria/HideoutPlots.luau").new({ { id = "plotA", size = 120 } })
			else nil,
		canPurchase = yes,
		warn = function(text: string)
			table.insert(h.warnings, "session: " .. text)
		end,
	})
	h.session.join(h.player)
	function h.send(kind: string, itemId: string?, quantity: number?, toStage: string?): any
		ops += 1
		local view = h.session.view(h.player)
		return h.session.handle(h.player, {
			kind = kind,
			opId = "op" .. ops,
			expectedRevision = if kind == "purchase" then view.hideout.revision else view.revision,
			itemId = itemId,
			quantity = quantity,
			toStage = toStage,
		})
	end
	h.settlement = settlement
	return h
end

local function addChest(name: string, run: (any) -> ())
	table.insert(cases, { name = "SettlementLedger: " .. name, run = run })
end

-- "2xHerb 3xWood": everything the player owns, wherever it lies.
local function owned(h: any): string
	local totals: { [string]: number } = {}
	for _, entry in ipairs(h.store.record(h.player).entries) do
		totals[entry.itemId] = (totals[entry.itemId] or 0) + entry.quantity
	end
	return serialize(totals)
end

addChest("deposit and withdraw are one commit each; a whole stack keeps its id", function(s: any)
	local h = chestWorld(s, { Wood = 5, OldSword = 1 })
	local sword = firstStack(h, "OldSword").instanceId
	local all, revision = owned(h), h.store.record(h.player).revision
	expect(h.send("deposit", "OldSword", 1).code == "deposited", "sword")
	expect(h.store.record(h.player).revision == revision + 1, "one commit")
	expect(h.port.stashEntries(h.player)[1].instanceId == sword, "the same item")
	expect(h.send("deposit", "Wood", 3).code == "deposited", "wood")
	expect(chestText(h) == "1xOldSword 3xWood" and qty(h, "Wood") == 2, chestText(h))
	expect(h.send("withdraw", "OldSword", 1).code == "withdrawn", "sword back")
	expect(firstStack(h, "OldSword").instanceId == sword, "still the same item")
	expect(h.send("withdraw", "Wood", 3).code == "withdrawn" and chestText(h) == "", "wood back")
	expect(owned(h) == all, "nothing made, nothing lost")
	expect(h.store.record(h.player).revision == revision + 4, "four commits")
	checkProjection(h, h.player, "at the end")
end)

addChest("a refused commit moves nothing: deposit, withdraw, upgrade and purchase", function(s: any)
	for _, fault in ipairs({ "plan refuses", "plan raises", "commit refuses", "commit raises" }) do
		local h = chestWorld(s, { Wood = 20, Stone = 10, BanditCoin = 10 }, { hideout = true })
		expect(h.send("deposit", "Wood", 2).ok, "setup")
		local record = h.store.record(h.player)
		local view = serialize(h.session.view(h.player))
		h.fault = fault
		for kind, code in pairs({
			deposit = "remove-failed",
			withdraw = "grant-failed",
			upgrade = "upgrade-failed",
			purchase = "purchase-failed",
		}) do
			local item = if kind == "deposit" or kind == "withdraw" then "Wood" else nil
			local result = h.send(kind, item, if item then 1 else nil, "campfire")
			expect(result.ok == false and result.code == code, fault .. ", " .. kind .. ": " .. result.code)
			expect(h.store.record(h.player) == record, fault .. ", " .. kind .. ": the record changed")
			expect(serialize(h.session.view(h.player)) == view, fault .. ", " .. kind .. ": the view changed")
		end
		h.fault = nil
		checkProjection(h, h.player, fault)
		expect(h.send("upgrade").ok and h.send("purchase", nil, nil, "campfire").ok, "works again")
		expect(h.send("withdraw", "Wood", 2).ok and h.send("deposit", "Wood", 1).ok, "both ways")
	end
end)

addChest("a price is one commit", function(s: any)
	local h = chestWorld(s, { Wood = 10, Stone = 5, BanditCoin = 3 })
	local revision = h.store.record(h.player).revision
	expect(h.send("upgrade").code == "upgraded", "paid")
	expect(h.store.record(h.player).revision == revision + 1, "one commit")
	expect(#h.port.gridSnapshot(h.player).stacks == 0, "everything paid")
end)

addChest("a full backpack refuses the withdrawal as a whole", function(s: any)
	local h = chestWorld(s, {})
	fillChest(h, { { itemId = "Wood", quantity = 5 } })
	local size = h.mods["Eldoria/ItemData"].Get("BanditCoin").maxStack
	expect(h.port.add(h.player, "BanditCoin", 60 * size) == true, "full")
	local result = h.send("withdraw", "Wood", 2)
	expect(result.code == "inventory-full" and chestText(h) == "5xWood", result.code)
end)

addChest(
	"the player's capacity counts stacks of the planned chest; an overfull chest only shrinks",
	function(s: any)
		local h = chestWorld(s, { Herb = 3, Stone = 3 }, { capacity = 2 })
		fillChest(h, { { itemId = "Wood", quantity = 5 } })
		expect(h.send("deposit", "Herb", 1).ok, "the second stack fits")
		expect(h.send("deposit", "Stone", 1).code == "stash-full", "the third does not")
		expect(h.send("deposit", "Herb", 1).ok, "onto a stack")
		expect(h.session.import(h.player, { IronOre = 2 }, "over", nil), "an arrival may exceed it")
		expect(h.session.view(h.player).stacks == 3, "overfull")
		expect(h.send("deposit", "Stone", 1).code == "stash-full", "refused")
		expect(h.send("withdraw", "IronOre", 2).ok and h.session.view(h.player).stacks == 2, "shrinks")
	end
)

addChest("896 stacks are the end for a deposit, whatever the capacity says", function(s: any)
	local h = chestWorld(s, { Herb = 3 }, { capacity = 1000 })
	expect(h.session.view(h.player).capacity == 896, "clamped")
	local list = {}
	for i = 1, 895 do
		list[i] = { itemId = "OldSword", quantity = 1 }
	end
	fillChest(h, list)
	expect(h.settlement.MAX_STACKS == h.mods["Eldoria/ItemLedger"].STASH_MAX_ENTRIES, "one limit")
	expect(h.send("deposit", "Herb", 1).ok and h.session.view(h.player).stacks == 896, "the last one")
	h.port.add(h.player, "Stone", 1)
	expect(h.send("deposit", "Stone", 1).code == "stash-full", "897")
	expect(h.send("deposit", "Herb", 1).ok, "an existing stack still grows")
	-- A bulk clear of a full chest, as after a departure.
	expect(h.session.freeze(h.player) ~= nil, "a departure from a full chest")
	h.session.release(h.player, true)
	expect(chestText(h) == "" and h.largestBulk > 256, "cleared in one step: " .. tostring(h.largestBulk))
end)

addChest("an import waits for the item record and arrives once, with weapons and loot", function(s: any)
	local h = chestWorld(s, {}, { noRecord = true })
	local extras = { weapons = { IronSword = { "blade" } }, loot = { Wood = 5 }, workbench = 2 }
	expect(h.session.import(h.player, { Wood = 5, IronSword = 1 }, "trip", extras), "queued")
	expect(h.port.stashEntries(h.player) == nil and next(h.weapons) == nil, "nothing yet")
	expect(h.session.testSnapshot(h.player, nil) == nil, "no snapshot while it waits")
	expect(h.session.workbenchLevel(h.player) == 2, "the level counts at once")
	h.lootReady = true
	h.port.replace(h.player, {})
	h.session.deliverLoot(h.player)
	expect(qty(h, "Wood") == 5 and chestText(h) == "1xIronSword", "loot delivered: " .. chestText(h))
	expect(#h.weapons.IronSword == 1, "record there")
	expect(h.session.testSnapshot(h.player, "trip") ~= nil, "a snapshot now")
	h.session.import(h.player, { Wood = 5 }, "trip", extras)
	h.session.deliverLoot(h.player)
	expect(owned(h) == serialize({ Wood = 5, IronSword = 1 }) and #h.weapons.IronSword == 1, "once")
	expect(#lines(h.warnings, "session:") == 0, "waiting quietly")
end)

addChest("a refused import stays pending, is warned about once and arrives later", function(s: any)
	local h = chestWorld(s, {})
	h.fault = "commit refuses"
	h.session.import(h.player, { Wood = 5 }, "a", { weapons = { IronSword = { "x" } } })
	h.session.deliverLoot(h.player)
	h.session.deliverLoot(h.player)
	expect(chestText(h) == "" and next(h.weapons) == nil, "nothing arrived")
	expect(#lines(h.warnings, "import waits") == 1, "one warning")
	expect(h.session.testSnapshot(h.player, nil) == nil, "no snapshot")
	h.fault = nil
	h.session.deliverLoot(h.player)
	expect(chestText(h) == "5xWood" and #h.weapons.IronSword == 1, "arrived")
	expect(h.session.testSnapshot(h.player, "a") ~= nil, "snapshot")
end)

addChest(
	"a waiting import travels with weapons, stage and workbench, and never arrives here as well",
	function(s: any)
		for _, travelled in ipairs({ true, false }) do
			local h = chestWorld(s, { Herb = 2 }, { hideout = true })
			fillChest(h, { { itemId = "Wood", quantity = 1 } })
			h.weapons = { OldSword = { "chest" } }
			h.fault = "commit refuses"
			h.session.import(h.player, { Wood = 5, OldSword = 1 }, "a", {
				weapons = { OldSword = { "waiting" } },
				stage = "tent",
				workbench = 3,
			})
			h.fault = nil
			-- freeze does not retry it: the copy must hold it.
			local stash, code, extras = h.session.freeze(h.player)
			expect(stash ~= nil, "departure: " .. tostring(code))
			expect(stash.Wood == 6 and stash.OldSword == 1 and stash.Herb == 2, serialize(stash))
			expect(serialize(extras.loadout) == serialize({ Herb = 2 }), "only the backpack is the loadout")
			expect(table.concat(extras.weapons.OldSword, " ") == "waiting chest", "newest last")
			expect(extras.stage == "tent" and extras.workbench == 3, "stage and level")
			h.session.import(h.player, { Stone = 1 }, "late", nil) -- during the freeze: not in the copy
			h.session.release(h.player, travelled)
			h.session.deliverLoot(h.player)
			if travelled then
				expect(chestText(h) == "1xStone" and next(h.weapons) == nil, "left: " .. chestText(h))
				h.session.import(h.player, { Wood = 5 }, "a", nil)
				expect(chestText(h) == "1xStone", "the id is used up")
			else
				expect(owned(h) == serialize({ Wood = 6, OldSword = 1, Herb = 2, Stone = 1 }), owned(h))
				expect(#h.weapons.OldSword == 2, "both records")
			end
		end
	end
)

addChest(
	"a refused clear keeps the chest locked; a second release tries again and gives nothing back",
	function(s: any)
		local h = chestWorld(s, { Wood = 3 })
		h.lootReady = true
		h.weapons = { OldSword = { "x" } }
		expect(h.session.freeze(h.player).Wood == 3, "packed")
		h.fault = "commit refuses"
		h.session.release(h.player, true)
		h.fault = nil
		expect(chestText(h) == "3xWood" and h.weaponClears == 0, "still there")
		expect(h.send("withdraw", "Wood", 1).code == "travelling", "locked")
		expect(select(2, h.session.freeze(h.player)) == "travelling", "no second departure")
		expect(h.session.testSnapshot(h.player, nil) == nil, "no snapshot")
		expect(#lines(h.warnings, "stays locked") == 1, "reported")
		h.session.release(h.player, false)
		expect(chestText(h) == "" and qty(h, "Wood") == 0, "gone, not handed back")
		expect(h.weaponClears == 1 and h.send("refresh").ok, "open again")
		expect(h.session.testSnapshot(h.player, nil) ~= nil, "a normal chest")
	end
)

addChest("release and leave after Port.forget: no record is no error", function(s: any)
	local h = chestWorld(s, { Wood = 3 })
	expect(h.session.freeze(h.player).Wood == 3, "packed")
	h.port.forget(h.player)
	h.session.release(h.player, true)
	expect(h.port.stashEntries(h.player) == nil, "no record comes back")
	expect(#lines(h.warnings, "session:") == 0, "no warning")
	expect(select(2, h.session.freeze(h.player)) == "not_ready", "nothing to take along any more")
	h.session.leave(h.player)
	expect(h.session.view(h.player) == nil, "gone")
end)

addChest(
	"a departure takes the worn pieces in one commit and a failed one puts them on again",
	function(s: any)
		local h = chestWorld(s, { LeatherCap = 1, CopperRing = 1, Wood = 2 })
		h.lootReady = true
		wear(h, "LeatherCap", "head")
		wear(h, "CopperRing", "ring1")
		local all = owned(h)
		local stash, code, extras = h.session.freeze(h.player)
		expect(stash ~= nil, "departure: " .. tostring(code))
		expect(stash.LeatherCap == 1 and stash.CopperRing == 1 and stash.Wood == 2, serialize(stash))
		expect(extras.equipped.head == "LeatherCap" and h.port.wornCount(h.player) == 0, "off")
		expect(owned(h) == all, "all in the chest")
		h.session.release(h.player, false)
		local worn = h.port.wornItems(h.player)
		expect(worn.head == "LeatherCap" and worn.ring1 == "CopperRing", "on again")
		expect(owned(h) == all and chestText(h) == "" and qty(h, "Wood") == 2, "and nothing twice")
		-- The commit that takes them off is refused: the departure is, too.
		h = chestWorld(s, { LeatherCap = 1 })
		wear(h, "LeatherCap", "head")
		h.fault = "commit refuses"
		expect(select(2, h.session.freeze(h.player)) == "not_removed", "refused")
		h.fault = nil
		expect(h.port.wornItems(h.player).head == "LeatherCap" and chestText(h) == "", "still worn")
	end
)

-- The three arrivals the ledger would refuse for ever ---------------------------------------------------------------
addChest("arrival 1: more units than fit in proper stacks arrive as oversized stacks", function(s: any)
	local h = chestWorld(s, {})
	local size = h.mods["Eldoria/ItemData"].Get("Wood").maxStack
	local count = 700 * size
	h.session.import(h.player, { Wood = count, Stone = 7 }, "big", nil)
	local entries = h.port.stashEntries(h.player)
	expect(#entries <= h.settlement.IMPORT_STACKS + 2, "stacks: " .. #entries)
	local stash = h.session.view(h.player).stash
	expect(stash[1].count + stash[2].count == count + 7, "every unit")
	h.session.import(h.player, { Wood = 5 }, "more", nil)
	expect(#h.port.stashEntries(h.player) == #entries, "a later import adds no stack")
	expect(h.send("withdraw", "Wood", 5).ok and qty(h, "Wood") == 5, "and it can be used")
	expect(h.session.freeze(h.player).Wood == count + 5, "and can travel")
end)

addChest("arrival 2: a chest at 896 stacks still takes every import; stacks are folded", function(s: any)
	local h = chestWorld(s, {})
	local list = {}
	for i = 1, 896 do
		list[i] = { itemId = "OldSword", quantity = 1 }
	end
	fillChest(h, list)
	h.session.import(h.player, { Wood = 5, Stone = 5, OldSword = 1 }, "late", nil)
	local totals: { [string]: number } = {}
	for _, entry in ipairs(h.port.stashEntries(h.player)) do
		totals[entry.itemId] = (totals[entry.itemId] or 0) + entry.quantity
	end
	expect(serialize(totals) == serialize({ OldSword = 897, Wood = 5, Stone = 5 }), serialize(totals))
	expect(#h.port.stashEntries(h.player) <= 896, "within the ledger")
	expect(h.session.testSnapshot(h.player, "late") ~= nil, "nothing pending")
	-- Folding needs two stacks of one item, so the catalog must have fewer items than the limit leaves.
	local items = 0
	for _ in pairs(h.mods["Eldoria/ItemData"].Items) do
		items += 1
	end
	expect(items <= 896 - h.settlement.IMPORT_STACKS, "catalog items: " .. items)
end)

addChest(
	"arrival with unitAttributes: 896 and 897 entries, marked ones survive import and departure",
	function(s: any)
		local function convert(_: string, raw: any): any
			return { damageRoll = raw.damageRoll, enchant = nil, tag = { a = raw.damageRoll } }
		end
		for _, plain in ipairs({ 793, 794 }) do
			local h = chestWorld(s, { Wood = 3 }, { unitAttributes = convert })
			local list: { any } = {}
			for i = 1, 100 do
				list[i] = { itemId = "OldSword", quantity = 1, attributes = { damageRoll = i } }
			end
			for _ = 1, plain do
				table.insert(list, { itemId = "OldSword", quantity = 1 })
			end
			fillChest(h, list)
			local records = { { damageRoll = 501 }, { damageRoll = 502 } }
			local extras = { weapons = { OldSword = records } }
			h.session.import(h.player, { OldSword = 2, Stone = 1 }, "late", extras)
			h.session.import(h.player, { OldSword = 2, Stone = 1 }, "late", extras)
			expect(
				h.session.testSnapshot(h.player, "late") ~= nil,
				"stored: " .. table.concat(h.warnings, " | ")
			)
			expect(next(h.weapons) == nil, "importWeapons is not called")
			local function check(limit: number, label: string)
				local rollsSeen, units, entries = {}, 0, h.port.stashEntries(h.player)
				for _, entry in ipairs(entries) do
					if entry.itemId == "OldSword" then
						units += entry.quantity
					end
					if entry.attributes then
						expect(entry.quantity == 1, "one unit")
						table.insert(rollsSeen, entry.attributes.damageRoll)
					end
				end
				expect(#entries <= limit, label .. " entries: " .. #entries)
				expect(units == plain + 102, label .. " units: " .. units)
				expect(
					#rollsSeen == 102 and rollsSeen[101] == 501 and rollsSeen[102] == 502,
					label .. " marks"
				)
			end
			check(896, "import")
			expect(#h.port.stashEntries(h.player) == 896, "exactly full")
			-- What stashEntries hands out is a copy, nested maps too.
			local copy = h.port.stashEntries(h.player)
			for _, entry in ipairs(copy) do
				if entry.attributes and entry.attributes.tag then
					entry.attributes.damageRoll = 0
					entry.attributes.tag.a = 0
				end
			end
			check(896, "after a change to the copy")
			for _, entry in ipairs(h.store.record(h.player).entries) do
				local tag = entry.attributes and entry.attributes.tag
				expect(tag == nil or tag.a == entry.attributes.damageRoll, "nested copy")
			end
			local items, code = h.session.freeze(h.player)
			expect(items ~= nil and items.Wood == 3, "departure: " .. tostring(code))
			check(769, "departure") -- 768 plus the packed wood
		end
	end
)

addChest(
	"arrival 3: an item without a size or stack limit lies in the chest, stays there and travels",
	function(s: any)
		local h = chestWorld(s, {})
		local catalog = h.mods["Eldoria/ItemData"]
		local get = catalog.Items.Herb
		local broken = table.clone(get)
		broken.maxStack, broken.width, broken.height = nil, nil, nil
		catalog.Items.Herb = broken
		h.session.import(h.player, { Herb = 120 }, "odd", nil)
		expect(chestText(h) == "99xHerb 21xHerb", chestText(h))
		local record = h.store.record(h.player)
		expect(h.send("withdraw", "Herb", 1).ok == false, "the grid does not take it")
		expect(h.store.record(h.player) == record, "and nothing moved")
		local other = h.send("refresh")
		expect(other.ok and h.session.freeze(h.player).Herb == 120, "it can travel")
		h.session.release(h.player, true)
		expect(chestText(h) == "", "and leaves")
		catalog.Items.Herb = get
	end
)

-- A second loaded player with an own item record and an own chest section on the same session.
local function joinSecond(h: any, contents: { [string]: number }): any
	local other = h.newPlayer("Other")
	other.Parent = h.players
	setState(other, "Loading")
	h.port.replace(other, contents)
	expect(h.port.loadRest(other) ~= nil, "the second load finished")
	setState(other, "Ready")
	h.session.join(other)
	return other
end

-- One request through handle with explicit ids, for a given player.
local function handleAs(
	h: any,
	player: any,
	opId: string,
	expectedRevision: number,
	kind: string,
	itemId: string?,
	quantity: number?,
	toStage: string?
): any
	return h.session.handle(player, {
		kind = kind,
		opId = opId,
		expectedRevision = expectedRevision,
		itemId = itemId,
		quantity = quantity,
		toStage = toStage,
	})
end

local function chestOf(h: any, player: any): string
	local totals: { [string]: number } = {}
	for _, entry in ipairs(h.port.stashEntries(player) or {}) do
		totals[entry.itemId] = (totals[entry.itemId] or 0) + entry.quantity
	end
	return serialize(totals)
end

addChest("two players: one cannot act on or see the chest of the other", function(s: any)
	local h = chestWorld(s, { Wood = 10 })
	local other = joinSecond(h, { Wood = 5 })
	expect(handleAs(h, h.player, "a1", 0, "deposit", "Wood", 4).code == "deposited", "first deposits")
	expect(chestOf(h, h.player) == serialize({ Wood = 4 }), "first chest")
	expect(chestOf(h, other) == serialize({}), "the other chest is empty")
	local view = h.session.view(other)
	expect(#view.stash == 0 and view.revision == 0 and view.stacks == 0, "nothing of the first is visible")
	-- The other cannot take what lies in the first chest, whatever ids or revisions it names.
	for revision = 0, 1 do
		local result = handleAs(h, other, "b" .. revision, revision, "withdraw", "Wood", 4)
		expect(result.ok == false, "withdraw at revision " .. revision .. ": " .. result.code)
		expect(result.code == "insufficient-stash" or result.code == "stale-revision", result.code)
	end
	expect(chestOf(h, h.player) == serialize({ Wood = 4 }), "the first chest is untouched")
	expect(qty(h, "Wood") == 6 and h.port.projection(other).Wood == 5, "inventories untouched")
	-- And the other one's own chest works on its own.
	expect(handleAs(h, other, "b2", 0, "deposit", "Wood", 2).code == "deposited", "other deposits")
	expect(
		chestOf(h, h.player) == serialize({ Wood = 4 }) and chestOf(h, other) == serialize({ Wood = 2 }),
		"apart"
	)
	h.session.leave(other)
	expect(
		h.session.view(other) == nil and chestOf(h, h.player) == serialize({ Wood = 4 }),
		"leaving changes nothing"
	)
end)

addChest(
	"two players at the same revision number do not interfere, not even through one request id",
	function(s: any)
		local h = chestWorld(s, { Wood = 10 })
		local other = joinSecond(h, { Wood = 7 })
		expect(h.session.view(h.player).revision == h.session.view(other).revision, "the same revision")
		expect(handleAs(h, h.player, "same", 0, "deposit", "Wood", 3).code == "deposited", "first")
		-- The same id and the same revision, but another player: an own request, not a replay.
		expect(handleAs(h, other, "same", 0, "deposit", "Wood", 5).code == "deposited", "second")
		expect(
			chestOf(h, h.player) == serialize({ Wood = 3 }) and chestOf(h, other) == serialize({ Wood = 5 }),
			"chests"
		)
		expect(qty(h, "Wood") == 7 and h.port.projection(other).Wood == 2, "inventories")
		expect(
			h.session.view(h.player).revision == 1 and h.session.view(other).revision == 1,
			"each rose once"
		)
		-- A replay is a replay for its own player only.
		expect(handleAs(h, h.player, "same", 0, "deposit", "Wood", 3).code == "replayed", "replay")
		expect(handleAs(h, other, "same", 0, "deposit", "Wood", 3).code == "op-id-reused", "another payload")
		expect(
			chestOf(h, h.player) == serialize({ Wood = 3 }) and chestOf(h, other) == serialize({ Wood = 5 }),
			"same"
		)
	end
)

addChest(
	"full storage and missing materials through handle change nothing and spend no request id",
	function(s: any)
		local h = chestWorld(s, { Herb = 3, Stone = 3, Wood = 5 }, { capacity = 1, hideout = true })
		expect(handleAs(h, h.player, "d1", 0, "deposit", "Herb", 1).code == "deposited", "fills the chest")
		local all, revision = owned(h), h.store.record(h.player).revision
		local view = serialize(h.session.view(h.player))
		local function expectRefused(result: any, code: string)
			expect(result.ok == false and result.code == code, code .. ": " .. result.code)
			expect(
				owned(h) == all and h.store.record(h.player).revision == revision,
				code .. ": the ledger moved"
			)
			expect(serialize(h.session.view(h.player)) == view, code .. ": the view changed")
		end
		expectRefused(handleAs(h, h.player, "full", 1, "deposit", "Stone", 1), "stash-full")
		expectRefused(handleAs(h, h.player, "more", 1, "deposit", "Herb", 5), "insufficient-inventory")
		expectRefused(handleAs(h, h.player, "less", 1, "withdraw", "Herb", 2), "insufficient-stash")
		expectRefused(handleAs(h, h.player, "up", 1, "upgrade"), "insufficient-material")
		expectRefused(
			handleAs(h, h.player, "buy", 0, "purchase", nil, nil, "campfire"),
			"insufficient-material"
		)
		-- A refusal records nothing: the same ids work once the cause is gone.
		h.port.add(h.player, "Stone", 20)
		h.port.add(h.player, "Wood", 20)
		h.port.add(h.player, "BanditCoin", 10)
		expect(
			handleAs(h, h.player, "buy", 0, "purchase", nil, nil, "campfire").code == "purchased",
			"bought"
		)
		expect(
			handleAs(h, h.player, "up", h.session.view(h.player).revision, "upgrade").code == "upgraded",
			"upgraded"
		)
		expect(#lines(h.warnings, "session:") == 0, "no warning")
	end
)

addChest("guard: the session holds no chest content; the bridge never creates chest units", function(s: any)
	local session = s.read("src/shared/Eldoria/SettlementSession.luau")
	for _, needle in ipairs({ "record.section.stash.instances", ".stash.overflow", "takeCost", "refund" }) do
		expect(string.find(session, needle, 1, true) == nil, "SettlementSession names " .. needle)
	end
	local _, keeps = string.gsub(session, "record%.section = ", "")
	expect(keeps == 1, "one place stores a section: " .. keeps)
	expect(
		string.find(session, "record.section = settlement.withoutContent(section)", 1, true) ~= nil,
		"without content"
	)
	local server = s.read("src/server/EldoriaServer.server.luau")
	local at = assert(string.find(server, 'if source == "stash" then', 1, true))
	local branch = string.sub(server, at, at + 500)
	expect(
		string.find(branch, 'if type(chest) ~= "table" then', 1, true) ~= nil,
		"a chest change is required"
	)
	expect(string.find(branch, "addItem(player, itemId, count, chest)", 1, true) ~= nil, "and used")
end)

-- ADR 0027 slice 4b-2 step 6: options.weapons of Port.start, with the REAL WeaponInstances and WeaponLedger ----------
local W_SWORD, W_DAGGER, W_SHIELD, W_KIT = "SwordHumanArming", "DaggerBanditBoot", "WoodenShield", "RepairKit"

local function addWeapon(name: string, run: (any) -> ())
	table.insert(cases, { name = "PortWeapons: " .. name, run = run })
end

-- Start options with the weapon ledger h.ledger, built BEFORE Port.start with closures over the Port, as the server
-- will do it. h.settleBoom = true: the next settle raises.
local function weaponOptions(h: any): any
	local F, map = h.fakes, h.mods
	local itemRules = map["ServerScriptService/ItemRules"]
	local instances = h.load("src/server/WeaponInstances.luau")
	local shieldDefs = h.load("src/shared/Eldoria/ShieldDefs.luau", {
		script = F.node({ "Eldoria", "ShieldDefs" }),
		require = F.makeRequire(map, "Eldoria ShieldDefs"),
	})
	local rows = table.clone(map["Eldoria/WeaponDefs"].rows)
	for _, row in ipairs(shieldDefs.rows) do
		table.insert(rows, row)
	end
	local api = assert(instances.new({ itemRules = itemRules, rows = rows }))
	h.told = {}
	h.ledger = h.load("src/server/WeaponLedger.luau").new({
		api = api,
		itemRules = itemRules,
		rows = rows,
		getDef = map["Eldoria/ItemData"].Get,
		lowDurability = instances.LOW_DURABILITY,
		slotOrder = map["Eldoria/EquipmentCore"].SLOT_ORDER,
		salt = 987654,
		limits = { records = 64, loose = 64, shields = 32, imports = 128 },
		record = function(player: any): any
			return h.port.itemRecord(player)
		end,
		userId = function(player: any): number
			return player.UserId
		end,
		plan = function(player: any, request: any): ...any
			return h.port.planAttributes(player, request)
		end,
		commit = function(player: any, planned: any): ...any
			return h.port.commitAttributes(player, planned)
		end,
		warn = function(text: string)
			table.insert(h.told, text)
		end,
	})
	return {
		idPrefix = "g",
		weapons = {
			attributeRules = api.attributeRules(),
			worse = api.worse,
			open = function(player: any, origin: string): any
				local draft = h.ledger.open(player, origin)
				if h.settleBoom then
					h.settleBoom = nil
					draft = table.clone(draft)
					draft.settle = function()
						error("settle boom")
					end
				end
				return draft
			end,
		},
	}
end

local function withWeapons(s: any, contents: { [string]: number }, gameMode: string?): any
	local h = started(s, contents, gameMode, { start = weaponOptions })
	setState(h.player, "Ready")
	return h
end

-- The entries of an item in the order of the record.
local function unitsOf(h: any, itemId: string): { any }
	local list = {}
	for _, entry in ipairs(h.port.itemRecord(h.player).entries) do
		if entry.itemId == itemId then
			table.insert(list, entry)
		end
	end
	return list
end

local function unit(h: any, id: string): any
	for _, entry in ipairs(h.port.itemRecord(h.player).entries) do
		if entry.instanceId == id then
			return entry
		end
	end
	return nil
end

-- Changes single attributes of a unit through the Port; answers all its attributes as text.
local function markUnit(h: any, id: string, values: any): string
	local attributes = table.clone(unit(h, id).attributes)
	for key, value in pairs(values) do
		attributes[key] = value
	end
	local planned, code =
		h.port.planAttributes(h.player, { set = { { instanceId = id, attributes = attributes } } })
	expect(planned ~= nil, "mark plan: " .. tostring(code))
	local ok, why = h.port.commitAttributes(h.player, planned)
	expect(ok == true, "mark commit: " .. tostring(why))
	return serialize(attributes)
end

-- Every weapon record there is (entries, loose, custody) as sorted text; each must be in exactly one place.
local function allRecords(h: any): string
	local out = {}
	for _, entry in ipairs(h.port.itemRecord(h.player).entries) do
		if entry.attributes ~= nil then
			table.insert(out, entry.itemId .. serialize(entry.attributes))
		end
	end
	local outside = h.ledger.outsideFor(h.player)
	for _, list in ipairs({ outside.loose, outside.custody }) do
		for _, record in ipairs(list) do
			table.insert(out, record.itemId .. serialize(record.attributes))
		end
	end
	table.sort(out)
	return table.concat(out, "\n")
end

local function noExtrasWarning(h: any, label: string)
	for _, needle in ipairs({ "without its extras", "stripped", "[ledger" }) do
		local found = lines(h.warnings, needle)
		expect(#found == 0, label .. ": " .. tostring(found[1]))
	end
end

-- Gives an entry attributes past the Port, as nothing in the game can do while the option is off.
local function plant(h: any, id: string, attributes: any)
	local token, code, reason =
		h.store.plan(h.player, { { op = "set-attributes", instanceId = id, attributes = attributes } })
	expect(token ~= nil, "plant: " .. tostring(code) .. " " .. tostring(reason))
	expect(h.store.commit(h.player, token) == true, "planted")
end

addWeapon("option off: units with attributes stay refused, the new functions refuse", function(s: any)
	local h = started(s, { [W_SWORD] = 1, [W_DAGGER] = 1 })
	setState(h.player, "Ready")
	local sword, dagger = unitsOf(h, W_SWORD)[1], unitsOf(h, W_DAGGER)[1]
	expect(sword.attributes == nil and dagger.attributes == nil, "nothing is rolled")
	local attributes = { rarity = "Common", durability = 10, maxDurability = 100, rev = 0 }
	plant(h, sword.instanceId, attributes)
	plant(h, dagger.instanceId, attributes)
	wear(h, W_DAGGER, "weapon1")
	local record = h.port.itemRecord(h.player)
	expect(record == h.store.record(h.player) and table.isfrozen(record), "itemRecord is the frozen record")
	for name, results in pairs({
		dropStack = table.pack(h.port.dropStack(h.player, sword.instanceId)),
		dropWorn = table.pack(h.port.dropWorn(h.player, dagger.instanceId)),
	}) do
		expect(
			results[1] == false and results[2] == "not_allowed",
			tostring(name) .. ": " .. tostring(results[2])
		)
	end
	local planned, code = h.port.planAttributes(h.player, {
		set = { { instanceId = sword.instanceId, attributes = attributes } },
	})
	expect(planned == nil and code == "unavailable", "plan: " .. tostring(code))
	local ok
	ok, code = h.port.commitAttributes(h.player, { player = h.player, base = record, changes = {} })
	expect(ok == false and code == "unavailable", "commit: " .. tostring(code))
	expect(h.store.record(h.player) == record, "nothing changed")
	h.port.detachWorn(h.player)
	expect(#lines(h.warnings, "travels without its extras") == 1, "the loss is still warned")
	expect(h.port.itemRecord(h.newPlayer("Nobody")) == nil, "no record")
	local fresh = harness(s)
	expect(fresh.port.itemRecord(fresh.player) == nil, "itemRecord before start")
	expect(select(2, fresh.port.planAttributes(fresh.player, {})) == "unavailable", "plan before start")
	expect(select(2, fresh.port.commitAttributes(fresh.player, {})) == "unavailable", "commit before start")
end)

addWeapon("an incomplete or wrongly typed option starts nothing; a good one still can", function(s: any)
	local h = harness(s)
	local good = weaponOptions(h)
	local bad: { any } = { false, true, "weapons", 5, {} }
	for _, key in ipairs({ "attributeRules", "worse", "open" }) do
		for _, value in ipairs({ "nil", "text", 5, true } :: { any }) do
			local weapons = table.clone(good.weapons)
			weapons[key] = if value == "nil" then nil else value
			table.insert(bad, weapons)
		end
	end
	for index, weapons in ipairs(bad) do
		local label = "bad option " .. index
		expect(h.port.start({ idPrefix = "g", weapons = weapons }) == false, label)
		expect(#lines(h.warnings, "options.weapons") == index, label .. ": warned with the reason")
		expect(h.port.add(h.player, "Wood", 1) == false and h.store == nil, label .. ": nothing was built")
	end
	expect(h.port.start(good) == true, "the good option: " .. tostring(h.warnings[#h.warnings]))
	local other = harness(s)
	local options = weaponOptions(other)
	options.weapons.attributeRules = { [W_SWORD] = true }
	expect(other.port.start(options) == false, "a rule that is no function")
end)

addWeapon("option on: rolls arrive, a drop and pickup keeps them, the worst goes first", function(s: any)
	local h = withWeapons(s, {})
	expect(h.port.add(h.player, W_SWORD, 2) == true, "add")
	local swords = unitsOf(h, W_SWORD)
	expect(#swords == 2, "two units")
	for _, sword in ipairs(swords) do
		expect(sword.attributes ~= nil and sword.attributes.durability > 0, "rolled")
	end
	expect(h.port.add(h.player, "Wood", 1) and unitsOf(h, "Wood")[1].attributes == nil, "Wood has none")

	local id = swords[1].instanceId
	local text = markUnit(h, id, { durability = 7 })
	local records = allRecords(h)
	local ok, code, basket = h.port.dropStack(h.player, id)
	expect(ok == true and basket.itemId == W_SWORD and basket.count == 1, "drop: " .. tostring(code))
	expect(unit(h, id) == nil and allRecords(h) == records, "the record waits outside")
	expect(h.port.restoreDropped(h.player, basket) == true, "pickup")
	local back = unitsOf(h, W_SWORD)[2]
	expect(back.instanceId ~= id and serialize(back.attributes) == text, "carried: the same roll and wear")
	expect(allRecords(h) == records, "one holder")

	ok, code = h.port.equip(h.player, back.instanceId, "weapon1")
	expect(ok == true, "equip: " .. tostring(code))
	ok, code, basket = h.port.dropWorn(h.player, back.instanceId)
	expect(ok == true and #h.port.wornPieces(h.player) == 0, "dropWorn: " .. tostring(code))
	expect(h.port.add(h.player, W_SWORD, basket.count) == true, "pickup of the worn one")
	back = unitsOf(h, W_SWORD)[2]
	expect(serialize(back.attributes) == text and allRecords(h) == records, "worn: the same roll and wear")

	-- Without the comparator the highest id goes first; here the lower one is broken and goes.
	local first, second = unitsOf(h, W_SWORD)[1], unitsOf(h, W_SWORD)[2]
	expect(first.instanceId < second.instanceId, "ids ascend")
	markUnit(h, first.instanceId, { durability = 0 })
	expect(h.port.remove(h.player, W_SWORD, 1) == true, "remove")
	expect(unit(h, first.instanceId) == nil and unit(h, second.instanceId) ~= nil, "the broken one went")

	local record = h.port.itemRecord(h.player)
	local wrong = table.clone(second.attributes)
	wrong.surprise = 1
	local planned
	planned, code = h.port.planAttributes(h.player, {
		set = { { instanceId = second.instanceId, attributes = wrong } },
	})
	expect(planned == nil and code == "unavailable", "a weapon rule refuses: " .. tostring(code))
	expect(h.port.itemRecord(h.player) == record, "and nothing changed")
	checkProjection(h, h.player, "at the end")
end)

-- A worn sword at durability 30 and two kits.
local function damaged(s: any): (any, string)
	local h = withWeapons(s, { [W_SWORD] = 1, [W_KIT] = 2 })
	local id = unitsOf(h, W_SWORD)[1].instanceId
	wear(h, W_SWORD, "weapon1")
	markUnit(h, id, { durability = 30 })
	return h, id
end

local function hit(h: any, id: string)
	expect(h.ledger.swing(h.player, W_SWORD, id) ~= nil, "a swing with a record")
	h.ledger.wearHit({ attacker = h.player, weapon = W_SWORD, source = "melee", damage = 9 })
end

addWeapon("wear and repair wait for the load and survive every fault", function(s: any)
	for _, state in ipairs(NOT_READY) do
		local h, id = damaged(s)
		setState(h.player, state)
		local record, before = h.port.itemRecord(h.player), fingerprint(h)
		hit(h, id)
		local view, code = h.ledger.repair(h.player, W_KIT)
		expect(view == nil and code == "failed", state .. ": repair " .. tostring(code))
		expect(h.port.itemRecord(h.player) == record and fingerprint(h) == before, state .. ": unchanged")
		setState(h.player, "Ready")
		hit(h, id)
		expect(unit(h, id).attributes.durability < 30, "Ready: worn")
		local worn = unit(h, id).attributes.durability
		expect(h.ledger.repair(h.player, W_KIT) ~= nil, "Ready: repaired")
		expect(unit(h, id).attributes.durability > worn and qty(h, W_KIT) == 1, "one kit")
	end
	for _, fault in ipairs(FAULTS) do
		for _, action in ipairs({ "wear", "repair" }) do
			local label = action .. ", " .. fault
			local h, id = damaged(s)
			local write = string.match(fault, "^write (%d)$")
			if write ~= nil and action == "wear" then
				continue -- wear writes no slot
			end
			local function act(): any
				if action == "wear" then
					hit(h, id)
					return unit(h, id).attributes.durability < 30
				end
				return (h.ledger.repair(h.player, W_KIT)) ~= nil
			end
			local record, before = h.port.itemRecord(h.player), fingerprint(h, true)
			h.broke = write == nil
			if write ~= nil then
				h.breakWrite = tonumber(write)
			else
				h.fault = fault
			end
			local done = act()
			h.fault, h.breakWrite = nil, nil
			checkProjection(h, h.player, label)
			if h.broke then
				expect(done == false, label .. ": refused")
				expect(h.port.itemRecord(h.player) == record, label .. ": the record is another one")
				expect(fingerprint(h, true) == before and qty(h, W_KIT) == 2, label .. ": slots and kits")
				expect(#h.told == 1, label .. ": told " .. #h.told)
				done = act()
			else
				expect(fault == "write 2", label .. ": the first slot write must break")
			end
			expect(done == true, label .. ": works again")
			local left = if action == "repair" then 1 else 2
			expect(qty(h, W_KIT) == left, label .. ": kits " .. qty(h, W_KIT))
			checkProjection(h, h.player, label .. ", again")
		end
	end
end)

addWeapon("a raising vendor commit: false before the ledger commit, true after it, one kit", function(s: any)
	for _, late in ipairs({ false, true }) do
		local h, id = damaged(s)
		local real = h.inventory.commitPlanned
		h.inventory.commitPlanned = function(...: any): any
			if late then
				real(...)
			end
			error("vendor boom")
		end
		local record, before = h.port.itemRecord(h.player), fingerprint(h)
		local view, code = h.ledger.repair(h.player, W_KIT)
		h.inventory.commitPlanned = real
		expect(#lines(h.warnings, "vendor boom") == 1, "warned once")
		if late then
			expect(view ~= nil and #h.told == 0, "committed: " .. tostring(code))
		else
			expect(view == nil and code == "failed", "not committed: " .. tostring(code))
			expect(h.port.itemRecord(h.player) == record and fingerprint(h) == before, "nothing changed")
			expect(h.ledger.repair(h.player, W_KIT) ~= nil, "works again")
		end
		expect(qty(h, W_KIT) == 1 and unit(h, id).attributes.durability > 30, "exactly one kit")
		checkProjection(h, h.player, "after the raise")
	end
end)

addWeapon("death, journeys and a reload lose no record and warn of none", function(s: any)
	local function dressed(): any
		local h = withWeapons(s, { [W_SWORD] = 2, [W_DAGGER] = 1, [W_SHIELD] = 1 }, "hardcore")
		wear(h, W_SWORD, "weapon1")
		wear(h, W_SHIELD, "offhand")
		for index, entry in ipairs(h.port.itemRecord(h.player).entries) do
			markUnit(h, entry.instanceId, { durability = 3 + index })
		end
		return h
	end
	local actions: { [string]: (any) -> () } = {
		death = function(h: any)
			local basket = h.port.drainForDeath(h.player, {})
			expect(basket[W_SWORD] == 2 and basket[W_DAGGER] == 1 and basket[W_SHIELD] == 1, "all dropped")
			expect(#h.ledger.outsideFor(h.player).loose == 4, "all four are outside")
		end,
		detachWorn = function(h: any)
			h.port.detachWorn(h.player)
			expect(#h.ledger.outsideFor(h.player).loose == 2, "both worn pieces are outside")
		end,
		stashWorn = function(h: any)
			h.port.stashWorn(h.player)
			local chest = h.port.stashEntries(h.player)
			expect(#chest == 2, "both in the chest")
			for _, entry in ipairs(chest) do
				expect(entry.attributes ~= nil, "with attributes")
			end
		end,
		replace = function(h: any)
			h.port.replace(h.player, {})
			expect(#h.port.takeLoadOverflow(h.player) == 2, "the worn pieces spill")
			expect(#h.ledger.outsideFor(h.player).loose == 4, "all four are outside")
		end,
	}
	for name, action in pairs(actions) do
		local h = dressed()
		local records = allRecords(h)
		expect(select(2, string.gsub(records, "\n", "")) == 3, name .. ": four records")
		action(h)
		expect(allRecords(h) == records, name .. ": " .. records .. " -> " .. allRecords(h))
		expect(h.port.wornCount(h.player) == 0, name .. ": nothing worn")
		noExtrasWarning(h, name)
		checkProjection(h, h.player, name)
	end
end)

addWeapon("a raising settle: the add stands, slots and ledger agree, one warning", function(s: any)
	local h = withWeapons(s, {})
	h.settleBoom = true
	expect(h.port.add(h.player, W_SWORD, 1) == true, "added")
	expect(h.settleBoom == nil and #unitsOf(h, W_SWORD) == 1 and qty(h, W_SWORD) == 1, "one unit")
	checkProjection(h, h.player, "after the raise")
	expect(#h.warnings == 1 and #lines(h.warnings, "did not settle") == 1, "one warning: " .. #h.warnings)
end)

addWeapon("in Studio the parity check also covers commitAttributes", function(s: any)
	local h = started(s, { [W_SWORD] = 1, [W_KIT] = 1 }, nil, { studio = true, start = weaponOptions })
	setState(h.player, "Ready")
	local id = unitsOf(h, W_SWORD)[1].instanceId
	markUnit(h, id, { durability = 30 })
	expect(#lines(h.warnings, "[ledger-parity]") == 0, "nothing to report")
	for key, value in pairs(h.player:GetAttributes()) do
		if value == W_KIT and string.match(key, "^InvSlot_") then
			h.player:SetAttribute((string.gsub(key, "^InvSlot_", "InvQty_")), 9)
		end
	end
	expect(qty(h, W_KIT) == 9, "forged")
	markUnit(h, id, { durability = 29 })
	expect(#lines(h.warnings, "after=commitAttributes") == 1, "reported")
	expect(qty(h, W_KIT) == 1, "repaired")
end)

return cases
