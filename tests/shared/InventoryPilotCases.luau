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
	local snapshot = assert(s.protocol.validateServerMessage(raw), "valid fixture snapshot")
	assert(s.layout.invApplySnapshot(model, snapshot), "apply fixture snapshot")
	return model
end

return {
	{
		name = "inventory pilot fits the figure and comparison into supported safe landscape widths",
		run = function(s: any)
			for _, width in { 364, 448, 768 } do
				local wide = width >= 740
				local grid, figure, compare, figureH, stacked =
					s.state.characterLayout(width, 186, wide, 10, 6)
				assert(
					not stacked and figure - 108 >= 64 and figureH == 186,
					"visible figure between slot rails"
				)
				assert(compare >= 48 and grid >= 48, "space for full-sized actions and cells")
				local occupied = figure + compare + 6 + (if wide then grid + 6 else 0)
				assert(occupied == width - 20, "side-by-side views share safe content width")
			end
		end,
	},
	{
		name = "inventory pilot renders different and rotated footprints at authoritative cells",
		run = function(s: any)
			local model = s.layout.invNewModel()
			local raw = s.protocol.encodeSnapshot(6, 10, 6, {
				{ instanceId = "wood", itemId = "Wood", quantity = 7, x = 0, y = 1, w = 1, h = 1 },
				{
					instanceId = "sword",
					itemId = "IronSword",
					quantity = 1,
					x = 2,
					y = 3,
					w = 4,
					h = 2,
					rotated = true,
				},
			})
			local snapshot = assert(s.protocol.validateServerMessage(raw), "valid differently sized stacks")
			assert(s.layout.invApplySnapshot(model, snapshot), "apply rotated snapshot")
			local wood = s.state.stackRect(s.state.selected(model, "wood"), s.layout.footprintRect, 56, 6)
			local sword = s.state.stackRect(s.state.selected(model, "sword"), s.layout.footprintRect, 56, 6)
			assert(wood.x == 0 and wood.y == 62 and wood.w == 56 and wood.h == 56, "wood occupies one cell")
			assert(
				sword.x == 124 and sword.y == 186 and sword.w == 242 and sword.h == 118,
				"keep effective rotated size"
			)
		end,
	},
	{
		name = "inventory pilot uses stable owned IDs and explicitly equips into the compared slot",
		run = function(s: any)
			local m = fixture(s)
			local target, worn = s.state.target(m, s.core.CATEGORY_SLOTS.weapon)
			assert(
				target == "weapon2" and worn.instanceId == "worn",
				"compare with the occupied compatible slot"
			)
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
			local request = assert(
				s.protocol.validateCommand(command("first", "weapon2", true, false, 4)),
				"expected valid equip command"
			)
			assert(
				request.op == "equip"
					and request.id == "first"
					and request.slot == "weapon2"
					and request.rev == 4,
				"intent is pinned to the displayed item, slot and revision"
			)
			assert(command("other", "weapon2", true, false, 4) == nil, "reserved stack")
			assert(command("forged", "weapon2", true, false, 4) == nil, "unknown stack")
			assert(command("first", "weapon1", true, false, 4) == nil, "different slot from comparison")
			assert(command("first", "weapon2", false, false, 4) == nil, "closed view cannot send")
			assert(command("first", "weapon2", true, true, 4) == nil, "repeat while pending")
			assert(
				command("first", "weapon2", true, false, 5) == nil,
				"snapshot older than rejection revision"
			)
			assert(
				m.rev == 4 and #m.stacks == 2 and m.equipment[1].instanceId == "worn",
				"command planning must preserve the snapshot"
			)
		end,
	},
	{
		name = "inventory pilot drops a removed selection and distinguishes a Hub item from run loot",
		run = function(s: any)
			local m = fixture(s)
			assert(s.state.selected(m, "first").instanceId == "first", "selection by owned ID")
			local function apply(rev: number)
				local raw = s.protocol.encodeSnapshot(rev, 10, 6, {}, {})
				return s.layout.invApplySnapshot(
					m,
					assert(s.protocol.validateServerMessage(raw), "valid empty snapshot")
				)
			end
			assert(not apply(3) and s.state.selected(m, "first"), "old snapshot must keep selection")
			assert(apply(5) and s.state.selected(m, "first") == nil, "removed ID must clear selection")
			assert(s.state.ownership(false, "realm") == "carried", "realm items are carried")
			assert(s.state.ownership(false, "hub") == "hub", "Hub backpack is outside the run")
			assert(s.state.ownership(true, "realm") == "reserved", "reservation is distinct from extraction")
		end,
	},
}
