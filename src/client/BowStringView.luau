--[[
	Shows the drawn bow string and the nocked arrow (docs/RANGED-ANIMATION.md, Drawn string). Presentation only: EldoriaBow
	says when a string is held, nothing here is reported back and the server knows nothing of it.

	Requiring the module does nothing. BowStringView.start() returns a view:
	  view.show(character, tool)  the left hand holds the string of this Tool; may be called every frame
	  view.hide(character)        the string snaps back to its rest and the arrow goes; nothing shown = nothing to do

	While shown, the rigid String part of the prototype bow is transparent and two Beams run from the limb tips to the
	LeftGripAttachment of the left hand, so the string follows the hand without a frame write. Parts are looked up at every
	show; a bow or body without them keeps its static string. The Tool that was changed is remembered: hide() restores
	that one, whatever the character holds by then. The arrow is an anchored local part (BowArrowView.newPart), placed
	at PreRender, after the joints; that listener exists only while a string is drawn. The limbs do not bend.
	Not run in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local RangedWeaponParts = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("RangedWeaponParts"))
local BowArrowView = require(script.Parent:WaitForChild("BowArrowView"))

local BowStringView = {}

-- The rest string of the prototype: its ends are the limb tips, in the Handle frame.
local STRING = nil
for _, spec in ipairs(RangedWeaponParts.get("bow")) do
	if spec.name == "String" then
		STRING = spec
	end
end

function BowStringView.start()
	local active = {} -- [character] = { tool, handle, rest, transparency, grip, made, arrow }
	local connection = nil

	-- Tail on the string, pointing at the middle of the grip.
	local function placeArrow(entry)
		local tail, middle = entry.grip.WorldPosition, entry.handle.Position
		local along = middle - tail
		if along.Magnitude > 0.01 then
			entry.arrow.CFrame = CFrame.lookAt(tail + along.Unit * entry.arrow.Size.Z / 2, middle)
			entry.arrow.Parent = Workspace
		end
	end

	local view = {}

	function view.hide(character)
		local entry = active[character]
		if not entry then
			return
		end
		active[character] = nil
		entry.rest.Transparency = entry.transparency
		for _, instance in ipairs(entry.made) do
			instance:Destroy()
		end
		entry.arrow:Destroy()
		if next(active) == nil and connection then
			connection:Disconnect()
			connection = nil
		end
	end

	-- The Tool left the hand or the body is gone.
	local function isStale(character, entry)
		return character.Parent == nil or entry.tool.Parent ~= character
	end

	local function step()
		for character, entry in pairs(table.clone(active)) do
			if isStale(character, entry) then
				view.hide(character)
			else
				placeArrow(entry)
			end
		end
	end

	function view.show(character, tool)
		local shown = active[character]
		if shown then
			if shown.tool == tool and not isStale(character, shown) then
				return
			end
			view.hide(character)
		end
		if not tool or tool.Parent ~= character then
			return
		end
		local handle, rest = tool:FindFirstChild("Handle"), tool:FindFirstChild("String")
		local hand = character:FindFirstChild("LeftHand")
		local grip = hand and hand:FindFirstChild("LeftGripAttachment")
		if not handle or not rest or not grip then
			return
		end
		local made = {}
		for _, side in ipairs({ 1, -1 }) do
			local tip = Instance.new("Attachment")
			tip.Name = "EldoriaBowTip"
			tip.Position = Vector3.new(
				STRING.position.x,
				side * STRING.size.y / 2 + STRING.position.y,
				STRING.position.z
			)
			tip.Parent = handle
			local beam = Instance.new("Beam")
			beam.Name = "EldoriaBowString"
			beam.Attachment0 = tip
			beam.Attachment1 = grip
			beam.Width0 = STRING.size.x
			beam.Width1 = STRING.size.x
			beam.Segments = 1
			beam.FaceCamera = true
			beam.LightInfluence = 1
			beam.Color = ColorSequence.new(rest.Color)
			beam.Transparency = NumberSequence.new(0) -- a new Beam is half transparent
			beam.Parent = handle
			table.insert(made, tip)
			table.insert(made, beam)
		end
		local arrow = BowArrowView.newPart()
		arrow.Name = "EldoriaNockedArrow"
		active[character] = {
			tool = tool,
			handle = handle,
			rest = rest,
			transparency = rest.Transparency,
			grip = grip,
			made = made,
			arrow = arrow, -- enters the Workspace when it is first placed
		}
		rest.Transparency = 1
		if not connection then
			connection = RunService.PreRender:Connect(step)
		end
	end

	return view
end

return BowStringView
