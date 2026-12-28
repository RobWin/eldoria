--[[
	Eldoria – openable doors and window shutters (server, Eldoria-owned).

	Handles every Model tagged "EldoriaOpenable" (contract: docs/OPENABLES.md). Per model it creates one
	ProximityPrompt (Open/Close, key E), owns the "Open" attribute, and validates the request through
	OpenableRules: living requester, range, per-openable cooldown, and never closing while a living Humanoid
	stands in the doorway (attribute Doorway = false: a lid or drawer, nobody can stand in it; ContainerAccess
	decides from where it may be used). The optional
	"Collider" part gets CanCollide AND CanQuery together (SurvivorCore combat rays ignore CanCollide). Leaf parts always have CanCollide and CanQuery false.
	The client tweens the leaves from the Open attribute. No persistence, no remotes.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Rules = require(Eldoria:WaitForChild("OpenableRules"))
local ContainerAccess = require(script.Parent:WaitForChild("ContainerAccess"))
local ContainerUse = require(script.Parent:WaitForChild("ContainerUse"))

local TAG = "EldoriaOpenable"
local RANGE_SLACK = 4 -- studs added to the prompt distance for latency

type Entry = {
	model: Model,
	state: Rules.State,
	config: Rules.Config,
	prompt: ProximityPrompt,
	collider: BasePart?,
	connection: RBXScriptConnection,
}

local entries: { [Model]: Entry } = {}

local function applyFlags(part: BasePart, flags: { CanCollide: boolean, CanQuery: boolean })
	part.CanCollide = flags.CanCollide
	part.CanQuery = flags.CanQuery
end

local function leaves(model: Model): { BasePart }
	local found = {}
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant.Name:sub(1, 4) == "Leaf" then
			table.insert(found, descendant)
		end
	end
	return found
end

local function livingHumanoidsInDoorway(entry: Entry): number
	local cframe, size
	if entry.collider then
		cframe, size = entry.collider.CFrame, entry.collider.Size + Vector3.new(1, 0, 1)
	else
		local boxCFrame, boxSize = entry.model:GetBoundingBox()
		cframe, size = boxCFrame, boxSize + Vector3.new(1, 0, 1)
	end
	local seen: { [Model]: boolean } = {}
	local count = 0
	for _, part in ipairs(workspace:GetPartBoundsInBox(cframe, size)) do
		local character = part:FindFirstAncestorOfClass("Model")
		if character and not seen[character] then
			seen[character] = true
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				count += 1
			end
		end
	end
	return count
end

local function publish(entry: Entry)
	entry.model:SetAttribute("Open", entry.state.open)
	entry.prompt.ActionText = entry.state.open and "Close" or "Open"
	if entry.collider then
		applyFlags(entry.collider, Rules.colliderFlags(entry.state.open))
	end
end

local function onTriggered(entry: Entry, player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and humanoid.Health > 0 and entry.model:GetAttribute("Doorway") == false then
		local refusal = ContainerAccess.refusal(player, entry.model)
		if refusal then
			Eldoria.Remotes.Notify:FireClient(player, refusal, "red")
			return
		end
	end
	local distance = math.huge
	if root and root:IsA("BasePart") then
		distance = (root.Position - entry.prompt.Parent.Position).Magnitude
	end
	local result = Rules.tryToggle(entry.state, entry.config, {
		now = os.clock(),
		distance = distance - RANGE_SLACK,
		alive = humanoid ~= nil and humanoid.Health > 0,
		occupants = if entry.state.open and entry.model:GetAttribute("Doorway") ~= false
			then livingHumanoidsInDoorway(entry)
			else 0,
	})
	if result.ok then
		publish(entry)
	end
end

local function bind(instance: Instance)
	if not instance:IsA("Model") or entries[instance] then
		return
	end
	local model = instance
	local leafParts = leaves(model)
	if #leafParts == 0 then
		warn("EldoriaOpenable without Leaf parts: " .. model:GetFullName())
		return
	end
	if CollectionService:HasTag(model, ContainerUse.PLACED_TAG) then
		ContainerUse.prepareLid(model)
	end
	for _, leaf in ipairs(leafParts) do
		applyFlags(leaf, Rules.leafFlags())
	end
	local collider = model:FindFirstChild("Collider")
	local anchor = leafParts[1]
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "EldoriaOpenablePrompt"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Rules.config(model:GetAttribute("Range"), nil).range
	prompt.ObjectText = model:GetAttribute("Label") == nil and "" or tostring(model:GetAttribute("Label"))
	prompt.Parent = anchor
	local entry: Entry = {
		model = model,
		state = Rules.newState(model:GetAttribute("Open") == true),
		config = Rules.config(model:GetAttribute("Range"), model:GetAttribute("Cooldown")),
		prompt = prompt,
		collider = if collider and collider:IsA("BasePart") then collider else nil,
		connection = prompt.Triggered:Connect(function(player)
			onTriggered(entries[model], player)
		end),
	}
	entries[model] = entry
	publish(entry)
end

local function unbind(instance: Instance)
	local entry = entries[instance :: Model]
	if entry == nil then
		return
	end
	entries[instance :: Model] = nil
	entry.connection:Disconnect()
	entry.prompt:Destroy()
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(bind)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(unbind)
for _, instance in ipairs(CollectionService:GetTagged(TAG)) do
	bind(instance)
end

-- Players is required so the script fails early where the service is missing (disposable test places).
assert(Players ~= nil, "Players service missing")
