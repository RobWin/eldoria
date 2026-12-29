-- Run: lune run tests/studio-tools/raceprops.test.luau
-- Dry run of tools/studio/wire_race_props.luau on tools/studio/race_props_data.luau with the client's openedCFrame formula
-- (src/client/EldoriaDoors.client.luau). Not covered: the real Studio import, the front direction in Studio (UNVERIFIED), looks, prompts, tweens.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Support = require("./support")
local check, finish = Support.runner("raceprops")

local CFrame, Vector3, Instance = roblox.CFrame, roblox.Vector3, roblox.Instance

local data = luau.load(
	fs.readFile("tools/studio/race_props_data.luau"),
	{ debugName = "RacePropsData", injectGlobals = true }
)()
local wire = luau.load(fs.readFile("tools/studio/wire_race_props.luau"), {
	debugName = "WireRaceProps",
	environment = {
		script = { Parent = { RacePropsData = data } },
		require = function(m: any): any
			return m
		end,
		CFrame = CFrame,
		Vector3 = Vector3,
		Instance = Instance,
	},
	injectGlobals = true,
})()

-- The client formula, and the lines of the client source that it must stay equal to.
local function openedCFrame(leaf: any, angle: number): CFrame
	local pivot = leaf.closed * leaf.hinge
	if leaf.slide then
		return pivot * CFrame.new(0, 0, leaf.slide) * leaf.hinge:Inverse()
	end
	return pivot * CFrame.Angles(0, math.rad(angle * leaf.sign), 0) * leaf.hinge:Inverse()
end
local client = fs.readFile("src/client/EldoriaDoors.client.luau")
check(
	"client formula text unchanged",
	string.find(client, "local pivot = leaf.closed * leaf.hinge", 1, true) ~= nil
		and string.find(client, "return pivot * CFrame.new(0, 0, leaf.slide) * leaf.hinge:Inverse()", 1, true) ~= nil
		and string.find(
			client,
			"return pivot * CFrame.Angles(0, math.rad(angle * leaf.sign), 0) * leaf.hinge:Inverse()",
			1,
			true
		) ~= nil
		and string.find(client, "sign = if sign == -1 then -1 else 1,", 1, true) ~= nil
		and string.find(client, 'slide = tonumber(descendant:GetAttribute("SlideDistance")),', 1, true)
			~= nil
)

