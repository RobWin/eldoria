--[[
	Eldoria - tells the pose scripts whether a character wears a shield (client presentation only, ModuleScript used by
	EldoriaRaceGuard, EldoriaMovementPose and MeleeAnimator). It reads what the server shows on every character: the Model Armor_offhand
	in the Folder EldoriaArmor (EquipmentVisuals), whose ItemId must be a row of ShieldDefs. No gameplay decision.

	Event-driven, no polling. EquipmentVisuals destroys and rebuilds the whole folder for every change of any slot, so the
	events are collected for SETTLE_TIME and onChange runs only when the answer is another one: putting on boots does not
	restart a pose.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShieldDefs = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("ShieldDefs"))

local FOLDER_NAME = "EldoriaArmor"
local MODEL_NAME = "Armor_offhand"
local ITEM_ATTRIBUTE = "ItemId"
local SETTLE_TIME = 0.1

local ShieldWatch = {}

function ShieldWatch.wears(character)
	local folder = character:FindFirstChild(FOLDER_NAME)
	local shown = folder and folder:FindFirstChild(MODEL_NAME)
	local itemId = shown and shown:GetAttribute(ITEM_ATTRIBUTE)
	return type(itemId) == "string" and ShieldDefs.byId[itemId] ~= nil
end

-- Returns { equipped: boolean, disconnect: () -> () }; onChange() runs after `equipped` changed.
function ShieldWatch.watch(character, onChange)
	local watch = { equipped = ShieldWatch.wears(character) }
	local folderConnections = {}
	local pending = nil

	local function settle()
		if pending then
			return
		end
		pending = task.delay(SETTLE_TIME, function()
			pending = nil
			local equipped = ShieldWatch.wears(character)
			if equipped ~= watch.equipped then
				watch.equipped = equipped
				onChange()
			end
		end)
	end
	local function dropFolder()
		for _, connection in ipairs(folderConnections) do
			connection:Disconnect()
		end
		table.clear(folderConnections)
	end
	-- The models of a replicated or streamed folder can arrive after the folder.
	local function follow(folder)
		dropFolder()
		folderConnections = { folder.ChildAdded:Connect(settle), folder.ChildRemoved:Connect(settle) }
	end

	local connections = {
		character.ChildAdded:Connect(function(child)
			if child.Name == FOLDER_NAME then
				follow(child)
				settle()
			end
		end),
		character.ChildRemoved:Connect(function(child)
			if child.Name == FOLDER_NAME then
				settle()
			end
		end),
	}
	local present = character:FindFirstChild(FOLDER_NAME)
	if present then
		follow(present)
	end

	function watch.disconnect()
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		table.clear(connections)
		dropFolder()
		if pending then
			task.cancel(pending)
			pending = nil
		end
	end
	return watch
end

return ShieldWatch
