--!strict
-- Test fixture: the REAL InventoryGate on a REAL LedgerStore, LedgerGridOps and ItemLedger rules, for suites that
-- only want "a gate" and use plain tables as players. Not a test file.
--   wrap({ gate, ItemLedger, LedgerStore, LedgerGridOps, EquipmentCore, ItemRules }) -> InventoryGate-like module
-- `new(ctx)` fills in ctx.store and ctx.ops. In the game only the Port creates a record (Port.replace); here the
-- first plan of a player does it, unless gate.leave(player) was called. Extra members of a fixture gate:
--   store                    the LedgerStore
--   bulk                     its bulk half (stash only), which commits past the gate as in the Port
--   join(player), leave(player)
--   mark(player)             a value that changes with every accepted change and with nothing else
--   seed(player, entries)    grants carried entries as given ({ instanceId, itemId, quantity, secured, x, y,
--                            rotated?, attributes? }), also ones the grid code never makes (secured stacks)
--   refuse                   set to { [rule name] = function } to replace ledger rules from now on
-- ctx.equipmentCore replaces the default slot rules, ctx.rawOps the translator; ctx.attributeRules adds item rules.
local Fixture = {}

local NOBODY = {}

local function wrapNew(mods: any, ctx: any): any
	if ctx.store ~= nil then
		return mods.gate.new(ctx)
	end
	local temporary = 0
	local real = mods.ItemLedger.makeRules({
		gridInventory = ctx.gridInventory,
		equipmentCore = ctx.equipmentCore or mods.EquipmentCore,
		itemRules = mods.ItemRules,
		defs = ctx.defs,
		attributeRules = ctx.attributeRules,
		containers = {
			carried = {
				width = ctx.width or mods.gate.DEFAULT_WIDTH,
				height = ctx.height or mods.gate.DEFAULT_HEIGHT,
				requirePlaced = true,
			},
			stash = {},
		},
	})
	local gate: any
	local rules: any = {}
	for name, rule in real do
		rules[name] = function(...: any): ...any
			return (gate.refuse[name] or rule)(...)
		end
	end
	local store, bulk = mods.LedgerStore.new({
		ledger = mods.ItemLedger,
		rules = rules,
		newId = ctx.newId,
		bulkRules = mods.ItemLedger.makeStashRules(rules, ctx.defs),
	})
	local full = table.clone(ctx)
	full.store = store
	full.ops = ctx.rawOps
		or mods.LedgerGridOps.new({
			ledger = mods.ItemLedger,
			newId = function(): string
				temporary += 1
				return "temp" .. temporary
			end,
		})
	gate = mods.gate.new(full)
	gate.store = store
	gate.bulk = bulk
	gate.refuse = {}
	local gone: { [any]: boolean } = {}
	function gate.join(player: any)
		if store.record(player) == nil and not gone[player] then
			assert(store.restore(player, mods.ItemLedger.new()))
		end
	end
	function gate.leave(player: any)
		gone[player] = true
		store.forget(player)
	end
	function gate.mark(player: any): any
		gate.join(player)
		return store.record(player) or NOBODY
	end
	function gate.seed(player: any, entries: { any })
		gate.join(player)
		local ops = {}
		for _, entry in entries do
			local op = table.clone(entry)
			op.op, op.location = "grant", "carried"
			table.insert(ops, op)
		end
		local token, code, reason = store.plan(player, ops)
		assert(token ~= nil, "seed refused: " .. tostring(code) .. " " .. tostring(reason))
		assert(store.commit(player, token))
	end
	for _, name in
		{ "plan", "planExchange", "planClear", "planEquipment", "planStash", "planAttributes", "layout" }
	do
		local run = gate[name]
		gate[name] = function(player: any, ...: any): ...any
			gate.join(player)
			return run(player, ...)
		end
	end
	return gate
end

function Fixture.wrap(mods: any): any
	local module = table.clone(mods.gate)
	module.new = function(ctx: any): any
		return wrapNew(mods, ctx)
	end
	return module
end

return Fixture
