--[[
	Eldoria – Main Server Script
	Handles: inventory, harvesting, crafting, item usage, enemy spawning and stats, loot, and the
	starter chest. SurvivorCore (vendored) is the permanent inventory, melee, enemy-AI,
	crafting, harvesting, achievement and quest authority; Eldoria keeps loot and pays quest
	rewards. There is no XP system.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local Adapter = require(ReplicatedStorage.Eldoria.SurvivorCoreAdapter)
local StarterKit = require(ReplicatedStorage.Eldoria.StarterKit)
local QuestDefs = require(ReplicatedStorage.Eldoria.QuestDefs)
local GameMode = require(ReplicatedStorage.Eldoria.GameMode)
local WorldGrantRules = require(ReplicatedStorage.Eldoria.WorldGrantRules)
local SpillRules = require(ReplicatedStorage.Eldoria.SpillRules)
local HealingUse = require(ReplicatedStorage.Eldoria.HealingUse)
local LoadReadiness = require(ReplicatedStorage.Eldoria.LoadReadiness)
-- What this place boots (hub, realm or sandbox); the sandbox keeps every system on.
local placeBoot = require(ReplicatedStorage.Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId)
-- Studio-only test save of the hub (ADR 0028). False everywhere else: then nothing waits and nothing is handed out.
local StudioTestSave = require(script.Parent.StudioTestSave)
local testSaveActive = StudioTestSave.isActive(game:GetService("RunService"):IsStudio(), placeBoot.role)
-- Figure enemies and people: creates the Creatures folder now, loads the assets in the background.
local FigureLibrary = require(script.Parent.FigureLibrary)
FigureLibrary.start()
-- Exchangeable mouths of the player figures, loaded in the background.
require(script.Parent.MouthLibrary).start()
local EnemyRigBuilder = require(script.Parent.EnemyRigBuilder)
-- Switch of the jointed enemy models and the camps that use them (default off), read once at boot.
local enemyRigs = ServerStorage:GetAttribute("EldoriaEnemyRigs") == true
if enemyRigs then
	EnemyRigBuilder.start() -- loaded in the background; after FigureLibrary, whose loader it uses
end
-- Archers and casters that shoot (docs/ENEMY-AI.md); default off, and only together with the switch above.
local enemyRanged = require(ReplicatedStorage.Eldoria.EnemyShotRules).enabled(
	enemyRigs,
	ServerStorage:GetAttribute("EldoriaEnemyRanged")
)
require(script.Parent.WildlifeLibrary).start() -- registers the wolf model before the first spawn round
local Remotes = ReplicatedStorage.Eldoria.Remotes
-- Telemetry hooks (issue #19, ADR 0023 amendment 3): called only AFTER the committed outcome; the hub never yields or throws.
local TelemetryHub = require(script.Parent.TelemetryHub)
local LiveConfig = require(script.Parent.LiveConfig)
local WeaponDefs = require(ReplicatedStorage.Eldoria.WeaponDefs)
local ShieldDefs = require(ReplicatedStorage.Eldoria.ShieldDefs)
local WeaponLoot = require(script.Parent.WeaponLoot)
local ArmorLoot = require(script.Parent.ArmorLoot)
local SupplyLoot = require(script.Parent.SupplyLoot)
local EnemyWeapons = require(script.Parent.EnemyWeapons)
local KnockbackRules = require(script.Parent.KnockbackRules)
local EnemyStats = require(script.Parent.EnemyStats)
local EnemyRankLoot = require(script.Parent.EnemyRankLoot)
local RangedWeapon = require(ReplicatedStorage.Eldoria.RangedWeapon)
local RangedWeaponParts = require(ReplicatedStorage.Eldoria.RangedWeaponParts)
local ItemRules = require(script.Parent.ItemRules)
local WeaponInstances = require(script.Parent.WeaponInstances)
local HandTools = require(script.Parent.HandTools)
local RaceToolGrip = require(script.Parent.RaceToolGrip)
local EquipmentView = require(ReplicatedStorage.Eldoria.EquipmentView)
local WeaponConditionProtocol = require(ReplicatedStorage.Eldoria.WeaponConditionProtocol)
local WeaponConditionOutbox = require(ReplicatedStorage.Eldoria.WeaponConditionOutbox)

-- Rows that enemies may drop. Invalid content disables weapon drops (reported) instead of granting it.
local weaponDropRows = WeaponDefs.rows
-- People whose weapons this realm favours; nil outside the four realms.
local weaponRealmPeople = require(ReplicatedStorage.Eldoria.PlaceConfig).weaponPeopleOf(game.PlaceId)
do
	local problems = WeaponLoot.validate(WeaponDefs.rows, RangedWeapon.isRanged, {
		itemExists = function(itemId)
			return ItemData.Get(itemId) ~= nil
		end,
		realmPools = true,
	})
	if #problems > 0 then
		warn("[Eldoria] weapon drops disabled: " .. table.concat(problems, "; "))
		weaponDropRows = {}
	end
end

-- Armor drops are disabled (reported) instead of granting invalid content.
local armorDropsOk = true
do
	local problems = ArmorLoot.validate(ItemData.Items)
	if #problems > 0 then
		warn("[Eldoria] armor drops disabled: " .. table.concat(problems, "; "))
		armorDropsOk = false
	end
end

-- Supply (bandage) drops are disabled (reported) instead of granting invalid content.
local supplyDropsOk = true
do
	local problems = SupplyLoot.validate(function(itemId)
		return ItemData.Items[itemId] ~= nil
	end)
	if #problems > 0 then
		warn("[Eldoria] supply drops disabled: " .. table.concat(problems, "; "))
		supplyDropsOk = false
	end
end

-- Invalid rank loot data (reported) makes every enemy drop like a rank without bonus and scale.
local rankLootOk = true
do
	local problems = EnemyRankLoot.validate(EnemyStats.Ranks)
	if #problems > 0 then
		warn("[Eldoria] loot by rank disabled: " .. table.concat(problems, "; "))
		rankLootOk = false
	end
end

-- SurvivorCore is the permanent path: inventories[player] is a projection of the SurvivorCore
-- inventory (Layer 1), and SurvivorCore Mobs + Combat are the only melee and enemy-AI authority
-- (Layer 2), SurvivorCore Crafting is the crafting authority (Layer 3a) and SurvivorCore
-- Harvesting is the harvest authority for ResourceNodes (Layer 3b); Progression + Achievements
-- (Layer 3c, booted below after notify) track counters and unlocks; Eldoria keeps loot. Quests
-- (Layer 4B), the Hunger/Thirst survival stats (Layer 5A) and sprint movement (Layer 6) boot
-- after progression.
-- There is no fallback: if any boot fails the server stops here.
local SurvivorCorePort = require(script.Parent.EldoriaSurvivorCorePort)
if not SurvivorCorePort.start() then
	error("[Eldoria] SurvivorCore inventory failed to start – server halted (no fallback inventory).")
end
if not SurvivorCorePort.startCombat() then
	error("[Eldoria] SurvivorCore combat failed to start – server halted (no fallback melee or enemy AI).")
end
-- The mind of every enemy (ADR 0026): senses, decisions, tactics and groups. Without it enemies stand still.
if
	not SurvivorCorePort.setEnemyMind(function(mobs, directional)
		return require(script.Parent.EnemyHost).new(mobs, directional, enemyRanged)
	end)
then
	error("[Eldoria] enemy mind not installed – server halted (no fallback enemy AI).")
end
if enemyRanged then
	SurvivorCorePort.setEnemyShots(
		require(script.Parent.EnemyShotService).start(SurvivorCorePort.shotRecipients)
	)
end
if not SurvivorCorePort.startCrafting() then
	error("[Eldoria] SurvivorCore crafting failed to start – server halted (no fallback crafting).")
end
if not SurvivorCorePort.startHarvesting() then
	error("[Eldoria] SurvivorCore harvesting failed to start – server halted (no fallback harvesting).")
end

local inventories = {} -- [player] = {itemId = count}

-- Session-only weapon instances (docs/WEAPON-ITEMS.md): one record (rolled rarity and damage, wear) per owned
-- WeaponDefs or ShieldDefs unit, rolled with a random server salt and then kept. Bad rarity weights disable the layer
-- (reported); every weapon then keeps its definition damage and shields never wear.
local weaponRules, weaponStore = nil, nil
local announceWeapon = nil -- assigned below, after notify
local weaponBindingsChanged = nil -- assigned below, after markWeaponConditions
local shieldWorn = nil -- assigned below, after notify
do
	local rows = table.clone(WeaponDefs.rows)
	for _, row in ipairs(ShieldDefs.rows) do
		table.insert(rows, row)
	end
	local rules, problems = WeaponInstances.new({ itemRules = ItemRules, rows = rows })
	if rules then
		weaponRules = rules
		weaponStore = rules.newStore(Random.new():NextInteger(1, 2147483647), ItemData.Get, {
			-- With the worn pieces, which neither Port function contains: a record stays bound to the instance id,
			-- which equip and unequip keep.
			projection = function(player)
				local counts, stackIds =
					SurvivorCorePort.projection(player), SurvivorCorePort.stackIds(player)
				for _, worn in ipairs(SurvivorCorePort.wornPieces(player)) do
					counts[worn.itemId] = (counts[worn.itemId] or 0) + 1
					stackIds[worn.itemId] = stackIds[worn.itemId] or {}
					table.insert(stackIds[worn.itemId], worn.instanceId)
				end
				return counts, stackIds
			end,
			worn = SurvivorCorePort.wornPieces,
			shieldWorn = function(player, notice, record)
				shieldWorn(player, notice, record)
			end,
			userId = function(player)
				return player.UserId
			end,
			bindingsChanged = function(player)
				weaponBindingsChanged(player)
			end,
			announce = function(player, record)
				announceWeapon(player, record)
			end,
			warn = function(message)
				warn("[Eldoria] " .. message)
			end,
		})
		SurvivorCorePort.setWeaponRecords(weaponStore)
	else
		warn("[Eldoria] weapon instances disabled: " .. table.concat(problems, "; "))
	end
end

-- Rarity and durability of the held weapons for their owner (docs/WEAPON-ITEMS.md "Weapon condition"). Display data
-- only. The remote is created further down, right after InventoryCommand; until then a send counts as failed.
local weaponConditionRemote = nil
local weaponConditionTasks = {} -- [player] = thread of the next flush, at most one
local weaponConditions = WeaponConditionOutbox.new({
	clock = os.clock,
	build = function(player, rev)
		return WeaponConditionProtocol.encode(
			weaponStore.conditionsFor(player),
			rev,
			weaponStore.stacksFor(player)
		)
	end,
	send = function(player, message)
		local remote = weaponConditionRemote
		return remote ~= nil and pcall(function()
			remote:FireClient(player, message)
		end)
	end,
	same = WeaponConditionProtocol.samePayload,
	empty = WeaponConditionProtocol.encode({}, 0, {}),
})

local function cancelWeaponConditionTask(player)
	local thread = weaponConditionTasks[player]
	weaponConditionTasks[player] = nil
	if thread then
		task.cancel(thread)
	end
end

local function scheduleWeaponConditions(player)
	cancelWeaponConditionTask(player)
	local seconds = weaponConditions.delay(player, os.clock())
	if seconds then
		weaponConditionTasks[player] = task.delay(seconds, function()
			weaponConditionTasks[player] = nil -- this thread; it must not cancel itself
			if weaponConditions.flush(player) == "gave-up" then
				warn("[Eldoria] weapon condition not sent to " .. player.Name)
			end
			scheduleWeaponConditions(player)
		end)
	end
end

-- Only for a player with a live inventory: nothing is scheduled again after the leave cleanup.
local function markWeaponConditions(player)
	if weaponStore and inventories[player] then
		weaponConditions.markDirty(player)
		scheduleWeaponConditions(player)
	end
end

-- Also for a store step that no inventory sync follows.
weaponBindingsChanged = markWeaponConditions

-- Records follow the live inventory. Never throws (it runs inside every inventory sync).
local function ensureWeaponInstances(player)
	if weaponStore == nil then
		return
	end
	local ok, err = pcall(weaponStore.align, player)
	if not ok then
		warn("[Eldoria] weapon instances failed for " .. player.Name .. ": " .. tostring(err))
	end
	-- On every call: a deposit or withdrawal moved its records already, so align itself changes nothing then.
	markWeaponConditions(player)
end

-- Melee damage of the worn piece the held Tool stands for; nil = definition damage. The Tool only says which piece (the
-- server set its InstanceId, a client cannot change it here) and the store checks that this piece is worn. swing
-- remembers the record, so the wear of the hit lands on the weapon that dealt it.
if
	weaponStore
	and not SurvivorCorePort.setWeaponResolver(function(player, tool, _def, itemId)
		local record = weaponStore.swing(player, itemId, tool:GetAttribute("InstanceId"))
		local resolved = record and weaponRules.resolve(record, ItemData.Get(itemId))
		return resolved and resolved.damage
	end)
then
	warn("[Eldoria] weapon resolver not installed: weapons use their definition damage.")
end

-- Tooltip payload of the worn instance, else of the best one in the backpack (plain data), or nil. Server only; the
-- client transport is issue #93.
local function getTooltip(player, itemId)
	local record = weaponStore and weaponStore.activeFor(player, itemId)
	local row = WeaponDefs.byId[itemId] or ShieldDefs.byId[itemId]
	return record and weaponRules.tooltip(record, ItemData.Get(itemId), row)
end
local chestOpened = {} -- [userId] = true

-- G2b-2b-3a: value that did not fit (enemy loot remainder, quest payout.missing, the load path of
-- replaceInventory) becomes 'spill' ground bags. The ground-bag service is created further down
-- (GROUND BAGS), after the callers below are defined, so the spill function is forward-declared here and
-- assigned there; while it is nil a loss waits in the per-player queue. A queued loss spawns at the
-- player's root once a live character exists; on PlayerRemoving it is dropped with a warning
-- (bags and queues are session-only, saves are OFF). Anyone may loot a spill bag.
local spillQueue = SpillRules.newQueue() -- [player] = basket waiting for a live character
local spillLoss -- function(player, basket, origin: Vector3?, ignore: Instance?); nil until GROUND BAGS

-- Queues a loss for a player still in the game; a player who left loses it (reported).
local function queueLoss(player, basket)
	if SpillRules.total(basket) <= 0 then
		return
	end
	if player.Parent ~= Players then
		warn(
			"[Eldoria] spill for "
				.. player.Name
				.. " lost: player left ("
				.. SpillRules.total(basket)
				.. " unit(s), saves are off)"
		)
		return
	end
	-- G2b-2b-3b: the queue is bounded (SpillRules.MAX_QUEUE_ENTRIES ids); what does not fit is lost.
	local reportedLost = SpillRules.enqueue(spillQueue, player, basket)
	if SpillRules.total(reportedLost) > 0 then
		warn(
			"[Eldoria] spill queue for "
				.. player.Name
				.. " is full: "
				.. SpillRules.total(reportedLost)
				.. " unit(s) lost (saves are off)"
		)
	end
end

-- Spills now when the ground-bag service exists, otherwise queues. Never throws.
local function queueOrSpill(player, basket, origin, ignore)
	local ok, err = pcall(function()
		if spillLoss ~= nil then
			spillLoss(player, basket, origin, ignore)
		else
			queueLoss(player, basket)
		end
	end)
	if not ok then
		warn("[Eldoria] spill failed: " .. tostring(err))
	end
end

-- ========================= INVENTORY =========================

-- G3b-2B: the ONE InventoryCommand RemoteEvent (docs/INVENTORY-PROTOCOL.md). Created further down
-- (INVENTORY COMMANDS), after the ground bags and spillPosition exist; nil until then, and every
-- push below is a no-op while it is nil.
local inventoryCommandRemote = nil
local lastPushedRev = {} -- [player] = revision of the last grid snapshot that reached FireClient

-- Pushes the grid snapshot (Port.gridSnapshot already returns the encoded message). nil (port not
-- ready) sends and records nothing; an unchanged revision is skipped unless forced. The revision is
-- recorded ONLY after FireClient succeeded. Never throws, never yields.
local function pushGridSnapshot(player, force)
	local remote = inventoryCommandRemote
	if remote == nil then
		return
	end
	local okMsg, msg = pcall(SurvivorCorePort.gridSnapshot, player)
	if not okMsg then
		warn("[Eldoria] grid snapshot failed: " .. tostring(msg))
		return
	end
	if msg == nil then
		return
	end
	if not force and msg.rev == lastPushedRev[player] then
		return
	end
	local okFire, err = pcall(function()
		remote:FireClient(player, msg)
	end)
	if not okFire then
		warn("[Eldoria] grid snapshot push failed: " .. tostring(err))
		return
	end
	lastPushedRev[player] = msg.rev
end

-- HandTools.reconcile for one player, reported instead of raised; assigned below, after makeToolInstance.
local reconcileHandTools = nil

-- Every change of the grid and of the worn pieces ends here, so this is also where the Tools follow them.
local function syncInventory(player, force)
	local inv = inventories[player]
	if inv then
		ensureWeaponInstances(player)
		reconcileHandTools(player)
		-- Layer 4A: the deferred inventory:changed flush skips this projection now.
		SurvivorCorePort.notePushed(player, inv)
		Remotes.SyncInventory:FireClient(player, inv)
		-- Keep the persistence system's snapshot up to date
		local bridge = ServerStorage:FindFirstChild("EldoriaInventoryChanged")
		if bridge then
			bridge:Fire(player, inv)
		end
		pushGridSnapshot(player, force)
	end
end

-- G2b-2b-2: all or nothing. Returns Port.add's (ok, code); a refused add ("full") changes nothing,
-- so the caller keeps the item in the world. Syncs only on success.
-- chest (optional): the units come out of the settlement chest; what happens to its entries (Port.stashWithdraw).
local function addItem(player, itemId, count, chest)
	if not inventories[player] then
		return false, "unavailable"
	end
	if not ItemData.Get(itemId) then
		return false, "invalid"
	end
	local ok, code
	if chest ~= nil then
		ok, code = SurvivorCorePort.stashWithdraw(player, itemId, count, chest)
	else
		ok, code = SurvivorCorePort.add(player, itemId, count)
	end
	if not ok then
		return false, code
	end
	inventories[player] = SurvivorCorePort.projection(player)
	syncInventory(player)
	return true
end

-- One all-or-nothing basket ({ [itemId] = count }); syncs only on success.
local function addBasket(player, basket)
	if not inventories[player] then
		return false, "unavailable"
	end
	local ok, code = SurvivorCorePort.addBasket(player, basket)
	if not ok then
		return false, code
	end
	inventories[player] = SurvivorCorePort.projection(player)
	syncInventory(player)
	return true
end

local function removeItem(player, itemId, count)
	local inv = inventories[player]
	if not inv then
		return false
	end
	if not SurvivorCorePort.remove(player, itemId, count) then
		return false
	end
	inventories[player] = SurvivorCorePort.projection(player)
	syncInventory(player)
	return true
end

-- Layer 4A: inventory changes made by SurvivorCore systems themselves (quest rewards next) reach
-- the client through the same syncInventory path; the port coalesces bursts and skips unchanged
-- projections and changes during Port.replace.
if
	not SurvivorCorePort.onInventoryChanged(function(player, projection)
		if not inventories[player] then
			return
		end
		inventories[player] = projection
		syncInventory(player)
	end)
then
	error(
		"[Eldoria] SurvivorCore inventory sync failed to register – server halted (no client inventory sync)."
	)
end

local function notify(player, message, color)
	Remotes.Notify:FireClient(player, message, color and tostring(color) or nil)
end

-- A new weapon, or one back from the stash: rarity, damage and durability (no other UI shows them yet).
announceWeapon = function(player, record)
	local text = weaponRules.describe(record, ItemData.Get(record.itemId))
	if text then
		notify(player, text, "green")
	end
end

if
	weaponStore
	and not SurvivorCorePort.onCombatHit(function(ctx)
		local notice, record = weaponStore.wearHit(ctx)
		markWeaponConditions(ctx.attacker) -- also without a notice: an ordinary hit wears too
		if notice then
			local name = ItemData.Get(record.itemId).Name
			notify(
				ctx.attacker,
				if notice == "broken"
					then "Your " .. name .. " is broken: it does half damage now."
					else "Your "
						.. name
						.. " is badly worn: "
						.. record.condition.durability
						.. "/"
						.. record.condition.maxDurability,
				"yellow"
			)
		end
	end)
then
	warn("[Eldoria] weapon wear not installed: weapons do not wear.")
end

-- Knockback: a melee hit or a thrown spear pushes a surviving enemy away from the attacker. Its own hook, so it does not
-- depend on the weapon records. No yield. Players are never pushed (Mobs.push knows only enemies). ctx.shoved tells
-- vendor Combat whether the enemy really was pushed (hit reaction of the directional melee prototype). Of a combo
-- (ctx.comboStep, the same prototype) only the last blow pushes, also shortly after another push.
if
	not SurvivorCorePort.onCombatHit(function(ctx)
		if not (type(ctx.victimHpLeft) == "number" and ctx.victimHpLeft > 0) then
			return
		end
		if ctx.comboStep ~= nil and ctx.comboLast ~= true then
			return
		end
		local item = ItemData.Get(ctx.weapon)
		local studs = KnockbackRules.studs(item and item.weaponType, ctx.source)
		local character = ctx.attacker and ctx.attacker.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if studs > 0 and root then
			ctx.shoved = SurvivorCorePort.pushEnemy(ctx.victim, root.Position, studs, ctx.comboLast == true)
		end
	end)
then
	warn("[Eldoria] knockback not installed: hits do not push enemies.")
end

-- After every block that wore the worn shield (called by the weapon store); `notice` once per crossed threshold.
shieldWorn = function(player, notice, _record)
	markWeaponConditions(player)
	if notice then
		notify(
			player,
			if notice == "broken" then "Your shield broke" else "Your shield is almost broken",
			"yellow"
		)
	end
end

-- "Inventory full" through the existing Notify remote, at most once per player per 2 s.
local fullReadyAt = {} -- [player] = os.clock() time of the next allowed notice; cleared on leave
local function notifyFull(player)
	-- Not while the grant gate is closed: the inventory is not full then.
	if SurvivorCorePort.grantsClosed(player) then
		return
	end
	if WorldGrantRules.allowNotify(fullReadyAt, player, os.clock(), WorldGrantRules.FULL_NOTIFY_SECONDS) then
		notify(player, "Inventory full", "yellow")
	end
end

-- Layer 3c: SurvivorCore Progression + Achievements (session-only counters, no XP). Booted here,
-- after startHarvesting, so unlocks can use Eldoria's own notify (the vendor toast is off).
if
	not SurvivorCorePort.startProgression(function(player, def)
		notify(player, "Achievement unlocked: " .. tostring(def and def.name), "yellow")
	end)
then
	error("[Eldoria] SurvivorCore progression failed to start – server halted (no fallback achievements).")
end

-- Layer 4B: SurvivorCore Quests (auto-start, session-only). Rewards are paid once per player and
-- quest by the port (never by the vendor) and reach the client through the Layer 4A sync; this
-- callback reports the payout through Eldoria's notify and (G2b-2b-3a) spills payout.missing into
-- a 'spill' ground bag at the player's root, queued until a live character exists; a player who
-- already left loses it (reported).
if
	not SurvivorCorePort.startQuests(function(player, questId, payout)
		local okSpill, spillErr = pcall(function()
			local missing = SpillRules.fromMissing(type(payout) == "table" and payout.missing or nil)
			if SpillRules.total(missing) > 0 then
				queueOrSpill(player, missing, nil, nil)
			end
		end)
		if not okSpill then
			warn("[Eldoria] quest reward spill failed: " .. tostring(spillErr))
		end
		local message, color = QuestDefs.rewardMessage(
			QuestDefs.get(QuestDefs.Defs, questId),
			payout,
			function(itemId)
				local data = ItemData.Get(itemId)
				return data and data.Name
			end
		)
		if message then
			notify(player, message, color)
		end
	end)
then
	error("[Eldoria] SurvivorCore quests failed to start – server halted (no fallback quests).")
end

-- Layer 5A: boots the survival-stat system. It always registers Energy (sprint needs it, so this boot
-- is never skipped). Hunger + Thirst (slow drain, reset to full on respawn, session-only, never lethal)
-- are registered only in hardcore mode (GameMode.rules(CURRENT).survival, ADR 0020); EldoriaRegen
-- (hub only) treats missing attributes as fed, so normal-mode regeneration is unaffected.
if not SurvivorCorePort.startSurvival() then
	error(
		"[Eldoria] SurvivorCore survival stats failed to start – server halted (no fallback survival stats)."
	)
end

-- Layer 6: vendor Movement (sprint + Energy, server-authoritative). Boots after survival, which
-- registers Energy; the race WalkSpeedMult survives through the port's speed-factor attribute.
if not SurvivorCorePort.startMovement() then
	error("[Eldoria] SurvivorCore movement failed to start – server halted (no fallback sprint).")
end

-- ========================= TOOLS / EQUIP =========================

local VisualAssets = require(game:GetService("ServerStorage").EldoriaAssets.AssetLibrary)
local WeaponGrips = require(ReplicatedStorage.Eldoria.WeaponGrips)

-- INTERIM (PR 72 item-registry decision): IronSword visual built from an uploaded mesh. Explicit preload from
-- this composition root; it returns immediately and never delays onPlayerAdded. Tools made before it finishes
-- (or after a failure) use the prototype parts. See docs/MELEE-ANIMATION.md, "v3 longsword, code mesh path".
local CodeWeaponVisual = require(script.Parent.CodeWeaponVisual)
-- WeaponDefs rows with an uploaded mesh join a COPY of the data table; its own entries win.
local codeWeaponData = table.clone(require(ServerStorage.EldoriaAssets.CodeWeaponMeshes))
for _, row in ipairs(WeaponDefs.rows) do
	local meshEntry = WeaponDefs.codeMeshEntry(row)
	if meshEntry and codeWeaponData[row.id] == nil then
		codeWeaponData[row.id] = meshEntry
	end
end
-- One inert part per ammunition for the clients (BowArrowView); without it they show the plain wooden arrow.
local ammoMeshes = Instance.new("Folder")
ammoMeshes.Name = RangedWeapon.AMMO_MESHES
ammoMeshes.Parent = ReplicatedStorage
local function publishAmmoMesh(itemId, part, entry)
	part.Name = itemId
	part.Size = Vector3.new(entry.size.x, entry.size.y, entry.size.z)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Parent = ammoMeshes
end
local CodeWeapons
CodeWeapons = CodeWeaponVisual.new({
	data = codeWeaponData,
	createMeshPart = function(meshId)
		local part = game:GetService("AssetService"):CreateMeshPartAsync(Content.fromUri(meshId))
		part.Color = Color3.new(1, 1, 1) -- vertex colours are multiplied by the part colour (default grey)
		return part
	end,
	spawn = task.spawn,
	delay = task.delay,
	timeoutSeconds = 15,
	warn = warn,
	onReady = function(itemId)
		if codeWeaponData[itemId].weaponType == "ammo" then
			publishAmmoMesh(itemId, CodeWeapons.get(itemId))
		end
		if codeWeaponData[itemId].weaponType == "shield" then
			SurvivorCorePort.refreshWornLook() -- shields put on before their mesh was there
		end
	end,
})
CodeWeapons.preload()

-- Prototype tools; data in WeaponGrips.luau. Approved templates keep their authored Grip, except the OldSword and
-- IronSword templates with an Rx(+90) Grip (WeaponGrips.uprightTemplateTurn; their mesh axes are inferred from that
-- Grip, not verified in Studio).
-- Roll goes BEFORE pitch: Handle = Hand * Rx(-90) * Grip^-1, so this order turns the weapon about its own long axis
-- and leaves the blade direction alone; roll after pitch would swing the blade.
local function gripRotation(grip)
	return CFrame.Angles(0, 0, math.rad(grip.gripRollDeg or 0))
		* CFrame.Angles(math.rad(grip.gripPitchDeg), 0, 0)
end
-- NPC hold (WeaponGrips.figureLook / enemyLook): new pitch and, when given, gripPosZ; X, Y and the item's roll stay.
local function relookGrip(grip, itemId, look)
	if not look then
		return grip
	end
	local position = grip.Position
	return CFrame.new(position.X, position.Y, look.gripPosZ or position.Z)
		* gripRotation({
			gripPitchDeg = look.gripPitchDeg,
			gripRollDeg = WeaponGrips.getForItem(nil, itemId).gripRollDeg,
		})
end
local function prototypeGrip(weaponType, itemId)
	local grip = WeaponGrips.getForItem(weaponType, itemId)
	return CFrame.new(grip.gripPosX, grip.gripPosY, grip.gripPosZ) * gripRotation(grip)
end

-- Prototype axe (weaponType "axe", generic branch): head ("Blade") on the handle axis, 2.7 studs in total (was 6,
-- then 3.8). Head centre = -(handle half length + head half length). The handle behind the right hand was cut to
-- 0.3 studs (with WeaponGrips axe gripPosZ 0.55; hand-to-head-tip reach unchanged at 2.4) because the butt touched
-- torso/thigh in Studio. Reasoning: docs/MELEE-ANIMATION.md, Held-weapon grip.
local AXE_HANDLE_SIZE = Vector3.new(0.35, 0.35, 1.7)
local AXE_HEAD_SIZE = Vector3.new(0.45, 0.45, 1.0)
local AXE_HEAD_Z = -1.35

-- Prototype spear, hammer and dagger: geometry from WeaponDefs.prototypeParts (pure, tested). parts[1] is the Handle.
local PROTOTYPE_METAL = Color3.fromRGB(220, 220, 230)
local PROTOTYPE_WOOD = Color3.fromRGB(90, 60, 40)
local function buildPrototypeParts(tool, parts, peopleColor)
	local handle
	for _, spec in ipairs(parts) do
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Size = Vector3.new(spec.size.x, spec.size.y, spec.size.z)
		part.Color = if spec.tint == "metal"
			then PROTOTYPE_METAL
			elseif spec.tint == "wood" then PROTOTYPE_WOOD
			else peopleColor
		part.Material = if spec.tint == "metal" then Enum.Material.Metal else Enum.Material.Wood
		part.Massless = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		if handle then
			part.CFrame = handle.CFrame * CFrame.new(0, 0, spec.z)
		end
		part.Parent = tool
		if handle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = part
		else
			handle = part
		end
	end
end

-- Prototype bow and crossbow: geometry from RangedWeaponParts (pure, tested), with a rotation per part (WeaponGrips
-- has no roll for a type). parts[1] is the Handle. Sets the Grip itself: only the ranged branch below calls it.
local function buildRangedParts(target, parts, grip)
	local handle
	for _, spec in ipairs(parts) do
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Size = Vector3.new(spec.size.x, spec.size.y, spec.size.z)
		part.Color = Color3.fromRGB(spec.color.r, spec.color.g, spec.color.b)
		part.Material = Enum.Material[spec.material]
		part.Massless = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		if handle then
			part.CFrame = handle.CFrame
				* CFrame.new(spec.position.x, spec.position.y, spec.position.z)
				* CFrame.fromEulerAnglesYXZ(
					math.rad(spec.rotation.x),
					math.rad(spec.rotation.y),
					math.rad(spec.rotation.z)
				)
		end
		part.Parent = target
		if handle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = part
		else
			handle = part
		end
	end
	target.Grip = grip
end

-- Bow with an uploaded mesh: Handle (invisible) and String are the prototype parts, the mesh hangs on the Handle.
local function buildMeshBow(target, mesh, entry, grip)
	local bow = entry.bow
	buildRangedParts(target, RangedWeaponParts.forMeshBow(bow.stringZ, bow.stringLength), grip)
	local handle = target:FindFirstChild("Handle")
	handle.Transparency = 1
	mesh.Name = "BowMesh"
	mesh.Size = Vector3.new(entry.size.x, entry.size.y, entry.size.z)
	mesh.Anchored = false
	mesh.Massless = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
	-- The mesh lies along its Z with the belly to -Y: -Z goes up, -Y forward.
	mesh.CFrame = handle.CFrame
		* CFrame.fromMatrix(
			Vector3.new(bow.position.x, bow.position.y, bow.position.z),
			Vector3.new(-1, 0, 0),
			Vector3.new(0, 0, -1),
			Vector3.new(0, -1, 0)
		)
	mesh.Parent = target
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = mesh
	weld.Parent = mesh
end

-- Prototype sword: grip, cross-guard and blade (blade points along -Z, the default tool forward).
-- Shared by the player Tool and the enemy weapon (`tool` is the container of the parts).
-- lengthStuds nil = the fixed 5.1 build (player); the enemy weapon passes its row length (WeaponDefs.swordPrototype).
local function buildPrototypeSword(tool, data, lengthStuds)
	local geometry = WeaponDefs.swordPrototype(lengthStuds)
	local function vectorOf(p)
		return Vector3.new(p.size.x, p.size.y, p.size.z)
	end
	local function part(name, size, color, material)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.Massless = true
		p.Parent = tool
		return p
	end
	local handle = part("Handle", vectorOf(geometry.handle), Color3.fromRGB(90, 60, 40), Enum.Material.Wood)
	local pieces = {
		-- Edge axis = Handle Y (Handle -Y faces forward at idle); flats face +-X. See docs/MELEE-ANIMATION.md.
		{ part("Guard", vectorOf(geometry.guard), data.Color, Enum.Material.Metal), geometry.guard.z },
		{
			part("Blade", vectorOf(geometry.blade), Color3.fromRGB(220, 220, 230), Enum.Material.Metal),
			geometry.blade.z,
		},
	}
	for _, entry in ipairs(pieces) do
		local piece = entry[1]
		piece.CFrame = handle.CFrame * CFrame.new(0, 0, entry[2])
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = piece
		weld.Parent = piece
	end
end

-- Creates the Tool of one worn piece ({ slot, instanceId, itemId }) in the Backpack. Only HandTools.reconcile calls it:
-- a unit in the grid never gets a Tool, and one worn piece never gets two.
local function makeToolInstance(player, piece)
	local itemId = piece.itemId
	local data = ItemData.Get(itemId)
	if not data or data.Type ~= "Tool" then
		return
	end

	local weaponTemplate = VisualAssets.GetWeapon(itemId)
	local tool = weaponTemplate and weaponTemplate:Clone() or Instance.new("Tool")
	-- Precedence: Approved Studio template > code mesh (non-yielding get, after the ledger/duplicate gates) > prototype.
	local codeMesh, codeEntry
	if not weaponTemplate then
		codeMesh, codeEntry = CodeWeapons.get(itemId)
	end
	local weaponRow = WeaponDefs.byId[itemId]
	local prototypeParts = weaponRow and WeaponDefs.prototypeParts(weaponRow)
	local rangedParts = if RangedWeapon.isRanged(data.weaponType)
		then RangedWeaponParts.get(data.weaponType)
		else nil
	tool:SetAttribute(
		"EldoriaVisualStatus",
		if weaponTemplate then "Approved" elseif codeMesh then "CodeMesh" else "Prototype"
	)
	tool.Name = data.Name
	tool:SetAttribute("ItemId", itemId)
	tool:SetAttribute(HandTools.SLOT_ATTRIBUTE, piece.slot)
	tool:SetAttribute(HandTools.INSTANCE_ATTRIBUTE, piece.instanceId)
	tool.CanBeDropped = false -- a worn piece leaves the hand only through the equipment slots
	-- SurvivorCore Combat resolves the weapon def from _ItemId (vendor Combat.luau:80).
	tool:SetAttribute("_ItemId", itemId)
	tool:SetAttribute("Damage", data.Damage or 5)
	if weaponRow and weaponStore then
		-- Display only (the resolver never reads it): rarity of this piece when the Tool is made.
		local active = weaponStore.activeFor(player, itemId, piece.instanceId)
		tool:SetAttribute("Rarity", active and active.rarity)
	end
	tool:SetAttribute("HarvestBonus", data.HarvestBonus or 0)
	tool.ToolTip = data.Description

	if codeMesh and codeEntry and codeEntry.bow then
		buildMeshBow(tool, codeMesh, codeEntry, prototypeGrip("bow", itemId))
	elseif codeMesh and codeEntry then
		-- Code mesh (exclusive branch): the mesh is the Handle, no Blade/Guard children. Pitch from WeaponGrips.
		codeMesh.Name = "Handle"
		codeMesh.Size = Vector3.new(codeEntry.size.x, codeEntry.size.y, codeEntry.size.z)
		codeMesh.Anchored = false
		codeMesh.Massless = true
		codeMesh.CanCollide = false
		codeMesh.CanTouch = false
		codeMesh.CanQuery = false
		codeMesh.Parent = tool
		-- The position comes from the mesh entry; WeaponGrips supplies only pitch and the optional roll.
		tool.Grip = CFrame.new(0, codeEntry.gripPosY or 0, codeEntry.gripPosZ)
			* gripRotation(WeaponGrips.getForItem(codeEntry.weaponType, itemId))
	elseif not weaponTemplate and string.find(itemId, "Sword", 1, true) then
		buildPrototypeSword(tool, data)
		tool.Grip = prototypeGrip(data.weaponType, itemId) -- blade tilt from vertical = pitch + 90
	elseif not weaponTemplate and prototypeParts then
		buildPrototypeParts(tool, prototypeParts, data.Color)
		tool.Grip = prototypeGrip(data.weaponType, itemId)
	elseif not weaponTemplate and rangedParts then
		buildRangedParts(tool, rangedParts, prototypeGrip(data.weaponType, itemId))
	elseif not weaponTemplate then
		local isAxe = data.weaponType == "axe" -- pickaxe and staff keep the 1x1x4 + 0.6x0.6x2 build
		local handle = Instance.new("Part")
		handle.Name = "Handle"
		handle.Size = if isAxe then AXE_HANDLE_SIZE else Vector3.new(1, 1, 4)
		handle.Color = data.Color
		handle.Material = Enum.Material.Metal
		handle.Parent = tool

		-- Blade tip so the weapon is visible in hand
		local tip = Instance.new("Part")
		tip.Name = "Blade"
		tip.Size = if isAxe then AXE_HEAD_SIZE else Vector3.new(0.6, 0.6, 2)
		tip.Color = Color3.fromRGB(220, 220, 230)
		tip.Material = Enum.Material.Metal
		tip.CanCollide = false
		tip.CFrame = handle.CFrame * CFrame.new(0, 0, if isAxe then AXE_HEAD_Z else -3)
		tip.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = tip
		weld.Parent = tip
		-- Melee prototypes (ItemData.weaponType set) tilt the blade up-forward like the sword;
		-- the pickaxe has no weaponType and keeps the default grip; the staff uses the "staff" grip.
		if data.weaponType ~= nil then
			tool.Grip = prototypeGrip(data.weaponType, itemId)
		end
	else
		local handle = tool.Handle
		handle.Anchored = false
		handle.Massless = true
		handle.CanCollide = false
		handle.CanTouch = false
		handle.CanQuery = false
		local authored = tool.Grip
		local turn =
			WeaponGrips.uprightTemplateTurn(data.weaponType, itemId, { select(4, authored:GetComponents()) })
		if turn then
			tool.Grip = CFrame.new(authored.Position)
				* CFrame.Angles(0, math.rad(turn.yawDeg), 0)
				* CFrame.Angles(math.rad(turn.pitchDeg), 0, 0)
			tool:SetAttribute("BladeAlongHandleY", true) -- MeleeAnimator lays the trail along the blade
		end
	end

	-- One-handed swords may be held differently by a race. A template that keeps its authored Grip keeps it here too.
	local ownGrip = not weaponTemplate or tool:GetAttribute("BladeAlongHandleY") == true
	if ownGrip and data.weaponType == "sword" and data.twoHanded ~= true then
		RaceToolGrip.remember(tool, player.Character and player.Character:GetAttribute("RaceId"))
	end

	tool.Parent = player:FindFirstChildOfClass("Backpack")
end

local handToolDeps = {
	worn = SurvivorCorePort.wornPieces,
	tools = function(player)
		local tools = {}
		local function collect(container)
			for _, child in ipairs(if container then container:GetChildren() else {}) do
				if child:IsA("Tool") and child:GetAttribute("ItemId") ~= nil then
					table.insert(tools, child)
				end
			end
		end
		collect(player.Character)
		collect(player:FindFirstChildOfClass("Backpack"))
		return tools
	end,
	canHold = function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0 and player:FindFirstChildOfClass("Backpack") ~= nil
	end,
	make = makeToolInstance,
}
reconcileHandTools = function(player)
	local ok, err = pcall(HandTools.reconcile, handToolDeps, player)
	if not ok then
		warn("[Eldoria] tools of " .. player.Name .. " do not match the worn pieces: " .. tostring(err))
	end
end

-- ========================= HARVESTING =========================

-- Prompt handling, range check, refusal notices and respawn visuals live in ResourceNodeService
-- (injected effects); this is the production wiring.
local resourceNodes = require(script.Parent.ResourceNodeService).new({
	adoptNode = function(node)
		return SurvivorCorePort.adoptNode(node)
	end,
	hasInventory = function(player)
		return inventories[player] ~= nil
	end,
	harvestYield = Adapter.harvestYield,
	setYield = SurvivorCorePort.setYield,
	harvest = function(node, player)
		return SurvivorCorePort.harvest(node, player)
	end,
	resync = function(player)
		inventories[player] = SurvivorCorePort.projection(player)
		syncInventory(player)
	end,
	harvested = function(player, itemType, granted)
		TelemetryHub.harvested(player, itemType, granted)
	end,
	itemName = function(itemType)
		return ItemData.Get(itemType).Name
	end,
	notify = notify,
	notifyFull = notifyFull,
	allowNotify = WorldGrantRules.allowNotify,
	now = os.clock,
	delay = task.delay,
	isAlive = function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0
	end,
	rootPosition = function(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return root and root.Position
	end,
	warn = warn,
})

for _, node in ipairs(CollectionService:GetTagged("ResourceNode")) do
	resourceNodes:setupNode(node)
end
CollectionService:GetInstanceAddedSignal("ResourceNode"):Connect(function(node)
	resourceNodes:setupNode(node)
end)

-- ========================= CRAFTING & ITEM USE =========================

Remotes.CraftRequest.OnServerEvent:Connect(function(player, recipeId)
	if type(recipeId) ~= "string" or not inventories[player] then
		return
	end
	local ok, reason, level = SurvivorCorePort.craft(player, recipeId)
	if not ok then
		if reason == "ingredients" then
			notify(player, "You lack the materials for that.", "red")
		elseif reason == "workbench" then
			local key = if placeBoot.settlementChest then "craft.needs_level" else "craft.hub_only"
			notify(player, { key = key, args = { level = level } }, "red")
		end
		return
	end
	TelemetryHub.crafted(player, recipeId)
	inventories[player] = SurvivorCorePort.projection(player)
	syncInventory(player)
	notify(player, "Crafted " .. ItemData.Get(recipeId).Name .. "!", "green")
end)

-- Healing items: a channel of a few seconds, consumed only on completion (HealingService). The leaving check is
-- installed further down, once the run and the hub transit exist; until then every use is refused.
local healing = require(script.Parent.HealingService).new({
	rules = HealingUse,
	item = ItemData.Get,
	held = function(player, itemId)
		return SurvivorCorePort.projection(player)[itemId] or 0
	end,
	body = function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return nil
		end
		return { character = character, health = humanoid.Health, maxHealth = humanoid.MaxHealth }
	end,
	canAct = SurvivorCorePort.canAct,
	consume = function(player, itemId)
		return removeItem(player, itemId, 1)
	end,
	setHealth = function(player, health)
		player.Character:FindFirstChildOfClass("Humanoid").Health = health
	end,
	completed = function(player, itemId)
		SurvivorCorePort.itemUsed(player, itemId)
		TelemetryHub.consumed(player, itemId)
	end,
	cancelDraw = function(player)
		SurvivorCorePort.cancelDraw(player, "healing")
	end,
	watch = function(player, character, onHealth, onCancel)
		local connections = {
			character:FindFirstChildOfClass("Humanoid").HealthChanged:Connect(onHealth),
			character:GetAttributeChangedSignal("EldoriaBlocking"):Connect(function()
				if character:GetAttribute("EldoriaBlocking") == true then
					onCancel("block")
				end
			end),
			-- The raised sword guard of the directional melee prototype.
			character:GetAttributeChangedSignal("EldoriaGuardDir"):Connect(function()
				if character:GetAttribute("EldoriaGuardDir") ~= nil then
					onCancel("block")
				end
			end),
			player.CharacterRemoving:Connect(function()
				onCancel("respawn")
			end),
		}
		return function()
			for _, connection in ipairs(connections) do
				connection:Disconnect()
			end
		end
	end,
	publish = function(_player, character, itemId, endsAt, seconds)
		character:SetAttribute(HealingUse.DURATION_ATTRIBUTE, seconds)
		character:SetAttribute(HealingUse.ENDS_ATTRIBUTE, endsAt)
		character:SetAttribute(HealingUse.ITEM_ATTRIBUTE, itemId)
	end,
	publishReady = function(player, readyAt)
		player:SetAttribute(HealingUse.READY_ATTRIBUTE, readyAt)
	end,
	now = os.clock,
	serverNow = function()
		return workspace:GetServerTimeNow()
	end,
	delay = function(seconds, fn)
		local thread = task.delay(seconds, fn)
		return function()
			task.cancel(thread)
		end
	end,
	notify = notify,
})
SurvivorCorePort.setItemUse(healing)

-- Repair kits: instant, for the most worn weapon or the worn shield. The leaving check is installed further down.
local repair = require(script.Parent.RepairService).new({
	store = weaponStore,
	isAlive = function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0
	end,
	canAct = SurvivorCorePort.canAct,
	-- Without the inventory sync: it runs after the repair, so nothing stands between the paid kit and the repair.
	consume = function(player, itemId)
		return SurvivorCorePort.remove(player, itemId, 1)
	end,
	changed = markWeaponConditions,
	completed = function(player, itemId)
		inventories[player] = SurvivorCorePort.projection(player)
		syncInventory(player)
		SurvivorCorePort.itemUsed(player, itemId)
		TelemetryHub.consumed(player, itemId)
	end,
	itemName = function(itemId)
		return ItemData.Get(itemId).Name
	end,
	notify = notify,
})

-- Wears one unit of a weapon or tool from the grid (first free slot of its kind, else a swap). It never goes straight into
-- the hand: the hotbar draws what is worn.
local wearNoticeAt = {} -- [player] = next allowed refusal notice time (1 s throttle); cleared on leave
local function wearFromGrid(player, itemId)
	local stackId = (SurvivorCorePort.stackIds(player)[itemId] or {})[1]
	if stackId == nil then
		if WorldGrantRules.allowNotify(wearNoticeAt, player, os.clock(), 1) then
			notify(player, EquipmentView.refusalText("not_found"), "yellow") -- the unit is gone (stale click)
		end
		return
	end
	local ok, code = SurvivorCorePort.equip(player, stackId, nil)
	if ok then
		inventories[player] = SurvivorCorePort.projection(player)
		syncInventory(player, true)
	elseif code == "full" then
		notifyFull(player)
	elseif WorldGrantRules.allowNotify(wearNoticeAt, player, os.clock(), 1) then
		-- Every other refusal is told too: a click that silently does nothing looks like a bug.
		notify(player, EquipmentView.refusalText(code), "yellow")
	end
end

Remotes.UseItemRequest.OnServerEvent:Connect(function(player, itemId)
	local data = ItemData.Get(itemId)
	if not data then
		return
	end
	local inv = inventories[player]
	if not inv or (inv[itemId] or 0) <= 0 then
		return
	end

	if itemId == "RepairKit" then
		repair.use(player) -- never on to the healing or food path below
		return
	end
	if HealingUse.isHealing(data) then
		healing.use(player, itemId)
		return
	end
	if data.Type == "Consumable" then
		local char = player.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		-- Living humanoid first: CharacterAdded resets Hunger/Thirst to full, so using an item
		-- while dead would waste it.
		if not (humanoid and humanoid.Health > 0) then
			return
		end
		-- Layer 5B no-effect refusal: slot clicks also inspect, so food/water is only consumed when
		-- a stat it restores misses a whole point (pure healing consumables are unchanged).
		local survival = SurvivorCorePort.survivalItem(itemId)
		local stats = {}
		for _, stat in ipairs(Adapter.SURVIVAL_STATS) do
			stats[stat.name] = player:GetAttribute(stat.name)
		end
		if not Adapter.wouldHaveEffect(data, survival, stats, humanoid.Health, humanoid.MaxHealth) then
			notify(player, "You are not hungry or thirsty.", "yellow")
			return
		end
		if removeItem(player, itemId, 1) then
			-- Progression counts uses only for a consumed item (after the successful removal).
			SurvivorCorePort.itemUsed(player, itemId)
			TelemetryHub.consumed(player, itemId)
			-- Every effect follows the successful removal: heal, then restore Hunger/Thirst.
			humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + (data.HealAmount or 25))
			if survival then
				SurvivorCorePort.restoreSurvival(player, survival.hunger, survival.thirst)
			end
			notify(player, "Used " .. data.Name .. ".", "green")
		end
	elseif data.Type == "Tool" then
		wearFromGrid(player, itemId)
	end
end)

-- ========================= STARTER CHEST =========================

task.spawn(function()
	local chest = workspace:FindFirstChild("GreenvalePOIs")
		and workspace.GreenvalePOIs:FindFirstChild("HomeBase")
		and workspace.GreenvalePOIs.HomeBase:FindFirstChild("StashChest")
	if not chest then
		return
	end
	local body = chest:FindFirstChild("Body")
	if not body then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Open"
	prompt.ObjectText = "Adventurer's Chest"
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = body

	prompt.Triggered:Connect(function(player)
		if chestOpened[player.UserId] then
			notify(player, "The chest is empty.", "yellow")
			return
		end
		-- G2b-2b-2: ONE all-or-nothing basket. On refusal ("full") the chest stays unopened for this
		-- player; chestOpened, the notice and the sync happen only after success.
		local basket = { Wood = 4, Stone = 2, Herb = 2 }
		-- Layer 5B: the only source of the placeholder food/water. The chest exists only in the
		-- Studio world (this block returns silently without it) and chestOpened is cleared on
		-- leave, so a rejoin grants it again.
		if GameMode.rules(GameMode.CURRENT).survival then
			-- Food heals only through survival items; without survival it would be eaten at full HP.
			basket.WaterFlask = 2
			basket.Bread = 2
			basket.Wildberries = 3
		end
		local ok, code = addBasket(player, basket)
		if not ok then
			if code == "full" then
				notifyFull(player)
			end
			return
		end
		for basketItemId, basketCount in pairs(basket) do
			TelemetryHub.looted(player, basketItemId, "StarterChest", basketCount)
		end
		chestOpened[player.UserId] = true
		notify(player, "You found some supplies!", "green")
	end)
end)

-- ========================= COMBAT =========================

-- Melee is SurvivorCore Combat only (CombatSwing remote fired by EldoriaCombat.client.luau,
-- validated in vendor systems/Combat.luau). Eldoria wires no damage handler of its own.

-- ========================= ENEMIES =========================

local enemiesFolder = Instance.new("Folder")
enemiesFolder.Name = "Enemies"
enemiesFolder.Parent = workspace

local function _weldAll(model, root)
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= root then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = p
			weld.Parent = p
		end
	end
end

local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)
local warnedMissingTemplates = {} -- [templateName] = true
local warnedEnemyStats = {} -- [enemy name] = true

-- Spawn positions are authored at y = 1; the real ground is the Terrain surface below x,z.
-- Include-only Terrain, so roofs, canopies, enemies and characters are never the ground.
local GROUND_RAY_TOP = 2000
local groundRayParams = RaycastParams.new()
groundRayParams.FilterType = Enum.RaycastFilterType.Include
groundRayParams.FilterDescendantsInstances = { workspace.Terrain }
groundRayParams.IgnoreWater = true

local function terrainGroundY(position)
	local hit = workspace:Raycast(
		Vector3.new(position.X, GROUND_RAY_TOP, position.Z),
		Vector3.new(0, -2 * GROUND_RAY_TOP, 0),
		groundRayParams
	)
	return hit and hit.Position.Y
end

-- Parts of a weapon item for an enemy, built into `holder` with the player precedence: approved template, code mesh,
-- prototype. Returns the Handle and the grip, or nil when the item has no visual.
local function buildEnemyWeapon(holder, itemId)
	local template = VisualAssets.GetWeapon(itemId)
	if template then
		local source = template:Clone()
		local handle, grip = source.Handle, source.Grip
		for _, item in ipairs(source:GetDescendants()) do
			if item:IsA("LuaSourceContainer") then
				item:Destroy() -- written for a Tool
			elseif item:IsA("BasePart") then
				item.Parent = holder
			end
		end
		source:Destroy()
		for _, part in ipairs(holder:GetChildren()) do
			if part ~= handle then
				-- Joints parented to the Tool itself went with it.
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = handle
				weld.Part1 = part
				weld.Parent = part
			end
		end
		return handle, grip
	end
	local mesh, codeEntry = CodeWeapons.get(itemId)
	if codeEntry and codeEntry.bow then
		return nil -- its mesh is not a Handle; the bow of an archer comes from EnemyRangedWeapon
	end
	if mesh and codeEntry then
		mesh.Name = "Handle"
		mesh.Size = Vector3.new(codeEntry.size.x, codeEntry.size.y, codeEntry.size.z)
		mesh.Parent = holder
		return mesh,
			CFrame.new(0, codeEntry.gripPosY or 0, codeEntry.gripPosZ) * gripRotation(
				WeaponGrips.getForItem(codeEntry.weaponType, itemId)
			)
	end
	local row, data = WeaponDefs.byId[itemId], ItemData.Get(itemId)
	local parts = WeaponDefs.prototypeParts(row)
	if row.weaponType == "sword" then
		buildPrototypeSword(holder, data, row.lengthStuds)
	elseif parts then
		buildPrototypeParts(holder, parts, data.Color)
	else
		return nil
	end
	return holder:FindFirstChild("Handle"), prototypeGrip(row.weaponType, itemId)
end

-- Puts a weapon item into the right hand of a factory-built enemy (docs/WEAPON-ITEMS.md, Enemy weapons). Look only:
-- no Tool, no item attribute, not pickable. On any failure the enemy keeps its built-in part weapon.
-- Returns the swing style when the weapon hangs on the movable weapon arm, else nil.
local function attachEnemyWeapon(model, root, config, position)
	local body = model:FindFirstChild("Body")
	local itemId, twoHanded = EnemyWeapons.pick(
		WeaponDefs.byId,
		config.Template,
		if config.Boss then config.Name else nil,
		position.X,
		position.Z
	)
	if not body or not itemId then
		return nil
	end
	local shoulder = model:FindFirstChild("WeaponArm", true) -- Motor6D Body -> right arm (CreatureFactory)
	local arm = shoulder and shoulder.Part1
	local holder = Instance.new("Folder")
	holder.Name = "HeldWeapon"
	local ok, err = pcall(function()
		local handle, grip = buildEnemyWeapon(holder, itemId)
		assert(handle, "no visual")
		grip = relookGrip(grip, itemId, WeaponGrips.enemyLook(WeaponDefs.byId[itemId].weaponType, itemId))
		-- Body.CFrame equals the root CFrame at rest. The arms of the humanoid factory bodies hang straight down; the
		-- giants have their own hand point.
		local hand = EnemyWeapons.HAND_BY_TEMPLATE[config.Template]
		local fist = if hand
			then body.CFrame * CFrame.new(hand.x, hand.y, hand.z)
			else body.CFrame * CFrame.new(root.Size.X / 2 + 0.25, -0.4 * root.Size.Y, 0)
		local target = fist * grip:Inverse()
		local oldHandle = handle.CFrame -- before the loop: the Handle is one of the moved parts
		-- Old frames are read first and each part gets its final frame, so the result is the same whether or not
		-- the inner welds carry a moved part along.
		local moved = {}
		for _, part in ipairs(holder:GetDescendants()) do
			if part:IsA("BasePart") then
				table.insert(moved, { part = part, frame = part.CFrame })
			end
		end
		for _, entry in ipairs(moved) do
			local part = entry.part
			do
				part.CFrame = target * oldHandle:Inverse() * entry.frame
				part.Massless = true
				part.Anchored = false
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
			end
		end
		if arm then
			-- The joint frame is the fist with the orientation of Body, so the weapon turns about the fist.
			local wrist = Instance.new("Motor6D")
			wrist.Name = "WeaponWrist"
			wrist.Part0 = arm
			wrist.Part1 = handle
			wrist.C0 = arm.CFrame:Inverse() * fist
			wrist.C1 = grip
			wrist.Parent = handle
		else
			-- To the animated Body, not to the invisible HumanoidRootPart.
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = body
			weld.Part1 = handle
			weld.Parent = handle
		end
	end)
	if not ok then
		holder:Destroy()
		warn("[Eldoria] enemy weapon " .. itemId .. " not attached: " .. tostring(err))
		return nil
	end
	holder.Parent = model
	for _, part in ipairs(model:GetChildren()) do
		if
			table.find(EnemyWeapons.BUILT_IN_PARTS, part.Name)
			or (twoHanded and part.Name == EnemyWeapons.SHIELD_PART)
		then
			part:Destroy()
		end
	end
	return if arm then EnemyWeapons.swingStyle(WeaponDefs.byId[itemId].weaponType) else nil
end

-- A weapon for a figure enemy (FigureLibrary template): welded to the right hand at RightGripAttachment, as the
-- engine holds a Tool. Look only, like attachEnemyWeapon; on a failure the figure stands empty-handed.
local function attachFigureWeapon(model, config, position)
	local hand = model:FindFirstChild("RightHand")
	local anchor = hand and hand:FindFirstChild("RightGripAttachment")
	local bossName = if config.Boss then config.Name else nil
	local itemId = EnemyWeapons.pick(WeaponDefs.byId, config.Template, bossName, position.X, position.Z)
	if not anchor or not itemId then
		return
	end
	local holder = Instance.new("Folder")
	holder.Name = "HeldWeapon"
	local ok, err = pcall(function()
		local handle, grip = buildEnemyWeapon(holder, itemId)
		assert(handle, "no visual")
		grip = relookGrip(grip, itemId, WeaponGrips.figureLook(WeaponDefs.byId[itemId].weaponType))
		local target = hand.CFrame * anchor.CFrame * grip:Inverse()
		local oldHandle = handle.CFrame
		local moved = {}
		for _, part in ipairs(holder:GetDescendants()) do
			if part:IsA("BasePart") then
				table.insert(moved, { part = part, frame = part.CFrame })
			end
		end
		for _, entry in ipairs(moved) do
			local part = entry.part
			part.CFrame = target * oldHandle:Inverse() * entry.frame
			part.Massless = true
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
		local joint = Instance.new("Weld")
		joint.Name = "RightGrip"
		joint.Part0 = hand
		joint.Part1 = handle
		joint.C0 = anchor.CFrame
		joint.C1 = grip
		joint.Parent = handle
	end)
	if not ok then
		holder:Destroy()
		warn("[Eldoria] enemy weapon " .. itemId .. " not attached: " .. tostring(err))
		return
	end
	holder.Parent = model
end

local campGroupOf: { [Model]: number } = {} -- the camp enemies in the world; entries end with the model

-- post: the camp post of a realm enemy (RealmEnemies.roster); nil = it guards its own spawn point.
local function makeEnemy(config, position, post)
	-- No Terrain under the spawn: skip this round (third result) instead of dropping the enemy
	-- into the void, where FallenPartsDestroyHeight strips its parts and leaves a Humanoid husk.
	-- FloorY and SeedY exist only for enemies at SpawnPoint parts (RealmEnemies.spawner).
	local groundY = config.FloorY or terrainGroundY(position)
	if not groundY then
		return nil, false, true
	end
	position = Vector3.new(position.X, groundY, position.Z)
	-- Rank and values of this spawn point (EnemyStats). From here on `config` is a copy; the archetype is shared.
	local seed = EnemyStats.seedForPosition(math.floor(position.X), math.floor(position.Z))
	if seed and config.SeedY then
		seed = EnemyStats.seedForPosition(seed, config.SeedY) -- points above each other roll their own rank
	end
	local applied, _, statsProblem = EnemyStats.applyTo(config, seed)
	if not applied then
		local enemyName = tostring(config.Name)
		if not warnedEnemyStats[enemyName] then
			warnedEnemyStats[enemyName] = true
			warn("[Eldoria] No enemy stats for " .. enemyName .. ": " .. tostring(statsProblem))
		end
		return nil
	end
	config = applied.config
	-- Figure enemies: the preset of this spawn, on the copy (never on the shared archetype).
	-- A jointed enemy model (EnemyRigBuilder) goes first.
	local roll = EnemyStats.unit(seed, EnemyStats.PRESET_STREAM)
	local look = EnemyRigBuilder.lookOf(config.Template) -- another type only while its own model is missing
	local preset = EnemyRigBuilder.variantFor(look, roll) or FigureLibrary.variantFor(look, roll)
	if preset then
		config.Variant = preset
	end
	-- Visuals come from the CreatureFactory (Art Direction compliant);
	-- stats and behavior stay here, fully separate from appearance.
	local template = VisualAssets.GetCreature(look, config.Variant)
	local model
	if not template then
		-- A figure mixed for this spawn point (bandits): the same point always gives the same look.
		model = FigureLibrary.enemyModel(look, function(slot)
			return EnemyStats.unit(seed, EnemyStats.KIT_STREAM + slot)
		end)
		template = model
	end
	if template then
		model = model or template:Clone()
		local root = model.HumanoidRootPart
		local spawnHeight = model:GetAttribute("SpawnHeight")
			or model:FindFirstChildOfClass("Humanoid").HipHeight + root.Size.Y / 2
		model:PivotTo(
			CFrame.new(position + Vector3.new(0, spawnHeight, 0))
				* root.CFrame:ToObjectSpace(model:GetPivot())
		)
		model:SetAttribute("EnemyType", config.Template)
		model:SetAttribute("Variant", config.Variant)
	else
		model = CreatureFactory.BuildEnemy(look, config.Variant, position)
		if model and look ~= config.Template then
			model:SetAttribute("EnemyType", config.Template)
		end
	end
	if model then
		model:SetAttribute("EldoriaVisualStatus", template and "Approved" or "Prototype")
	end
	if not model then
		-- The spawner retries every 15 s; warn once per template name.
		local templateName = tostring(config.Template)
		if not warnedMissingTemplates[templateName] then
			warnedMissingTemplates[templateName] = true
			warn("[Eldoria] Missing creature template: " .. templateName)
		end
		return nil
	end
	model.Name = config.Name

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then
		warn("[Eldoria] Malformed creature template: " .. tostring(config.Template))
		model:Destroy()
		return nil
	end

	local source = template and template:GetAttribute("Source")
	local figure = source ~= nil and (source == FigureLibrary.SOURCE or source == EnemyRigBuilder.SOURCE)
	if figure then
		local armed = enemyRanged
			and not config.Boss
			and require(script.Parent.EnemyRangedWeapon).attach(model, config.Template, {
				mesh = CodeWeapons.get,
				bow = function(holder, mesh, entry)
					local built = Instance.new("Tool") -- the builder sets its Grip
					buildMeshBow(built, mesh, entry, CFrame.identity)
					for _, part in ipairs(built:GetChildren()) do
						part.Parent = holder
					end
					built:Destroy()
				end,
			})
		if not armed then
			attachFigureWeapon(model, config, position)
		end
	end
	if not template then
		local swingStyle = attachEnemyWeapon(model, root, config, position)
		-- Read by the client (EldoriaCreatureAnim); nil = no weapon arm swing (built-in weapon moved by the shoulder only,
		-- or a giant whose held weapon is welded to Body).
		model:SetAttribute("WeaponSwing", swingStyle)
	end

	humanoid.MaxHealth = config.Health
	humanoid.Health = config.Health
	humanoid.WalkSpeed = config.WalkSpeed
	-- No default name tag: the client nameplate (EldoriaEnemyNameplate) shows names by rank.
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

	model:SetAttribute("Damage", config.Damage)
	model:SetAttribute("Defence", config.Defence) -- read by the Mobs.damage wrapper of the port
	model:SetAttribute("Rank", applied.stats.rank)
	model:SetAttribute("DisplayName", config.Name)
	model:SetAttribute("Traits", table.concat(applied.stats.traits, ","))
	model:SetAttribute("AggroRange", config.AggroRange)
	model:SetAttribute("AttackRange", 5)
	model:SetAttribute("Loot", config.Loot)
	model:SetAttribute("LootMin", config.LootMin)
	model:SetAttribute("LootMax", config.LootMax)
	model:SetAttribute("SpawnPos", position)

	-- Floating health bar
	local bar = Instance.new("BillboardGui")
	bar.Name = "HealthBar"
	bar.Size = UDim2.fromOffset(90, 12)
	bar.StudsOffset = Vector3.new(0, config.RootSize.Y + config.HeadSize.Y + 2, 0)
	bar.AlwaysOnTop = true
	bar.MaxDistance = 120
	bar.Parent = root
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(30, 25, 25)
	back.BorderSizePixel = 0
	back.Parent = bar
	local backCorner = Instance.new("UICorner")
	backCorner.CornerRadius = UDim.new(1, 0)
	backCorner.Parent = back
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(200, 60, 50)
	fill.BorderSizePixel = 0
	fill.Parent = back
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	humanoid.HealthChanged:Connect(function(health)
		fill.Size = UDim2.fromScale(math.max(health / humanoid.MaxHealth, 0), 1)
		-- color shifts from red to green as health drops... green when healthy
		local ratio = health / humanoid.MaxHealth
		fill.BackgroundColor3 = Color3.fromRGB(200 * (1 - ratio) + 60, 60 + 140 * ratio, 50)
	end)
	bar.Enabled = false
	if config.Boss then
		-- A realm boss is recognisable from a distance: outline and an always visible health bar.
		local highlight = Instance.new("Highlight")
		highlight.FillTransparency = 0.85
		highlight.FillColor = Color3.fromRGB(190, 40, 30)
		highlight.OutlineColor = Color3.fromRGB(235, 180, 70)
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = model
		bar.Size = UDim2.fromOffset(140, 14)
		bar.MaxDistance = 200
		bar.Enabled = true
	end
	-- show the bar only when the enemy is damaged
	humanoid.HealthChanged:Connect(function(health)
		if health < humanoid.MaxHealth then
			bar.Enabled = true
		end
	end)

	-- The rank the server resolved, never the replicated Rank attribute. nil = no bonus, scale 1.
	local lootRank = if rankLootOk then applied.stats.rank else nil
	local looted = false
	humanoid.Died:Connect(function()
		-- Loot stays Eldoria's authority; grant it exactly once.
		if looted then
			return
		end
		looted = true
		-- Hold the corpse in place so the client death topple plays on a stationary root.
		root.Anchored = true
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		if figure then
			FigureLibrary.topple(root, humanoid, model:GetAttribute("RigKind"))
		end
		-- Grant loot to the last damager
		local killerId = model:GetAttribute("LastDamagerUserId")
		local killer = killerId and Players:GetPlayerByUserId(killerId)
		if killer then
			-- G2b-2b-3a: place what fits (addUpTo), announce only that, and spill the rest as a
			-- 'spill' ground bag at the enemy's ground position (owner = killer, metadata only),
			-- before the body is destroyed. A spill failure never breaks the death flow.
			local okLoot, lootErr = pcall(function()
				local lootId = model:GetAttribute("Loot")
				local min = model:GetAttribute("LootMin") or 1
				local max = model:GetAttribute("LootMax") or 1
				local count = EnemyRankLoot.rollCount(min, max, math.random(), lootRank)
				assert(count > 0, "invalid loot range")
				local origin = root.Position
				local placed = 0
				if type(lootId) == "string" then
					placed = SurvivorCorePort.newFind(killer, function()
						return SurvivorCorePort.addUpTo(killer, lootId, count)
					end)
				end
				local rest = SpillRules.remainder(count, placed)
				placed = count - rest
				-- G2b-2b-3b ordering: spill the remainder FIRST (queueOrSpill never throws), then
				-- sync and notify, so a throw in the projection, sync or notify cannot lose it.
				if rest > 0 and type(lootId) == "string" then
					queueOrSpill(killer, { [lootId] = rest }, origin, model)
				elseif rest > 0 then
					warn("[Eldoria] enemy loot id is not a string: " .. tostring(lootId))
				end
				if placed > 0 then
					TelemetryHub.looted(killer, lootId, "Enemy", placed)
					if inventories[killer] then
						inventories[killer] = SurvivorCorePort.projection(killer)
						syncInventory(killer)
					end
					local data = ItemData.Get(lootId)
					notify(killer, "Looted " .. placed .. "x " .. (data and data.Name or lootId), "green")
				end
				if rest > 0 and type(lootId) == "string" then
					notifyFull(killer)
				end
			end)
			if not okLoot then
				warn("[Eldoria] enemy loot failed: " .. tostring(lootErr))
			end
			-- Separate weapon roll (server-only odds, WeaponLoot): same place / spill / sync / notify order as above.
			local okWeapon, weaponErr = pcall(function()
				-- a boss always drops its weapon
				local uChance = if config.Boss
					then 0
					else EnemyRankLoot.scaleChanceRoll(math.random(), lootRank)
				local uPick, uPeople = math.random(), math.random()
				local weaponId = WeaponLoot.rollEnemyDrop(
					config.Template,
					weaponDropRows,
					uChance,
					uPick,
					weaponRealmPeople,
					uPeople
				)
				-- No weapon: a separate armor roll with its own random numbers (not the boss uChance).
				if weaponId == nil and armorDropsOk then
					local uArmor = EnemyRankLoot.scaleChanceRoll(math.random(), lootRank)
					weaponId = ArmorLoot.rollEnemyDrop(config.Template, uArmor, math.random())
				end
				if weaponId == nil then
					return
				end
				local weaponPlaced = SurvivorCorePort.newFind(killer, function()
					return SurvivorCorePort.addUpTo(killer, weaponId, 1)
				end)
				local weaponRest = SpillRules.remainder(1, weaponPlaced)
				if weaponRest > 0 then
					queueOrSpill(killer, { [weaponId] = weaponRest }, root.Position, model)
					notifyFull(killer)
					return
				end
				TelemetryHub.looted(killer, weaponId, "Enemy", 1)
				if inventories[killer] then
					inventories[killer] = SurvivorCorePort.projection(killer)
					syncInventory(killer)
				end
				local weaponData = ItemData.Get(weaponId)
				notify(killer, "Looted 1x " .. (weaponData and weaponData.Name or weaponId), "green")
			end)
			if not okWeapon then
				warn("[Eldoria] enemy weapon loot failed: " .. tostring(weaponErr))
			end
			-- Separate supply roll (server-only odds, SupplyLoot), in addition to the loot above; same place / spill / sync /
			-- notify order, no new grant authority.
			local okSupply, supplyErr = pcall(function()
				if not supplyDropsOk then
					return
				end
				local uSupply = EnemyRankLoot.scaleChanceRoll(math.random(), lootRank)
				local supplyId = SupplyLoot.rollEnemyDrop(config.Template, uSupply)
				if supplyId == nil then
					return
				end
				local supplyPlaced = SurvivorCorePort.newFind(killer, function()
					return SurvivorCorePort.addUpTo(killer, supplyId, 1)
				end)
				local supplyRest = SpillRules.remainder(1, supplyPlaced)
				if supplyRest > 0 then
					queueOrSpill(killer, { [supplyId] = supplyRest }, root.Position, model)
					notifyFull(killer)
					return
				end
				TelemetryHub.looted(killer, supplyId, "Enemy", 1)
				if inventories[killer] then
					inventories[killer] = SurvivorCorePort.projection(killer)
					syncInventory(killer)
				end
				local supplyData = ItemData.Get(supplyId)
				notify(killer, "Looted 1x " .. (supplyData and supplyData.Name or supplyId), "green")
			end)
			if not okSupply then
				warn("[Eldoria] enemy supply loot failed: " .. tostring(supplyErr))
			end
			-- Site quests: only an enemy of a guarded site counts; the port ignores unlisted sites and kinds.
			if post and post.site then
				local okSite, siteErr =
					pcall(SurvivorCorePort.siteEnemyDefeated, killer, post.site, config.Template)
				if not okSite then
					warn("[Eldoria] site quest progress failed: " .. tostring(siteErr))
				end
			end
			TelemetryHub.enemyKilled(killer, config.Template or config.Name)
		end
		-- Before Dead: the client reads both together (taunt of the own character, presentation only).
		local livingGroups = {}
		for other, group in campGroupOf do
			local otherHumanoid = other ~= model and other.Parent and other:FindFirstChildOfClass("Humanoid")
			if otherHumanoid and otherHumanoid.Health > 0 then
				table.insert(livingGroups, group)
			end
		end
		local RealmEnemies = require(script.Parent.RealmEnemies)
		model:SetAttribute("CampCleared", RealmEnemies.campCleared(post, livingGroups))
		model:SetAttribute("Dead", true)
		task.delay(3, function()
			model:Destroy()
		end)
	end)

	model.Parent = enemiesFolder
	root:SetNetworkOwner(nil) -- must be parented to Workspace first
	-- SurvivorCore Mobs drives this enemy (adopt after parenting; the port sets the Mobs
	-- attributes first). An unadopted enemy would be immune to SurvivorCore melee
	-- (vendor systems/Combat.luau:180), so it is destroyed and reported as a permanent failure.
	if not SurvivorCorePort.adoptEnemy(model, config, post) then
		model:Destroy()
		return nil, true
	end
	if post then
		campGroupOf[model] = post.group
		model.Destroying:Once(function()
			campGroupOf[model] = nil
		end)
	end
	return model
end

-- Enemy archetypes: stats + behavior only. Visuals come from CreatureFactory
-- templates (config.Template), per the Art Direction doc.
local GOBLIN = {
	Template = "Goblin",
	Name = "Goblin",
	Health = 40,
	Damage = 8,
	WalkSpeed = 12,
	AggroRange = 45,
	HipHeight = 1.4,
	RootSize = Vector3.new(1.9, 2.0, 1.3),
	HeadSize = Vector3.new(1.35, 1.25, 1.3),
	Loot = "GoblinTrinket",
	LootMin = 1,
	LootMax = 2,
}
local WOLF = {
	Template = "Wolf",
	Name = "Greenvale Wolf",
	Health = 30,
	Damage = 6,
	WalkSpeed = 16,
	AggroRange = 50,
	HipHeight = 1.3,
	RootSize = Vector3.new(2.2, 2.0, 4.6),
	HeadSize = Vector3.new(1.3, 1.2, 1.3),
	Loot = "WolfPelt",
	LootMin = 1,
	LootMax = 1,
}
local FORESTGUARDIAN = {
	Template = "ForestGuardian",
	Name = "Forest Guardian",
	Health = 140,
	Damage = 16,
	WalkSpeed = 9,
	AggroRange = 40,
	HipHeight = 2.8,
	RootSize = Vector3.new(3.6, 7.2, 2.6),
	HeadSize = Vector3.new(2.0, 2.2, 2.0),
	Loot = "Elderwood",
	LootMin = 2,
	LootMax = 4,
}
-- Large figure enemies with rigs of their own (EnemyRigBuilder). PLACEHOLDER numbers, modelled on FORESTGUARDIAN.
local CAVETROLL = {
	Template = "CaveTroll",
	Name = "Cave Troll",
	Health = 160,
	Damage = 17,
	WalkSpeed = 9,
	AggroRange = 40,
	HipHeight = 3.6,
	RootSize = Vector3.new(4.6, 3.6, 2.2),
	HeadSize = Vector3.new(1.6, 1.4, 1.7),
	Loot = "StoneShard",
	LootMin = 2,
	LootMax = 4,
}
local MINOTAUR = {
	Template = "Minotaur",
	Name = "Minotaur",
	Health = 150,
	Damage = 17,
	WalkSpeed = 11,
	AggroRange = 45,
	HipHeight = 4.0,
	RootSize = Vector3.new(4.6, 3.3, 2.0),
	HeadSize = Vector3.new(1.7, 1.5, 2.0),
	Loot = "BoarHide",
	LootMin = 2,
	LootMax = 4,
	Rank = "Elite",
}
local WILDBOAR = {
	Template = "WildBoar",
	Name = "Wild Boar",
	Health = 45,
	Damage = 9,
	WalkSpeed = 14,
	AggroRange = 35,
	HipHeight = 1.0,
	RootSize = Vector3.new(2.4, 1.9, 4.0),
	HeadSize = Vector3.new(1.3, 1.2, 1.3),
	Loot = "BoarHide",
	LootMin = 1,
	LootMax = 2,
}
local BANDIT = {
	Template = "Bandit",
	Name = "Bandit",
	Health = 60,
	Damage = 12,
	WalkSpeed = 14,
	AggroRange = 45,
	HipHeight = 2.0,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 3,
}
local SKELETON = {
	Template = "Skeleton",
	Name = "Skeleton",
	Health = 55,
	Damage = 11,
	WalkSpeed = 12,
	AggroRange = 40,
	HipHeight = 2.0,
	RootSize = Vector3.new(1.6, 2.4, 1.0),
	HeadSize = Vector3.new(1.25, 1.25, 1.25),
	Loot = "BoneShard",
	LootMin = 1,
	LootMax = 2,
}
local CAVESPIDER = {
	Template = "CaveSpider",
	Name = "Cave Spider",
	Health = 35,
	Damage = 7,
	WalkSpeed = 15,
	AggroRange = 40,
	HipHeight = 1.1,
	RootSize = Vector3.new(2.6, 1.6, 3.4),
	HeadSize = Vector3.new(1.1, 0.9, 1.0),
	Loot = "SpiderSilk",
	LootMin = 1,
	LootMax = 2,
}
local GIANTRAT = {
	Template = "GiantRat",
	Name = "Giant Rat",
	Health = 20,
	Damage = 4,
	WalkSpeed = 13,
	AggroRange = 30,
	HipHeight = 0.8,
	RootSize = Vector3.new(1.8, 1.4, 3.0),
	HeadSize = Vector3.new(1.1, 1.0, 1.1),
	Loot = "RatTail",
	LootMin = 1,
	LootMax = 1,
}
local SLIME = {
	Template = "Slime",
	Name = "Forest Slime",
	Health = 25,
	Damage = 5,
	WalkSpeed = 8,
	AggroRange = 30,
	HipHeight = 0.4,
	RootSize = Vector3.new(2.0, 1.8, 2.0),
	HeadSize = Vector3.new(1.0, 1.0, 1.0),
	Loot = "SlimeGel",
	LootMin = 1,
	LootMax = 2,
}
local MUSHROOMCREATURE = {
	Template = "Mushroom",
	Name = "Glowcap Walker",
	Health = 30,
	Damage = 6,
	WalkSpeed = 6,
	AggroRange = 25,
	HipHeight = 0.7,
	RootSize = Vector3.new(1.4, 1.6, 1.4),
	HeadSize = Vector3.new(2.0, 1.5, 2.0),
	Loot = "Glowcap",
	LootMin = 1,
	LootMax = 2,
}
local STONECREATURE = {
	Template = "StoneCreature",
	Name = "Stone Creature",
	Health = 90,
	Damage = 14,
	WalkSpeed = 7,
	AggroRange = 35,
	HipHeight = 0.9,
	RootSize = Vector3.new(1.8, 1.9, 1.5),
	HeadSize = Vector3.new(1.4, 1.2, 1.3),
	Loot = "StoneShard",
	LootMin = 1,
	LootMax = 2,
}
local KOBOLD = {
	Template = "Kobold",
	Name = "Kobold",
	Health = 30,
	Damage = 6,
	WalkSpeed = 13,
	AggroRange = 40,
	HipHeight = 1.3,
	RootSize = Vector3.new(1.7, 1.8, 1.2),
	HeadSize = Vector3.new(1.2, 1.1, 1.3),
	Loot = "IronOre",
	LootMin = 1,
	LootMax = 1,
}
local FIREIMP = {
	Template = "FireImp",
	Name = "Fire Imp",
	Health = 40,
	Damage = 10,
	WalkSpeed = 15,
	AggroRange = 45,
	HipHeight = 1.1,
	RootSize = Vector3.new(1.5, 1.6, 1.1),
	HeadSize = Vector3.new(1.15, 1.1, 1.15),
	Loot = "ImpAsh",
	LootMin = 1,
	LootMax = 2,
}
local YOUNGWYVERN = {
	Template = "YoungWyvern",
	Name = "Young Wyvern",
	Health = 120,
	Damage = 18,
	WalkSpeed = 18,
	AggroRange = 60,
	HipHeight = 1.2,
	RootSize = Vector3.new(2.0, 1.8, 4.2),
	HeadSize = Vector3.new(1.3, 1.2, 1.3),
	Loot = "WyvernScale",
	LootMin = 1,
	LootMax = 2,
}
-- Figure peoples (FigureLibrary; the CreatureFactory model while a figure is not loaded). PLACEHOLDER numbers.
local ORCRAIDER = {
	Template = "OrcRaider",
	Name = "Orc Raider",
	Health = 50,
	Damage = 10.4,
	WalkSpeed = 13,
	AggroRange = 45,
	HipHeight = 2.0,
	RootSize = Vector3.new(2.3, 2.6, 1.4),
	HeadSize = Vector3.new(1.4, 1.3, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 2,
}
local DWARFOUTLAW = {
	Template = "DwarfOutlaw",
	Name = "Dwarf Outlaw",
	Health = 48,
	Damage = 11,
	WalkSpeed = 12,
	AggroRange = 40,
	HipHeight = 1.4,
	RootSize = Vector3.new(2.2, 2.0, 1.4),
	HeadSize = Vector3.new(1.4, 1.4, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 2,
}
local ELFROGUE = {
	Template = "ElfRogue",
	Name = "Elf Rogue",
	Health = 55,
	Damage = 11,
	WalkSpeed = 15,
	AggroRange = 50,
	HipHeight = 2.2,
	RootSize = Vector3.new(1.8, 2.5, 1.1),
	HeadSize = Vector3.new(1.2, 1.3, 1.2),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 2,
}

-- Toy enemies that exist only as jointed models (EnemyRigBuilder; its STAND_IN model while none is built). They stand in the
-- camps only with EldoriaEnemyRigs (RealmEnemies). They shoot only with EldoriaEnemyRanged. PLACEHOLDER numbers.
local ZOMBIE = {
	Template = "Zombie",
	Name = "Zombie",
	Health = 60,
	Damage = 10,
	WalkSpeed = 10,
	AggroRange = 40,
	HipHeight = 1.8,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BoneShard",
	LootMin = 1,
	LootMax = 2,
}
local SKELETONARCHER = {
	Template = "SkeletonArcher",
	Name = "Skeleton Archer",
	Health = 50,
	Damage = 11,
	WalkSpeed = 12,
	AggroRange = 45,
	HipHeight = 1.8,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BoneShard",
	LootMin = 1,
	LootMax = 2,
}
local ORCSHAMAN = {
	Template = "OrcShaman",
	Name = "Orc Shaman",
	Health = 50,
	Damage = 10,
	WalkSpeed = 12,
	AggroRange = 45,
	HipHeight = 1.8,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 2,
}
local SHADOWCULTIST = {
	Template = "ShadowCultist",
	Name = "Shadow Cultist",
	Health = 55,
	Damage = 11,
	WalkSpeed = 13,
	AggroRange = 45,
	HipHeight = 1.8,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 2,
}
local NECROMANCER = {
	Template = "Necromancer",
	Name = "Necromancer",
	Health = 60,
	Damage = 12,
	WalkSpeed = 12,
	AggroRange = 45,
	HipHeight = 1.8,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BoneShard",
	LootMin = 1,
	LootMax = 3,
}

-- Owner design (cardboard figure, 2026-12-30). In no camp yet: only the Studio test picker and an authored camp spawn it.
-- The axe is part of its model (EnemyWeapons has no entry). PLACEHOLDER numbers: slower and tougher than a bandit.
local AXEKNIGHT = {
	Template = "AxeKnight",
	Name = "Axe Knight",
	Health = 90,
	Damage = 14,
	WalkSpeed = 11,
	AggroRange = 40,
	HipHeight = 2.4,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 3,
}

-- Spawn definitions: {config, position}. The authored list is plain data (SandboxSpawns, shared with WorldCamps);
-- the spawn index is the position in the list.
local spawnDefs = {}
do
	local SandboxSpawns = require(script.Parent.SandboxSpawns)
	local spawnConfigs = {
		GOBLIN = GOBLIN,
		KOBOLD = KOBOLD,
		WOLF = WOLF,
		WILDBOAR = WILDBOAR,
		BANDIT = BANDIT,
		GIANTRAT = GIANTRAT,
		SKELETON = SKELETON,
		STONECREATURE = STONECREATURE,
		CAVESPIDER = CAVESPIDER,
		FIREIMP = FIREIMP,
		YOUNGWYVERN = YOUNGWYVERN,
		FORESTGUARDIAN = FORESTGUARDIAN,
		MUSHROOMCREATURE = MUSHROOMCREATURE,
		SLIME = SLIME,
		ORCRAIDER = ORCRAIDER,
		DWARFOUTLAW = DWARFOUTLAW,
		ELFROGUE = ELFROGUE,
	}
	for _, entry in ipairs(SandboxSpawns.list) do
		table.insert(spawnDefs, { spawnConfigs[entry.kind], Vector3.new(entry.x, 1, entry.z) })
	end
end

-- Spawner keeps the population topped up. Enemy AI (aggro, chase, attack, wander) is
-- SurvivorCore Mobs only. A spawn index whose enemy SurvivorCore cannot adopt is disabled and
-- warned once, so the 15 s retry does not loop on a permanent failure.
local spawned = {}
local disabledSpawns = {} -- [index] = true
local warnedNoGround = {} -- [index] = true; a spawn without Terrain below retries silently

-- Alive = parented, not marked Dead, with a HumanoidRootPart and a Humanoid above 0 health.
local function isAliveEnemy(model)
	if not model or not model.Parent or model:GetAttribute("Dead") then
		return false
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return model:FindFirstChild("HumanoidRootPart") ~= nil and humanoid ~= nil and humanoid.Health > 0
end

task.spawn(function()
	if not placeBoot.greenvaleEnemies then
		return -- spawnDefs are Greenvale coordinates
	end
	while true do
		for i, def in ipairs(spawnDefs) do
			local existing = spawned[i]
			-- A figure that is still loading waits for a later round.
			local ready = FigureLibrary.settled(def[1].Template)
				and EnemyRigBuilder.settled(def[1].Template)
				and not disabledSpawns[i]
			if ready and not isAliveEnemy(existing) then
				-- A parented, not-Dead enemy that failed the check is a husk (parts gone, e.g. fallen
				-- below FallenPartsDestroyHeight). Destroy it so it neither accumulates nor stays in
				-- vendor Mobs activeMobs (pruned once unparented, Mobs.luau:424-425). Dead enemies keep
				-- their own delayed cleanup in the Died handler.
				if existing and existing.Parent and not existing:GetAttribute("Dead") then
					existing:Destroy()
				end
				local model, adoptFailed, noGround = makeEnemy(def[1], def[2])
				spawned[i] = model
				if noGround and not warnedNoGround[i] then
					warnedNoGround[i] = true
					warn(
						string.format(
							"[Eldoria] No Terrain below %s spawn %d at (%.0f, %.0f); retrying every 15 s.",
							tostring(def[1].Name),
							i,
							def[2].X,
							def[2].Z
						)
					)
				end
				if adoptFailed then
					disabledSpawns[i] = true
					warn(
						string.format(
							"[Eldoria] SurvivorCore could not adopt %s (spawn %d) – spawn disabled.",
							tostring(def[1].Name),
							i
						)
					)
				end
			end
		end
		task.wait(15)
	end
end)

-- Studio-only test enemies of the weapon picker (EldoriaTestPicker). A live server has no event and no handler.
if game:GetService("RunService"):IsStudio() then
	local MAX_TEST_ENEMIES = 5
	local DUMMY_HEALTH = 5000 -- set after creation: EnemyStats caps the health of an archetype
	local dummyConfig = table.clone(BANDIT)
	dummyConfig.Name = "Training Dummy"
	dummyConfig.Damage = 0
	dummyConfig.AggroRange = 0
	local testEnemies = {}
	local testArchetypes = {
		Goblin = GOBLIN,
		Kobold = KOBOLD,
		Bandit = BANDIT,
		Wolf = WOLF,
		WildBoar = WILDBOAR,
		Skeleton = SKELETON,
		GiantRat = GIANTRAT,
		OrcRaider = ORCRAIDER,
		DwarfOutlaw = DWARFOUTLAW,
		ElfRogue = ELFROGUE,
		CaveTroll = CAVETROLL,
		Minotaur = MINOTAUR,
		Zombie = ZOMBIE,
		SkeletonArcher = SKELETONARCHER,
		OrcShaman = ORCSHAMAN,
		ShadowCultist = SHADOWCULTIST,
		Necromancer = NECROMANCER,
		AxeKnight = AXEKNIGHT,
	}
	-- A function, not an event: the picker tells the player the answer (a code of TestPicker.CODES).
	local spawnFunction = Instance.new("BindableFunction")
	spawnFunction.Name = "EldoriaTestSpawnEnemy"
	spawnFunction.OnInvoke = function(player, action)
		for i = #testEnemies, 1, -1 do
			if action == "clear" then
				testEnemies[i]:Destroy()
			end
			if not isAliveEnemy(testEnemies[i]) then
				table.remove(testEnemies, i)
			end
		end
		-- An archetype named by the combat test corner (EldoriaArenaServer); the allowlist is this table, nothing else is spawned.
		local archetype = if type(action) == "string" then testArchetypes[action] else nil
		if action ~= "dummy" and action ~= "attacker" and not archetype then
			return "requested"
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root then
			return "refused"
		end
		if #testEnemies >= MAX_TEST_ENEMIES then
			notify(player, "At most " .. MAX_TEST_ENEMIES .. " test enemies", "red")
			return "limit"
		end
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		local forward = if look.Magnitude > 0.01 then look.Unit else Vector3.zAxis
		local position = root.Position + forward * 12
		-- The hub stands on built floors, so any surface counts here, not only Terrain.
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local ignored = { enemiesFolder }
		for _, other in ipairs(Players:GetPlayers()) do
			table.insert(ignored, other.Character)
		end
		params.FilterDescendantsInstances = ignored
		local hit = workspace:Raycast(position + Vector3.new(0, 6, 0), Vector3.new(0, -60, 0), params)
		local config = table.clone(if action == "dummy" then dummyConfig else (archetype or BANDIT))
		if not enemyRigs and EnemyRigBuilder.STAND_IN[config.Template] then
			notify(player, "This enemy needs the ServerStorage switch EldoriaEnemyRigs", "yellow")
			return "refused"
		end
		-- Figures and rigs that are still loading would spawn a fallback look (as in the normal spawn loop).
		if not (FigureLibrary.settled(config.Template) and EnemyRigBuilder.settled(config.Template)) then
			notify(player, "Enemy models are still loading, try again in a moment", "yellow")
			return "refused"
		end
		config.FloorY = hit and hit.Position.Y -- nil = the Terrain below
		local model = makeEnemy(config, position)
		if not model then
			notify(player, "No test enemy: no ground or no model", "red")
			return "refused"
		end
		if action == "dummy" then
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			humanoid.MaxHealth = DUMMY_HEALTH
			humanoid.Health = DUMMY_HEALTH
			model.HumanoidRootPart.Anchored = true
		end
		table.insert(testEnemies, model)
		return "requested"
	end
	spawnFunction.Parent = ServerStorage
end

-- Realm places: the loot camps of the run layout (RealmLayout) are populated while players are near
-- (CampDirector). Independent of any run.
if placeBoot.role == "realm" then
	local RealmEnemies = require(script.Parent.RealmEnemies)
	local CampDirector = require(script.Parent.CampDirector)
	local CampGuards = require(script.Parent.CampGuards)
	local GroundProbe = require(script.Parent.GroundProbe)
	local archetypes = {
		Goblin = GOBLIN,
		Kobold = KOBOLD,
		Bandit = BANDIT,
		Wolf = WOLF,
		WildBoar = WILDBOAR,
		Skeleton = SKELETON,
		GiantRat = GIANTRAT,
		OrcRaider = ORCRAIDER,
		DwarfOutlaw = DWARFOUTLAW,
		ElfRogue = ELFROGUE,
		CaveTroll = CAVETROLL,
		Minotaur = MINOTAUR,
		Zombie = ZOMBIE,
		SkeletonArcher = SKELETONARCHER,
		OrcShaman = ORCSHAMAN,
		ShadowCultist = SHADOWCULTIST,
		Necromancer = NECROMANCER,
		AxeKnight = AXEKNIGHT,
	}
	local realm = require(ReplicatedStorage.Eldoria.PlaceConfig).realmOf(game.PlaceId)
	-- Only the combined place has regions; there a bandit camp holds the people of its region.
	local regionOf = if realm == "four" then require(ReplicatedStorage.Eldoria.RealmRegions).dominant else nil
	local camps = require(script.Parent.RealmLayout).get().camps
	local roster, unmatched = RealmEnemies.roster(camps, realm, regionOf, enemyRigs)
	if #unmatched > 0 then
		warn("[Eldoria] no camp for the enemy override of: " .. table.concat(unmatched, ", "))
	end
	local director = CampDirector.new(roster, {
		playerPositions = function()
			return RealmEnemies.livingPositions(Players:GetPlayers())
		end,
		spawn = RealmEnemies.spawner(archetypes, {
			make = function(config, enemy)
				return makeEnemy(config, Vector3.new(enemy.x, enemy.y, enemy.z), enemy.post)
			end,
			floorBelow = function(x, y, z, depth, point)
				local ignored = { enemiesFolder, point }
				for _, player in ipairs(Players:GetPlayers()) do
					table.insert(ignored, player.Character)
				end
				return GroundProbe.floorBelow(x, y, z, depth, ignored)
			end,
			warn = function(text)
				warn("[Eldoria] camp enemies: " .. text)
			end,
		}),
		isAlive = isAliveEnemy,
		despawn = function(model)
			if RealmEnemies.mayDestroy(model) then
				model:Destroy()
			end
		end,
		now = os.clock,
		guardGivenUp = function(guard)
			warn(
				"[Eldoria] guard camp "
					.. guard
					.. ": an enemy cannot be created, the loot may open without it"
			)
		end,
	})
	CampGuards.register(director.cleared) -- the loot chests ask it before they open
	local running = true
	script.Destroying:Connect(function()
		running = false
		director.shutdown()
	end)
	task.spawn(function()
		-- No camp before the figures have loaded or failed, else its enemies keep the factory models.
		FigureLibrary.awaitSettled()
		EnemyRigBuilder.awaitSettled()
		while running do
			local ok, err = pcall(director.step)
			if not ok then
				warn("[Eldoria] camp enemies: " .. tostring(err))
			end
			task.wait(1)
		end
	end)
end

-- ========================= STARTER KIT =========================
-- Granted once per session when the player commits to a race:
-- a weapon, an axe for wood, and a pickaxe for stone/ore.
-- Top-up, not add: each starter tool is raised to quantity 1 only if missing, in the grid and worn (the session
-- default already holds an OldSword). replaceInventory re-runs the top-up after every
-- Port.replace, so the persistence load order cannot duplicate or lose a starter tool.
-- A refused top-up is NOT spilled (G2b-2b-3a): it is an unmade grant, not owned value, and every
-- replace re-runs the top-up, so spilling it would farm duplicate kits. It only warns once.
-- #12 slice 1b: the kit waits until EldoriaLoadState is "Ready" (LoadReadiness.starterKitAction);
-- never when "Failed". starterKitGranted is set only after the top-up actually ran.

local starterKitGranted = {}
local starterRefusalWarned = {} -- [userId] = true after the first refused top-up warning
local starterKitPending = {} -- [player] = cancel of the kit waiting for the load state; cleared on leave

-- Tells the settlement chest that the kit is in the inventory, so arrived loot may follow it.
local function publishStarterKit(player)
	if starterKitGranted[player.UserId] and inventories[player] then
		player:SetAttribute("EldoriaStarterKit", true)
	end
end

-- #12 slice 1b: runs apply once the player's EldoriaLoadState allows it (LoadReadiness.drive). The
-- changed signal is connected FIRST, then the current state is read (it may already be "Ready" or
-- "Failed"); decide is re-evaluated at every check, so it reads the session state at execution time.
-- The connection is dropped on "grant"/"skip"; the returned cancel disconnects it (called on leave).
-- Nothing runs for a player who already left.
local function whenLoadAllows(player, decide, apply)
	return LoadReadiness.drive(
		function(handler)
			local conn = player:GetAttributeChangedSignal("EldoriaLoadState"):Connect(handler)
			local restoreConn = if testSaveActive
				then player:GetAttributeChangedSignal(StudioTestSave.ATTRIBUTE):Connect(handler)
				else nil
			return function()
				conn:Disconnect()
				if restoreConn then
					restoreConn:Disconnect()
				end
			end
		end,
		function()
			return player:GetAttribute("EldoriaLoadState")
		end,
		decide,
		function()
			if player.Parent ~= nil then
				apply()
			end
		end
	)
end

-- The starter kit goes through one ordered step per tool (StarterKit): add it when missing, wear it at once if it
-- has a hand slot and the slot is free. Adding all tools first would let a restored grid with room for one more
-- item take the sword and refuse the axe. The pickaxe has no slot and stays in the grid.
local starterConfig = {
	tools = Adapter.STARTER_TOOLS,
	slots = Adapter.STARTER_SLOTS,
	topUp = Adapter.starterTopUp,
}

local function starterPort(player)
	return {
		owned = function()
			return SurvivorCorePort.owned(player)
		end,
		add = function(itemId, qty)
			return addItem(player, itemId, qty)
		end,
		isWorn = function(itemId)
			return SurvivorCorePort.isWorn(player, itemId)
		end,
		slotTaken = function(slot)
			for _, piece in ipairs(SurvivorCorePort.wornPieces(player)) do
				if piece.slot == slot then
					return true
				end
			end
			return false
		end,
		equip = function(slot, itemId)
			SurvivorCorePort.equipArrived(player, slot, itemId)
		end,
		refused = function(itemId, code)
			if not starterRefusalWarned[player.UserId] then
				starterRefusalWarned[player.UserId] = true
				warn(
					"[Eldoria] starter kit top-up refused for "
						.. player.Name
						.. ": "
						.. tostring(itemId)
						.. " ("
						.. tostring(code)
						.. ")"
				)
			end
		end,
	}
end

-- Tops the kit up and puts the sword and axe on (the pickaxe stays in the grid). Runs before arrivals are let in
-- (EldoriaStarterKit): an arriving piece takes the slot of a starter. An occupied slot or a worn unit is left alone.
local function topUpStarterKit(player)
	StarterKit.apply(starterPort(player), starterConfig, true)
end

-- Wear only, without a top-up (a respawn can follow a replaced inventory).
local function wearStarterKit(player)
	StarterKit.apply(starterPort(player), starterConfig, false)
end

task.spawn(function()
	local raceChanged = ServerStorage:WaitForChild("EldoriaRaceChanged", 30)
	if not raceChanged then
		return
	end
	local function grantStarterKit(player)
		topUpStarterKit(player)
		starterKitGranted[player.UserId] = true
		-- Name only the starter tools the player actually owns (a top-up can be refused).
		local names = {}
		for _, itemId in ipairs(Adapter.STARTER_TOOLS) do
			if SurvivorCorePort.ownedCount(player, itemId) >= 1 then
				table.insert(names, ItemData.Get(itemId).Name)
			end
		end
		if #names > 0 then
			Remotes.Notify:FireClient(
				player,
				"You set out with: " .. table.concat(names, ", ") .. ".",
				"green"
			)
		end
		publishStarterKit(player)
	end

	raceChanged.Event:Connect(function(player, _raceId)
		if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent == nil then
			return
		end
		if starterKitGranted[player.UserId] or starterKitPending[player] then
			return
		end
		starterKitPending[player] = whenLoadAllows(player, function(state)
			return StudioTestSave.starterKitAction(
				testSaveActive,
				player:GetAttribute(StudioTestSave.ATTRIBUTE),
				LoadReadiness.starterKitAction(state, starterKitGranted[player.UserId] == true)
			)
		end, function()
			grantStarterKit(player)
		end)
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	starterKitGranted[player.UserId] = nil
	starterRefusalWarned[player.UserId] = nil
	local cancelKit = starterKitPending[player]
	starterKitPending[player] = nil
	if cancelKit then
		cancelKit()
	end
end)

-- ========================= PLAYERS =========================

-- G2b-2b-2: the ONE world grant bridge (pickups, loot chests, Studio harness). All or nothing:
-- returns (ok, code); a refused item stays in the world. The handler never yields; OnInvoke is set
-- before the bridge is parented, so an Invoke can never wait on a missing handler.
local grantItemFunc = Instance.new("BindableFunction")
grantItemFunc.Name = "EldoriaGrantItem"
grantItemFunc.OnInvoke = function(player, itemId, count, source, chest)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return false, "invalid"
	end
	if type(itemId) ~= "string" or not WorldGrantRules.validCount(count) then
		return false, "invalid"
	end
	local ok, code
	if source == "stash" then
		-- The settlement chest hands its own units back (EldoriaSettlement): no new weapon is rolled, and the units
		-- leave the chest in the same ledger batch. Without the chest entries nothing would pay for them.
		if type(chest) ~= "table" then
			return false, "invalid"
		end
		ok, code = addItem(player, itemId, count, chest)
	else
		ok, code = SurvivorCorePort.newFind(player, function()
			return addItem(player, itemId, count)
		end)
	end
	if ok then
		TelemetryHub.looted(player, itemId, "Grant", count)
	end
	if not ok and code == "full" then
		notifyFull(player)
	end
	return ok, code
end
grantItemFunc.Parent = ServerStorage

-- ========================= PERSISTENCE BRIDGES =========================
-- Used by EldoriaPersistence to load and save player data.

local getInvFunc = Instance.new("BindableFunction")
getInvFunc.Name = "EldoriaGetInventory"
getInvFunc.Parent = ServerStorage

-- Weapon tooltip data for server code (issue #93 decides how it reaches the client; no remote here).
local getTooltipFunc = Instance.new("BindableFunction")
getTooltipFunc.Name = "EldoriaGetWeaponTooltip"
getTooltipFunc.OnInvoke = function(player, itemId)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or type(itemId) ~= "string" then
		return nil
	end
	return getTooltip(player, itemId)
end
getTooltipFunc.Parent = ServerStorage

local setInvEvent = Instance.new("BindableEvent")
setInvEvent.Name = "EldoriaSetInventory"
setInvEvent.Parent = ServerStorage

local invChangedEvent = Instance.new("BindableEvent")
invChangedEvent.Name = "EldoriaInventoryChanged"
invChangedEvent.Parent = ServerStorage

local equipToolEvent = Instance.new("BindableEvent")
equipToolEvent.Name = "EldoriaEquipTool"
equipToolEvent.Parent = ServerStorage

getInvFunc.OnInvoke = function(player)
	return inventories[player]
end

-- #12 slice 1b: [player] = true once the persistence bridge EldoriaSetInventory applied an inventory;
-- the join default (onPlayerAdded) then never overwrites it. Cleared on leave.
local loadedInventory = {}

-- Every Port.replace goes through here: if the starter kit was already granted this session,
-- the top-up runs again so a later load cannot remove (or, via the top-up, duplicate) it.
-- G2b-2b-3a: each Port.replace overwrites the Port's load overflow, so it is taken right here EVERY
-- time (never later) and spilled at the player's root when a live character exists, otherwise
-- queued until CharacterAdded (hookDeath). Unknown ids in it are reported lost.
local function replaceInventory(player, v1Inventory)
	inventories[player] = SurvivorCorePort.replace(player, v1Inventory)
	if inventories[player] == nil then
		return -- the player is not (or no longer) in the game: there is no inventory to hand on
	end
	local okTake, loadOverflow = pcall(SurvivorCorePort.takeLoadOverflow, player)
	-- G2b-2b-3b ordering: the overflow just taken is spilled/queued BEFORE topUpStarterKit and
	-- syncInventory run (queueOrSpill never throws), so a throw there cannot lose it.
	if not okTake then
		warn("[Eldoria] takeLoadOverflow failed: " .. tostring(loadOverflow))
	elseif type(loadOverflow) == "table" and #loadOverflow > 0 then
		queueOrSpill(player, SpillRules.fromOverflow(loadOverflow), nil, nil)
	end
	if starterKitGranted[player.UserId] then
		topUpStarterKit(player)
	end
	-- G3b-2B: forced, so the client always gets the grid of the inventory just replaced.
	syncInventory(player, true)
	publishStarterKit(player)
end

setInvEvent.Event:Connect(function(player, inv)
	if typeof(player) == "Instance" and player:IsA("Player") then
		-- Hydrate SurvivorCore from the loaded v1 blob. Ungated: this bridge fires while the load
		-- state is still "Loading" (EldoriaPersistence apply path).
		if player.Parent ~= nil then
			loadedInventory[player] = true
		end
		replaceInventory(player, inv or {})
	end
end)

-- The test restore uses the same path, but called directly: it needs the result, and no replace may follow it.
if testSaveActive then
	StudioTestSave.provide({
		replace = function(player, counts)
			loadedInventory[player] = true
			replaceInventory(player, counts)
			return SurvivorCorePort.projection(player)
		end,
		hasInventory = function(player)
			return inventories[player] ~= nil
		end,
	})
end

-- Asks for the Tools of the worn pieces again (hotbar). An item id is ignored: the EquippedTools of a saved profile, which
-- EldoriaPersistence still sends, stay in the grid until the player wears them.
equipToolEvent.Event:Connect(function(player)
	if typeof(player) == "Instance" and player:IsA("Player") then
		reconcileHandTools(player)
	end
end)

-- ========================= GROUND BAGS (L7b-2, ADR 0021) =========================
-- A dead body or bag is ONE container; items are taken one by one, "take all" only into an empty
-- inventory. Logic lives in GroundBagService (injected effects); this is the production wiring.

local GroundBagCore = require(ReplicatedStorage.Eldoria.GroundBagCore)
local GroundBagService = require(script.Parent.GroundBagService)

local GridInventory = require(ReplicatedStorage.Eldoria.GridInventory)

local BAG_PICKUP_INTERVAL = 0.25
-- G3c-2: true = the bag prompt opens the loot window (lootTake/lootTakeAll via InventoryCommand);
-- false = the interim direct take. Now true: the G4b client is merged and smoke-tested in Studio.
local BAG_OPEN_VIA_PROMPT = true
local bagReadyAt = {} -- [player] = os.clock() time when the next pickup is allowed

-- "Empty" means nothing beyond the starter kit (at most one of each starter tool, and the bandage ration): the
-- tools are never dropped, so a respawned player would otherwise never qualify for take-all.
local function isInventoryEmpty(player)
	local starters = {}
	for _, id in ipairs(Adapter.STARTER_TOOLS) do
		starters[id] = true
	end
	for id, count in pairs(SurvivorCorePort.projection(player)) do
		if not (starters[id] and count <= 1) and not HealingUse.isRation(id, count) then
			return false
		end
	end
	return true
end

-- All bag visuals live under one Folder so the death raycast can ignore them.
local bagFolder = Instance.new("Folder")
bagFolder.Name = "EldoriaGroundBags"
bagFolder.Parent = workspace

-- Roblox section: the only ProximityPrompt this module's bags create. A thrown spear is shown stuck in the ground instead
-- of a bag (the bag look when its model fails), and only from reveal() on, when the visible flight is over.
local function makeBagVisual(position, kind, handlers, _ownerUserId, _bagId, basket, details)
	local part = Instance.new("Part")
	part.Name = if kind == "death" then "Body" else "Bag"
	part.Anchored = true
	part.CanCollide = false
	part.Size = Vector3.new(1.6, 0.8, 1.2)
	part.Color = Color3.fromRGB(139, 105, 60)
	part.Material = Enum.Material.Fabric
	part.Position = Vector3.new(position.x, position.y, position.z)
	part:SetAttribute("BagKind", kind) -- display only, never identity
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if BAG_OPEN_VIA_PROMPT then "Open" else "Take item"
	prompt.ObjectText = if kind == "death" then "Body" else "Bag"
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = part
	prompt.Triggered:Connect(handlers.onTrigger)
	part.Destroying:Connect(handlers.onGone)
	if kind == "thrown" then
		local itemId = next(basket)
		prompt.ObjectText = ItemData.Get(itemId).Name
		local holder = Instance.new("Folder")
		holder.Name = "StuckWeapon"
		local ok, err = pcall(function()
			local handle = buildEnemyWeapon(holder, itemId)
			assert(handle, "no visual")
			local flight = details and details.direction
			local pose = require(ReplicatedStorage.Eldoria.SpearThrow).stuckPose(
				flight and flight.X,
				flight and flight.Z,
				WeaponDefs.byId[itemId].lengthStuds
			)
			local point = Vector3.new(pose.x, pose.y, pose.z)
			-- Adapter.bagPosition lies 0.5 studs above the ground. The point of a weapon is at -Z of its Handle.
			local middle = part.Position - Vector3.new(0, 0.5, 0) - point * pose.back
			local target = CFrame.lookAt(middle, middle + point)
			local oldHandle = handle.CFrame
			local moved = {}
			for _, item in ipairs(holder:GetDescendants()) do
				if item:IsA("BasePart") then
					table.insert(moved, { part = item, frame = item.CFrame })
				end
			end
			for _, entry in ipairs(moved) do
				entry.part.Anchored = true
				entry.part.CanCollide = false
				entry.part.CanTouch = false
				entry.part.CanQuery = false
				entry.part.CFrame = target * oldHandle:Inverse() * entry.frame
			end
		end)
		if ok then
			part.Transparency = 1
			holder.Parent = part
		else
			holder:Destroy()
			warn("[GroundBag] thrown " .. tostring(itemId) .. " is shown as a bag: " .. tostring(err))
		end
		return {
			reveal = function()
				part.Parent = bagFolder
			end,
			Destroy = function()
				part:Destroy()
			end,
		}
	end
	part.Parent = bagFolder
	return part
end

local groundBags = GroundBagService.new({
	core = GroundBagCore,
	-- Live tuning (epic #1): GLOBAL death-bag TTL and owner-only window, stored per bag at creation.
	deathBagWindows = function()
		return LiveConfig.deathBagWindows()
	end,
	addUpTo = function(player, itemId, n)
		return SurvivorCorePort.addUpTo(player, itemId, n)
	end,
	drainForDeath = function(player, starters)
		return SurvivorCorePort.drainForDeath(player, starters)
	end,
	-- G2b-2b-2: the fit oracle, so an entry that does not fit no longer blocks the others.
	fits = function(p, id)
		return SurvivorCorePort.fitCount(p, id)
	end,
	notify = function(player, text)
		notify(player, text, "yellow")
	end,
	resync = function(player)
		if inventories[player] then
			inventories[player] = SurvivorCorePort.projection(player)
			syncInventory(player)
		end
	end,
	now = os.clock,
	delay = function(seconds, fn)
		return task.delay(seconds, fn)
	end,
	cancel = function(handle)
		task.cancel(handle)
	end,
	makeVisual = makeBagVisual,
	-- The weapon record of a thrown spear goes to whoever picks it up.
	adoptRecord = weaponStore and weaponStore.adopt,
	isAlive = function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0
	end,
	rootPosition = function(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return root and root.Position
	end,
	itemKnown = function(itemId)
		return ItemData.Get(itemId) ~= nil
	end,
	isInventoryEmpty = isInventoryEmpty,
	tryAcquire = function(player, now)
		local ready = bagReadyAt[player]
		if ready ~= nil and ready > now then
			return false
		end
		bagReadyAt[player] = now + BAG_PICKUP_INTERVAL
		return true
	end,
	forgetCooldown = function(player)
		bagReadyAt[player] = nil
	end,
	warn = function(text)
		warn(text)
	end,
	-- G3c-2 loot window (docs/INVENTORY-PROTOCOL.md).
	openViaPrompt = BAG_OPEN_VIA_PROMPT,
	-- All-or-nothing grant through the Port. Nothing after the grant may raise: the projection and
	-- sync step is pcall-wrapped, so a granted basket always answers true (GroundBagService treats
	-- a raise as "maybe granted" and removes the entry).
	addBasket = function(player, basket)
		if not inventories[player] then
			return false, "unavailable"
		end
		local ok, code = SurvivorCorePort.addBasket(player, basket)
		if not ok then
			return false, code
		end
		local okSync, syncErr = pcall(function()
			inventories[player] = SurvivorCorePort.projection(player)
			syncInventory(player)
		end)
		if not okSync then
			warn("[GroundBag] sync after loot grant failed: " .. tostring(syncErr))
		end
		return true
	end,
	footprint = function(itemId)
		local def = ItemData.Get(itemId)
		if not def then
			return 1, 1
		end
		return GridInventory.footprint(def, false)
	end,
	-- Late-bound: the InventoryCommand remote is created further down.
	send = function(player, message)
		local remote = inventoryCommandRemote
		if remote == nil then
			return
		end
		local okFire, err = pcall(function()
			remote:FireClient(player, message)
		end)
		if not okFire then
			warn("[GroundBag] loot message push failed: " .. tostring(err))
		end
	end,
	gridRev = function(player)
		return SurvivorCorePort.revision(player)
	end,
})

script.Destroying:Connect(function()
	groundBags:shutdown()
end)

-- G2b-2b-3a spill bags. Position: `origin` (enemy loot) or the player's live root, grounded by a
-- 60-stud raycast that ignores the player's character, `ignore` (the enemy model, a victim) and the bag folder, then
-- Adapter.bagPosition (spawn fallback). Without a position the loss is queued. Second result: whether the ray found
-- ground (without it the position is `origin` itself, maybe in the air).
local function spillPosition(player, origin, ignore)
	if origin == nil then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (root and humanoid and humanoid.Health > 0) then
			return nil
		end
		origin = root.Position
	end
	local ignored = { bagFolder }
	for _, model in pairs({ player.Character, ignore }) do
		table.insert(ignored, model)
	end
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = ignored
	local hit = workspace:Raycast(origin, Vector3.new(0, -60, 0), params)
	local spawnPart = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return Adapter.bagPosition(
		origin,
		if hit then hit.Position else origin,
		spawnPart and spawnPart.Position,
		workspace.FallenPartsDestroyHeight
	),
		hit ~= nil
end

local function isKnownItem(itemId)
	return ItemData.Get(itemId) ~= nil
end

-- At the player's root (origin nil) the queued basket is merged in, so one call flushes the queue.
-- One spawnBag per 64-entry chunk; failed chunks and cut entries are re-queued, unknown ids are
-- reported lost (GroundBagCore.normalize would drop them silently).
spillLoss = function(player, basket, origin, ignore)
	local pending = basket
	if origin == nil then
		pending = SpillRules.merge(SpillRules.take(spillQueue, player), basket)
	end
	if SpillRules.total(pending) <= 0 then
		return
	end
	local okPos, position = pcall(spillPosition, player, origin, ignore)
	if not okPos then
		warn("[Eldoria] spill position failed: " .. tostring(position))
	end
	if not okPos or position == nil then
		queueLoss(player, pending)
		return
	end
	local result = SpillRules.flush(pending, isKnownItem, function(chunk)
		return groundBags:spawnBag(position, chunk, "spill", player.UserId)
	end)
	for itemId, n in pairs(result.unknown) do
		warn("[Eldoria] spill lost " .. n .. "x unknown item id " .. tostring(itemId))
	end
	if SpillRules.total(result.requeue) > 0 then
		warn("[Eldoria] spill bag spawn failed or cut for " .. player.Name .. "; items queued")
		queueLoss(player, result.requeue)
	end
end

-- Gated extraction-run test slice (EXPEDITION-DESIGN 5a): assigned below, after the inventory commands' helpers.
local expeditionWorld = nil
local discardCarried = nil

local function hookDeath(player, character)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not humanoid then
		return
	end
	humanoid.Died:Once(function()
		local okHook, hookErr = pcall(function()
			local root = character:FindFirstChild("HumanoidRootPart")
			local death = root and root.Position
			local ground = nil
			if death then
				local params = RaycastParams.new()
				local ignore = { character, bagFolder }
				for _, other in ipairs(Players:GetPlayers()) do
					if other.Character and other.Character ~= character then
						table.insert(ignore, other.Character)
					end
				end
				params.FilterDescendantsInstances = ignore
				local hit = workspace:Raycast(death, Vector3.new(0, -60, 0), params)
				ground = if hit then hit.Position else death
			end
			local spawnPart = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
			local pos = Adapter.bagPosition(
				death,
				ground,
				spawnPart and spawnPart.Position,
				workspace.FallenPartsDestroyHeight
			)
			if expeditionWorld ~= nil and expeditionWorld.isLeaving(player) then
				discardCarried(player) -- the run is over: nothing of it may stay in the realm
			else
				groundBags:onDeath(player, pos)
			end
		end)
		if not okHook then
			warn("[GroundBag] death hook: " .. tostring(hookErr))
		end
		-- The death hook above stays the only inventory drain; the run only records the death.
		if expeditionWorld ~= nil then
			local okRun, runErr = pcall(expeditionWorld.markDead, player)
			if not okRun then
				warn("[Expedition] markDead: " .. tostring(runErr))
			end
		end
		TelemetryHub.died(player)
	end)
	-- G2b-2b-3a: a new live character flushes the player's queued spill at its root.
	local root = character:FindFirstChild("HumanoidRootPart")
		or character:WaitForChild("HumanoidRootPart", 10)
	if root then
		queueOrSpill(player, {}, nil, nil)
	end
end

-- ========================= INVENTORY COMMANDS (G3b-2B, ADR 0022) =========================
-- The handler (src/server/InventoryCommands.luau) is pure and fully synchronous; this is the
-- production wiring. Created after the ground bags and spillPosition, before onPlayerAdded.

local InventoryCommands = require(script.Parent.InventoryCommands)
local InventoryProtocol = require(ReplicatedStorage.Eldoria.InventoryProtocol)

-- Server-side root position only (the same grounded position a spill uses).
local function dropPosition(player)
	return spillPosition(player, nil, nil)
end

-- End of an aborted realm run: the death drain (the starter kit stays) without a ground bag. No yields.
discardCarried = function(player)
	SurvivorCorePort.drainForDeath(player, nil)
	if inventories[player] then
		inventories[player] = SurvivorCorePort.projection(player)
		syncInventory(player, true)
	end
end

-- GameMode.CURRENT is "normal" or "hardcore" (GameMode.MODES). One source for the death drain and the way home.
local function currentMode()
	return GameMode.CURRENT
end

-- Gated extraction-run test slice (EXPEDITION-DESIGN 5a, interim, non-durable). With
-- ExpeditionConfig.ENABLED false (the default) start() creates nothing at all outside a realm place.
expeditionWorld = require(script.Parent.ExpeditionWorld).start({
	role = placeBoot.role,
	whenLoaded = function(p, fn)
		return whenLoadAllows(p, function(state)
			return LoadReadiness.joinDefaultAction(state, false)
		end, fn)
	end,
	onInventoryChanged = function(fn)
		return invChangedEvent.Event:Connect(fn)
	end,
	projection = function(p)
		return SurvivorCorePort.projection(p)
	end,
	isLoaded = function(p)
		return SurvivorCorePort.isLoaded(p)
	end,
	remove = function(p, itemId, count)
		return SurvivorCorePort.stashRemove(p, itemId, count) == true
	end,
	restore = function(p, itemId, count)
		return SurvivorCorePort.stashGrant(p, itemId, count, function()
			return SurvivorCorePort.addBasket(p, { [itemId] = count })
		end) == true
	end,
	spill = function(p, itemId, count)
		SurvivorCorePort.unstash(p, itemId, count)
		queueOrSpill(p, { [itemId] = count }, nil, nil)
	end,
	wornCount = function(p)
		return SurvivorCorePort.wornCount(p)
	end,
	wornItems = SurvivorCorePort.wornItems,
	detachWorn = SurvivorCorePort.detachWorn,
	equipArrived = SurvivorCorePort.equipArrived,
	mode = currentMode,
	-- Loadout of an arrival: as much as fits goes into the backpack, the records with it.
	grant = function(p, itemId, count)
		SurvivorCorePort.stashGrant(p, itemId, count, function()
			return SurvivorCorePort.addUpTo(p, itemId, count)
		end)
	end,
	order = SurvivorCorePort.addOrder,
	exportWeapons = SurvivorCorePort.exportWeapons,
	importWeapons = SurvivorCorePort.importWeapons,
	clearWeapons = SurvivorCorePort.clearWeapons,
	destroyTools = reconcileHandTools,
	discardCarried = discardCarried,
	resync = function(p)
		if inventories[p] then
			inventories[p] = SurvivorCorePort.projection(p)
			syncInventory(p, true)
		end
	end,
	notify = notify,
	transit = if placeBoot.role == "realm" then require(script.Parent.TransitWorld).get() else nil,
	-- Starter mission "Erster Erfolg" (#443): inert unless FirstSuccessConfig switches it on for this place.
	firstSuccess = require(script.Parent.FirstSuccessWorld).start({
		role = placeBoot.role,
		isStudio = game:GetService("RunService"):IsStudio(),
		makeEnemy = makeEnemy,
		isAlive = isAliveEnemy,
		bandit = BANDIT,
		figuresSettled = FigureLibrary.settled,
		equipArrived = SurvivorCorePort.equipArrived,
		now = os.clock,
		log = print,
	}),
})
if placeBoot.role == "hub" then
	require(script.Parent.HubGates).start({
		isLoaded = function(p)
			return SurvivorCorePort.isLoaded(p)
		end,
		notify = notify,
	})
end
-- K2a: a finished run takes nothing more (chests, drops, bags, pickups, harvest, craft, quest rewards).
-- A hub player who is travelling has already packed: a later find is refused, not lost. Transit clears the
-- trip before it releases the chest, so the packed gear can come back.
local hubTransit = if placeBoot.role == "hub" then require(script.Parent.TransitWorld).get() else nil
SurvivorCorePort.setGrantGate(function(p)
	return not expeditionWorld.isLeaving(p) and not (hubTransit and hubTransit.isTravelling(p))
end)
healing.setAwayCheck(function(p)
	return expeditionWorld.isLeaving(p) or (hubTransit ~= nil and hubTransit.isTravelling(p))
end)
repair.setAwayCheck(function(p)
	return expeditionWorld.isLeaving(p) or (hubTransit ~= nil and hubTransit.isTravelling(p))
end)
if expeditionWorld.enabled then
	script.Destroying:Connect(function()
		expeditionWorld.shutdown()
	end)
end

-- S2b-2b: the equipment owner is built INSIDE the Port (only the Port names the grid gate and
-- grants); EldoriaServer supplies the world reads. No yields in any of them. A failed start is
-- warned (not halted): equip/unequip then answer 'unavailable'. Equipment changes touch the gate
-- revision, so the next syncInventory pushes a fresh snapshot (with `equipment`).
if
	not SurvivorCorePort.startEquipment({
		isAlive = function(p)
			local character = p.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			return p.Parent == Players
				and character ~= nil
				and character.Parent ~= nil
				and humanoid ~= nil
				and humanoid.Health > 0
		end,
		heldWeaponId = function(p)
			local character = p.Character
			local tool = character and character:FindFirstChildOfClass("Tool")
			local id = tool and tool:GetAttribute("ItemId")
			return if type(id) == "string" then id else nil
		end,
		mode = currentMode,
		isStarter = function(entry)
			return type(entry) == "table" and table.find(Adapter.STARTER_TOOLS, entry.itemId) ~= nil
		end,
		warn = function(text)
			warn(text)
		end,
		visualMesh = CodeWeapons.get,
	})
then
	warn("[Eldoria] equipment unavailable: equip and unequip will answer 'unavailable'.")
end
-- Equipment that left for a journey or came back from one: the projection does not show it, so the snapshot is
-- forced.
SurvivorCorePort.setEquipmentMoved(function(p)
	if inventories[p] then
		inventories[p] = SurvivorCorePort.projection(p)
		syncInventory(p, true)
	end
end)

local inventoryCommands = InventoryCommands.new({
	protocol = InventoryProtocol,
	layout = function(p, op)
		return SurvivorCorePort.layout(p, op)
	end,
	dropStack = function(p, id, n)
		return SurvivorCorePort.dropStack(p, id, n)
	end,
	dropWorn = SurvivorCorePort.dropWorn,
	restoreDropped = function(p, basket)
		return SurvivorCorePort.restoreDropped(p, basket)
	end,
	revision = function(p)
		return SurvivorCorePort.revision(p)
	end,
	gridSnapshot = function(p)
		return SurvivorCorePort.gridSnapshot(p)
	end,
	spawnDrop = InventoryCommands.makeSpawnDrop(groundBags, dropPosition),
	countDropBags = function(userId, kind)
		return groundBags:countLive(userId, kind)
	end,
	bagCount = function()
		return groundBags:count()
	end,
	maxBags = GroundBagCore.MAX_BAGS,
	isAlive = function(p)
		local character = p.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return p.Parent == Players
			and character ~= nil
			and character.Parent ~= nil
			and humanoid ~= nil
			and humanoid.Health > 0
	end,
	position = dropPosition,
	destroyTools = reconcileHandTools,
	ledgerCount = function(p, id)
		return SurvivorCorePort.ownedCount(p, id)
	end,
	known = isKnownItem,
	send = function(p, msg)
		local remote = inventoryCommandRemote
		if remote ~= nil then
			remote:FireClient(p, msg)
		end
	end,
	-- Only while the player still has an inventory: a command after PlayerRemoving must not
	-- recreate an entry.
	resync = function(p)
		if inventories[p] then
			inventories[p] = SurvivorCorePort.projection(p)
			syncInventory(p, true)
		end
	end,
	spill = function(p, basket)
		queueOrSpill(p, basket, nil, nil)
	end,
	now = os.clock,
	warn = function(text)
		warn(text)
	end,
	-- G3c-2 loot ops: the service answers a code and sends its own pushes; InventoryCommands
	-- answers every lootClose with lootClosed.
	lootTake = function(p, bagId, itemId, n)
		return groundBags:takeEntry(p, bagId, itemId, n)
	end,
	lootTakeAll = function(p, bagId)
		return groundBags:takeAll(p, bagId)
	end,
	lootClose = function(p, bagId)
		groundBags:closeViewer(p, bagId)
	end,
	-- S2b-2b equipment ops (Port.equip / Port.unequip).
	equip = function(p, id, slot)
		return SurvivorCorePort.equip(p, id, slot)
	end,
	unequip = function(p, slot)
		return SurvivorCorePort.unequip(p, slot)
	end,
})

-- THROWN SPEARS (docs/RANGED-ANIMATION.md section 13): the inventory half of a throw. Combat validates the request and
-- decides the hit; here the worn spear the held Tool stands for leaves its slot through the ordinary drop, as a
-- "thrown" ground bag at the impact, which takes its weapon record along. No yields. The SpearThrow
-- remote exists only where the bow does (Studio).
do
	local SpearThrow = require(ReplicatedStorage.Eldoria.SpearThrow)
	local installed = SurvivorCorePort.setThrowProvider({
		rules = SpearThrow,
		-- Changes no inventory. Returns { stackId, damage }, or nil and a reason.
		prepare = function(player, itemId, tool)
			local item = ItemData.Get(itemId)
			if not SpearThrow.canThrow(item) then
				return nil, "not_throwable"
			end
			if not SurvivorCorePort.isLoaded(player) then
				return nil, "unavailable"
			end
			-- Leaving a run or travelling: the grant gate closes for exactly these two, like the healing items.
			if SurvivorCorePort.grantsClosed(player) then
				return nil, "away"
			end
			-- Exactly the piece in the hand: a stale Tool, or a spear that lies in the backpack only, throws nothing.
			local piece = nil
			for _, worn in ipairs(SurvivorCorePort.wornPieces(player)) do
				if worn.itemId == itemId and HandTools.matches(tool, worn) then
					piece = worn
				end
			end
			if piece == nil then
				return nil, "not_owned"
			end
			local ok, code = inventoryCommands.canDropWorn(player, piece.instanceId)
			if not ok then
				return nil, code
			end
			-- The record of a swing, remembered the same way for the wear of the hit.
			local record = weaponStore and weaponStore.swing(player, itemId, piece.instanceId)
			local resolved = record and weaponRules.resolve(record, item)
			return {
				stackId = piece.instanceId,
				damage = SpearThrow.damage(if resolved then resolved.damage else item.Damage),
			}
		end,
		-- Without ground below the impact nothing is thrown away: a bag in the air or at the spawn is no landing.
		commit = function(player, stackId, impact, from, victim, flightTime)
			local position, grounded = spillPosition(player, SpearThrow.landingOrigin(from, impact), victim)
			if position == nil or position.usedFallback or not grounded then
				return false
			end
			local ok, _, bagId = inventoryCommands.dropWornAt(player, stackId, position, {
				flightTime = flightTime,
				direction = impact - from,
			})
			if ok and weaponStore then
				groundBags:attachRecord(bagId, function()
					return weaponStore.takeThrown(player)
				end)
			end
			return ok
		end,
	})
	if not installed then
		warn("[Eldoria] spear throw not installed: every throw is refused.")
	end
end

-- OnServerEvent is connected BEFORE the remote is parented, so no command can arrive unhandled.
-- The handler never yields; a throw is caught and reported.
local commandRemote = Instance.new("RemoteEvent")
commandRemote.Name = "InventoryCommand"
commandRemote.OnServerEvent:Connect(function(player, raw)
	local ok, err = pcall(inventoryCommands.handle, player, raw)
	if not ok then
		warn("[Eldoria] inventory command failed: " .. tostring(err))
	end
end)
commandRemote.Parent = ReplicatedStorage
inventoryCommandRemote = commandRemote

-- Weapon condition: server -> owner only, no OnServerEvent. A second remote keeps the InventoryCommand snapshot as is.
do
	local remote = Instance.new("RemoteEvent")
	remote.Name = "WeaponCondition"
	remote.Parent = ReplicatedStorage
	weaponConditionRemote = remote
	for player in pairs(inventories) do -- loaded before the remote existed
		markWeaponConditions(player)
	end
end

-- S2b-2c backstop for the reverse two-handed rule: a client can equip a Backpack Tool itself, so a
-- Tool with an ItemId that enters the character while the rule forbids it is unequipped again.
-- Event-driven (ChildAdded), no polling; the reparent is deferred (never inside ChildAdded).
local weaponGuards = {} -- [player] = RBXScriptConnection on the current character
local weaponNoticeAt = {} -- [player] = next allowed notice time (1 s throttle)
local function dropWeaponGuard(player)
	local conn = weaponGuards[player]
	if conn then
		conn:Disconnect()
		weaponGuards[player] = nil
	end
end
local function guardWeapons(player, character)
	dropWeaponGuard(player)
	weaponGuards[player] = character.ChildAdded:Connect(function(child)
		if not child:IsA("Tool") then
			return
		end
		local itemId = child:GetAttribute("ItemId")
		if type(itemId) ~= "string" then
			return
		end
		-- A Tool that stands for no worn piece (a client cannot make one, a stale one can linger) is not allowed in the
		-- hand either; HandTools.reconcile destroys it with the next sync.
		local worn = HandTools.isWornTool(child, SurvivorCorePort.wornPieces(player))
		if worn and SurvivorCorePort.weaponAllowed(player, itemId) then
			return
		end
		task.defer(function()
			if child.Parent ~= character then
				return
			end
			if
				HandTools.isWornTool(child, SurvivorCorePort.wornPieces(player))
				and SurvivorCorePort.weaponAllowed(player, itemId)
			then
				return
			end
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid:UnequipTools()
			end
			if WorldGrantRules.allowNotify(weaponNoticeAt, player, os.clock(), 1) then
				notify(player, HandTools.guardNotice(worn), "yellow")
			end
		end)
	end)
end

-- #12 slice 1b: the session default inventory waits for EldoriaLoadState "Ready" and is applied only
-- when no inventory was applied yet (LoadReadiness.joinDefaultAction, re-checked at execution time);
-- never when "Failed" (that session keeps no inventory, every mutator refuses).
local JOIN_DEFAULT_INVENTORY = {
	OldSword = 1,
	Wood = 3,
	Herb = 1,
	HealingSalve = 1,
}
if placeBoot.starterKitOnly then
	-- Hub and realm: starter tools only. Extra default items would leave a realm as extracted loot.
	JOIN_DEFAULT_INVENTORY = {}
	for _, itemId in ipairs(Adapter.STARTER_TOOLS) do
		JOIN_DEFAULT_INVENTORY[itemId] = 1
	end
end
local joinDefaultPending = {} -- [player] = cancel of the waiting join default; cleared on leave

local function onPlayerAdded(player)
	player.CharacterRemoving:Connect(function()
		dropWeaponGuard(player)
	end)
	joinDefaultPending[player] = whenLoadAllows(player, function(state)
		return LoadReadiness.joinDefaultAction(
			state,
			loadedInventory[player] == true or inventories[player] ~= nil
		)
	end, function()
		replaceInventory(player, table.clone(JOIN_DEFAULT_INVENTORY))
	end)
	-- L7b-2: death drop hook; also covers a character that already exists.
	local function watchRaceGrip(character)
		RaceToolGrip.watch(character, function()
			return if player.Character == character then handToolDeps.tools(player) else {}
		end)
	end
	player.CharacterAdded:Connect(function(character)
		watchRaceGrip(character)
		-- G3b-2B: forced grid push for the new character, before hookDeath can yield.
		if inventories[player] then
			pushGridSnapshot(player, true)
		end
		-- The worn starter kit comes back first (a respawn can follow a replaced inventory), then the Tools follow the
		-- worn pieces. Only once the kit was granted: before that the starter top-up has not run.
		if starterKitGranted[player.UserId] then
			wearStarterKit(player)
		end
		reconcileHandTools(player) -- the old Tools went with the old Backpack
		guardWeapons(player, character)
		hookDeath(player, character)
	end)
	if player.Character then
		watchRaceGrip(player.Character)
		guardWeapons(player, player.Character)
		task.spawn(hookDeath, player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player)
	inventories[player] = nil
	if expeditionWorld ~= nil then
		expeditionWorld.captureLeave(player) -- still needs the ledger and the worn pieces
	end
	SurvivorCorePort.forget(player)
	healing.leave(player)
	if weaponStore then
		weaponStore.releasePlayer(player)
	end
	cancelWeaponConditionTask(player)
	weaponConditions.release(player)
	inventoryCommands.forget(player)
	lastPushedRev[player] = nil
	chestOpened[player.UserId] = nil
	fullReadyAt[player] = nil
	resourceNodes:forgetPlayer(player)
	dropWeaponGuard(player)
	weaponNoticeAt[player] = nil
	wearNoticeAt[player] = nil
	local cancelJoin = joinDefaultPending[player]
	joinDefaultPending[player] = nil
	if cancelJoin then
		cancelJoin()
	end
	loadedInventory[player] = nil
	if expeditionWorld ~= nil then
		expeditionWorld.onLeave(player)
	end
	groundBags:forgetPlayer(player)
	-- G2b-2b-3a: a queued spill that never found a live character is lost (saves are OFF).
	local droppedSpill = SpillRules.drop(spillQueue, player)
	if SpillRules.total(droppedSpill) > 0 then
		warn(
			"[Eldoria] spill queue for "
				.. player.Name
				.. " dropped on leave: "
				.. SpillRules.total(droppedSpill)
				.. " unit(s) lost (saves are off)"
		)
	end
end)

print("[Eldoria] Server systems online.")
