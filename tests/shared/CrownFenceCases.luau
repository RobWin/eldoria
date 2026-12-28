--!strict
-- Tests for the generated Crown fence kit data (tools/studio/crown_fence_data.luau): jump-derived heights, one collider per straight fence run, one openable
-- record per gate with a free opening, box names that HouseLayout cannot read as a room, and the grid of the example compositions. No Studio execution.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 0.001
end

local function top(box: any): number
	return box.position[2] + box.size[2] / 2
end

local function extent(box: any): (number, number)
	return box.position[1] - box.size[1] / 2, box.position[1] + box.size[1] / 2
end

local function allBoxes(module: any): { any }
	local list = table.clone(module.boxes)
	for _, openable in ipairs(module.openables or {}) do
		table.insert(list, openable.collider)
	end
	return list
end

local SEGMENTS: { [string]: number } = {
	["wall-low"] = 1,
	fence = 1,
	["wall-high"] = 2,
	["fence-high"] = 2,
	gate = 2,
	["gate-arched"] = 2,
	["wall-corner"] = 3,
	["fence-high-half"] = 1,
	["fence-corner"] = 3,
}
local WIDE: { [string]: boolean } =
	{ ["wall-high"] = true, ["fence-high"] = true, gate = true, ["gate-arched"] = true }

local GATES: { [string]: { leaves: number, clear: number } } =
	{ gate = { leaves = 1, clear = 8 }, ["gate-arched"] = { leaves = 2, clear = 12 } }

