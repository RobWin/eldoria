--!strict
-- BEHAVIOUR tests (slice 2) for the REAL src/server/EldoriaSurvivorCorePort.luau: Port.startMovement, the
-- single IncomingDamage hook (i-frames, then armor filled in by Port.startEquipment) and the hit-slow Hooks
-- listeners. Loaded in Lune against tests/shared/RobloxFakes.luau with a fake clock (os.clock).
-- REAL and SHARED through ONE vendor require map: foundation/Config, foundation/Hooks, systems/Movement,
-- LoadGate, SpeedModifier, DodgeProvider, IncomingDamage, shared/MovementConfig, systems/Inventory,
-- systems/Crafting, the Port's 21 Eldoria modules (incl. MovementModifiers, DodgeRules, EquipmentCore) and
-- src/server/EquipmentOwner.luau. FAKES (start only): Mobs (+ damage), Combat, Harvesting, Progression,
-- Achievements, Quests; config-section stubs (MobsConfig, CombatConfig, HarvestingConfig,
-- AchievementsConfig, QuestsConfig, InventoryConfig defining their sections in the real Config); a
-- SurvivalStats store (getDefinition reads Registries.Stats; Energy values); Remotes creating fake
-- RemoteEvents inside a fake SurvivorCoreRemotes folder; EventBridge/ItemData/RecipeData no-ops;
-- EquipmentVisuals stub. The real Port start chain (start, combat, crafting, harvesting, progression,
-- onInventoryChanged, quests, survival) runs against these fakes before startMovement.
-- NOT covered: real vendor Mobs/Combat hit resolution (the hooks are fired directly with vendor-shaped ctx),
-- engine Humanoid/TakeDamage, replication, Studio runtime.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module, compile(source, env) -> result, read, Color3, Vector3,
--   weaponDefs, shieldDefs, items (ItemData; both only for the shield wear cases),
--   lateCombat = { newCombat, newArcher } (the real vendor Combat, for the projectile case) }
type Case = { name: string, run: (any) -> () }

local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local VENDOR = "src/shared/SurvivorCore/"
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
local HIT_SLOW = 0.7 -- MovementModifiers.DEFAULTS.hitSlowMult
local RAW = 103 -- LeatherCap armor 3: 103 * (1 - 0.8 * 3 / 103) = 100.6 (EquipmentCore default formula)
local MITIGATED = 100.6

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: any, b: number): boolean
	return type(a) == "number" and math.abs(a - b) <= 1e-9
end

-- Fresh world + Port per case. opts.spy = true wraps LoadGate/SpeedModifier/DodgeProvider/IncomingDamage
-- .set and Movement.start so every call is logged in h.log (order) without changing behaviour.
-- opts.studio / opts.directional = RunService:IsStudio() / the ServerStorage attribute EldoriaDirectionalMelee.
local function harness(s: any, opts: any?): any
	local F = s.fakes
	local spy = opts ~= nil and opts.spy == true
	local noop = function() end
	local remotesFolder = F.newFolder("SurvivorCoreRemotes")
	local world = F.newEnvironment(
		nil,
		{ SurvivorCoreRecipeData = true, ["SurvivorCore/Templates"] = true },
		{ SurvivorCoreRemotes = remotesFolder }
	)
	if opts ~= nil then
		world.runService.studio = opts.studio == true
		world.serverStorage:SetAttribute("EldoriaDirectionalMelee", opts.directional)
	end
	local h: any = {
		warnings = {},
		log = {},
		world = world,
		clock = world.clock,
		players = world.players,
		remotes = remotesFolder,
		energy = {},
	}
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
	-- vendor: ONE require map, keys relative to the SurvivorCore root; the Port sees the same objects under
	-- "SurvivorCore/<key>".
	local vendor: { [string]: any } = {}
	local function loadVendor(rel: string, extra: any?): any
		local parts = string.split(rel, "/")
		local env: any = {
			script = F.node(parts),
			require = F.makeRequire(vendor, "vendor " .. rel),
		}
		for k, v in pairs(extra or {}) do
			env[k] = v
		end
		return load(VENDOR .. rel .. ".luau", env)
	end
	local function logged(name: string, real: any): any
		if not spy then
			return real
		end
		return setmetatable({
			set = function(...: any)
				table.insert(h.log, name .. ".set")
				return real.set(...)
			end,
		}, { __index = real })
	end
	local config = loadVendor("foundation/Config")
	vendor["foundation/Config"] = config
	vendor["foundation/Hooks"] = loadVendor("foundation/Hooks")
	vendor["foundation/EventBridge"] = { fire = noop }
	-- Config-section stubs: the sections exist (the Port overrides some of them), the modules are empty.
	for _, name in ipairs({ "Mobs", "Combat", "Harvesting", "Achievements", "Quests" }) do
		config.defineSection(name, {})
		vendor["shared/" .. name .. "Config"] = {}
	end
	config.defineSection(
		"Inventory",
		{ BasePocketSlots = 5, BasePocketWeight = 5, HotbarSize = 9, UseCooldownSeconds = 0 }
	)
	vendor["shared/InventoryConfig"] = {
		get = function(): any
			return config.get("Inventory")
		end,
	}
	vendor["shared/CraftingConfig"] = {
		get = function(): any
			return {}
		end,
	}
	vendor["systems/ShotBroadcast"] = loadVendor("systems/ShotBroadcast")
	vendor["shared/ItemData"] = { publish = noop }
	vendor["shared/RecipeData"] = { publish = noop }
	vendor["shared/InventoryTypes"] = loadVendor("shared/InventoryTypes")
	vendor["shared/Remotes"] = {
		event = function(name: string): any
			local existing = remotesFolder:FindFirstChild(name)
			if existing then
				return existing
			end
			return remotesFolder:add(F.newRemoteEvent(name))
		end,
	}
	local function registry(): any
		local defs: { [string]: any } = {}
		return {
			register = function(def: any)
				-- Items/Recipes/Quests key by id; other defs (achievements) by name or position.
				local key = def.id or def.name or def.key or tostring(def)
				defs[key] = def
			end,
			get = function(id: string): any
				return defs[id]
			end,
			getAll = function(): any
				return defs
			end,
		}
	end
	local stats: { any } = {}
	local registries = {
		Items = registry(),
		Recipes = registry(),
		Achievements = registry(),
		Quests = registry(),
		Stats = {
			register = function(def: any)
				table.insert(stats, def)
			end,
			getAll = function(): { any }
				return table.clone(stats)
			end,
		},
	}
	vendor["registries"] = registries
	local function statDef(name: string): any
		for _, def in ipairs(stats) do
			if def.name == name then
				return def
			end
		end
		return nil
	end
	vendor["systems/SurvivalStats"] = {
		start = noop,
		getDefinition = statDef,
		resetPlayer = function(player: any)
			h.energy[player] = 100
		end,
		getValue = function(player: any, name: string): any
			if name == "Energy" then
				return h.energy[player]
			end
			return nil
		end,
		adjust = function(player: any, name: string, delta: number): any
			if name ~= "Energy" then
				return nil
			end
			h.energy[player] = math.clamp((h.energy[player] or 0) + delta, 0, 100)
			return h.energy[player]
		end,
	}
	for _, name in ipairs({ "Combat", "Harvesting", "Progression", "Achievements", "Quests" }) do
		vendor["systems/" .. name] = { start = noop }
	end
	vendor["systems/Progression"].map = noop
	vendor["systems/Combat"].setAmmoResolver = function(fn: any)
		h.ammoResolver = fn
	end
	vendor["systems/Combat"].setAttackGate = function(fn: any)
		h.attackGate = fn
	end
	vendor["systems/Combat"].setThrowProvider = function(provider: any)
		h.throwProvider = provider
	end
	-- Records the boot options and creates the remotes they ask for, as the real start does.
	vendor["systems/Combat"].start = function(options: any)
		h.combatOptions = options
		h.friendlyFireAtStart = config.get("Combat.FriendlyFire")
		local names = if options.bow then { "BowDraw", "BowRelease", "BowState", "BowShot" } else {}
		if options.throw then
			table.insert(names, "SpearThrow")
			table.insert(names, "SpearShot")
		end
		-- opts.noIntentRemote = the name of the remote that is missing.
		for _, name in ipairs(if options.directional ~= nil then { "MeleeIntent", "ComboIntent" } else {}) do
			if not (opts and opts.noIntentRemote == name) then
				table.insert(names, name)
			end
		end
		for _, name in ipairs(names) do
			vendor["shared/Remotes"].event(name)
		end
	end
	h.told = {} -- Combat.tellVictim calls; h.tellRaises = true makes it fail
	vendor["systems/Combat"].tellVictim = function(
		player: any,
		raw: number,
		dealt: number,
		outcome: string,
		from: any
	)
		table.insert(h.told, { player = player, raw = raw, dealt = dealt, outcome = outcome, from = from })
		if h.tellRaises then
			error("tell")
		end
	end
	h.cancelledSwings = {}
	vendor["systems/Combat"].cancelSwing = function(player: any)
		table.insert(h.cancelledSwings, player)
	end
	h.cancelledDraws = {}
	vendor["systems/Combat"].cancelDraw = function(player: any, reason: any)
		table.insert(h.cancelledDraws, { player = player, reason = reason })
	end
	h.mobDamage = {} -- what arrives behind the Port's Mobs.damage wrapper
	vendor["systems/Mobs"] = {
		start = noop,
		damage = function(_model: any, amount: any)
			table.insert(h.mobDamage, amount)
		end,
		getActive = function(): any
			return h.activeMobs or {}
		end,
	}
	vendor["systems/LoadGate"] = logged("LoadGate", loadVendor("systems/LoadGate"))
	vendor["systems/SpeedModifier"] = logged("SpeedModifier", loadVendor("systems/SpeedModifier"))
	vendor["systems/DodgeProvider"] = logged("DodgeProvider", loadVendor("systems/DodgeProvider"))
	vendor["systems/BlockProvider"] = logged("BlockProvider", loadVendor("systems/BlockProvider"))
	vendor["systems/IncomingDamage"] = logged("IncomingDamage", loadVendor("systems/IncomingDamage"))
	vendor["shared/MovementConfig"] = loadVendor("shared/MovementConfig")
	vendor["systems/Inventory"] = loadVendor("systems/Inventory")
	if opts ~= nil and opts.realQuests == true then
		-- The real vendor EventBridge, Progression, QuestData and Quests (a stub HttpService, no Instance for publish).
		local httpGame = {
			GetService = function(_self: any, name: string): any
				if name == "HttpService" then
					return {
						JSONEncode = function(): string
							return "{}"
						end,
						JSONDecode = function(): any
							return {}
						end,
					}
				end
				return world.env.game:GetService(name)
			end,
		}
		vendor["foundation/EventBridge"] = loadVendor("foundation/EventBridge")
		vendor["systems/Progression"] = loadVendor("systems/Progression")
		vendor["shared/QuestsConfig"] = {
			get = function(): any
				return { Toasts = false, MaxActive = 0 }
			end,
		}
		local questData = loadVendor("shared/QuestData", { game = httpGame })
		questData.publish = noop
		vendor["shared/QuestData"] = questData
		vendor["systems/Quests"] = loadVendor("systems/Quests", { game = httpGame })
	end
	local craftGame = {
		GetService = function(_self: any, name: string): any
			if name == "TweenService" then
				return {}
			end
			return world.env.game:GetService(name)
		end,
	}
	vendor["systems/Crafting"] = load(VENDOR .. "systems/Crafting.luau", {
		game = craftGame,
		script = F.node({ "systems", "Crafting" }),
		require = F.makeRequire(vendor, "vendor systems/Crafting"),
	})
	local realMovement = loadVendor("systems/Movement")
	vendor["systems/Movement"] = if spy
		then setmetatable({
			start = function(...: any)
				table.insert(h.log, "Movement.start")
				return realMovement.start(...)
			end,
		}, { __index = realMovement })
		else realMovement

	local map: { [string]: any } = {}
	for _, name in ipairs(ELDORIA) do
		map["Eldoria/" .. name] = load("src/shared/Eldoria/" .. name .. ".luau", {
			script = F.node({ "Eldoria", name }),
			require = F.makeRequire(map, "Eldoria " .. name),
		})
	end
	for key, module in pairs(vendor) do
		map["SurvivorCore/" .. key] = module
	end
	for _, name in ipairs({ "EquipmentOwner", "LedgerStore", "LedgerGridOps", "ItemRules" }) do
		map["ServerScriptService/" .. name] = load("src/server/" .. name .. ".luau")
	end
	map["ServerScriptService/HandTools"] = load("src/server/HandTools.luau")
	map["ServerScriptService/EquipmentVisuals"] = {
		start = function(): any
			return { markDirty = noop }
		end,
	}
	h.port = load(PORT, {
		script = F.node({ "ServerScriptService", "EldoriaSurvivorCorePort" }),
		require = F.makeRequire(map, "Port"),
	})
	h.adapter = map["Eldoria/SurvivorCoreAdapter"]
	h.vendor = vendor
	h.hooks = vendor["foundation/Hooks"]
	h.movement = vendor["systems/Movement"]
	h.speed = vendor["systems/SpeedModifier"]
	h.damage = vendor["systems/IncomingDamage"]

	local function step(name: string, ok: any)
		expect(ok == true, "Port." .. name .. " failed: " .. table.concat(h.warnings, " | "))
	end
	-- The real Port start chain up to survival (survivalStarted), against the fakes above.
	function h.startChain()
		step("start", h.port.start())
		step("startCombat", h.port.startCombat())
		step("startCrafting", h.port.startCrafting())
		step("startHarvesting", h.port.startHarvesting())
		step("startProgression", h.port.startProgression(noop))
		step("onInventoryChanged", h.port.onInventoryChanged(noop))
		h.payouts = {}
		step(
			"startQuests",
			h.port.startQuests(function(_player: any, questId: string, payout: any)
				table.insert(h.payouts, questId .. ":" .. payout.status)
			end)
		)
		step("startSurvival", h.port.startSurvival())
	end
	function h.startMovement()
		step("startMovement", h.port.startMovement())
	end
	function h.startEquipment()
		step(
			"startEquipment",
			h.port.startEquipment({
				isAlive = function()
					return true
				end,
				heldWeaponId = function()
					return nil
				end,
				mode = function()
					return h.mode or "normal"
				end,
				isStarter = function(entry: any)
					return table.find(h.adapter.STARTER_TOOLS, entry.itemId) ~= nil
				end,
				warn = function(msg: any)
					table.insert(h.warnings, tostring(msg))
				end,
			})
		)
	end
	-- Joined, spawned, profile "Ready", full Energy.
	function h.join(name: string): (any, any, any)
		local player = F.newPlayer(name)
		h.players:join(player)
		local humanoid = F.newHumanoid()
		local character = F.newCharacter(humanoid)
		h.players:spawn(player, character)
		player:SetAttribute("EldoriaLoadState", "Ready")
		h.energy[player] = 100
		return player, humanoid, character
	end
	function h.mult(player: any, humanoid: any): number
		local mult = h.speed.get(player, humanoid, h.clock.now)
		return mult
	end
	function h.dodge(player: any)
		remotesFolder:FindFirstChild("DodgeIntent"):Fire(player)
	end
	function h.tick(count: number?)
		for _ = 1, count or 1 do
			world.runService:step(0.1)
		end
	end
	function h.block(player: any, wants: any)
		remotesFolder:FindFirstChild("BlockIntent"):Fire(player, wants)
	end
	-- A root part at the origin looking along -Z.
	function h.face(subject: any, character: any)
		local V3 = subject.Vector3
		character.root = { Position = V3.new(0, 3, 0), CFrame = { LookVector = V3.new(0, 0, -1) } }
	end
	-- Incoming damage from an attacker standing 5 studs away, `degrees` off the -Z direction.
	function h.hit(subject: any, player: any, raw: number, degrees: number): number
		local a = math.rad(degrees)
		return h.damage.apply(player, raw, "mob", subject.Vector3.new(math.sin(a) * 5, 9, -math.cos(a) * 5))
	end
	-- Joined with a worn WoodenShield.
	function h.shielded(subject: any, name: string): (any, any, any)
		h.startEquipment()
		local player, humanoid, character = h.join(name)
		player:SetAttribute("EldoriaLoadState", "Loading")
		h.port.replace(player, { WoodenShield = 1 })
		player:SetAttribute("EldoriaLoadState", "Ready")
		local ok, code = h.port.equip(player, h.port.gridSnapshot(player).stacks[1].instanceId, nil)
		expect(ok == true, "shield: " .. tostring(code))
		h.face(subject, character)
		return player, humanoid, character
	end
	return h
end

