--!strict
-- Roblox adapter of RealmPlan: reads the markers of a realm place and computes the plan once per server, so
-- ExpeditionWorld, EldoriaLootChests and EldoriaServer see the same starts, camps and extraction points.
-- Never yields and never throws: after an error the plan is empty and callers use the raw markers.

local GroundProbe = require(script.Parent.GroundProbe)
local RealmPlan = require(script.Parent.RealmPlan)
local RealmWorld = require(script.Parent.RealmWorld)

local RealmLayout = {}

local memo: RealmPlan.Plan? = nil

local function spotOf(marker: any): any
	local at = marker.position
	return { x = at.X, y = at.Y, z = at.Z, instance = marker.instance }
end

local function spots(markers: { any }): { any }
	local out = {}
	for _, marker in ipairs(markers) do
		table.insert(out, spotOf(marker))
	end
	return out
end

local function readInput(): RealmPlan.Input
	local camps = {}
	for _, marker in ipairs(RealmWorld.enemyCamps()) do
		local camp = spotOf(marker)
		camp.boss = marker.instance:GetAttribute("Boss") == true
		table.insert(camps, camp)
	end
	local extraction = {}
	for _, point in ipairs(RealmWorld.freeExtractionPoints()) do
		table.insert(extraction, { x = point.x, y = point.position.Y, z = point.z, instance = point.host })
	end
	local fallback = {}
	for _, zone in ipairs(RealmWorld.spawnZones()) do
		table.insert(fallback, { x = zone.x, y = 0, z = zone.z })
	end
	return {
		containers = spots(RealmWorld.lootContainers()),
		starts = spots(RealmWorld.runStarts()),
		camps = camps,
		extraction = extraction,
		fallbackStarts = fallback,
		bounds = RealmWorld.mapBounds(),
	}
end

-- Reads the place again on every call (bake tool); the game uses get().
function RealmLayout.compute(): RealmPlan.Plan
	local began = os.clock()
	local ok, result = pcall(function()
		return RealmPlan.build(readInput(), GroundProbe)
	end)
	if not ok then
		warn("[RealmLayout] failed, using the raw markers: " .. tostring(result))
		return { starts = {}, camps = {}, extraction = {}, problems = {} }
	end
	local plan: RealmPlan.Plan = result
	local bosses = 0
	for _, camp in ipairs(plan.camps) do
		bosses += if camp.boss then 1 else 0
	end
	print(
		string.format(
			"[RealmLayout] %d starts, %d camps (%d boss), %d extraction points, %d problems in %.2f s",
			#plan.starts,
			#plan.camps,
			bosses,
			#plan.extraction,
			#plan.problems,
			os.clock() - began
		)
	)
	for _, problem in ipairs(plan.problems) do
		warn("[RealmLayout] " .. problem)
	end
	return plan
end

function RealmLayout.get(): RealmPlan.Plan
	local plan = memo or RealmLayout.compute()
	memo = plan
	return plan
end

-- Start zones for RealmRules.pickSpawn: exactly the plan's starts, else the given SpawnZones.
function RealmLayout.zones(plan: RealmPlan.Plan, spawnZones: { any }): { any }
	if #plan.starts == 0 then
		return spawnZones
	end
	local out = {}
	for _, start in ipairs(plan.starts) do
		table.insert(out, { x = start.x, z = start.z, radius = 0 })
	end
	return out
end

return RealmLayout
