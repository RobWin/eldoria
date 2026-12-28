--[[
	Shows the drawn bow string and the nocked arrow (docs/RANGED-ANIMATION.md, Drawn string). Presentation only: EldoriaBow
	says when a string is held, nothing here is reported back and the server knows nothing of it.

	Requiring the module does nothing. BowStringView.start() returns a view:
	  view.show(character, tool, lift, bare, ammoId?)  the left hand holds the string of this Tool; may be called every
	                              frame. lift: how
	                              far the arrow passes above the Handle centre, over the bow hand (BowIK, Rig.arrow; nil = 0).
	                              bare: the string without an arrow (empty quiver). ammoId: which arrow
	  view.hide(character)        the string snaps back to its rest and the arrow goes; nothing shown = nothing to do
	  view.nocked(character)      CFrame of the arrow on the string now, or nil
	  view.takeNearest(position, reach, except)  CFrame of the arrow nearest to `position` that is on a string or left one within
	                              RECENT_SECONDS, once per arrow; nil without one within `reach`. except: a character to leave out
	  view.forget(character)      its arrow that just left the string is not found any more

	While shown, the rigid String part of the bow is transparent and two thin parts run from the limb tips to the
	LeftGripAttachment of the left hand. They are parts and not Beams because a Beam has no material: it showed the plain
	colour of the string, bright white beside the textured, shaded Fabric of the String part. Parts with the material of
	the String part look like it in every light. Parts are looked up at every show; a bow or body without them keeps its
	static string. The Tool that was changed is remembered: hide() restores that one, whatever the character holds by
	then. String halves and arrow (BowArrowView.newPart) are anchored local parts, placed at PreRender, after the joints;
	that listener exists only while a string is drawn. The limbs do not bend.
	Not run in Studio.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BowArrowView = require(script.Parent:WaitForChild("BowArrowView"))

local BowStringView = {}

BowStringView.RECENT_SECONDS = 0.5 -- the end of a draw and the shot reach other players in either order

local function newArrow(ammoId)
	local arrow = BowArrowView.newPart(ammoId)
	arrow.Name = "EldoriaNockedArrow"
	return arrow
end

function BowStringView.start()
	local active = {} -- [character] = { tool, handle, lift, bare, rest, transparency, grip, halves, arrow }
	local recent = setmetatable({}, { __mode = "k" }) -- [character] = { frame, at }: its arrow hidden last
	local connection = nil

	-- Tail on the string, passing the grip at the height `lift`, over the bow hand. Looks along the shot, not at the grip:
	-- with a short draw the middle of the arrow is already past it.
	local function placeArrow(entry)
		if entry.bare then
			entry.arrow.Parent = nil
			return
		end
		local tail = entry.grip.WorldPosition
		local along = entry.handle.CFrame * Vector3.new(0, entry.lift, 0) - tail
		if along.Magnitude > 0.01 then
			local centre = tail + along.Unit * entry.arrow.Size.Z / 2
			entry.arrow.CFrame = CFrame.lookAt(centre, centre + along.Unit)
			entry.arrow.Parent = Workspace
		end
	end

	-- From the limb tips to the fingers. The sideways axis of the bow as up vector: never along the string.
	local function placeHalves(entry)
		local fingers, frame = entry.grip.WorldPosition, entry.handle.CFrame
		for _, half in ipairs(entry.halves) do
			local tip = frame * half.tip
			local length = (fingers - tip).Magnitude
			if length > 0.01 then
				local size = Vector3.new(entry.rest.Size.X, entry.rest.Size.Z, length)
				if (half.part.Size - size).Magnitude > 0.001 then
					half.part.Size = size
				end
				half.part.CFrame = CFrame.lookAt((tip + fingers) / 2, fingers, frame.RightVector)
				half.part.Parent = Workspace
			end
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
		for _, half in ipairs(entry.halves) do
			half.part:Destroy()
		end
		if entry.arrow.Parent and not entry.taken then
			recent[character] = { frame = entry.arrow.CFrame, at = os.clock() }
		end
		entry.arrow:Destroy()
		if next(active) == nil and connection then
			connection:Disconnect()
			connection = nil
		end
	end

	function view.nocked(character)
		local entry = active[character]
		return if entry and entry.arrow.Parent then entry.arrow.CFrame else nil
	end

	function view.takeNearest(position, reach, except)
		local best, nearest, archer = nil, reach, nil
		local function consider(character, frame)
			local distance = (frame.Position - position).Magnitude
			if character ~= except and distance <= nearest then
				best, nearest, archer = frame, distance, character
			end
		end
		for character, last in pairs(recent) do
			if os.clock() - last.at <= BowStringView.RECENT_SECONDS then
				consider(character, last.frame)
			end
		end
		for character, entry in pairs(active) do
			if entry.arrow.Parent and not entry.taken then
				consider(character, entry.arrow.CFrame)
			end
		end
		if archer then
			recent[archer] = nil
			if active[archer] then
				active[archer].taken = true
			end
		end
		return best
	end

	function view.forget(character)
		recent[character] = nil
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
				placeHalves(entry)
				placeArrow(entry)
			end
		end
	end

	function view.show(character, tool, lift, bare, ammoId)
		local shown = active[character]
		if shown then
			if shown.tool == tool and not isStale(character, shown) then
				shown.lift, shown.bare = lift or 0, bare == true
				if shown.ammo ~= ammoId then
					shown.arrow:Destroy()
					shown.ammo, shown.arrow = ammoId, newArrow(ammoId)
				end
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
		-- Its ends are the limb tips; the String part is upright in the Handle frame (prototype and mesh bows).
		local middle = handle.CFrame:ToObjectSpace(rest.CFrame).Position
		local halves = {}
		for _, side in ipairs({ 1, -1 }) do
			local part = Instance.new("Part")
			part.Name = "EldoriaBowString"
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = rest.CastShadow
			part.Color = rest.Color
			part.Material = rest.Material
			part.MaterialVariant = rest.MaterialVariant
			part.Reflectance = rest.Reflectance
			part.Transparency = rest.Transparency
			part.Size = Vector3.new(rest.Size.X, rest.Size.Z, 0.05)
			table.insert(halves, {
				part = part, -- enters the Workspace when it is first placed, as the arrow
				tip = middle + Vector3.new(0, side * rest.Size.Y / 2, 0),
			})
		end
		local arrow = newArrow(ammoId)
		active[character] = {
			tool = tool,
			handle = handle,
			lift = lift or 0,
			bare = bare == true,
			rest = rest,
			transparency = rest.Transparency,
			grip = grip,
			halves = halves,
			ammo = ammoId,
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
