--!strict
-- Tests for src/shared/Eldoria/SurvivorCoreAdapter.luau (SurvivorCore Layer 1, pure).
-- Subject: { adapter = SurvivorCoreAdapter, getItem = ItemData.Get, items = ItemData.Items, recipes = ItemData.Recipes }.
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

-- Marks an absent field in lists of bad values.
local NONE = "<absent>"

local function findDef(defs: any, id: string): any
	for _, def in ipairs(defs) do
		if def.id == id then
			return def
		end
	end
	error("no registry def for " .. id, 2)
end

-- Fresh minimal item table: a valid bow with its ammo, a melee Tool and a material.
local function bowItems(): any
	return {
		Bow = {
			Name = "Bow",
			Type = "Tool",
			weaponType = "bow",
			Damage = 10,
			weaponDrawTime = 1,
			weaponProjectileSpeed = 180,
			weaponMaxRange = 100,
			weaponCooldown = 0.5,
			weaponAmmo = "Dart",
		},
		Dart = { Name = "Dart", Type = "Ammo", ammoDamage = 1, ammoDrop = 1 },
		Sword = { Name = "Sword", Type = "Tool", weaponType = "sword", Damage = 12 },
		Wood = { Name = "Wood", Type = "Material" },
	}
end

-- Exactly the ids in `want` (id -> reason) are rejected and unregistered; everything else is registered
-- and the only weapon left besides a valid bow is the untouched melee Sword.
local function expectRejected(A: any, items: any, want: { [string]: string }, label: string)
	local defs, rejected = A.toItemDefs(items)
	local n = 0
	for _ in pairs(want) do
		n += 1
	end
	assert(#rejected == n, label .. ": rejected " .. #rejected .. ", expected " .. n)
	for _, entry in ipairs(rejected) do
		assert(
			want[entry.itemId] == entry.reason,
			label .. ": " .. tostring(entry.itemId) .. " " .. entry.reason
		)
	end
	assert(#defs == 4 - n, label .. ": registered " .. #defs)
	for _, def in ipairs(defs) do
		assert(want[def.id] == nil, label .. ": rejected def registered " .. def.id)
		assert(def.weaponKind ~= "melee" or def.id == "Sword", label .. ": melee fallback " .. def.id)
	end
	local sword = findDef(defs, "Sword")
	assert(
		sword.weaponKind == "melee"
			and sword.weaponDamage == 12
			and sword.weaponRange == 9
			and sword.weaponCooldown == 0.6,
		label .. ": melee unchanged"
	)
end

local cases: { Case } = {
	{
		name = "SC adapter turns the nine ItemData recipes into strict hand-station recipe defs",
		run = function(ctx)
			local A = ctx.adapter
			local snapshot = {}
			for id, recipe in pairs(ctx.recipes) do
				local copy = table.clone(recipe.Ingredients)
				snapshot[id] = copy
			end
			local defs, rejected = A.toRecipeDefs(ctx.recipes, ctx.items)
			assert(#rejected == 0, "an ItemData recipe was rejected")
			assert(#defs == 14, "expected 14 recipe defs, got " .. #defs)
			local itemDefs = A.toItemDefs(ctx.items)
			local known: { [string]: boolean } = {}
			for _, d in ipairs(itemDefs) do
				known[d.id] = true
			end
			local seen: { [string]: boolean } = {}
			local last = ""
			for _, def in ipairs(defs) do
				assert(ctx.recipes[def.id] ~= nil, "def id is not an ItemData.Recipes key: " .. def.id)
				seen[def.id] = true
				assert(def.id > last, "defs are not sorted by id")
				last = def.id
				assert(def.station == "hand", "station must be hand")
				assert(def.output.item == def.id and def.output.count == 1, "output must be the product x1")
				assert(known[def.output.item], "output item not registrable")
				assert(#def.ingredients > 0, "no ingredients")
				local lastIng = ""
				for _, ing in ipairs(def.ingredients) do
					assert(known[ing.item], "ingredient not registrable: " .. ing.item)
					assert(ing.item > lastIng, "ingredients not sorted by item")
					lastIng = ing.item
					assert(ing.count == ctx.recipes[def.id].Ingredients[ing.item], "count differs")
				end
			end
			for id in pairs(ctx.recipes) do
				assert(seen[id], "recipe missing from defs: " .. id)
			end
			-- Deterministic and non-mutating.
			local again = A.toRecipeDefs(ctx.recipes, ctx.items)
			for i, def in ipairs(defs) do
				assert(
					again[i].id == def.id and #again[i].ingredients == #def.ingredients,
					"not deterministic"
				)
			end
			for id, ings in pairs(snapshot) do
				for ing, n in pairs(ings) do
					assert(ctx.recipes[id].Ingredients[ing] == n, "input mutated")
				end
				for ing in pairs(ctx.recipes[id].Ingredients) do
					assert(ings[ing] ~= nil, "input mutated (added)")
				end
			end
		end,
	},
	{
		name = "SC adapter rejects every malformed recipe instead of registering a cheaper one",
		run = function(ctx)
			local A = ctx.adapter
			local items = { Wood = { Name = "Wood" }, Plank = { Name = "Plank" } }
			local bad: { [string]: any } = {
				NotTable = 5,
				NoIngredients = {},
				IngredientsNotTable = { Ingredients = "Wood" },
				Empty = { Ingredients = {} },
				UnknownIng = { Ingredients = { Ghost = 1 } },
				BadIdIng = { Ingredients = { ["bad!"] = 1 } },
				Fraction = { Ingredients = { Wood = 1.5 } },
				LevelOne = { workbenchLevel = 1, Ingredients = { Wood = 1 } },
				LevelFour = { workbenchLevel = 4, Ingredients = { Wood = 1 } },
				LevelText = { workbenchLevel = "2", Ingredients = { Wood = 1 } },
				Zero = { Ingredients = { Wood = 0 } },
				Negative = { Ingredients = { Wood = -2 } },
				NaN = { Ingredients = { Wood = 0 / 0 } },
				Inf = { Ingredients = { Wood = math.huge } },
				Str = { Ingredients = { Wood = "3" } },
				Plank = { Ingredients = { Wood = 2 } }, -- valid control
				UnknownProduct = { Ingredients = { Wood = 1 } },
				["bad id!"] = { Ingredients = { Wood = 1 } },
			}
			items.NotTable = {}
			items.NoIngredients = {}
			items.IngredientsNotTable = {}
			items.Empty = {}
			items.UnknownIng = {}
			items.BadIdIng = {}
			items.Fraction = {}
			items.Zero = {}
			items.Negative = {}
			items.NaN = {}
			items.Inf = {}
			items.Str = {}
			items.LevelOne = {}
			items.LevelFour = {}
			items.LevelText = {}
			local defs, rejected = A.toRecipeDefs(bad, items)
			assert(#defs == 1 and defs[1].id == "Plank", "only the valid control may be registered")
			assert(#rejected == 17, "expected 17 rejections, got " .. #rejected)
			local reasons: { [string]: string } = {}
			for _, r in ipairs(rejected) do
				reasons[r.itemId or ""] = r.reason
			end
			assert(reasons.NotTable == "recipe-not-a-table", "non-table recipe")
			assert(reasons.Empty == "empty-ingredients", "empty ingredients")
			assert(reasons.UnknownProduct == "unknown-product", "unregistrable product")
			assert(reasons.UnknownIng == "unknown-ingredient", "unknown ingredient")
			assert(reasons.Fraction == "invalid-ingredient-count", "non-integer count")
			assert(reasons.Zero == "invalid-ingredient-count", "zero count")
			for _, id in ipairs({ "LevelOne", "LevelFour", "LevelText" }) do
				assert(reasons[id] == "invalid-workbench-level", id .. ": " .. tostring(reasons[id]))
			end
			assert(reasons["bad id!"] == "invalid-product-id", "invalid product id")
		end,
	},
	{
		name = "SC adapter workbench gate: exactly the new recipes need a level, an unknown level never reaches it",
		run = function(ctx)
			local levels: { [string]: number } =
				{ LeatherCap = 2, LeatherJerkin = 2, IronHelm = 2, CopperRing = 3, WardAmulet = 3 }
			local allows = ctx.adapter.workbenchAllows
			for id, recipe in pairs(ctx.recipes) do
				local needed = levels[id]
				assert(recipe.workbenchLevel == needed, "level of " .. id)
				assert(allows(recipe, nil) == (needed == nil), "unknown level: " .. id)
				if needed then
					assert(not allows(recipe, needed - 1), "too low: " .. id)
					assert(allows(recipe, needed) and allows(recipe, 3), "reached: " .. id)
					for _, bad in ipairs({ "3", true, 0 / 0, {} } :: { any }) do
						assert(not allows(recipe, bad), "no level: " .. id)
					end
					levels[id] = nil
				end
			end
			assert(next(levels) == nil, "a gated recipe is missing")
		end,
	},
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
		name = "SC weapon mapping makes every non-ranged ItemData Tool a melee weapon and nothing else",
		run = function(ctx)
			local A = ctx.adapter
			assert((A :: any).combatEnabled == nil, "flag helper combatEnabled must be gone")
			local defs = A.toItemDefs(ctx.items)
			local tools = 0
			for _, def in ipairs(defs) do
				local source = ctx.items[def.id]
				if source.weaponType == "bow" or source.weaponType == "crossbow" then
					assert(def.weaponKind == "bow" and def.weaponRange == nil, def.id .. " is not a bow")
				elseif source.Type == "Tool" then
					tools += 1
					assert(def.weaponKind == "melee", def.id .. " is not melee")
					assert(def.weaponDamage == (source.Damage or A.DEFAULT_TOOL_DAMAGE), def.id .. " damage")
					if source.weaponId == nil then -- hand-made tools have no own values and keep the defaults
						assert(
							source.weaponRange == nil and source.weaponCooldown == nil,
							def.id .. " source"
						)
						assert(def.weaponRange == 9 and def.weaponRange == A.MELEE_RANGE, def.id .. " range")
						assert(def.weaponCooldown == 0.6, def.id .. " cooldown")
					else
						assert(def.weaponRange == source.weaponRange, def.id .. " own range")
						assert(def.weaponCooldown == source.weaponCooldown, def.id .. " own cooldown")
					end
					assert(
						def.weaponDrawTime == nil and def.weaponMaxRange == nil and def.weaponAmmo == nil,
						def.id .. " melee def carries bow fields"
					)
				else
					assert(
						def.weaponKind == nil and def.weaponDamage == nil,
						def.id .. " must not be a weapon"
					)
				end
				assert((def :: any).toolType == nil, def.id .. " must not set toolType (ToolEquip off)")
				assert(def.category == nil, "category would auto-pin " .. def.id)
			end
			assert(tools >= 6, "expected the Eldoria tools (swords, axe, pickaxe, staff)")
			assert(A.weaponFields({ Type = "Tool" }).weaponDamage == 5, "default tool damage")
			assert(A.weaponFields({ Type = "Tool", Damage = 0 / 0 }).weaponDamage == 5, "NaN damage")
			for _, bad in ipairs({ 0 / 0, math.huge, 0, -1, "9" } :: { any }) do
				local fields = A.weaponFields({ Type = "Tool", weaponRange = bad, weaponCooldown = bad })
				assert(fields.weaponRange == 9 and fields.weaponCooldown == 0.6, "junk keeps the defaults")
			end
			assert(A.weaponFields({ Type = "Material", Damage = 9 }) == nil, "non-tool")
			assert(A.weaponFields(nil) == nil, "nil def")
		end,
	},
	{
		name = "SC bow mapping registers the Shortbow and Arrow with the exact vendor fields",
		run = function(ctx)
			local A = ctx.adapter
			local defs, rejected = A.toItemDefs(ctx.items)
			assert(#rejected == 0, "nothing rejected")
			local bow = findDef(defs, "Shortbow")
			assert(bow.weaponKind == "bow" and bow.weaponDamage == 10, "kind and damage")
			assert(bow.weaponDrawTime == 1 and bow.weaponCooldown == 0.35, "draw time and cooldown")
			assert(bow.weaponProjectileSpeed == 180 and bow.weaponMaxRange == 300, "speed and range")
			assert(bow.weaponAmmo == "Arrow" and bow.weaponRange == nil, "ammo id, no melee range")
			local arrow = findDef(defs, "Arrow")
			assert(arrow.ammoDamage == 1 and arrow.ammoDrop == 1, "ammo damage and drop")
			assert(arrow.ammoSpeed == nil and arrow.ammoRange == nil, "absent speed and range stay absent")
			assert(arrow.weaponKind == nil and arrow.eldoriaType == "Ammo", "ammo is no weapon")
			-- Ammo produces no counter, so it can never be an achievement or quest target by accident.
			local vocab = A.counterVocabulary(ctx.items, ctx.recipes, A.ENEMY_TEMPLATES)
			for _, prefix in ipairs({ "gathers_", "uses_", "crafts_" }) do
				assert(vocab[prefix .. "Arrow"] == nil and vocab[prefix .. "Shortbow"] == nil, prefix)
			end
		end,
	},
	{
		name = "SC crossbow mapping: real HuntingCrossbow and the new ammo register, vendor kind stays bow",
		run = function(ctx)
			local A = ctx.adapter
			local defs = A.toItemDefs(ctx.items)
			local crossbow, bow = findDef(defs, "HuntingCrossbow"), findDef(defs, "Shortbow")
			assert(crossbow.weaponKind == "bow" and crossbow.weaponRange == nil, "vendor kind is bow")
			assert(crossbow.weaponType == nil, "no vendor weaponType field")
			assert(crossbow.weaponDamage == 18 and crossbow.weaponDrawTime == 2, "damage and draw time")
			assert(crossbow.weaponAmmo == "CrossbowBolt" and bow.weaponAmmo == "Arrow", "own ammo ids")
			for _, id in ipairs({ "WarArrow", "FireArrow", "CrossbowBolt" }) do
				local ammo = findDef(defs, id)
				assert(ammo.ammoDamage > 0 and ammo.ammoDrop > 0, id .. " modifiers")
				assert(ammo.weaponKind == nil and ammo.eldoriaType == "Ammo", id .. " is no weapon")
			end
		end,
	},
	{
		name = "SC crossbow mapping uses the strict bow validation: missing, unknown or non-ammo weaponAmmo rejected",
		run = function(ctx)
			local A = ctx.adapter
			local function crossbowItems(): any
				local items = bowItems()
				items.Bow.weaponType = "crossbow"
				return items
			end
			local defs, rejected = A.toItemDefs(crossbowItems())
			assert(#rejected == 0 and findDef(defs, "Bow").weaponKind == "bow", "valid crossbow accepted")
			local missing = crossbowItems()
			missing.Bow.weaponAmmo = nil
			expectRejected(A, missing, { Bow = "invalid-bow-ammo" }, "missing ammo")
			for _, bad in ipairs({ "Ghost", "Wood", "Bow" }) do
				local items = crossbowItems()
				items.Bow.weaponAmmo = bad
				expectRejected(A, items, { Bow = "unusable-bow-ammo" }, "weaponAmmo = " .. bad)
			end
			local slow = crossbowItems()
			slow.Bow.weaponDrawTime = nil
			expectRejected(A, slow, { Bow = "invalid-bow-draw-time" }, "missing draw time")
		end,
	},
	{
		name = "SC bow mapping clamps range and cooldown and keeps zero ammo speed and range",
		run = function(ctx)
			local A = ctx.adapter
			local items = bowItems()
			items.Bow.weaponMaxRange = 5000
			items.Bow.weaponCooldown = 0.01
			items.Dart.ammoSpeed = 0
			items.Dart.ammoRange = 0
			local defs, rejected = A.toItemDefs(items)
			assert(#rejected == 0, "clamped values are accepted")
			local bow, dart = findDef(defs, "Bow"), findDef(defs, "Dart")
			assert(bow.weaponMaxRange == 300 and bow.weaponMaxRange == A.BOW_MAX_RANGE, "range clamp")
			assert(bow.weaponCooldown == 0.35 and bow.weaponCooldown == A.BOW_MIN_COOLDOWN, "cooldown floor")
			assert(dart.ammoSpeed == 0 and dart.ammoRange == 0, "zero means use the bow value")
			assert(items.Bow.weaponMaxRange == 5000 and items.Bow.weaponCooldown == 0.01, "input not mutated")

			-- Values inside the bounds pass through; ammoRange replaces the bow range, so it is clamped too.
			items.Bow.weaponMaxRange = 120
			items.Bow.weaponCooldown = 2
			items.Dart.ammoSpeed = 1.5
			items.Dart.ammoRange = 900
			defs = A.toItemDefs(items)
			bow, dart = findDef(defs, "Bow"), findDef(defs, "Dart")
			assert(bow.weaponMaxRange == 120 and bow.weaponCooldown == 2, "in-range values unchanged")
			assert(dart.ammoSpeed == 1.5 and dart.ammoRange == 300, "ammo range clamp")
		end,
	},
	{
		name = "SC bow mapping rejects every invalid bow value and never falls back to melee",
		run = function(ctx)
			local A = ctx.adapter
			-- NONE stands for an absent field (nil cannot sit in a list).
			local badNumbers: { any } = { NONE, 0, -1, 0 / 0, math.huge, -math.huge, "10", true }
			local reasons = {
				Damage = "invalid-bow-damage",
				weaponDrawTime = "invalid-bow-draw-time",
				weaponProjectileSpeed = "invalid-bow-projectile-speed",
				weaponMaxRange = "invalid-bow-max-range",
				weaponCooldown = "invalid-bow-cooldown",
			}
			for field: string, reason: string in pairs(reasons) do
				for _, bad in ipairs(badNumbers) do
					local items = bowItems()
					items.Bow[field] = if bad == NONE then nil else bad
					expectRejected(A, items, { Bow = reason }, field .. " = " .. tostring(bad))
				end
			end
			-- weaponAmmo is ONE id: absent, empty (the vendor's ammo-free bow), a list and a bad id fail.
			for _, bad in ipairs({ NONE, "", { "Dart" }, 7, "bad!" } :: { any }) do
				local items = bowItems()
				items.Bow.weaponAmmo = if bad == NONE then nil else bad
				expectRejected(A, items, { Bow = "invalid-bow-ammo" }, "weaponAmmo = " .. tostring(bad))
			end
			-- Unknown item, or an item that is not Type "Ammo" (including the bow itself).
			for _, bad in ipairs({ "Ghost", "Wood", "Bow" }) do
				local items = bowItems()
				items.Bow.weaponAmmo = bad
				expectRejected(A, items, { Bow = "unusable-bow-ammo" }, "weaponAmmo = " .. bad)
			end
			-- Direct call without the item table cannot validate the ammo: rejected, not melee.
			local fields, reason = A.weaponFields(bowItems().Bow)
			assert(fields == nil and reason == "unusable-bow-ammo", "weaponFields without items")
		end,
	},
	{
		name = "SC ammo mapping rejects invalid ammo together with the bow that needs it",
		run = function(ctx)
			local A = ctx.adapter
			local required: { any } = { NONE, 0, -1, 0 / 0, math.huge, "1" }
			local optional: { any } = { -1, 0 / 0, math.huge, "1" }
			local plan: { { any } } = {
				{ "ammoDamage", "invalid-ammo-damage", required },
				{ "ammoDrop", "invalid-ammo-drop", required },
				{ "ammoSpeed", "invalid-ammo-speed", optional },
				{ "ammoRange", "invalid-ammo-range", optional },
			}
			for _, entry in ipairs(plan) do
				local field, reason = entry[1], entry[2]
				for _, bad in ipairs(entry[3]) do
					local items = bowItems()
					items.Dart[field] = if bad == NONE then nil else bad
					expectRejected(
						A,
						items,
						{ Dart = reason, Bow = "unusable-bow-ammo" },
						field .. " = " .. tostring(bad)
					)
				end
			end
			assert(A.ammoFields(nil) == nil and A.ammoFields({ Type = "Material" }) == nil, "not ammo")
		end,
	},
	{
		name = "SC bow and ammo reject absurdly large finite values, accept the limits",
		run = function(ctx)
			local A = ctx.adapter
			local plan: { { any } } = {
				{ "Bow", "Damage", "invalid-bow-damage", A.BOW_MAX_DAMAGE },
				{ "Bow", "weaponDrawTime", "invalid-bow-draw-time", A.BOW_MAX_DRAW_TIME },
				{
					"Bow",
					"weaponProjectileSpeed",
					"invalid-bow-projectile-speed",
					A.BOW_MAX_PROJECTILE_SPEED,
				},
			}
			for _, entry in ipairs(plan) do
				local id, field, reason, limit = entry[1], entry[2], entry[3], entry[4]
				local atLimit = bowItems()
				atLimit[id][field] = limit
				expectRejected(A, atLimit, {}, field .. " at the limit is accepted")
				for _, bad in ipairs({ limit * 1.001, 1e9, 1e300 }) do
					local items = bowItems()
					items[id][field] = bad
					expectRejected(A, items, { [id] = reason }, field .. " = " .. tostring(bad))
				end
			end
			for _, field in ipairs({ "ammoDamage", "ammoDrop", "ammoSpeed", "ammoRange" }) do
				local reason = "invalid-"
					.. string.gsub(field, "(%u)", function(c)
						return "-" .. string.lower(c)
					end)
				local atLimit = bowItems()
				atLimit.Dart[field] = A.AMMO_MAX_MODIFIER
				expectRejected(A, atLimit, {}, field .. " at the limit is accepted")
				for _, bad in ipairs({ A.AMMO_MAX_MODIFIER * 1.001, 1e9, 1e300 }) do
					local items = bowItems()
					items.Dart[field] = bad
					expectRejected(
						A,
						items,
						{ Dart = reason, Bow = "unusable-bow-ammo" },
						field .. " = " .. tostring(bad)
					)
				end
			end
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
		name = "SC Mobs.damage wrapper scales Player hits and stamps only living targets",
		run = function(ctx)
			local A = ctx.adapter
			local log = {}
			-- Fakes: a Player is { userId, mult }, a model is { alive }.
			local probe = {
				playerUserId = function(source)
					return if type(source) == "table" then source.userId else nil
				end,
				damageMult = function(source)
					return source.mult
				end,
				isAlive = function(model)
					return model.alive == true
				end,
				stamp = function(model, userId)
					model.stamped = userId
					table.insert(log, "stamp")
				end,
				defence = function()
					return nil
				end,
				mitigate = function(amount)
					return amount
				end,
			}
			local function raw(model, amount, source)
				table.insert(log, "raw")
				model.received = amount
				model.source = source
				return "ok"
			end
			local wrapped = A.wrapDamage(raw, probe)
			assert(wrapped ~= raw and A.isWrappedDamage(wrapped), "wrapper must be marked")
			assert(not A.isWrappedDamage(raw), "raw function is not wrapped")

			-- Living target, Player source with an Orc multiplier.
			local orc = { userId = 101, mult = 1.25 }
			local living: any = { alive = true }
			assert(wrapped(living, 10, orc) == "ok", "return value forwarded")
			assert(living.received == 13 and living.source == orc, "scaled and source forwarded")
			assert(living.stamped == 101, "living target stamped with the attacker UserId")
			assert(log[1] == "stamp" and log[2] == "raw", "stamp must happen before the raw damage")

			-- Player without a multiplier: unchanged amount, still stamped.
			local plain: any = { alive = true }
			wrapped(plain, 7, { userId = 5 })
			assert(plain.received == 7 and plain.stamped == 5, "no multiplier")

			-- Dead target: multiplier still applied, no stamp.
			local dead: any = { alive = false }
			wrapped(dead, 10, orc)
			assert(dead.received == 13 and dead.stamped == nil, "dead target must not be stamped")

			-- Non-Player source (e.g. another mob or nil): no multiplier, no stamp.
			local hitByMob: any = { alive = true }
			wrapped(hitByMob, 10, "mob")
			assert(hitByMob.received == 10 and hitByMob.stamped == nil, "non-Player source")
			local hitByNil: any = { alive = true }
			wrapped(hitByNil, 4, nil)
			assert(hitByNil.received == 4 and hitByNil.stamped == nil, "nil source")

			-- resolveHit is the pure decision.
			local amount, stampId = A.resolveHit({ alive = true }, 22, { userId = 9, mult = 1.25 }, probe)
			assert(amount == 28 and stampId == 9, "resolveHit living")
			amount, stampId = A.resolveHit({ alive = true }, 22, 42, probe)
			assert(amount == 22 and stampId == nil, "resolveHit non-Player")
		end,
	},
	{
		name = "SC Mobs.damage wrapper has a double-wrap guard",
		run = function(ctx)
			local A = ctx.adapter
			local probe = {
				playerUserId = function(source)
					return source.userId
				end,
				damageMult = function(source)
					return source.mult
				end,
				isAlive = function()
					return true
				end,
				stamp = function() end,
				defence = function()
					return nil
				end,
				mitigate = function(amount)
					return amount
				end,
			}
			local received = nil
			local function raw(_model, amount)
				received = amount
			end
			local once = A.wrapDamage(raw, probe)
			local twice = A.wrapDamage(once, probe)
			assert(twice == once, "re-wrapping must return the same wrapper")
			twice({}, 10, { userId = 1, mult = 1.25 })
			assert(received == 13, "multiplier must be applied exactly once, got " .. tostring(received))
		end,
	},
	{
		name = "SC starter-kit top-up grants only the missing amount up to 1",
		run = function(ctx)
			local A = ctx.adapter
			local tools = A.STARTER_TOOLS
			assert(#tools == 3, "three starter tools")
			local function qtyOf(entries, itemId)
				for _, e in ipairs(entries) do
					if e.itemId == itemId then
						return e.qty
					end
				end
				return 0
			end
			-- Existing quantities 0, 1 and 2 (session default holds OldSword = 1).
			local held = { OldSword = 1, StoneAxe = 2, Wood = 3 }
			local entries = A.starterTopUp(held, tools)
			assert(qtyOf(entries, "OldSword") == 0, "qty 1 -> nothing")
			assert(qtyOf(entries, "StoneAxe") == 0, "qty 2 -> nothing (no clamp, no duplicate)")
			assert(qtyOf(entries, "StonePickaxe") == 1, "qty 0 -> 1")
			assert(#entries == 1, "only the missing tool")
			assert(held.OldSword == 1 and held.StoneAxe == 2, "input not mutated")
			-- Applying the result and topping up again is a no-op (repeat after Port.replace).
			held.StonePickaxe = (held.StonePickaxe or 0) + qtyOf(entries, "StonePickaxe")
			assert(#A.starterTopUp(held, tools) == 0, "second top-up must grant nothing")
			-- Empty / missing / invalid inventories grant every tool once, in tool order.
			assert(#A.starterTopUp(nil, tools) == 3, "nil inventory grants all three")
			for _, inv in ipairs({ {}, "x" :: any, { OldSword = -1, StoneAxe = 0.5 } }) do
				local all = A.starterTopUp(inv, tools)
				assert(#all == 3, "all three tools")
				for i, e in ipairs(all) do
					assert(e.itemId == tools[i] and e.qty == 1, "one of each in order")
				end
			end
		end,
	},
	{
		name = "SC gatherAttributes maps a node to the exact vendor attributes and rejects bad input",
		run = function(ctx)
			local A = ctx.adapter
			local get = function(id: string)
				return ctx.items[id]
			end
			local input = { ItemType = "Wood", YieldAmount = 3 }
			local attrs, reason = A.gatherAttributes(input, get)
			assert(attrs and reason == nil, "valid node rejected")
			local expected: { [string]: any } = {
				_ItemId = "Wood",
				_Resource = "Wood",
				_RequireTool = "",
				_YieldMin = 3,
				_YieldMax = 3,
				_HP = 1,
				_MaxHP = 1,
				_DestroyOnDeplete = false,
			}
			for key, value in pairs(expected) do
				assert(attrs[key] == value, "attribute " .. key)
			end
			for key in pairs(attrs) do
				assert(expected[key] ~= nil, "unexpected attribute " .. key)
			end
			assert(input.ItemType == "Wood" and input.YieldAmount == 3, "input mutated")
			local default = A.gatherAttributes({ ItemType = "Wood" }, get)
			assert(default and default._YieldMin == 1 and default._YieldMax == 1, "yield default 1")
			for _, bad in ipairs({
				{},
				{ ItemType = "NoSuchItem" },
				{ ItemType = "bad/id!" },
				{ ItemType = 5 :: any },
				{ ItemType = "" },
				{ ItemType = "Wood", YieldAmount = 0 },
				{ ItemType = "Wood", YieldAmount = -2 },
				{ ItemType = "Wood", YieldAmount = 1.5 },
				{ ItemType = "Wood", YieldAmount = 0 / 0 },
				{ ItemType = "Wood", YieldAmount = math.huge },
				{ ItemType = "Wood", YieldAmount = "3" :: any },
			}) do
				local out, why = A.gatherAttributes(bad, get)
				assert(out == nil and type(why) == "string", "must reject " .. tostring(bad.ItemType))
			end
			assert(A.gatherAttributes(nil, get) == nil, "nil attributes")
			assert(
				A.HARVESTING_CONFIG.ShowHealthBar == false and A.HARVESTING_CONFIG.SwingCooldown == 0,
				"harvesting config delta"
			)
		end,
	},
	{
		name = "SC harvestYield defaults to 1 and adds tool and race bonuses as an integer >= 1",
		run = function(ctx)
			local A = ctx.adapter
			assert(A.harvestYield(nil, nil, nil) == 1, "default 1")
			assert(A.harvestYield(nil, nil, 1) == 2, "dwarf +1")
			assert(A.harvestYield(nil, 1, nil) == 2, "StoneAxe +1")
			assert(A.harvestYield(nil, 1, 1) == 3, "both +2")
			assert(A.harvestYield(2, 1, 1) == 4, "base 2")
			assert(A.harvestYield(nil, 0 / 0, -3) == 1, "NaN and negative ignored")
			assert(A.harvestYield(nil, "x", math.huge) == 1, "non-number and infinite ignored")
			assert(A.harvestYield(0, nil, nil) == 1, "base below 1 falls back to 1")
			assert(A.harvestYield(0 / 0, nil, nil) == 1, "NaN base")
			assert(A.harvestYield(1.9, 1.9, nil) == 2, "integer result")
			assert(A.harvestYield(-5, -5, -5) >= 1, "at least 1")
			local axe = ctx.items.StoneAxe
			if axe and axe.HarvestBonus then
				assert(A.harvestYield(nil, axe.HarvestBonus, nil) == 1 + axe.HarvestBonus, "axe data")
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
	{
		name = "SC adapter projectionEquals compares itemId -> count maps both ways",
		run = function(ctx)
			local A = ctx.adapter
			assert(A.projectionEquals({}, {}), "empty maps are equal")
			assert(A.projectionEquals(nil, nil), "nil equals nil")
			assert(not A.projectionEquals({}, nil), "a map never equals nil")
			assert(not A.projectionEquals(nil, {}), "nil never equals a map")
			assert(A.projectionEquals({ Wood = 3, Herb = 1 }, { Herb = 1, Wood = 3 }), "order-independent")
			assert(not A.projectionEquals({ Wood = 3 }, { Wood = 2 }), "count differs")
			assert(not A.projectionEquals({ Wood = 3 }, { Wood = 3, Herb = 1 }), "extra item in b")
			assert(not A.projectionEquals({ Wood = 3, Herb = 1 }, { Wood = 3 }), "extra item in a")
		end,
	},
	{
		name = "SC adapter inventory sync coalesces a burst into one deferred push per player",
		run = function(ctx)
			local A = ctx.adapter
			local queue: { () -> () } = {}
			local held: { [string]: { [string]: number } } = { p1 = { Wood = 1 }, p2 = { Herb = 1 } }
			local pushes: { { player: string, projection: { [string]: number } } } = {}
			local sync = A.newInventorySync({
				defer = function(fn)
					table.insert(queue, fn)
				end,
				project = function(player)
					local inv = held[player]
					return inv and table.clone(inv)
				end,
				push = function(player, projection)
					table.insert(pushes, { player = player, projection = projection })
				end,
			})
			sync.changed("p1")
			held.p1.Wood = 2
			sync.changed("p1")
			sync.changed("p1")
			sync.changed("p2")
			assert(#queue == 2, "one deferred flush per player, got " .. #queue)
			assert(#pushes == 0, "changed() must not push synchronously")
			assert(sync.isDirty("p1") and sync.isDirty("p2"), "players marked dirty")
			for _, fn in ipairs(queue) do
				fn()
			end
			assert(#pushes == 2, "one push per dirty player, got " .. #pushes)
			assert(
				pushes[1].player == "p1" and pushes[1].projection.Wood == 2,
				"flush reads the latest state"
			)
			assert(not sync.isDirty("p1"), "flush clears dirty")
			-- A new change after the flush schedules a new flush.
			table.clear(queue)
			held.p1.Wood = 5
			sync.changed("p1")
			assert(#queue == 1, "re-armed after flush")
			queue[1]()
			assert(#pushes == 3 and pushes[3].projection.Wood == 5, "second burst pushed")
		end,
	},
	{
		name = "SC adapter inventory sync skips unchanged projections, missing inventories, replaces and forgotten players",
		run = function(ctx)
			local A = ctx.adapter
			local queue: { () -> () } = {}
			local held: { [string]: { [string]: number }? } = { p = { Wood = 1 } }
			local pushes = 0
			local sync = A.newInventorySync({
				defer = function(fn)
					table.insert(queue, fn)
				end,
				project = function(player)
					local inv = held[player]
					return inv and table.clone(inv)
				end,
				push = function()
					pushes += 1
				end,
			})
			local function drain()
				local pending = queue
				queue = {}
				for _, fn in ipairs(pending) do
					fn()
				end
			end
			-- Explicit Eldoria sync already pushed this projection: the deferred flush is a no-op.
			sync.changed("p")
			sync.pushed("p", { Wood = 1 })
			drain()
			assert(pushes == 0, "unchanged projection must not be pushed again")
			-- pushed() stores a copy: mutating the caller's table later does not fake equality.
			local mine = { Wood = 2 }
			sync.pushed("p", mine)
			mine.Wood = 9
			held.p = { Wood = 2 }
			sync.changed("p")
			drain()
			assert(pushes == 0, "pushed() must clone the projection")
			-- Changes during a replace are ignored entirely (no mark, no flush).
			sync.beginReplace("p")
			held.p = { Wood = 7 }
			sync.changed("p")
			assert(#queue == 0 and not sync.isDirty("p"), "changes during replace must be ignored")
			sync.endReplace("p")
			-- A flush already pending when a replace begins does not push the half state.
			held.p = { Wood = 8 }
			sync.changed("p")
			sync.beginReplace("p")
			drain()
			sync.endReplace("p")
			assert(pushes == 0, "pending flush during replace must not push")
			-- No inventory (not loaded / left the game): skipped.
			held.p = nil
			sync.changed("p")
			drain()
			assert(pushes == 0, "player without inventory must be skipped")
			-- forget() drops the pending mark and the last pushed projection.
			held.p = { Wood = 2 }
			sync.changed("p")
			sync.forget("p")
			drain()
			assert(pushes == 0, "forgotten player must not be flushed")
			sync.changed("p")
			drain()
			assert(pushes == 1, "after forget the last pushed projection is gone, so a real change pushes")
		end,
	},
	{
		name = "Layer 5A: SURVIVAL_STATS are exactly Hunger then Thirst and validate into draining defs",
		run = function(ctx)
			local a = ctx.adapter
			local names = {}
			for _, def in ipairs(a.SURVIVAL_STATS) do
				table.insert(names, def.name)
			end
			assert(
				table.concat(names, ",") == "Hunger,Thirst",
				"survival stats: " .. table.concat(names, ",")
			)
			local before = dump(a.SURVIVAL_STATS)
			local defs, section, rejected = a.toSurvivalStatDefs(a.SURVIVAL_STATS)
			assert(#rejected == 0, "shipped survival stats rejected: " .. dump(rejected))
			assert(dump(a.SURVIVAL_STATS) == before, "input mutated")
			assert(#defs == 2, "two defs expected")
			for i, def in ipairs(defs) do
				local src = a.SURVIVAL_STATS[i]
				assert(def.name == src.name and def.attribute == src.name, "name/attribute")
				assert(def.start == 100 and def.max == 100, "start full")
				assert(def.ratePerSecond < 0, "must drain")
				local expected = -100 / (src.minutesToEmpty * 60)
				assert(math.abs(def.ratePerSecond - expected) < 1e-12, "rate")
				assert(def.dangerHigh == false and def.display == false, "resource semantics, no vendor HUD")
				local entry = section[def.name]
				assert(
					entry and entry.ratePerSecond == def.ratePerSecond and entry.start == 100,
					"config section"
				)
				assert(src.minutesToEmpty >= a.SURVIVAL_MIN_MINUTES, "drain must be slow")
			end
		end,
	},
	{
		name = "Layer 5A: toSurvivalStatDefs rejects unknown stats, fields, duplicates, fast drains, gaps",
		run = function(ctx)
			local a = ctx.adapter
			local function rejects(defs: any, reason: string)
				local out, _, rejected = a.toSurvivalStatDefs(defs)
				local found = false
				for _, entry in ipairs(rejected) do
					if entry.reason == reason then
						found = true
					end
				end
				assert(found, "expected rejection " .. reason .. ", got " .. dump(rejected))
				assert(#rejected > 0 and #out < 3, "must reject")
			end
			local hunger = { name = "Hunger", minutesToEmpty = 60, warnAt = 25 }
			local thirst = { name = "Thirst", minutesToEmpty = 45, warnAt = 25 }
			rejects(nil, "defs-not-a-list")
			rejects({ a = hunger }, "defs-not-a-list")
			rejects({ hunger, thirst, { name = "Blood", minutesToEmpty = 60, warnAt = 25 } }, "unknown-stat")
			rejects({ hunger, thirst, { name = "Health", minutesToEmpty = 60, warnAt = 25 } }, "unknown-stat")
			rejects(
				{ hunger, { name = "Thirst", minutesToEmpty = 45, warnAt = 25, kills = true } },
				"unknown-field:kills"
			)
			rejects({ hunger, hunger, thirst }, "duplicate-stat")
			rejects({ hunger, { name = "Thirst", minutesToEmpty = 1, warnAt = 25 } }, "invalid-minutes")
			rejects({ hunger, { name = "Thirst", minutesToEmpty = 0 / 0, warnAt = 25 } }, "invalid-minutes")
			rejects({ hunger, { name = "Thirst", minutesToEmpty = -60, warnAt = 25 } }, "invalid-minutes")
			rejects({ hunger, { name = "Thirst", minutesToEmpty = 45, warnAt = 101 } }, "invalid-warnAt")
			rejects({ hunger }, "missing-stat")
			rejects({ "Hunger" :: any, thirst }, "not-a-table")
		end,
	},
	{
		name = "Layer 5A: regenFactor is always within [REGEN_MIN_FACTOR, 1] and never 0 or negative",
		run = function(ctx)
			local a = ctx.adapter
			assert(a.REGEN_MIN_FACTOR > 0 and a.REGEN_MIN_FACTOR < 1, "minimum factor must be in (0, 1)")
			local samples: any = table.pack(
				nil,
				0,
				-50,
				1,
				10,
				24.9,
				25,
				49,
				50,
				51,
				99,
				100,
				1e9,
				-1e9,
				0 / 0,
				math.huge,
				-math.huge,
				"x",
				true
			)
			for i = 1, samples.n do
				for j = 1, samples.n do
					local f = a.regenFactor(samples[i], samples[j])
					assert(type(f) == "number" and f == f, "factor must be a number")
					assert(f > 0, "factor must stay positive")
					assert(f >= a.REGEN_MIN_FACTOR - 1e-12 and f <= 1 + 1e-12, "factor out of range: " .. f)
				end
			end
			assert(a.regenFactor(100, 100) == 1, "both fed -> 1")
			assert(a.regenFactor(a.REGEN_COMFORT, a.REGEN_COMFORT) == 1, "comfort threshold -> 1")
			assert(math.abs(a.regenFactor(0, 0) - a.REGEN_MIN_FACTOR) < 1e-12, "both empty -> minimum")
			assert(a.regenFactor(nil, nil) == 1, "missing attributes count as fed")
			local half = a.regenFactor(0, 100)
			assert(half > a.REGEN_MIN_FACTOR and half < 1, "one empty need halves the shortfall")
			assert(a.regenFactor(10, 10) < a.regenFactor(30, 30), "monotonic")
		end,
	},
	{
		name = "Layer 5A: regenStep heals toward max only, never when dead, never lowers or overshoots",
		run = function(ctx)
			local a = ctx.adapter
			local max = 120
			local healed = a.regenStep(60, max, 1, 1)
			assert(math.abs(healed - (60 + max * a.REGEN_BASE_PER_SECOND)) < 1e-9, "1%/s at factor 1")
			local slow = a.regenStep(60, max, 1, a.regenFactor(0, 0))
			assert(slow > 60 and slow < healed, "hungry regen is slower but positive")
			assert(a.regenStep(0, max, 1, 1) == 0, "dead stays dead")
			assert(a.regenStep(-5, max, 1, 1) == -5, "negative health untouched")
			assert(a.regenStep(max, max, 1, 1) == max, "full stays full")
			assert(a.regenStep(150, max, 1, 1) == 150, "above max is never lowered")
			assert(a.regenStep(119.9, max, 10, 1) == max, "never exceeds max")
			assert(a.regenStep(60, max, 0, 1) == 60, "zero dt")
			assert(a.regenStep(60, max, -3, 1) == 60, "negative dt")
			local capped = a.regenStep(10, 1000, 60, 1)
			assert(
				math.abs(capped - (10 + 1000 * a.REGEN_BASE_PER_SECOND * a.REGEN_MAX_STEP)) < 1e-9,
				"dt capped"
			)
			assert(a.regenStep(60, max, 1, 0) > 60, "factor 0 is clamped up to the minimum")
			assert(a.regenStep(60, max, 1, -1) > 60, "negative factor is clamped up to the minimum")
			assert(a.regenStep(60, max, 1, 5) == healed, "factor above 1 is clamped")
			local nan = a.regenStep(0 / 0, max, 1, 1)
			assert(nan ~= nan, "NaN health returned unchanged")
			assert(a.regenStep(60, 0, 1, 1) == 60, "zero max untouched")
			assert(a.regenStep(60, nil, 1, 1) == 60, "missing max untouched")
		end,
	},
	{
		name = "Layer 5A: survivalFraction clamps to 0..1 and reports missing values as nil",
		run = function(ctx)
			local a = ctx.adapter
			assert(a.survivalFraction(100) == 1 and a.survivalFraction(0) == 0, "ends")
			assert(a.survivalFraction(50) == 0.5, "middle")
			assert(a.survivalFraction(-3) == 0 and a.survivalFraction(300) == 1, "clamped")
			assert(a.survivalFraction(nil) == nil and a.survivalFraction(0 / 0) == nil, "missing")
			assert(a.survivalFraction("50") == nil, "non-number")
		end,
	},
	{
		name = "Layer 7a: deathDrop keeps min(held,1) of each starter tool and drops the rest",
		run = function(ctx)
			local a = ctx.adapter
			local starters = a.STARTER_TOOLS
			local r = a.deathDrop({ OldSword = 1, StoneAxe = 5, Wood = 12, Herb = 1 }, starters)
			assert(r.drop.OldSword == nil and r.keep.OldSword == 1, "held 1: nothing dropped")
			assert(r.drop.StoneAxe == 4 and r.keep.StoneAxe == 1, "held 5: 4 dropped, 1 kept")
			assert(r.drop.Wood == 12 and r.keep.Wood == nil, "non-starter drops fully")
			assert(r.drop.Herb == 1 and r.totalDropped == 17, "total")
			local set = a.deathDrop({ OldSword = 3 }, { OldSword = true })
			assert(set.drop.OldSword == 2 and set.keep.OldSword == 1, "set form of starterTools")
			local none = a.deathDrop({ OldSword = 3 }, nil)
			assert(none.drop.OldSword == 3 and next(none.keep) == nil, "no starter list")
		end,
	},
	{
		name = "Layer 7b-1: deathDrop with starters plus materialized Tool ids keeps one of each once",
		run = function(ctx)
			local a = ctx.adapter
			-- union list as built by Port.drainForDeath: starter OldSword is also a materialized Tool
			local union = { "OldSword", "StoneAxe", "StonePickaxe", "OldSword", "Bow" }
			local r = a.deathDrop({ OldSword = 2, Bow = 1, Wood = 3, StoneAxe = 1 }, union)
			assert(
				r.keep.OldSword == 1 and r.drop.OldSword == 1,
				"starter+materialized keeps min(held,1), not 2"
			)
			assert(r.keep.Bow == 1 and r.drop.Bow == nil, "materialized non-starter Tool stays")
			assert(r.drop.Wood == 3 and r.drop.StoneAxe == nil, "other items drop; held 1 starter stays")
			local explicitEmpty = a.deathDrop({ OldSword = 2 }, {})
			assert(explicitEmpty.drop.OldSword == 2, "explicit empty starters keep nothing")
			assert(
				a.isValidId("Bow") and not a.isValidId(string.rep("x", 200)) and not a.isValidId(""),
				"id validity"
			)
		end,
	},
	{
		name = "Layer 7a: deathDrop sanitizes counts and garbage input",
		run = function(ctx)
			local a = ctx.adapter
			for _, bad in ipairs({ "x", 5, true } :: { any }) do
				local r = a.deathDrop(bad, a.STARTER_TOOLS)
				assert(next(r.drop) == nil and next(r.keep) == nil and r.totalDropped == 0, "non-table")
			end
			local nilR = a.deathDrop(nil, nil)
			assert(next(nilR.drop) == nil and nilR.totalDropped == 0, "nil")
			local empty = a.deathDrop({}, a.STARTER_TOOLS)
			assert(next(empty.drop) == nil and empty.totalDropped == 0, "empty inventory: no bag")
			local r = a.deathDrop({
				One = 1,
				Zero = 0,
				Neg = -4,
				Frac = 2.7,
				SubOne = 0.9,
				NaN = 0 / 0,
				Inf = math.huge,
				NegInf = -math.huge,
				Str = "9",
				Huge = 2147483647,
				[7] = 3,
			}, {})
			assert(r.drop.One == 1 and r.drop.Frac == 2 and r.drop.Huge == 2147483647, "valid counts")
			for _, id in ipairs({ "Zero", "Neg", "SubOne", "NaN", "Inf", "NegInf", "Str", 7 } :: { any }) do
				assert(r.drop[id] == nil and r.keep[id] == nil, "ignored " .. tostring(id))
			end
			assert(r.totalDropped == 1 + 2 + 2147483647, "total")
		end,
	},
	{
		name = "Layer 7a: deathDrop does not mutate its inputs",
		run = function(ctx)
			local a = ctx.adapter
			local inv = { OldSword = 4, Wood = 2.5, Bad = -1 }
			local starters = { "OldSword" }
			a.deathDrop(inv, starters)
			assert(inv.OldSword == 4 and inv.Wood == 2.5 and inv.Bad == -1, "projection unchanged")
			local n = 0
			for _ in pairs(inv) do
				n += 1
			end
			assert(n == 3 and #starters == 1 and starters[1] == "OldSword", "no keys added")
		end,
	},
	{
		name = "Layer 7a: deathDrop conservation property (200 seeded cases)",
		run = function(ctx)
			local a = ctx.adapter
			local seed = 12345
			local function rnd(n: number): number
				seed = (seed * 1103515245 + 12345) % 2147483648
				return seed % n
			end
			local ids =
				{ "OldSword", "StoneAxe", "StonePickaxe", "Wood", "Stone", "Herb", "IronOre", "Salve" }
			for case = 1, 200 do
				local inv: { [string]: number } = {}
				for _, id in ipairs(ids) do
					if rnd(3) ~= 0 then
						inv[id] = 1 + rnd(40)
					end
				end
				local starters: { string } = {}
				for _, id in ipairs(ids) do
					if rnd(3) == 0 then
						table.insert(starters, id)
					end
				end
				local isStarter: { [string]: boolean } = {}
				for _, id in ipairs(starters) do
					isStarter[id] = true
				end
				local r = a.deathDrop(inv, starters)
				local sum = 0
				for _, id in ipairs(ids) do
					local held = inv[id] or 0
					local d, k = r.drop[id] or 0, r.keep[id] or 0
					assert(d >= 0 and k >= 0, "non-negative case " .. case)
					assert(d + k == held, "conservation " .. id .. " case " .. case)
					if isStarter[id] then
						assert(k == math.min(held, 1), "starter keep case " .. case)
					else
						assert(k == 0, "non-starter keep case " .. case)
					end
					sum += d
				end
				for _, v in pairs(r.drop) do
					assert(v > 0, "no zero drop entries")
				end
				assert(r.totalDropped == sum, "totalDropped case " .. case)
			end
		end,
	},
	{
		name = "Layer 7a: bagPosition uses the ground hit, else the spawn, never under the map",
		run = function(ctx)
			local a = ctx.adapter
			local death = { x = 10, y = 5, z = 20 }
			local hit = { x = 10, y = 1, z = 20 }
			local spawn = { x = 0, y = 3, z = 0 }
			local p = a.bagPosition(death, hit, spawn, -500)
			assert(p and p.x == 10 and p.y == 1.5 and p.z == 20 and p.usedFallback == false, "normal hit")
			local miss = a.bagPosition(death, nil, spawn, -500)
			assert(miss and miss.x == 0 and miss.y == 3.5 and miss.usedFallback == true, "miss")
			-- Roblox Vector3 has the Luau type "vector": it must be accepted like an { x, y, z } table.
			local vec = (vector :: any).create
			local vp = a.bagPosition(vec(10, 5, 20), vec(10, 1, 20), vec(0, 3, 0), -500)
			assert(
				vp and vp.x == 10 and vp.y == 1.5 and vp.z == 20 and vp.usedFallback == false,
				"vector hit"
			)
			local vs = a.bagPosition(vec(10, 5, 20), nil, vec(0, 3, 0), -500)
			assert(vs and vs.y == 3.5 and vs.usedFallback == true, "vector spawn fallback")
			local voidHit = a.bagPosition(death, { x = 1, y = -600, z = 1 }, spawn, -500)
			assert(voidHit and voidHit.usedFallback == true and voidHit.y == 3.5, "hit below destroy height")
			local voidDeath = a.bagPosition({ x = 1, y = -900, z = 1 }, hit, spawn, -500)
			assert(voidDeath and voidDeath.usedFallback == true and voidDeath.x == 0, "void death")
			local nanDeath = a.bagPosition({ x = 0 / 0, y = 1, z = 1 }, hit, spawn, -500)
			assert(nanDeath and nanDeath.usedFallback == true, "NaN death")
			local nanHit = a.bagPosition(death, { x = 1, y = 0 / 0, z = 1 }, spawn, -500)
			assert(nanHit and nanHit.usedFallback == true, "NaN hit")
			local infHit = a.bagPosition(death, { x = math.huge, y = 1, z = 1 }, spawn, -500)
			assert(infHit and infHit.usedFallback == true, "inf hit")
			local noSpawn = a.bagPosition(death, hit, nil, -500)
			assert(noSpawn and noSpawn.usedFallback == false, "hit works without spawn")
			assert(a.bagPosition(death, nil, nil, -500) == nil, "no spawn")
			assert(a.bagPosition(death, nil, { x = 0, y = 0 / 0, z = 0 }, -500) == nil, "NaN spawn")
			assert(a.bagPosition(death, nil, { x = 0, y = -600, z = 0 }, -500) == nil, "spawn under the map")
			assert(a.bagPosition(nil, nil, nil, nil) == nil, "all nil")
			local edge = a.bagPosition(death, { x = 1, y = -500, z = 1 }, spawn, -500)
			assert(
				edge and edge.usedFallback == false and edge.y == -499.5,
				"exactly at destroy height is allowed"
			)
		end,
	},
}

return cases
