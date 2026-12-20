--[[
	Eldoria – SurvivorCore Layer 1 port (ModuleScript, server only), plus the Layer 2 combat boot
	(Port.startCombat; see the comment above that function). SurvivorCore is the permanent
	inventory, melee and enemy-AI path; there are no feature flags.

	Required ONLY by EldoriaServer.server.luau, which halts with error() if Port.start() or
	Port.startCombat() returns false. No separate boot Script exists, so
	there is no race with EldoriaServer. The root module's start() (vendor init.luau:113) is
	NEVER called and the root module is never required: start() would boot
	Movement (overwrites race WalkSpeed), LootBags (clears inventory on death), Consequences and
	Combat. Only the Inventory system is booted, from its own entry points:

	  require(shared.InventoryConfig)            -- defines the "Inventory" section (InventoryConfig.luau:39)
	  Config.override("Inventory", delta)        -- foundation/Config.luau:41
	  Registries.Items.register(def)             -- registries/init.luau:13, foundation/Registry.luau:29
	  Inventory.start()                          -- systems/Inventory.luau:939

	Vendor modules are required lazily inside Port.start(), never at module load. SurvivorCore
	creates its own SurvivorCoreRemotes folder and SurvivorCoreItemData value in ReplicatedStorage
	(shared/Remotes.luau:20, shared/ItemData.luau:26); the Studio-authored Eldoria Remotes folder
	is not touched. Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))

local Port = {}

local started = false
local Inventory = nil -- vendor systems/Inventory module table after start()
local capacity = 1
local ledgers = {} -- [player] = { overflow = { Overflow }, quarantine = { Quarantined } }

local combatStarted = false
local Mobs = nil -- vendor systems/Mobs module table after startCombat()

