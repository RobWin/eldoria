--!strict
-- Lune-only cases for TelemetryGameplay and TelemetryHub (issue #19, ADR 0023 amendment 3).
-- Pipeline: gameplay facts -> real TelemetryGameplay + Telemetry + TelemetryEvents + TelemetryAdapter
-- -> recording fake AnalyticsService. Plus static order guards on the EldoriaServer hook sites.
-- The real AnalyticsService is not exercised here.
type Call = { method: string, self: any, args: { any }, n: number }
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function newEnums(): any
	local function item(name: string)
		return { Name = name }
	end
	return {
		AnalyticsEconomyFlowType = { Source = item("Source"), Sink = item("Sink") },
		AnalyticsCustomFieldKeys = {
			CustomField01 = item("CustomField01"),
			CustomField02 = item("CustomField02"),
			CustomField03 = item("CustomField03"),
		},
	}
end

local function setup(s: any): any
	local calls: { Call } = {}
	local failing = { value = false }
	local service = {}
	for _, method in ipairs({
		"LogEconomyEvent",
		"LogFunnelStepEvent",
		"LogOnboardingFunnelStepEvent",
		"LogCustomEvent",
	}) do
		service[method] = function(self: any, ...)
			if failing.value then
				error("service down")
			end
			table.insert(calls, { method = method, self = self, args = { ... }, n = select("#", ...) })
		end
	end
	local clock = { now = 1000 }
	local telemetry = s.Telemetry.new({
		adapter = s.Adapter.fromService(service, newEnums()),
		events = s.Events,
		clock = function()
			return clock.now
		end,
		maxEventsPerMinute = 60,
		maxBatchKeys = 256,
	})
	telemetry.start()
	return {
		service = service,
		calls = calls,
		failing = failing,
		clock = clock,
		telemetry = telemetry,
		gameplay = s.Gameplay.create(telemetry),
	}
end

local player = { UserId = 7 }
local other = { UserId = 8 }

local function find(text: string, needle: string, init: number?): number?
	return (string.find(text, needle, init or 1, true))
end

local function count(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local found = find(text, needle, at)
		if not found then
			return n
		end
		n += 1
		at = found + #needle
	end
end

-- Asserts that every needle occurs in the text, in the given order (positions strictly increase).
local function ordered(text: string, needles: { string }, label: string)
	local at = 0
	for _, needle in ipairs(needles) do
		local found = find(text, needle, at + 1)
		check(found, label .. ": missing or out of order: " .. needle)
		at = found :: number
	end
end

local cases: { Case } = {
	{
		name = "TelemetryGameplay death is a custom PlayerDeath event with value 1 and no fields",
		run = function(s)
			local t = setup(s)
			t.gameplay.died(player)
			eq(#t.calls, 1, "calls")
			local c = t.calls[1]
			eq(c.method, "LogCustomEvent", "method")
			eq(c.self, t.service, "colon call")
			eq(c.n, 4, "argument count")
			eq(c.args[1], player, "player")
			eq(c.args[2], "PlayerDeath", "name")
			eq(c.args[3], 1, "value")
			eq(c.args[4], nil, "no cause or other fields")
		end,
	},
	{
		name = "TelemetryGameplay counters are batched and sent as exact custom events on flush",
		run = function(s)
			local t = setup(s)
			t.gameplay.enemyKilled(player, "Goblin")
			t.gameplay.enemyKilled(player, "Goblin")
			t.gameplay.enemyKilled(player, "Wolf")
			t.gameplay.harvested(player, "Wood", 3)
			t.gameplay.harvested(player, "Wood", 2)
			t.gameplay.crafted(player, "WoodenSword")
			t.gameplay.consumed(player, "Bread")
			eq(#t.calls, 0, "nothing sent before flush")
			t.telemetry.flush()
			local seen: { [string]: any } = {}
			for _, c in ipairs(t.calls) do
				eq(c.method, "LogCustomEvent", "method")
				eq(c.self, t.service, "colon call")
				local fields = c.args[4]
				seen[c.args[2] .. ":" .. fields.CustomField01] = c.args[3]
				eq(fields.CustomField02, nil, "no second field")
			end
			eq(#t.calls, 5, "five batches")
			eq(seen["EnemyKilled:Goblin"], 2, "goblins batched")
			eq(seen["EnemyKilled:Wolf"], 1, "wolf")
			eq(seen["ItemHarvested:Wood"], 5, "harvest value is the granted sum")
			eq(seen["ItemCrafted:WoodenSword"], 1, "craft")
			eq(seen["ItemConsumed:Bread"], 1, "consume")
		end,
	},
	{
		name = "TelemetryGameplay harvest skips non-positive or invalid granted and bad ids",
		run = function(s)
			local t = setup(s)
			t.gameplay.harvested(player, "Wood", 0)
			t.gameplay.harvested(player, "Wood", -1)
			t.gameplay.harvested(player, "Wood", nil)
			t.gameplay.harvested(player, "Wood", 0 / 0)
			t.gameplay.harvested(player, nil, 2)
			t.gameplay.harvested(player, "", 2)
			t.gameplay.enemyKilled(player, nil)
			t.gameplay.crafted(player, 5)
			t.telemetry.flush()
			eq(#t.calls, 0, "nothing sent")
			eq(t.telemetry.stats().rejected, 0, "skipped before reaching telemetry")
		end,
	},
	{
		name = "TelemetryGameplay loot carries item id, source and the placed amount",
		run = function(s)
			local t = setup(s)
			t.gameplay.looted(player, "GoblinTrinket", "Enemy", 2)
			t.gameplay.looted(player, "GoblinTrinket", "Enemy", 1)
			t.gameplay.looted(player, "Wood", "Grant", 4)
			t.gameplay.looted(player, "Wood", "StarterChest", 4)
			t.gameplay.looted(player, "Wood", "Enemy", 0)
			t.gameplay.looted(player, "Wood", "Bogus", 1)
			t.gameplay.looted(player, "Wood", nil, 1)
			t.telemetry.flush()
			eq(#t.calls, 3, "enemy batched, grant, starter chest")
			local bySource: { [string]: any } = {}
			for _, c in ipairs(t.calls) do
				eq(c.args[2], "LootGranted", "name")
				bySource[c.args[4].CustomField02] = c
			end
			eq(bySource.Enemy.args[3], 3, "enemy amounts summed")
			eq(bySource.Enemy.args[4].CustomField01, "GoblinTrinket", "enemy item id")
			eq(bySource.Grant.args[3], 4, "grant amount")
			eq(bySource.StarterChest.args[3], 4, "starter chest amount")
		end,
	},
	{
		name = "TelemetryGameplay join is onboarding step 1 once per player and nothing else",
		run = function(s)
			local t = setup(s)
			t.gameplay.joined(player)
			t.gameplay.joined(player)
			t.gameplay.joined(other)
			eq(#t.calls, 2, "one per player")
			local c = t.calls[1]
			eq(c.method, "LogOnboardingFunnelStepEvent", "method")
			eq(c.self, t.service, "colon call")
			eq(c.args[1], player, "player")
			eq(c.args[2], 1, "step")
			eq(c.args[3], "Player Joined", "step name")
			eq(c.args[4], nil, "no fields")
			eq(t.calls[2].args[1], other, "second player")
			t.telemetry.flush()
			eq(#t.calls, 2, "no economy, run funnel or custom event on join")
		end,
	},
	{
		name = "TelemetryGameplay: the new event names are defined and no economy or GearLost is sent",
		run = function(s)
			local t = setup(s)
			t.gameplay.died(player)
			t.gameplay.enemyKilled(player, "Goblin")
			t.gameplay.harvested(player, "Wood", 1)
			t.gameplay.crafted(player, "R")
			t.gameplay.consumed(player, "Bread")
			t.gameplay.looted(player, "Wood", "Grant", 1)
			t.gameplay.joined(player)
			t.telemetry.flush()
			local stats = t.telemetry.stats()
			eq(stats.rejected, 0, "no name rejected by the definitions")
			eq(stats.failed, 0, "no adapter failure")
			for _, c in ipairs(t.calls) do
				check(
					c.method ~= "LogEconomyEvent" and c.method ~= "LogFunnelStepEvent",
					"no economy or funnel"
				)
				check(c.args[2] ~= "GearLost" and c.args[2] ~= "RunEnded", "no GearLost or run event")
			end
		end,
	},
	{
		name = "TelemetryGameplay pending counters are sent when a player leaves and on shutdown",
		run = function(s)
			local t = setup(s)
			t.gameplay.enemyKilled(player, "Goblin")
			t.gameplay.enemyKilled(other, "Wolf")
			t.telemetry.flushPlayer(player)
			eq(#t.calls, 1, "only the leaving player")
			eq(t.calls[1].args[1], player, "leaving player")
			t.telemetry.shutdown()
			eq(#t.calls, 2, "shutdown flushes the rest")
			eq(t.calls[2].args[1], other, "remaining player")
			t.gameplay.enemyKilled(player, "Goblin")
			t.telemetry.flush()
			eq(#t.calls, 2, "nothing after shutdown")
		end,
	},
	{
		name = "TelemetryGameplay a failing service never propagates and is counted",
		run = function(s)
			local t = setup(s)
			t.failing.value = true
			local ok = pcall(function()
				t.gameplay.died(player)
				t.gameplay.joined(player)
				t.gameplay.enemyKilled(player, "Goblin")
				t.telemetry.flush()
			end)
			eq(ok, true, "no error escaped")
			eq(t.telemetry.stats().failed, 3, "three failed adapter calls")
			eq(#t.calls, 0, "nothing recorded")
		end,
	},
	{
		name = "TelemetryHub is a no-op until installed and after uninstall",
		run = function(s)
			local t = setup(s)
			local hub = s.Hub
			hub.uninstall()
			eq(hub.isInstalled(), false, "not installed")
			local ok = pcall(function()
				hub.joined(player)
				hub.died(player)
				hub.enemyKilled(player, "Goblin")
				hub.harvested(player, "Wood", 1)
				hub.crafted(player, "R")
				hub.consumed(player, "Bread")
				hub.looted(player, "Wood", "Grant", 1)
			end)
			eq(ok, true, "no throw")
			hub.install(t.telemetry)
			eq(hub.isInstalled(), true, "installed")
			hub.died(player)
			hub.joined(player)
			hub.looted(player, "Wood", "Grant", 2)
			hub.enemyKilled(player, "Goblin")
			t.telemetry.flush()
			eq(#t.calls, 4, "death, join, loot and kill reach the service")
			hub.uninstall()
			hub.died(player)
			eq(#t.calls, 4, "uninstalled again: nothing")
		end,
	},
	{
		name = "TelemetryHub never throws even when the installed telemetry throws or is malformed",
		run = function(s)
			local hub = s.Hub
			local boom = function()
				error("telemetry exploded")
			end
			hub.install({ custom = boom, counter = boom, onboarding = boom })
			local ok = pcall(function()
				hub.joined(player)
				hub.died(player)
				hub.enemyKilled(player, "Goblin")
				hub.harvested(player, "Wood", 1)
				hub.crafted(player, "R")
				hub.consumed(player, "Bread")
				hub.looted(player, "Wood", "Grant", 1)
			end)
			eq(ok, true, "no throw")
			hub.install({} :: any)
			eq((pcall(function()
				hub.died(player)
				hub.looted(player, "Wood", "Grant", 1)
			end)), true, "malformed telemetry")
			hub.uninstall()
		end,
	},
	{
		name = "TelemetryStudioLog prints one line per event that reaches the adapter, before the service call",
		run = function(s)
			local t = setup(s)
			local lines: { string } = {}
			local seen: { number } = {}
			local adapter = s.StudioLog.wrap(
				s.Adapter.fromService(t.service, newEnums()),
				function(line: string)
					table.insert(lines, line)
					table.insert(seen, #t.calls)
				end
			)
			local telemetry = s.Telemetry.new({
				adapter = adapter,
				events = s.Events,
				clock = function()
					return t.clock.now
				end,
				maxEventsPerMinute = 60,
				maxBatchKeys = 256,
			})
			telemetry.start()
			local gameplay = s.Gameplay.create(telemetry)
			gameplay.died(player)
			gameplay.joined(player)
			gameplay.enemyKilled(player, "Goblin")
			gameplay.looted(player, "Wood", "Grant", 4)
			eq(#lines, 2, "custom and onboarding print immediately; counters wait for flush")
			eq(
				lines[1],
				"[Telemetry] (Studio, not recorded in dashboard) custom PlayerDeath value=1",
				"death line"
			)
			eq(
				lines[2],
				"[Telemetry] (Studio, not recorded in dashboard) onboarding step=1 stepName=Player Joined",
				"join line"
			)
			eq(seen[1], 0, "printed before the death event reached the service")
			telemetry.flush()
			eq(#lines, 4, "flush prints the two counters")
			eq(
				lines[3],
				"[Telemetry] (Studio, not recorded in dashboard) custom EnemyKilled value=1 CustomField01=Goblin",
				"counter line"
			)
			eq(#t.calls, 4, "all four reached the service")
			gameplay.died(player)
			gameplay.died(other)
			-- rejected events print nothing
			local before = #lines
			telemetry.custom(player, { name = "NotRegistered", value = 1 })
			eq(#lines, before, "rejected event prints nothing")
		end,
	},
	{
		name = "TelemetryStudioLog survives a failing log, rethrows service errors and keeps nil argument positions",
		run = function(s)
			local t = setup(s)
			local broken = s.StudioLog.wrap(s.Adapter.fromService(t.service, newEnums()), function(_: string)
				error("print broke")
			end)
			broken.LogCustomEvent(player, "PlayerDeath", 1, nil)
			eq(#t.calls, 1, "forwarded although the log function threw")
			eq(t.calls[1].n, 4, "service argument count (player, name, value, fields=nil)")
			broken.LogOnboardingFunnelStepEvent(player, 1, nil, nil)
			eq(t.calls[2].n, 4, "nil stepName and fields keep their positions")
			eq(t.calls[2].args[3], nil, "stepName nil")
			broken.LogEconomyEvent(player, "Source", "Gold", 5, 5, "Loot", nil, { CustomField01 = "x" })
			eq(t.calls[3].n, 8, "economy args keep itemSku nil")
			eq(t.calls[3].args[7], nil, "itemSku nil")
			eq(t.calls[3].args[8].CustomField01, "x", "fields after nil sku")
			local lines: { string } = {}
			local logged = s.StudioLog.wrap(
				s.Adapter.fromService(t.service, newEnums()),
				function(line: string)
					table.insert(lines, line)
				end
			)
			t.failing.value = true
			local ok, err = pcall(logged.LogCustomEvent, player, "PlayerDeath", 1, nil)
			eq(ok, false, "service error is rethrown")
			check(find(tostring(err), "service down"), "original error kept")
			check(find(lines[1], "custom PlayerDeath value=1"), "event line printed first")
			check(find(lines[2], "FAILED") and find(lines[2], "service down"), "failure line printed")
			local ok2 = pcall(logged.LogCustomEvent, player, "PlayerDeath", 1, { Bogus = "x" })
			eq(ok2, false, "adapter field error also rethrown")
		end,
	},
	{
		name = "TelemetryStudioLog failures still count as failed in Telemetry stats",
		run = function(s)
			local t = setup(s)
			local logged = s.StudioLog.wrap(
				s.Adapter.fromService(t.service, newEnums()),
				function(_: string) end
			)
			local telemetry = s.Telemetry.new({
				adapter = logged,
				events = s.Events,
				clock = function()
					return t.clock.now
				end,
				maxEventsPerMinute = 60,
				maxBatchKeys = 256,
			})
			telemetry.start()
			t.failing.value = true
			eq((pcall(function()
				s.Gameplay.create(telemetry).died(player)
			end)), true, "gameplay never throws")
			eq(telemetry.stats().failed, 1, "counted as failed")
			eq(telemetry.stats().sent, 0, "not counted as sent")
		end,
	},
	{
		name = "EldoriaServer hook guards: each hook appears once and AFTER its committing call",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			eq(
				count(server, "local TelemetryHub = require(script.Parent.TelemetryHub)"),
				1,
				"hub required once"
			)
			for _, hook in ipairs({
				"TelemetryHub.harvested(player, itemType, granted)",
				"TelemetryHub.crafted(player, recipeId)",
				'TelemetryHub.looted(killer, lootId, "Enemy", placed)',
				'TelemetryHub.looted(killer, weaponId, "Enemy", 1)',
				'TelemetryHub.looted(killer, supplyId, "Enemy", 1)',
				"TelemetryHub.enemyKilled(killer, config.Template or config.Name)",
				'TelemetryHub.looted(player, itemId, "Grant", count)',
				'TelemetryHub.looted(player, basketItemId, "StarterChest", basketCount)',
				"TelemetryHub.died(player)",
			}) do
				eq(count(server, hook), 1, "hook once: " .. hook)
			end
			-- Food at once, a healing item when its use completes, a repair kit after the repair.
			eq(count(server, "TelemetryHub.consumed(player, itemId)"), 3, "consumed hooks")
			eq(count(server, "TelemetryHub."), 12, "no other hub use (twelve hooks)")
			-- The harvest handler lives in ResourceNodeService; the server only injects the hook.
			ordered(s.read("src/server/ResourceNodeService.luau"), {
				"local hit, granted, code = deps.harvest(node, player)",
				"if not hit then",
				"deps.harvested(player, itemType, granted)",
				"deps.notify(player,",
			}, "harvest")
			ordered(server, {
				"local ok, reason, level = SurvivorCorePort.craft(player, recipeId)",
				"if not ok then",
				"TelemetryHub.crafted(player, recipeId)",
			}, "craft")
			ordered(server, {
				"if removeItem(player, itemId, 1) then",
				"SurvivorCorePort.itemUsed(player, itemId)",
				"TelemetryHub.consumed(player, itemId)",
				"humanoid.Health = math.min(",
			}, "consume")
			ordered(server, {
				"local okLoot, lootErr = pcall(function()",
				"queueOrSpill(killer, { [lootId] = rest }, origin, model)",
				"if placed > 0 then",
				'TelemetryHub.looted(killer, lootId, "Enemy", placed)',
				"if not okLoot then",
				"TelemetryHub.enemyKilled(killer, config.Template or config.Name)",
				'model:SetAttribute("Dead", true)',
			}, "enemy kill and loot")
			ordered(server, {
				"if not okLoot then",
				"SurvivorCorePort.addUpTo(killer, weaponId, 1)",
				"if weaponRest > 0 then",
				'TelemetryHub.looted(killer, weaponId, "Enemy", 1)',
				"if not okWeapon then",
				"TelemetryHub.enemyKilled(killer, config.Template or config.Name)",
			}, "enemy weapon drop")
			ordered(server, {
				"ok, code = SurvivorCorePort.newFind(player, function()",
				"if ok then",
				'TelemetryHub.looted(player, itemId, "Grant", count)',
				"return ok, code",
			}, "grant bridge")
			ordered(server, {
				"local ok, code = addBasket(player, basket)",
				"if not ok then",
				'TelemetryHub.looted(player, basketItemId, "StarterChest", basketCount)',
				"chestOpened[player.UserId] = true",
			}, "starter chest")
			ordered(server, {
				"groundBags:onDeath(player, pos)",
				"if not okHook then",
				"TelemetryHub.died(player)",
			}, "death")
		end,
	},
	{
		name = "Telemetry composition root guards: hub lifecycle, join for present players, time clock, Studio adapter log",
		run = function(s)
			local root = s.read("src/server/EldoriaTelemetry.server.luau")
			check(find(root, "clock = time,"), "uses time() as the clock")
			check(not find(root, "os.clock"), "no os.clock")
			check(find(root, "RunService:IsStudio()"), "Studio check")
			check(find(root, "TelemetryStudioLog.wrap(adapter, print)"), "Studio log wrapper at the adapter")
			check(not find(root, "withLog"), "only one logger")
			check(find(root, "Players.PlayerAdded:Connect("), "PlayerAdded join")
			check(find(root, "Players:GetPlayers()"), "already present players")
			ordered(
				root,
				{ "TelemetryRoot.start(", "TelemetryHub.install(" },
				"install after the lifecycle starts"
			)
			ordered(
				root,
				{ "game:BindToClose(function()", "TelemetryHub.uninstall()", "fn()" },
				"uninstall on close"
			)
			check(count(root, "TelemetryHub.joined(player)") == 2, "join logged in both paths")
		end,
	},
}

return cases