local fv = Vector3.new(data.frontVector[1], data.frontVector[2], data.frontVector[3])
local function v3(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end
check("front is one declared constant", data.front == "-Z" and fv.Z == -1)

local frames = {
	CFrame.new(0, 0, 0),
	CFrame.new(310, 12, -80) * CFrame.Angles(0, math.rad(137), 0),
}
local seen = 0
local decoration: { [string]: boolean } = {}
for key, row in pairs(data.pieces) do
	if row.container == false then
		decoration[key] = true
		check(
			key .. ": decoration has no kind, label or leaves",
			row.kind == nil and row.label == nil and #row.leaves == 0 and #row.stand >= 1
		)
	else
		check(
			key .. ": label, kind, stand-ins",
			row.container == true
				and type(row.label) == "string"
				and row.label ~= ""
				and type(row.kind) == "string"
				and #row.stand >= 1
		)
	end
	check(key .. ": openable only with leaves", row.openable == (#row.leaves > 0))
	for _, frame in ipairs(frames) do
		local cframes, leafByName = {}, {}
		for i, leaf in ipairs(row.leaves) do
			-- an arbitrary importer pivot offset must not matter
			cframes[leaf.name] = frame
				* CFrame.new(v3(leaf.hinge) + Vector3.new(0.3 * i, -0.2, 0.1))
				* CFrame.Angles(0, 0, 0)
			leafByName[leaf.name] = leaf
		end
		local plan = wire.plan(row, frame, cframes)
		if row.container == false then
			check(
				key .. ": decoration plan has no attribute and no tag",
				next(plan.attributes) == nil and #plan.tags == 0 and #plan.stands >= 1
			)
		else
			check(
				key .. ": container attributes and tag",
				plan.attributes.Doorway == false
					and plan.attributes.ContainerKind == row.kind
					and table.find(plan.tags, "EldoriaPlacedContainer") ~= nil
					and (table.find(plan.tags, "EldoriaOpenable") ~= nil) == row.openable
			)
		end
		for _, stand in ipairs(plan.stands) do
			check(
				key .. ": stand-in is not a Collider",
				stand.name ~= "Collider" and string.sub(stand.name, 1, 6) == "Stand "
			)
		end
		for _, entry in ipairs(plan.leaves) do
			local leaf = leafByName[entry.name]
			seen += 1
			local closed = cframes[entry.name]
			local client_leaf = {
				closed = closed,
				hinge = entry.hinge,
				sign = if entry.sign == -1 then -1 else 1,
				slide = entry.slide,
			}
			local opened = openedCFrame(client_leaf, entry.angle or 0)
			local hingeWorld = (closed * entry.hinge).Position
			local hingeLocal = frame:PointToObjectSpace(hingeWorld)
			check(
				entry.name .. " of " .. key .. ": hinge world position is the data point",
				(hingeLocal - v3(leaf.hinge)).Magnitude < 1e-3
			)
			if leaf.mode == "lid" then
				check(key .. ": lid hinge on the side opposite the front", hingeLocal.Z * fv.Z < 0)
				local edgeWorld = frame:PointToWorldSpace(v3(leaf.edge))
				local moved = (opened * closed:Inverse()):PointToWorldSpace(edgeWorld)
				check(
					key .. ": lid lifts the front edge",
					moved.Y - edgeWorld.Y > 0.5 * math.abs(v3(leaf.edge).Z - v3(leaf.hinge).Z) * 0.5
				)
				-- the free edge ends up above its start and nearer to the hinge side than to the front
				check(
					key .. ": hinge point itself does not move",
					((opened * closed:Inverse()):PointToWorldSpace(hingeWorld) - hingeWorld).Magnitude < 1e-3
				)
				check(key .. ": lid sign is +1 for a front at -Z", leaf.sign == 1 and entry.sign == 1)
			elseif leaf.mode == "door" then
				local edgeWorld = frame:PointToWorldSpace(v3(leaf.edge))
				local moved = (opened * closed:Inverse()):PointToWorldSpace(edgeWorld)
				local frontWorld = frame:VectorToWorldSpace(fv)
				check(key .. ": door swings toward the front", (moved - edgeWorld):Dot(frontWorld) > 0)
			else
				local moved = (opened * closed:Inverse()):PointToWorldSpace(hingeWorld)
				local frontWorld = frame:VectorToWorldSpace(fv)
				check(
					key .. ": drawer moves toward the front",
					(moved - hingeWorld):Dot(frontWorld) > 0 and leaf.slide < 0
				)
			end
		end
	end
end
check("lids and doors are covered", seen >= 2 * 4)
-- exactly the table, the chair and the oven are decoration; every other row (also the beds and the rack) is a container
local expectedDecoration = { ["dwarf-table"] = true, ["dwarf-chair"] = true, ["dwarf-oven"] = true }
for key in pairs(expectedDecoration) do
	check(key .. " exists and is decoration", data.pieces[key] ~= nil and decoration[key] == true)
end
for key in pairs(decoration) do
	check(key .. " is an expected decoration", expectedDecoration[key] == true)
end
for _, key in { "dwarf-bed", "dwarf-bunk-bed", "dwarf-storage-rack" } do
	local r = data.pieces[key]
	check(
		key .. " is a search-only container",
		r ~= nil and r.container == true and r.openable == false and r.label ~= nil
	)
end
check(
	"bed and bunk bed use kind trunk, the rack kind rack",
	data.pieces["dwarf-bed"].kind == "trunk"
		and data.pieces["dwarf-bunk-bed"].kind == "trunk"
		and data.pieces["dwarf-storage-rack"].kind == "rack"
)

-- the generated data equals the specs of the built props (same hinge numbers as the mesh)
for key, row in pairs(data.pieces) do
	local path = "assets/specs/" .. row.asset .. ".json"
	if #row.leaves > 0 and fs.isFile(path) then
		local spec = serde.decode("json", fs.readFile(path))
		local w = spec.wiring
		check(
			key .. ": spec wiring equals the data",
			w ~= nil
				and w.key == key
				and w.kind == row.kind
				and #w.leaves == #row.leaves
				and w.frontStudio == data.front
				and math.abs(w.leaves[1].hinge[3] - row.leaves[1].hinge[3]) < 1e-3
				and w.leaves[1].sign == row.leaves[1].sign
		)
	end
end

-- apply() on a fake inserted model: names, attachment, attributes, tags, stand-ins inside the model
local row = data.pieces["orc-chest"]
local model = Instance.new("Model")
local body = Instance.new("MeshPart")
body.Name = "env-orc-prop-chest | MOD body"
body.Parent = model
local lid = Instance.new("MeshPart")
lid.Name = "env-orc-prop-chest | MOD Leaf Lid"
lid.Parent = model
local center = CFrame.new(50, row.bounds.size[2] / 2 + 5, 20)
local box: { any } = { center, v3(row.bounds.size) }
local pivot: { any } = { CFrame.identity }
roblox.implementMethod("Model", "GetBoundingBox", function(self: any)
	for _, child in ipairs(self:GetChildren()) do
		if string.sub(child.Name, 1, 6) == "Stand " then
			-- like Studio: stand-ins count into the bounding box, so a second apply would fail on a grown box
			return box[1], box[2] + Vector3.new(1, 1, 1)
		end
	end
	return box[1], box[2]
end)
roblox.implementMethod("Model", "GetPivot", function()
	return pivot[1]
end)
local tags: { [any]: { [string]: boolean } } = {}
local services = {
	CollectionService = {
		AddTag = function(_, inst: any, tag: string)
			tags[inst] = tags[inst] or {}
			tags[inst][tag] = true
		end,
		RemoveTag = function(_, inst: any, tag: string)
			if tags[inst] then
				tags[inst][tag] = nil
			end
		end,
	},
}
lid.CFrame = center
local ok, err = wire.apply(model, "orc-chest", services)
check("apply ok " .. tostring(err), ok)
local leaf = model:FindFirstChild("LeafLid")
check(
	"lid renamed LeafLid with a Hinge attachment and HingeSign",
	leaf ~= nil and leaf:FindFirstChild("Hinge") ~= nil and leaf:GetAttribute("HingeSign") == 1
)
check(
	"model attributes",
	model:GetAttribute("ContainerKind") == "chest"
		and model:GetAttribute("ContainerLabel") == "Truhe"
		and model:GetAttribute("Doorway") == false
)
check("tags", tags[model].EldoriaPlacedContainer == true and tags[model].EldoriaOpenable == true)
local stand = model:FindFirstChild("Stand body")
check(
	"stand-in inside the model, invisible, not Collider",
	stand ~= nil and stand.Transparency == 1 and stand.CanCollide and model:FindFirstChild("Collider") == nil
)
local cf = model:GetAttribute("ContainerFront")
check(
	"ContainerFront set for -Z with identity pivot",
	cf ~= nil and (cf - Vector3.new(0, 0, -1)).Magnitude < 1e-3
)
-- idempotent: a second apply (stand-ins now in the bounding box) succeeds, one stand per row, one Hinge per leaf
local ok2, err2 = wire.apply(model, "orc-chest", services)
check("second apply ok " .. tostring(err2), ok2)
local stands, hinges = 0, 0
for _, d in ipairs(model:GetDescendants()) do
	if string.sub(d.Name, 1, 6) == "Stand " then
		stands += 1
	elseif d.Name == "Hinge" then
		hinges += 1
	end
end
check(
	"one stand per row and one Hinge per leaf after two applies",
	stands == #row.stand and hinges == #row.leaves
)
-- turned pivot: ContainerFront is the front in pivot space
pivot[1] = CFrame.Angles(0, math.rad(90), 0)
box[1] = CFrame.new(50, row.bounds.size[2] / 2 + 5, 20)
local ok3 = wire.apply(model, "orc-chest", services)
local want = pivot[1]:VectorToObjectSpace(box[1]:VectorToWorldSpace(Vector3.new(0, 0, -1)))
local cf3 = model:GetAttribute("ContainerFront")
check("ContainerFront follows a turned pivot", ok3 and cf3 ~= nil and (cf3 - want).Magnitude < 1e-3)
pivot[1] = CFrame.identity

local bad, badErr = wire.apply(model, "orc-nothing", services)
check("unknown piece refused", bad == false and badErr ~= nil)

-- two door leaves: both found, none taken twice, equal angle, one OpenAngle
local cup = data.pieces["dwarf-cupboard"]
check(
	"cupboard: two doors, equal angle, distinct names",
	cup ~= nil
		and #cup.leaves == 2
		and cup.leaves[1].mode == "door"
		and cup.leaves[2].mode == "door"
		and cup.leaves[1].openAngle == cup.leaves[2].openAngle
		and string.find(cup.leaves[1].mesh, cup.leaves[2].mesh, 1, true) == nil
		and string.find(cup.leaves[2].mesh, cup.leaves[1].mesh, 1, true) == nil
)
local cupModel = Instance.new("Model")
for _, name in
	{
		"env-dwarf-prop-cupboard | MOD cupboard",
		"env-dwarf-prop-cupboard | MOD Leaf Door Right",
		"env-dwarf-prop-cupboard | MOD Leaf Door Left",
	}
do
	local part = Instance.new("MeshPart")
	part.Name = name
	part.Parent = cupModel
end
box[1], box[2] = CFrame.new(0, 3, 0), v3(cup.bounds.size)
local okCup, errCup = wire.apply(cupModel, "dwarf-cupboard", services)
check("cupboard apply ok " .. tostring(errCup), okCup)
check(
	"cupboard: each door part wired once",
	cupModel:FindFirstChild("LeafDoorLeft") ~= nil
		and cupModel:FindFirstChild("LeafDoorRight") ~= nil
		and cupModel:FindFirstChild("LeafDoorLeft"):GetAttribute("HingeSign") ~= nil
		and cupModel:GetAttribute("OpenAngle") == 100
)

-- three drawers: the data slides towards the front (negative along +Z for a front at -Z), equal travel, one wired SlideDistance per leaf
local dres = data.pieces["elf-dresser"]
check(
	"dresser: three drawer leaves, equal negative slide, distinct meshes",
	dres ~= nil
		and #dres.leaves == 3
		and dres.leaves[1].mode == "drawer"
		and dres.leaves[2].mode == "drawer"
		and dres.leaves[3].mode == "drawer"
		and dres.kind == "drawers"
		and dres.leaves[1].slide < 0
		and dres.leaves[1].slide == dres.leaves[2].slide
		and dres.leaves[2].slide == dres.leaves[3].slide
		and dres.leaves[1].mesh ~= dres.leaves[2].mesh
		and dres.leaves[2].mesh ~= dres.leaves[3].mesh
)
local dresModel = Instance.new("Model")
for _, name in
	{
		"env-elf-prop-dresser | MOD dresser",
		"env-elf-prop-dresser | MOD Leaf Drawer 3",
		"env-elf-prop-dresser | MOD Leaf Drawer 1",
		"env-elf-prop-dresser | MOD Leaf Drawer 2",
	}
do
	local part = Instance.new("MeshPart")
	part.Name = name
	part.Parent = dresModel
end
box[1], box[2] = CFrame.new(0, 3, 0), v3(dres.bounds.size)
local okDres, errDres = wire.apply(dresModel, "elf-dresser", services)
check("dresser apply ok " .. tostring(errDres), okDres)
for i = 1, 3 do
	local drawer = dresModel:FindFirstChild("LeafDrawer" .. i)
	local slide = drawer and drawer:GetAttribute("SlideDistance")
	check(
		"dresser: drawer " .. i .. " has SlideDistance < 0 and a Hinge",
		drawer ~= nil and type(slide) == "number" and slide < 0 and drawer:FindFirstChild("Hinge") ~= nil
	)
end

-- search-only pieces get no EldoriaOpenable
local shelf = Instance.new("Model")
local shelfRow = data.pieces["orc-supply-shelf"]
box[1], box[2] = CFrame.new(0, 3, 0), v3(shelfRow.bounds.size)
local okShelf = wire.apply(shelf, "orc-supply-shelf", services)
check(
	"search-only shelf wired without EldoriaOpenable",
	okShelf and tags[shelf].EldoriaPlacedContainer == true and tags[shelf].EldoriaOpenable == nil
)

-- re-wire: a model that was wired as a container becomes decoration (clears attributes, front and both tags, keeps only stand-ins)
local decoRow = data.pieces["dwarf-table"]
local reModel = Instance.new("Model")
box[1], box[2] = CFrame.new(0, 3, 0), v3(data.pieces["orc-chest"].bounds.size)
local reLid = Instance.new("MeshPart")
reLid.Name = "env-orc-prop-chest | MOD Leaf Lid"
reLid.Parent = reModel
check("re-wire: wired as container first", (wire.apply(reModel, "orc-chest", services)))
check(
	"re-wire: container state present",
	reModel:GetAttribute("ContainerKind") == "chest"
		and reModel:GetAttribute("ContainerFront") ~= nil
		and reModel:GetAttribute("OpenAngle") ~= nil
		and tags[reModel].EldoriaPlacedContainer == true
		and tags[reModel].EldoriaOpenable == true
)
for _, d in ipairs(reModel:GetChildren()) do
	if string.sub(d.Name, 1, 6) == "Stand " then
		d:Destroy()
	end
end
box[2] = v3(decoRow.bounds.size)
local okRe, errRe = wire.apply(reModel, "dwarf-table", services)
check("re-wire as decoration ok " .. tostring(errRe), okRe)
check(
	"re-wire: container attributes and both tags are cleared",
	reModel:GetAttribute("ContainerKind") == nil
		and reModel:GetAttribute("ContainerLabel") == nil
		and reModel:GetAttribute("Doorway") == nil
		and reModel:GetAttribute("OpenAngle") == nil
		and reModel:GetAttribute("ContainerFront") == nil
		and tags[reModel].EldoriaPlacedContainer == nil
		and tags[reModel].EldoriaOpenable == nil
)
check("re-wire: stand-in is there", reModel:FindFirstChild("Stand body") ~= nil)
-- a decoration wired fresh gets stand-ins only
local fresh = Instance.new("Model")
box[2] = v3(data.pieces["dwarf-oven"].bounds.size)
check("oven (decoration) apply ok", (wire.apply(fresh, "dwarf-oven", services)))
check(
	"fresh decoration: no attribute, no tag, one stand-in",
	fresh:GetAttribute("ContainerKind") == nil
		and fresh:GetAttribute("ContainerFront") == nil
		and fresh:GetAttribute("Doorway") == nil
		and (tags[fresh] == nil or (tags[fresh].EldoriaPlacedContainer == nil and tags[fresh].EldoriaOpenable == nil))
		and fresh:FindFirstChild("Stand body") ~= nil
)

finish()
