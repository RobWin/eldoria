--!strict
-- Roblox adapter of RealmPlan: reads the markers of a realm place and computes the plan once per server, so
-- ExpeditionWorld, EldoriaLootChests and EldoriaServer see the same starts, camps and extraction points.
-- Never yields and never throws: after an error the plan is empty and callers use the raw markers. Loot stays
-- fail closed: the container -> guard links are read first, outside the plan build, and survive a failed build
-- (no camps, so guarded loot stays locked). If even they cannot be read, plan.unknownGuards is set and
-- RealmLayout.guardOf reports every container as guarded.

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

-- The attribute as a usable id: a non-empty string, else nil.
local function textAttribute(instance: any, name: string): string?
	local value = instance:GetAttribute(name)
	return if type(value) == "string" and value ~= "" then value else nil
end

-- The guard id of a loot container: its own GuardSite attribute, else the name of the first ancestor that is
-- the site of a guard camp. Nil = not guarded.
local function guardOf(instance: any, sites: { [string]: boolean }): string?
	local own = textAttribute(instance, "GuardSite")
	if own ~= nil then
		return own
	end
	local ancestor = instance.Parent
	while ancestor ~= nil do
		if sites[ancestor.Name] then
			return ancestor.Name
		end
		ancestor = ancestor.Parent
	end
	return nil
end

-- Placeholder guard id of every container when the guard links could not be read. No camp has this id, so no
-- camp can ever clear it.
local UNKNOWN_GUARD = "\0unknown guard site"

-- The SpawnPoint parts directly below a camp marker: hand placed enemy places of a guard camp.
local function spawnPoints(instance: any): { any }
	local out = {}
	for _, child in ipairs(instance:GetChildren()) do
		if child.Name == "SpawnPoint" and child:IsA("BasePart") then
			table.insert(out, spotOf({ instance = child, position = child.Position }))
		end
	end
	return out
end

-- Step 1, outside the plan build: the camp markers and the container -> guard id links. Reads the markers once.
local function readGuards(): {
	camps: { any },
	containers: { any },
	guards: { [any]: string },
	sites: { [string]: boolean },
}
	local camps = {}
	local sites: { [string]: boolean } = {}
	for _, marker in ipairs(RealmWorld.enemyCamps()) do
		local camp = spotOf(marker)
		camp.boss = marker.instance:GetAttribute("Boss") == true
		camp.guard = textAttribute(marker.instance, "GuardSite")
		camp.guardKind = textAttribute(marker.instance, "GuardKind")
		camp.points = spawnPoints(marker.instance)
		camp.mob, camp.problems = RealmPlan.mobOverrides(function(name: string): any
			return marker.instance:GetAttribute(name)
		end)
		local radius = marker.instance:GetAttribute("GuardRadius")
		camp.radius = if type(radius) == "number" then radius else nil
		if camp.guard ~= nil then
			sites[camp.guard] = true
		end
		table.insert(camps, camp)
	end
	local containers = spots(RealmWorld.lootContainers())
	local guards: { [any]: string } = {}
	for _, container in ipairs(containers) do
		container.guard = guardOf(container.instance, sites)
		if container.guard ~= nil then
			guards[container.instance] = container.guard
		end
	end
	return { camps = camps, containers = containers, guards = guards, sites = sites }
end

-- The EnemyPatrol markers as ways: one per value of the attribute Route, its points by Order (then by name).
local function readPatrols(): { any }
	local byName: { [string]: any } = {}
	local out = {}
	for _, marker in ipairs(RealmWorld.patrolPoints()) do
		local instance = marker.instance
		local name = textAttribute(instance, "Route") or instance.Name
		local patrol = byName[name]
		if patrol == nil then
			patrol = { name = name, points = {}, loop = false, boss = false }
			byName[name] = patrol
			table.insert(out, patrol)
		end
		local point = spotOf(marker)
		local order = instance:GetAttribute("Order")
		point.order = if type(order) == "number" and order == order then order else 0
		point.name = instance.Name
		table.insert(patrol.points, point)
		patrol.loop = patrol.loop or instance:GetAttribute("Loop") == true
		patrol.boss = patrol.boss or instance:GetAttribute("Boss") == true
		patrol.guardKind = patrol.guardKind or textAttribute(instance, "GuardKind")
	end
	for _, patrol in ipairs(out) do
		table.sort(patrol.points, function(a, b)
			return if a.order ~= b.order then a.order < b.order else a.name < b.name
		end)
	end
	table.sort(out, function(a, b)
		return a.name < b.name
	end)
	return out
end

