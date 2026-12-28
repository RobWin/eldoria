-- Run: lune run tests/studio-tools/housecontainers.test.luau
-- Dry run of src/server/HouseContainers.luau on houses built from the real house data, turned and moved.
-- Not covered: looks, prompts, replication, physics and the tweens of the running game.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("housecontainers")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")

local function method(class: string, name: string, run: any)
	roblox.implementMethod(class, name, run)
end
local function pivotOf(inst: any): any
	if inst:IsA("BasePart") then
		return inst.CFrame
	end
	return inst.PrimaryPart.CFrame * inst.PrimaryPart.PivotOffset
end
method("Model", "GetPivot", pivotOf)
method("BasePart", "GetPivot", pivotOf)
method("Instance", "GetAttributeChangedSignal", function()
	return { Connect = function() end }
end)
method("Workspace", "GetPartBoundsInBox", function()
	return {}
end)
local tagged = {}
method("CollectionService", "GetTagged", function()
	return table.clone(tagged)
end)

local function pure(path: string, modules: any?): any
	return luau.load(fs.readFile(path), {
		debugName = path,
		environment = {
			script = { Parent = modules or {} },
			require = function(m)
				return m
			end,
		},
		injectGlobals = true,
	})()
end
local pieces = pure("src/shared/Eldoria/HousePieces.luau")
local layout = pure("src/shared/Eldoria/HouseLayout.luau", { HousePieces = pieces })
local data = pure("tools/studio/vr_woodhouse_data.luau")

local attached, guardCalls, printed, sites = {}, {}, {}, {}
local modules = {
	ContainerAccess = {
		register = function(model, site)
			table.insert(sites, { model = model, site = site })
		end,
	},
	LootContainerService = {
		attach = function(spec)
			table.insert(attached, spec)
			return function() end
		end,
	},
	RealmLayout = {
		guardOfHouse = function(plan, house, contains)
			table.insert(guardCalls, { plan = plan, house = house, contains = contains })
			return if house.Name == "guarded" then "Site" else nil
		end,
		-- As in RealmLayout.
		inHouse = function(frame, footprint, marker)
			local at = frame:PointToObjectSpace(marker:GetPivot().Position)
			return math.abs(at.X) <= footprint.X / 2
				and math.abs(at.Z) <= footprint.Z / 2
				and math.abs(at.Y) < 30
		end,
	},
}
local services = {
	CollectionService = place:GetService("CollectionService"),
	ReplicatedStorage = { Eldoria = { HouseLayout = layout, HousePieces = pieces } },
}
local environment = {
	game = {
		GetService = function(_, name)
			return services[name]
		end,
	},
	workspace = workspace,
	script = { Parent = modules },
	require = function(m)
		return m
	end,
	typeof = function(v)
		return typeof(v)
	end,
	Instance = Instance,
	CFrame = CFrame,
	Vector3 = Vector3,
	Vector2 = roblox.Vector2,
	Color3 = roblox.Color3,
	Enum = Enum,
	OverlapParams = {
		new = function()
			return {}
		end,
	},
	task = { wait = function() end },
	print = function(text)
		table.insert(printed, text)
	end,
}
local function server(name)
	return luau.load(fs.readFile("src/server/" .. name .. ".luau"), {
		debugName = name,
		environment = environment,
		injectGlobals = true,
	})()
end
modules.ContainerUse = server("ContainerUse")
local containers = server("HouseContainers")

local function vec(list)
	return Vector3.new(list[1], list[2], list[3])
end
local function part(name, size, cframe, parent)
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame, p.Parent = name, size, cframe, parent
	return p
end

