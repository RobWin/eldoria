local Library = script.Parent
local Assets = {}

local function approved(folder, name, className)
	local asset = Library[folder]:FindFirstChild(name)
	if asset and asset:IsA(className) and asset:GetAttribute("ReviewStatus") == "Approved" then
		return asset
	end
	return nil
end

-- Humanoid:AddAccessory creates either a Weld ("AccessoryWeld") or a
-- RigidConstraint ("AccessoryRigidConstraint"); check by class, not name.
local function hasAccessoryJoint(handle)
	for _, child in handle:GetChildren() do
		if child:IsA("Weld") and child.Part0 and child.Part1 then
			return true
		end
		if child:IsA("RigidConstraint") and child.Attachment0 and child.Attachment1 then
			return true
		end
	end
	return false
end

local OUTFIT_FOLDERS = { "Hair", "Faces", "Armor", "Clothing", "Accessories" }

local function hasSetToken(sets, setName)
	if type(sets) ~= "string" then
		return false
	end
	for token in string.gmatch(sets, "[^,;%s]+") do
		if token == setName then
			return true
		end
	end
	return false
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
		if not success or not hasAccessoryJoint(part) then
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

-- Approved Accessory templates whose Sets attribute contains setName as an exact token.
function Assets.GetOutfitTemplates(setName)
	local result = {}
	if type(setName) ~= "string" or setName == "" then
		return result
	end
	for _, folderName in OUTFIT_FOLDERS do
		local folder = Library:FindFirstChild(folderName)
		if folder then
			local found = {}
			for _, template in folder:GetChildren() do
				local handle = template:IsA("Accessory") and template:FindFirstChild("Handle")
				if
					handle
					and handle:IsA("MeshPart")
					and handle.MeshId ~= ""
					and template:GetAttribute("ReviewStatus") == "Approved"
					and hasSetToken(template:GetAttribute("Sets"), setName)
				then
					table.insert(found, template)
				end
			end
			table.sort(found, function(a, b)
				return a.Name < b.Name
			end)
			for _, template in found do
				table.insert(result, template)
			end
		end
	end
	return result
end

function Assets.ClearOutfit(character)
	for _, child in character:GetChildren() do
		if child:IsA("Accessory") and child:GetAttribute("EldoriaOutfit") ~= nil then
			child:Destroy()
		end
	end
end

-- An approved kit accessory with a mesh Handle, or nil.
function Assets.GetPiece(folderName, name)
	local folder = Library:FindFirstChild(folderName)
	local template = folder and folder:FindFirstChild(name)
	local handle = template and template:IsA("Accessory") and template:FindFirstChild("Handle")
	if
		handle
		and handle:IsA("MeshPart")
		and handle.MeshId ~= ""
		and template:GetAttribute("ReviewStatus") == "Approved"
	then
		return template
	end
	return nil
end

-- Clones one template onto the character, tagged as part of the outfit setName. Returns the clone, or nil and
-- the reason. No yielding.
local function attachTemplate(character, humanoid, template, setName)
	local handle = template:FindFirstChild("Handle")
	local anchor = handle and handle:FindFirstChildOfClass("Attachment")
	local bodyAnchor
	if anchor then
		for _, bodyPart in character:GetChildren() do
			local candidate = bodyPart:IsA("BasePart") and bodyPart:FindFirstChild(anchor.Name)
			if candidate and candidate:IsA("Attachment") then
				bodyAnchor = candidate
				break
			end
		end
	end
	if not bodyAnchor then
		return nil, "no body attachment"
	end
	local clone = template:Clone()
	clone:SetAttribute("EldoriaOutfit", setName)
	local part = clone.Handle
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.Anchored = false
	local ok = pcall(humanoid.AddAccessory, humanoid, clone)
	if ok and hasAccessoryJoint(part) then
		return clone, nil
	end
	clone:Destroy()
	return nil, "attach failed"
end

-- One piece of the kit on top of an outfit (a chosen look). Returns the accessory, or nil and the reason.
function Assets.AttachPiece(character, folderName, name, setName)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local template = Assets.GetPiece(folderName, name)
	if not humanoid or not template then
		return nil, "missing"
	end
	return attachTemplate(character, humanoid, template, setName)
end

-- Replaces any previous outfit pieces. No yielding between removal and adding.
-- Returns { applied = { {Name, Folder, Replaces} }, skipped = { {Name, Reason} } }.
function Assets.ApplyOutfit(character, setName)
	local applied, skipped = {}, {}
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return { applied = applied, skipped = skipped }
	end
	local templates = Assets.GetOutfitTemplates(setName)
	Assets.ClearOutfit(character)
	for _, template in templates do
		local clone, reason = attachTemplate(character, humanoid, template, setName)
		if clone then
			local replaces = template:GetAttribute("Replaces")
			table.insert(applied, {
				Name = template.Name,
				Folder = template.Parent.Name,
				Replaces = if type(replaces) == "string" then replaces else nil,
			})
		else
			table.insert(skipped, { Name = template.Name, Reason = reason })
		end
	end
	return { applied = applied, skipped = skipped }
end

return Assets
