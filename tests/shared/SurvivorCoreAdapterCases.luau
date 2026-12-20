--!strict
-- Tests for src/shared/Eldoria/SurvivorCoreAdapter.luau (SurvivorCore Layer 1, pure).
-- Subject: { adapter = SurvivorCoreAdapter, getItem = ItemData.Get, items = ItemData.Items }.
type Case = { name: string, run: (any) -> () }

-- v1 save shapes as written by EldoriaPersistence.collectData.
local fixtures: { [string]: any } = {
	empty = { Inventory = {}, EquippedTools = {} },
	simple = { Inventory = { Wood = 12, Stone = 3, HealingSalve = 2 }, EquippedTools = {} },
	manySlots = {
		Inventory = {
			Wood = 40,
			Stone = 30,
			IronOre = 7,
			Herb = 9,
			WolfPelt = 2,
			GoblinTrinket = 1,
			Elderwood = 3,
			Moonpetal = 4,
			HealingSalve = 5,
		},
		EquippedTools = {},
	},
	duplicateCrafted = { Inventory = { IronSword = 3, WoodenSword = 2 }, EquippedTools = { "IronSword" } },
	starterKit = {
		Inventory = { OldSword = 7, StoneAxe = 6, StonePickaxe = 6, Wood = 3 },
		EquippedTools = { "OldSword", "StoneAxe", "StonePickaxe", "OldSword" },
	},
	unknown = {
		Inventory = {
			Wood = 5,
			NotAnItem = 7,
			Stone = -3,
			Herb = 2.5,
			IronOre = 0 / 0,
			BoneShard = "many",
			[42] = 1,
		},
		EquippedTools = { "OldSword", 99 :: any },
	},
	large = { Inventory = { Wood = 1000000, Stone = 2147483647, BanditCoin = 123456789 }, EquippedTools = {} },
}

local function opts(ctx: any): any
	return { capacity = ctx.adapter.slotCapacity(ctx.items) }
end

local function roundTrip(ctx: any, blob: any): (any, any)
	local snapshot = ctx.adapter.fromV1(blob, ctx.getItem, opts(ctx))
	return ctx.adapter.toV1(snapshot), snapshot
end

local function dump(value: any): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local keys = {}
	for k in pairs(value) do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, k in ipairs(keys) do
		table.insert(parts, tostring(k) .. "=" .. dump(value[k]))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function sortedNames(): { string }
	local names = {}
	for name in pairs(fixtures) do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

