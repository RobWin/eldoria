--!strict
-- Tests for src/server/SupplyLoot.luau (server-only bandage drops) and its wiring. Subject: { loot, items, read }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local CHESTS = "src/server/EldoriaLootChests.server.luau"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function occurrences(text: string, needle: string): number
	local count, at = 0, 1
	while true do
		local found = string.find(text, needle, at, true)
		if not found then
			return count
		end
		count += 1
		at = found + #needle
	end
end

local cases: { Case } = {
	{
		name = "supplyloot: bandit 20 percent, goblin 10 percent, exclusive upper edge, one Bandage",
		run = function(s)
			check(s.loot.ITEM == "Bandage" and s.items.Bandage ~= nil, "a real item")
			check(s.loot.rollEnemyDrop("Bandit", 0) == "Bandage", "bandit at 0")
			check(s.loot.rollEnemyDrop("Bandit", 0.199) == "Bandage", "bandit under 0.2")
			check(s.loot.rollEnemyDrop("Bandit", 0.2) == nil, "0.2 is exclusive")
			check(s.loot.rollEnemyDrop("Goblin", 0.099) == "Bandage", "goblin under 0.1")
			check(s.loot.rollEnemyDrop("Goblin", 0.1) == nil, "0.1 is exclusive")
			check(s.loot.rollEnemyDrop("Goblin", 0.15) == nil, "goblin does not get the bandit chance")
		end,
	},
	{
		name = "supplyloot: each figure people drops at 10 percent",
		run = function(s)
			for _, template in
				{
					"OrcRaider",
					"DwarfOutlaw",
					"ElfRogue",
					"OrcShaman",
					"ShadowCultist",
					"Necromancer",
					"AxeKnight",
				}
			do
				check(s.loot.DROP_CHANCE[template] == 0.1, "rate of " .. template)
				check(s.loot.rollEnemyDrop(template, 0.099) == "Bandage", template .. " under 0.1")
				check(s.loot.rollEnemyDrop(template, 0.1) == nil, template .. " 0.1 is exclusive")
			end
		end,
	},
	{
		name = "supplyloot: fake rng frequency matches the chance, other templates and bad input give nothing",
		run = function(s)
			local steps = 1000
			local function share(template: string): number
				local hits = 0
				for i = 0, steps - 1 do
					if s.loot.rollEnemyDrop(template, (i + 0.5) / steps) ~= nil then
						hits += 1
					end
				end
				return hits / steps
			end
			check(math.abs(share("Bandit") - 0.2) < 0.001, "bandit share " .. share("Bandit"))
			check(math.abs(share("Goblin") - 0.1) < 0.001, "goblin share " .. share("Goblin"))
			for _, template in { "Skeleton", "Zombie", "SkeletonArcher", "Kobold", "Wolf", "" } :: { any } do
				check(s.loot.rollEnemyDrop(template, 0) == nil, "no drop for " .. tostring(template))
			end
			check(s.loot.rollEnemyDrop(nil, 0) == nil, "no template")
			for _, bad in { 0 / 0, math.huge, -math.huge, "0.01" } :: { any } do
				check(s.loot.rollEnemyDrop("Bandit", bad) == nil, "bad u " .. tostring(bad))
			end
			check(s.loot.rollEnemyDrop("Bandit", nil) == nil, "nil u")
		end,
	},
	{
		name = "supplyloot: validate accepts the real items and reports an unknown id or a broken chance",
		run = function(s)
			local function exists(id: string): boolean
				return s.items[id] ~= nil
			end
			check(#s.loot.validate(exists) == 0, table.concat(s.loot.validate(exists), "; "))
			check(#s.loot.validate(function()
				return false
			end) == 1, "unknown id")
			s.loot.DROP_CHANCE.Bandit = 1.5
			check(#s.loot.validate(exists) == 1, "chance above 1")
		end,
	},
	{
		name = "supplyloot wiring: own pcall after the weapon block, rank-scaled chance, one grant path, hook counted",
		run = function(s)
			local server = s.read(SERVER)
			check(has(server, "local SupplyLoot = require(script.Parent.SupplyLoot)"), "required")
			local weaponAt = string.find(server, 'warn("[Eldoria] enemy weapon loot failed: "', 1, true)
			local supplyAt = string.find(server, "local okSupply, supplyErr = pcall(function()", 1, true)
			local killAt = string.find(server, "TelemetryHub.enemyKilled(killer", 1, true)
			check(weaponAt and supplyAt and killAt and weaponAt < supplyAt and supplyAt < killAt, "order")
			local block = string.sub(server, supplyAt :: number, killAt :: number)
			check(
				has(block, "EnemyRankLoot.scaleChanceRoll(math.random(), lootRank)"),
				"chance scaled by the server rank"
			)
			check(has(block, "SupplyLoot.rollEnemyDrop(config.Template, uSupply)"), "roll")
			check(occurrences(block, "math.random(") == 1, "one random number")
			check(
				occurrences(block, "SurvivorCorePort.addUpTo(killer, supplyId, 1)") == 1,
				"one grant, count 1"
			)
			check(
				has(block, "queueOrSpill(killer, { [supplyId] = supplyRest }, root.Position, model)"),
				"spill"
			)
			-- the refusal path returns before the hook, the sync and the notice: no duplicate on refusal
			local spill = string.find(block, "queueOrSpill(", 1, true) :: number
			local hook =
				string.find(block, 'TelemetryHub.looted(killer, supplyId, "Enemy", 1)', 1, true) :: number
			local ret = string.find(block, "return", spill, true) :: number
			check(hook and ret < hook, "spill returns before the hook")
			check(
				has(block, "syncInventory(killer)") and has(block, 'notify(killer, "Looted 1x "'),
				"sync and notice"
			)
			check(not has(block, "SurvivorCorePort.add("), "no other grant authority")
			check(has(server, "supply drops disabled"), "validated at start")
		end,
	},
	{
		name = "supplyloot: server-only and independent of the rank module",
		run = function(s)
			local source = s.read("src/server/SupplyLoot.luau")
			check(not has(source, "EnemyRank" .. "Loot"), "no rank module text in the module")
			check(not has(source, "require("), "no requires")
			check(not has(source, "game:") and not has(source, "Instance."), "no Roblox APIs")
		end,
	},
	{
		name = "supplyloot: the chest table has a Bandage row of weight 14 (1 to 2) and the group shares",
		run = function(s)
			local chests = s.read(CHESTS)
			check(has(chests, '{ "Bandage", 1, 2, 14 },'), "bandage row")
			check(has(chests, "14 of 166") and has(chests, "8 of 166"), "comments")
			check(not has(chests, "of 156"), "no stale total")
			check(math.abs(14 / 166 - 0.084) < 0.0005 and math.abs(8 / 166 - 0.048) < 0.0005, "shares")
		end,
	},
}

return cases