-- The parts of vr_woodhouses.assemble that the server reads.
local function makeHouse(id, frame, name)
	local house = data.houses[id]
	local model = Instance.new("Model")
	model.Name = name or "house"
	local foundation = part("Foundation", Vector3.new(10, 4, 10), frame * CFrame.new(0, -2, 0), model)
	foundation.PivotOffset = CFrame.new(0, 2, 0)
	model.PrimaryPart = foundation
	model:SetAttribute("House", id)
	model:SetAttribute("Footprint", Vector3.new(house.footprint[1], house.height, house.footprint[2]))
	model:SetAttribute("ChestSpot", vec(house.chestSpot))
	local collision = Instance.new("Folder")
	collision.Name = "Collision"
	collision.Parent = model
	for _, box in house.boxes do
		local at = if box.xAxis
			then CFrame.fromMatrix(vec(box.position), vec(box.xAxis), vec(box.yAxis))
			else CFrame.new(vec(box.position))
		part(box.name, vec(box.size), frame * at, collision)
	end
	local openables = Instance.new("Folder")
	openables.Name = "Openables"
	openables.Parent = model
	for _, openable in house.openables do
		local one = Instance.new("Model")
		one.Name = openable.id
		one:SetAttribute("OpenAngle", openable.openAngle)
		part(
			"Collider",
			vec(openable.collider.size),
			frame * CFrame.new(vec(openable.collider.position)),
			one
		)
		for _, leaf in openable.leaves do
			local width = openable.collider.size[1] / #openable.leaves
			local hinge = frame * CFrame.fromMatrix(vec(leaf.position), vec(leaf.hingeX), vec(leaf.hingeY))
			local side = if leaf.position[1] < openable.collider.position[1] then 0.5 else -0.5
			local middle =
				Vector3.new(leaf.position[1] + width * side, openable.collider.position[2], leaf.position[3])
			local p = part(leaf.name, Vector3.new(width, 5, 0.3), frame * CFrame.new(middle), one)
			p:SetAttribute("HingeSign", leaf.hingeSign)
			local attachment = Instance.new("Attachment")
			attachment.Name = "Hinge"
			attachment.CFrame = p.CFrame:ToObjectSpace(hinge)
			attachment.Parent = p
		end
		one.Parent = openables
		table.insert(tagged, one)
	end
	model.Parent = workspace
	return model
end

local function run(chests)
	table.clear(attached)
	table.clear(guardCalls)
	containers.place({
		chests = chests or {},
		plan = function()
			return "plan"
		end,
		roll = function()
			return {}
		end,
		seed = 11,
	})
	return workspace:FindFirstChild("HouseContainers")
end

check("no houses: nothing is made", run() == nil)

local frames, houses, ids = {}, {}, {}
for id in data.houses do
	table.insert(ids, id)
end
table.sort(ids)
for index, id in ids do
	frames[id] = CFrame.new(index * 200, 40 + index, -index * 90) * CFrame.Angles(0, math.rad(index * 47), 0)
	houses[id] = makeHouse(id, frames[id], if index == 1 then "guarded" else nil)
end
local function houseAt(position)
	for id, frame in frames do
		if (frame.Position - position).Magnitude < 60 then
			return id
		end
	end
	return nil
end

local spotA = vec(data.houses["house-a"].chestSpot)
local markerChest = frames["house-a"]:PointToWorldSpace(Vector3.new(-3, 0.5, 0))
local folder = run({ markerChest })
local usable, plain = {}, 0
for _, model in folder:GetChildren() do
	if model:HasTag("EldoriaOpenable") then
		table.insert(usable, model)
	else
		plain += 1
	end
