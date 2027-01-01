--!strict
-- Tests for src/shared/Eldoria/CharacterStats.luau. Subject: { stats, core, adapter, items }.
type Case = { name: string, run: (any) -> () }

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local function worn(slot: string, itemId: string): any
	return { slot = slot, instanceId = slot .. "-id", itemId = itemId }
end

local function context(s: any, over: any): any
	local ctx: any = {
		core = s.core,
		adapter = s.adapter,
		defs = s.items,
		equipment = {},
		heldItemId = nil,
		heldInstanceId = nil,
		condition = nil,
		damageMult = 1.25,
		maxHealth = 100,
		walkSpeedMult = 1.25,
	}
	for key, value in over or {} do
		ctx[key] = value
	end
	return ctx
end

local cases: { Case } = {
	{
		name = "character stats: pilot shows unknown rolled attack until its exact instance arrives",
		run = function(s)
			local records: any = { old = { damage = 9 } }
			local ctx = context(s, {
				heldItemId = "OldSword",
				heldInstanceId = "old",
				damageMult = 1,
				condition = function(id: string): any
					return records[id]
				end,
				requiresCondition = function(): boolean
					return true
				end,
			})
			eq(s.stats.compute(ctx).attack, 9, "current held calculation")
			eq(
				s.stats.compare(ctx, "OldSword", "candidate", "weapon1"),
				nil,
				"do not substitute the catalog roll"
			)
			records.candidate = { damage = 22 }
			eq(s.stats.compare(ctx, "OldSword", "candidate", "weapon1").attack, 13, "exact owned candidate")
			eq(s.stats.compute(ctx).attack, 9, "preview has no changing effect")
			ctx.heldInstanceId = "candidate"
			eq(s.stats.compute(ctx).attack, 22, "after actual hold changes")
		end,
	},
	{
		name = "character stats: parity with EquipmentCore and scaleDamage",
		run = function(s)
			local equipment = { worn("head", "IronHelm"), worn("chest", "LeatherJerkin") }
			local stats = s.stats.compute(context(s, { equipment = equipment, heldItemId = "OldSword" }))
			local armor = s.items.IronHelm.armor + s.items.LeatherJerkin.armor
			eq(stats.defense, armor, "defense")
			eq(stats.reduction, 1 - s.core.mitigate(100, armor) / 100, "reduction")
			eq(stats.attack, s.adapter.scaleDamage(s.items.OldSword.Damage, 1.25), "attack")
			eq(stats.health, 100, "health")
			eq(stats.stamina, s.adapter.ENERGY_MAX, "stamina")
			eq(stats.speed, 20, "speed")
		end,
	},
	{
		name = "character stats: the held record's damage wins; missing condition data uses the definition",
		run = function(s)
			local held: any = { heldItemId = "OldSword", heldInstanceId = "g2", damageMult = 1 }
			local entries: any = { g1 = { damage = 31 }, g2 = { damage = 9 } }
			held.condition = function(id: string): any
				return entries[id]
			end
			eq(s.stats.compute(context(s, held)).attack, 9, "the worn piece, not the best one")
			eq(s.stats.compare(context(s, held), "OldSword", "g1").attack, 22, "the selected stack")
			eq(
				s.stats.compare(context(s, held), "OldSword", "g3").attack,
				s.items.OldSword.Damage - 9,
				"a stack without a record"
			)
			entries.g2 = nil
			eq(s.stats.compute(context(s, held)).attack, s.items.OldSword.Damage, "no entry")
		end,
	},
	{
		name = "character stats: empty slot, swap, weapon delta",
		run = function(s)
			local bare = context(s, { damageMult = 1 })
			eq(s.stats.compute(bare).attack, nil, "no weapon")
			eq(s.stats.compute(bare).defense, 0, "nothing worn")
			eq(s.stats.compare(bare, "LeatherCap").defense, s.items.LeatherCap.armor, "into an empty slot")
			eq(s.stats.compare(bare, "OldSword").attack, s.items.OldSword.Damage, "first weapon")
			local capped = context(s, { equipment = { worn("head", "LeatherCap") }, damageMult = 1 })
			eq(
				s.stats.compare(capped, "IronHelm").defense,
				s.items.IronHelm.armor - s.items.LeatherCap.armor,
				"swap"
			)
			local armed = context(s, { heldItemId = "OldSword", damageMult = 1 })
			eq(
				s.stats.compare(armed, "StoneAxe").attack,
				s.items.StoneAxe.Damage - s.items.OldSword.Damage,
				"weapon swap"
			)
			eq(s.stats.compare(armed, "Wood"), nil, "material")
			eq(s.stats.compare(armed, "NoSuchItem"), nil, "unknown")
			eq(s.stats.compare(armed, nil), nil, "nothing selected")
		end,
	},
	{
		name = "character stats: a two-handed refusal gives no delta",
		run = function(s)
			local twoHanded = nil
			for id, def in s.items do
				if def.Type == "Tool" and def.twoHanded then
					twoHanded = id
					break
				end
			end
			assert(twoHanded, "a two-handed tool exists")
			local shield = context(s, { equipment = { worn("offhand", "WoodenShield") } })
			eq(s.stats.compare(shield, twoHanded), nil, "weapon under a shield")
			eq(s.stats.compare(context(s, { heldItemId = twoHanded }), "WoodenShield"), nil, "shield")
		end,
	},
}

return cases
