--!strict
-- Build a rigid-part creature Model from imported MeshParts, in Studio (execute_luau, Edit mode).
-- Numbers come from assets/specs/creatures-goblin-v1.json (rest pose, studs, Roblox axes, ground y = 0).
-- Source: Workspace.<SOURCE_NAME> (the Studio importer's Model). Result:
-- ServerStorage.EldoriaAssets.Creatures.<TYPE>_Default (Model, ReviewStatus set by STATUS below).
-- Not verified in a playtest until the owner says so; set STATUS accordingly.

local ServerStorage = game:GetService("ServerStorage")

local TYPE_NAME = "Goblin"
local SOURCE_NAME = "Goblin"
local STATUS = "Approved"
local HIP_HEIGHT = 1.4
local ROOT_SIZE = Vector3.new(1.9, 2.0, 1.3)
local ROOT_CENTRE = Vector3.new(0, 2.4, 0)
local TOLERANCE = 0.02

-- part name -> { bbox centre, bbox size } (spec "parts")
local PARTS: { [string]: { Vector3 } } = {
	Goblin_Torso = { Vector3.new(0, 2.25, -0.1208), Vector3.new(2.2, 2.1, 1.0735) },
	Goblin_Head = { Vector3.new(0, 3.415, -0.743), Vector3.new(2.3662, 1.17, 1.206) },
	Goblin_UpperArm_L = { Vector3.new(-0.83, 2.505, -0.3415), Vector3.new(0.58, 1.11, 0.4975) },
	Goblin_LowerArm_L = { Vector3.new(-0.92, 1.7041, -0.5275), Vector3.new(0.4, 1.2919, 0.6354) },
	Goblin_UpperArm_R = { Vector3.new(0.83, 2.505, -0.3415), Vector3.new(0.58, 1.11, 0.4975) },
	Goblin_LowerArm_R = { Vector3.new(0.92, 1.7941, -0.5467), Vector3.new(0.4, 1.1119, 0.6739) },
	Goblin_Thigh_L = { Vector3.new(-0.38, 1.205, -0.0615), Vector3.new(0.52, 1.11, 0.6175) },
	Goblin_Shin_L = { Vector3.new(-0.42, 0.525, -0.3107), Vector3.new(0.4, 1.05, 0.9278) },
	Goblin_Thigh_R = { Vector3.new(0.38, 1.205, -0.0615), Vector3.new(0.52, 1.11, 0.6175) },
	Goblin_Shin_R = { Vector3.new(0.42, 0.525, -0.3107), Vector3.new(0.4, 1.05, 0.9278) },
	Goblin_Dagger = { Vector3.new(0.9552, 1.5186, -1.0941), Vector3.new(0.32, 0.5485, 1.372) },
	Goblin_Shield = { Vector3.new(-1.0879, 1.825, -0.6567), Vector3.new(0.73, 0.98, 0.7723) },
	Goblin_Rags = { Vector3.new(0, 1.2994, -0.0185), Vector3.new(1.14, 0.9986, 1.0428) },
}

-- joint name, parent part ("HumanoidRootPart" allowed), child part, rest position
local JOINTS = {
	{ "Root", "HumanoidRootPart", "Goblin_Torso", Vector3.new(0, 2.4, 0) },
	{ "Neck", "Goblin_Torso", "Goblin_Head", Vector3.new(0, 3.05, -0.4) },
	{ "Shoulder_L", "Goblin_Torso", "Goblin_UpperArm_L", Vector3.new(-0.8, 2.8, -0.34) },
	{ "Shoulder_R", "Goblin_Torso", "Goblin_UpperArm_R", Vector3.new(0.8, 2.8, -0.34) },
	{ "Hip_L", "Goblin_Torso", "Goblin_Thigh_L", Vector3.new(-0.38, 1.5, 0) },
	{ "Hip_R", "Goblin_Torso", "Goblin_Thigh_R", Vector3.new(0.38, 1.5, 0) },
	{ "Waist", "Goblin_Torso", "Goblin_Rags", Vector3.new(0, 1.6, 0) },
	{ "Elbow_L", "Goblin_UpperArm_L", "Goblin_LowerArm_L", Vector3.new(-0.92, 2.15, -0.4) },
	{ "Elbow_R", "Goblin_UpperArm_R", "Goblin_LowerArm_R", Vector3.new(0.92, 2.15, -0.4) },
	{ "Knee_L", "Goblin_Thigh_L", "Goblin_Shin_L", Vector3.new(-0.42, 0.85, -0.18) },
	{ "Knee_R", "Goblin_Thigh_R", "Goblin_Shin_R", Vector3.new(0.42, 0.85, -0.18) },
	{ "Wrist_R", "Goblin_LowerArm_R", "Goblin_Dagger", Vector3.new(0.9552, 1.3881, -0.693) },
	{ "Forearm_L", "Goblin_LowerArm_L", "Goblin_Shield", Vector3.new(-0.935, 1.825, -0.525) },
}

local source = workspace:FindFirstChild(SOURCE_NAME)
assert(source and source:IsA("Model"), "Workspace." .. SOURCE_NAME .. " (imported Model) not found")

local model = Instance.new("Model")
model.Name = TYPE_NAME .. "_Default"

local rest: { [string]: CFrame } = {}

local root = Instance.new("Part")
root.Name = "HumanoidRootPart"
root.Size = ROOT_SIZE
root.Transparency = 1
root.CanCollide = true
root.CanQuery = true
root.CanTouch = false
root.Anchored = false
root.CFrame = CFrame.new(ROOT_CENTRE)
root.Parent = model
rest.HumanoidRootPart = root.CFrame

for name, data in PARTS do
	local src = source:FindFirstChild(name, true)
	assert(src and src:IsA("MeshPart"), "missing imported part " .. name)
	local size = data[2]
	assert(
		(src.Size - size).Magnitude <= TOLERANCE * 3,
		("size mismatch %s: %s vs %s"):format(name, tostring(src.Size), tostring(size))
	)
	local part = src:Clone()
	part.Anchored = false
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
	part.Massless = true
	part.Color = Color3.new(1, 1, 1)
	part.CFrame = CFrame.new(data[1])
	part.Parent = model
	rest[name] = part.CFrame
end

for _, j in JOINTS do
	local jointName, p0Name, p1Name, pos = j[1] :: string, j[2] :: string, j[3] :: string, j[4] :: Vector3
	local p0 = model:FindFirstChild(p0Name) :: BasePart
	local p1 = model:FindFirstChild(p1Name) :: BasePart
	local m = Instance.new("Motor6D")
	m.Name = jointName
	m.Part0 = p0
	m.Part1 = p1
	m.C0 = rest[p0Name]:Inverse() * CFrame.new(pos)
	m.C1 = rest[p1Name]:Inverse() * CFrame.new(pos)
	m.Parent = p1
end

local humanoid = Instance.new("Humanoid")
humanoid.RigType = Enum.HumanoidRigType.R15
humanoid.RequiresNeck = false
humanoid.AutomaticScalingEnabled = false
humanoid.HipHeight = HIP_HEIGHT
humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
humanoid.Parent = model
Instance.new("Animator").Parent = humanoid

model.PrimaryPart = root
model:SetAttribute("ReviewStatus", STATUS)
model:SetAttribute("RigStyle", "Parts")
model:SetAttribute("Source", "assets/specs/creatures-goblin-v1.json")

local assets = ServerStorage:FindFirstChild("EldoriaAssets")
assert(assets, "ServerStorage.EldoriaAssets missing")
local creatures = assets:FindFirstChild("Creatures")
if not creatures then
	creatures = Instance.new("Folder")
	creatures.Name = "Creatures"
	creatures.Parent = assets
end
local old = creatures:FindFirstChild(model.Name)
if old then
	old:Destroy()
end
model.Parent = creatures

-- verification: total height and joint count
local minY, maxY = math.huge, -math.huge
for _, d in model:GetChildren() do
	if d:IsA("MeshPart") then
		minY = math.min(minY, d.Position.Y - d.Size.Y / 2)
		maxY = math.max(maxY, d.Position.Y + d.Size.Y / 2)
	end
end
return ("built %s: %d parts, %d joints, height %.2f"):format(
	model.Name,
	#model:GetChildren() - 2,
	#JOINTS,
	maxY - minY
)