end
check("every house gets containers", #usable >= 6 and #usable <= 18 and #attached == #usable)
check("furnishings without tag or prompt", plain >= 9)
check("the guard is asked once per house with the plan", #guardCalls == 6 and guardCalls[1].plan == "plan")

local perHouse, bad = {}, {}
local function fail(text)
	table.insert(bad, text)
end
local function near(a, b, limit)
	return (a - b).Magnitude < limit
end
for _, model in folder:GetChildren() do
	local id = houseAt(model.WorldPivot.Position)
	if id == nil then
		fail(model.Name .. " is outside of all houses")
		continue
	end
	local frame, house = frames[id], data.houses[id]
	local container = model:HasTag("EldoriaOpenable")
	local label = id .. " " .. model.Name
	local parts = {}
	for _, child in model:GetChildren() do
		table.insert(parts, child)
		local at = frame:PointToObjectSpace(child.CFrame.Position)
		if math.abs(at.X) > house.footprint[1] / 2 or math.abs(at.Z) > house.footprint[2] / 2 then
			fail(label .. "." .. child.Name .. " outside")
		end
		if at.Y < house.chestSpot[2] or at.Y > house.chestSpot[2] + 7 then
			fail(label .. "." .. child.Name .. " height")
		end
		for _, box in house.boxes do
			if box.xAxis == nil then
				local p, s = box.position, box.size
				if
					math.abs(at.X - p[1]) < s[1] / 2
					and math.abs(at.Y - p[2]) < s[2] / 2
					and math.abs(at.Z - p[3]) < s[3] / 2
				then
					fail(label .. "." .. child.Name .. " in " .. box.name)
				end
			end
		end
		local leaf = string.sub(child.Name, 1, 4) == "Leaf"
		if not child.Anchored or child.CanCollide ~= (container and not leaf) then
			fail(label .. "." .. child.Name .. " flags")
		end
		if leaf then
			-- The same turn or slide as openedCFrame in EldoriaDoors.client.luau.
			local hinge = child:FindFirstChild("Hinge").CFrame
			local slide = child:GetAttribute("SlideDistance")
			local angle = math.rad(model:GetAttribute("OpenAngle") * child:GetAttribute("HingeSign"))
			local move = if slide then CFrame.new(0, 0, slide) else CFrame.Angles(0, angle, 0)
			local open =
				model.WorldPivot:ToObjectSpace(child.CFrame * hinge * move * hinge:Inverse()).Position
			local closed = model.WorldPivot:ToObjectSpace(child.CFrame).Position
			if model.Name == "drawers" then
				if not near(open - closed, Vector3.new(0, 0, 1.2), 0.01) then
					fail(label .. " drawer does not come out to the front")
				end
			elseif model.Name == "cupboard" then
				if open.Z < closed.Z + 0.5 or math.abs(open.Y - closed.Y) > 0.01 then
					fail(label .. " door does not open to the front")
				end
			elseif open.Y < closed.Y + 0.5 or open.Z > closed.Z then
				fail(label .. " lid does not lift")
			end
		end
	end
	if #parts > 8 then
		fail(label .. " has " .. #parts .. " parts")
	end
	if container then
		perHouse[id] = (perHouse[id] or 0) + 1
		local site = nil
		for _, one in sites do -- Lune gives every access a new userdata, so it is no table key
			site = if one.model == model then one.site else site
		end
		if not site or not site.house or not near(site.house.frame.Position, frame.Position, 0.01) then
			fail(label .. " is not registered with its house")
		else
			local stand = site.frame * Vector3.new(0, 0, site.size.Z / 2 + 1)
			local at, room = frame:PointToObjectSpace(stand), site.house.room
			if at.X < room.x0 or at.X > room.x1 or at.Z < room.z0 or at.Z > room.z1 then
				fail(label .. " cannot be used from its front")
			end
		end
		if model:GetAttribute("Open") ~= false or model:GetAttribute("Doorway") ~= false then
			fail(label .. " attributes")
		end
	end
end
for id in data.houses do
	if (perHouse[id] or 0) < 1 or perHouse[id] > 3 then
		fail(id .. " has " .. tostring(perHouse[id]) .. " containers")
	end
end
check(
	"pieces stand inside, free of the house, and open the right way: " .. table.concat(bad, "; "),
	#bad == 0
)

local clear, guarded = true, 0
for _, model in folder:GetChildren() do
	for _, child in model:GetChildren() do
		for _, chest in { markerChest, frames["house-a"]:PointToWorldSpace(spotA) } do
			local d = child.CFrame.Position - chest
			clear = clear and not (math.abs(d.X) < 2.35 and math.abs(d.Z) < 1.6 and math.abs(d.Y) < 3)
		end
	end
end
check("the standing chest and the chest spot stay free", clear)
for _, spec in attached do
	check("container of " .. spec.label, spec.container == spec.prompt.Parent.Parent)
	guarded += if spec.guard == "Site" then 1 else 0
	local prompt = spec.prompt
	check(
		"prompt of " .. spec.label,
		prompt.ActionText == "Search" and prompt.Enabled == false and not spec.isOpen()
	)
	prompt.Parent.Parent:SetAttribute("Open", true)
	check("open lid of " .. spec.label, spec.isOpen())
end
check("the guard reaches exactly the containers of its house", guarded == perHouse["house-a"])
local inside = part("Marker", Vector3.one, frames["house-b"] * CFrame.new(2, 1, 2), workspace)
local answers = 0
for _, call in guardCalls do
	answers += if call.contains(inside) then 1 else 0
end
check("a marker belongs to the house it stands in", answers == 1)

folder.Parent = nil
for index = 1, 54 do
	makeHouse(ids[index % 6 + 1], CFrame.new(5000 + index * 100, 10, 0))
end
run()
check("server cap", #attached <= 150 and #attached > 100)
check(
	"one line per start",
	#printed == 2 and string.find(printed[2], "in 60 houses (1 guarded, 0 unreadable)", 1, true)
)

finish()
