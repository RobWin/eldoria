--!strict
local function fixture(s: any): any
	local model = s.layout.invNewModel()
	local raw = s.protocol.encodeSnapshot(4, 10, 6, {
		{
			instanceId = "first",
			itemId = "IronSword",
			quantity = 1,
			x = 0,
			y = 0,
			w = 1,
			h = 1,
			rotated = false,
			secured = false,
		},
		{
			instanceId = "other",
			itemId = "IronSword",
			quantity = 1,
			x = 1,
			y = 0,
			w = 1,
			h = 1,
			rotated = false,
			secured = true,
		},
	}, {
		{ instanceId = "worn", itemId = "WoodenSword", slot = "weapon2" },
	})
	assert(s.layout.invApplySnapshot(model, assert(s.protocol.validateServerMessage(raw))))
	return model
end

return {
	{
		name = "inventory pilot uses stable owned IDs and explicitly equips into the compared slot",
		run = function(s: any)
			local m = fixture(s)
			local target, worn = s.state.target(m, s.core.CATEGORY_SLOTS.weapon)
			assert(target == "weapon2" and worn.instanceId == "worn")
			local function command(id: string, slot: string, open: boolean, pending: boolean, rev: number)
				return s.state.planEquip(
					m,
					id,
					slot,
					open,
					pending,
					rev,
					s.view,
					s.defs,
					s.core.CATEGORY_SLOTS
				)
			end
			local request = assert(s.protocol.validateCommand(command("first", "weapon2", true, false, 4)))
			assert(
				request.op == "equip"
					and request.id == "first"
					and request.slot == "weapon2"
					and request.rev == 4
			)
			assert(command("other", "weapon2", true, false, 4) == nil)
			assert(command("forged", "weapon2", true, false, 4) == nil)
			assert(command("first", "weapon1", true, false, 4) == nil)
			assert(command("first", "weapon2", false, false, 4) == nil)
			assert(command("first", "weapon2", true, true, 4) == nil)
			assert(command("first", "weapon2", true, false, 5) == nil)
			assert(m.rev == 4 and #m.stacks == 2 and m.equipment[1].instanceId == "worn")
		end,
	},
	{
		name = "inventory pilot drops a removed selection and distinguishes a Hub item from run loot",
		run = function(s: any)
			local m = fixture(s)
			assert(s.state.selected(m, "first").instanceId == "first")
			local function apply(rev: number)
				local raw = s.protocol.encodeSnapshot(rev, 10, 6, {}, {})
				return s.layout.invApplySnapshot(m, assert(s.protocol.validateServerMessage(raw)))
			end
			assert(not apply(3) and s.state.selected(m, "first"))
			assert(apply(5) and s.state.selected(m, "first") == nil)
			assert(s.state.ownership(false, "realm") == "carried")
			assert(s.state.ownership(false, "hub") == "hub")
			assert(s.state.ownership(true, "realm") == "reserved")
		end,
	},
}