local cases: { Case } = {
	{
		name = "SC adapter maps every ItemData item to an unbounded weightless def",
		run = function(ctx)
			local defs, rejected = ctx.adapter.toItemDefs(ctx.items)
			assert(#rejected == 0, "an ItemData id is not registrable in SurvivorCore")
			local n = 0
			for _ in pairs(ctx.items) do
				n += 1
			end
			assert(#defs == n, "def count differs from ItemData")
			for i, def in ipairs(defs) do
				assert(ctx.items[def.id].Name == def.name, "name not taken from ItemData for " .. def.id)
				assert(
					def.stack == ctx.adapter.STACK_LIMIT and def.weight == 0,
					"stack/weight constraint on " .. def.id
				)
				assert(
					def.category == nil and def.onConsume == nil,
					"category/onConsume would auto-pin " .. def.id
				)
				if i > 1 then
					assert(defs[i - 1].id < def.id, "defs not sorted")
				end
			end
			assert(ctx.adapter.slotCapacity(ctx.items) == n, "capacity must be one slot per item")
			assert(ctx.adapter.inventoryConfig(n).BasePocketSlots == n, "config does not set slot capacity")
		end,
	},
	{
		name = "SC adapter round trip conserves every quantity including ledgers",
		run = function(ctx)
			for _, name in ipairs(sortedNames()) do
				local blob = fixtures[name]
				local projection, snapshot = roundTrip(ctx, blob)
				for itemId, count in pairs(blob.Inventory) do
					if type(itemId) == "string" and type(count) == "number" and count == count then
						local total = (projection.Inventory[itemId] or 0)
							+ ctx.adapter.ledgerQuantity(snapshot, itemId)
						assert(
							total == count,
							string.format("%s.%s: %s ~= %s", name, itemId, tostring(total), tostring(count))
						)
					end
				end
				for itemId in pairs(projection.Inventory) do
					assert(blob.Inventory[itemId] ~= nil, name .. ": projection invented " .. itemId)
				end
				assert(#snapshot.overflow == 0, name .. ": configured capacity overflowed")
			end
		end,
	},
	{
		name = "SC adapter round trip is idempotent and does not mutate input",
		run = function(ctx)
			for _, name in ipairs(sortedNames()) do
				local blob = fixtures[name]
				local before = dump(blob)
				local once = roundTrip(ctx, blob)
				local twice = roundTrip(ctx, once)
				assert(dump(once) == dump(twice), name .. ": second round trip changed the projection")
				assert(dump(blob) == before, name .. ": input mutated")
			end
		end,
	},
	{
		name = "SC adapter keeps starter-kit inflation and duplicate crafted tools exactly",
		run = function(ctx)
			local kit = roundTrip(ctx, fixtures.starterKit)
			assert(kit.Inventory.OldSword == 7 and kit.Inventory.StoneAxe == 6, "starter-kit counts changed")
			assert(
				dump(kit.EquippedTools) == dump(fixtures.starterKit.EquippedTools),
				"EquippedTools changed"
			)
			local crafted = roundTrip(ctx, fixtures.duplicateCrafted)
			assert(
				crafted.Inventory.IronSword == 3 and crafted.Inventory.WoodenSword == 2,
				"crafted tools lost"
			)
		end,
	},
	{
		name = "SC adapter quarantines unknown and invalid entries, never drops them",
		run = function(ctx)
			local projection, snapshot = roundTrip(ctx, fixtures.unknown)
			assert(dump(projection.Inventory) == dump({ Wood = 5 }), "only Wood should reach SurvivorCore")
			local reasons: { [string]: boolean } = {}
			for _, entry in ipairs(snapshot.quarantine) do
				reasons[entry.reason .. ":" .. tostring(entry.itemId)] = true
			end
			for _, key in ipairs({
				"unknown-item:NotAnItem",
				"non-positive-count:Stone",
				"non-integer-count:Herb",
				"invalid-count:IronOre",
				"invalid-count:BoneShard",
				"invalid-item-id:42",
				"invalid-equipped-entry:nil",
			}) do
				assert(reasons[key], "missing quarantine entry " .. key)
			end
			local bad = ctx.adapter.fromV1("garbage", ctx.getItem, opts(ctx))
			assert(bad.quarantine[1].reason == "blob-not-a-table" and #bad.slots == 0, "non-table blob")
		end,
	},
	{
		name = "SC default 5-slot capacity WOULD lose items (why capacity is configured)",
		run = function(ctx)
			-- SurvivorCore defaults: 5 pocket slots and stack = Eldoria maxStack (Tools 1).
			local snapshot = ctx.adapter.fromV1(fixtures.manySlots, ctx.getItem, {
				capacity = ctx.adapter.SURVIVORCORE_DEFAULT_SLOTS,
				stackOf = function(_itemId: string, def: any): number
					return def.maxStack
				end,
			})
			assert(#snapshot.slots == 5, "default capacity should fill exactly 5 slots")
			assert(#snapshot.overflow > 0, "expected overflow with the default capacity")
			local projection = ctx.adapter.toV1(snapshot)
			local ok = ctx.adapter.canResumeV1Writes(fixtures.manySlots, projection)
			assert(not ok, "default capacity projection must not allow v1 writes")
			local tools = ctx.adapter.fromV1(fixtures.starterKit, ctx.getItem, {
				capacity = ctx.adapter.SURVIVORCORE_DEFAULT_SLOTS,
				stackOf = function(_itemId: string, def: any): number
					return def.maxStack
				end,
			})
			assert(#tools.overflow > 0, "Tool maxStack 1 with 5 slots should overflow inflated tools")
		end,
	},
	{
		name = "SC canResumeV1Writes passes only lossless projections (fail closed)",
		run = function(ctx)
			local A = ctx.adapter
			for _, name in ipairs({
				"empty",
				"simple",
				"manySlots",
				"duplicateCrafted",
				"starterKit",
				"large",
			}) do
				local projection = roundTrip(ctx, fixtures[name])
				local ok, reasons = A.canResumeV1Writes(fixtures[name], projection)
				assert(ok, name .. ": " .. table.concat(reasons, "; "))
			end
			local projection = roundTrip(ctx, fixtures.unknown)
			assert(
				not A.canResumeV1Writes(fixtures.unknown, projection),
				"quarantined input must block writes"
			)
			local simple = fixtures.simple
			assert(not A.canResumeV1Writes(simple, { Inventory = { Wood = 12, Stone = 3 } }), "missing item")
			assert(
				not A.canResumeV1Writes(
					simple,
					{ Inventory = { Wood = 12, Stone = 3, HealingSalve = 2, Herb = 1 } }
				),
				"invented item"
			)
			assert(
				not A.canResumeV1Writes(simple, { Inventory = { Wood = 11, Stone = 3, HealingSalve = 2 } }),
				"lower count"
			)
			assert(
				not A.canResumeV1Writes(fixtures.starterKit, { Inventory = fixtures.starterKit.Inventory }),
				"dropped EquippedTools"
			)
			assert(not A.canResumeV1Writes(nil, { Inventory = {} }), "nil blob")
			assert(not A.canResumeV1Writes(simple, nil), "nil projection")
			assert(not A.canResumeV1Writes({ Inventory = "x" }, { Inventory = {} }), "non-table inventory")
		end,
	},
	{
		name = "SC adapter overflows counts beyond the stack limit instead of dropping them",
		run = function(ctx)
			local A = ctx.adapter
			local blob = { Inventory = { Wood = A.STACK_LIMIT + 5 } }
			local snapshot = A.fromV1(blob, ctx.getItem, { capacity = 1 })
			assert(snapshot.slots[1].qty == A.STACK_LIMIT, "slot not filled to stack limit")
			assert(
				snapshot.overflow[1].qty == 5 and snapshot.overflow[1].itemId == "Wood",
				"remainder not ledgered"
			)
			assert(not A.canResumeV1Writes(blob, A.toV1(snapshot)), "overflow must block writes")
		end,
	},
	-- ===== Layer 2: combat mapping (pure) =====
	{
		name = "SC weapon mapping makes every ItemData Tool a melee weapon and nothing else",
		run = function(ctx)
			local A = ctx.adapter
			assert((A :: any).combatEnabled == nil, "flag helper combatEnabled must be gone")
			local defs = A.toItemDefs(ctx.items)
			local tools = 0
			for _, def in ipairs(defs) do
				local source = ctx.items[def.id]
				if source.Type == "Tool" then
					tools += 1
					assert(def.weaponKind == "melee", def.id .. " is not melee")
					assert(def.weaponDamage == (source.Damage or A.DEFAULT_TOOL_DAMAGE), def.id .. " damage")
					assert(def.weaponRange == 9 and def.weaponRange == A.MELEE_RANGE, def.id .. " range")
					assert(def.weaponCooldown == 0.6, def.id .. " cooldown")
					assert((def :: any).toolType == nil, def.id .. " must not set toolType (ToolEquip off)")
				else
					assert(
						def.weaponKind == nil and def.weaponDamage == nil,
						def.id .. " must not be a weapon"
					)
				end
				assert(def.category == nil, "category would auto-pin " .. def.id)
			end
			assert(tools >= 6, "expected the Eldoria tools (swords, axe, pickaxe, staff)")
			assert(A.weaponFields({ Type = "Tool" }).weaponDamage == 5, "default tool damage")
			assert(A.weaponFields({ Type = "Tool", Damage = 0 / 0 }).weaponDamage == 5, "NaN damage")
			assert(A.weaponFields({ Type = "Material", Damage = 9 }) == nil, "non-tool")
			assert(A.weaponFields(nil) == nil, "nil def")
		end,
	},
	{
		name = "SC race damage multiplier matches the Eldoria melee rounding",
		run = function(ctx)
			local A = ctx.adapter
			assert(A.scaleDamage(10, nil) == 10, "no multiplier")
			assert(A.scaleDamage(10, 1.0) == 10, "human 1.0")
			assert(A.scaleDamage(10, 1.25) == 13, "orc 1.25 rounds 12.5 up")
			assert(A.scaleDamage(22, 1.25) == 28, "27.5 rounds up")
			assert(A.scaleDamage(7, 1.25) == 9, "8.75 -> 9")
			assert(A.scaleDamage(8, 0.5) == 4, "fraction")
			assert(A.scaleDamage(10, 0) == 0, "zero multiplier")
			assert(A.scaleDamage(10, "x") == 10, "non-number")
			assert(A.scaleDamage(10, -1) == 10, "negative ignored")
			assert(A.scaleDamage(10, 0 / 0) == 10, "NaN ignored")
			assert(A.scaleDamage(10, math.huge) == 10, "inf ignored")
			for _, base in ipairs({ 5, 7, 8, 10, 12, 22, 26 }) do
				for _, mult in ipairs({ 1.0, 1.25, 0.9, 1.1 }) do
					assert(
						A.scaleDamage(base, mult) == math.floor(base * mult + 0.5),
						"differs from Eldoria formula"
					)
				end
			end
		end,
	},
	{
		name = "SC mob attributes are hostile, positive and taken from the enemy archetype",
		run = function(ctx)
			local A = ctx.adapter
			local goblin = {
				Template = "Goblin",
				Name = "Goblin",
				Health = 40,
				Damage = 8,
				WalkSpeed = 12,
				AggroRange = 45,
			}
			local attrs = A.mobAttributes(goblin)
			assert(attrs.MobType == "Goblin" and attrs.Faction == "hostile", "type/faction")
			assert(attrs.Health == 40 and attrs.AttackDamage == 8, "health/damage")
			assert(attrs.WalkSpeed == 12 and attrs.RunSpeed == 12, "speeds")
			assert(attrs.AggroRange == 45 and attrs.LeashRange == 90, "aggro/leash")
			assert(attrs.AttackCooldown == 1.2 and attrs.AttackRange == 5, "attack timing")
			-- Mobs treats 0 / "" as unset (vendor Mobs.luau:49-55): every value must be set and non-zero.
			for _, key in ipairs({
				"MobType",
				"Faction",
				"Health",
				"WalkSpeed",
				"RunSpeed",
				"AttackDamage",
				"AttackCooldown",
				"AttackRange",
				"AggroRange",
				"LeashRange",
				"WanderRadius",
			}) do
				local v = attrs[key]
				assert(v ~= nil and v ~= 0 and v ~= "", "unset Mobs attribute " .. key)
			end
			assert(
				A.mobAttributes({ Name = "X", Health = 1, Damage = 1, WalkSpeed = 1 }).MobType == "X",
				"name fallback"
			)
			assert(
				A.mobAttributes({ Name = "X", Health = 1, Damage = 1, WalkSpeed = 1 }).AggroRange == 40,
				"aggro default"
			)
		end,
	},
}

return cases
