-- Runs the stripped Studio tool of the elf landscape pack against Lune's Roblox datatypes and a fake raycast.
-- lune run tests/elfland-place.luau PACK_DIR -> one JSON line (used by tests/elfland-pack.test.mjs)
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local dir = process.args[1]
local Instance, CFrame, Vector3 = roblox.Instance, roblox.CFrame, roblox.Vector3
local workspace, storage = Instance.new("Workspace"), Instance.new("ServerStorage")
local terrain = Instance.new("Terrain")
terrain.Name = "Terrain"
terrain.Parent = workspace

-- Sloping ground; a mesh is a ramp that is high at its local +Z, as an imported stair (turned by 180 degrees) is.
local function groundHeight(x, z)
	return 20 + (x + 6000) * 0.02 - (z - 1500) * 0.01
end
roblox.implementMethod("Workspace", "Raycast", function(_, from, _, params)
	local target = params.FilterDescendantsInstances[1]
	if params.FilterType == roblox.Enum.RaycastFilterType.Include and target:IsA("MeshPart") then
		local at = target.CFrame:PointToObjectSpace(from)
		return { Position = Vector3.new(from.X, target.CFrame.Y + at.Z * 0.5, from.Z), Instance = target }
	end
	return { Position = Vector3.new(from.X, groundHeight(from.X, from.Z), from.Z), Instance = terrain }
end)
roblox.implementMethod("Workspace", "GetPartBoundsInBox", function()
	return {}
end)
roblox.implementMethod("Model", "GetPivot", function()
	return CFrame.new(5, 6, 7)
end)

local function params()
	return {
		new = function()
			return {}
		end,
	}
end
local env = {
	game = {
		GetService = function()
			return storage
		end,
	},
	workspace = workspace,
	Instance = Instance,
	CFrame = CFrame,
	Vector3 = Vector3,
	Color3 = roblox.Color3,
	Enum = roblox.Enum,
	RaycastParams = params(),
	OverlapParams = params(),
	typeof = roblox.typeof or typeof,
}
local tool = luau.load(
	fs.readFile(dir .. "/tool.luau"),
	{ debugName = "elfland_place", environment = env, injectGlobals = true }
)()

local text = fs.readFile(dir .. "/data.txt")
local folder = Instance.new("Folder")
folder.Name = "ElflandPack_Data"
folder:SetAttribute("ElflandPack", true)
folder.Parent = storage
local value = Instance.new("StringValue")
value.Name = "data"
value.Value = text
value.Parent = folder

-- The pack as Studio returns it: container, inner model, parts turned by `yaw` about Y.
local function fakePack(yaw, damage)
	local outer, inner = Instance.new("Model"), Instance.new("Model")
	inner.Parent = outer
	for k, mesh in tool.decode(text).meshes do
		local part = Instance.new("MeshPart")
		part.Name = mesh.name
		part.Size = if damage and k == 1 then mesh.size * 2 else mesh.size
		part.CFrame = CFrame.new(5, 6, 7) * CFrame.new(CFrame.Angles(0, math.rad(yaw), 0) * mesh.offset)
		part.Parent = inner
	end
	return outer
end

local out = { probe = tool.probe(), turned = tool.prepare(fakePack(0)) }
tool.remove()
out.damaged = tool.prepare(fakePack(180, true))
tool.remove()
out.prepare = tool.prepare(fakePack(180))
out.test = tool.test()
out.place = tool.place()

-- A foreign instance with the same name must survive remove.
local foreign = Instance.new("Folder")
foreign.Name = "ElflandPack_City"
foreign.Parent = workspace

local city
for _, child in workspace:GetChildren() do
	if child.Name == "ElflandPack_City" and child:IsA("Model") then
		city = child
	end
end
out.children = {}
for _, child in workspace:GetChildren() do
	table.insert(out.children, child.Name)
end
out.root = { city.PrimaryPart.CFrame.X, city.PrimaryPart.CFrame.Y, city.PrimaryPart.CFrame.Z }
out.parts = {}
for _, group in { "Visuals", "UnusedModules", "Colliders", "Plinths" } do
	for _, part in city:FindFirstChild(group):GetChildren() do
		local cf = part.CFrame
		table.insert(out.parts, {
			group = group,
			name = part.Name,
			class = part.ClassName,
			shape = if part.ClassName == "Part" then part.Shape.Name else "",
			size = { part.Size.X, part.Size.Y, part.Size.Z },
			-- position, then the world directions of the local X and Z axis
			at = { cf.X, cf.Y, cf.Z },
			right = { cf.XVector.X, cf.XVector.Y, cf.XVector.Z },
			back = { cf.ZVector.X, cf.ZVector.Y, cf.ZVector.Z },
			solid = part.CanCollide,
			anchored = part.Anchored,
			hidden = part.Transparency == 1,
			material = part.Material.Name,
		})
	end
end
out.remove = tool.remove()
out.left = #workspace:GetChildren()
print(serde.encode("json", out))