local cases: { Case } = {
	{
		name = "crown fence: nine modules, each with a distinct asset id and the right number of 8 stud segments",
		run = function(s)
			local count, seen = 0, {}
			for name, module in pairs(s.fenceKit.modules) do
				count += 1
				check(module.asset == "env-crownfence-" .. name, name .. ": asset id")
				check(not seen[module.asset], name .. ": duplicate asset")
				seen[module.asset] = true
				check(#module.cells == SEGMENTS[name], name .. ": segments")
			end
			check(count == 9, "nine modules, got " .. count)
			check(near(s.fenceKit.grid.segment, 8), "segment is 8 studs")
		end,
	},
	{
		name = "crown fence: jump limits come from the race multipliers: low pieces are jumpable, high pieces cannot be cleared even from a low piece",
		run = function(s)
			local jump = s.fenceKit.jump
			check(near(jump.baseHeight, 7.2) and near(jump.cap, 1.2), "base height and cap")
			check(near(jump.maxHeight, 7.2 * 1.2 * 1.2), "highest jump at the cap")
			check(jump.minHeight < 5.21 and jump.minHeight > 5.19, "slowest race jumps about 5.2 studs")
			check(
				jump.lowLimit <= 3.8 + 0.001 and jump.lowLimit <= 0.75 * jump.minHeight + 0.001,
				"low limit"
			)
			check(
				jump.highMin >= jump.maxHeight + jump.lowLimit,
				"high minimum beats the highest jump from the top of a low piece"
			)
			check(jump.highMin >= 15, "high minimum is at least 15")
			for name, module in pairs(s.fenceKit.modules) do
				local highest, lowest = 0, math.huge
				for _, box in ipairs(allBoxes(module)) do
					highest = math.max(highest, top(box))
					lowest = math.min(lowest, top(box))
				end
				if module.kind == "low" then
					check(highest <= jump.lowLimit + 0.001, name .. ": low piece too tall")
				else
					check(module.kind == "high", name .. ": kind")
					check(lowest >= jump.highMin - 0.001, name .. ": high piece can be cleared")
				end
			end
		end,
	},
	{
		name = "crown fence: a straight fence is ONE solid box, the fence corner TWO, and no box of the kit is named wall or floor",
		run = function(s)
			for name, module in pairs(s.fenceKit.modules) do
				if string.sub(name, 1, 5) == "fence" then
					local want = if name == "fence-corner" then 2 else 1
					check(#module.boxes == want, name .. ": collider count")
				end
				for _, box in ipairs(module.boxes) do
					check(
						string.sub(box.name, 1, 4) ~= "wall" and string.sub(box.name, 1, 5) ~= "floor",
						name .. ": box name " .. box.name
					)
					check(not module.house, name .. " is not a House")
				end
			end
		end,
	},
	{
		name = "crown fence: every collider stays inside the footprint and out of the empty corner segment",
		run = function(s)
			for name, module in pairs(s.fenceKit.modules) do
				local w, d = 0, 0
				for _, cell in ipairs(module.cells) do
					w, d = math.max(w, cell[1] + 1), math.max(d, math.abs(cell[2]) + 1)
				end
				for _, box in ipairs(allBoxes(module)) do
					local x0, x1 = extent(box)
					check(
						x0 >= -w * 4 - 0.001 and x1 <= w * 4 + 0.001,
						name .. ": " .. (box.name or "closed leaf") .. " x"
					)
					check(
						math.abs(box.position[3]) + box.size[3] / 2 <= d * 4 + 0.001,
						name .. ": " .. (box.name or "closed leaf") .. " depth"
					)
					-- occupied segments only: no box may overlap an empty segment of the w x d rectangle (data frame: z = -y)
					local z0, z1 = box.position[3] - box.size[3] / 2, box.position[3] + box.size[3] / 2
					for i = 0, w - 1 do
						for j = 0, d - 1 do
							local occupied = false
							for _, cell in ipairs(module.cells) do
								occupied = occupied or (cell[1] == i and math.abs(cell[2]) == j)
							end
							if not occupied then
								local cx0, cx1 = (i - w / 2) * 8, (i - w / 2) * 8 + 8
								local cz0, cz1 = (d / 2 - j - 1) * 8, (d / 2 - j) * 8
								check(
									not (
											x0 < cx1 - 0.001
											and x1 > cx0 + 0.001
											and z0 < cz1 - 0.001
											and z1 > cz0 + 0.001
										),
									name .. ": " .. (box.name or "closed leaf") .. " in an empty segment"
								)
							end
						end
					end
					check(
						box.position[2] - box.size[2] / 2 >= -0.001,
						name .. ": " .. (box.name or "closed leaf") .. " below the ground"
					)
				end
			end
		end,
	},
	{
		name = "crown fence: the wooden corner has the segments and line edges of the stone corner, so one can replace the other",
		run = function(s)
			local wood, stone = s.fenceKit.modules["fence-corner"], s.fenceKit.modules["wall-corner"]
			check(#wood.edges == #stone.edges, "edge count")
			for i, cell in ipairs(stone.cells) do
				check(wood.cells[i][1] == cell[1] and wood.cells[i][2] == cell[2], "cell " .. i)
			end
			for i, edge in ipairs(stone.edges) do
				local other = wood.edges[i]
				check(other.side == edge.side, "edge side " .. i)
				check(other.cell[1] == edge.cell[1] and other.cell[2] == edge.cell[2], "edge cell " .. i)
			end
		end,
	},
	{
		name = "crown fence: each gate has exactly one openable record with Leaf1 (and Leaf2), a free opening and no lintel",
		run = function(s)
			for name, want in pairs(GATES) do
				local module = s.fenceKit.modules[name]
				check(#module.openables == 1, name .. ": one openable record")
				local openable = module.openables[1]
				check(#openable.leaves == want.leaves, name .. ": leaf count")
				for i, leaf in ipairs(openable.leaves) do
					check(leaf.name == "Leaf" .. i and leaf.mesh == leaf.name, name .. ": leaf name")
					check(leaf.asset == module.asset, name .. ": the leaves are meshes of the gate asset")
					check(
						leaf.hingeSign == (if leaf.runsX == 1 then -1 else 1),
						name .. ": hinge sign follows the run"
					)
				end
				check(openable.clearWidth >= want.clear - 0.001, name .. ": clear width")
				local half = openable.clearWidth / 2
				for _, box in ipairs(module.boxes) do
					local x0, x1 = extent(box)
					check(
						x1 <= -half + 0.001 or x0 >= half - 0.001,
						name .. ": " .. box.name .. " stands in the opening"
					)
				end
				check(near(top(openable.collider), 15), name .. ": closed leaf collider 15 high")
			end
			check(#s.fenceKit.modules["gate-arched"].openables[1].leaves == 2, "double gate has two leaves")
		end,
	},
	{
		name = "crown fence: placements of the examples are on the 8 stud grid with known modules and a closed ring",
		run = function(s)
			local grid, modules = s.fenceKit.grid.segment, s.fenceKit.modules
			for label, composition in pairs(s.fenceKit.compositions) do
				for _, placement in ipairs(composition.placements) do
					local module = modules[placement.module]
					check(module, label .. ": unknown module " .. placement.module)
					check(placement.yaw % 90 == 0, label .. ": yaw")
					check(near(placement.position[2], 0), label .. ": ground")
					local wide = WIDE[placement.module] == true
					local square = placement.module == "wall-corner" or placement.module == "fence-corner"
					local alongX = square or (if placement.yaw % 180 == 0 then wide else false)
					local alongZ = square or (if placement.yaw % 180 ~= 0 then wide else false)
					check(near(placement.position[1] % grid, if alongX then 0 else grid / 2), label .. ": x")
					check(near(placement.position[3] % grid, if alongZ then 0 else grid / 2), label .. ": z")
				end
			end
			check(#s.fenceKit.compositions.yard.placements == 8, "yard ring has eight placements")
			local wooden = s.fenceKit.compositions.yardWood.placements
			check(#wooden == 9, "wooden yard has nine placements")
			for _, placement in ipairs(wooden) do
				local name = placement.module
				check(
					string.sub(name, 1, 5) == "fence" or string.sub(name, 1, 4) == "gate",
					"wooden yard: " .. name
				)
				check(modules[name].kind == "high", "wooden yard: low piece " .. name)
			end
			check(#s.fenceKit.compositions.line.placements == 5, "line has five placements")
		end,
	},
}

return cases
