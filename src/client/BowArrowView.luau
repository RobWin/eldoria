--[[
	Shows bow shots of all nearby players, the own ones included (docs/RANGED-ANIMATION.md, section 12). Presentation
	only: the server decided the hit before it sent the path; nothing here is reported back. The maths is the pure
	module ShotPath.

	Requiring the module does nothing. BowArrowView.start() returns a view:
	  view.show(payload)  shows one shot; an unusable or too distant one is ignored
	  view.stop()         removes every shot and the frame listener; the view stays off

	At most MAX_ACTIVE shots at once: one more takes over the Part of the oldest. The frame listener exists only while
	something flies. The Part is a PLACEHOLDER until an arrow mesh is wired. Not run in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ShotPath = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("ShotPath"))

local BowArrowView = {}

BowArrowView.MAX_ACTIVE = 16
BowArrowView.CULL_DISTANCE = 300 -- studs from the camera to the nearest waypoint

-- The arrow part, not yet in the Workspace. Shared with BowStringView (the arrow on the string).
function BowArrowView.newPart()
	local part = Instance.new("Part")
	part.Name = "EldoriaBowShot"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false -- the aim ray of EldoriaBow must not hit it
	part.CanTouch = false
	part.CastShadow = false
	part.Size = Vector3.new(0.12, 0.12, 2.6) -- long axis Z = the flight direction
	part.Color = Color3.fromRGB(122, 88, 52)
	part.Material = Enum.Material.Wood
	return part
end

function BowArrowView.start()
	local active = {} -- oldest first: { part, path, speed, startedAt }
	local connection = nil
	local stopped = false

	-- Moves one shot; returns true when it has arrived.
	local function place(shot, now)
		local position, direction, done = ShotPath.positionAt(shot.path, shot.speed, now - shot.startedAt)
		if not done then
			shot.part.CFrame = CFrame.lookAt(position, position + direction)
		end
		return done
	end

	local function disconnect()
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function step()
		local now = os.clock()
		for index = #active, 1, -1 do
			if place(active[index], now) then
				table.remove(active, index).part:Destroy()
			end
		end
		if #active == 0 then
			disconnect()
		end
	end

	local view = {}

	function view.show(payload)
		local shot = if stopped then nil else ShotPath.validate(payload)
		local camera = Workspace.CurrentCamera
		if
			not shot
			or not camera
			or ShotPath.nearestDistance(shot.path, camera.CFrame.Position) > BowArrowView.CULL_DISTANCE
		then
			return
		end
		local _, _, done = ShotPath.positionAt(shot.path, shot.speed, 0)
		if done then
			return -- a path without length
		end
		local now = os.clock()
		local part = if #active >= BowArrowView.MAX_ACTIVE
			then table.remove(active, 1).part
			else BowArrowView.newPart()
		local entry = { part = part, path = shot.path, speed = shot.speed, startedAt = now }
		place(entry, now)
		part.Parent = Workspace
		table.insert(active, entry)
		if not connection then
			connection = RunService.Heartbeat:Connect(step)
		end
	end

	function view.stop()
		stopped = true
		disconnect()
		for _, shot in ipairs(active) do
			shot.part:Destroy()
		end
		table.clear(active)
	end

	return view
end

return BowArrowView