--[[
	The real weapon record store on the Port, wired by the blocks cut out of EldoriaServer. h.store; h.notices;
	h.shield(player) -> "rarity durability" of the worn shield; h.forge sets it.
]]
local function withRecords(s: any, h: any)
	local server = s.read("src/server/EldoriaServer.server.luau")
	local function slice(first: string, last: string): string
		local from = string.find(server, first, 1, true)
		expect(from, "missing " .. first)
		local to = string.find(server, last, from, true)
		expect(to, "missing " .. last)
		return string.sub(server, from :: number, (to :: number) - 1)
	end
	h.notices, h.marks = {}, 0
	h.rules = s.load("src/server/ItemRules.luau")
	h.store = s.compile(
		slice("local weaponRules, weaponStore = nil, nil", "-- Rarity and durability of the held weapons")
			.. "weaponBindingsChanged = markWeaponConditions\nannounceWeapon = function() end\n"
			.. slice("shieldWorn = function(player, notice, _record)\n\tmark", "\n-- ")
			.. "\nreturn weaponStore",
		{
			WeaponInstances = s.load("src/server/WeaponInstances.luau"),
			ItemRules = h.rules,
			WeaponDefs = s.weaponDefs,
			ShieldDefs = s.shieldDefs,
			ItemData = s.items,
			SurvivorCorePort = h.port,
			Random = {
				new = function(): any
					return {
						NextInteger = function(): number
							return 987654321
						end,
					}
				end,
			},
			warn = function(text: string)
				table.insert(h.warnings, text)
			end,
			markWeaponConditions = function()
				h.marks += 1
			end,
			notify = function(_player: any, text: string)
				if h.notifyRaises then
					error("no remote")
				end
				table.insert(h.notices, text)
			end,
		}
	)
	function h.shield(player: any): string
		local worn = h.port.wornOffhand(player)
		local entry = worn and h.store.stacksFor(player)[worn.instanceId]
		return if entry then entry.rarity .. " " .. entry.durability else "-"
	end
	-- Only while the player owns one shield.
	function h.forge(player: any, rarity: string, durability: number)
		h.store.align(player)
		local records = h.store.recordsFor(player, "WoodenShield")
		expect(#records == 1, "one record, got " .. #records)
		records[1].rarity = rarity
		records[1].condition = (h.rules.newCondition(rarity, s.shieldDefs.byId.WoodenShield.baseDurability))
		records[1].condition.durability = durability
	end
end

-- The real RepairService and UseItemRequest handler of EldoriaServer on the Port and store of withRecords.
local function withRepair(s: any, h: any, player: any)
	local server = s.read("src/server/EldoriaServer.server.luau")
	local from = string.find(server, "local repair = require(script.Parent.RepairService).new({", 1, true)
	local to = from and string.find(server, "\n-- ===", from, true)
	expect(from and to, "repair slice")
	local inventories: any = { [player] = {} }
	local handler: any = nil
	local repair = s.compile(string.sub(server, from :: number, to :: number) .. "\nreturn repair", {
		require = function(): any
			return s.load("src/server/RepairService.luau")
		end,
		script = { Parent = {} },
		weaponStore = h.store,
		SurvivorCorePort = h.port,
		ItemData = s.items,
		HealingUse = {
			isHealing = function(): boolean
				return false
			end,
		},
		healing = {},
		inventories = inventories,
		syncInventory = function()
			h.store.align(player)
		end,
		markWeaponConditions = function()
			h.marks += 1
		end,
		TelemetryHub = { consumed = function() end },
		notify = function(_player: any, text: string)
			table.insert(h.notices, text)
		end,
		notifyFull = function()
			table.insert(h.notices, "full")
		end,
		queueOrSpill = function()
			error("nothing may spill")
		end,
		Remotes = {
			UseItemRequest = {
				OnServerEvent = {
					Connect = function(_: any, fn: any)
						handler = fn
					end,
				},
			},
		},
	})
	repair.setAwayCheck(function(): boolean
		return false
	end)
	function h.use(itemId: string)
		inventories[player] = h.port.projection(player)
		handler(player, itemId)
	end
	function h.useKit()
		h.use("RepairKit")
	end
end

local function started(s: any, opts: any?): any
	local h = harness(s, opts)
	h.startChain()
	h.startMovement()
	return h
end

-- A ready player with a worn WoodenSword (h.sword = its stack id) in the hand, looking along -Z, and a WoodenShield in
-- the grid. h.hold(stackId?, slot?) changes the held Tool; h.strike = h.hit with an attack direction.
local function duelist(s: any, opts: any?): (any, any, any, any)
	local h = started(s, opts or { studio = true, directional = true })
	h.startEquipment()
	local player, humanoid, character = h.join("Duelist")
	player:SetAttribute("EldoriaLoadState", "Loading")
	h.port.replace(player, { WoodenSword = 2, WoodenShield = 1 })
	player:SetAttribute("EldoriaLoadState", "Ready")
	h.sword = h.port.stackIds(player).WoodenSword[1]
	expect(h.port.equip(player, h.sword, "weapon1") == true, "sword worn")
	h.face(s, character)
	local held: any = nil
	local find = character.FindFirstChildOfClass
	function character.FindFirstChildOfClass(self: any, class: string): any
		return if class == "Tool" then held else find(self, class)
	end
	function h.hold(id: string?, slot: string?)
		local attributes: any = { _ItemId = "WoodenSword", HandSlot = slot or "weapon1", InstanceId = id }
		held = if id == nil
			then nil
			else {
				Name = "WoodenSword",
				GetAttribute = function(_: any, key: string): any
					return attributes[key]
				end,
			}
	end
	h.hold(h.sword)
	function h.guard(wants: any, direction: any)
		h.remotes:FindFirstChild("BlockIntent"):Fire(player, wants, direction)
	end
	function h.strike(raw: number, direction: any, degrees: number?): number
		local a = math.rad(degrees or 0)
		local from = s.Vector3.new(math.sin(a) * 5, 9, -math.cos(a) * 5)
		return h.damage.apply(player, raw, "melee", from, direction)
	end
	function h.shown(): any
		return character:GetAttribute("EldoriaGuardDir")
	end
	return h, player, humanoid, character
end

local DAGGER = "DaggerBanditBoot"

-- One place with a ready player, the record store and the starter kit: contents besides the kit in `contents`.
local function handPlace(s: any, contents: any, mode: string?): any
	local h = started(s)
	h.mode = mode
	h.startEquipment()
	withRecords(s, h)
	local player = h.join("Hands")
	h.p = player
	player:SetAttribute("EldoriaLoadState", "Loading")
	h.port.replace(player, contents)
	player:SetAttribute("EldoriaLoadState", "Ready")
	-- As EldoriaServer.topUpStarterKit.
	function h.topUp()
		for _, entry in ipairs(h.adapter.starterTopUp(h.port.owned(player), h.adapter.STARTER_TOOLS)) do
			expect(h.port.add(player, entry.itemId, entry.qty) == true, "top-up " .. entry.itemId)
		end
		h.store.align(player)
	end
	h.topUp()
	-- Wears the first grid stack of itemId in slot; returns the stack id.
	function h.wear(itemId: string, slot: string): string
		local id = h.port.stackIds(player)[itemId][1]
		local ok, code = h.port.equip(player, id, slot)
		expect(ok == true, "wear " .. itemId .. ": " .. tostring(code))
		h.store.align(player)
		return id
	end
	function h.slots(): string
		local out = {}
		for _, piece in ipairs(h.port.wornPieces(player)) do
			table.insert(out, piece.slot .. "=" .. piece.itemId)
		end
		return table.concat(out, " ")
	end
	-- Sets the condition of the record bound to a stack, through a real swing or not at all.
	function h.durability(id: string): any
		local entry = h.store.stacksFor(player)[id]
		return entry and entry.durability
	end
	return h
end

-- Fake Tools of h.p, kept by the real HandTools on the Port like EldoriaServer does it. h.sync = syncInventory;
-- h.tools() -> "slot=stack id ..." of all Tools.
local function withTools(s: any, h: any)
	local handTools = s.load("src/server/HandTools.luau")
	local tools: { any } = {}
	h.made = 0
	function h.sync()
		h.store.align(h.p)
		handTools.reconcile({
			worn = h.port.wornPieces,
			tools = function(): { any }
				return table.clone(tools)
			end,
			canHold = function(): boolean
				return true
			end,
			make = function(_player: any, piece: any)
				h.made += 1
				local tool: any = {}
				function tool.GetAttribute(_: any, key: string): any
					return if key == "HandSlot"
						then piece.slot
						elseif key == "InstanceId" then piece.instanceId
						else nil
				end
				function tool.Destroy(_: any)
					table.remove(tools, table.find(tools, tool))
				end
				table.insert(tools, tool)
			end,
		}, h.p)
	end
	function h.tools(): string
		local out = {}
		for _, tool in ipairs(tools) do
			table.insert(out, tool:GetAttribute("HandSlot") .. "=" .. tool:GetAttribute("InstanceId"))
		end
		table.sort(out)
		return table.concat(out, " ")
	end
	-- The Backpack of a new character is empty.
	function h.respawn()
		table.clear(tools)
	end
	h.port.setEquipmentMoved(function()
		h.sync()
	end)
	h.sync()
end

-- Gives the two daggers of a player different wear; returns { [stack id] = durability }.
local function wearDaggers(h: any): any
	for i, record in ipairs(h.store.recordsFor(h.p, DAGGER)) do
		record.condition.durability = 10 * i
	end
	local out: any = {}
	for _, id in ipairs(h.port.stackIds(h.p)[DAGGER]) do
		out[id] = h.durability(id)
	end
	return out
end

local function counts(h: any, itemId: string): string
	return (h.port.projection(h.p)[itemId] or 0) .. "+" .. (h.port.isWorn(h.p, itemId) and "worn" or "-")
end

local cases: { Case } = {
	{
		name = "Swimming: drainEnergy takes Energy down to 0 and holds the regeneration back",
		run = function(s: any)
			local h = harness(s)
			h.startChain()
			expect(h.port.drainEnergy({}, 1) == nil, "nil before the movement boot")
			h.startMovement()
			local player, humanoid, character = h.join("Swimmer")
			expect(h.port.drainEnergy(player, 30) == 70 and h.energy[player] == 70, "taken once")
			expect(h.port.drainEnergy(player, 0) == 70, "0 only reads")
			for _, bad in { -5, 0 / 0, math.huge } do
				expect(h.port.drainEnergy(player, bad) == nil and h.energy[player] == 70, "bad amount")
			end
			expect(h.port.drainEnergy(player, 200) == 0, "never below 0")
			for _ = 1, 20 do
				h.port.drainEnergy(player, 0.2)
				h.clock.now += 0.1
				h.tick()
			end
			expect(h.energy[player] == 0, "no recovery while swimming")
			h.clock.now += 2
			h.tick()
			expect(h.energy[player] > 0, "recovers afterwards")
			local rested = h.energy[player]
			humanoid.state = s.fakes.Enum.HumanoidStateType.Swimming
			h.tick()
			expect(h.energy[player] == rested, "not while swimming in open water")
			character:SetAttribute("EldoriaWaterFooting", true) -- set by EldoriaBreath over the bed
			h.tick()
			expect(h.energy[player] > rested, "but with the bed under the feet")
			h.remotes:FindFirstChild("SprintIntent"):Fire(player, true)
			humanoid.MoveDirection = { Magnitude = 1 }
			local held = h.energy[player]
			character:SetAttribute("EldoriaSinking", true)
			h.tick()
			expect(h.energy[player] > held, "a held sprint key uses nothing up while sinking")
			character:SetAttribute("EldoriaSinking", nil)
			held = h.energy[player]
			h.tick()
			expect(h.energy[player] < held, "and works again afterwards")
		end,
	},
	{
		name = "Hand slots: equip and unequip move one unit, keep the id and its record; wrong kinds are refused",
		run = function(s: any)
			local h = handPlace(s, { [DAGGER] = 2 })
			local p = h.p
			local wear = wearDaggers(h)
			local id = h.wear(DAGGER, "weapon1")
			expect(h.port.projection(p)[DAGGER] == 1 and h.port.ownedCount(p, DAGGER) == 2, "grid or worn")
			expect(h.durability(id) == wear[id], "the record stays with the piece")
			local axe = h.port.stackIds(p).StoneAxe[1]
			local ok, code = h.port.equip(p, axe, "weapon2")
			expect(ok == false and code == "not_allowed", "a tool is no weapon")
			ok, code = h.port.equip(p, h.port.stackIds(p)[DAGGER][1], "tool")
			expect(ok == false and code == "not_allowed", "a weapon is no tool")
			h.wear("StoneAxe", "tool")
			expect(h.slots() == "weapon1=" .. DAGGER .. " tool=StoneAxe", h.slots())
			expect(h.port.unequip(p, "weapon1") == true, "off")
			h.store.align(p)
			expect(h.port.projection(p)[DAGGER] == 2 and h.durability(id) == wear[id], "back, same record")
			expect(#h.store.recordsFor(p, DAGGER) == 2, "no new roll")
		end,
	},
	{
		name = "Hand slots: the swing uses and wears the worn weapon, not the best one; the repair kit finds it",
		run = function(s: any)
			local h = handPlace(s, { [DAGGER] = 2, RepairKit = 1 })
			local p = h.p
			withRepair(s, h, p)
			local best = h.store.bestFor(p, DAGGER)
			local worn: any = nil
			for _, id in ipairs(h.port.stackIds(p)[DAGGER]) do
				local before = best.condition.durability
				best.condition.durability = -1
				if h.durability(id) ~= -1 then
					worn = id
				end
				best.condition.durability = before
			end
			expect(h.port.equip(p, worn, "weapon1") == true, "the worse one is worn")
			h.store.align(p)
			local record = h.store.swing(p, DAGGER)
			expect(record ~= nil and record ~= best, "swing uses the worn one")
			local before = record.condition.durability
			h.store.wearHit({ attacker = p, source = "melee", weapon = DAGGER, damage = 5 })
			expect(
				record.condition.durability < before and h.durability(worn) == record.condition.durability,
				"wears"
			)
			record.condition.durability = 1
			h.useKit()
			expect(record.condition.durability > 1 and (h.port.projection(p).RepairKit or 0) == 0, "repaired")
			-- A removal of the other dagger never takes the worn record.
			record.condition.durability = 0
			expect(h.port.remove(p, DAGGER, 1) == true, "the carried one leaves")
			h.store.align(p)
			expect(h.store.swing(p, DAGGER) == record, "still the worn one")
		end,
	},
	{
		name = "Hand tools: every way out of a slot takes its Tool along, a grid unit never has one",
		run = function(s: any)
			for _, way in ipairs({ "unequip", "swap", "drop", "detach", "death", "replace" }) do
				local h = handPlace(s, { [DAGGER] = 2 }, "hardcore")
				local p = h.p
				withTools(s, h)
				expect(h.tools() == "", way .. ": nothing in the grid has a Tool")
				local id = h.wear(DAGGER, "weapon1")
				h.sync()
				expect(h.tools() == "weapon1=" .. id, way .. ": worn")
				if way == "unequip" or way == "drop" then
					expect(h.port.unequip(p, "weapon1") == true, way)
					if way == "drop" then
						local ok = h.port.dropStack(p, id)
						expect(ok == true, "dropped")
					end
				elseif way == "swap" then
					id = h.wear(DAGGER, "weapon1")
				elseif way == "detach" then
					h.port.detachWorn(p) -- syncs through setEquipmentMoved
				elseif way == "death" then
					h.port.drainForDeath(p, nil)
				else
					p:SetAttribute("EldoriaLoadState", "Loading")
					h.port.replace(p, { OldSword = 1 })
					p:SetAttribute("EldoriaLoadState", "Ready")
				end
				if way ~= "detach" then
					h.sync()
				end
				expect(
					h.tools() == (if way == "swap" then "weapon1=" .. id else ""),
					way .. ": " .. h.tools()
				)
			end
		end,
	},
	{
		name = "Port.dropWorn: exactly the named piece and its record leave; a better grid spare stays, the Tool goes with the sync",
		run = function(s: any)
			local SPEAR = "SpearHuman"
			local h = handPlace(s, { [SPEAR] = 3 })
			local p = h.p
			withTools(s, h)
			local ok, code, basket = h.port.dropWorn(p, h.port.stackIds(p)[SPEAR][1])
			expect(ok == false and code == "not_found" and basket == nil, "a grid spear is not worn")
			local first, second = h.wear(SPEAR, "weapon1"), h.wear(SPEAR, "weapon2")
			h.sync()
			local spare = h.port.stackIds(p)[SPEAR][1]
			local wanted, other = h.store.activeFor(p, SPEAR, second), h.store.activeFor(p, SPEAR, first)
			for _, record in ipairs(h.store.recordsFor(p, SPEAR)) do
				local rarity = if record == wanted or record == other then "Common" else "Epic"
				record.rarity, record.condition = rarity, (h.rules.newCondition(rarity, 60))
			end
			wanted.condition.durability, other.condition.durability = 5, 6
			local best = h.store.bestFor(p, SPEAR)
			expect(best ~= wanted and best ~= other, "the spare in the grid is the best one")
			-- A full backpack does not matter: nothing goes into the grid.
			for _ = 1, 64 do -- until no spear fits
				h.port.add(p, "OldSword", 1)
				h.port.add(p, "Bread", s.items.Items.Bread.maxStack)
			end
			expect(h.port.add(p, SPEAR, 1) == false, "full")
			local grid = h.port.projection(p)
			p:SetAttribute("EldoriaLoadState", "Loading")
			ok, code = h.port.dropWorn(p, second)
			expect(ok == false and code == "unavailable", "not loaded, got " .. tostring(code))
			p:SetAttribute("EldoriaLoadState", "Ready")
			ok, code = h.port.dropWorn(p, h.port.wornPieces(p)[1].instanceId .. "x")
			expect(ok == false and code == "not_found", "unknown id")
			local worn = "weapon1=" .. SPEAR .. " weapon2=" .. SPEAR
			expect(h.slots() == worn and h.store.activeFor(p, SPEAR, second) == wanted, "refusals keep all")
			ok, code, basket = h.port.dropWorn(p, second)
			expect(ok == true and basket.itemId == SPEAR and basket.count == 1, "taken: " .. tostring(code))
			expect(h.slots() == "weapon1=" .. SPEAR, h.slots())
			for id, n in pairs(grid) do
				expect(h.port.projection(p)[id] == n, "the grid is untouched: " .. id)
			end
			local held = h.store.recordsFor(p, SPEAR)
			expect(#held == 2 and not table.find(held, wanted), "exactly its record left")
			expect(h.store.activeFor(p, SPEAR, first) == other and h.durability(spare) ~= nil, "others bound")
			expect(h.tools() == "weapon1=" .. first .. " weapon2=" .. second, "the Tool waits for the sync")
			h.sync()
			expect(h.tools() == "weapon1=" .. first, "and goes with it: " .. h.tools())
			-- Taken up again it is the same record, now in the grid.
			while not h.port.add(p, SPEAR, 1) do
				expect(h.port.remove(p, "OldSword", 1), "more room")
			end
			expect(h.port.projection(p)[SPEAR] == 2, "one spear came back")
			h.sync()
			expect(table.find(h.store.recordsFor(p, SPEAR), wanted) ~= nil, "back from loose")
			expect(wanted.condition.durability == 5 and h.slots() == "weapon1=" .. SPEAR, "worn as before")
		end,
	},
	{
		name = "Port.dropWorn: works without a record store, answers unavailable without equipment, keeps the starter kit",
		run = function(s: any)
			local h = started(s)
			local p = h.join("Bare")
			p:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(p, { SpearHuman = 1, OldSword = 1 })
			p:SetAttribute("EldoriaLoadState", "Ready")
			local ids = h.port.stackIds(p)
			local ok, code = h.port.dropWorn(p, ids.SpearHuman[1])
			expect(ok == false and code == "unavailable", "no equipment owner")
			h.startEquipment()
			expect(h.port.equip(p, ids.SpearHuman[1], "weapon1") == true, "spear")
			expect(h.port.equip(p, ids.OldSword[1], "weapon2") == true, "sword")
			ok, code = h.port.dropWorn(p, ids.OldSword[1])
			expect(ok == false and code == "not_allowed", "starter piece, got " .. tostring(code))
			local taken, _, basket = h.port.dropWorn(p, ids.SpearHuman[1])
			expect(taken == true and basket.itemId == "SpearHuman", "taken")
			expect(#h.port.wornPieces(p) == 1 and h.port.ownedCount(p, "SpearHuman") == 0, "gone")
		end,
	},
	{
		name = "Hand tools: the same item in both weapon slots has two Tools and two records; a respawn makes them again",
		run = function(s: any)
			local h = handPlace(s, { [DAGGER] = 2 })
			local p = h.p
			withTools(s, h)
			wearDaggers(h)
			local first, second = h.wear(DAGGER, "weapon1"), h.wear(DAGGER, "weapon2")
			h.sync()
			local both = "weapon1=" .. first .. " weapon2=" .. second
			expect(first ~= second and h.tools() == both, h.tools())
			local a, b = h.store.swing(p, DAGGER, first), h.store.swing(p, DAGGER, second)
			expect(a ~= nil and b ~= nil and a ~= b, "one record each")
			expect(a.condition.durability == h.durability(first), "first")
			expect(b.condition.durability == h.durability(second), "second")
			-- The last swing was with weapon2: only that one wears.
			local before, other = h.durability(second), h.durability(first)
			h.store.wearHit({ attacker = p, source = "melee", weapon = DAGGER, damage = 5 })
			expect(h.durability(second) < before and h.durability(first) == other, "wears the one that hit")
			expect(h.store.activeFor(p, DAGGER) == a, "without an id the first worn one")
			expect(h.port.unequip(p, "weapon2") == true, "off")
			h.store.align(p)
			expect(h.store.swing(p, DAGGER, second) == nil, "a grid unit gives no record")
			h.wear(DAGGER, "weapon2")
			h.respawn()
			h.sync()
			h.sync()
			expect(h.tools() == both and h.made == 4, "made again once")
		end,
	},
	{
		name = "Hand tools: using a weapon or tool from the grid wears it; a worn one or none is not used",
		run = function(s: any)
			local h = handPlace(s, { [DAGGER] = 1 })
			withRepair(s, h, h.p)
			h.use("OldSword")
			h.use(DAGGER)
			h.use("StonePickaxe")
			expect(h.slots() == "weapon1=OldSword weapon2=" .. DAGGER .. " tool=StonePickaxe", h.slots())
			h.use("OldSword") -- worn, not in the grid
			expect(h.slots() == "weapon1=OldSword weapon2=" .. DAGGER .. " tool=StonePickaxe", "unchanged")
			h.use("StoneAxe")
			expect(counts(h, "StoneAxe") == "0+worn" and counts(h, "StonePickaxe") == "1+-", "swapped")
		end,
	},
	{
		name = "Starter kit: sword and axe are put on once, the pickaxe stays in the grid; no copy on any repeat",
		run = function(s: any)
			local h = handPlace(s, {})
			local p = h.p
			withTools(s, h)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local from = string.find(server, "local starterConfig = {", 1, true)
			local wearDef = string.find(server, "local function wearStarterKit(player)", 1, true)
			local to = wearDef and string.find(server, "\nend\n", wearDef, true)
			expect(from and to, "wearStarterKit slice")
			local wearKit =
				s.compile(string.sub(server, from :: number, (to :: number) + 4) .. "return wearStarterKit", {
					Adapter = h.adapter,
					SurvivorCorePort = h.port,
					StarterKit = s.load("src/shared/Eldoria/StarterKit.luau"),
					addItem = function(player: any, itemId: string, qty: number): (boolean, any)
						return h.port.add(player, itemId, qty)
					end,
					starterRefusalWarned = {},
				})
			local function kit(label: string)
				h.topUp()
				wearKit(p)
				expect(
					counts(h, "OldSword") == "0+worn"
						and counts(h, "StoneAxe") == "0+worn"
						and counts(h, "StonePickaxe") == "1+-",
					label
				)
				expect(h.slots() == "weapon1=OldSword tool=StoneAxe", label .. ": " .. h.slots())
			end
			kit("first")
			local tools = h.tools()
			expect(tools ~= "", "with Tools")
			kit("again")
			expect(h.tools() == tools and h.made == 2, "nothing made twice")
			h.respawn()
			h.sync()
			kit("respawn")
			p:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(p, { OldSword = 1 })
			p:SetAttribute("EldoriaLoadState", "Ready")
			kit("replace")
			-- An own weapon is never pushed out of its slot.
			expect(h.port.add(p, DAGGER, 1) == true, "dagger")
			h.wear(DAGGER, "weapon1")
			wearKit(p)
			expect(h.slots() == "weapon1=" .. DAGGER .. " tool=StoneAxe", "kept: " .. h.slots())
			-- The kit is worn before arrivals are let in.
			local grant = string.find(server, "local function grantStarterKit(player)", 1, true)
			local wearAt = grant and string.find(server, "\t\ttopUpStarterKit(player)", grant, true)
			local openAt = grant and string.find(server, "publishStarterKit(player)", grant, true)
			expect(wearAt and openAt and wearAt < openAt, "order")
			-- An arriving weapon takes the slot of the starter.
			local a = handPlace(s, { [DAGGER] = 1 })
			a.wear("OldSword", "weapon1")
			expect(a.port.equipArrived(a.p, "weapon1", DAGGER) == true, "arrival")
			expect(counts(a, "OldSword") == "1+-" and counts(a, DAGGER) == "0+worn", "one each")
		end,
	},
	{
		name = "Hand slots: a starter counts in the grid or worn, so no top-up, load or travel makes a second one",
		run = function(s: any)
			local h = handPlace(s, {})
			local p = h.p
			h.wear("OldSword", "weapon1")
			h.wear("StoneAxe", "tool")
			h.topUp()
			expect(counts(h, "OldSword") == "0+worn" and counts(h, "StoneAxe") == "0+worn", "no top-up")
			expect(
				next(h.port.wornItems(p)) == nil and h.port.wornCount(p) == 0,
				"nothing that travels or blocks"
			)
			h.port.detachWorn(p)
			expect(h.slots() == "weapon1=OldSword tool=StoneAxe", "the kit stays on")
			-- One unit is exempt, not every one: the grid unit first, else the first worn one.
			expect(h.port.add(p, "OldSword", 1) == true, "a second sword")
			expect(h.port.wornItems(p).weapon1 == "OldSword", "the worn one is surplus now")
			h.wear("OldSword", "weapon2")
			local items = h.port.wornItems(p)
			expect(items.weapon1 == nil and items.weapon2 == "OldSword", "exactly one stays")
			h.port.detachWorn(p)
			expect(h.slots() == "weapon1=OldSword tool=StoneAxe", "the surplus left")
			-- A later load replaces the inventory; the worn starter is not spilled on top of the new kit.
			p:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(p, { OldSword = 1 })
			p:SetAttribute("EldoriaLoadState", "Ready")
			expect(#h.port.takeLoadOverflow(p) == 0, "no spill")
			h.topUp()
			expect(
				h.port.ownedCount(p, "OldSword") == 1 and h.port.ownedCount(p, "StoneAxe") == 1,
				"one each"
			)
		end,
	},
	{
		name = "Hand slots: death keeps worn weapons in normal, drops them in hardcore, one starter unit survives",
		run = function(s: any)
			for _, mode in ipairs({ "normal", "hardcore" }) do
				local h = handPlace(s, { [DAGGER] = 2, OldSword = 2 }, mode)
				local p = h.p
				local wear = wearDaggers(h)
				local id = h.wear(DAGGER, "weapon1")
				h.wear("OldSword", "weapon2")
				local drained = h.port.drainForDeath(p, nil)
				h.store.align(p)
				expect(
					drained.OldSword == 1 and counts(h, "OldSword") == "0+worn",
					mode .. ": one sword stays"
				)
				expect(h.port.projection(p).StoneAxe == 1, mode .. ": the rest of the kit")
				if mode == "normal" then
					expect(
						drained[DAGGER] == 1 and h.slots() == "weapon1=" .. DAGGER .. " weapon2=OldSword",
						"worn"
					)
					expect(h.durability(id) == wear[id], "with its record")
				else
					expect(drained[DAGGER] == 2 and h.slots() == "weapon2=OldSword", "hardcore: both daggers")
					expect(
						h.port.ownedCount(p, DAGGER) == 0,
						"none is left in the grid, also not for its Tool"
					)
					expect(#h.store.recordsFor(p, DAGGER) == 0, "their records left")
				end
				h.topUp()
				expect(h.port.ownedCount(p, "OldSword") == 1, mode .. ": no second starter")
			end
		end,
	},
	{
		name = "Hand slots: hub, realm, extraction and hub again carry weapons, records and slots; starters never double",
		run = function(s: any)
			local settlement = s.load("src/shared/Eldoria/Settlement.luau")
			local sessions = s.load("src/shared/Eldoria/SettlementSession.luau")
			local transit = s.load("src/server/TransitRecord.luau")
			local core = s.load("src/shared/Eldoria/EquipmentCore.luau")
			local function yes(): boolean
				return true
			end
			local function travel(stash: any, extras: any): any
				return assert(transit.build(
					{
						userId = 7,
						nonce = "n",
						destinationPlaceId = 5,
						issuedAt = 1,
						stash = stash,
						loot = extras.loot,
						loadout = extras.loadout,
						weapons = extras.weapons,
						equipped = extras.equipped,
					},
					yes,
					function(itemId: string, slot: string): boolean
						return (
							core.canEquip(
								core.new(),
								s.items.Items,
								{ instanceId = "x", itemId = itemId },
								slot
							)
						)
					end
				))
			end
			local function hub(h: any): any
				local session = sessions.new(settlement, s.items.Get, {
					projection = h.port.projection,
					pay = h.port.stashPay,
					stash = {
						entries = h.port.stashEntries,
						deposit = h.port.stashDeposit,
						withdraw = function(who: any, itemId: string, n: number, change: any): any
							return h.port.stashGrant(who, itemId, n, function(): any
								return h.port.stashWithdraw(who, itemId, n, change)
							end)
						end,
						import = h.port.stashImport,
						clear = h.port.stashClear,
					},
					order = h.port.addOrder,
					worn = h.port.wornItems,
					detachWorn = h.port.stashWorn,
					equipArrived = h.port.equipArrived,
					exportWeapons = h.port.exportWeapons,
					importWeapons = h.port.importWeapons,
					clearWeapons = h.port.clearWeapons,
					isLoaded = h.port.isLoaded,
					alive = yes,
					inRange = yes,
					isStudio = yes,
					lootReady = yes,
					clock = function(): number
						return 0
					end,
					keep = function(itemId: string): number
						return if table.find(h.adapter.STARTER_TOOLS, itemId) then 1 else 0
					end,
					warn = function(text: string)
						table.insert(h.warnings, text)
					end,
				})
				session.join(h.p)
				return session
			end
			local function look(h: any, label: string, wear: any)
				expect(
					h.slots() == "weapon1=" .. DAGGER .. " weapon2=" .. DAGGER .. " tool=StoneAxe",
					label .. h.slots()
				)
				for _, piece in ipairs(h.port.wornPieces(h.p)) do
					if piece.itemId == DAGGER then
						expect(
							h.durability(piece.instanceId) == wear[piece.slot],
							label .. "record of " .. piece.slot
						)
					end
				end
				for _, itemId in ipairs(h.adapter.STARTER_TOOLS) do
					expect(h.port.ownedCount(h.p, itemId) == 1, label .. "one " .. itemId)
				end
				expect(h.port.ownedCount(h.p, DAGGER) == 2, label .. "two daggers")
			end

			local a = handPlace(s, { [DAGGER] = 2 })
			local byId = wearDaggers(a)
			local wear =
				{ weapon1 = byId[a.wear(DAGGER, "weapon1")], weapon2 = byId[a.wear(DAGGER, "weapon2")] }
			a.wear("StoneAxe", "tool")
			look(a, "start: ", wear)
			local first = hub(a)
			local stash, code, extras = first.freeze(a.p)
			expect(stash ~= nil, "departure: " .. tostring(code))
			expect(
				a.slots() == "tool=StoneAxe" and stash.StoneAxe == nil and stash[DAGGER] == 2,
				"starter stays"
			)
			first.release(a.p, false)
			look(a, "failed departure: ", wear)
			stash, code, extras = first.freeze(a.p)
			local record = travel(stash, extras)
			first.release(a.p, true)
			expect(a.port.ownedCount(a.p, DAGGER) == 0, "gone from the hub")

			-- The realm already put its new kit on, as slice B will: the arriving weapon takes the slot.
			local b = handPlace(s, {})
			b.wear("OldSword", "weapon1")
			b.wear("StoneAxe", "tool")
			local found: any = nil
			local returns = s.load("src/server/RealmReturn.luau").new({
				extracted = function(who: any): any
					return found:totals(who)
				end,
				equipped = function(who: any): any
					return found:equipped(who)
				end,
				dropExtracted = function() end,
				projection = b.port.projection,
				grant = function(who: any, itemId: string, n: number)
					b.port.stashGrant(who, itemId, n, function(): any
						return b.port.addUpTo(who, itemId, n)
					end)
				end,
				order = b.port.addOrder,
				lootReady = yes,
				isLoaded = yes,
				worn = b.port.wornItems,
				equipArrived = b.port.equipArrived,
				importWeapons = b.port.importWeapons,
				exportWeapons = b.port.exportWeapons,
				clearWeapons = b.port.clearWeapons,
				tell = function() end,
			})
			returns.import(b.p, record.stash, "n", record)
			look(b, "realm: ", wear)
			expect(b.port.projection(b.p).OldSword == 1, "the starter sword made room")

			found = s.load("src/server/ExpeditionStash.luau").new({
				held = b.port.projection,
				remove = b.port.stashRemove,
				restore = function(): boolean
					return false
				end,
				spill = function() end,
				warn = function() end,
				worn = b.port.wornItems,
				detachWorn = b.port.detachWorn,
				equipArrived = b.port.equipArrived,
			})
			local config = table.clone(s.load("src/shared/Eldoria/ExpeditionConfig.luau"))
			config.ENABLED = true
			local now, due, ids, told = 0, {}, 0, {}
			local controller = s.load("src/server/RunController.luau").new({
				ExpeditionRun = s.load("src/server/ExpeditionRun.luau"),
				stash = found,
				config = config,
				deathDrop = function(projection: any): any
					return b.adapter.deathDrop(projection, b.adapter.STARTER_TOOLS)
				end,
				now = function(): number
					return now
				end,
				delay = function(seconds: number, fn: any): any
					local entry = { at = now + seconds, fn = fn }
					table.insert(due, entry)
					return function()
						entry.fn = function() end
					end
				end,
				newId = function(): string
					ids += 1
					return string.format("00000000-0000-4000-8000-%012d", ids)
				end,
				ports = {
					projection = b.port.projection,
					isLoaded = yes,
					isAlive = yes,
					wornCount = b.port.wornCount,
					wornItems = b.port.wornItems,
					inRange = yes,
					kill = function() end,
					notify = function(_who: any, kind: string)
						told[kind] = true
					end,
				},
			})
			config.CARRY_GEAR = false
			local refused = controller:start(b.p)
			expect(not refused.ok and refused.code == "worn_equipment", "sandbox: brought weapons block")
			local empty = handPlace(s, {})
			empty.wear("OldSword", "weapon1")
			expect(empty.port.wornCount(empty.p) == 0, "sandbox: a worn starter does not")
			config.CARRY_GEAR = true
			now += 60
			expect(controller:start(b.p).ok, "run")
			now += 60
			expect(controller:requestExtract(b.p).ok, "extraction")
			for _ = 1, 200 do
				if told.extracted then
					break
				end
				now += 1
				for _, entry in ipairs(table.clone(due)) do
					if entry.at <= now then
						table.remove(due, table.find(due, entry) :: number)
						entry.fn()
					end
				end
			end
			expect(told.extracted, "extracted")
			expect(
				b.slots() == "tool=StoneAxe" and b.port.projection(b.p).OldSword == 1,
				"the kit stays behind"
			)
			local homeStash, _, homeExtras = returns.freeze(b.p)
			expect(homeStash.OldSword == nil and homeStash.StoneAxe == nil, "no starter goes home")
			record = travel(homeStash, homeExtras)

			local c = handPlace(s, {})
			c.wear("OldSword", "weapon1")
			c.wear("StoneAxe", "tool")
			hub(c).import(c.p, record.stash, "n2", record)
			look(c, "home: ", wear)
		end,
	},
	{
		name = "PortMovement: real start chain reaches startMovement; allowlisted remotes stay, idempotent",
		run = function(s: any)
			local h = started(s)
			for _, name in ipairs({ "SprintIntent", "StanceIntent", "DodgeIntent", "BlockIntent" }) do
				local remote = h.remotes:FindFirstChild(name)
				expect(remote ~= nil and remote:IsA("RemoteEvent"), name .. " must be present")
			end
			expect(h.port.startMovement() == true, "second startMovement must answer true")
		end,
	},
	{
		name = "PortMovement: startMovement before startSurvival answers false (no vendor Movement start)",
		run = function(s: any)
			local h = harness(s, { spy = true })
			expect(h.port.start() == true, "start")
			expect(h.port.startMovement() == false, "startMovement must refuse before survival")
			expect(table.find(h.log, "Movement.start") == nil, "Movement.start must not run")
			-- Positive control: the full chain then starts Movement.
			h.startChain()
			h.startMovement()
			expect(table.find(h.log, "Movement.start") ~= nil, "control: Movement.start must run")
		end,
	},
	{
		name = "PortMovement: DodgeProvider/SpeedModifier/LoadGate installed BEFORE Movement.start; one IncomingDamage.set",
		run = function(s: any)
			local h = harness(s, { spy = true })
			h.startChain()
			h.startMovement()
			h.startEquipment()
			local at = table.find(h.log, "Movement.start")
			expect(at ~= nil, "Movement.start must be called: " .. table.concat(h.log, ","))
			for _, name in ipairs({
				"LoadGate.set",
				"SpeedModifier.set",
				"DodgeProvider.set",
				"BlockProvider.set",
				"IncomingDamage.set",
			}) do
				local i = table.find(h.log, name)
				expect(
					i ~= nil and i < (at :: number),
					name .. " must precede Movement.start: " .. table.concat(h.log, ",")
				)
			end
			local count = 0
			for _, entry in ipairs(h.log) do
				if entry == "IncomingDamage.set" then
					count += 1
				end
			end
			expect(count == 1, "exactly one IncomingDamage.set caller, got " .. count)
		end,
	},
	{
		name = "PortMovement: IncomingDamage is 0 while dodging, identity before startEquipment",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Dodger")
			expect(h.movement.isDodging(player) == false, "not dodging before the intent")
			expect(h.damage.apply(player, RAW) == RAW, "no dodge, no equipment: identity")
			h.dodge(player)
			expect(h.movement.isDodging(player) == true, "accepted dodge must give i-frames")
			expect(h.damage.apply(player, RAW) == 0, "dodging: damage must be 0")
			expect(h.attackGate(player) == false, "the Port's Combat gate refuses attacks while rolling")
			h.clock:advance(0.36) -- iframeSeconds 0.35
			expect(h.movement.isDodging(player) == false, "i-frames end after 0.35 s")
			expect(h.damage.apply(player, RAW) == RAW, "after i-frames: identity again")
			expect(h.attackGate(player) == false, "vulnerable, but still unable to attack while recovering")
			h.clock:advance(0.5) -- 0.86 s: roll 0.45 + recovery 0.4 are over
			expect(h.attackGate(player) == true, "attacks allowed again")
		end,
	},
	{
		name = "Tutorial: halves the damage from a quest guard and doubles the damage to it, by the setting of the player hit or hitting",
		run = function(s: any)
			local h = started(s)
			local learner, veteran = h.join("Learner"), h.join("Veteran")
			learner:SetAttribute("EldoriaTutorial", true)
			veteran:SetAttribute("EldoriaTutorial", false)
			local guard = s.fakes.newCharacter(s.fakes.newHumanoid())
			guard:SetAttribute("EldoriaQuestGuardOwner", 77)
			local bandit = s.fakes.newCharacter(s.fakes.newHumanoid())
			local function hurt(player: any, mob: any): number
				return (h.damage.apply(player, 12, "mob", nil, nil, mob))
			end
			expect(hurt(learner, guard) == 6, "guard on a learner")
			expect(hurt(veteran, guard) == 12, "guard on a player without the tutorial")
			expect(hurt(learner, bandit) == 12, "any other mob")
			expect(hurt(learner, nil) == 12, "no mob (PvP)")
			learner:SetAttribute("EldoriaTutorial", "true")
			expect(hurt(learner, guard) == 12, "only the boolean counts")
			learner:SetAttribute("EldoriaTutorial", true)
			local mobs = h.vendor["systems/Mobs"]
			for _, hit in ipairs({
				{ guard, learner },
				{ guard, veteran },
				{ bandit, learner },
				{ guard, nil },
			}) do
				mobs.damage(hit[1], 10, hit[2])
			end
			expect(table.concat(h.mobDamage, ",") == "20,10,10,10", table.concat(h.mobDamage, ","))
		end,
	},
	{
		name = "Healing use: attack and accepted dodge end it through the Port, a refused one or a release does not",
		run = function(s: any)
			local h = harness(s)
			expect(h.port.canAct({}) == false, "nobody can act before startMovement")
			h.startChain()
			h.startMovement()
			local player = h.join("Healer")
			local cancelled = {}
			h.port.setItemUse({
				isUsing = function()
					return true
				end,
				cancel = function(who: any, reason: string)
					expect(who == player, "the own use")
					table.insert(cancelled, reason)
				end,
			})
			local function log(): string
				return table.concat(cancelled, ",")
			end
			expect(h.port.canAct(player) == true, "free to act")
			expect(h.attackGate(player, "release") == true and log() == "", "a release is no new attack")
			expect(h.attackGate(player, "swing") == true and log() == "attack", "swing: " .. log())
			expect(h.attackGate(player, "draw") == true and log() == "attack,attack", "draw")
			h.energy[player] = 0
			h.dodge(player)
			expect(log() == "attack,attack", "a refused dodge changes nothing")
			h.energy[player] = 100
			h.dodge(player)
			expect(log() == "attack,attack,dodge", "dodge: " .. log())
			expect(h.port.canAct(player) == false, "no use while rolling")
			expect(h.attackGate(player, "throw") == false, "no throw while rolling")
			expect(h.attackGate(player, "swing") == false, "refused")
			expect(log() == "attack,attack,dodge", "a refused attack changes nothing")
			h.clock:advance(2)
			expect(h.attackGate(player, "throw") == true, "throw")
			expect(log() == "attack,attack,dodge,attack", "an accepted throw ends it: " .. log())
			h.port.cancelDraw(player, "healing")
			expect(h.cancelledDraws[#h.cancelledDraws].reason == "healing", "the use ends a draw")
		end,
	},
	{
		name = "Healing use: walks at half speed, sprint is suppressed and comes back; a raised shield refuses it",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.shielded(s, "Walker")
			local using = false
			h.port.setItemUse({
				isUsing = function()
					return using
				end,
				cancel = function() end,
			})
			humanoid:setMoving(true)
			h.remotes:FindFirstChild("SprintIntent"):Fire(player, true)
			h.tick()
			local sprint = humanoid.WalkSpeed
			using = true
			h.tick()
			local walk = humanoid.WalkSpeed
			expect(near(walk, 8), "half of 16, got " .. walk)
			using = false
			h.tick()
			expect(sprint > 16 and humanoid.WalkSpeed == sprint, "the held key sprints again")
			h.block(player, true)
			h.tick(3)
			expect(h.port.canAct(player) == false, "blocking")
		end,
	},
	{
		name = "PortMovement: only an accepted dodge cancels the dodger's bow draw, once",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Dodger")
			h.join("Other")
			h.energy[player] = 0
			h.dodge(player)
			expect(#h.cancelledDraws == 0, "a dodge refused for Energy cancels nothing")
			h.energy[player] = 100
			h.dodge(player)
			expect(#h.cancelledDraws == 1, "an accepted dodge cancels once")
			expect(h.cancelledDraws[1].player == player, "the dodger's draw")
			expect(h.cancelledDraws[1].reason == "dodged", "with the documented reason")
			h.dodge(player)
			expect(#h.cancelledDraws == 1, "a dodge refused by the cooldown cancels nothing")
		end,
	},
	{
		name = "PortMovement: directional melee needs Studio and the attribute == true; off = no option, no PvP, no listener",
		run = function(s: any)
			for _, opts in
				ipairs({
					{},
					{ studio = true },
					{ studio = true, directional = "true" },
					{ studio = true, directional = 1 },
					{ studio = false, directional = true },
				} :: { any })
			do
				local h = started(s, opts)
				local label = tostring(opts.studio) .. "/" .. tostring(opts.directional)
				expect(h.combatOptions.directional == nil, label .. ": no option")
				expect(h.remotes:FindFirstChild("MeleeIntent") == nil, label .. ": no remote")
				expect(h.remotes:FindFirstChild("ComboIntent") == nil, label .. ": no combo remote")
				expect(h.friendlyFireAtStart == nil, label .. ": FriendlyFire untouched")
				local player = h.shielded(s, "Off")
				h.block(player, true)
				h.tick(3)
				expect(#h.cancelledSwings == 0, label .. ": no block listener")
			end
		end,
	},
	{
		name = "PortMovement: directional melee on: FriendlyFire before start, one-handed swords, worn identity, block cancels",
		run = function(s: any)
			local h = started(s, { studio = true, directional = true })
			local given = h.combatOptions.directional
			expect(h.friendlyFireAtStart == true, "PvP is open before Combat starts")
			expect(h.remotes:FindFirstChild("MeleeIntent") ~= nil, "remote")
			local swords, others = 0, 0
			for itemId, def in pairs(s.items.Items) do
				local want = def.weaponType == "sword" and def.twoHanded ~= true
				expect(given.isDirectional(itemId) == want, itemId)
				swords += if want then 1 else 0
				others += if def.weaponType == "sword" and not want then 1 else 0
			end
			expect(
				given.isDirectional("WoodenSword") and swords > 0 and others > 0,
				"both kinds of sword exist"
			)
			expect(
				given.isDirectional("StoneAxe") == false and given.isDirectional("Nope") == false,
				"others"
			)

			h.startEquipment()
			local player = h.join("Duelist")
			player:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(player, { WoodenSword = 2 })
			player:SetAttribute("EldoriaLoadState", "Ready")
			local ids = h.port.stackIds(player).WoodenSword
			expect(h.port.equip(player, ids[1], "weapon1") == true, "worn")
			local function tool(slot: string, id: string): any
				local attributes: any = { HandSlot = slot, InstanceId = id }
				return {
					GetAttribute = function(_: any, key: string): any
						return attributes[key]
					end,
				}
			end
			local identity = given.identity(player, tool("weapon1", ids[1]), "WoodenSword")
			expect(identity == "weapon1:" .. ids[1], "identity: " .. tostring(identity))
			expect(given.identity(player, tool("weapon2", ids[1]), "WoodenSword") == nil, "other slot")
			expect(given.identity(player, tool("weapon1", ids[2]), "WoodenSword") == nil, "other piece")
			expect(given.identity(player, tool("weapon1", ids[1]), "StoneAxe") == nil, "other item")
			expect(h.port.unequip(player, "weapon1") == true, "off")
			expect(given.identity(player, tool("weapon1", ids[1]), "WoodenSword") == nil, "not worn")

			h.block(player, true) -- no shield
			expect(#h.cancelledSwings == 1 and h.cancelledSwings[1] == player, "the block button")
			expect(#h.cancelledDraws == 0, "a bow draw goes on")
		end,
	},
	{
		name = "Hit reaction: off = a heavy hit publishes nothing, locks nothing and ends no draw",
		run = function(s: any)
			for _, opts in
				ipairs({ {}, { studio = true }, { studio = false, directional = true } } :: { any })
			do
				local h = started(s, opts)
				local player, _, character = h.join("Off")
				h.face(s, character)
				local from = s.Vector3.new(0, 9, -5)
				expect(h.damage.apply(player, 5, "mob", from, nil, nil, "heavy") == 5, "damage")
				expect(character:GetAttribute("EldoriaReaction") == nil, "no reaction")
				expect(character:GetAttribute("EldoriaActionLockUntil") == nil, "no lock")
				expect(h.port.canAct(player) == true and #h.cancelledDraws == 0, "no stagger")
			end
		end,
	},
	{
		name = "Hit reaction: a heavy hit staggers a player (lock, draw ended) with 2 s immunity; a flinch never locks",
		run = function(s: any)
			local h, player, humanoid, character = duelist(s)
			local reaction = s.load("src/shared/Eldoria/HitReaction.luau")
			local from = s.Vector3.new(0, 9, -5)
			local function hit(tier: any, raw: number?): any
				h.damage.apply(player, raw or 5, "mob", from, "left", nil, tier)
				return reaction.unpack(character:GetAttribute("EldoriaReaction"))
			end
			local now = h.world.workspace:GetServerTimeNow()
			local shown = hit(nil)
			expect(shown.kind == "flinch" and shown.sequence == 1, "flinch")
			expect(shown.dirX == 0 and shown.dirZ == 1, "away from the attacker")
			expect(math.abs(shown.stamp - now) < 0.001, "server time")
			expect(h.port.canAct(player) and #h.cancelledDraws == 0, "a flinch takes nothing")
			expect(character:GetAttribute("EldoriaActionLockUntil") == nil, "no lock")

			shown = hit("heavy")
			expect(shown.kind == "heavy" and shown.sequence == 2, "heavy")
			expect(h.port.canAct(player) == false and h.attackGate(player, "swing") == false, "locked")
			expect(
				near(character:GetAttribute("EldoriaActionLockUntil"), now + reaction.SECONDS.heavy),
				"published for spells and clients"
			)
			expect(
				#h.cancelledDraws == 1
					and h.cancelledDraws[1].player == player
					and h.cancelledDraws[1].reason == "staggered",
				"draw and swing end"
			)
			h.guard(true)
			expect(h.shown() == "front", "may guard")
			h.guard(false)
			h.clock:advance(1)
			expect(h.port.canAct(player) == true, "over")
			expect(hit("heavy").kind == "flinch" and h.port.canAct(player), "immune")
			h.clock:advance(1.1)
			expect(hit("heavy").kind == "heavy" and h.port.canAct(player) == false, "again after 2 s")
			expect(#h.cancelledDraws == 2, "once each")

			h.clock:advance(3)
			local before = character:GetAttribute("EldoriaReaction")
			humanoid.Health = 5
			hit("heavy", 5)
			expect(character:GetAttribute("EldoriaReaction") == before, "nothing on a killing hit")
			humanoid.Health = 100
			h.dodge(player)
			hit("heavy")
			expect(character:GetAttribute("EldoriaReaction") == before, "nothing while dodging")
			expect(#h.cancelledDraws == 3 and h.cancelledDraws[3].reason == "dodged", "only the dodge")
			expect(#h.warnings == 0, table.concat(h.warnings, " | "))
		end,
	},
	{
		name = "Hit reaction: a block shows nothing and locks nothing, also at 0 Energy",
		run = function(s: any)
			local h, player, _, character = duelist(s)
			h.guard(true)
			h.clock:advance(0.1)
			h.energy[player] = 0
			local from = s.Vector3.new(0, 9, -5)
			for _, tier in ipairs({ "none", "heavy" }) do
				local dealt, outcome = h.damage.apply(
					player,
					30,
					"mob",
					from,
					"right",
					nil,
					if tier == "none" then nil else tier
				)
				expect(dealt == 15 and outcome == "blocked", tier .. ": blocked, " .. tostring(outcome))
			end
			expect(character:GetAttribute("EldoriaReaction") == nil, "no reaction")
			expect(character:GetAttribute("EldoriaActionLockUntil") == nil, "no lock")
		end,
	},
	{
		name = "Hit reaction: a mob shows a knockback only when it was pushed, else a flinch",
		run = function(s: any)
			local h = started(s, { studio = true, directional = true })
			local reaction = s.load("src/shared/Eldoria/HitReaction.luau")
			local mob = s.fakes.newCharacter(s.fakes.newHumanoid())
			mob.root = { Position = s.Vector3.new(3, 0, 0) }
			local given = h.combatOptions.directional
			local function shown(): any
				return reaction.unpack(mob:GetAttribute("EldoriaReaction"))
			end
			given.mobHit(mob, s.Vector3.new(0, 0, 0), false)
			expect(shown().kind == "flinch" and shown().dirX == 1 and shown().dirZ == 0, "flinch")
			given.mobHit(mob, s.Vector3.new(0, 0, 0), true)
			expect(shown().kind == "knockback" and shown().sequence == 2, "knockback")
			h.clock:advance(1)
			given.mobHit(mob, nil, false)
			expect(shown().kind == "flinch" and shown().dirX == 0 and shown().sequence == 3, "no attacker")
			for _, answer in ipairs({ true, false }) do
				h.vendor["systems/Mobs"].push = function(): boolean
					return answer
				end
				expect(h.port.pushEnemy(mob, nil, 2) == answer, "the Port passes the answer on")
			end
			h.vendor["systems/Mobs"].push = function(_: any, _: any, _: any, force: any): boolean
				return force == true
			end
			expect(h.port.pushEnemy(mob, nil, 2, true) and not h.port.pushEnemy(mob, nil, 2), "force")
		end,
	},
	{
		name = "PortMovement: the combo costs nothing, also at 0 Energy, and does not delay the regeneration",
		run = function(s: any)
			local h, player, humanoid = duelist(s)
			local combo = h.combatOptions.directional.combo
			h.energy[player] = 0
			h.clock:advance(5)
			expect(combo.canPay(player) and combo.pay(player) and h.energy[player] == 0, "free")
			h.tick()
			expect(h.energy[player] > 0, "regenerates in the next tick")
			humanoid.Health = 0
			expect(not combo.canPay(player) and not combo.pay(player), "dead")
		end,
	},
	{
		name = "Sword guard: half of every melee and mob hit from the front after 0.05 s, whatever its direction; costs nothing",
		run = function(s: any)
			local h, player, humanoid, character = duelist(s)
			h.guard(true)
			expect(h.shown() == "front", "published on the intent: " .. tostring(h.shown()))
			h.clock:advance(0.04)
			expect(h.strike(8, "right") == 8 and h.hit(s, player, 8, 0) == 8, "not up yet")
			h.clock:advance(0.02)
			local from = s.Vector3.new(0, 9, -5)
			local blocked = 0
			for _, source in ipairs({ "mob", "melee" }) do
				for _, direction in
					ipairs({ "left", "right", "middle", "none", "LEFT", 1, {}, false } :: { any })
				do
					local sent: any = if direction == "none" then nil else direction
					local dealt, outcome = h.damage.apply(player, 8, source, from, sent)
					expect(
						dealt == 4 and outcome == "blocked",
						source .. " " .. tostring(direction) .. ": half"
					)
					blocked += 1
				end
			end
			expect(character:GetAttribute("EldoriaBlockSeq") == blocked, "one feedback count per block")
			for _, source in ipairs({ "bow", "throw", "other" }) do
				local dealt, outcome = h.damage.apply(player, 8, source, from, "right")
				expect(dealt == 8 and outcome == "hit", source .. " passes")
			end
			expect(h.strike(8, "right", 59) == 4, "the edge of the front")
			expect(h.strike(8, "right", 61) == 8 and h.hit(s, player, 8, 180) == 8, "outside the front")
			expect(h.damage.apply(player, 8, "melee", nil, "right") == 8, "unknown attacker position")
			expect(h.energy[player] == 100, "no Energy")
			expect(character:GetAttribute("EldoriaBlocking") == false, "never the shield attribute")
			humanoid:setMoving(true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 8) and h.port.canAct(player) == false, "slow, no other action")
			h.guard(false)
			expect(h.shown() == nil and h.strike(8, "right") == 8, "released")
		end,
	},
	{
		name = "Sword guard: armor first, then half; the victim hears the dealt amount; nothing wears",
		run = function(s: any)
			local h, player = duelist(s)
			withRecords(s, h)
			h.port.newFind(player, function()
				return h.port.add(player, "LeatherCap", 1)
			end)
			expect(h.port.equip(player, h.port.stackIds(player).LeatherCap[1], nil) == true, "cap")
			local worn = 0
			h.port.setWeaponRecords({
				wearBlock = function()
					worn += 1
				end,
				isStackBroken = function()
					return false
				end,
			})
			h.guard(true)
			h.clock:advance(0.1)
			local told = #h.told
			local dealt = h.hit(s, player, RAW, 0)
			expect(near(dealt, MITIGATED / 2), "armor, then half: " .. dealt)
			local message = h.told[told + 1]
			expect(#h.told == told + 1 and near(message.dealt, dealt), "the victim hears the dealt amount")
			expect(message.raw == RAW and message.outcome == "blocked", "raw and outcome")
			expect(near(h.strike(RAW, "left", 180), MITIGATED), "armor counts for an open flank")
			expect(worn == 0, "nothing wears")
		end,
	},
	{
		name = "Prototype Energy: sword and shield rise and hold at 0 Energy and never break",
		run = function(s: any)
			for _, kind in ipairs({ "sword", "shield" }) do
				local h, player, _, character = duelist(s)
				if kind == "shield" then
					expect(h.port.equip(player, h.port.stackIds(player).WoodenShield[1], nil) == true, "worn")
				end
				h.energy[player] = 0
				h.guard(true)
				h.clock:advance(0.2)
				local through = if kind == "sword" then 500 else 0
				for index = 1, 5 do
					expect(h.strike(1000, "left") == through, kind .. " blocks " .. index)
				end
				expect(h.port.canAct(player) == false, kind .. ": still up")
				expect(h.energy[player] == 0, kind .. ": no Energy")
				expect(character:GetAttribute("EldoriaBlockSeq") == 5, kind .. ": five blocks")
				expect(character:GetAttribute("EldoriaGuardBreakSeq") == nil, kind .. ": no guard break")
				expect(character:GetAttribute("EldoriaActionLockUntil") == nil, kind .. ": no lock")
				h.guard(false)
				expect(h.port.canAct(player) == true, kind .. ": free to attack at once")
			end
		end,
	},
	{
		name = "Prototype Energy: it regenerates while blocking, being hit and rolling; sprint still drains and delays",
		run = function(s: any)
			for _, moving in ipairs({ false, true }) do
				for _, kind in ipairs({ "sword", "shield" }) do
					local label = kind .. (if moving then " walking" else " standing")
					local h, player, humanoid = duelist(s)
					if kind == "shield" then
						local shield = h.port.stackIds(player).WoodenShield[1]
						expect(h.port.equip(player, shield, nil) == true, "worn")
					end
					humanoid:setMoving(moving)
					h.clock:advance(5)
					h.energy[player] = 10
					h.guard(true)
					for index = 1, 5 do
						local before = h.energy[player]
						h.strike(5, "left")
						h.tick()
						expect(h.energy[player] > before, label .. ": tick " .. index)
					end
				end
				-- The roll: free, also at 0 Energy, and no pause during or after it.
				local h, player, humanoid = duelist(s)
				humanoid:setMoving(moving)
				h.clock:advance(5)
				h.energy[player] = 0
				h.dodge(player)
				expect(h.movement.isDodging(player) and h.energy[player] == 0, "a free roll")
				for index = 1, 12 do
					local before = h.energy[player]
					h.tick()
					expect(h.energy[player] > before, "roll, tick " .. index)
				end
			end
			local h, player, humanoid = duelist(s)
			humanoid:setMoving(true)
			h.clock:advance(5)
			local sprint = h.remotes:FindFirstChild("SprintIntent")
			sprint:Fire(player, true)
			h.tick()
			local left = h.energy[player]
			expect(left < 100, "sprint drains")
			sprint:Fire(player, false)
			h.guard(true)
			h.tick(2)
			expect(h.energy[player] == left, "the delay after a sprint stays")
		end,
	},
	{
		name = "Prototype off: shield and roll cost Energy, the guard breaks and both stop the regeneration",
		run = function(s: any)
			local h, player, humanoid, character = duelist(s, { studio = true })
			expect(h.port.equip(player, h.port.stackIds(player).WoodenShield[1], nil) == true, "worn")
			h.clock:advance(5)
			h.energy[player] = 19.9
			h.guard(true)
			expect(character:GetAttribute("EldoriaBlocking") == false, "20 Energy to raise")
			h.guard(false)
			h.clock:advance(1)
			h.energy[player] = 60
			h.guard(true)
			h.clock:advance(0.2)
			expect(h.strike(10, "left") == 0 and h.energy[player] == 50, "1 Energy per damage")
			h.clock:advance(5)
			h.tick(3)
			expect(h.energy[player] == 50, "no regeneration behind the shield")
			expect(h.strike(50, "left") == 0 and h.energy[player] == 0, "the breaking hit")
			expect(character:GetAttribute("EldoriaGuardBreakSeq") == 1, "broken")
			h.guard(false)
			h.clock:advance(5)
			h.energy[player] = 24
			h.dodge(player)
			expect(h.energy[player] == 24, "too little for a roll")
			h.energy[player] = 50
			h.dodge(player)
			humanoid:setMoving(false)
			h.tick(12)
			expect(h.energy[player] == 25, "25 per roll, no regeneration for 1.45 s")
		end,
	},
	{
		name = "Sword guard: what is sent along is ignored; press and raise cancel a swing; release always works",
		run = function(s: any)
			local h, _, _, character = duelist(s)
			h.guard(true, "left")
			expect(h.shown() == "front", "no direction from the client")
			expect(#h.cancelledSwings == 2, "press and raise: " .. #h.cancelledSwings)
			h.clock:advance(0.06)
			local writes = character.attributeWrites
			for _, extra in ipairs({ "left", "right", "middle", "up", 1, {}, false, 0 / 0 } :: { any }) do
				h.guard(true, extra)
			end
			expect(character.attributeWrites == writes, "a repeated intent writes nothing")
			expect(
				h.strike(8, "right") == 4 and h.strike(8, "left") == 4,
				"and guards on, without a new raise"
			)
			expect(#h.cancelledSwings == 2, "a repeat cancels no swing")
			for _, bad in ipairs({ 1, "false", {} } :: { any }) do
				h.guard(bad)
			end
			expect(h.shown() ~= nil, "a malformed release is ignored")
			h.guard(false, {})
			expect(h.shown() == nil, "released")
			h.tick(5)
			expect(h.shown() == nil, "and stays down")
		end,
	},
	{
		name = "Sword guard: a quick re-press waits for the 0.25 s attempt, then the tick raises it",
		run = function(s: any)
			local h = duelist(s)
			h.guard(true)
			h.guard(false)
			h.clock:advance(0.1)
			h.guard(true)
			expect(h.shown() == nil and h.strike(8, "left") == 8, "0.1 s: rate limited")
			expect(#h.cancelledSwings == 3, "press, raise, press")
			h.tick()
			expect(h.shown() == nil, "0.2 s")
			h.tick()
			expect(h.shown() == "front" and h.strike(8, "left") == 8, "0.3 s: up, with its raise time")
			expect(#h.cancelledSwings == 4, "the raise from the tick cancels too")
			h.clock:advance(0.06)
			expect(h.strike(8, "left") == 4, "guards")
		end,
	},
	{
		name = "Sword guard: dodge, death, load state, unequip and another Tool lower it on the next hit or tick",
		run = function(s: any)
			local function up(): (any, any, any, any)
				local h, player, humanoid, character = duelist(s)
				h.guard(true)
				h.clock:advance(0.1)
				expect(h.strike(8, "right") == 4, "control")
				return h, player, humanoid, character
			end
			local ways: { [string]: (any, any, any) -> () } = {
				dead = function(_, _, humanoid)
					humanoid.Health = 0
				end,
				unloaded = function(_, player)
					player:SetAttribute("EldoriaLoadState", "Failed")
				end,
				unequipped = function(h, player)
					expect(h.port.unequip(player, "weapon1") == true, "unequip")
				end,
				["empty hand"] = function(h)
					h.hold(nil)
				end,
				["a sword that is not worn"] = function(h, player)
					h.hold(h.port.stackIds(player).WoodenSword[1])
				end,
			}
			for label, change in pairs(ways) do
				local h, player, humanoid = up()
				change(h, player, humanoid)
				expect(h.strike(8, "right") == 8, label .. ": the hit lands")
				expect(h.shown() == nil, label .. ": lowered")
				h, player, humanoid = up()
				change(h, player, humanoid)
				h.tick()
				expect(h.shown() == nil, label .. ": the tick lowers it")
			end

			-- Another worn sword: never the old raise, the held button raises the new one.
			local h, player = up()
			local second = h.port.stackIds(player).WoodenSword[1]
			expect(h.port.equip(player, second, "weapon2") == true, "second sword")
			h.hold(second, "weapon2")
			expect(h.strike(8, "right") == 8 and h.shown() == nil, "other piece: down")
			h.tick(3)
			expect(h.shown() == "front", "raised with the new piece")
			h.tick()
			expect(h.strike(8, "right") == 4, "guards")

			h, player = up()
			h.dodge(player)
			expect(h.shown() == nil, "lowered by the roll")
			h.tick(8)
			expect(h.shown() == nil, "refused until 0.85 s")
			h.tick(2)
			expect(h.shown() == "front", "the held button raises it after the recovery")

			h, player = up()
			local character = s.fakes.newCharacter(s.fakes.newHumanoid())
			h.players:spawn(player, character)
			h.tick(5)
			expect(character:GetAttribute("EldoriaGuardDir") == nil, "a new life starts without a guard")
		end,
	},
	{
		name = "Sword guard: a worn shield decides alone, stops everything and is raised anew after a switch",
		run = function(s: any)
			local h, player, _, character = duelist(s)
			local broken = false
			local worn = 0
			h.port.setWeaponRecords({
				wearBlock = function()
					worn += 1
				end,
				isStackBroken = function()
					return broken
				end,
			})
			local shield = h.port.stackIds(player).WoodenShield[1]
			h.guard(true)
			h.clock:advance(0.3)
			expect(h.strike(8, "right") == 4 and worn == 0, "sword")
			expect(h.port.equip(player, shield, nil) == true, "shield on")
			h.tick()
			expect(
				h.shown() == nil and character:GetAttribute("EldoriaBlocking") == true,
				"the shield took over"
			)
			h.clock:advance(0.14)
			expect(h.strike(5, "right") > 0, "its own raise time")
			h.clock:advance(0.02)
			for _, direction in ipairs({ "left", "right", "middle", "front", "nonsense" }) do
				expect(h.strike(5, direction) == 0, "stops " .. direction)
			end
			expect(h.hit(s, player, 5, 0) == 0 and worn == 6, "and hits without one; every block wears")
			expect(h.shown() == nil, "no sword guard")
			broken = true
			expect(h.strike(5, "right") > 0, "broken shield")
			h.tick(5)
			expect(
				h.shown() == nil and character:GetAttribute("EldoriaBlocking") == false,
				"no sword guard behind a broken shield"
			)
			expect(h.port.unequip(player, "offhand") == true, "shield off")
			h.clock:advance(0.3)
			h.guard(true)
			expect(h.shown() == "front", "the repeated intent raises the sword")
		end,
	},
	{
		name = "Guard pose: the raise shows the side of the nearest blow on its way from the front, else front",
		run = function(s: any)
			local h, player = duelist(s)
			local rules = h.combatOptions.directional.rules
			local combo = h.combatOptions.directional.combo.rules
			local function mob(x: number, z: number, direction: any, since: number, windup: any): any
				local model = s.fakes.newCharacter(s.fakes.newHumanoid())
				model.root = { Position = s.Vector3.new(x, 3, z) }
				model:SetAttribute("AttackDirection", direction)
				model:SetAttribute("AttackDirectionStamp", h.world.workspace:GetServerTimeNow() - since)
				model:SetAttribute("AttackWindup", windup)
				return model
			end
			local function raised(label: string, want: string, ...: any)
				h.activeMobs = { ... }
				h.guard(false)
				h.clock:advance(0.3)
				for _, model in ipairs(h.activeMobs) do -- the clock moved on
					local stamp = model:GetAttribute("AttackDirectionStamp")
					model:SetAttribute("AttackDirectionStamp", stamp + 0.3)
				end
				h.guard(true)
				expect(h.shown() == want, label .. ": " .. tostring(h.shown()))
			end
			raised("nobody", "front")
			raised("mirrored", "left", mob(0, -5, "right", 0.1, 0.6))
			raised("mirrored", "right", mob(0, -5, "left", 0.1, 0.6))
			raised("middle", "middle", mob(0, -5, "middle", 0.1, 0.6))
			raised("nearest", "right", mob(0, -9, "right", 0.1, 0.6), mob(0, -5, "left", 0.1, 0.6))
			raised(
				"nearest, other order",
				"right",
				mob(0, -5, "left", 0.1, 0.6),
				mob(0, -9, "right", 0.1, 0.6)
			)
			raised("a blow that is over", "front", mob(0, -5, "left", 0.7, 0.6))
			raised(
				"over, but another begins",
				"left",
				mob(0, -4, "left", 0.7, 0.6),
				mob(0, -9, "right", 0, 0.6)
			)
			raised("behind", "front", mob(0, 5, "left", 0.1, 0.6))
			raised("far away", "front", mob(0, -30, "left", 0.1, 0.6))
			raised("junk", "front", mob(0, -5, "up", 0.1, 0.6), mob(0, -5, "left", 0.1, "0.6"))
			local dead = mob(0, -5, "left", 0.1, 0.6)
			dead:FindFirstChildOfClass("Humanoid").Health = 0
			raised("dead", "front", dead)

			local _, _, rival = h.join("Rival")
			rival.root = { Position = s.Vector3.new(0, 3, -6) }
			local now = h.world.workspace:GetServerTimeNow() + 0.3
			rival:SetAttribute("EldoriaDirSwing", rules.pack(1, "right", now - 0.1, 0.6))
			raised("the swing of a player", "left")
			now = h.world.workspace:GetServerTimeNow() + 0.3
			rival:SetAttribute("EldoriaDirSwing", rules.pack(2, "right", now - 0.7, 0.6))
			raised("a swing that is over", "front")
			for step, attack in ipairs(combo.DIRECTIONS) do
				now = h.world.workspace:GetServerTimeNow() + 0.3
				rival:SetAttribute(combo.ATTRIBUTE, combo.pack(1, step, now - combo.windupOf(step) + 0.05))
				raised("combo step " .. step, rules.mirror(attack))
				now = h.world.workspace:GetServerTimeNow() + 0.3
				rival:SetAttribute(combo.ATTRIBUTE, combo.pack(1, step, now - combo.windupOf(step) - 0.05))
				raised("combo step " .. step .. " is over", "front")
			end
			rival:SetAttribute(combo.ATTRIBUTE, combo.pack(1, 0, h.world.workspace:GetServerTimeNow() + 0.3))
			raised("ended combo", "front")

			-- A failing scan still raises the guard.
			h.vendor["systems/Mobs"].getActive = function(): any
				error("owner bug")
			end
			raised("error", "front")
			h.clock:advance(0.1)
			expect(h.strike(8, "left") == 4 and h.energy[player] == 100, "guards")
		end,
	},
	{
		name = "Guard pose: a blocked hit turns it before the count rises, the tick keeps it, and it never changes the damage",
		run = function(s: any)
			local h, player, _, character = duelist(s)
			h.guard(true)
			h.clock:advance(0.1)
			local log: { string } = {}
			local write = character.SetAttribute
			function character.SetAttribute(self: any, name: string, value: any)
				table.insert(log, name .. "=" .. tostring(value))
				write(self, name, value)
			end
			expect(h.strike(8, "right") == 4, "blocked")
			expect(table.concat(log, " ") == "EldoriaGuardDir=left EldoriaBlockSeq=1", table.concat(log, " "))
			h.tick(3)
			expect(h.shown() == "left", "the tick does not reset it")
			h.guard(true, "middle")
			expect(h.shown() == "left", "nor does a repeated intent")
			expect(h.hit(s, player, 8, 0) == 4 and h.shown() == "left", "a hit without a direction keeps it")
			expect(h.strike(8, "left", 180) == 8 and h.shown() == "left", "an unblocked one too")
			-- Every shown side against every attack: the same half.
			for _, before in ipairs({ "left", "right", "middle" }) do
				for _, attack in ipairs({ "left", "right", "middle", "none" }) do
					h.strike(8, before)
					local sent: any = if attack == "none" then nil else attack
					expect(h.strike(8, sent) == 4, before .. ", then " .. attack)
				end
			end
			h.guard(false)
			h.clock:advance(0.3)
			h.guard(true)
			expect(h.shown() == "front", "a new raise starts anew")
		end,
	},
	{
		name = "Shield block pose: EldoriaBlockDir follows the same rules, cleared with the shield, never without the prototype",
		run = function(s: any)
			local h, player, _, character = duelist(s)
			local function shown(): any
				expect(h.shown() == nil, "never the sword guard")
				return character:GetAttribute("EldoriaBlockDir")
			end
			expect(h.port.equip(player, h.port.stackIds(player).WoodenShield[1], nil) == true, "shield on")
			local mob = s.fakes.newCharacter(s.fakes.newHumanoid())
			mob.root = { Position = s.Vector3.new(0, 3, -5) }
			mob:SetAttribute("AttackDirection", "left")
			mob:SetAttribute("AttackDirectionStamp", h.world.workspace:GetServerTimeNow())
			mob:SetAttribute("AttackWindup", 0.6)
			h.activeMobs = { mob }
			h.guard(true, "left")
			expect(shown() == "right" and character:GetAttribute("EldoriaBlocking") == true, "on the raise")
			h.clock:advance(0.2)
			for attack, side in pairs({ left = "right", right = "left", middle = "middle" }) do
				expect(h.strike(5, attack) == 0 and shown() == side, "stops and shows " .. attack)
				h.tick()
				expect(shown() == side, "kept")
			end
			h.guard(false)
			expect(shown() == nil and character:GetAttribute("EldoriaBlocking") == false, "cleared together")
			h.activeMobs = {}
			h.clock:advance(0.3)
			h.guard(true)
			expect(shown() == "front", "nobody attacks")
			h.dodge(player)
			expect(shown() == nil, "a roll clears it")
			h.guard(false)
			h.clock:advance(2)
			h.guard(true)
			expect(h.port.unequip(player, "offhand") == true, "shield off")
			h.tick(4)
			expect(
				character:GetAttribute("EldoriaBlockDir") == nil and h.shown() == "front",
				"the sword takes over"
			)
			character = s.fakes.newCharacter(s.fakes.newHumanoid())
			character:SetAttribute("EldoriaBlockDir", "right")
			h.players:spawn(player, character)
			expect(character:GetAttribute("EldoriaBlockDir") == nil, "a new life starts without one")

			h, player, _, character = duelist(s, { studio = true })
			expect(h.port.equip(player, h.port.stackIds(player).WoodenShield[1], nil) == true, "shield on")
			h.guard(true, "right")
			h.clock:advance(0.2)
			expect(h.strike(5, "right") == 0, "blocks")
			expect(shown() == nil, "no direction without the prototype")
		end,
	},
	{
		name = "Projectiles: arrows and thrown spears of the real Combat are stopped by a shield, never by a sword guard",
		run = function(s: any)
			local V = s.Vector3
			local BOW, SPEAR = "TestBow", "TestSpear"
			local h, player = duelist(s)
			local weapons: { [string]: any } = {
				[BOW] = {
					id = BOW,
					weaponKind = "bow",
					weaponDamage = 10,
					weaponDrawTime = 0.1,
					weaponAmmo = "",
				},
				[SPEAR] = { id = SPEAR, weaponKind = "melee", weaponDamage = 10 },
			}
			local rec = s.lateCombat.newCombat(weapons)
			local archer = s.lateCombat.newArcher()
			archer.player.Character.PrimaryPart.Position = V.new(0, 3, -20) -- in front of the guard
			local target: any = {
				FindFirstChildOfClass = function(self: any, class: string): any
					return if class == "Humanoid" then self.hum else nil
				end,
				hum = { Health = 1000, TakeDamage = function() end },
			}
			rec.friendlyFire = true
			rec.playerOf[target] = player
			rec.onRaycast = function(): any
				return {
					Position = V.new(0, 3, -1),
					Instance = {
						FindFirstAncestorWhichIsA = function(): any
							return target
						end,
					},
				}
			end
			-- The hook of the real Port, with the real Movement and block rules behind it.
			rec.onIncoming = h.damage.apply
			rec.start({ bow = true, throw = true })
			rec.module.setThrowProvider({
				rules = s.load("src/shared/Eldoria/SpearThrow.luau"),
				prepare = function(): any
					return { stackId = "a", damage = 10 }
				end,
				commit = function(): boolean
					return true
				end,
			})
			local function outcome(source: string): any
				local payload = rec.fired[#rec.fired].payload
				expect(payload.source == source and payload.hit == true, source .. ": it reached the target")
				local arrived = rec.incoming[#rec.incoming]
				expect(arrived.source == source and arrived.direction == nil, source .. ": no direction")
				return payload.outcome
			end
			local shots: { [string]: () -> any } = {
				bow = function()
					archer.hold(BOW)
					rec.now += 5
					rec.handlers.BowDraw[1](archer.player)
					rec.now += 0.2
					rec.handlers.BowRelease[1](archer.player, V.new(0, 3, 0), 1)
					return outcome("bow")
				end,
				throw = function()
					archer.hold(SPEAR)
					rec.now += 5
					rec.handlers.SpearThrow[1](archer.player, V.new(0, 3, 0))
					return outcome("throw")
				end,
			}
			h.guard(true)
			h.tick(5)
			for _, attack in ipairs({ "left", "right", "middle" }) do
				expect(h.strike(8, attack) == 4, "control: the guard stops half of a sword blow")
				local side = h.shown()
				for name, shoot in pairs(shots) do
					expect(shoot() == "hit", name .. " passes the sword guard shown " .. side)
				end
				expect(h.shown() == side, "and leaves the guard alone")
			end
			local shield = h.port.stackIds(player).WoodenShield[1]
			expect(h.port.equip(player, shield, nil) == true, "shield on")
			for name, shoot in pairs(shots) do
				h.energy[player] = 100
				h.tick(5)
				expect(shoot() == "blocked", name .. " is stopped by the shield")
			end
		end,
	},
	{
		name = "Melee front arc: the legacy swing hits only in front, with the rule the live Port gives and the switch off",
		run = function(s: any)
			local V, CF = s.Vector3, s.CFrame
			local options = started(s, { studio = false }).combatOptions
			expect(options.directional == nil, "a live server: no directional melee")
			local AXE = "TestAxe"
			local weapons = { [AXE] = { id = AXE, weaponKind = "melee", weaponDamage = 10, weaponRange = 9 } }

			-- Without the rule Combat does not start, and a refused start does not count as one.
			local rec = s.lateCombat.newCombat(weapons)
			expect(not pcall(rec.module.start), "no options")
			expect(not pcall(rec.module.start, { bow = false }), "no rule")
			expect(not pcall(rec.module.start, { inFrontCone = true }), "not a function")
			expect(#rec.created == 0, "nothing created")
			rec.module.start(options)

			local archer = s.lateCombat.newArcher() -- at (0, 3, 0), looks along -Z
			archer.hold(AXE)
			local function mob(position: any, size: any?, turn: any?): any
				local hum = { Health = 100 }
				return {
					PrimaryPart = rec.newRoot(position, size, turn),
					FindFirstChildOfClass = function(_: any, class: string): any
						return if class == "Humanoid" then hum else nil
					end,
				}
			end
			-- The model that one swing hits, or nil; every swing must be answered.
			local function swing(...: any): any
				rec.mobs = { ... }
				rec.now += 5
				local hits, answers = #rec.damaged, #rec.fired
				rec.handlers.CombatSwing[1](archer.player)
				expect(#rec.fired == answers + 1, "one answer")
				local hit = #rec.damaged > hits
				expect(rec.fired[#rec.fired].payload.hit == hit, "the answer says hit or miss")
				return if hit then rec.damaged[#rec.damaged].model else nil
			end
			local function yaw(degrees: number): any
				return CF.Angles(0, math.rad(degrees), 0)
			end
			local wide, long = V.new(5, 2, 1), V.new(6, 2, 1)
			local lying = CF.Angles(math.rad(90), 0, 0)
			local rows: { { any } } = {
				{ "in front", true, V.new(0, 3, -5) },
				{ "45 degrees", true, V.new(3, 3, -3) },
				{ "right", false, V.new(4, 3, 0) },
				{ "left", false, V.new(-4, 3, 0) },
				{ "behind", false, V.new(0, 3, 4) },
				{ "in front, out of range", false, V.new(0, 3, -9.5) },
				-- Centre 51 degrees to the side; the nearest point of the box (1.4, 0) is at 90.
				{ "only the centre", true, V.new(2.5, 3, -2), V.new(2.2, 2, 4.6) },
				-- Centre 72 degrees to the side; the nearest point (0.5, -0.5) is at 45.
				{ "only the nearest point", true, V.new(3, 3, -1), wide },
				{ "the same centre, small box", false, V.new(3, 3, -1), V.new(1, 2, 1) },
				{ "the same box turned away", false, V.new(3, 3, -1), wide, yaw(90) },
				{ "a deep box turned into it", true, V.new(3, 3, -1), V.new(1, 2, 5), yaw(90) },
				-- The turn has a sign: nearest point at 45 degrees or at 135.
				{ "turned by 45", true, V.new(3, 3, -1), V.new(1, 2, 6), yaw(45) },
				{ "turned by -45", false, V.new(3, 3, -1), V.new(1, 2, 6), yaw(-45) },
				{ "inside, centre behind", true, V.new(0, 3, 2), V.new(2, 2, 6) },
				{ "inside a turned box", true, V.new(0, 3, 2), long, yaw(90) },
				{ "the same box not turned", false, V.new(0, 3, 2), long },
				{ "inside a lying box", true, V.new(0, 3, 2.5), V.new(1, 6, 1), lying },
				{ "the same box upright", false, V.new(0, 3, 2.5), V.new(1, 6, 1) },
				{ "exactly above", true, V.new(0, 7, 0) },
			}
			for _, row in ipairs(rows) do
				local label, want = row[1], row[2]
				local target = mob(row[3], row[4], row[5])
				expect(swing(target) == (if want then target else nil), label)
			end
			local behind, front = mob(V.new(0, 3, 2)), mob(V.new(0, 3, -6))
			expect(swing(behind, front) == front, "one behind never hides one in front")
			archer.player.Character.PrimaryPart.CFrame = yaw(180)
			expect(swing(behind, front) == behind, "turned around")
		end,
	},
	{
		name = "Sword guard: prototype off - a sword never blocks, with or without a direction",
		run = function(s: any)
			local h, player, _, character = duelist(s, { studio = true })
			h.guard(true, "left")
			h.tick(5)
			h.guard(true, "right")
			h.tick(5)
			for _, direction in ipairs({ "left", "right", "middle", "front" }) do
				expect(h.strike(5, direction) == 5, direction)
			end
			expect(h.shown() == nil and character:GetAttribute("EldoriaBlocking") == false, "nothing raised")
			expect(h.energy[player] == 100 and h.port.canAct(player) == true, "nothing spent or locked")
		end,
	},
	{
		name = "PortMovement: directional melee on without its remote fails the boot",
		run = function(s: any)
			for _, name in ipairs({ "MeleeIntent", "ComboIntent" }) do
				local h = harness(s, { studio = true, directional = true, noIntentRemote = name })
				expect(h.port.start() == true, "inventory")
				expect(h.port.startCombat() == false, "startCombat must fail")
				expect(string.find(table.concat(h.warnings, "|"), name, 1, true) ~= nil, "says why")
			end
		end,
	},
	{
		name = "PortMovement: startEquipment AFTER startMovement fills the armor half (literal 103 -> 100.6)",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Armored")
			local bare = h.join("Bare")
			h.startEquipment()
			player:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(player, { LeatherCap = 1 })
			player:SetAttribute("EldoriaLoadState", "Ready")
			local cap = nil
			for _, stack in ipairs(h.port.gridSnapshot(player).stacks) do
				if stack.itemId == "LeatherCap" then
					cap = stack
				end
			end
			expect(cap ~= nil, "LeatherCap stack expected")
			local ok, code = h.port.equip(player, cap.instanceId, nil)
			expect(ok == true, "equip failed: " .. tostring(code))
			expect(h.movement.isDodging(player) == false, "not dodging")
			local dealt = h.damage.apply(player, RAW)
			expect(near(dealt, MITIGATED), "armor 3: 103 must become 100.6, got " .. tostring(dealt))
			expect(h.damage.apply(bare, RAW) == RAW, "a player without a ledger/armor takes raw damage")
			-- I-frames still win over armor.
			h.dodge(player)
			expect(h.movement.isDodging(player) == true, "dodge accepted")
			expect(h.damage.apply(player, RAW) == 0, "dodging armored player: 0")
			h.clock:advance(0.36)
			expect(h.movement.isDodging(player) == false, "i-frames over")
			expect(near(h.damage.apply(player, RAW), MITIGATED), "armor again after the i-frames")
		end,
	},
	{
		name = "PortMovement: mob:attack with damage > 0 on a live player slows to 0.7 for 0.6 s",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.join("Hit")
			expect(near(h.mult(player, humanoid), 1), "no hit: 1")
			h.hooks.run("mob:attack", { instance = {}, player = player, damage = 10, rawDamage = 10 })
			expect(
				near(h.mult(player, humanoid), HIT_SLOW),
				"hit: 0.7, got " .. tostring(h.mult(player, humanoid))
			)
			h.clock:advance(0.5)
			expect(near(h.mult(player, humanoid), HIT_SLOW), "still slowed at 0.5 s")
			h.clock:advance(0.11)
			expect(near(h.mult(player, humanoid), 1), "back to 1 after 0.6 s")
		end,
	},
	{
		name = "PortMovement: the ammunition choice exists in Studio only and reads the player attribute",
		run = function(s)
			expect(started(s, { studio = false }).ammoResolver == nil, "live: no resolver")
			local h = started(s, { studio = true })
			local player = h.join("Archer")
			local function shoots(weapon: string, chosen: any): any
				player:SetAttribute("EldoriaTestArrow", chosen)
				return h.ammoResolver(player, weapon)
			end
			expect(shoots("Shortbow", nil) == "Arrow", "no choice")
			expect(shoots("Shortbow", "WarArrow") == "WarArrow", "chosen")
			expect(shoots("HuntingCrossbow", "WarArrow") == "CrossbowBolt", "does not fit")
			expect(shoots("Shortbow", "CrossbowBolt") == "Arrow", "does not fit the bow")
		end,
	},
	{
		name = "PortMovement: setThrowProvider reaches Combat only after startCombat and only with a table",
		run = function(s)
			local h = harness(s)
			local provider = {}
			expect(h.port.setThrowProvider(provider) == false, "before the start")
			h.startChain()
			expect(h.port.setThrowProvider(nil) == false and h.throwProvider == nil, "no table")
			expect(h.port.setThrowProvider(provider) == true, "installed")
			expect(h.throwProvider == provider, "the same provider")
		end,
	},
	{
		name = "PortMovement: combat:hit slows the victim's player, not the attacker",
		run = function(s: any)
			local h = started(s)
			local attacker, attackerHum = h.join("Attacker")
			local victim, victimHum, victimChar = h.join("Victim")
			h.hooks.run("combat:hit", { attacker = attacker, victim = victimChar, damage = 5, rawDamage = 5 })
			expect(near(h.mult(victim, victimHum), HIT_SLOW), "victim: 0.7")
			expect(near(h.mult(attacker, attackerHum), 1), "attacker must not be slowed")
			h.clock:advance(0.61)
			expect(near(h.mult(victim, victimHum), 1), "victim back to 1 after 0.6 s")
		end,
	},
	{
		name = "PortMovement: hit-slow ignores damage 0, dead player, non-player target, missing humanoid (with controls)",
		run = function(s: any)
			local h = started(s)
			local F = s.fakes
			local player, humanoid, character = h.join("Target")
			local function attack(target: any, damage: any)
				h.hooks.run("mob:attack", { instance = {}, player = target, damage = damage, rawDamage = 10 })
			end
			-- Positive control first.
			attack(player, 10)
			expect(near(h.mult(player, humanoid), HIT_SLOW), "control: 0.7")
			h.clock:advance(0.61)
			expect(near(h.mult(player, humanoid), 1), "control: back to 1")
			-- damage 0 (a dodged hit), negative and non-number damage, on both hooks.
			for _, damage in ipairs({ 0, -5, "10" } :: { any }) do
				attack(player, damage)
				h.hooks.run("combat:hit", { attacker = nil, victim = character, damage = damage })
				expect(near(h.mult(player, humanoid), 1), "damage " .. tostring(damage) .. " must be ignored")
			end
			-- Dead player (Health 0): ignored; read with Health restored so the limp does not mask it.
			humanoid.Health = 0
			attack(player, 10)
			h.hooks.run("combat:hit", { victim = character, damage = 10 })
			humanoid.Health = 100
			expect(near(h.mult(player, humanoid), 1), "a dead target must be ignored")
			-- Non-player targets: an NPC model on combat:hit, a model / plain table on mob:attack.
			local npc = F.newCharacter(F.newHumanoid())
			h.hooks.run("combat:hit", { attacker = player, victim = npc, damage = 10 })
			attack(npc, 10)
			attack({ Name = "NotAPlayer" }, 10)
			expect(near(h.mult(player, humanoid), 1), "non-player targets must be ignored")
			-- Missing humanoid: the character has no Humanoid at hit time.
			player.Character = F.newCharacter(nil)
			attack(player, 10)
			player.Character = character
			expect(near(h.mult(player, humanoid), 1), "a character without a Humanoid must be ignored")
			-- Positive control last: the same player is still slowed by a real hit, then recovers.
			attack(player, 10)
			expect(near(h.mult(player, humanoid), HIT_SLOW), "final control: 0.7")
			h.clock:advance(0.61)
			expect(near(h.mult(player, humanoid), 1), "final control: back to 1 after 0.6 s")
		end,
	},
	{
		name = "Shield block: craft the WoodenShield from 6 Wood, equip it, block a frontal hit for Energy instead of Health",
		run = function(s: any)
			local h = started(s)
			h.startEquipment()
			local player, _, character = h.join("Crafter")
			player:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(player, { Wood = 6 })
			player:SetAttribute("EldoriaLoadState", "Ready")
			local ok, code = h.port.craft(player, "WoodenShield")
			expect(ok == true, "craft failed: " .. tostring(code))
			local stacks = h.port.gridSnapshot(player).stacks
			expect(#stacks == 1 and stacks[1].itemId == "WoodenShield", "wood spent, shield in the grid")
			expect(select(2, h.port.craft(player, "WoodenShield")) == "ingredients", "no second one for free")
			h.face(s, character)
			h.block(player, true)
			expect(character:GetAttribute("EldoriaBlocking") ~= true, "in the bag it does not block")
			ok, code = h.port.equip(player, stacks[1].instanceId, nil)
			expect(ok == true, "equip failed: " .. tostring(code))
			h.block(player, false)
			h.clock:advance(1)
			h.block(player, true)
			expect(character:GetAttribute("EldoriaBlocking") == true, "worn: blocking")
			h.clock:advance(0.14)
			expect(h.hit(s, player, 20, 0) > 0, "not protected during the 0.15 s raise time")
			expect(h.energy[player] == 100, "an unblocked hit costs no Energy")
			h.clock:advance(0.02)
			expect(h.hit(s, player, 20, 0) == 0, "blocked: 0 damage")
			expect(near(h.energy[player], 80), "Energy pays the raw damage, got " .. h.energy[player])
		end,
	},
	{
		name = "Shield block: only the 120 degree front; unknown attacker position hits; facing counts, not the position",
		run = function(s: any)
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			h.block(player, true)
			h.clock:advance(0.2)
			for _, degrees in ipairs({ 0, 59, -59 }) do
				expect(h.hit(s, player, 1, degrees) == 0, "blocked at " .. degrees)
			end
			local before = h.energy[player]
			for _, degrees in ipairs({ 61, -61, 180 }) do
				expect(h.hit(s, player, 1, degrees) > 0, "open at " .. degrees)
			end
			expect(h.damage.apply(player, 1, "mob") > 0, "no attacker position")
			expect(h.damage.apply(player, 1, "mob", "front") > 0, "malformed attacker position")
			expect(
				h.energy[player] == before and character:GetAttribute("EldoriaBlocking") == true,
				"unchanged"
			)
			character.root.CFrame.LookVector = s.Vector3.new(0, 0, 1) -- turned around
			expect(
				h.hit(s, player, 1, 180) == 0 and h.hit(s, player, 1, 0) > 0,
				"the arc turns with the victim"
			)
			character.root = nil
			expect(h.hit(s, player, 1, 0) > 0, "no root part")
		end,
	},
	{
		name = "Shield block: guard break at 0 Energy (that hit is blocked), 1 s without block and attack, up again from 20 Energy",
		run = function(s: any)
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			h.block(player, true)
			h.clock:advance(0.2)
			h.energy[player] = 30
			expect(h.hit(s, player, 30, 0) == 0, "the breaking hit is still blocked")
			expect(h.energy[player] == 0, "Energy used up")
			expect(character:GetAttribute("EldoriaBlocking") == false, "shield down")
			expect(
				near(
					character:GetAttribute("EldoriaActionLockUntil"),
					h.world.workspace:GetServerTimeNow() + 1
				),
				"client lock"
			)
			expect(h.attackGate(player) == false, "no attack")
			expect(h.hit(s, player, 5, 0) > 0, "hits land")
			h.block(player, false)
			h.block(player, true)
			h.tick(9)
			expect(character:GetAttribute("EldoriaBlocking") == false, "still broken at 0.9 s")
			h.tick(2)
			expect(character:GetAttribute("EldoriaBlocking") == false, "break over, but not enough Energy")
			expect(h.attackGate(player) == true, "attacks allowed again")
			-- Standing still: 0.75 s delay, then 14 Energy/s = 20 Energy after about 2.3 s.
			h.tick(9)
			expect(character:GetAttribute("EldoriaBlocking") == false, "still below 20 Energy at 2 s")
			expect(h.energy[player] > 0 and h.energy[player] < 20, "regenerating while the request waits")
			h.tick(7)
			expect(character:GetAttribute("EldoriaBlocking") == true, "the held button raises it again")
			expect(h.energy[player] >= 20, "from 20 Energy on, got " .. h.energy[player])
		end,
	},
	{
		name = "Shield block: raising needs 20 Energy (19.9 waits); a raised shield stays up below 20",
		run = function(s: any)
			local h = started(s)
			local player, humanoid, character = h.shielded(s, "Guard")
			humanoid:setMoving(true) -- walking: no regeneration
			h.energy[player] = 19.9
			h.block(player, true)
			h.tick(40)
			expect(character:GetAttribute("EldoriaBlocking") ~= true, "19.9 is not enough")
			expect(near(h.energy[player], 19.9), "no regeneration while walking")
			expect(h.hit(s, player, 5, 0) > 0, "not protected")
			h.energy[player] = 20
			h.tick(3)
			expect(character:GetAttribute("EldoriaBlocking") == true, "20 raises the held shield")
			h.tick(2)
			expect(h.hit(s, player, 15, 0) == 0 and near(h.energy[player], 5), "blocked, 5 Energy left")
			h.tick(10)
			expect(character:GetAttribute("EldoriaBlocking") == true, "stays up below 20")
			expect(h.hit(s, player, 1, 0) == 0, "and still blocks")
			h.block(player, false)
			h.tick(3)
			h.block(player, true)
			h.tick(3)
			expect(character:GetAttribute("EldoriaBlocking") == false, "lowered below 20: no new raise")
		end,
	},
	{
		name = "Shield block: half walk speed, no sprint, no attack and no regeneration while blocking",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.shielded(s, "Guard")
			h.energy[player] = 50
			humanoid:setMoving(true)
			h.remotes:FindFirstChild("SprintIntent"):Fire(player, true)
			h.block(player, true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 8), "50 %, got " .. humanoid.WalkSpeed)
			expect(h.energy[player] == 50, "no sprint drain")
			expect(h.attackGate(player) == false, "no swing")
			h.remotes:FindFirstChild("StanceIntent"):Fire(player, true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16 * 0.35), "sneaking and blocking stops at the floor")
			h.remotes:FindFirstChild("StanceIntent"):Fire(player, false)
			humanoid:setMoving(false)
			h.tick(20)
			expect(h.energy[player] == 50, "no regeneration while blocking")
			h.block(player, false)
			expect(h.attackGate(player) == true, "swing right after lowering")
			h.tick()
			expect(h.energy[player] > 50, "regenerating")
			humanoid:setMoving(true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 24), "sprinting again")
		end,
	},
	{
		name = "Shield block: a dodge ends it; refused while rolling and recovering, a held button raises it afterwards",
		run = function(s: any)
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			h.block(player, true)
			h.tick(2)
			h.dodge(player)
			expect(character:GetAttribute("EldoriaBlocking") == false, "lowered by the roll")
			h.block(player, false)
			h.block(player, true)
			h.tick(8)
			expect(character:GetAttribute("EldoriaBlocking") == false, "refused until 0.85 s")
			expect(h.hit(s, player, 5, 0) > 0, "vulnerable while getting up")
			h.tick(1)
			expect(character:GetAttribute("EldoriaBlocking") == true, "raised after the recovery")
			expect(h.hit(s, player, 5, 0) > 0, "with a fresh raise time")
			h.tick(2)
			expect(h.hit(s, player, 5, 0) == 0, "blocking")
		end,
	},
	{
		name = "Shield block: spoofed payloads, no shield, not loaded, dead, unspawned and unknown players never block",
		run = function(s: any)
			local h = started(s)
			local F = s.fakes
			local player, humanoid, character = h.shielded(s, "Guard")
			for _, bad in ipairs({ 1, "true", {}, 0 / 0 } :: { any }) do
				h.block(player, bad)
			end
			h.remotes:FindFirstChild("BlockIntent"):Fire(player)
			h.tick(3)
			expect(character:GetAttribute("EldoriaBlocking") == false, "booleans only")
			h.block(player, true)
			h.block(player, "false")
			h.tick(2)
			expect(character:GetAttribute("EldoriaBlocking") == true, "a malformed release is ignored too")
			h.block(player, false)
			h.tick(3)

			local bare, _, bareChar = h.join("Bare")
			h.face(s, bareChar)
			h.block(bare, true)
			h.tick(5)
			expect(bareChar:GetAttribute("EldoriaBlocking") == false, "no shield")

			player:SetAttribute("EldoriaLoadState", "Loading")
			h.block(player, true)
			player:SetAttribute("EldoriaLoadState", "Ready")
			h.tick(5)
			expect(
				character:GetAttribute("EldoriaBlocking") == false,
				"refused while loading, not remembered"
			)
			h.block(player, false)
			humanoid:kill()
			h.block(player, true)
			h.tick(5)
			expect(character:GetAttribute("EldoriaBlocking") == false, "dead")
			h.block(F.newPlayer("Stranger"), true)
			local fresh = F.newPlayer("NoCharacter")
			h.players:join(fresh)
			h.block(fresh, true)
			h.tick(2)
			expect(h.movement.tryBlock(fresh, 5, s.Vector3.new(0, 0, -5)) == false, "unspawned")
		end,
	},
	{
		name = "Shield block: alive, load state and shield are checked again on every hit",
		run = function(s: any)
			local function blocking(name: string): (any, any, any, any)
				local h = started(s)
				local player, humanoid, character = h.shielded(s, name)
				h.block(player, true)
				h.clock:advance(0.2)
				expect(h.hit(s, player, 5, 0) == 0, name .. ": control")
				return h, player, humanoid, character
			end
			local function refused(h: any, player: any, character: any, label: string)
				local energy = h.energy[player]
				expect(h.hit(s, player, 5, 0) > 0, label .. ": the hit lands")
				expect(h.energy[player] == energy, label .. ": no Energy spent")
				expect(character:GetAttribute("EldoriaBlocking") == false, label .. ": lowered at once")
			end
			local h, player, humanoid, character = blocking("Dead")
			humanoid.Health = 0
			refused(h, player, character, "dead")
			h, player, humanoid, character = blocking("Unloaded")
			player:SetAttribute("EldoriaLoadState", "Failed")
			refused(h, player, character, "unloaded")
			h, player, humanoid, character = blocking("Unequipped")
			expect(h.port.unequip(player, "offhand") == true, "unequip")
			refused(h, player, character, "no shield")
			h, player, humanoid, character = blocking("Ticked")
			expect(h.port.unequip(player, "offhand") == true, "unequip")
			h.tick()
			expect(character:GetAttribute("EldoriaBlocking") == false, "the tick lowers it without a hit")
		end,
	},
	{
		name = "Shield block: respawn needs a new press; toggle spam is rate limited but never loses the last state",
		run = function(s: any)
			local h = started(s)
			local F = s.fakes
			local player = h.shielded(s, "Guard")
			h.block(player, true)
			local character = F.newCharacter(F.newHumanoid())
			h.players:spawn(player, character)
			h.tick(5)
			expect(
				character:GetAttribute("EldoriaBlocking") == false,
				"respawn lowers and forgets the request"
			)
			h.block(player, false)
			local writes = character.attributeWrites
			for _ = 1, 50 do
				h.block(player, true)
				h.block(player, false)
			end
			expect(character.attributeWrites == writes + 2, "one raise and one lower at the same instant")
			h.block(player, true)
			expect(character:GetAttribute("EldoriaBlocking") == false, "rate limited")
			h.tick(3)
			expect(character:GetAttribute("EldoriaBlocking") == true, "raised by the tick")
			h.players:leave(player)
			expect(h.movement.tryBlock(player, 5, s.Vector3.new(0, 0, -5)) == false, "cleared on leave")
		end,
	},
	{
		name = "Shield block: i-frames win over the block, the shield armor still counts for an open flank",
		run = function(s: any)
			local h = started(s)
			local player = h.shielded(s, "Guard")
			h.block(player, true)
			h.clock:advance(0.2)
			local flank = h.hit(s, player, 100, 180)
			expect(flank > 0 and flank < 100, "armor 8 mitigates, got " .. flank)
			h.dodge(player)
			local energy = h.energy[player]
			expect(h.hit(s, player, 50, 0) == 0 and h.energy[player] == energy, "i-frames cost nothing extra")
		end,
	},
	{
		name = "Shield feedback: a blocked hit raises only EldoriaBlockSeq, once per hit",
		run = function(s: any)
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			expect(character:GetAttribute("EldoriaBlockSeq") == nil, "nothing before a block")
			h.block(player, true)
			h.clock:advance(0.2)
			expect(h.hit(s, player, 5, 0) == 0, "blocked")
			expect(character:GetAttribute("EldoriaBlockSeq") == 1, "one block, seq 1")
			expect(character:GetAttribute("EldoriaGuardBreakSeq") == nil, "no break seq")
			expect(h.hit(s, player, 5, 30) == 0, "blocked again")
			expect(character:GetAttribute("EldoriaBlockSeq") == 2, "seq 2")
			expect(character:GetAttribute("EldoriaGuardBreakSeq") == nil, "still no break seq")
		end,
	},
	{
		name = "Shield feedback: a guard break raises only EldoriaGuardBreakSeq",
		run = function(s: any)
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			h.block(player, true)
			h.clock:advance(0.2)
			h.energy[player] = 30
			expect(h.hit(s, player, 30, 0) == 0, "the breaking hit is blocked")
			expect(character:GetAttribute("EldoriaGuardBreakSeq") == 1, "break seq 1")
			expect(character:GetAttribute("EldoriaBlockSeq") == nil, "no block seq for the breaking hit")
			expect(h.hit(s, player, 5, 0) > 0, "shield down, hit lands")
			expect(
				character:GetAttribute("EldoriaGuardBreakSeq") == 1
					and character:GetAttribute("EldoriaBlockSeq") == nil,
				"an unblocked hit raises nothing"
			)
		end,
	},
	{
		name = "Shield feedback: rear hits, hits during the raise time and dodged hits raise neither",
		run = function(s: any)
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			local function neither(label: string)
				expect(
					character:GetAttribute("EldoriaBlockSeq") == nil
						and character:GetAttribute("EldoriaGuardBreakSeq") == nil,
					label
				)
			end
			h.block(player, true)
			h.clock:advance(0.05)
			expect(h.hit(s, player, 5, 0) > 0, "raise time: the hit lands")
			neither("raise time")
			h.clock:advance(0.2)
			expect(h.hit(s, player, 5, 180) > 0, "rear: the hit lands")
			expect(h.hit(s, player, 5, 90) > 0, "side: the hit lands")
			neither("rear and side")
			h.dodge(player)
			expect(h.hit(s, player, 50, 0) == 0, "i-frames")
			neither("dodged")
		end,
	},
	{
		name = "Hit outcome: the hook reports hit, blocked, guardBreak and dodged and tells the victim, attacker position included",
		run = function(s: any)
			local h = started(s)
			local player = h.shielded(s, "Guard")
			local from = s.Vector3.new(0, 3, -5)
			local function strike(raw: number): string
				local dealt, outcome = h.damage.apply(player, raw, "mob", from)
				local told = h.told[#h.told]
				expect(told.player == player and told.raw == raw and told.from == from, "victim and attacker")
				expect(told.dealt == dealt and told.outcome == outcome, "the same answer for both sides")
				return (if dealt > 0 then "damage " else "0 ") .. outcome
			end
			expect(strike(5) == "damage hit", "no guard")
			h.block(player, true)
			h.clock:advance(0.2)
			expect(strike(5) == "0 blocked", "blocked")
			h.energy[player] = 30
			expect(strike(30) == "0 guardBreak", "the breaking hit")
			expect(strike(5) == "damage hit", "guard down")
			h.block(player, false)
			h.clock:advance(5)
			h.energy[player] = 100
			h.dodge(player)
			expect(strike(5) == "0 dodged", "i-frames")
			expect(#h.told == 5, "one message per hit")
		end,
	},
	{
		name = "Hit outcome: a failing message never changes the damage or the outcome",
		run = function(s: any)
			local h = started(s)
			local player = h.shielded(s, "Guard")
			h.tellRaises = true
			local open = h.hit(s, player, 5, 0)
			expect(open > 0 and open < 5, "armor still counts")
			h.block(player, true)
			h.clock:advance(0.2)
			local dealt, outcome = h.damage.apply(player, 5, "mob", s.Vector3.new(0, 3, -5))
			expect(dealt == 0 and outcome == "blocked", "still blocked")
			expect(#h.told == 2 and #h.warnings > 0, "tried and warned")
		end,
	},
	{
		name = "Shield feedback: the counters survive a respawn like the dodge counter",
		run = function(s: any)
			local F = s.fakes
			local h = started(s)
			local player, _, character = h.shielded(s, "Guard")
			h.block(player, true)
			h.clock:advance(0.2)
			expect(h.hit(s, player, 5, 0) == 0, "blocked")
			expect(character:GetAttribute("EldoriaBlockSeq") == 1, "seq 1")
			local fresh = F.newCharacter(F.newHumanoid())
			h.players:spawn(player, fresh)
			h.face(s, fresh)
			expect(fresh:GetAttribute("EldoriaBlockSeq") == nil, "new character starts without the attribute")
			h.block(player, true)
			h.tick(5)
			expect(fresh:GetAttribute("EldoriaBlocking") == true, "raised again")
			expect(h.hit(s, player, 5, 0) == 0, "blocked in the new life")
			expect(fresh:GetAttribute("EldoriaBlockSeq") == 2, "the counter continues across lives")
		end,
	},
	{
		name = "Shield wear: only a blocked hit with damage wears, 2 each; the notices come once",
		run = function(s: any)
			local h = started(s)
			withRecords(s, h)
			local player = h.shielded(s, "Guard")
			h.forge(player, "Common", 28)
			expect(h.hit(s, player, 5, 0) > 0, "shield down")
			h.block(player, true)
			expect(h.hit(s, player, 5, 0) > 0, "raise time")
			h.clock:advance(0.2)
			expect(h.hit(s, player, 5, 180) > 0, "rear")
			expect(h.hit(s, player, 0, 0) == 0, "raw 0")
			expect(h.shield(player) == "Common 28", "none of these wears: " .. h.shield(player))
			expect(h.hit(s, player, 5, 0) == 0 and h.shield(player) == "Common 26", "first block")
			expect(#h.notices == 0, "no notice yet")
			expect(h.hit(s, player, 5, 0) == 0 and h.shield(player) == "Common 24", "second block")
			expect(h.hit(s, player, 5, 0) == 0 and h.shield(player) == "Common 22", "third block")
			expect(table.concat(h.notices, "|") == "Your shield is almost broken", "low once")
			h.dodge(player)
			expect(h.hit(s, player, 50, 0) == 0 and h.shield(player) == "Common 22", "i-frames do not wear")
		end,
	},
	{
		name = "Shield wear: the breaking block still counts, then the shield is lowered and cannot be raised",
		run = function(s: any)
			local h = started(s)
			withRecords(s, h)
			local player, _, character = h.shielded(s, "Guard")
			h.forge(player, "Common", 1)
			h.block(player, true)
			h.clock:advance(0.2)
			expect(h.hit(s, player, 5, 0) == 0, "the breaking block deals nothing")
			expect(h.shield(player) == "Common 0", "clamped at 0")
			expect(table.concat(h.notices, "|") == "Your shield broke", "told once")
			h.tick()
			expect(character:GetAttribute("EldoriaBlocking") == false, "the tick lowers it")
			h.block(player, false)
			h.clock:advance(2)
			h.block(player, true)
			h.tick(5)
			expect(character:GetAttribute("EldoriaBlocking") ~= true, "not raised again")
			expect(h.hit(s, player, 5, 0) > 0, "the next hit lands")
			expect(h.port.unequip(player, "offhand") == true, "taken off")
			local id = h.port.gridSnapshot(player).stacks[1].instanceId
			expect(h.port.equip(player, id, nil) == true, "and on again")
			h.store.align(player)
			expect(h.shield(player) == "Common 0", "equipping does not repair")
			expect(#h.notices == 1, "no second notice")
		end,
	},
	{
		name = "Shield repair: a crafted kit makes the broken shield block again; refused while blocking",
		run = function(s: any)
			local h = started(s)
			withRecords(s, h)
			local player, humanoid, character = h.shielded(s, "Guard")
			withRepair(s, h, player)
			h.forge(player, "Common", 1)
			expect(h.port.add(player, "Wood", 4) and h.port.add(player, "IronOre", 2), "materials")
			for _ = 1, 2 do
				local ok, code = h.port.craft(player, "RepairKit")
				expect(ok == true, "craft: " .. tostring(code))
			end
			expect(h.port.projection(player).RepairKit == 2, "two kits")
			h.block(player, true)
			h.clock:advance(0.2)
			table.clear(h.notices)
			h.useKit()
			expect(table.concat(h.notices, "|") == "You cannot repair right now.", "raised shield")
			expect(h.shield(player) == "Common 1", "not repaired")
			expect(h.port.projection(player).RepairKit == 2, "kit kept")
			expect(h.hit(s, player, 5, 0) == 0 and h.shield(player) == "Common 0", "breaks")
			h.tick()
			h.block(player, false)
			h.clock:advance(2)
			h.block(player, true)
			h.tick(5)
			expect(character:GetAttribute("EldoriaBlocking") ~= true, "broken: cannot be raised")
			h.block(player, false)
			table.clear(h.notices)
			local health = humanoid.Health
			local id = h.port.wornOffhand(player).instanceId
			h.useKit()
			expect(
				table.concat(h.notices, "|") == "Repaired Wooden Shield (+50 durability)",
				"told: " .. table.concat(h.notices, "|")
			)
			expect(h.shield(player) == "Common 50", "half of the maximum")
			expect(h.port.wornOffhand(player).instanceId == id, "still worn, same instance")
			expect(h.port.projection(player).RepairKit == 1 and humanoid.Health == health, "one kit, no heal")
			h.clock:advance(2)
			h.block(player, true)
			h.clock:advance(0.2)
			h.tick()
			expect(character:GetAttribute("EldoriaBlocking") == true, "raised again")
			expect(h.hit(s, player, 5, 0) == 0 and h.shield(player) == "Common 48", "blocks and wears")
		end,
	},
	{
		name = "Shield death: hardcore drops the worn shield with its record like the weapons; normal keeps it worn",
		run = function(s: any)
			for _, mode in ipairs({ "hardcore", "normal" }) do
				local h = started(s)
				h.mode = mode
				withRecords(s, h)
				local player = h.shielded(s, "Guard")
				h.forge(player, "Epic", 123)
				h.port.newFind(player, function()
					return h.port.add(player, "DaggerBanditBoot", 1)
				end)
				h.store.align(player)
				local dagger = h.store.recordsFor(player, "DaggerBanditBoot")[1]
				dagger.condition.durability = 7
				local drained = h.port.drainForDeath(player, {})
				h.store.align(player) -- the inventory sync after the death
				expect(drained.DaggerBanditBoot == 1, mode .. ": the weapon drops")
				expect(#h.store.recordsFor(player, "DaggerBanditBoot") == 0, mode .. ": its record left")
				if mode == "normal" then
					expect(drained.WoodenShield == nil, "normal: not in the bag")
					expect(h.shield(player) == "Epic 123", "normal: worn with its record")
				else
					expect(drained.WoodenShield == 1, "hardcore: exactly one in the bag")
					expect(h.port.wornOffhand(player) == nil, "hardcore: not worn any more")
					expect(#h.store.recordsFor(player, "WoodenShield") == 0, "hardcore: its record left")
					expect(h.port.exportWeapons(player) == nil, "hardcore: nothing in the stash")
				end
				-- The bag is picked up again: the same records come back, once each.
				expect(h.port.addBasket(player, drained) == true, mode .. ": bag")
				h.store.align(player)
				local shields = h.store.recordsFor(player, "WoodenShield")
				expect(#shields == 1 and shields[1].rarity == "Epic", mode .. ": one shield record")
				expect(shields[1].condition.durability == 123, mode .. ": with its wear")
				local daggers = h.store.recordsFor(player, "DaggerBanditBoot")
				expect(#daggers == 1 and daggers[1].uid == dagger.uid, mode .. ": the same dagger")
				expect(daggers[1].condition.durability == 7, mode .. ": with its wear")
				-- A second shield finds nothing left in loose: the record was not doubled.
				expect(h.port.add(player, "WoodenShield", 1) == true, mode .. ": second shield")
				h.store.align(player)
				local uids = h.store.recordsFor(player, "WoodenShield")
				expect(#uids == 2 and uids[1].uid ~= uids[2].uid, mode .. ": two different records")
				expect(uids[2].condition.durability ~= 123, mode .. ": the second one is new")
			end
		end,
	},
	{
		name = "Shield wear: a failing store or notice never turns a blocked hit into damage",
		run = function(s: any)
			local h = started(s)
			withRecords(s, h)
			local player = h.shielded(s, "Guard")
			h.forge(player, "Common", 26)
			h.block(player, true)
			h.clock:advance(0.2)
			h.notifyRaises = true
			expect(h.hit(s, player, 5, 0) == 0, "raising notice")
			expect(h.shield(player) == "Common 24", "worn")
			local boom = function()
				error("boom")
			end
			h.port.setWeaponRecords({ wearBlock = boom, isStackBroken = boom })
			expect(h.hit(s, player, 5, 0) == 0, "raising store: still blocked, still 0")
			expect(string.find(table.concat(h.warnings, "|"), "shield wear failed", 1, true), "reported")
		end,
	},
	{
		name = "Shield records: craft mints one, detachWorn stashes exactly the worn one, the projection stays bare",
		run = function(s: any)
			local h = started(s)
			withRecords(s, h)
			local player = h.shielded(s, "Guard")
			h.forge(player, "Epic", 200)
			expect(h.port.add(player, "Wood", 6) == true, "wood")
			expect(h.port.craft(player, "WoodenShield") == true, "craft")
			expect(#h.store.recordsFor(player, "WoodenShield") == 2, "the crafted one has a record")
			expect(h.port.projection(player).WoodenShield == 1, "Port.projection: the carried one only")
			expect(#h.port.stackIds(player).WoodenShield == 1, "Port.stackIds: the same")
			local id = h.port.stackIds(player).WoodenShield[1]
			local carried = h.store.stacksFor(player)[id].rarity
			h.port.detachWorn(player)
			expect(h.port.wornOffhand(player) == nil, "detached")
			local stash = h.port.exportWeapons(player).WoodenShield
			expect(
				#stash == 1 and stash[1].rarity == "Epic" and stash[1].durability == 200,
				"the worn record"
			)
			expect(h.store.stacksFor(player)[id].rarity == carried, "the carried one keeps its own")
			h.port.detachWorn(player)
			expect(#h.port.exportWeapons(player).WoodenShield == 1, "nothing worn: nothing moves")
		end,
	},
	{
		name = "Shield records: detachWorn still detaches when the record store raises",
		run = function(s: any)
			local h = started(s)
			withRecords(s, h)
			local player = h.shielded(s, "Guard")
			local moved = 0
			h.port.setEquipmentMoved(function()
				moved += 1
			end)
			h.port.setWeaponRecords({
				releaseWorn = function()
					error("boom")
				end,
			})
			h.port.detachWorn(player)
			expect(h.port.wornOffhand(player) == nil and moved == 1, "detached and reported once")
		end,
	},
	{
		name = "PortMovement: respawn clears the hit-slow (control player stays slowed)",
		run = function(s: any)
			local h = started(s)
			local F = s.fakes
			local player, humanoid = h.join("Respawner")
			local other, otherHum = h.join("Control")
			h.hooks.run("mob:attack", { player = player, damage = 10 })
			h.hooks.run("mob:attack", { player = other, damage = 10 })
			expect(near(h.mult(player, humanoid), HIT_SLOW), "slowed before respawn")
			local newHum = F.newHumanoid()
			h.players:spawn(player, F.newCharacter(newHum))
			expect(near(h.mult(player, newHum), 1), "respawn must clear the hit-slow")
			expect(near(h.mult(other, otherHum), HIT_SLOW), "control: the other player is still slowed")
		end,
	},
	{
		name = "PortMovement: PlayerRemoving clears the hit-slow (control player stays slowed)",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.join("Leaver")
			local other, otherHum = h.join("Stayer")
			h.hooks.run("mob:attack", { player = player, damage = 10 })
			h.hooks.run("mob:attack", { player = other, damage = 10 })
			expect(near(h.mult(player, humanoid), HIT_SLOW), "slowed before leaving")
			h.players:leave(player)
			expect(near(h.mult(player, humanoid), 1), "PlayerRemoving must clear the hit-slow")
			expect(near(h.mult(other, otherHum), HIT_SLOW), "control: the other player is still slowed")
		end,
	},
	{
		name = "adoptEnemy: the attributes of the camp marker win over those of the enemy kind",
		run = function(s)
			local h = harness(s)
			h.startChain()
			local seen: any, mind: any = nil, nil
			h.vendor["systems/Mobs"].adopt = function(model: any, context: any): any
				mind = context
				seen = table.clone(model.attributes) -- what Mobs reads
				return {}
			end
			local function adopt(overrides: any): any
				local model: any = { Name = "Goblin", attributes = {} }
				function model.SetAttribute(self: any, name: string, value: any)
					self.attributes[name] = value
				end
				local config =
					{ Template = "Goblin", Name = "Goblin", Health = 40, Damage = 8, WalkSpeed = 12 }
				local full: any = config
				full.AggroRange = 45
				full.MobOverrides = overrides
				expect(h.port.adoptEnemy(model, full) == true, "adopted")
				return seen
			end
			local plain = adopt(nil)
			expect(
				plain.AggroRange == 45 and plain.LeashRange == 90 and plain.WanderRadius == 20,
				"as before"
			)
			expect(mind.sight == 45, "sight of the kind")
			local own = adopt({ AggroRange = 30, LeashRange = 12, WanderRadius = 3 })
			expect(own.AggroRange == 30 and own.LeashRange == 12 and own.WanderRadius == 3, "final values")
			expect(mind.sight == 30, "the brain sees as far as the marker says")
			expect(own.Health == 40 and own.AttackRange == plain.AttackRange, "the rest is unchanged")
			local one = adopt({ WanderRadius = 1 })
			expect(one.AggroRange == 45 and one.LeashRange == 90 and one.WanderRadius == 1, "one at a time")
			expect(mind.sight == 45, "no AggroRange, no change")
		end,
	},
	{
		name = "shot recipients: the Port applies the vendor rule (near either end, the shooter always)",
		run = function(s)
			local h = harness(s)
			local V = s.Vector3
			local path = { V.new(0, 0, 0), V.new(0, 0, -100) }
			local seen = h.port.shotRecipients({
				{ player = "shooter", position = nil },
				{ player = "near", position = V.new(249, 0, 0) },
				{ player = "at the end", position = V.new(0, 0, -340) },
				{ player = "far", position = V.new(251, 0, 0) },
				{ player = "gone", position = nil },
			}, path, "shooter")
			expect(
				table.concat(seen, ", ") == "shooter, near, at the end",
				"got " .. table.concat(seen, ", ")
			)
		end,
	},
	{
		name = "build quest: a stage that exists before the quest starts completes it once, repeated events add nothing",
		run = function(s)
			local h = harness(s, { realQuests = true })
			local stages: any = {}
			h.port.setBuildStage(function(player: any): any
				return stages[player]
			end)
			h.startChain()
			local early = s.fakes.newPlayer("early")
			stages[early] = "tent"
			h.players:join(early)
			local quests = h.vendor["systems/Quests"]
			expect(quests.isCompleted(early, "make_camp"), "tent counts as campfire or higher")
			local function camp(): number
				local n = 0
				for _, line in ipairs(h.payouts) do
					n += if string.sub(line, 1, 10) == "make_camp:" and line ~= "make_camp:duplicate"
						then 1
						else 0
				end
				return n
			end
			expect(camp() == 1, "one payout, got " .. table.concat(h.payouts, ","))
			for _ = 1, 3 do
				h.port.buildStage(early, "house")
				h.port.buildStage(early, "campfire")
			end
			expect(camp() == 1, "repeated events pay nothing more")
			local late = s.fakes.newPlayer("late")
			stages[late] = "none"
			h.players:join(late)
			expect(not quests.isCompleted(late, "make_camp"), "no stage, no completion")
			h.port.buildStage(late, "none")
			h.port.buildStage(late, nil)
			expect(not quests.isCompleted(late, "make_camp"), "stage none emits nothing")
			h.port.buildStage(late, "campfire")
			h.port.buildStage(late, "campfire")
			expect(quests.isCompleted(late, "make_camp") and camp() == 2, "stage change completes once")
		end,
	},
	{
		name = "build quest: abandon then accept again with the stage present completes, and a place without a settlement never emits",
		run = function(s)
			local h = harness(s, { realQuests = true })
			local stages: any = {}
			h.startChain()
			local player = s.fakes.newPlayer("abandoner")
			h.players:join(player)
			local quests = h.vendor["systems/Quests"]
			expect(quests.isActive(player, "make_camp"), "auto-started")
			expect(not quests.isCompleted(player, "make_camp"), "realm: no provider, nothing emitted")
			expect(quests.abandon(player, "make_camp") == true, "abandoned")
			stages[player] = "campfire"
			h.port.setBuildStage(function(p: any): any
				return stages[p]
			end)
			expect(quests.accept(player, "make_camp") == true, "accepted again")
			expect(quests.isCompleted(player, "make_camp"), "completes from the existing stage")
			local paid = 0
			for _, line in ipairs(h.payouts) do
				paid += if line == "make_camp:paid" or line == "make_camp:partial" then 1 else 0
			end
			expect(paid == 1, "paid once: " .. table.concat(h.payouts, ","))
			expect(quests.accept(player, "make_camp") == false, "a done quest does not restart")
			local zero = harness(s, { realQuests = true })
			zero.startChain()
			zero.port.buildStage(player, "campfire")
			expect(#zero.payouts == 0, "no payout without quests events")
		end,
	},
	{
		name = "site quest: four bandits of the torfestung complete it once; other sites, enemies and players do not count",
		run = function(s)
			local h = harness(s, { realQuests = true })
			local player = s.fakes.newPlayer("raider")
			h.port.siteEnemyDefeated(player, "torfestung", "Bandit") -- before the start: ignored, no error
			local seen: { [string]: number } = {}
			h.startChain()
			h.vendor["systems/Progression"].onProgress(
				function(who: any, kind: string, target: string?, n: number)
					local key = who.Name .. ":" .. kind .. ":" .. tostring(target)
					seen[key] = (seen[key] or 0) + n
				end
			)
			h.players:join(player)
			local other = s.fakes.newPlayer("other")
			h.players:join(other)
			local quests = h.vendor["systems/Quests"]
			local bridge = h.vendor["foundation/EventBridge"]
			-- One death as in the game: the vendor counts the kill, EldoriaServer reports the site.
			local function defeat(who: any, site: any, template: string)
				bridge.fire("mob:died", who, { mobType = template })
				h.port.siteEnemyDefeated(who, site, template)
			end
			local function paid(): number
				local n = 0
				for _, line in ipairs(h.payouts) do
					n += if line == "torfestung:paid" or line == "torfestung:partial" then 1 else 0
				end
				return n
			end
			expect(quests.isActive(player, "torfestung"), "auto-started")
			for _ = 1, 5 do
				defeat(player, nil, "Bandit")
				defeat(player, "Torfestung", "Bandit")
				defeat(player, "elsewhere", "Bandit")
				defeat(player, "torfestung", "Wolf")
			end
			expect(seen["raider:clear:torfestung"] == nil, "nothing of this counts")
			for _ = 1, 3 do
				defeat(player, "torfestung", "Bandit")
			end
			defeat(other, "torfestung", "Bandit")
			expect(not quests.isCompleted(player, "torfestung") and paid() == 0, "three are not enough")
			defeat(player, "torfestung", "Bandit")
			expect(quests.isCompleted(player, "torfestung") and paid() == 1, "the fourth completes it")
			expect(not quests.isCompleted(other, "torfestung"), "progress is per player")
			for _ = 1, 5 do
				defeat(player, "torfestung", "Bandit")
			end
			expect(paid() == 1, "paid once: " .. table.concat(h.payouts, ","))
			expect(seen["raider:clear:torfestung"] == 9, "one per bandit of the site")
			-- 15 bandits elsewhere and 9 here: every death is one kill, never two.
			expect(seen["raider:kill:Bandit"] == 24, "kills, got " .. tostring(seen["raider:kill:Bandit"]))
		end,
	},
	{
		name = "site quest: the enemy death reports its site guarded, before the corpse is marked Dead",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local call = string.find(
				server,
				"if post and post%.site then%s+local okSite, siteErr =%s+pcall%(SurvivorCorePort%.siteEnemyDefeated, killer, post%.site, config%.Template%)"
			)
			local dead = string.find(server, 'model:SetAttribute("Dead", true)', 1, true)
			local killer =
				string.find(server, "local killer = killerId and Players:GetPlayerByUserId", 1, true)
			expect(call ~= nil and dead ~= nil and killer ~= nil, "the call is there, in a pcall")
			expect(
				(killer :: number) < (call :: number) and (call :: number) < (dead :: number),
				"inside the death handler"
			)
			local _, count = string.gsub(server, "siteEnemyDefeated", "")
			expect(count == 1, "one call site")
		end,
	},
}

return cases
