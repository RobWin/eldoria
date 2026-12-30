--!strict
-- Tests for src/server/ArmorLoot.luau (server-only armor drops). Subject: { loot, items, read }.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local ALL = {
	"LeatherCap",
	"IronHelm",
	"LeatherJerkin",
	"PaddedTrousers",
	"TravelBoots",
	"LeatherGloves",
	"CopperRing",
	"WardAmulet",
	"WoodenShield",
}

local cases: { Case } = {
	{
		name = "armorloot: all nine pieces are reachable from chests and each humanoid enemy",
		run = function(s)
			local seen: { [string]: number } = {}
			for i = 0, 299 do
				local id = s.loot.rollChest(i / 300)
				check(id, "chest roll")
				seen[id :: string] = (seen[id :: string] or 0) + 1
				for template in s.loot.DROP_CHANCE do
					check(s.loot.rollEnemyDrop(template, 0, i / 300) == id, "same pick for " .. template)
				end
			end
			for _, id in ALL do
				check(seen[id], "unreachable " .. id)
			end
			for _, rare in { "IronHelm", "CopperRing", "WardAmulet" } do
				check(seen[rare] < seen.LeatherCap, rare .. " is rarer")
			end
			local droppers = 0
			for _, chance in s.loot.DROP_CHANCE do
				check(chance == 0.05, "same chance")
				droppers += 1
			end
			check(droppers == 13, "thirteen humanoid enemies, got " .. droppers)
			check(s.loot.rollChest(1) ~= nil, "upper edge")
		end,
	},
	{
		name = "armorloot: bad u, unknown template and a failed chance give nothing",
		run = function(s)
			for _, bad in { 0 / 0, math.huge, -math.huge, "0.1" } :: { any } do
				check(s.loot.rollChest(bad) == nil, "chest " .. tostring(bad))
				check(s.loot.rollEnemyDrop("Goblin", bad, 0) == nil, "chance " .. tostring(bad))
				check(s.loot.rollEnemyDrop("Goblin", 0, bad) == nil, "pick " .. tostring(bad))
			end
			check(s.loot.rollEnemyDrop("Wolf", 0, 0) == nil, "unknown template")
			check(s.loot.rollEnemyDrop(nil, 0, 0) == nil, "no template")
			check(s.loot.rollEnemyDrop("Goblin", 0.05, 0) == nil, "5 percent is exclusive")
			check(s.loot.rollEnemyDrop("Goblin", 0.049, 0) ~= nil, "under the chance")
		end,
	},
	{
		name = "armorloot: validate accepts the real items and reports missing or non-armor ids",
		run = function(s)
			check(#s.loot.validate(s.items) == 0, table.concat(s.loot.validate(s.items), "; "))
			check(#s.loot.validate({}) == #ALL, "every id unknown")
			check(#s.loot.validate(nil) == #ALL, "no table")
			local wrong = table.clone(s.items)
			wrong.IronHelm = { Type = "Tool" }
			check(#s.loot.validate(wrong) == 1, "non-armor")
		end,
	},
	{
		name = "armorloot wiring: chest group resolved before the bridge; enemies roll with fresh numbers",
		run = function(s)
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			check(string.find(chests, "{ ARMOR_GROUP, 1, 1, 8 }", 1, true), "chest entry")
			check(string.find(chests, "ArmorLoot.rollChest(math.random())", 1, true), "chest roll")
			local server = s.read("src/server/EldoriaServer.server.luau")
			check(
				string.find(
					server,
					"local uArmor = EnemyRankLoot.scaleChanceRoll(math.random(), lootRank)\n"
						.. "\t\t\t\t\tweaponId = ArmorLoot.rollEnemyDrop(config.Template, uArmor, math.random())\n",
					1,
					true
				),
				"enemy roll"
			)
			check(string.find(server, "ArmorLoot.validate(ItemData.Items)", 1, true), "validated")
		end,
	},
}

return cases
