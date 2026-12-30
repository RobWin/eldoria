--!nonstrict
-- Source guards for the Roblox wiring of the gated extraction-run test slice (EXPEDITION-DESIGN
-- section 5a). Static checks on source text only: they pin the structure (flag off creates nothing,
-- the death hook stays the only drain, no persistence calls), they do NOT show runtime behaviour.
-- Studio execution and two-client evidence are still missing.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function count(text: string, needle: string): number
	local _, n = string.gsub(text, needle:gsub("%p", "%%%0"), "")
	return n
end

local cases: { Case } = {
	{
		name = "expedition wiring: the flag is off in the shipped config and start returns before any side effect",
		run = function(s)
			local config = s.read("src/shared/Eldoria/ExpeditionConfig.luau")
			expect(has(config, "ENABLED = false"), "the shipped flag must stay false")
			local world = s.read("src/server/ExpeditionWorld.luau")
			local startAt = string.find(world, "function ExpeditionWorld.start", 1, true)
			local gateAt = string.find(
				world,
				"if not PlaceConfig.runSliceEnabled(deps.role, Config.ENABLED) then\n\t\treturn inertHandle()",
				1,
				true
			)
			local firstEffect = string.find(world, "Instance.new", 1, true)
			expect(startAt ~= nil and gateAt ~= nil and firstEffect ~= nil)
			for _, effect in ipairs({
				"studioAnchors()\n",
				"promptParents()) do",
				":Connect(",
				"RealmEntry.new(",
			}) do
				local at = string.find(world, effect, startAt, true)
				expect(at ~= nil and at > gateAt, effect .. " must come after the flag check")
			end
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(
				has(server, "role = placeBoot.role,"),
				"the role comes from PlaceConfig, never from a client"
			)
			expect(
				gateAt > startAt and gateAt < firstEffect,
				"the flag check must come before any instance is created"
			)
			expect(has(world, "return inertHandle()"))
		end,
	},
	{
		name = "expedition wiring: the Studio prototype and its HUD exit when the gated slice is enabled",
		run = function(s)
			local gate = "ENABLED == true then\n\treturn\nend\n"
			local server = s.read("src/server/EldoriaExpeditionPrototype.server.luau")
			local studio = "if not RunService:IsStudio() then\n\treturn\nend\n"
			local studioAt = string.find(server, studio, 1, true)
			local serverGateAt = string.find(server, gate, 1, true)
			expect(
				studioAt ~= nil and serverGateAt ~= nil and studioAt < serverGateAt,
				"IsStudio stays first"
			)
			local hud = s.read("src/client/EldoriaExpeditionHud.client.luau")
			local hudGateAt = string.find(hud, gate, 1, true)
			expect(hudGateAt ~= nil, "the prototype HUD needs the flag check")
			for _, entry in ipairs({ { server, serverGateAt }, { hud, hudGateAt } }) do
				for _, effect in ipairs({ "Instance.new", ":Connect(", "SetAttribute(", "task." }) do
					local at = string.find(entry[1], effect, 1, true)
					expect(at == nil or at > entry[2], effect .. " must come after the flag check")
				end
				expect(string.find(entry[1], "Instance.new", 1, true) ~= nil)
			end
			-- The slice HUD keeps the opposite check, so exactly one of the two builds its ScreenGui.
			-- Hub and realm never run the prototype (its place gate also precedes every effect).
			for _, text in ipairs({ server, hud }) do
				local placeAt = string.find(text, "boot(game.PlaceId, game.GameId).prototype", 1, true)
				local effectAt = string.find(text, "Instance.new", 1, true)
				expect(placeAt ~= nil and placeAt < effectAt, "the prototype needs the place gate")
			end
			expect(
				has(
					s.read("src/client/EldoriaExpedition.client.luau"),
					"if not PlaceConfig.runSliceEnabled(PlaceConfig.role(game.PlaceId, game.GameId), flag) then\n\treturn"
				)
			)
		end,
	},
	{
		name = "expedition wiring: no persistence, no world edits and no production data in the slice",
		run = function(s)
			for _, path in ipairs({
				"src/server/ExpeditionWorld.luau",
				"src/server/RunController.luau",
				"src/server/ExpeditionStash.luau",
				"src/server/RealmEntry.luau",
				"src/server/RealmRules.luau",
				"src/server/RealmWorld.luau",
				"src/server/RealmLayout.luau",
				"src/server/RealmReturn.luau",
				"src/server/RealmExit.luau",
				"src/server/HubGates.luau",
				"src/shared/Eldoria/PlaceConfig.luau",
			}) do
				local text = s.read(path)
				for _, banned in ipairs({
					"DataStoreService",
					"SetAsync",
					"UpdateAsync",
					"GetAsync",
					"ProfileStore",
					"MessagingService",
					"MarketplaceService",
					"ReplicatedStorage.SurvivorCore",
				}) do
					expect(not has(text, banned), path .. " must not use " .. banned)
				end
			end
			for _, path in ipairs({ "src/server/ExpeditionWorld.luau", "src/server/RealmWorld.luau" }) do
				local world = s.read(path)
				expect(
					not has(world, 'Instance.new("Part")'),
					"the world is authored in Studio, never edited here"
				)
				expect(not has(world, ":Clone()"))
			end
		end,
	},
	{
		name = "expedition wiring: the death hook drains first and only then records the death",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local drainAt = string.find(server, "groundBags:onDeath(player, pos)", 1, true)
			local runAt = string.find(server, "expeditionWorld.markDead", 1, true)
			local teleAt = string.find(server, "TelemetryHub.died(player)", 1, true)
			expect(drainAt ~= nil and runAt ~= nil and teleAt ~= nil)
			expect(drainAt < runAt and runAt < teleAt, "markDead comes after the drain")
			expect(count(server, "expeditionWorld.markDead") == 1)
			expect(
				has(server, "pcall(expeditionWorld.markDead, player)"),
				"a failing run must never break the death hook"
			)
		end,
	},
	{
		name = "expedition wiring: construction, leave and shutdown are connected exactly once",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(count(server, "require(script.Parent.ExpeditionWorld).start(") == 1)
			expect(count(server, "expeditionWorld.onLeave(player)") == 1)
			expect(count(server, "expeditionWorld.shutdown()") == 1)
			expect(
				has(server, "if expeditionWorld.enabled then"),
				"the Destroying connection only exists when enabled"
			)
			expect(count(server, "local expeditionWorld = nil") == 1, "one forward declaration")
			-- The slice's prompts live in its own module: EldoriaServer keeps exactly its two prompts.
			local _, prompts = string.gsub(server, 'Instance%.new%("ProximityPrompt"%)', "")
			expect(prompts == 2, "EldoriaServer keeps its two ProximityPrompts")
			expect(not has(server, "expeditionWorld.markDead(player)"), "markDead only through the pcall")
		end,
	},
	{
		name = "expedition wiring: the kill port throws without a character and kills through Health",
		run = function(s)
			local world = s.read("src/server/ExpeditionWorld.luau")
			expect(
				has(world, 'error("no character to kill")'),
				"a failing kill must throw so the controller retries"
			)
			expect(has(world, "humanoid.Health = 0"), "the timeout uses the one death path")
		end,
	},
	{
		name = "expedition wiring: Tools are destroyed only when no unit is left, a starter tool stays",
		run = function(s)
			local world = s.read("src/server/ExpeditionWorld.luau")
			local leftAt = string.find(world, "local left = deps.projection(player)[itemId]", 1, true)
			local destroyAt = string.find(world, "deps.destroyTools(player, itemId)", 1, true)
			expect(leftAt ~= nil and destroyAt ~= nil and leftAt < destroyAt)
			expect(has(world, "if left == nil or left < 1 then"))
		end,
	},
	{
		name = "expedition wiring: the HUD is read-only and the Port answers worn counts conservatively",
		run = function(s)
			local hud = s.read("src/client/EldoriaExpedition.client.luau")
			local gateAt = string.find(hud, "if not PlaceConfig.runSliceEnabled(", 1, true)
			local guiAt = string.find(hud, "Instance.new", 1, true)
			expect(gateAt ~= nil and guiAt ~= nil and gateAt < guiAt, "flag off: the HUD builds nothing")
			expect(has(hud, "game.GameId), flag) then\n\treturn"), "the flag check returns")
			for _, banned in ipairs({ "FireServer", "InvokeServer", "RemoteEvent", "RemoteFunction" }) do
				expect(not has(hud, banned), "the HUD fires no remote: " .. banned)
			end
			expect(
				has(hud, "ExpeditionState")
					and has(hud, "ExpeditionEndsAt")
					and has(hud, "ExpeditionChannelEndsAt")
			)
			expect(
				not has(hud, "Stash saved") and not has(hud, "Loot saved"),
				"the HUD never calls the stash durable"
			)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local fnAt = string.find(port, "function Port.wornCount(player)", 1, true)
			expect(fnAt ~= nil)
			local body = string.sub(port, fnAt, fnAt + 400)
			expect(has(body, "return 1"), "a raising equipment view counts as worn, never as nothing")
		end,
	},
	{
		name = "place roles: every place-bound boot step is gated by PlaceConfig before its side effects",
		run = function(s)
			local boot = "PlaceConfig"
			local server = s.read("src/server/EldoriaServer.server.luau")
			local enemyGate =
				string.find(server, "if not placeBoot.greenvaleEnemies then\n\t\treturn", 1, true)
			local enemyLoop = string.find(server, "for i, def in ipairs(spawnDefs) do", 1, true)
			expect(enemyGate ~= nil and enemyLoop ~= nil and enemyGate < enemyLoop, "enemy spawner gate")
			local kit = string.find(server, "if placeBoot.starterKitOnly then", 1, true)
			expect(
				kit ~= nil and has(string.sub(server, kit, kit + 300), "Adapter.STARTER_TOOLS"),
				"kit only"
			)

			for path, needle in pairs({
				["src/server/EldoriaSettlement.server.luau"] = ".settlementChest then\n\treturn",
				["src/client/EldoriaSettlement.client.luau"] = ".settlementChest then\n\treturn",
				["src/server/EldoriaLootChests.server.luau"] = 'lootChests == "none" then\n\treturn',
				["src/server/EldoriaPickups.server.luau"] = ".pickups then\n\treturn",
			}) do
				local text = s.read(path)
				local at = string.find(text, needle, 1, true)
				local effect = string.find(text, "Instance.new", 1, true)
				expect(has(text, boot) and at ~= nil and at < effect, path .. " needs the place gate first")
			end
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			local realmAt =
				string.find(chests, "\tplaceRealmChests()\n\tplaceHouseContainers()\n\treturn\n", 1, true)
			local listAt = string.find(chests, "for _, loc in ipairs(LOCATIONS) do", 1, true)
			expect(realmAt ~= nil and listAt ~= nil and realmAt < listAt, "no Greenvale chests in a realm")

			local saves = s.read("src/server/EldoriaPersistence.server.luau")
			expect(has(saves, "if not placeBoot.savedPosition then"), "no Greenvale position elsewhere")
			expect(select(2, string.gsub(saves, "if placeBoot%.savedInventory then", "")) == 2)
		end,
	},
	{
		name = "realm entry wiring: ground height, streaming first, atomic placement, cleanup on leave",
		run = function(s)
			local world = s.read("src/server/RealmWorld.luau")
			expect(has(world, "player:RequestStreamAroundAsync("))
			local placeAt = string.find(world, "function RealmWorld.place(", 1, true)
			local placeEnd = string.find(world, "\nend\n", placeAt, true)
			local place = string.sub(world, placeAt, placeEnd)
			for _, yielding in ipairs({ "task.wait", "WaitForChild", "Async(" }) do
				expect(not has(place, yielding), "place must not yield")
			end
			expect(has(place, "root.Anchored = false"), "a placed character is free to move")
			local expedition = s.read("src/server/ExpeditionWorld.luau")
			expect(
				has(expedition, "unwatch(player)\n\t\t\tcontroller:onLeave(player)"),
				"leave ends the entry"
			)
		end,
	},
	{
		name = "realm entry wiring: placement needs no engine spawn part and no player team",
		run = function(s)
			for _, path in ipairs({
				"src/server/RealmEntry.luau",
				"src/server/RealmWorld.luau",
				"src/server/RealmRules.luau",
				"src/server/GroundProbe.luau",
				"src/server/ExpeditionWorld.luau",
			}) do
				local text = s.read(path)
				for _, banned in ipairs({ "SpawnLocation", ".Team", '"Team"', "TeamColor", "Neutral" }) do
					expect(not has(text, banned), path .. " must not depend on " .. banned)
				end
			end
			local world = s.read("src/server/RealmWorld.luau")
			local at = string.find(world, "function RealmWorld.groundBelow(", 1, true)
			local body = string.sub(world, at, (string.find(world, "\nend\n", at, true)))
			expect(has(body, "GroundProbe.terrainAt(x, z)"), "the height comes from the terrain")
			expect(
				has(s.read("src/server/ExpeditionWorld.luau"), "groundBelow = RealmWorld.groundBelow"),
				"the lift is wired"
			)
		end,
	},
	{
		name = "realm layout wiring: starts and extraction points come from the plan; points are published",
		run = function(s)
			local world = s.read("src/server/ExpeditionWorld.luau")
			local at = string.find(world, "local function realmAnchors()", 1, true)
			local body = string.sub(world, at, (string.find(world, "\nend\n", at, true)))
			expect(has(body, "local plan = RealmLayout.get()"))
			expect(has(body, "RealmLayout.zones(plan, RealmWorld.spawnZones())"), "plan starts, else zones")
			expect(has(body, "RealmWorld.planExtractionPoints(plan.extraction)"))
			expect(has(body, "RealmWorld.freeExtractionPoints()"), "an empty plan keeps the markers")
			local name = 'player:SetAttribute("ExpeditionExtractPoints", '
			expect(count(world, name) == 1)
			expect(has(world, name .. "if info then extractPoints else nil)"), "only while a run is active")
			expect(has(world, "HttpService:JSONEncode(list)"))
			local adapter = s.read("src/server/RealmWorld.luau")
			expect(has(adapter, "holder.Parent = point.host or workspace.Terrain"), "no Part for a prompt")
		end,
	},
	{
		name = "realm chest wiring: camp containers get chests first, then the random sample of the others",
		run = function(s)
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			expect(has(chests, "RealmRules.splitGuarded(containers, RealmLayout.get().camps)"))
			local guardedAt = string.find(chests, "for _, marker in ipairs(guarded) do", 1, true)
			local sampleAt =
				string.find(chests, "RealmRules.sample(others, 2 * RealmRules.CHEST_COUNT", 1, true)
			expect(guardedAt and sampleAt and guardedAt < sampleAt, "guarded first, all of them")
			expect(has(chests, "floorParams.FilterDescendantsInstances = { marker.instance }"))
		end,
	},
	{
		name = "grant gate wiring: every grant path of the Port is closed for a player on the way home",
		run = function(s)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			for name, grant in pairs({
				["Port.add(player, itemId, count)"] = "grants.add(",
				["Port.addBasket(player, basket)"] = "grants.addBasket(",
				["Port.addUpTo(player, itemId, n)"] = "Inventory.addUpTo",
				["Port.craft(player, recipeId)"] = "grants.craft(",
				["Port.harvest(node, player)"] = "Harvesting.tryHarvest",
			}) do
				local at = string.find(port, "function " .. name, 1, true)
				local body = string.sub(port, at, (string.find(port, "\nend\n", at, true)))
				local gate = string.find(body, "if Port.grantsClosed(player) then", 1, true)
				local call = string.find(body, grant, 1, true)
				expect(gate and call and gate < call, name .. " asks the gate first")
			end
			expect(has(port, "return not (ok and open == true)"), "an unanswerable gate is closed")
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(
				has(
					server,
					"setGrantGate(function(p)\n\treturn not expeditionWorld.isLeaving(p) and not (hubTransit and hubTransit.isTravelling(p))\nend)"
				),
				"the gate follows the return"
			)
		end,
	},
	{
		name = "gear wiring: records move with the chest and the extraction, world finds are new, wear is hooked",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			for _, needle in ipairs({
				"SurvivorCorePort.setWeaponRecords(weaponStore)",
				"SurvivorCorePort.onCombatHit(function(ctx)",
				"weaponStore.wearHit(ctx)",
				'if source == "stash" then',
				"return SurvivorCorePort.stashRemove(p, itemId, count) == true",
				"SurvivorCorePort.unstash(p, itemId, count)",
				"return SurvivorCorePort.addUpTo(p, itemId, count)",
				"importWeapons = SurvivorCorePort.importWeapons,",
				"exportWeapons = SurvivorCorePort.exportWeapons,",
				"clearWeapons = SurvivorCorePort.clearWeapons,",
				"order = SurvivorCorePort.addOrder,",
				"SurvivorCorePort.stashGrant(p, itemId, count, function()\n\t\t\treturn SurvivorCorePort.addUpTo(",
				-- K2a plus: a hub player who is travelling takes nothing more either.
				'if placeBoot.role == "hub" then require(script.Parent.TransitWorld).get() else nil',
				"not (hubTransit and hubTransit.isTravelling(p))",
			}) do
				expect(has(server, needle), needle)
			end
			local dropAt =
				string.find(server, "local weaponPlaced = SurvivorCorePort.newFind(killer", 1, true)
			expect(dropAt ~= nil, "an enemy weapon drop is a new find")
			local chest = s.read("src/server/EldoriaSettlement.server.luau")
			for _, needle in ipairs({
				-- ADR 0027 slice 4a: every way in and out of the chest is one ledger batch behind the Port.
				"entries = Port.stashEntries,",
				"deposit = Port.stashDeposit,",
				"import = Port.stashImport,",
				"clear = Port.stashClear,",
				"pay = Port.stashPay,",
				"exportWeapons = Port.exportWeapons,",
				"importWeapons = Port.importWeapons,",
				"clearWeapons = Port.clearWeapons,",
				"order = Port.addOrder,",
				"Port.stashGrant(player, itemId, count, function()",
			}) do
				expect(has(chest, needle), needle)
			end
			expect(
				has(chest, 'pcall(grantBridge.Invoke, grantBridge, player, itemId, count, "stash", change)')
			)
			local world = s.read("src/server/ExpeditionWorld.luau")
			expect(has(world, 'player:GetAttribute("EldoriaStarterKit") == true'), "after the kit")
			expect(has(world, "config.CARRY_GEAR = realm"), "the sandbox keeps the empty start")
			for _, needle in ipairs({
				'return player:GetAttribute("EldoriaStarterKit") == true\n\t\t\t\t\tand controller ~= nil\n\t\t\t\t\tand controller:info(player) ~= nil',
				"local result = start(player)\n\t\t\t\tif returns and result.ok then\n\t\t\t\t\tsupply(player)",
				"supply(player)\n\t\t\t\t\tend)",
				"local function supply(player: any)\n\t\treturns.deliver(player)",
				"local ok = returns.import(player, items, id, extras)",
				"importWeapons = deps.importWeapons,",
				"exportWeapons = deps.exportWeapons,",
				"clearWeapons = deps.clearWeapons,",
				"grant = deps.grant,",
				"order = deps.order,",
			}) do
				expect(has(world, needle), needle)
			end
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			expect(has(port, 'require(root.foundation.Hooks).on("combat:hit", fn)'))
			expect(has(port, "return gate.addOrder(basket)"), "delivery order")
			expect(has(port, "local placed = Port.newFind(player, function()"), "quest rewards are finds")
		end,
	},
	{
		name = "worn equipment wiring: chest, extraction and return use the Port; the forced sync is registered",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local chest = s.read("src/server/EldoriaSettlement.server.luau")
			local world = s.read("src/server/ExpeditionWorld.luau")
			for name, target in pairs({
				worn = "wornItems",
				detachWorn = "detachWorn",
				equipArrived = "equipArrived",
			}) do
				-- The hub puts the pieces into the chest; a realm hands them to the extraction stash.
				local hubTarget = if name == "detachWorn" then "stashWorn" else target
				expect(has(chest, name .. " = Port." .. hubTarget .. ","), "chest " .. name)
				expect(has(server, target .. " = SurvivorCorePort." .. target .. ","), "server " .. target)
				expect(has(world, name .. " = deps." .. target .. ","), "world " .. name)
			end
			expect(has(world, "wornItems = deps.wornItems,"), "the controller sees the pieces")
			expect(has(world, "return if stash then stash:equipped(player) else {}"), "the hint goes home")
			local at = string.find(server, "SurvivorCorePort.setEquipmentMoved(function(p)", 1, true)
			expect(at ~= nil, "registered")
			local body = string.sub(server, at, (string.find(server, "\nend)\n", at, true)))
			expect(has(body, "syncInventory(p, true)"), "forced: the projection is unchanged")
			-- Only the stash grantor and the hub departure take pieces off. Timeout and abort reach it through
			-- RealmReturn with the run id, "Return to hub" with a fresh id. A death alone returns nobody.
			expect(count(world, "deps.detachWorn") == 1, "one user in a realm")
			expect(
				has(world, 'local timedOut = kind == "dead" and data.timedOut\n'),
				"only the run clock returns"
			)
			expect(has(world, 'if returns and (kind == "extracted" or kind == "aborted" or timedOut) then'))
			expect(has(world, 'returns.runEnded(player, if kind == "extracted" then nil else data.runId)'))
			expect(
				has(world, "returns.runEnded(player, if stash then HttpService:GenerateGUID(false) else nil)"),
				"without markers there is no stash and nothing to pack"
			)
			expect(has(world, 'return if stash then stash.grantor(key, payload) else "rejected"'))
			for _, key in ipairs({ "dead_lost", "timeout_lost" }) do
				local pick = 'if wornStays() then "run.' .. key .. '_worn_kept" else "run.' .. key .. '"'
				expect(has(world, pick), "the player is told: " .. key)
			end
			expect(has(world, 'if wornStays() then "run.aborted" else "run.aborted_lost"'), "abort text")
			expect(has(world, "pcall(deps.mode)"), "the text cannot stop the return")
			expect(has(world, "mode = deps.mode,"), "the mode decides")
			expect(
				count(server, "mode = currentMode,") == 2,
				"one mode source for the drain and the way home"
			)
			expect(has(server, "local function currentMode()\n\treturn GameMode.CURRENT\nend"))
			local exit = s.read("src/server/RealmExit.luau")
			expect(has(exit, "ports.goHome(player)\n"), "a request to go home names no run or id")
			local home = s.read("src/server/RealmReturn.luau")
			local travelAt = string.find(home, "if not ports.canTravel(player) then", 1, true)
			local packAt = string.find(home, "packWorn(player, packId)", 1, true)
			local closedAt = string.find(home, "returning[player] = entry\n", 1, true)
			expect(travelAt ~= nil and packAt ~= nil and closedAt ~= nil)
			expect(travelAt < packAt and packAt < closedAt, "after the guards, while grants are still open")
			expect(not has(s.read("src/server/HubGates.luau"), "worn("), "the gate does not ask")
			local transit = s.read("src/server/TransitWorld.luau")
			expect(has(transit, "EquipmentCore.canEquip("), "the slot rule is the one of the equipment core")
		end,
	},
	{
		name = "weapon salt and map scale wiring",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(
				has(server, "rules.newStore(Random.new():NextInteger(1, 2147483647), ItemData.Get, {"),
				"a random server salt: records travel, they are not derived again"
			)
			local map = s.read("src/client/NavigationMapView.luau")
			expect(has(map, 'Instance.new("UIScale")'), "the panel scales")
			expect(has(map, "fit()\n\t\tbackdrop.Visible = true"), "fitted on every opening")
			expect(has(map, "mapImage.AbsoluteSize"), "clicks follow the scale")
		end,
	},
	{
		name = "realm exit wiring: one intent remote, wired before the marker check, only in a realm",
		run = function(s)
			local world = s.read("src/server/ExpeditionWorld.luau")
			expect(count(world, 'Instance.new("RemoteEvent")') == 1, "one remote")
			local gateAt = string.find(world, "return inertHandle()", 1, true)
			local remoteAt = string.find(world, "OnServerEvent:Connect(exit.handle)", 1, true)
			local inertAt = string.find(world, "if found == nil then\n\t\tlocal inert", 1, true)
			expect(gateAt ~= nil and remoteAt ~= nil and inertAt ~= nil)
			expect(gateAt < remoteAt and remoteAt < inertAt, "also in a realm without markers")
			expect(has(world, "local exit: any = nil\n\tif returns then"), "never in the sandbox")
			expect(has(world, 'kind == "aborted" or timedOut) then'), "an abort returns home")
			local homeAt = string.find(world, 'kind == "aborted" or timedOut) then', 1, true)
			local discardAt = string.find(world, "deps.discardCarried(player)", 1, true)
			expect(
				discardAt ~= nil and homeAt < discardAt,
				"packed first; a failing discard cannot stop the return"
			)

			local server = s.read("src/server/EldoriaServer.server.luau")
			local leavingAt = string.find(server, "expeditionWorld.isLeaving(player)", 1, true)
			local bagAt = string.find(server, "groundBags:onDeath(player, pos)", 1, true)
			expect(leavingAt ~= nil and leavingAt < bagAt, "no ground bag on the way home")
			local fnAt = string.find(server, "discardCarried = function(player)", 1, true)
			local body = string.sub(server, fnAt, (string.find(server, "\nend\n", fnAt, true)))
			expect(has(body, "SurvivorCorePort.drainForDeath(player, nil)"), "the starter kit stays")
			expect(not has(body, "groundBags") and not has(body, "queueOrSpill"), "destroyed, no bag")

			local client = s.read("src/client/EldoriaRealmExit.client.luau")
			local roleAt = string.find(client, '~= "realm" then\n\treturn', 1, true)
			local waitAt = string.find(client, 'WaitForChild("RealmExitRequest")', 1, true)
			expect(roleAt ~= nil and waitAt ~= nil and roleAt < waitAt, "nothing outside a realm")
			expect(count(client, "FireServer(") == 2, "two intents")
			expect(has(client, 'FireServer("start")') and has(client, 'FireServer("cancel")'))
			expect(not has(client, "SetAttribute"), "attributes are server state")
		end,
	},
}

return cases
