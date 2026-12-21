--!strict
-- Tests for src/shared/Eldoria/InventorySchema.luau (schema v2 migration, issues #8 / #27).
-- Subject: { schema = InventorySchema, getItem = ItemData.Get }.
type Case = { name: string, run: (any) -> () }

-- Fixtures: legacy v1 save shapes as written by EldoriaPersistence.collectData.
local fixtures: { [string]: any } = {
	empty = { Inventory = {}, EquippedTools = {}, SavedAt = 1 },
	simple = { Inventory = { Wood = 12, Stone = 3, HealingSalve = 2 }, Race = "Elf", SavedAt = 5 },
	equipped = {
		-- Starter kit re-granted per session: tool counts inflated, EquippedTools duplicates them.
		Inventory = { OldSword = 4, StoneAxe = 3, StonePickaxe = 1, Wood = 250, IronSword = 2 },
		EquippedTools = { "OldSword", "StoneAxe", "StonePickaxe" },
		Position = { 1, 2, 3 },
	},
	dirty = {
		Inventory = {
			Wood = 5,
			NotAnItem = 7,
			Stone = -3,
			Herb = 2.5,
			IronOre = 0 / 0,
			BoneShard = "many",
			[42] = 1,
		},
		EquippedTools = { "OldSword", 99 :: any, "Ghost" },
	},
}

local function counter(): () -> string
	local n = 0
	return function()
		n += 1
		return "id" .. n
	end
end

local function migrate(ctx: any, blob: any, newId: (() -> string)?): any
	return ctx.schema.migrateV1(blob, newId or counter(), ctx.getItem)
end

local function snapshot(value: any): string
	-- Order-independent structural dump for equality checks.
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
		table.insert(parts, tostring(k) .. "=" .. snapshot(value[k]))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function reasons(blob: any): { [string]: number }
	local out = {}
	for _, q in ipairs(blob.quarantine) do
		out[q.reason] = (out[q.reason] or 0) + 1
	end
	return out
end

local cases: { Case } = {
	{
		name = "inventoryschema v1 empty migrates to valid empty v2",
		run = function(ctx)
			local out = migrate(ctx, fixtures.empty)
			assert(out.SchemaVersion == 2 and ctx.schema.SCHEMA_VERSION == 2, "version")
			assert(#out.overflow == 0 and #out.equipped == 0 and #out.quarantine == 0, "empty")
			assert(out.SavedAt == 1, "SavedAt passthrough")
			local ok, errors = ctx.schema.validate(out)
			assert(ok, table.concat(errors, "; "))
		end,
	},
	{
		name = "inventoryschema v1 simple conserves quantities and defaults secured",
		run = function(ctx)
			local out = migrate(ctx, fixtures.simple)
			for itemId, count in pairs(fixtures.simple.Inventory) do
				assert(ctx.schema.quantityOf(out, itemId) == count, "quantity " .. itemId)
			end
			for _, inst in ipairs(out.overflow) do
				assert(inst.secured == true, "secured default")
				assert(type(inst.instanceId) == "string" and inst.quantity >= 1, "record shape")
			end
			assert(out.Race == "Elf" and #out.quarantine == 0, "race passthrough, no quarantine")
			assert(ctx.schema.validate(out), "valid")
		end,
	},
	{
		name = "inventoryschema splits stacks above maxStack",
		run = function(ctx)
			local out = migrate(ctx, fixtures.equipped)
			assert(ctx.schema.quantityOf(out, "Wood") == 250, "wood conserved")
			local stacks = 0
			for _, inst in ipairs(out.overflow) do
				if inst.itemId == "Wood" then
					stacks += 1
					assert(inst.quantity <= 10, "stack within maxStack")
				end
			end
			assert(stacks == 25, "250 wood = 25 stacks of 10")
		end,
	},
	{
		name = "inventoryschema clamps inflated tool counts and records a note",
		run = function(ctx)
			local out = migrate(ctx, fixtures.equipped)
			assert(ctx.schema.quantityOf(out, "OldSword") == 1, "OldSword clamped to 1")
			assert(ctx.schema.quantityOf(out, "StoneAxe") == 1, "StoneAxe clamped to 1")
			assert(
				ctx.schema.quantityOf(out, "StonePickaxe") == 1
					and ctx.schema.quantityOf(out, "IronSword") == 2,
				"kept: crafted duplicates of non-starter tools are real items"
			)
			local clamped = 0
			for _, note in ipairs(out.notes) do
				assert(note.kind == "tool-clamp" and note.to == 1 and note.from > 1, "note shape")
				clamped += note.from - note.to
			end
			-- Conservation including documented clamping: original total = migrated + clamped.
			local original = fixtures.equipped.Inventory.OldSword + fixtures.equipped.Inventory.StoneAxe
			assert(
				ctx.schema.quantityOf(out, "OldSword") + ctx.schema.quantityOf(out, "StoneAxe") + clamped
					== original,
				"audit"
			)
			-- Nothing is deleted: the surplus is preserved in quarantine.
			assert(
				ctx.schema.quantityOf(out, "OldSword") + ctx.schema.quarantinedQuantityOf(out, "OldSword")
					== fixtures.equipped.Inventory.OldSword,
				"surplus quarantined"
			)
		end,
	},
	{
		name = "inventoryschema equipped tools are references, not extra items",
		run = function(ctx)
			local out = migrate(ctx, fixtures.equipped)
			assert(#out.equipped == 3, "three references")
			local byId = {}
			for _, inst in ipairs(out.overflow) do
				byId[inst.instanceId] = inst
			end
			local seen = {}
			for _, ref in ipairs(out.equipped) do
				assert(byId[ref] ~= nil, "reference resolves")
				assert(not seen[byId[ref].itemId], "one reference per tool")
				seen[byId[ref].itemId] = true
			end
			assert(seen.OldSword and seen.StoneAxe and seen.StonePickaxe, "all starter tools referenced")
			assert(
				out.Position[3] == 3 and out.Position ~= fixtures.equipped.Position,
				"position deep-copied"
			)
			assert(ctx.schema.validate(out), "valid")
		end,
	},
	{
		name = "inventoryschema quarantines invalid entries with reasons instead of dropping",
		run = function(ctx)
			local out = migrate(ctx, fixtures.dirty)
			local r = reasons(out)
			assert(r["unknown-item"] == 1, "unknown item")
			assert(r["non-positive-count"] == 1, "negative count")
			assert(r["non-integer-count"] == 1, "fractional count")
			assert(r["invalid-count"] == 2, "NaN and string counts")
			assert(r["invalid-item-id"] == 1, "numeric key")
			assert(r["equipped-without-inventory"] == 2, "OldSword not owned, Ghost unknown")
			assert(r["invalid-equipped-entry"] == 1, "numeric equipped entry")
			assert(ctx.schema.quantityOf(out, "Wood") == 5, "valid entry still migrated")
			assert(ctx.schema.quarantinedQuantityOf(out, "NotAnItem") == 7, "unknown item quantity kept")
			assert(ctx.schema.quarantinedQuantityOf(out, "Stone") == -3, "negative value kept for audit")
			assert(ctx.schema.validate(out), "result still valid v2")
		end,
	},
	{
		name = "inventoryschema duplicate equipped entries are quarantined",
		run = function(ctx)
			local out =
				migrate(ctx, { Inventory = { OldSword = 1 }, EquippedTools = { "OldSword", "OldSword" } })
			assert(#out.equipped == 1, "one reference")
			assert(reasons(out)["equipped-duplicate"] == 1, "duplicate quarantined")
		end,
	},
	{
		name = "inventoryschema v2 migration is idempotent",
		run = function(ctx)
			local once = migrate(ctx, fixtures.equipped)
			local before = snapshot(once)
			local twice = migrate(ctx, once, function()
				error("newId must not be called for v2")
			end)
			assert(twice == once and snapshot(twice) == before, "v2 returned unchanged")
			local thrice = migrate(ctx, twice)
			assert(snapshot(thrice) == before, "stable")
		end,
	},
	{
		name = "inventoryschema does not mutate its input",
		run = function(ctx)
			for _, blob in pairs(fixtures) do
				local before = snapshot(blob)
				migrate(ctx, blob)
				assert(snapshot(blob) == before, "input mutated")
			end
		end,
	},
	{
		name = "inventoryschema is deterministic with an injected newId",
		run = function(ctx)
			for _, blob in pairs(fixtures) do
				local a = migrate(ctx, blob, counter())
				local b = migrate(ctx, blob, counter())
				assert(snapshot(a) == snapshot(b), "same input, same output")
			end
			local out = migrate(ctx, fixtures.simple, counter())
			assert(out.overflow[1].instanceId == "id1", "ids come from the factory in sorted item order")
			assert(out.overflow[1].itemId == "HealingSalve", "sorted by item id")
		end,
	},
	{
		name = "inventoryschema non-table blob is quarantined, not thrown",
		run = function(ctx)
			local out = migrate(ctx, "garbage")
			assert(reasons(out)["blob-not-a-table"] == 1 and #out.overflow == 0, "quarantined")
			assert(ctx.schema.validate(out), "valid")
		end,
	},
	{
		name = "inventoryschema validate rejects broken v2 blobs",
		run = function(ctx)
			local good = migrate(ctx, fixtures.equipped)
			local function broken(mutate: (any) -> ()): boolean
				local copy = ctx.schema.migrateV1(fixtures.equipped, counter(), ctx.getItem)
				mutate(copy)
				local ok = ctx.schema.validate(copy)
				return ok
			end
			assert(ctx.schema.validate(good), "baseline valid")
			assert(not broken(function(b)
				b.SchemaVersion = 1
			end), "version")
			assert(not broken(function(b)
				b.overflow[1].quantity = 0
			end), "quantity 0")
			assert(not broken(function(b)
				b.overflow[1].quantity = 1.5
			end), "fractional quantity")
			assert(not broken(function(b)
				b.overflow[1].secured = "yes"
			end), "secured type")
			assert(not broken(function(b)
				b.overflow[2].instanceId = b.overflow[1].instanceId
			end), "duplicate id")
			assert(not broken(function(b)
				b.equipped[1] = "missing"
			end), "dangling reference")
			assert(not broken(function(b)
				b.equipped[2] = b.equipped[1]
			end), "double reference")
			assert(not broken(function(b)
				b.quarantine = nil
			end), "missing list")
			assert(not ctx.schema.validate(nil), "non-table")
		end,
	},
	{
		name = "itemdata defaults carry the inventory metadata fields",
		run = function(ctx)
			for id, def in pairs(ctx.items) do
				assert(def.rarity == "Common" or type(def.rarity) == "string", "rarity " .. id)
				assert(type(def.tradeable) == "boolean", "tradeable " .. id)
				assert(def.width >= 1 and def.width % 1 == 0, "width " .. id)
				assert(def.height >= 1 and def.height % 1 == 0, "height " .. id)
				assert(type(def.canRotate) == "boolean", "canRotate " .. id)
				assert(def.maxStack >= 1 and def.maxStack % 1 == 0, "maxStack " .. id)
				assert(def.Type ~= "Tool" or def.maxStack == 1, "tools never stack " .. id)
				assert(def.maxStack <= 99, "maxStack ceiling " .. id)
				assert(
					ctx.items.Wood.maxStack == 10 and ctx.items.BanditCoin.maxStack == 99,
					"explicit placement stacks"
				)
			end
		end,
	},
}

return cases
