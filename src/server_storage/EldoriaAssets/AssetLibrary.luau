local Library = script.Parent
local Assets = {}

local function approved(folder, name, className)
	local asset = Library[folder]:FindFirstChild(name)
	if asset and asset:IsA(className) and asset:GetAttribute("ReviewStatus") == "Approved" then
		return asset
	end
	return nil
end

function Assets.GetBody(raceId)
	return approved("Bodies", raceId, "HumanoidDescription")
end

function Assets.GetWeapon(itemId)
	local template = approved("Weapons", itemId, "Tool")
	local handle = template and template:FindFirstChild("Handle")
	if not handle or not handle:IsA("MeshPart") or handle.MeshId == "" then
		return nil
	end
	return template
end

function Assets.GetCreature(typeId, variant)
	local template = type(variant) == "string" and approved("Creatures", typeId .. "_" .. variant, "Model")
	template = template or approved("Creatures", typeId .. "_Default", "Model")
	if not template then
		return nil
	end
	local root = template:FindFirstChild("HumanoidRootPart")
	local humanoid = template:FindFirstChildOfClass("Humanoid")
	if
		not root
		or not root:IsA("BasePart")
		or not humanoid
		or not humanoid:FindFirstChildOfClass("Animator")
	then
		return nil
	end
	return template
end

function Assets.SetAccessory(character, slot, assetId)
	local folder = ({
		Hair = "Hair",
		Face = "Faces",
		Clothing = "Clothing",
		Armor = "Armor",
		Accessory = "Accessories",
	})[slot]
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not folder or not humanoid then
		return false
	end
	local template = assetId and approved(folder, assetId, "Accessory")
	local nextAccessory
	if assetId then
		local handle = template and template:FindFirstChild("Handle")
		if not handle or not handle:IsA("MeshPart") or handle.MeshId == "" then
			return false
		end
		local anchor = handle:FindFirstChildOfClass("Attachment")
		local bodyAnchor = anchor and character:FindFirstChild(anchor.Name, true)
		if not bodyAnchor or not bodyAnchor:IsA("Attachment") or bodyAnchor.Parent.Parent ~= character then
			-- Resolve directly on body parts when other accessories share this attachment name.
			bodyAnchor = nil
			for _, bodyPart in character:GetChildren() do
				local candidate = bodyPart:IsA("BasePart") and anchor and bodyPart:FindFirstChild(anchor.Name)
				if candidate and candidate:IsA("Attachment") then
					bodyAnchor = candidate
					break
				end
			end
			if not bodyAnchor then
				return false
			end
		end
		nextAccessory = template:Clone()
		nextAccessory:SetAttribute("EldoriaVisualSlot", slot)
		local part = nextAccessory.Handle
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true
		part.Anchored = false
		local success = pcall(humanoid.AddAccessory, humanoid, nextAccessory)
		if not success or not part:FindFirstChild("AccessoryWeld") then
			nextAccessory:Destroy()
			return false
		end
	end
	for _, child in character:GetChildren() do
		if
			child ~= nextAccessory
			and child:IsA("Accessory")
			and child:GetAttribute("EldoriaVisualSlot") == slot
		then
			child:Destroy()
		end
	end
	return true
end

return Assets