-- Step 2, inside the plan build: everything else the plan needs.
local function readInput(read: any): RealmPlan.Input
	local extraction = {}
	for _, point in ipairs(RealmWorld.freeExtractionPoints()) do
		table.insert(extraction, { x = point.x, y = point.position.Y, z = point.z, instance = point.host })
	end
	local fallback = {}
	for _, zone in ipairs(RealmWorld.spawnZones()) do
		table.insert(fallback, { x = zone.x, y = 0, z = zone.z })
	end
	return {
		containers = read.containers,
		starts = spots(RealmWorld.runStarts()),
		camps = read.camps,
		patrols = readPatrols(),
		extraction = extraction,
		fallbackStarts = fallback,
		bounds = RealmWorld.mapBounds(),
	}
end

-- Reads the place again on every call (bake tool); the game uses get().
function RealmLayout.compute(): RealmPlan.Plan
	local began = os.clock()
	local readOk, read = pcall(readGuards)
	if not readOk then
		-- Fail closed: no camps, and every container counts as guarded (RealmLayout.guardOf).
		warn("[RealmLayout] guard links unreadable, all loot stays locked: " .. tostring(read))
		return { starts = {}, camps = {}, extraction = {}, guards = {}, problems = {}, unknownGuards = true }
	end
	local ok, result = pcall(function()
		return RealmPlan.build(readInput(read), GroundProbe)
	end)
	if not ok then
		-- Fail closed: no camps, but the guard links stay, so guarded containers match no camp and stay locked.
		warn("[RealmLayout] failed, using the raw markers: " .. tostring(result))
		return {
			starts = {},
			camps = {},
			extraction = {},
			guards = read.guards,
			problems = {},
			sites = read.sites,
		}
	end
	local plan: RealmPlan.Plan = result
	plan.sites = read.sites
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
	local guardCamps, linked = {}, 0
	local counted: { [string]: boolean } = {}
	for _, camp in ipairs(plan.camps) do
		if camp.guard ~= nil then
			table.insert(guardCamps, string.format("%s (%d)", camp.guard, #camp.containers))
			linked += if counted[camp.guard] then 0 else #camp.containers
			counted[camp.guard] = true
		end
	end
	if #guardCamps > 0 then
		print(
			string.format(
				"[RealmLayout] %d guard camps with %d linked containers: %s",
				#guardCamps,
				linked,
				table.concat(guardCamps, ", ")
			)
		)
	end
	for _, problem in ipairs(plan.problems) do
		warn("[RealmLayout] " .. problem)
	end
	return plan
end

-- The guard id of a loot container instance of this realm, nil = never guarded. Pure. If the guard links could
-- not be read (plan.unknownGuards) every container is guarded by an id no camp has, so it stays locked.
function RealmLayout.guardOf(plan: RealmPlan.Plan, instance: any): string?
	if plan.unknownGuards == true then
		return UNKNOWN_GUARD
	end
	return plan.guards[instance]
end

local function isBelow(instance: any, root: any): boolean
	local at = instance
	while at ~= nil do
		if at == root then
			return true
		end
		at = at.Parent
	end
	return false
end

-- The guard id of everything the server puts into a house (or another structure without an own LootContainer marker),
-- nil = never guarded. Looked up in this order: the house's own GuardSite, the house itself or its first ancestor that
-- is a guarded site, then the guards of the LootContainer markers in the house: below it, or `contains(marker)`, because
-- the villages keep their markers in a folder beside the houses. Fail closed: unread links, an error, or two different
-- guards in one house give an id no camp has, so the loot stays locked.
function RealmLayout.guardOfHouse(
	plan: RealmPlan.Plan,
	house: any,
	contains: ((marker: any) -> boolean)?
): string?
	local sites = plan.sites
	if plan.unknownGuards == true or sites == nil then
		return UNKNOWN_GUARD
	end
	local ok, guard = pcall(function(): string?
		local found = guardOf(house, sites)
		if textAttribute(house, "GuardSite") == nil and sites[house.Name] then
			found = house.Name
		end
		for marker, id in pairs(plan.guards) do
			if id ~= found and (isBelow(marker, house) or (contains ~= nil and contains(marker))) then
				if found ~= nil then
					return UNKNOWN_GUARD
				end
				found = id
			end
		end
		return found
	end)
	return if ok then guard else UNKNOWN_GUARD
end

-- The `contains` of guardOfHouse for a house with a footprint: does the marker stand in it?
function RealmLayout.inHouse(frame: any, footprint: any, marker: any): boolean
	local at = frame:PointToObjectSpace(marker:GetPivot().Position)
	return math.abs(at.X) <= footprint.X / 2 and math.abs(at.Z) <= footprint.Z / 2 and math.abs(at.Y) < 30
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
