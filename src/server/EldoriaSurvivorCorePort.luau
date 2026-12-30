--[[
	Eldoria – SurvivorCore Layer 1 port (ModuleScript, server only), plus the Layer 2 combat boot
	(Port.startCombat; see the comment above that function) and the Layer 3a crafting boot
	(Port.startCrafting / Port.craft) and the Layer 3b harvesting boot (Port.startHarvesting /
	Port.adoptNode / Port.harvest) and the Layer 3c progression boot (Port.startProgression /
	Port.itemUsed) and the Layer 4A central inventory sync (Port.onInventoryChanged /
	Port.notePushed) and the Layer 4B quest boot (Port.startQuests) and the Layer 5A survival-stat
	boot (Port.startSurvival, with the Layer 5B food/water seam Port.survivalItem /
	Port.restoreSurvival) and the Layer 6 movement boot (Port.startMovement). SurvivorCore is the
	permanent inventory, melee, enemy-AI, crafting, harvesting, achievement, quest, survival-stat
	and sprint path; there are no feature flags.

	Required ONLY by EldoriaServer.server.luau, which halts with error() if Port.start(),
	Port.startCombat(), Port.startCrafting(), Port.startHarvesting(), Port.onInventoryChanged(),
	Port.startProgression(), Port.startQuests(), Port.startSurvival() or Port.startMovement()
	returns false. No separate boot Script exists, so
	there is no race with EldoriaServer. The root module's start() (vendor init.luau:113) is
	NEVER called and the root module is never required: start() would boot
	LootBags (clears inventory on death), Consequences and every system with vendor defaults.
	Each system is booted from its own entry points; for the Inventory system:

	  require(shared.InventoryConfig)            -- defines the "Inventory" section (InventoryConfig.luau:39)
	  Config.override("Inventory", delta)        -- foundation/Config.luau:41
	  Registries.Items.register(def)             -- registries/init.luau:13, foundation/Registry.luau:29
	  Inventory.start()                          -- systems/Inventory.luau:939

	Vendor modules are required lazily inside Port.start(), never at module load. SurvivorCore
	creates its own SurvivorCoreRemotes folder and SurvivorCoreItemData value in ReplicatedStorage
	(shared/Remotes.luau:20, shared/ItemData.luau:26); the Studio-authored Eldoria Remotes folder
	is not touched. The eight inventory RemoteEvents Inventory.start() wires
	(Adapter.DISABLED_INVENTORY_REMOTES) are destroyed right after it. Runtime behaviour is
	UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local RangedWeapon = require(Eldoria:WaitForChild("RangedWeapon"))
local BowConfig = require(Eldoria:WaitForChild("BowConfig"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local AchievementDefs = require(Eldoria:WaitForChild("AchievementDefs"))
local QuestDefs = require(Eldoria:WaitForChild("QuestDefs"))
local RaceData = require(Eldoria:WaitForChild("RaceData"))
local SurvivalDefs = require(Eldoria:WaitForChild("SurvivalDefs"))
local GameMode = require(Eldoria:WaitForChild("GameMode"))
local GroundBagCore = require(Eldoria:WaitForChild("GroundBagCore"))
local GridInventory = require(Eldoria:WaitForChild("GridInventory"))
local GridOwner = require(Eldoria:WaitForChild("GridOwner"))
local InventoryGate = require(Eldoria:WaitForChild("InventoryGate"))
local InventoryGrants = require(Eldoria:WaitForChild("InventoryGrants"))
local InventoryProtocol = require(Eldoria:WaitForChild("InventoryProtocol"))
local ItemLedger = require(Eldoria:WaitForChild("ItemLedger"))
local EnemyAttackProfiles = require(Eldoria:WaitForChild("EnemyAttackProfiles"))
local EquipmentCore = require(Eldoria:WaitForChild("EquipmentCore"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local MovementModifiers = require(Eldoria:WaitForChild("MovementModifiers"))
local DodgeRules = require(Eldoria:WaitForChild("DodgeRules"))
local BlockRules = require(Eldoria:WaitForChild("BlockRules"))
local DirectionalMeleeConfig = require(Eldoria:WaitForChild("DirectionalMeleeConfig"))
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local ComboRules = require(Eldoria:WaitForChild("ComboRules"))
local HitReaction = require(Eldoria:WaitForChild("HitReaction"))
local FirstSuccessConfig = require(Eldoria:WaitForChild("FirstSuccessConfig"))

local Port = {}

local started = false
local Inventory = nil -- vendor systems/Inventory module table after start()
local capacity = 1
-- What the last load could not place: [player] = { overflow, quarantine }, written ONLY by the load path
-- (replaceBody). NOT owned items: a list of leftovers that is handed on once (Port.takeLoadOverflow). The entry
-- also says "a load has finished for this player".
local loadRests = {}
local store = nil -- LedgerStore (ADR 0027): the ONE place that holds carried, worn and stashed items
local bulk = nil -- its bulk half: a whole stash that arrives or leaves. Only here; the gate never sees it
local translator = nil -- LedgerGridOps, the one the gate uses
local equipmentCore = nil -- the EquipmentCore api that both the ledger rules and the EquipmentOwner use
-- Players who left. Their records never come back, whatever runs late. Weak keys: nobody is kept alive.
local forgotten = setmetatable({}, { __mode = "k" })
local gate = nil -- InventoryGate: reads the store as a grid and plans every change; installed in the vendor Inventory
local grants = nil -- InventoryGrants on the vendor Inventory + gate (all grid-aware grant logic)
-- ADR 0027 slice 4b-2 step 6: set only by Port.start({ weapons = ... }), nil = the option is off (production today).
-- mayLeave(piece): may this unit with attributes leave the player? Only when the unit hook of the gate takes its record.
local mayLeave = nil
local equipment = nil -- S2b-2b: EquipmentOwner built by Port.startEquipment (only the Port names gate/grants)
-- Movement 2b: the armor half of the single IncomingDamage hook (installed by Port.startMovement).
-- Identity until Port.startEquipment succeeds; reset to identity when it fails.
local function noArmor(_p, raw)
	return raw
end
local armorMitigation = noArmor
-- Combat 3: does the player wear a shield? Same life cycle as armorMitigation.
local function noShield(_p)
	return false
end
local wearsShield = noShield
local equipmentVisuals = nil -- S5b: EquipmentVisuals controller (display only), started after the owner

-- Display only: tells EldoriaRaceSystem, once per burst of changes, that the worn items changed (it dresses the human kit).
local wornAnnounced = {} -- [player] = true while the deferred event is pending
local function announceWorn(player)
	if wornAnnounced[player] then
		return
	end
	wornAnnounced[player] = true
	task.defer(function()
		wornAnnounced[player] = nil
		local changed = ServerStorage:FindFirstChild("EldoriaWornChanged")
		if changed then
			changed:Fire(player)
		end
	end)
end

local combatStarted = false
local Mobs = nil -- vendor systems/Mobs module table after startCombat()
local Combat = nil -- vendor systems/Combat module table after startCombat()
local directionalMelee = false -- Studio-only prototype (docs/DIRECTIONAL-MELEE.md), decided once in startCombat()
local directionalDeps = nil -- directionalCombat() while the prototype is on

local craftingStarted = false
local Crafting = nil -- vendor systems/Crafting module table after startCrafting()
local Recipes = nil -- vendor Recipes registry after startCrafting() (read for the craft pre-flight)

local harvestingStarted = false
local Harvesting = nil -- vendor systems/Harvesting module table after startHarvesting()

local progressionStarted = false
local Hooks = nil -- vendor foundation/Hooks after startProgression()
local EventBridge = nil -- vendor foundation/EventBridge after startProgression()

local inventorySync = nil -- Adapter.newInventorySync state after Port.onInventoryChanged()

local questsStarted = false

local survivalStarted = false
local survivalEnabled = false -- GameMode.rules(CURRENT).survival: Hunger/Thirst registered (hardcore only)
local SurvivalStats = nil -- vendor survival-stat system module table after startSurvival()
local survivalItems = {} -- Layer 5B: [itemId] = { hunger, thirst } validated by Adapter.toSurvivalItemDefs

local movementStarted = false
local movementSystem = nil -- vendor systems/Movement module table after startMovement()
local itemUse = nil -- HealingService (isUsing, cancel); installed by Port.setItemUse

-- #12 slice 1b: true only when the player's EldoriaLoadState attribute is exactly "Ready" (nil,
-- "Loading" and "Failed" are not loaded; LoadReadiness.isReady). Checked by every inventory MUTATOR
-- below (add, addBasket, addUpTo, remove, drainForDeath, craft, harvest, layout, dropStack, dropWorn; equip and
-- unequip through the EquipmentOwner isLoaded seam); refusals answer LoadReadiness.refusalCode
-- ("unavailable"). NOT checked by ready(player) (read paths: gridSnapshot, weaponAllowed, armor), by
-- Port.replace (the persistence apply path, runs while "Loading") or by Port.restoreDropped (puts
-- back what a loaded player's own drop removed).
function Port.isLoaded(player)
	return LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState"))
end

--[[
	Lifecycle of the item record (ADR 0027 slice 3b), owned by the Port and independent of the order in which the
	join and leave handlers of the server run:
	  * join is the ONLY creation. Port.replace calls it before it writes; it may run again. The vendor's own
	    per-player setup (capacity attributes) neither creates nor needs a record.
	  * Port.forget ends it for good, also for a player who never had a record.
	  * Without a record every read is empty and every write refuses.
]]
local function join(player)
	if store == nil or forgotten[player] or player.Parent == nil then
		return false
	end
	return store.record(player) ~= nil or store.restore(player, ItemLedger.new())
end

local function hasInventory(player)
	return loadRests[player] ~= nil and store ~= nil and store.record(player) ~= nil
end

-- Port functions that change items; the number is the position of the player.
local MUTATORS = {
	replace = 1,
	add = 1,
	addBasket = 1,
	addUpTo = 1,
	remove = 1,
	craft = 1,
	harvest = 2,
	drainForDeath = 1,
	layout = 1,
	dropStack = 1,
	dropWorn = 1,
	restoreDropped = 1,
	equip = 1,
	unequip = 1,
	detachWorn = 1,
	equipArrived = 1,
	stashDeposit = 1,
	stashWithdraw = 1,
	stashPay = 1,
	stashWorn = 1,
	stashImport = 1,
	stashClear = 1,
	commitAttributes = 1,
}

-- Studio only: after each of them the vendor slots must show what the ledger holds. A difference is a bug; it is
-- warned and repaired from the ledger.
local function watchParity()
	if not RunService:IsStudio() then
		return
	end
	local function compare(player, name)
		if store.record(player) == nil then
			return -- nothing to compare with: refused, or already gone
		end
		local shown, held = Adapter.projectSlots(Inventory.getSlots(player)), gate.totals(player)
		if Adapter.projectionEquals(shown, held) then
			return
		end
		local both = table.clone(shown)
		for itemId in pairs(held) do
			both[itemId] = true
		end
		for itemId in pairs(both) do
			if shown[itemId] ~= held[itemId] then
				warn(
					string.format(
						"[ledger-parity] player=%s item=%s ledger=%d projection=%d after=%s",
						tostring(player.UserId),
						itemId,
						held[itemId] or 0,
						shown[itemId] or 0,
						name
					)
				)
			end
		end
		Inventory.reproject(player)
	end
	for name, position in pairs(MUTATORS) do
		local body = Port[name]
		local function done(player, ...)
			local ok, err = pcall(compare, player, name)
			if not ok then
				warn("[ledger-parity] not compared after " .. name .. ": " .. tostring(err))
			end
			return ...
		end
		Port[name] = function(...)
			return done(select(position, ...), body(...))
		end
	end
end

-- Boots the vendored Inventory system only. Returns true when ready. options.idPrefix (tests): the start of every
-- instance id instead of a GUID, so ids repeat between runs.
-- options.weapons = { attributeRules, worse, open } (ADR 0027 slice 4b-2 step 6): weapon and shield units keep their
-- attributes on their ledger entries. attributeRules = one ledger rule per item id, worse(a, b) = which unit is removed
-- first, open(player, origin) = the unit hook of the gate. All three or none: anything else and nothing starts.
function Port.start(options)
	if started then
		return true
	end
	local root = ReplicatedStorage:WaitForChild("SurvivorCore", 10)
	if not root then
		warn("[Eldoria] SurvivorCore not mapped – SurvivorCore inventory not started.")
		return false
	end
	local ok, err = pcall(function()
		local weapons = if options ~= nil then options.weapons else nil
		if weapons ~= nil then
			assert(type(weapons) == "table", "options.weapons must be a table")
			assert(type(weapons.attributeRules) == "table", "options.weapons.attributeRules must be a table")
			assert(type(weapons.worse) == "function", "options.weapons.worse must be a function")
			assert(type(weapons.open) == "function", "options.weapons.open must be a function")
		end
		local Config = require(root.foundation.Config)
		require(root.shared.InventoryConfig)
		local Registries = require(root.registries)

		-- Layer 2: Tool defs carry the melee weapon fields; ranged types route to weaponKind "bow" (slice 2).
		local defs, rejected = Adapter.toItemDefs(ItemData.Items)
		for _, entry in ipairs(rejected) do
			warn(
				"[Eldoria] SurvivorCore cannot register item id "
					.. tostring(entry.itemId)
					.. ": "
					.. tostring(entry.reason)
			)
		end
		capacity = Adapter.slotCapacity(ItemData.Items)
		Config.override("Inventory", Adapter.inventoryConfig(capacity))
		for _, def in ipairs(defs) do
			Registries.Items.register(def)
		end

		-- ADR 0027: the item ledger, the gate on it, and the gate in the vendor BEFORE inventory.start(), so no
		-- vendor change ever runs without it. 10x6 cells, footprints from ItemData.Get.
		-- Instance ids: a GUID of this server plus a counter, so an id never comes back on another server.
		local prefix = if options ~= nil and options.idPrefix ~= nil
			then options.idPrefix
			else string.gsub(HttpService:GenerateGUID(false), "-", "") .. "-"
		assert(type(prefix) == "string" and #prefix <= 40, "bad instance id prefix")
		local function idSource(kind)
			local counter = 0
			return function()
				counter += 1
				return prefix .. kind .. counter
			end
		end
		local newId = idSource("")
		equipmentCore = EquipmentCore.create(nil)
		local rules = ItemLedger.makeRules({
			gridInventory = GridInventory,
			equipmentCore = equipmentCore,
			itemRules = require(script.Parent.ItemRules),
			defs = ItemData.Get,
			attributeRules = if weapons ~= nil then weapons.attributeRules else nil,
			containers = {
				carried = {
					width = InventoryGate.DEFAULT_WIDTH,
					height = InventoryGate.DEFAULT_HEIGHT,
					requirePlaced = true,
				},
				-- The hard limit. How much the chest of a player may hold is decided by the settlement rules.
				stash = { maxEntries = ItemLedger.STASH_MAX_ENTRIES },
			},
		})
		local newStore, newBulk = require(script.Parent.LedgerStore).new({
			ledger = ItemLedger,
			rules = rules,
			bulkRules = ItemLedger.makeStashRules(rules, ItemData.Get),
			newId = newId,
		})
		-- Its ids: stacks that exist only inside one batch, and new stash entries.
		local newTranslator =
			require(script.Parent.LedgerGridOps).new({ ledger = ItemLedger, newId = idSource("t") })
		local newGate = InventoryGate.new({
			gridOwner = GridOwner,
			gridInventory = GridInventory,
			defs = ItemData.Get,
			newId = newId,
			store = newStore,
			ops = newTranslator,
			warn = warn,
			width = InventoryGate.DEFAULT_WIDTH,
			height = InventoryGate.DEFAULT_HEIGHT,
			worse = if weapons ~= nil then weapons.worse else nil,
			instances = if weapons ~= nil then { open = weapons.open } else nil,
		})
		local registered = {}
		for _, def in ipairs(defs) do
			registered[def.id] = true
		end
		local inventory = require(root.systems.Inventory)
		inventory.setCapacityGate(newGate)
		inventory.start()
		assert(inventory.hasCapacityGate(), "SurvivorCore inventory runs without the grid gate")
		Inventory = inventory
		store = newStore
		bulk = newBulk
		translator = newTranslator
		gate = newGate
		mayLeave = nil
		if weapons ~= nil then
			local attributeRules = weapons.attributeRules
			mayLeave = function(piece)
				return attributeRules[piece.itemId] ~= nil and piece.quantity == 1
			end
		end
		grants = InventoryGrants.new({
			inventory = inventory,
			gate = newGate,
			itemKnown = function(itemId)
				return Adapter.isValidId(itemId) and registered[itemId] == true
			end,
			warn = warn,
			-- G3a: starter tools are never droppable (equipped or not; starter wins).
			isStarter = function(itemId)
				return table.find(Adapter.STARTER_TOOLS, itemId) ~= nil
			end,
			mayLeave = mayLeave,
		})

		-- Neutralise SurvivorCore's client -> server inventory remotes (done here, not in the vendor
		-- code; the adopted SurvivorCore is Eldoria's own and freely modifiable, and since adoption
		-- commit 405e866 only systems/Inventory.luau and systems/Crafting.luau were changed): Eldoria
		-- uses only the server API (add/remove/getQty/getSlots/clearAll), which needs no remotes.
		-- Destroying a RemoteEvent disconnects its OnServerEvent handlers; clients cannot fire it.
		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		for _, name in ipairs(Adapter.DISABLED_INVENTORY_REMOTES) do
			local remote = remotes and remotes:FindFirstChild(name)
			if remote then
				remote:Destroy()
			end
			assert(
				not (remotes and remotes:FindFirstChild(name)),
				"SurvivorCore inventory remote still present: " .. name
			)
		end
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore inventory failed to start: " .. tostring(err))
		return false
	end
	started = true
	watchParity()
	print("[Eldoria] SurvivorCore inventory online (Layer 1; saves are off until persistence v2).")
	return true
end

-- The mini tutorial (#443) as a pair of multipliers for this player against this mob: damage taken, damage dealt. 1 and 1
-- unless the mob carries the quest guard attribute and the player's own tutorial is on; both attributes are server-set.
local function tutorialFactors(player, mob)
	if typeof(player) ~= "Instance" or typeof(mob) ~= "Instance" then
		return 1, 1
	end
	return FirstSuccessConfig.tutorialFactors(
		player:GetAttribute(FirstSuccessConfig.TUTORIAL_ATTRIBUTE),
		mob:GetAttribute(FirstSuccessConfig.GUARD_OWNER_ATTRIBUTE)
	)
end

-- Roblox reads/writes behind the pure Mobs.damage wrapper (Adapter.wrapDamage / resolveHit).
local damageProbe = {
	playerUserId = function(source)
		if typeof(source) == "Instance" and source:IsA("Player") then
			return source.UserId
		end
		return nil
	end,
	damageMult = function(source)
		local character = source.Character
		return character and character:GetAttribute("DamageMult")
	end,
	isAlive = function(model)
		if typeof(model) ~= "Instance" then
			return false
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		return hum ~= nil and hum.Health > 0
	end,
	stamp = function(model, userId)
		model:SetAttribute("LastDamagerUserId", userId)
	end,
	defence = function(model)
		return typeof(model) == "Instance" and model:GetAttribute("Defence") or nil
	end,
	mitigate = EquipmentCore.mitigate, -- the armor formula of the players, default config
	-- Every hit of a player on a mob comes through here (melee, bow, throw), so the tutorial counts for all of them.
	factor = function(model, source)
		local _, dealt = tutorialFactors(source, model)
		return dealt
	end,
}

-- What the directional guard blocks with (BlockProvider.setDirectional): a worn shield alone decides, even a broken one;
-- without one the held one-handed sword, if it is a worn piece.
local function directionalGuard(player)
	local offhand = Port.wornOffhand(player)
	local shield = offhand and ItemData.Items[offhand.itemId]
	if shield and shield.canBlock == true then
		if wearsShield(player) then
			return "shield", offhand.slot .. ":" .. offhand.instanceId
		end
		return nil
	end
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local itemId = tool and tostring(tool:GetAttribute("_ItemId") or tool.Name)
	if not tool or not directionalDeps.isDirectional(itemId) then
		return nil
	end
	local identity = directionalDeps.identity(player, tool, itemId)
	if identity == nil then
		return nil
	end
	return "sword", identity
end

-- Where the blow comes from that is on its way to the player (BlockProvider.setDirectional): the attack direction of the
-- nearest enemy or player in front of him whose wind-up still runs, or nil. For the pose of the guard only. Attributes
-- outlive their blow, so only the time since the stamp counts.
local GUARD_SCAN_STUDS = 20
local function incomingAttack(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local origin, look = root.Position, root.CFrame.LookVector
	local now = workspace:GetServerTimeNow()
	local nearest, found = GUARD_SCAN_STUDS, nil
	local function consider(model, direction, stamp, windup)
		if
			not DirectionalMeleeRules.isDirection(direction)
			or type(stamp) ~= "number"
			or type(windup) ~= "number"
			or not (now >= stamp and now < stamp + windup)
		then
			return
		end
		local from = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
		local hum = model:FindFirstChildOfClass("Humanoid")
		if not from or not hum or hum.Health <= 0 then
			return
		end
		local offset = from.Position - origin
		if
			offset.Magnitude <= nearest
			and DirectionalMeleeRules.inFrontCone(look.X, look.Z, offset.X, offset.Z)
		then
			nearest, found = offset.Magnitude, direction
		end
	end
	for _, model in ipairs(Mobs.getActive()) do
		consider(
			model,
			model:GetAttribute("AttackDirection"),
			model:GetAttribute("AttackDirectionStamp"),
			model:GetAttribute("AttackWindup")
		)
	end
	for _, other in ipairs(Players:GetPlayers()) do
		local attacker = other ~= player and other.Character
		if attacker then
			local swing = DirectionalMeleeRules.unpack(attacker:GetAttribute("EldoriaDirSwing"))
			if swing then
				consider(attacker, swing.direction, swing.startTime, swing.windup)
			end
			local combo = ComboRules.unpack(attacker:GetAttribute(ComboRules.ATTRIBUTE))
			if combo and combo.step > 0 then
				consider(
					attacker,
					ComboRules.DIRECTIONS[combo.step],
					combo.stamp,
					ComboRules.windupOf(combo.step)
				)
			end
		end
	end
	return found
end

-- The only writer of EldoriaReaction (HitReaction), prototype only. `from` = the place of the attacker, may be nil.
local function publishReaction(model, kind, seconds, from)
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	local dirX, dirZ = 0, 0
	if root and from then
		dirX, dirZ = HitReaction.direction(from.X, from.Z, root.Position.X, root.Position.Z)
	end
	local current = model:GetAttribute(HitReaction.ATTRIBUTE)
	local text = HitReaction.following(current, kind, dirX, dirZ, workspace:GetServerTimeNow(), seconds)
	if text then
		model:SetAttribute(HitReaction.ATTRIBUTE, text)
	end
end

-- The Port's half of the directional melee prototype for Combat.start (options.directional).
local function directionalCombat()
	local HandTools = require(script.Parent.HandTools)
	return {
		rules = DirectionalMeleeRules,
		-- One-handed swords. The registry does not know the weaponType, so ItemData decides.
		isDirectional = function(itemId)
			return DirectionalMeleeRules.isOneHandedSword(ItemData.Items[itemId])
		end,
		-- The worn piece the held Tool stands for, or nil.
		identity = function(player, tool, itemId)
			for _, piece in ipairs(Port.wornPieces(player)) do
				if piece.itemId == itemId and HandTools.isWornTool(tool, { piece }) then
					return piece.slot .. ":" .. piece.instanceId
				end
			end
			return nil
		end,
		-- Shows the hit on an enemy. Holding and moving it is done already, by the push of EnemyBrain alone.
		mobHit = function(model, from, shoved)
			local kind, seconds = HitReaction.ofMob(shoved)
			publishReaction(model, kind, seconds, from)
		end,
		-- The three-hit combo. Movement starts after Combat; before that nobody can pay.
		combo = {
			rules = ComboRules,
			canPay = function(player)
				return movementSystem ~= nil and movementSystem.canSpend(player, ComboRules.ENERGY)
			end,
			pay = function(player)
				return movementSystem ~= nil and movementSystem.spend(player, ComboRules.ENERGY)
			end,
		},
	}
end

--[[
	Layer 2: boots SurvivorCore Mobs + Combat only (never Progression, LootBags, Movement, bows UI,
	carcasses or the vendor tool-equip system). Requires Port.start() to have succeeded (Combat requires Inventory,
	vendor systems/Combat.luau:32, and reads the Items registry filled there).

	  require(shared.MobsConfig / shared.CombatConfig)   -- define the "Mobs" / "Combat" sections
	  Mobs.damage wrapped (see below)                    -- Combat applyDamage resolves it per call
	  Mobs.start()                                       -- systems/Mobs.luau Mobs.start (scheduler)
	  Combat.start({ bow = ..., owns = ..., throw = ..., inFrontCone = ... })  -- systems/Combat.luau: CombatSwing and
	                                                        CombatResult; the bow and throw remotes only in Studio
	                                                        (BowConfig, SC-03), never in a live server; MeleeIntent
	                                                        and ComboIntent only with the prototype switch (directionalCombat)

	SurvivorCore has no damage hook (foundation/Hooks.luau:60), so the port replaces Mobs.damage on
	the shared module table with Adapter.wrapDamage (pure, idempotent; done in the port, the vendor
	Mobs/Combat files are Eldoria code since adoption (ADR-0017) and have been changed since, e.g.
	the IncomingDamage hook and the SC-03 bow boot option) that
	  1. applies the attacker's race DamageMult character attribute (Adapter.scaleDamage), then the enemy's
	     Defence attribute (EquipmentCore.mitigate), and
	  2. stamps LastDamagerUserId on the enemy BEFORE the Humanoid takes damage, so Eldoria's own
	     Died handler credits loot to the right player (Eldoria stays loot authority; there is
	     no XP or level system: Layer 3c Progression only translates events into counters).
	Runtime behaviour is UNVERIFIED in Studio.
]]
function Port.startCombat()
	if combatStarted then
		return true
	end
	if not started then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		require(root.shared.MobsConfig)
		require(root.shared.CombatConfig)
		local mobs = require(root.systems.Mobs)
		local combat = require(root.systems.Combat)

		-- Adapter.wrapDamage is idempotent (double-wrap guard): a retried startCombat after a
		-- partial failure cannot apply DamageMult twice.
		mobs.damage = Adapter.wrapDamage(mobs.damage, damageProbe)

		-- Bow ammo is spent by vendor Inventory.remove inside Combat; give it the profile load gate.
		require(root.systems.LoadGate).set(Port.isLoaded)

		mobs.start()
		-- SC-03 (docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md): the bow remotes exist only in
		-- Studio (docs/RANGED-ANIMATION.md section 9). Only a worn bow can be drawn, only a worn spear thrown.
		local bowEnabled = BowConfig.isEnabled(RunService:IsStudio())
		directionalMelee = DirectionalMeleeConfig.isEnabled(
			RunService:IsStudio(),
			ServerStorage:GetAttribute("EldoriaDirectionalMelee")
		)
		if directionalMelee then
			-- Duels need PvP. This also opens it for every other weapon while the prototype is on.
			require(root.foundation.Config).override("Combat", { FriendlyFire = true })
			directionalDeps = directionalCombat()
		end
		combat.start({
			bow = bowEnabled,
			owns = function(player, itemId)
				return Port.isWorn(player, itemId)
			end,
			throw = bowEnabled, -- thrown spears share the release gate of the bow
			directional = directionalDeps,
			-- Every melee weapon hits only in front, also in live servers and with the prototype off.
			inFrontCone = DirectionalMeleeRules.inFrontCone,
		})
		if bowEnabled and RunService:IsStudio() then
			-- The ammunition last taken from the Studio-only weapon picker, the only writer of the attribute.
			combat.setAmmoResolver(function(player, itemId)
				local item = ItemData.Items[itemId]
				local attribute = item and RangedWeapon.AMMO_ATTRIBUTES[item.weaponType]
				local chosen = if attribute then player:GetAttribute(attribute) else nil
				return RangedWeapon.ammoOf(ItemData.Items, item, chosen)
			end)
		end
		local combatRemotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		for _, name in ipairs({ "BowDraw", "BowRelease", "BowState", "BowShot", "SpearThrow", "SpearShot" }) do
			local present = combatRemotes ~= nil and combatRemotes:FindFirstChild(name) ~= nil
			assert(
				present == bowEnabled,
				"SurvivorCore ranged remote does not match the bow switch (SC-03): " .. name
			)
		end
		for _, name in ipairs({ "MeleeIntent", "ComboIntent" }) do
			assert(
				(combatRemotes ~= nil and combatRemotes:FindFirstChild(name) ~= nil) == directionalMelee,
				"SurvivorCore " .. name .. " remote does not match the directional melee switch"
			)
		end

		-- RigStyle "Parts", "Body" and "Clips" creatures animate on the client; tell clients when an attack starts. Every enemy
		-- has a wind-up (EnemyAttackProfiles), so the stamp is set at wind-up start ('mob:windup') and
		-- the client swing is not restarted at impact. The module-level Hooks upvalue is still nil
		-- here (assigned in startProgression), so require it locally.
		local hooks = require(root.foundation.Hooks)
		hooks.on("mob:windup", function(ctx)
			local instance = type(ctx) == "table" and ctx.instance
			if typeof(instance) == "Instance" and instance:IsA("Model") then
				if
					instance:GetAttribute("RigStyle") == "Parts"
					or instance:GetAttribute("RigStyle") == "Body"
					or instance:GetAttribute("RigStyle") == "Clips"
				then
					instance:SetAttribute("AttackStamp", workspace:GetServerTimeNow())
				end
			end
		end)
		Mobs = mobs
		Combat = combat
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore combat failed to start: " .. tostring(err))
		return false
	end
	combatStarted = true
	print("[Eldoria] SurvivorCore combat online (Layer 2: Mobs + Combat; bow only in Studio).")
	return true
end

-- Installs the per-instance melee damage resolver fn(player, tool, def, itemId) -> number? in vendor Combat
-- (nil or junk keeps the definition damage). Returns false before Port.startCombat succeeded.
function Port.setWeaponResolver(fn)
	if not combatStarted or Combat == nil or type(fn) ~= "function" then
		return false
	end
	Combat.setWeaponResolver(fn)
	return true
end

-- Installs the mind of the enemies: create(mobs, directional) -> brain (EnemyHost.new, ADR 0026); directional = the
-- Studio-only directional melee is on. Before the first adoptEnemy.
-- Returns false before Port.startCombat succeeded.
function Port.setEnemyMind(create)
	if not combatStarted or Mobs == nil or type(create) ~= "function" then
		return false
	end
	Mobs.setBrain(create(Mobs, directionalMelee))
	return true
end

-- Installs the inventory half of a thrown spear, { rules, prepare, commit } (vendor Combat.setThrowProvider). Without it
-- every throw is refused. Returns false before Port.startCombat succeeded.
function Port.setThrowProvider(provider)
	if not combatStarted or Combat == nil or type(provider) ~= "table" then
		return false
	end
	Combat.setThrowProvider(provider)
	return true
end

-- Which of `candidates` ({ player, position }) see something that goes from path[1] to path[#path]: the vendor
-- ShotBroadcast rule of visible arrows, also used by the Studio-only spell cast preview. Needs no started system.
function Port.shotRecipients(candidates, path, shooter)
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return {}
	end
	local ShotBroadcast = require(root.systems.ShotBroadcast)
	return ShotBroadcast.recipients(candidates, path, ShotBroadcast.DEFAULT_RADIUS, shooter)
end

-- The gate's add order for a basket (larger footprint first), for deliveries that add one id at a time.
function Port.addOrder(basket)
	return gate.addOrder(basket)
end

--[[
	Weapon records (WeaponInstances store, set by EldoriaServer): the one place that tells it where units come
	from and go to. Without a store every call below just runs the inventory step.
]]
local weaponRecords = nil

function Port.setWeaponRecords(records)
	weaponRecords = records
end

-- A grant from a world source (chest, pickup, enemy loot, craft, quest): its weapons are rolled new.
function Port.newFind(player, grant)
	if weaponRecords == nil then
		return grant()
	end
	return weaponRecords.found(player, grant)
end

-- Port.remove towards the extraction stash of a run: the records go along.
function Port.stashRemove(player, itemId, count)
	local function remove()
		return Port.remove(player, itemId, count)
	end
	if weaponRecords == nil then
		return remove()
	end
	return weaponRecords.stashRemoval(player, itemId, remove)
end

-- `grant` takes up to `count` units out of that stash: the stashed records come back with them.
function Port.stashGrant(player, itemId, count, grant)
	if weaponRecords == nil then
		return grant()
	end
	return weaponRecords.stashGrant(player, itemId, count, grant)
end

function Port.unstash(player, itemId, count)
	if weaponRecords then
		weaponRecords.unstash(player, itemId, count)
	end
end

function Port.exportWeapons(player)
	return weaponRecords and weaponRecords.exportStash(player)
end

function Port.importWeapons(player, weapons)
	if weaponRecords then
		weaponRecords.importStash(player, weapons)
	end
end

function Port.clearWeapons(player)
	if weaponRecords then
		weaponRecords.clearStash(player)
	end
end

-- One successful block: the record of the worn shield wears (nothing without a record).
local function wearShield(player)
	local piece = weaponRecords and Port.wornOffhand(player)
	if piece then
		weaponRecords.wearBlock(player, piece.itemId, piece.instanceId)
	end
end

-- Every landed hit of the vendor Combat (its "combat:hit" hook).
function Port.onCombatHit(fn)
	if not combatStarted or type(fn) ~= "function" then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	require(root.foundation.Hooks).on("combat:hit", fn)
	return true
end

-- Knockback of an enemy (vendor Mobs.push); nothing happens for anything else or before Port.startCombat succeeded.
-- True only when the enemy really was pushed. force = true: also within its immunity after the last push.
function Port.pushEnemy(model, from, studs, force)
	if combatStarted and Mobs ~= nil then
		return Mobs.push(model, from, studs, force) == true
	end
	return false
end

--[[
	Layer 3a: SurvivorCore Crafting is the crafting authority. Requires Port.start() (Crafting
	consumes and produces through the Inventory system). Recipes come from ItemData.Recipes via
	Adapter.toRecipeDefs (strict: any rejected recipe fails the boot) and are registered with
	Registries.Recipes.register.

	The vendor module's own start entry point is NEVER called: it would create the client-fireable
	recipe remote (with a channelled craft) and publish a recipe value into ReplicatedStorage.
	Eldoria keeps its CraftRequest remote; EldoriaServer routes it to Port.craft, which uses the
	instant vendor craft (server-authoritative consume -> produce with refund on failure).
	After boot the port asserts that neither of those two client-visible objects exists.
]]
function Port.startCrafting()
	if craftingStarted then
		return true
	end
	if not started then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local Registries = require(root.registries)
		local crafting = require(root.systems.Crafting)

		local defs, rejected = Adapter.toRecipeDefs(ItemData.Recipes, ItemData.Items)
		if #rejected > 0 then
			for _, entry in ipairs(rejected) do
				warn(
					"[Eldoria] SurvivorCore cannot register recipe "
						.. tostring(entry.itemId)
						.. ": "
						.. entry.reason
				)
			end
			error("recipes rejected: " .. #rejected)
		end
		for _, def in ipairs(defs) do
			Registries.Recipes.register(def)
		end

		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		assert(
			not (remotes and remotes:FindFirstChild("CraftRecipe")),
			"SurvivorCore craft remote must not exist"
		)
		assert(
			not ReplicatedStorage:FindFirstChild("SurvivorCoreRecipeData"),
			"SurvivorCore recipe data must not be published"
		)
		Crafting = crafting
		Recipes = Registries.Recipes
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore crafting failed to start: " .. tostring(err))
		return false
	end
	craftingStarted = true
	print("[Eldoria] SurvivorCore crafting online (Layer 3a: instant hand crafting, no vendor remote).")
	return true
end

-- Crafts recipeId for the player. Returns true, or false plus a reason: "workbench" (plus the needed level;
-- checked before the ingredients, nothing is consumed), "unknown", "ingredients",
-- "station" (from canCraft), "full" (G2b-2b-1: the output would not fit the grid even after the
-- ingredients are taken out; checked BEFORE the vendor craft, so nothing is consumed) or "failed"
-- (craft refused after both checks passed). InventoryGrants.craft runs the pre-flight
-- (Inventory.canAccept with alsoRemoving) and the grid invariant check around the vendor call.
-- Grant gate (K2a): after a finished run nothing new reaches the inventory until the teleport. Every
-- grant path of this port asks it and refuses like an unavailable inventory, so the source keeps its
-- content. An unanswerable gate counts as closed.
local grantGate = nil

function Port.setGrantGate(fn)
	grantGate = fn
end

function Port.grantsClosed(player)
	if grantGate == nil then
		return false
	end
	local ok, open = pcall(grantGate, player)
	return not (ok and open == true)
end

-- Workbench gate (#2): fn(player) -> the settlement workbench level of this player. EldoriaSettlement sets it; a place
-- without a settlement never does. Unknown (no source, a raise, no number) refuses every recipe with a workbenchLevel.
local workbenchLevelOf = nil

function Port.setWorkbenchLevel(fn)
	workbenchLevelOf = fn
end

local function workbenchLevel(player)
	if workbenchLevelOf == nil then
		return nil
	end
	local ok, level = pcall(workbenchLevelOf, player)
	return if ok then level else nil
end

function Port.craft(player, recipeId)
	if not craftingStarted then
		return false, "unknown"
	end
	if Port.grantsClosed(player) then
		return false, "unavailable"
	end
	if not Port.isLoaded(player) then
		return false, LoadReadiness.refusalCode
	end
	local recipe = ItemData.Recipes[recipeId]
	if recipe ~= nil and not Adapter.workbenchAllows(recipe, workbenchLevel(player)) then
		return false, "workbench", recipe.workbenchLevel
	end
	local can, reason = Crafting.canCraft(player, recipeId)
	if not can then
		return false, reason or "unknown"
	end
	local ok, code = Port.newFind(player, function()
		return grants.craft(player, Recipes.get(recipeId), function()
			return Crafting.craft(player, recipeId)
		end)
	end)
	if ok then
		return true
	end
	if code == "full" then
		return false, "full"
	end
	return false, "failed"
end

--[[
	Layer 3b: SurvivorCore Harvesting is the harvest authority for Eldoria's ResourceNode models.
	Requires Port.start() (Harvesting grants through the Inventory system). Only
	root.shared.HarvestingConfig and root.systems.Harvesting are required: never the vendor
	components folder, the Gatherable component or the root module (those would bind a second
	ProximityPrompt via the component scan).
	Harvesting.start() only creates the HarvestResult remote, wires the client-fireable swing
	remote and clears per-player state; the port destroys that swing remote right after, so only Eldoria's
	own prompt can trigger a harvest (Port.harvest, mode "prompt"). Runtime behaviour is UNVERIFIED.
]]
function Port.startHarvesting()
	if harvestingStarted then
		return true
	end
	if not started then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local Config = require(root.foundation.Config)
		require(root.shared.HarvestingConfig)
		Config.override("Harvesting", Adapter.HARVESTING_CONFIG)
		local harvesting = require(root.systems.Harvesting)
		harvesting.start()

		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		local swing = remotes and remotes:FindFirstChild("HarvestSwing")
		if swing then
			swing:Destroy()
		end
		assert(
			not (remotes and remotes:FindFirstChild("HarvestSwing")),
			"SurvivorCore harvest swing remote still present"
		)
		Harvesting = harvesting
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore harvesting failed to start: " .. tostring(err))
		return false
	end
	harvestingStarted = true
	print("[Eldoria] SurvivorCore harvesting online (Layer 3b: prompt only, no swing remote).")
	return true
end

--[[
	Layer 3c: SurvivorCore Progression + Achievements (counters -> threshold -> unlock once).
	Requires all earlier layers (kills come from Mobs mob:died, crafts from Crafting craft:end,
	gathers from Harvesting gather:hit; item:use is emitted by Port.itemUsed). Order matters:
	  1. Config.override("Achievements", { Toasts = false })  -- no vendor Notify toast
	  2. Registries.Achievements.register(def)  -- Achievements.start snapshots the registry
	     (vendor systems/Achievements.luau:140); defs come from AchievementDefs.Defs via the
	     strict Adapter.toAchievementDefs, any rejected def fails the boot
	  3. Hooks.on("achievement:unlocked") -> onUnlocked(player, def) (Eldoria's own notify)
	  4. Progression.start()   -- the EventBridge -> (kind, target, amount) translation
	  5. Achievements.start()  -- only subscribes to Progression (vendor Achievements.luau:157)
	Achievements.start eagerly creates SurvivorCoreRemotes.Notify; it is never fired (Toasts off)
	and is destroyed and asserted absent, so no client-fireable remote is left behind. The
	achievement-definition StringValue the vendor publishes is read-only. State is the
	session-only "AchievementState" player attribute (saves are off until #12). There is no XP
	or level system. Runtime behaviour is UNVERIFIED in Studio.
]]
function Port.startProgression(onUnlocked)
	if progressionStarted then
		return true
	end
	if not (started and combatStarted and craftingStarted and harvestingStarted) then
		return false
	end
	if type(onUnlocked) ~= "function" then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local Config = require(root.foundation.Config)
		require(root.shared.AchievementsConfig)
		Config.override("Achievements", Adapter.ACHIEVEMENTS_CONFIG)

		local Registries = require(root.registries)
		local vocab = Adapter.counterVocabulary(ItemData.Items, ItemData.Recipes, Adapter.ENEMY_TEMPLATES)
		local defs, rejected = Adapter.toAchievementDefs(AchievementDefs.Defs, vocab)
		if #rejected > 0 then
			for _, entry in ipairs(rejected) do
				warn(
					"[Eldoria] SurvivorCore cannot register achievement "
						.. tostring(entry.itemId)
						.. ": "
						.. entry.reason
				)
			end
			error("achievements rejected: " .. #rejected)
		end
		for _, def in ipairs(defs) do
			Registries.Achievements.register(def)
		end

		local hooks = require(root.foundation.Hooks)
		local bridge = require(root.foundation.EventBridge)
		hooks.on("achievement:unlocked", function(ctx)
			onUnlocked(ctx.player, ctx.def)
		end)

		local progression = require(root.systems.Progression)
		local achievements = require(root.systems.Achievements)
		-- build:stage (Port.buildStage) -> ("build", "Campfire", 1) -> builds_total / builds_Campfire.
		progression.map("build:stage", function(_player, data)
			local target = Adapter.buildTarget(data.stage)
			if target == nil then
				return nil
			end
			return "build", target, 1
		end)
		-- site:enemy (Port.siteEnemyDefeated) -> ("clear", "torfestung", 1) -> clears_total / clears_torfestung.
		progression.map("site:enemy", function(_player, data)
			local target = Adapter.clearTarget(data.site, data.template)
			if target == nil then
				return nil
			end
			return "clear", target, 1
		end)
		progression.start()
		achievements.start()

		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		local toast = remotes and remotes:FindFirstChild("Notify")
		if toast then
			toast:Destroy()
		end
		assert(not (remotes and remotes:FindFirstChild("Notify")), "SurvivorCore Notify remote still present")
		Hooks = hooks
		EventBridge = bridge
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore progression failed to start: " .. tostring(err))
		return false
	end
	progressionStarted = true
	print("[Eldoria] SurvivorCore progression online (Layer 3c: achievements, session-only, no XP).")
	return true
end

-- Emits item:use (Hooks + EventBridge, same shape as vendor systems/Inventory.luau:339-340) so
-- Progression counts uses_total / uses_<itemId>. Call ONLY after Eldoria removed the item.
function Port.itemUsed(player, itemId)
	if not progressionStarted then
		return
	end
	Hooks.run("item:use", { player = player, itemId = itemId })
	EventBridge.fire("item:use", player, { itemId = itemId })
end

-- Emits build:stage (Hooks + EventBridge, same shape as Port.itemUsed) so Progression counts builds_total /
-- builds_Campfire. STATE BASED, no once-only flag: call it whenever the player's hideout stage is known to be
-- campfire or higher; every call is one event and quests clamp the progress. Stages below campfire emit nothing.
function Port.buildStage(player, stage)
	if not progressionStarted or Adapter.buildTarget(stage) == nil then
		return
	end
	Hooks.run("build:stage", { player = player, stage = stage })
	EventBridge.fire("build:stage", player, { stage = stage })
end

-- Emits site:enemy (Hooks + EventBridge, same shape as Port.buildStage) so Progression counts clears_total /
-- clears_<site>. Call once per enemy death with the killer, the GuardSite of its camp and its template. A pair
-- that Adapter.clearTarget does not list emits nothing. mob:died still counts the kill itself, exactly once.
function Port.siteEnemyDefeated(player, site, template)
	if not progressionStarted or Adapter.clearTarget(site, template) == nil then
		return
	end
	Hooks.run("site:enemy", { player = player, site = site, template = template })
	EventBridge.fire("site:enemy", player, { site = site, template = template })
end

-- Hideout stage source (EldoriaSettlement sets it; a place without a settlement never does, so nothing emits
-- there): fn(player) -> stage string. Read when a quest with a build objective starts (startQuests).
local buildStageOf = nil

function Port.setBuildStage(fn)
	buildStageOf = fn
end

-- Prepares an Eldoria ResourceNode for vendor Harvesting: stamps the vendor attributes and adds the
-- "Gatherable" tag (Harvesting.luau:197). Returns true, or false plus a reason (node is skipped).
function Port.adoptNode(node)
	if not harvestingStarted then
		return false, "harvesting not started"
	end
	local attrs, reason = Adapter.gatherAttributes({
		ItemType = node:GetAttribute("ItemType"),
		YieldAmount = node:GetAttribute("YieldAmount"),
	}, ItemData.Get)
	if not attrs then
		return false, reason
	end
	for name, value in pairs(attrs) do
		node:SetAttribute(name, value)
	end
	CollectionService:AddTag(node, "Gatherable")
	return true
end

-- Sets the per-interaction yield on an adopted node (read by vendor Harvesting.readNode).
function Port.setYield(node, amount)
	node:SetAttribute("_YieldMin", amount)
	node:SetAttribute("_YieldMax", amount)
end

-- One prompt-mode harvest through vendor Harvesting.tryHarvest. Returns hit, granted: hit is true
-- when a hit landed, granted is the measured inventory change of the node's item. G2b-2b-1: when the
-- node's yield (_YieldMax, the worst case) does not fit the grid, returns false, 0, "full" WITHOUT
-- calling the vendor (no hit, no cooldown, the node keeps its HP; the vendor itself would also refuse
-- the hit on a failed Inventory.add, Harvesting.tryHarvest).
function Port.harvest(node, player)
	if not harvestingStarted then
		return false, 0
	end
	if Port.grantsClosed(player) then
		return false, 0, "unavailable"
	end
	if not Port.isLoaded(player) then
		return false, 0, LoadReadiness.refusalCode
	end
	local itemId = node:GetAttribute("_ItemId")
	local fits, code = grants.harvestCheck(player, itemId, node:GetAttribute("_YieldMax"))
	if not fits then
		return false, 0, code
	end
	local before = gate.totals(player)[itemId] or 0
	local hit = Harvesting.tryHarvest(node, player, "prompt")
	local granted = (gate.totals(player)[itemId] or 0) - before
	if not hit and granted ~= 0 then
		warn(
			"[Eldoria] SurvivorCore harvest returned false but changed "
				.. tostring(itemId)
				.. " for "
				.. player.Name
		)
	end
	if hit then
		Port.announceHarvest(node, player)
	end
	return hit, granted
end

-- Harvest animation cue (presentation only, docs/ANIMATION-PIPELINE). Server-only switch: the ServerStorage attribute
-- "EldoriaHarvestAnims" (default off). The ONE owner of the two character attributes (names mirrored in
-- shared/Eldoria/AnimationRegistry, guarded by a test): first the item type of the node, then the counter, so a client
-- that sees the counter change already finds the item type. Called only for an accepted hit; nothing is set when off.
local HARVEST_ANIMS_SWITCH = "EldoriaHarvestAnims"
local HARVEST_TYPE_ATTRIBUTE = "EldoriaHarvestType"
local HARVEST_SEQ_ATTRIBUTE = "EldoriaHarvestSeq"
local HARVEST_SEQ_WRAP = 1000000

function Port.announceHarvest(node, player)
	if ServerStorage:GetAttribute(HARVEST_ANIMS_SWITCH) ~= true then
		return false
	end
	local character = player.Character
	if character == nil then
		return false
	end
	local itemType = node:GetAttribute("_Resource") or node:GetAttribute("_ItemId")
	if type(itemType) ~= "string" then
		itemType = ""
	end
	local current = character:GetAttribute(HARVEST_SEQ_ATTRIBUTE)
	local nextSeq = if type(current) == "number"
			and current == current
			and current >= 1
			and current < HARVEST_SEQ_WRAP
		then current + 1
		else 1
	character:SetAttribute(HARVEST_TYPE_ATTRIBUTE, itemType)
	character:SetAttribute(HARVEST_SEQ_ATTRIBUTE, nextSeq)
	return true
end

-- Hands an Eldoria enemy to SurvivorCore Mobs. The model must already be parented to Workspace
-- (spawn position is read from it). Attributes are set first so resolveMob (Mobs.luau:59) sees
-- them. Returns true when adopted; the caller must then leave the enemy to SurvivorCore's AI.
-- post (optional): the camp post of the enemy, { group, x, y, z, radius, ... } (RealmEnemies.roster, EnemyHost).
function Port.adoptEnemy(model, config, post)
	if not combatStarted then
		return false
	end
	local profile = EnemyAttackProfiles.Get(config.Template or config.Name)
	for name, value in pairs(Adapter.mobAttributes(config, profile)) do
		model:SetAttribute(name, value)
	end
	-- Values of the camp marker (validated by RealmPlan.mobOverrides) win over those of the enemy kind.
	for name, value in pairs(config.MobOverrides or {}) do
		model:SetAttribute(name, value)
	end
	local ok, state = pcall(Mobs.adopt, model, {
		template = config.Template or config.Name,
		boss = if config.Boss then config.Name else nil,
		sight = (config.MobOverrides and config.MobOverrides.AggroRange) or config.AggroRange, -- the brain reads no attribute
		walkSpeed = config.WalkSpeed,
		group = if post then post.group else nil,
		post = post,
	})
	if not ok then
		warn("[Eldoria] SurvivorCore could not adopt " .. model.Name .. ": " .. tostring(state))
		return false
	end
	return state ~= nil
end

local function isStarterTool(itemId)
	return table.find(Adapter.STARTER_TOOLS, itemId) ~= nil
end

-- { [itemId] = carried units }, from the item ledger. Empty without a record.
function Port.projection(player)
	return if gate == nil then {} else gate.totals(player)
end

-- Everything the player owns on the body: the projection plus the worn pieces.
function Port.owned(player)
	local counts = Port.projection(player)
	for _, piece in ipairs(Port.wornPieces(player)) do
		counts[piece.itemId] = (counts[piece.itemId] or 0) + 1
	end
	return counts
end

function Port.ownedCount(player, itemId)
	return Port.owned(player)[itemId] or 0
end

-- Eldoria itemId -> stack ids of the live grid (gate.view order); empty without an inventory. For the weapon records.
function Port.stackIds(player)
	local out = {}
	if gate == nil or not hasInventory(player) then
		return out
	end
	for _, stack in ipairs(gate.view(player).stacks) do
		out[stack.itemId] = out[stack.itemId] or {}
		table.insert(out[stack.itemId], stack.instanceId)
	end
	return out
end

--[[
	Layer 4A: central inventory sync. SurvivorCore systems that mutate an inventory by themselves
	(quest rewards next, later loot bags / trade) must reach Eldoria's client inventory view.
	The seam is the vendor Hooks-only event "inventory:changed" ({ player, kind, itemId?, ... },
	vendor systems/Inventory.luau fireChanged -> Hooks.run, which task.spawns each listener;
	foundation/Hooks.luau Hooks.on). Exactly one listener is registered here; it only marks the
	player dirty, and one task.defer flush per player (Adapter.newInventorySync) pushes the
	projection through callback(player, projection). A flush is skipped when the port holds no
	inventory for the player (no load yet / left the game) or when the projection equals the last
	pushed one (Port.notePushed, called by Eldoria's syncInventory). Changes during Port.replace
	are ignored; Port.replace callers keep their explicit sync. Returns false (the caller halts
	with error()) when Port.start() has not run, callback is not a function, a listener is already
	registered, or registration fails. Runtime behaviour is UNVERIFIED in Studio.
]]
function Port.onInventoryChanged(callback)
	if inventorySync ~= nil or not started or type(callback) ~= "function" then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local hooks = require(root.foundation.Hooks)
		local sync = Adapter.newInventorySync({
			defer = function(fn)
				task.defer(fn)
			end,
			project = function(player)
				if not hasInventory(player) or player.Parent == nil then
					return nil
				end
				return Port.projection(player)
			end,
			push = callback,
		})
		local unsubscribe = hooks.on("inventory:changed", function(ctx)
			local player = type(ctx) == "table" and ctx.player
			if typeof(player) == "Instance" and player:IsA("Player") then
				sync.changed(player)
			end
		end)
		assert(type(unsubscribe) == "function", "Hooks.on returned no unsubscribe function")
		inventorySync = sync
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore inventory sync failed to register: " .. tostring(err))
		return false
	end
	print("[Eldoria] SurvivorCore inventory sync online (Layer 4A: inventory:changed, deferred).")
	return true
end

-- Records the projection Eldoria just pushed to the client, so the deferred flush skips it.
function Port.notePushed(player, projection)
	if inventorySync then
		inventorySync.pushed(player, projection)
	end
end

--[[
	Layer 4B: SurvivorCore Quests (auto-start quests, progress from the Progression stream).
	Requires Layer 3c (Port.startProgression: Progression is started and Hooks is loaded) and the
	Layer 4A sync (Port.onInventoryChanged), because the rewards Eldoria grants here reach the
	client only through that sync. Order matters:
	  1. require(shared.QuestsConfig) defines the "Quests" section (foundation/Config.luau:42
	     asserts a section exists before override), then Config.override("Quests",
	     Adapter.QUESTS_CONFIG) turns the vendor Notify toast off.
	  2. Strict Adapter.toQuestDefs(QuestDefs.Defs, ...): any rejected def fails the boot; the
	     vendor defs carry EMPTY rewards, autoStart = true, turnIn = false and no requires, and are
	     registered with Registries.Quests.register BEFORE start (Quests.start snapshots them).
	  3. The vendor quest-completed hook: Eldoria pays the validated rewards through Port.add, at
	     most once per (UserId, quest id) via Adapter.payQuestReward and one reward guard that is
	     never cleared, then reports through onRewarded(player, questId, payout).
	     Port.add is all or nothing (G2b-2b-1): a reward entry that does not fit the grid is refused
	     whole, reported in payout.missing and never re-granted; nothing is kept by the port.
	     EldoriaServer spills payout.missing into a 'spill' ground bag (G2b-2b-3, implemented).
	  4. Quests.start() (vendor systems/Quests.luau:302). It creates the remotes in
	     Adapter.DISABLED_QUEST_REMOTES; every one is destroyed and asserted absent right after.
	The vendor quest-giver component and the components folder are never loaded (there are no
	quest NPCs). The port re-emits no quest event. Quest state is the session-only "QuestLog"
	player attribute (saves are off until #12; a rejoin on another server re-pays). The vendor
	also publishes the read-only SurvivorCoreQuestData StringValue. Runtime behaviour is
	UNVERIFIED in Studio.
]]
function Port.startQuests(onRewarded)
	if questsStarted then
		return true
	end
	if not (progressionStarted and inventorySync ~= nil) then
		return false
	end
	if type(onRewarded) ~= "function" then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local Config = require(root.foundation.Config)
		require(root.shared.QuestsConfig)
		Config.override("Quests", Adapter.QUESTS_CONFIG)

		local Registries = require(root.registries)
		local defs, rejected, rewards =
			Adapter.toQuestDefs(QuestDefs.Defs, ItemData.Items, ItemData.Recipes, Adapter.ENEMY_TEMPLATES)
		if #rejected > 0 then
			for _, entry in ipairs(rejected) do
				warn(
					"[Eldoria] SurvivorCore cannot register quest "
						.. tostring(entry.itemId)
						.. ": "
						.. entry.reason
				)
			end
			error("quests rejected: " .. #rejected)
		end
		for _, def in ipairs(defs) do
			Registries.Quests.register(def)
		end

		local guard = Adapter.newQuestRewardGuard()
		Hooks.on("quest:completed", function(ctx)
			local player = type(ctx) == "table" and ctx.player
			if not (typeof(player) == "Instance" and player:IsA("Player")) then
				return
			end
			local questId = ctx.questId
			local payout = Adapter.payQuestReward(
				guard,
				player.UserId,
				questId,
				rewards,
				function(itemId, count)
					if not hasInventory(player) or player.Parent == nil then
						return 0
					end
					local placed = Port.newFind(player, function()
						return Port.add(player, itemId, count)
					end)
					return placed and count or 0
				end
			)
			onRewarded(player, questId, payout)
		end)

		-- A build objective is state based: when such a quest starts (Quests.accept sets it active before it
		-- emits quest:started), ask the settlement for the stage the player may already have.
		Hooks.on("quest:started", function(ctx)
			local player = type(ctx) == "table" and ctx.player
			if not (typeof(player) == "Instance" and player:IsA("Player")) or buildStageOf == nil then
				return
			end
			local wanted = false
			for _, objective in ipairs(type(ctx.def) == "table" and ctx.def.objectives or {}) do
				wanted = wanted or objective.type == "build"
			end
			if not wanted then
				return
			end
			local read, stage = pcall(buildStageOf, player)
			if read then
				Port.buildStage(player, stage)
			end
		end)

		local quests = require(root.systems.Quests)
		quests.start()

		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		for _, name in ipairs(Adapter.DISABLED_QUEST_REMOTES) do
			local remote = remotes and remotes:FindFirstChild(name)
			if remote then
				remote:Destroy()
			end
			assert(
				not (remotes and remotes:FindFirstChild(name)),
				"SurvivorCore quest remote still present: " .. name
			)
		end
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore quests failed to start: " .. tostring(err))
		return false
	end
	questsStarted = true
	print("[Eldoria] SurvivorCore quests online (Layer 4B: auto-start, Eldoria-paid rewards, session-only).")
	return true
end

local function isClientRemote(instance)
	return instance:IsA("RemoteEvent")
		or instance:IsA("RemoteFunction")
		or instance:IsA("UnreliableRemoteEvent")
end

--[[
	MODE GATE (ADR 0020): Hunger/Thirst are registered only when GameMode.rules(GameMode.CURRENT).survival
	is true (hardcore mode). In normal mode they are validated but not registered; Energy is always
	registered (Port.startMovement needs it), and survivalItem/restoreSurvival return nil/false.
	Layer 5A: survival stats, Hunger and Thirst ONLY (owner decision "start gently": they drop
	slowly, never kill, and only slow the hub health regeneration in EldoriaRegen.server.luau).
	Requires every earlier layer (Port.startQuests). The vendor survival-stat system
	(vendor systems/SurvivalStats.luau, already required and inert since Inventory loads it) ticks each
	registered stat by its signed ratePerSecond and clamps to 0..max (vendor
	systems/SurvivalStats.luau start/Heartbeat); it stores each stat as a player attribute named
	after the stat. Order:
	  1. Strict Adapter.toSurvivalStatDefs(Adapter.SURVIVAL_STATS): any rejection fails the boot.
	     Layer 5B: strict Adapter.toSurvivalItemDefs(SurvivalDefs.Defs, ItemData.Items) likewise.
	  2. Assert the Stats registry is empty and no "SurvivalStats" section exists, i.e. the vendor
	     seven-stat roster was never loaded. Config.defineSection("SurvivalStats", {}) then
	     Config.override("SurvivalStats", section) sets the slow drain (StatConfig.resolve layer 2).
	  3. Register the two Stats registry defs (start = max = 100, negative rate) plus, since Layer 6,
	     the Energy def from the strict Adapter.toMovementStatDefs (separate allowlist
	     MOVEMENT_STAT_NAMES, rate 0, never restored by Port.restoreSurvival). It must exist before
	     stats.start() because the vendor resolves the roster once there.
	  4. stats.start(). The vendor HUD install is a no-op because no Templates are mapped (asserted).
	     Any client-fireable remote that appears in SurvivorCoreRemotes during start is destroyed
	     and asserted absent (the vendor stat system creates none).
	  5. Every (re)spawn resets all registered stats to full (stats.resetPlayer on CharacterAdded).
	NOT booted: the vendor consequence system (it kills at Blood <= 0 with no config key) and the
	vendor stat roster (vendor Movement boots separately in Port.startMovement, Layer 6). Nothing here
	writes Humanoid health. A Studio-authored SurvivalStatsConfig instance in ReplicatedStorage
	would still retune rates (vendor owner layer); values stay clamped and nothing can kill.
	State is session-only (saves are off until #12). Runtime behaviour is UNVERIFIED in Studio.
]]
function Port.startSurvival()
	if survivalStarted then
		return true
	end
	if not questsStarted then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local Config = require(root.foundation.Config)
		local Registries = require(root.registries)

		local defs, section, rejected = Adapter.toSurvivalStatDefs(Adapter.SURVIVAL_STATS)
		if #rejected > 0 then
			for _, entry in ipairs(rejected) do
				warn(
					"[Eldoria] SurvivorCore cannot register survival stat "
						.. tostring(entry.itemId)
						.. ": "
						.. entry.reason
				)
			end
			error("survival stats rejected: " .. #rejected)
		end
		-- Layer 6: Energy (read by vendor Movement every tick) is registered here, before the vendor
		-- stat system resolves its roster at start, under its own allowlist MOVEMENT_STAT_NAMES.
		local movementDefs, movementRejected = Adapter.toMovementStatDefs(Adapter.MOVEMENT_STATS)
		if #movementRejected > 0 then
			for _, entry in ipairs(movementRejected) do
				warn(
					"[Eldoria] SurvivorCore cannot register movement stat "
						.. tostring(entry.itemId)
						.. ": "
						.. entry.reason
				)
			end
			error("movement stats rejected: " .. #movementRejected)
		end
		-- Layer 5B: the food/water item table is validated strictly at the same boot.
		local itemDefs, itemRejected = Adapter.toSurvivalItemDefs(SurvivalDefs.Defs, ItemData.Items)
		if #itemRejected > 0 then
			for _, entry in ipairs(itemRejected) do
				warn(
					"[Eldoria] SurvivorCore cannot register survival item "
						.. tostring(entry.itemId)
						.. ": "
						.. entry.reason
				)
			end
			error("survival items rejected: " .. #itemRejected)
		end
		assert(#Registries.Stats.getAll() == 0, "Stats registry must be empty (vendor stat roster loaded?)")
		assert(Config.get("SurvivalStats") == nil, "SurvivalStats section already defined")
		assert(not root:FindFirstChild("Templates"), "vendor Templates must not be mapped")
		-- Normal mode: Hunger/Thirst were validated above but are NOT registered (hardcore mode only, ADR
		-- 0020): defs and section become empty. Energy is still registered below, otherwise startMovement
		-- fails and the server halts.
		local enabled = GameMode.rules(GameMode.CURRENT).survival
		if not enabled then
			defs = {}
			section = {}
		end
		Config.defineSection("SurvivalStats", {})
		Config.override("SurvivalStats", section)
		local allDefs = table.clone(defs)
		for _, def in ipairs(movementDefs) do
			table.insert(allDefs, def)
		end
		for _, def in ipairs(allDefs) do
			Registries.Stats.register(def)
		end
		-- Hardcore: exactly Hunger + Thirst (SURVIVAL_STAT_NAMES) plus Energy (MOVEMENT_STAT_NAMES), disjoint.
		-- Normal: Energy only (no survival defs registered).
		local registered = Registries.Stats.getAll()
		assert(#registered == #defs + #movementDefs, "only Eldoria survival/movement stats allowed")
		for _, def in ipairs(registered) do
			local survival = Adapter.SURVIVAL_STAT_NAMES[def.name] == true
			assert(enabled or not survival, "Hunger/Thirst registered outside hardcore mode")
			local movement = Adapter.MOVEMENT_STAT_NAMES[def.name] == true
			assert(survival ~= movement, "unexpected stat registered: " .. tostring(def.name))
		end

		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		local before = {}
		if remotes then
			for _, child in ipairs(remotes:GetChildren()) do
				before[child] = true
			end
		end
		local stats = require(root.systems.SurvivalStats)
		stats.start()
		remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		if remotes then
			for _, child in ipairs(remotes:GetChildren()) do
				if not before[child] and isClientRemote(child) then
					warn(
						"[Eldoria] SurvivorCore survival stats created remote "
							.. child.Name
							.. "; destroyed."
					)
					child:Destroy()
					assert(child.Parent == nil, "SurvivorCore survival remote still present: " .. child.Name)
				end
			end
		end

		-- A fresh body starts fed: reset both stats to full on every spawn.
		local function watch(player)
			player.CharacterAdded:Connect(function()
				stats.resetPlayer(player)
			end)
			if player.Character then
				stats.resetPlayer(player)
			end
		end
		for _, player in ipairs(Players:GetPlayers()) do
			watch(player)
		end
		Players.PlayerAdded:Connect(watch)

		-- Layer 5B: keep the module (no second require) for Port.restoreSurvival.
		SurvivalStats = stats
		survivalEnabled = enabled
		survivalItems = if enabled then itemDefs else {}
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore survival stats failed to start: " .. tostring(err))
		return false
	end
	survivalStarted = true
	if survivalEnabled then
		print(
			"[Eldoria] SurvivorCore survival stats online (Layer 5A: Hunger + Thirst, slow drain, non-lethal)."
		)
	else
		print(
			"[Eldoria] SurvivorCore survival stats online (Energy only; Hunger/Thirst are hardcore-mode only)."
		)
	end
	return true
end

-- Layer 5B: the validated Hunger/Thirst amounts of a food/water item (a fresh copy), or nil for
-- any other item or before Port.startSurvival succeeded.
function Port.survivalItem(itemId)
	if not survivalStarted or not survivalEnabled then
		return nil
	end
	local def = survivalItems[itemId]
	if def == nil then
		return nil
	end
	return { hunger = def.hunger, thirst = def.thirst }
end

--[[
	Layer 5B: the ONLY place that changes a survival stat instantly. It calls the vendor stat
	system's one-time delta function (vendor systems/SurvivalStats.luau, clamps to 0..max, so a
	stat can never exceed 100) for Hunger and Thirst only, with finite deltas > 0 (zeros skipped,
	Adapter.survivalDeltas). Returns false when survival is not started or nothing was applied.
	Call ONLY after Eldoria removed the item (UseItemRequest in EldoriaServer).
]]
function Port.restoreSurvival(player, hunger, thirst)
	if not survivalStarted or SurvivalStats == nil then
		return false
	end
	if not survivalEnabled then
		return false -- normal mode: Hunger/Thirst are not registered
	end
	local applied = false
	for _, entry in ipairs(Adapter.survivalDeltas(hunger, thirst)) do
		if Adapter.SURVIVAL_STAT_NAMES[entry.name] then
			local ok, result = pcall(SurvivalStats.adjust, player, entry.name, entry.delta)
			if ok and result ~= nil then
				applied = true
			else
				warn(
					"[Eldoria] SurvivorCore survival restore failed for "
						.. entry.name
						.. ": "
						.. tostring(result)
				)
			end
		end
	end
	return applied
end

-- Layer 6: writes the sanitized race speed factor (Adapter.raceSpeedFactor of the character's
-- RaceId attribute) to the Humanoid attribute the patched vendor setWalkSpeed reads. This is the
-- port's Humanoid write together with the jump factor attribute below; WalkSpeed itself is written by
-- the vendor tick (10 Hz).
local function applySpeedFactor(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end
	local raceId = character:GetAttribute("RaceId")
	local race = if type(raceId) == "string" then RaceData.Get(raceId) else nil
	humanoid:SetAttribute(Adapter.SPEED_FACTOR_ATTRIBUTE, Adapter.raceSpeedFactor(race))
	-- Race jump factor (RaceData JumpMult): read only by the vendor Movement desiredJumpPower; JumpPower
	-- itself is still written by vendor Movement alone (spawn write and setJumpEnabled).
	humanoid:SetAttribute(Adapter.JUMP_FACTOR_ATTRIBUTE, Adapter.raceJumpFactor(race))
end

-- The running use of a healing item: slows the walk, refuses sprinting, and ends with an accepted attack or dodge.
function Port.setItemUse(service)
	itemUse = service
end

local function cancelItemUse(player, reason)
	if itemUse then
		itemUse.cancel(player, reason)
	end
end

-- No roll, recovery, raised shield or broken guard. false before startMovement.
function Port.canAct(player)
	return movementSystem ~= nil and movementSystem.canAttack(player)
end

-- Energy that swimming costs (EldoriaBreath). Returns what is left, nil before startMovement.
function Port.drainEnergy(player, amount)
	return if movementSystem ~= nil then movementSystem.drain(player, amount) else nil
end

function Port.cancelDraw(player, reason)
	if Combat ~= nil then
		Combat.cancelDraw(player, reason)
	end
end

--[[
	Layer 6: vendor Movement (server-authoritative sprint, Energy drain/regen, jump gate). Requires
	Port.startSurvival (Energy is registered there, before the stat system resolved its roster).
	Order:
	  1. Strict Adapter.validateMovementConfig(Adapter.MOVEMENT_CONFIG): any problem fails the boot.
	  2. Assert Energy (every MOVEMENT_STAT_NAMES entry) resolves in the vendor stat system with
	     max = ENERGY_MAX; otherwise vendor Movement would read 0 and force ExhaustedSpeed/JumpPower 0.
	  3. require(shared.MovementConfig) defines the "Movement" section, then
	     Config.override("Movement", Adapter.MOVEMENT_CONFIG) (conservative values, see the Adapter).
	  4. movement.start(). Every client-fireable remote it creates except Adapter.MOVEMENT_REMOTES
	     (SprintIntent, StanceIntent and BlockIntent: boolean only; DodgeIntent: no payload; vendor Movement.start) is destroyed and asserted absent;
	     the allowlisted ones are asserted present.
	  5. Race speed: applySpeedFactor on every CharacterAdded and whenever the character's RaceId
	     attribute changes (EldoriaRaceSystem applyRace). The vendor tick multiplies its base speed
	     by that factor (the Layer 6 Movement change, docs/evaluation/SURVIVORCORE-MIGRATION-PLAN.md), so the race
	     WalkSpeedMult survives. The vendor compares and writes WalkSpeed against base * factor (spawn
	     write, tracking and tick guard), so a raw or lower value (any handler order, a factor arriving
	     after the spawn write) is corrected by the next 0.1 s tick.
	  6. Movement 2a (sneak, hit-slow, limp): MovementModifiers.validate(DEFAULTS) is part of step 1;
	     SpeedModifier.set installs the provider BEFORE movement.start(). The provider composes the
	     authoritative stance (movement.isSneaking), the per-player hit-slow state and the limp from
	     Humanoid Health/MaxHealth (read per tick, no HealthChanged connection). Hit-slow is
	     triggered by Hooks listeners on "mob:attack" (ctx.player) and "combat:hit" (player victim)
	     with damage > 0 and a live target; hit-slow does NOT use IncomingDamage (that hook runs before
	     TakeDamage; it carries i-frames and armor, step 7). The hit-slow state is dropped on respawn and PlayerRemoving.
	  7. Movement 2b (dodge): DodgeRules.validate(config) is part of step 1; DodgeProvider.set
	     installs the rules BEFORE movement.start() (DodgeIntent, payload-free, is the third
	     allowlisted remote). This function is the ONLY IncomingDamage.set caller: the hook returns 0
	     while movement.isDodging(player) (i-frames) or when movement.tryBlock stops the hit with the
	     raised shield (Combat 3: BlockRules via BlockProvider, wearsShield from Port.startEquipment) or,
	     in the directional prototype, the raised sword (directionalGuard; it lets half of a melee
	     hit through, after armor),
	     otherwise armorMitigation(player, raw),
	     which Port.startEquipment fills in (identity until then). A dodged hit deals 0 damage, so
	     hit-slow (damage > 0) does not trigger; mob:attack / combat:hit still fire with damage 0.
	No HipHeight/AutoRotate/MaxHealth/Health/WalkSpeed/JumpPower writes here. Energy is never lethal
	and is session-only. Runtime behaviour is UNVERIFIED in Studio.
]]
function Port.startMovement()
	if movementStarted then
		return true
	end
	if not survivalStarted or SurvivalStats == nil then
		return false
	end
	local root = ReplicatedStorage:FindFirstChild("SurvivorCore")
	if not root then
		return false
	end
	local ok, err = pcall(function()
		local problems = Adapter.validateMovementConfig(Adapter.MOVEMENT_CONFIG)
		if #problems > 0 then
			warn("[Eldoria] SurvivorCore movement config invalid: " .. table.concat(problems, ", "))
			error("movement config rejected: " .. #problems)
		end
		local modifierCfg = MovementModifiers.DEFAULTS
		local modifierProblems = MovementModifiers.validate(modifierCfg)
		if #modifierProblems > 0 then
			error("movement modifier config rejected: " .. table.concat(modifierProblems, ", "))
		end
		local dodgeCfg, blockCfg = DodgeRules.DEFAULTS, BlockRules.DEFAULTS
		if directionalMelee then -- fighting costs no Energy in the prototype
			dodgeCfg, blockCfg = table.clone(dodgeCfg), table.clone(blockCfg)
			dodgeCfg.energyCost = 0
			blockCfg.energyPerDamage, blockCfg.minRaiseEnergy = 0, 0
		end
		local dodgeProblems = DodgeRules.validate(dodgeCfg)
		if #dodgeProblems > 0 then
			error("dodge config rejected: " .. table.concat(dodgeProblems, ", "))
		end
		local blockProblems = BlockRules.validate(blockCfg)
		if #blockProblems > 0 then
			error("block config rejected: " .. table.concat(blockProblems, ", "))
		end
		for name in pairs(Adapter.MOVEMENT_STAT_NAMES) do
			local def = SurvivalStats.getDefinition(name)
			assert(
				def ~= nil and def.max == Adapter.ENERGY_MAX,
				"movement stat not registered before Movement.start: " .. name
			)
		end

		local Config = require(root.foundation.Config)
		require(root.shared.MovementConfig)
		Config.override("Movement", Adapter.MOVEMENT_CONFIG)

		local allowed = {}
		for _, name in ipairs(Adapter.MOVEMENT_REMOTES) do
			allowed[name] = true
		end
		local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		local before = {}
		if remotes then
			for _, child in ipairs(remotes:GetChildren()) do
				before[child] = true
			end
		end
		local movement = require(root.systems.Movement)

		-- Movement 2a: hit-slow state per player ([Player] = MovementModifiers state).
		local hitSlow = {}
		local function noteHit(player)
			if not (typeof(player) == "Instance" and player:IsA("Player") and player.Parent ~= nil) then
				return
			end
			local character = player.Character
			local hum = character and character:FindFirstChildOfClass("Humanoid")
			if not (hum and hum.Health > 0) then
				return
			end
			local slowState = hitSlow[player] or MovementModifiers.newState()
			hitSlow[player] = slowState
			MovementModifiers.onHit(slowState, os.clock(), modifierCfg)
		end
		local function dealtDamage(ctx)
			return type(ctx) == "table" and type(ctx.damage) == "number" and ctx.damage > 0
		end
		local hooks = require(root.foundation.Hooks)
		hooks.on("mob:attack", function(ctx)
			if dealtDamage(ctx) then
				noteHit(ctx.player)
			end
		end)
		hooks.on("combat:hit", function(ctx)
			if dealtDamage(ctx) and typeof(ctx.victim) == "Instance" then
				noteHit(Players:GetPlayerFromCharacter(ctx.victim))
			end
		end)
		local reactions = {} -- [player] = HitReaction state of the current life (prototype only)
		Players.PlayerRemoving:Connect(function(player)
			hitSlow[player] = nil
			reactions[player] = nil
		end)

		require(root.systems.SpeedModifier).set(function(player, hum, now)
			local maxHealth = hum.MaxHealth
			local hpFraction = if maxHealth > 0 then hum.Health / maxHealth else 1
			return MovementModifiers.compose({
				sneaking = movement.isSneaking(player),
				healing = itemUse ~= nil and itemUse.isUsing(player),
				hpFraction = hpFraction,
				now = now,
				state = hitSlow[player],
			}, modifierCfg)
		end)
		require(root.systems.DodgeProvider).set(DodgeRules, dodgeCfg)
		require(root.systems.BlockProvider).set(BlockRules, blockCfg, function(player)
			return wearsShield(player)
		end)
		if directionalMelee then
			require(root.systems.BlockProvider).setDirectional(
				DirectionalMeleeRules,
				directionalGuard,
				incomingAttack
			)
		end
		-- Client feedback only (Combat.tellVictim). Never raises: a raise in the hook below would deal the raw damage.
		local function tellVictim(player, raw, dealt, outcome, attackerPosition)
			if Combat == nil then
				return
			end
			local okTell, tellErr = pcall(Combat.tellVictim, player, raw, dealt, outcome, attackerPosition)
			if not okTell then
				warn("[Eldoria] incoming hit feedback failed: " .. tostring(tellErr))
			end
		end
		-- What a guard that stops only a part lets through (the sword guard): the share of the damage after armor and
		-- tutorial. Never raises, for the same reason.
		local function passedDamage(player, raw, mob, through)
			local okArmor, reduced = pcall(function()
				local taken = tutorialFactors(player, mob)
				return armorMitigation(player, raw) * taken
			end)
			if not okArmor then
				warn("[Eldoria] armor behind the guard failed: " .. tostring(reduced))
				reduced = raw
			end
			return reduced * through
		end
		-- Hit reaction of a player, prototype only: shows it and, for a strong hit, takes the attacks away for a moment and
		-- ends a draw or swing. Called before the damage is applied; a killing hit shows nothing. A guard break is locked by
		-- Movement.tryBlock already. Never raises, for the same reason.
		local function react(player, outcome, dealt, tier, attackerPosition)
			if not directionalMelee then
				return
			end
			local okReact, reactErr = pcall(function()
				local character = player.Character
				local hum = character and character:FindFirstChildOfClass("Humanoid")
				if not hum or hum.Health <= dealt or character:FindFirstChildOfClass("ForceField") then
					return
				end
				local state = reactions[player] or HitReaction.newState()
				reactions[player] = state
				local kind = HitReaction.decide(state, os.clock(), outcome, dealt, tier)
				if kind == nil then
					return
				end
				local seconds = HitReaction.SECONDS[kind]
				if kind == "guardbreak" then
					seconds = blockCfg.breakSeconds
				elseif kind ~= "flinch" then
					movement.stagger(player, seconds)
				end
				if kind ~= "flinch" then
					Combat.cancelDraw(player, "staggered")
				end
				publishReaction(character, kind, seconds, attackerPosition)
			end)
			if not okReact then
				warn("[Eldoria] hit reaction failed: " .. tostring(reactErr))
			end
		end
		-- The single incoming-damage hook: i-frames, then the shield block, then armor (the last two need
		-- startEquipment). The second result is the outcome for the attacker's feedback.
		require(root.systems.IncomingDamage).set(function(player, raw, src, attackerPosition, direction, ...)
			local mob, tier = ... -- the model of the mob that hit and the strength of its blow
			if movement.isDodging(player) then
				tellVictim(player, raw, 0, "dodged", attackerPosition)
				return 0, "dodged"
			end
			local guard, broke, through = movement.tryBlock(player, raw, attackerPosition, direction, src)
			if guard then
				-- Nothing here may raise: IncomingDamage would deal the raw damage. A full block (through = 0) deals 0.
				if guard == "shield" and type(raw) == "number" and raw > 0 then
					local okWear, wearErr = pcall(wearShield, player)
					if not okWear then
						warn("[Eldoria] shield wear failed: " .. tostring(wearErr))
					end
				end
				local outcome = if broke then "guardBreak" else "blocked"
				local passed = if through > 0 then passedDamage(player, raw, mob, through) else 0
				tellVictim(player, raw, passed, outcome, attackerPosition)
				react(player, outcome, passed, tier, attackerPosition)
				return passed, outcome
			end
			local dealt = armorMitigation(player, raw)
			local taken = tutorialFactors(player, mob) -- never above 1: apply clamps to the raw damage
			dealt *= taken
			tellVictim(player, raw, dealt, "hit", attackerPosition)
			react(player, "hit", dealt, tier, attackerPosition)
			return dealt, "hit"
		end)
		-- Combat 3: no attack while rolling, recovering, blocking or after a guard break.
		if Combat ~= nil then
			-- An accepted swing or bow draw ends the use of a healing item. A release does not: its draw already did,
			-- and the release of a draw that the use itself ended must not stop it.
			Combat.setAttackGate(function(player, action)
				local mayAttack = movement.canAttack(player)
				if mayAttack and action ~= "release" then
					cancelItemUse(player, "attack")
				end
				return mayAttack
			end)
			-- An accepted dodge ends an open bow draw (no charging through a roll) and the use of a healing item.
			movement.setDodgeListener(function(player)
				Combat.cancelDraw(player, "dodged")
				cancelItemUse(player, "dodge")
			end)
			if directionalMelee then
				-- The press of the block button and a guard that goes up end a pending directional swing, not a bow draw.
				movement.setBlockListener(Combat.cancelSwing)
			end
		end
		movement.start()
		movementSystem = movement
		remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
		assert(remotes, "SurvivorCoreRemotes missing after Movement.start")
		for _, child in ipairs(remotes:GetChildren()) do
			if not before[child] and isClientRemote(child) and not allowed[child.Name] then
				warn("[Eldoria] SurvivorCore movement created remote " .. child.Name .. "; destroyed.")
				child:Destroy()
				assert(child.Parent == nil, "SurvivorCore movement remote still present: " .. child.Name)
			end
		end
		for name in pairs(allowed) do
			local remote = remotes:FindFirstChild(name)
			assert(remote and remote:IsA("RemoteEvent"), "SurvivorCore movement remote missing: " .. name)
		end

		local function watch(player)
			local function onCharacter(character)
				hitSlow[player] = nil -- a new life starts without hit-slow
				reactions[player] = nil
				character:GetAttributeChangedSignal("RaceId"):Connect(function()
					applySpeedFactor(character)
				end)
				applySpeedFactor(character)
			end
			player.CharacterAdded:Connect(onCharacter)
			if player.Character then
				task.spawn(onCharacter, player.Character)
			end
		end
		for _, player in ipairs(Players:GetPlayers()) do
			watch(player)
		end
		Players.PlayerAdded:Connect(watch)
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore movement failed to start: " .. tostring(err))
		return false
	end
	movementStarted = true
	print(
		"[Eldoria] SurvivorCore movement online (Layer 6: sprint + Energy, race speed factor; Movement 2a: sneak, hit-slow, limp; Movement 2b: dodge + i-frames; Combat 3: shield block; SprintIntent + StanceIntent + DodgeIntent + BlockIntent only)."
	)
	return true
end

-- A detached worn piece whose attributes are gone: not one whose record the unit hook of the gate has taken.
local function losesExtras(piece)
	if type(piece.extras) ~= "table" or next(piece.extras) == nil then
		return false
	end
	return mayLeave == nil or not mayLeave({ itemId = piece.itemId, quantity = 1 })
end

-- The load path (G2b-2b-1) and the ONLY writer of loadRests. A FULL RESEED, not atomic: split the counts, clear
-- the grid, add one id after the other (InventoryGrants.replace), then take the worn pieces off. Every stack gets a
-- new id and no attributes. An add that fails moves that id to the load overflow, so units are conserved at every
-- step; when the clear fails it raises and nothing has changed. The load overflow = the Adapter.fromV1 capacity
-- overflow plus what the grid could not hold; Port.takeLoadOverflow hands it on (EldoriaServer
-- spills it into 'spill' ground bags, G2b-2b-3, implemented). Quarantine is kept as before.
local function replaceBody(player, v1Inventory)
	local blob = { Inventory = v1Inventory }
	local snapshot = Adapter.fromV1(blob, ItemData.Get, { capacity = capacity })
	local counts = {}
	for _, slot in ipairs(snapshot.slots) do
		counts[slot.itemId] = (counts[slot.itemId] or 0) + slot.qty
	end
	local loadOverflow = table.clone(snapshot.overflow)
	for _, entry in ipairs(grants.replace(player, counts)) do
		table.insert(loadOverflow, entry)
	end
	-- Only now, after the reseed: a replace that raised above leaves them worn, neither lost nor doubled.
	-- S2b-2b: pieces equipped before this replace are not part of the loaded counts; they leave the
	-- slots and are spilled like the rest of the load list (reason 'equipped'), never silently lost.
	-- Spill bags hold counts only, so extras are stripped (warned, unless the unit hook keeps the record).
	if equipment ~= nil then
		local okEq, pieces = pcall(equipment.reconcileReplace, player)
		if not okEq then
			warn("[Eldoria] equipment reconcile on replace raised: " .. tostring(pieces))
		elseif type(pieces) == "table" then
			local replaced = {} -- one unit per starter tool: the top-up after every replace makes it again
			for _, piece in ipairs(pieces) do
				if isStarterTool(piece.itemId) and not replaced[piece.itemId] then
					replaced[piece.itemId] = true
					continue
				end
				table.insert(loadOverflow, { itemId = piece.itemId, qty = 1, reason = "equipped" })
				if losesExtras(piece) then
					warn("[Eldoria] equipped " .. tostring(piece.itemId) .. " spilled without its extras")
				end
			end
		end
	end
	loadRests[player] = { overflow = loadOverflow, quarantine = snapshot.quarantine }
	if #loadOverflow > 0 then
		warn(
			string.format(
				"[Eldoria] SurvivorCore load for %s: %d item id(s) did not fit the grid (load overflow).",
				player.Name,
				#loadOverflow
			)
		)
	end
	local projection = Port.projection(player)
	-- Diagnostic only: saves stay off until persistence v2 (#12) regardless of the result.
	local canResume, reasons = Adapter.canResumeV1Writes(blob, { Inventory = projection })
	if not canResume then
		warn(
			"[Eldoria] SurvivorCore round-trip differs from v1 for "
				.. player.Name
				.. ": "
				.. table.concat(reasons, "; ")
		)
	end
	return projection
end

-- Replaces the player's SurvivorCore inventory with a v1 itemId -> count table (session start
-- and persistence load). Returns the projection, or nil for a player who is not (or no longer) in the game: then
-- nothing is created. This is where the item record of a player begins (join). Layer 4A: inventory:changed hooks
-- fired while replacing are ignored (no half-state push); the caller syncs explicitly afterwards.
function Port.replace(player, v1Inventory)
	if not join(player) then
		return nil
	end
	if inventorySync then
		inventorySync.beginReplace(player)
	end
	local ok, result = pcall(replaceBody, player, v1Inventory)
	if inventorySync then
		inventorySync.endReplace(player)
	end
	if not ok then
		error(result, 0)
	end
	return result
end

-- G2b-2b-1 contract: ALL OR NOTHING. Returns true when all `count` units were placed, otherwise
-- false plus "full" (the grid has no room for the whole amount: nothing changed, nothing is
-- recorded anywhere, the caller keeps the item), "invalid" (unknown/invalid id, count not an
-- integer >= 1) or "unavailable" (inventory not started, player has no inventory, vendor error).
function Port.add(player, itemId, count)
	if not started or grants == nil or not hasInventory(player) then
		return false, "unavailable"
	end
	if Port.grantsClosed(player) then
		return false, "unavailable"
	end
	if not Port.isLoaded(player) then
		return false, LoadReadiness.refusalCode
	end
	return grants.add(player, itemId, count)
end

-- Whole basket { [itemId] = count } or nothing: gate.canAcceptBasket first, then one ledger batch. Returns true,
-- or false plus "full" | "invalid" | "unavailable". An empty basket returns true.
function Port.addBasket(player, basket)
	if not started or grants == nil or not hasInventory(player) then
		return false, "unavailable"
	end
	if Port.grantsClosed(player) then
		return false, "unavailable"
	end
	if not Port.isLoaded(player) then
		return false, LoadReadiness.refusalCode
	end
	return grants.addBasket(player, basket)
end

-- Units of itemId that fit the player's grid right now (0 when unknown, not started or no
-- inventory). Mutates nothing. For GroundBagService deps.fits (wired in G2b-2b-2).
function Port.fitCount(player, itemId)
	if not started or grants == nil or not hasInventory(player) then
		return 0
	end
	return grants.fitCount(player, itemId)
end

function Port.remove(player, itemId, count)
	local n = math.floor(tonumber(count) or 0)
	if n <= 0 then
		return true
	end
	if not Port.isLoaded(player) then
		return false
	end
	return (Inventory.remove(player, itemId, n))
end

-- L7b-1 (ADR 0021): add as many as FIT and return the count actually placed (the vendor asks the
-- grid gate once, fitCount, then adds that amount all or nothing). It never records a remainder
-- anywhere: the caller keeps what was not placed (ground bag).
-- Ids failing Adapter.isValidId are refused (the vendor cuts ids at 40 chars). If the vendor call
-- errors, the real change of the ledger is returned, 0..n.
function Port.addUpTo(player, itemId, n)
	if not started or Inventory == nil or not hasInventory(player) then
		return 0
	end
	if Port.grantsClosed(player) then
		return 0
	end
	if not Port.isLoaded(player) then
		return 0
	end
	if not Adapter.isValidId(itemId) or type(n) ~= "number" then
		return 0
	end
	if n ~= n or n < 1 or n ~= math.floor(n) or n == math.huge then
		return 0
	end
	local before = gate.totals(player)[itemId] or 0
	local ok, placed = pcall(Inventory.addUpTo, player, itemId, n)
	if ok and type(placed) == "number" and placed == placed then
		return math.clamp(math.floor(placed), 0, n)
	end
	return math.clamp((gate.totals(player)[itemId] or 0) - before, 0, n)
end

-- The worn part of a death: { [itemId] = count } of the pieces that dropped, whose weapon records leave with them.
local function dropWornAtDeath(player)
	if equipment == nil then
		return {}
	end
	local basket = nil
	local function drop()
		local worn = Port.wornPieces(player)
		basket = equipment.deathDrop(player)
		local still = {}
		for _, piece in ipairs(Port.wornPieces(player)) do
			still[piece.instanceId] = true
		end
		local gone = {}
		for _, piece in ipairs(worn) do
			if not still[piece.instanceId] then
				table.insert(gone, piece.instanceId)
			end
		end
		return gone
	end
	if weaponRecords ~= nil then
		local ok, err = pcall(weaponRecords.releaseWorn, player, false, drop)
		if not ok then
			warn("[Eldoria] weapon records of the death drop not moved: " .. tostring(err))
		end
	end
	if basket == nil then
		local ok, err = pcall(drop)
		if not ok then
			warn("[Eldoria] equipment death drop raised: " .. tostring(err))
		end
	end
	return if type(basket) == "table" then basket else {}
end

-- L7b-1 (ADR 0021): removes the death drop from the live inventory and returns the basket of what
-- was really removed. Only getSlots items are touched; Eldoria does not use the vendor equipment
-- slots. starters nil -> Adapter.STARTER_TOOLS (an explicit {} stays empty).
-- Only worn pieces have Tools, so what is in the hand is judged with them and protects nothing in the grid. A piece that
-- stays worn is the kept unit of its item: no second one stays in the grid.
function Port.drainForDeath(player, starters)
	if not started or Inventory == nil or not hasInventory(player) then
		return {}
	end
	if not Port.isLoaded(player) then
		return {}
	end
	-- S2b-2b: the worn pieces per GameMode (normal keeps them, hardcore drops the non-starter ones) join
	-- the death basket. If the body bag cannot be spawned (or cuts entries), GroundBagService's
	-- _rollback adds the basket back with addUpTo, so dropped gear lands in the GRID, not in its
	-- slot; what does not fit is reported there.
	local wornDrop = dropWornAtDeath(player)
	local keepIds = {}
	local seen = {}
	for _, piece in ipairs(Port.wornPieces(player)) do
		seen[piece.itemId] = true
	end
	local function addKeep(id)
		if not seen[id] then
			seen[id] = true
			table.insert(keepIds, id)
		end
	end
	local base = starters
	if base == nil then
		base = Adapter.STARTER_TOOLS
	end
	if type(base) == "table" then
		for k, v in pairs(base) do
			if type(k) == "number" and type(v) == "string" then
				addKeep(v)
			elseif type(k) == "string" and v == true then
				addKeep(k)
			end
		end
	end
	local plan = Adapter.deathDrop(Port.projection(player), keepIds)
	local drained = GroundBagCore.drainWithRemove(plan.drop, function(itemId, count)
		return Port.remove(player, itemId, count) == true
	end)
	for itemId, n in pairs(wornDrop) do
		drained[itemId] = (drained[itemId] or 0) + n
	end
	return drained
end

-- { overflow, quarantine } of the last load, nil before the first. For diagnostics and tests.
function Port.loadRest(player)
	return loadRests[player]
end

-- Returns the load overflow of the last Port.replace (list of { itemId, qty, reason }) and clears it,
-- so it is handed on exactly once. Empty list when nothing is pending or the player is unknown.
function Port.takeLoadOverflow(player)
	local rest = loadRests[player]
	if rest == nil or rest.overflow == nil then
		return {}
	end
	local pending = rest.overflow
	rest.overflow = {}
	return pending
end

--[[
	G3a (server logic only; no remote, no caller yet; see docs/INVENTORY-PROTOCOL.md). Every function
	below is synchronous: no yields between validation and commit.
	  Port.revision(player) -> integer: the gate's per-player revision (0 when not started).
	  Port.gridSnapshot(player) -> InventoryProtocol snapshot message built from gate.view, a FIELD
	      WHITELIST (never an entry, never extras); per-stack w,h are the placement's effective
	      footprint, passed through unchanged. nil when not started or the player has no inventory.
	  Port.layout(player, op) -> (ok, code): grid-only move/rotate/merge/split (gate.layout);
	      protocol codes.
	  Port.dropStack(player, instanceId, n?) -> (ok, code, removedBasket): pinned removal of the
	      stack (whole stack when n is nil); starter tools -> "not_allowed". It spawns NOTHING and
	      destroys no Tool: the later caller (G3b) spawns the 'drop' bag with removedBasket
	      { itemId, count, extras }, puts back what the spawn could not take (its `cut` list) or
	      everything on a failed spawn with Port.restoreDropped, and only then destroys Tools.
	  Port.dropWorn(player, instanceId) -> (ok, code, removedBasket): the same for one WORN piece (a thrown
	      spear), out of its slot; the grid is not touched. A restore puts it into the grid, not into the slot.
	  Port.restoreDropped(player, basket) -> (ok, code): all-or-nothing add-back (addBasket);
	      false, "full" when it does not fit.
]]
local function ready(player)
	return started and gate ~= nil and grants ~= nil and hasInventory(player)
end

function Port.revision(player)
	if gate == nil then
		return 0
	end
	return gate.revision(player)
end

function Port.gridSnapshot(player)
	if not ready(player) then
		return nil
	end
	local view = gate.view(player)
	-- S2b-2b: the worn pieces (slot, instanceId, itemId whitelist); a raising view sends none.
	local worn = nil
	if equipment ~= nil then
		local okView, list = pcall(equipment.view, player)
		if okView and type(list) == "table" then
			worn = list
		else
			warn("[Eldoria] equipment view failed: " .. tostring(list))
		end
	end
	return InventoryProtocol.encodeSnapshot(gate.revision(player), view.width, view.height, view.stacks, worn)
end

-- Number of Port.wornItems (0 without an equipment owner). Worn pieces are absent from
-- Port.projection, so the gated extraction-run slice asks here. A raising view counts as 1 (unknown
-- -> refuse to start), never as 0.
function Port.wornCount(player)
	local worn = Port.wornItems(player)
	if worn == nil then
		return 1
	end
	local n = 0
	for _ in pairs(worn) do
		n += 1
	end
	return n
end

-- Every worn piece { slot, instanceId, itemId } in slot order. Port.projection and Port.stackIds never contain them.
function Port.wornPieces(player)
	return if equipment == nil then {} else equipment.view(player)
end

function Port.isWorn(player, itemId)
	for _, piece in ipairs(Port.wornPieces(player)) do
		if piece.itemId == itemId then
			return true
		end
	end
	return false
end

-- The worn offhand piece { slot, instanceId, itemId } or nil.
function Port.wornOffhand(player)
	for _, piece in ipairs(Port.wornPieces(player)) do
		if piece.slot == "offhand" then
			return piece
		end
	end
	return nil
end

function Port.layout(player, op)
	if not ready(player) then
		return false, "unavailable"
	end
	if not Port.isLoaded(player) then
		return false, LoadReadiness.refusalCode
	end
	local called, ok, code = pcall(gate.layout, player, op)
	if not called then
		warn("[Eldoria] inventory layout raised: " .. tostring(ok))
		return false, "unavailable"
	end
	return ok, code
end

function Port.dropStack(player, instanceId, n)
	if not ready(player) then
		return false, "unavailable", nil
	end
	if not Port.isLoaded(player) then
		return false, LoadReadiness.refusalCode, nil
	end
	local function drop()
		return grants.dropStack(player, instanceId, n)
	end
	-- A pinned weapon removal, like Port.dropWorn: the record of exactly this stack leaves with it.
	if weaponRecords == nil then
		return drop()
	end
	return weaponRecords.releaseStack(player, instanceId, drop)
end

-- The Tool of the piece goes with the next inventory sync (HandTools.reconcile).
function Port.dropWorn(player, instanceId)
	if not ready(player) or equipment == nil then
		return false, "unavailable", nil
	end
	if not Port.isLoaded(player) then
		return false, LoadReadiness.refusalCode, nil
	end
	local function take()
		return equipment.takeWorn(player, instanceId)
	end
	if weaponRecords == nil then
		return take()
	end
	return weaponRecords.releaseStack(player, instanceId, take)
end

function Port.restoreDropped(player, basket)
	if not ready(player) then
		return false, "unavailable"
	end
	local ok, code = grants.restoreDropped(player, basket)
	if ok then
		return true, nil
	end
	if code == "invalid" then
		return false, "bad_request"
	end
	return false, code
end

--[[
	S2b-2b equipment wiring. Port.startEquipment(worldDeps) runs after Port.start(): it builds the
	EquipmentOwner (src/server/EquipmentOwner.luau) on this Port's gate with the EquipmentCore api of the
	ledger rules and ItemData.Items as defs. worldDeps = { isAlive, heldWeaponId, mode,
	isStarter, warn, visualMesh? } (EldoriaServer). visualMesh(itemId) -> (mesh clone, entry) goes to EquipmentVisuals.
	isLoaded is the single load seam (PR #76): ready(player) and the
	player attribute EldoriaLoadState exactly "Ready" (#12 slice 1b: nil now waits; same rule as
	Port.isLoaded, LoadReadiness.isReady). Returns true when ready.
	Port.equip(player, id, slot?) / Port.unequip(player, slot) -> (ok, code): one ledger batch or nothing.
	Equipped pieces are NOT persisted (release blocker until #12).
]]
function Port.startEquipment(worldDeps)
	if equipment ~= nil then
		return true
	end
	if not started or gate == nil or grants == nil then
		warn("[Eldoria] equipment cannot start before the SurvivorCore inventory.")
		return false
	end
	local ok, err = pcall(function()
		assert(type(worldDeps) == "table", "worldDeps required")
		local EquipmentOwner = require(script.Parent.EquipmentOwner)
		local core = equipmentCore
		equipment = EquipmentOwner.new({
			gate = gate,
			commit = Inventory.commitPlanned,
			defs = ItemData.Items,
			equipmentCore = core,
			isLoaded = function(player)
				if not ready(player) then
					return false
				end
				return LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState"))
			end,
			isAlive = worldDeps.isAlive,
			heldWeaponId = worldDeps.heldWeaponId,
			mode = worldDeps.mode,
			isStarter = worldDeps.isStarter,
			mayLeave = mayLeave,
			warn = worldDeps.warn,
			-- S5b display hook: only marks the player dirty (the applier defers the rebuild).
			onChanged = function(p)
				if equipmentVisuals ~= nil then
					equipmentVisuals.markDirty(p)
				end
				announceWorn(p) -- not tied to the visuals: the kit clothes work without them
			end,
		})
		-- S3: armor reduces only damage a player receives (mob hits, PvP). Movement 2b: the single
		-- incoming-damage hook lives in Port.startMovement (i-frames first); this only fills its armor half.
		local owned = equipment
		armorMitigation = function(p, raw)
			if not ready(p) or owned == nil then
				return raw
			end
			return core.mitigate(raw, owned.totalArmor(p))
		end
		wearsShield = function(p)
			if not ready(p) or owned == nil then
				return false
			end
			local piece = Port.wornOffhand(p)
			local def = piece and ItemData.Items[piece.itemId]
			if def == nil or def.canBlock ~= true then
				return false
			end
			if weaponRecords == nil then
				return true
			end
			-- A broken shield does not block. A failing lookup counts as not broken.
			local okBroken, broken = pcall(weaponRecords.isStackBroken, p, piece.itemId, piece.instanceId)
			return not (okBroken and broken)
		end
	end)
	if not ok then
		equipment = nil
		armorMitigation = noArmor
		wearsShield = noShield
		warn("[Eldoria] equipment failed to start: " .. tostring(err))
		return false
	end
	local owned = equipment
	-- Read bridge of the kit clothes (EldoriaRaceSystem): { [slot] = itemId }, never yields. The handler is set before
	-- the function is parented, so nobody can find it and wait for one.
	local getWorn = Instance.new("BindableFunction")
	getWorn.Name = "EldoriaGetWorn"
	getWorn.OnInvoke = function(player)
		local worn = {}
		for _, piece in owned.view(player) do
			worn[piece.slot] = piece.itemId
		end
		return worn
	end
	getWorn.Parent = ServerStorage
	-- S5b visible armor (display only, never authoritative). Separate pcall: if the applier fails to
	-- start, equipment still works without visuals.
	local okVis, visErr = pcall(function()
		local EquipmentVisuals = require(script.Parent.EquipmentVisuals)
		equipmentVisuals = EquipmentVisuals.start({
			view = owned.view,
			warn = worldDeps.warn,
			mesh = worldDeps.visualMesh,
			-- Kit headgear of a worn dwarf helmet: read at rebuild time, display only (EquipmentVisuals header). Gives
			-- nothing now: Dwarf players wear a figure, LookData.kitChoice("Dwarf") is nil.
			kitFor = function(player)
				local KitHeadgear = require(Eldoria:WaitForChild("KitHeadgear"))
				local LookData = require(Eldoria:WaitForChild("LookData"))
				local FigureLibrary = require(script.Parent.FigureLibrary)
				local CharacterKitWear = require(script.Parent.CharacterKitWear)
				return {
					buildLayer = CharacterKitWear.buildLayer,
					lookTexture = CharacterKitWear.lookTexture,
					headgear = function(itemId)
						local headgear = KitHeadgear.forItem(itemId)
						if headgear == nil then
							return nil
						end
						local chosen = {}
						for slot, attribute in LookData.ATTRIBUTES do
							chosen[slot] = player:GetAttribute(attribute)
						end
						local choice = LookData.kitChoice("Dwarf", chosen)
						if choice == nil then
							return nil
						end
						choice.headgear = headgear -- the item, not the cosmetic choice; the outfit gives the colourway
						local plan, library = FigureLibrary.kitPlan("Dwarf", choice)
						if plan == nil then
							return nil
						end
						local layers = {}
						for _, layer in plan.layers do
							if layer.slot == "headgear" then
								table.insert(layers, layer)
							end
						end
						return layers, library
					end,
				}
			end,
		})
	end)
	if not okVis then
		equipmentVisuals = nil
		warn(
			"[Eldoria] equipment visuals failed to start (equipment works without them): " .. tostring(visErr)
		)
	end
	return true
end

-- Display only: shows the worn pieces of everyone again (a mesh became ready). Nothing before startEquipment.
function Port.refreshWornLook()
	if equipmentVisuals ~= nil then
		equipmentVisuals.refresh()
	end
end

function Port.equip(player, instanceId, slot)
	if not ready(player) or equipment == nil then
		return false, "unavailable"
	end
	return equipment.equip(player, instanceId, slot)
end

--[[
	Equipment on a journey (ADR 0024). Synchronous, no yields, server only: no command reaches these.
	  Port.wornItems(player) -> { [slot] = itemId }, or nil when the worn pieces cannot be read (unknown is never
	      "nothing worn"). WITHOUT the starter unit that stays with the player: every place grants the starter kit
	      again, so exactly one unit per starter tool never travels and never counts as brought gear. That is the
	      one in the grid; only when the grid holds none is it the first worn one.
	  Port.detachWorn(player): takes every piece of Port.wornItems out of its slot at once, or changes nothing. It
	      needs no free cell; the caller owns the pieces that disappeared from Port.wornItems.
	  Port.equipArrived(player, slot, itemId) -> boolean: puts one unit of the backpack into a slot that is empty or
	      holds a starter tool (which goes into the backpack), also without a living character. On false the unit
	      stays in the backpack.
	Port.projection does not show a detached piece, so each change runs the callback of Port.setEquipmentMoved,
	which forces the client snapshot and lets the Tools follow.
]]
local equipmentMoved = nil

function Port.setEquipmentMoved(fn)
	equipmentMoved = fn
end

local function reportMoved(player)
	if equipmentMoved == nil then
		return
	end
	local ok, err = pcall(equipmentMoved, player)
	if not ok then
		warn("[Eldoria] equipment change not published: " .. tostring(err))
	end
end

-- Sends the current inventory and lets the Tools follow, after direct changes (Studio-only weapon picker).
function Port.publishInventory(player)
	reportMoved(player)
end

-- Slots of the worn starter units that never travel (see above).
local function stayingSlots(player, pieces)
	local held, found, slots = Port.projection(player), {}, {}
	for _, piece in ipairs(pieces) do
		local itemId = piece.itemId
		if isStarterTool(itemId) and (held[itemId] or 0) < 1 and not found[itemId] then
			found[itemId] = true
			slots[piece.slot] = true
		end
	end
	return slots
end

function Port.wornItems(player)
	if equipment == nil then
		return {}
	end
	local ok, result = pcall(function()
		local pieces = Port.wornPieces(player)
		local staying = stayingSlots(player, pieces)
		local worn = {}
		for _, piece in ipairs(pieces) do
			if not staying[piece.slot] then
				worn[piece.slot] = piece.itemId
			end
		end
		return worn
	end)
	return if ok then result else nil
end

local function detachWorn(player, toChest)
	if equipment == nil or not ready(player) or not Port.isLoaded(player) then
		return
	end
	local okStaying, staying = pcall(function()
		return stayingSlots(player, Port.wornPieces(player))
	end)
	if not okStaying then
		warn("[Eldoria] worn equipment not detached: " .. tostring(staying))
		return
	end
	local pieces = nil -- the detached pieces; nil until the owner answered
	local function detach()
		local ok, result = pcall(equipment.reconcileReplace, player, staying, toChest)
		if ok then
			pieces = result
		else
			pieces = {}
			warn("[Eldoria] worn equipment not detached: " .. tostring(result))
		end
	end
	if weaponRecords ~= nil then
		-- The records of exactly these pieces go to the stash with them. A record error never stops the journey.
		local ok, err = pcall(weaponRecords.releaseWorn, player, true, function()
			detach()
			-- Last slot first: an arrival fills weapon1 first and takes the newest record of its item.
			local ids = {}
			for i = #pieces, 1, -1 do
				table.insert(ids, pieces[i].instanceId)
			end
			return ids
		end)
		if not ok then
			warn("[Eldoria] records of the worn equipment not moved: " .. tostring(err))
		end
	end
	if pieces == nil then
		detach()
	end
	for _, piece in ipairs(pieces) do
		if losesExtras(piece) then
			warn("[Eldoria] worn " .. tostring(piece.itemId) .. " travels without its extras")
		end
	end
	if #pieces > 0 then
		reportMoved(player)
	end
end

-- The pieces leave the item ledger; the caller keeps them (the extraction stash of a run).
function Port.detachWorn(player)
	detachWorn(player, false)
end

-- The same pieces go into the settlement chest instead, in one ledger batch (a departure from the hub).
function Port.stashWorn(player)
	detachWorn(player, true)
end

--[[
	The settlement chest (ADR 0027 slice 4a): its content are the ledger entries with the location "stash". Only
	SettlementSession decides what may move; `chest` is what happens to the stash entries (LedgerGridOps, StashChange).
	Every function is one ledger batch without a yield: all or nothing.
	  stashEntries(player) -> { { instanceId, itemId, quantity, attributes? } } in the order of the ledger, as copies;
	      nil without a record
	  stashDeposit(player, itemId, count, chest) -> (ok, code)    grid -> chest, with the weapon records
	  stashWithdraw(player, itemId, count, chest) -> (ok, code)   chest -> grid. Refuses like a grant (also while the
	      grants are closed). The weapon records are the caller's part (Port.stashGrant around it).
	  stashPay(player, cost) -> (ok, code)      a price { [itemId] = count } leaves the grid as a whole
	  stashImport(player, change), stashClear(player) -> (ok, code)   bulk: an arrival, a departure. They touch stash
	      entries only. Nobody has asked for them by a remote, so neither load state nor grants are checked.
	Codes: "full", "invalid", "unavailable".
]]
function Port.stashEntries(player)
	local record = store and store.record(player)
	if record == nil then
		return nil
	end
	local list = {}
	for _, entry in ipairs(record.entries) do
		if entry.location == "stash" then
			local attributes = nil
			if entry.attributes ~= nil then
				attributes = {}
				for key, value in pairs(entry.attributes) do -- scalars, or one more map of scalars (ItemLedger)
					attributes[key] = if type(value) == "table" then table.clone(value) else value
				end
			end
			table.insert(list, {
				instanceId = entry.instanceId,
				itemId = entry.itemId,
				quantity = entry.quantity,
				attributes = attributes,
			})
		end
	end
	return list
end

local function moveStash(player, request)
	local called, planned, code = pcall(gate.planStash, player, request)
	if not called then
		warn("[Eldoria] chest " .. request.kind .. " raised: " .. tostring(planned))
		return false, "unavailable"
	elseif planned == nil then
		return false, if code == "full" then "full" else "unavailable"
	end
	return Inventory.commitPlanned(player, planned)
end

function Port.stashDeposit(player, itemId, count, chest)
	if not started or not hasInventory(player) or not Port.isLoaded(player) then
		return false, "unavailable"
	end
	local function move()
		return moveStash(player, { kind = "deposit", itemId = itemId, quantity = count, chest = chest })
	end
	if weaponRecords == nil then
		return move()
	end
	return weaponRecords.stashRemoval(player, itemId, move)
end

function Port.stashWithdraw(player, itemId, count, chest)
	if not started or not hasInventory(player) or Port.grantsClosed(player) or not Port.isLoaded(player) then
		return false, "unavailable"
	end
	if not Adapter.isValidId(itemId) or type(count) ~= "number" or count < 1 or count % 1 ~= 0 then
		return false, "invalid"
	end
	-- Weight, slots and grid, as for every other way into the inventory.
	if not Inventory.canAccept(player, { [itemId] = count }) then
		return false, "full"
	end
	return moveStash(player, { kind = "withdraw", itemId = itemId, quantity = count, chest = chest })
end

function Port.stashPay(player, cost)
	if not started or not hasInventory(player) or not Port.isLoaded(player) then
		return false, "unavailable"
	end
	return Inventory.exchange(player, cost, {})
end

local function bulkStash(player, name, ...)
	local record = store and store.record(player)
	if record == nil then
		return false, "unavailable"
	end
	local translated = translator[name](record, ...)
	local ok, code, reason = translated.ok, translated.code, translated.reason
	if ok and #translated.ops > 0 then
		local called
		called, ok, code, reason = pcall(bulk.apply, player, translated.ops)
		if not called then
			ok, code, reason = false, "error", ok
		end
	end
	if not ok then
		warn(string.format("[ledger] %s refused: code=%s reason=%s", name, tostring(code), tostring(reason)))
		return false, "unavailable"
	end
	reportMoved(player) -- the client compares the revision of the record, which has moved
	return true
end

function Port.stashImport(player, change)
	return bulkStash(player, "stashImport", change)
end

function Port.stashClear(player)
	return bulkStash(player, "stashClear")
end

--[[
	Unit attributes (ADR 0027 slice 4b-2 step 6), for the owner of the weapon conditions. He is built before Port.start
	with closures over these functions. Without options.weapons plan and commit refuse with "unavailable".
	  itemRecord(player) -> the frozen item record, or nil. Read only.
	  planAttributes(player, request) -> (planned) | (nil, code)    InventoryGate.planAttributes; changes nothing
	  commitAttributes(player, planned) -> (true) | (false, code)   through the vendor, so the slots follow a used kit.
	      False means that nothing was changed. When the vendor raises (a listener after the commit, for example), the
	      record decides: another one than the plan was made on = committed, which answers true and warns.
]]
function Port.itemRecord(player)
	return if store ~= nil then store.record(player) else nil
end

function Port.planAttributes(player, request)
	if not started or mayLeave == nil then
		return nil, "unavailable"
	end
	return gate.planAttributes(player, request)
end

function Port.commitAttributes(player, planned)
	if not started or mayLeave == nil or not hasInventory(player) or not Port.isLoaded(player) then
		return false, "unavailable"
	end
	local before = store.record(player)
	local called, ok, code = pcall(Inventory.commitPlanned, player, planned)
	if called then
		return ok, code
	end
	local committed = type(planned) == "table" and planned.base == before and store.record(player) ~= before
	warn(
		string.format(
			"[Eldoria] attribute commit raised (%s): %s",
			if committed then "committed" else "nothing changed",
			tostring(ok)
		)
	)
	if committed then
		return true
	end
	return false, "unavailable"
end

function Port.equipArrived(player, slot, itemId)
	if not ready(player) or equipment == nil then
		return false
	end
	local ok = false
	for _, stack in ipairs(gate.view(player).stacks) do
		if stack.itemId == itemId then
			ok = equipment.equipArrived(player, stack.instanceId, slot) == true
			break
		end
	end
	if ok then
		reportMoved(player)
	end
	return ok
end

function Port.unequip(player, slot)
	if not ready(player) or equipment == nil then
		return false, "unavailable"
	end
	return equipment.unequip(player, slot)
end

-- S2b-2c: true when the held-Tool item may be equipped given the worn offhand piece. Allows when
-- the Port is not ready or the owner is absent (no durable value changes either way).
function Port.weaponAllowed(player, itemId)
	if not ready(player) or equipment == nil then
		return true
	end
	local ok, allowed, code = pcall(equipment.weaponAllowed, player, itemId)
	if not ok then
		warn("[Eldoria] weaponAllowed raised (allowed): " .. tostring(allowed))
		return true
	end
	if allowed == false then
		return false, code
	end
	return true
end

-- The player left: the record is dropped and can never be created again, also when none existed.
function Port.forget(player)
	forgotten[player] = true
	loadRests[player] = nil
	if store then
		store.forget(player)
	end
	if equipment ~= nil then
		pcall(equipment.forget, player)
	end
	if inventorySync then
		inventorySync.forget(player)
	end
end

return Port
