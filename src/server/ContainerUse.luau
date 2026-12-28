--!strict
--[[
	What every searchable container shares, whether the server built it (HouseContainers) or somebody placed it by hand
	(PlacedContainers): the Search prompt, the link to LootContainerService and the count behind the server cap
	(HouseLayout.MAX_PER_SERVER). The caller registers the container in ContainerAccess.
	UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HouseLayout = require(ReplicatedStorage.Eldoria.HouseLayout)
local HousePieces = require(ReplicatedStorage.Eldoria.HousePieces)
local LootContainerService = require(script.Parent.LootContainerService)

export type Spec = {
	model: Model,
	host: Instance?, -- the BasePart that carries the prompt
	label: string,
	range: number,
	guard: string?,
	roll: () -> { any },
	opens: boolean, -- true: search works only while the attribute Open is true; false: always
}

local ContainerUse = {}

ContainerUse.PLACED_TAG = "EldoriaPlacedContainer"
ContainerUse.RANGE = 6

local count = 0

-- Containers in use on this server, placed ones and those in houses.
function ContainerUse.used(): number
	return count
end

function ContainerUse.full(): boolean
	return HouseLayout.allowance(count) <= 0
end

function ContainerUse.placedLabel(model: Instance): string
	local label = model:GetAttribute("ContainerLabel")
	return if type(label) == "string" and label ~= "" then label else "Container"
end

-- The attributes EldoriaDoors reads from a placed container with a lid. EldoriaDoors and PlacedContainers both call it,
-- because either may see the model first; a lid must never pass as a door, which needs no ContainerAccess.
function ContainerUse.prepareLid(model: Instance)
	model:SetAttribute("Doorway", false)
	if model:GetAttribute("Label") == nil then
		model:SetAttribute("Label", ContainerUse.placedLabel(model))
	end
	if type(model:GetAttribute("Range")) ~= "number" then
		model:SetAttribute("Range", ContainerUse.RANGE)
	end
end

-- Returns the release: it ends the use, removes the prompt and gives the place under the cap back.
function ContainerUse.makeUsable(spec: Spec): () -> ()
	local model = spec.model
	local function isOpen(): boolean
		return not spec.opens or model:GetAttribute("Open") == true
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SearchPrompt"
	prompt.ActionText = "Search"
	prompt.ObjectText = spec.label
	prompt.KeyboardKeyCode = (Enum.KeyCode :: any)[HousePieces.SEARCH_KEY_NAME] -- E opens and closes, G heals
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.HoldDuration = 0.8
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = spec.range
	if spec.opens then
		prompt.UIOffset = Vector2.new(0, 76) -- below the open/close prompt
	end
	prompt.Enabled = isOpen()
	prompt.Parent = spec.host
	local opened: RBXScriptConnection? = nil
	if spec.opens then
		opened = model:GetAttributeChangedSignal("Open"):Connect(function()
			prompt.Enabled = isOpen()
		end)
	end
	local detach = LootContainerService.attach({
		prompt = prompt,
		container = model,
		guard = spec.guard,
		roll = spec.roll,
		label = string.lower(spec.label),
		isOpen = isOpen,
	})
	count += 1
	local released = false
	return function()
		if released then
			return
		end
		released = true
		count -= 1
		if opened then
			opened:Disconnect()
		end
		detach()
		prompt:Destroy()
	end
end

return ContainerUse