-- Boots the vendored Inventory system only. Returns true when ready.
function Port.start()
	if started then
		return true
	end
	local root = ReplicatedStorage:WaitForChild("SurvivorCore", 10)
	if not root then
		warn("[Eldoria] SurvivorCore not mapped – SurvivorCore inventory not started.")
		return false
	end
	local ok, err = pcall(function()
		local Config = require(root.foundation.Config)
		require(root.shared.InventoryConfig)
		local Registries = require(root.registries)

		-- Layer 2: Tool defs always carry the melee weapon fields.
		local defs, rejected = Adapter.toItemDefs(ItemData.Items)
		for _, entry in ipairs(rejected) do
			warn("[Eldoria] SurvivorCore cannot register item id " .. tostring(entry.itemId))
		end
		capacity = Adapter.slotCapacity(ItemData.Items)
		Config.override("Inventory", Adapter.inventoryConfig(capacity))
		for _, def in ipairs(defs) do
			Registries.Items.register(def)
		end

		local inventory = require(root.systems.Inventory)
		inventory.start()
		Inventory = inventory
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore inventory failed to start: " .. tostring(err))
		return false
	end
	started = true
	print("[Eldoria] SurvivorCore inventory online (Layer 1; saves are off until persistence v2).")
	return true
end

--[[
	Layer 2: boots SurvivorCore Mobs + Combat only (never Progression, LootBags, Movement, bows UI,
	carcasses or the vendor tool-equip system). Requires Port.start() to have succeeded (Combat requires Inventory,
	vendor systems/Combat.luau:32, and reads the Items registry filled there).

	  require(shared.MobsConfig / shared.CombatConfig)   -- define the "Mobs" / "Combat" sections
	  Mobs.damage wrapped (see below)                    -- Combat.luau:139 resolves it per call
	  Mobs.start()                                       -- systems/Mobs.luau:572 (scheduler)
	  Combat.start()                                     -- systems/Combat.luau:376 (CombatSwing etc.)

	SurvivorCore has no damage hook (foundation/Hooks.luau:60), so the port replaces Mobs.damage on
	the shared module table with a wrapper (no vendor patch) that
	  1. applies the attacker's race DamageMult character attribute (Adapter.scaleDamage), and
	  2. stamps LastDamagerUserId on the enemy BEFORE the Humanoid takes damage, so Eldoria's own
	     Died handler credits loot to the right player (Eldoria stays loot/XP authority).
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

		local rawDamage = mobs.damage
		mobs.damage = function(model, amount, source)
			local mult = nil
			if typeof(source) == "Instance" and source:IsA("Player") then
				local character = source.Character
				mult = character and character:GetAttribute("DamageMult")
				local hum = model and model:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health > 0 then
					model:SetAttribute("LastDamagerUserId", source.UserId)
				end
			end
			return rawDamage(model, Adapter.scaleDamage(amount, mult), source)
		end

		mobs.start()
		combat.start()
		Mobs = mobs
	end)
	if not ok then
		warn("[Eldoria] SurvivorCore combat failed to start: " .. tostring(err))
		return false
	end
	combatStarted = true
	print("[Eldoria] SurvivorCore combat online (Layer 2: Mobs + Combat, melee only).")
	return true
end

-- Hands an Eldoria enemy to SurvivorCore Mobs. The model must already be parented to Workspace
-- (spawn position is read from it). Attributes are set first so resolveMob (Mobs.luau:59) sees
-- them. Returns true when adopted; the caller must then leave the enemy to SurvivorCore's AI.
function Port.adoptEnemy(model, config)
	if not combatStarted then
		return false
	end
	for name, value in pairs(Adapter.mobAttributes(config)) do
		model:SetAttribute(name, value)
	end
	local ok, state = pcall(Mobs.adopt, model)
	if not ok then
		warn("[Eldoria] SurvivorCore could not adopt " .. model.Name .. ": " .. tostring(state))
		return false
	end
	return state ~= nil
end

local function ledgerOf(player)
	local ledger = ledgers[player]
	if not ledger then
		ledger = { overflow = {}, quarantine = {} }
		ledgers[player] = ledger
	end
	return ledger
end

-- Inventory.add can place partially (systems/Inventory.luau:177-225, :351); measure what landed.
local function grant(player, itemId, qty)
	local before = Inventory.getQty(player, itemId)
	Inventory.add(player, itemId, qty)
	local granted = Inventory.getQty(player, itemId) - before
	if granted < qty then
		table.insert(
			ledgerOf(player).overflow,
			{ itemId = itemId, qty = qty - granted, reason = "sc-rejected" }
		)
		warn(
			string.format(
				"[Eldoria] SurvivorCore kept %d of %d %s; remainder in overflow ledger.",
				granted,
				qty,
				itemId
			)
		)
	end
	return granted
end

-- Eldoria itemId -> count projection of the live SurvivorCore inventory.
function Port.projection(player)
	return Adapter.projectSlots(Inventory.getSlots(player))
end

-- Replaces the player's SurvivorCore inventory with a v1 itemId -> count table (session start
-- and persistence load). Returns the projection.
function Port.replace(player, v1Inventory)
	Inventory.clearAll(player, { equipment = false })
	local blob = { Inventory = v1Inventory }
	local snapshot = Adapter.fromV1(blob, ItemData.Get, { capacity = capacity })
	ledgers[player] = { overflow = snapshot.overflow, quarantine = snapshot.quarantine }
	for _, slot in ipairs(snapshot.slots) do
		grant(player, slot.itemId, slot.qty)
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

-- Returns the amount actually granted; any remainder is kept in the overflow ledger.
function Port.add(player, itemId, count)
	local n = math.floor(tonumber(count) or 0)
	if n <= 0 then
		return 0
	end
	return grant(player, itemId, n)
end

function Port.remove(player, itemId, count)
	local n = math.floor(tonumber(count) or 0)
	if n <= 0 then
		return true
	end
	return Inventory.remove(player, itemId, n)
end

function Port.ledger(player)
	return ledgers[player]
end

function Port.forget(player)
	ledgers[player] = nil
end

return Port
