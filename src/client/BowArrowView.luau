--[[
	Shows bow shots of all nearby players, the own ones included (docs/RANGED-ANIMATION.md, sections 12 and 16).
	Presentation only: the server decided the hit before it sent the path; nothing here is reported back. The maths is the
	pure module ShotPath.

	Requiring the module does nothing. BowArrowView.start() returns a view:
	  view.show(payload, lead?, from?, predicted?)  shows one shot; an unusable or too distant one is ignored.
	                      lead = seconds it is already under way; from = where the arrow was seen on the string (CFrame);
	                      predicted = the arrow of predict(), which becomes this shot (or goes, when nothing is shown)
	  view.predict(from, target, speed, seconds)    an arrow that flies straight to `target`, waits there and goes after
	                      `seconds` unless show() takes it over; nil when it cannot be shown
	  view.clear(predicted)  removes an arrow of predict(); nil or gone already = nothing to do
	  view.stop()         removes every shot and the frame listener; the view stays off

	An arrow that was seen before its path (from, predicted) never moves backwards: while it is ahead of the path it holds
	still, then it joins the path within BLEND_SECONDS. The end of the path always removes it.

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
BowArrowView.BLEND_SECONDS = 0.15 -- from the place where the arrow was seen onto the path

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

-- Place of a shot that was seen before its path and still has to join it, given its place on the path.
local function join(shot, position, direction, now)
	if not shot.joinedAt then
		if (shot.position - position):Dot(direction) > 0 then
			return shot.position, shot.direction -- ahead: hold until the path has caught up
		end
		local left = ShotPath.duration(shot.path, shot.speed) - (now - shot.startedAt)
		shot.joinedAt, shot.joinSeconds = now, math.min(BowArrowView.BLEND_SECONDS, left)
		shot.offset, shot.turn = shot.position - position, shot.direction - direction
	end
	local progress = (now - shot.joinedAt) / shot.joinSeconds
	if progress >= 1 then
		shot.joining = false
		return position, direction
	end
	local shown = direction + shot.turn * (1 - progress)
	return position + shot.offset * (1 - progress), if shown.Magnitude > 0.01 then shown.Unit else direction
end

function BowArrowView.start()
	-- Oldest first: { part, speed, startedAt, position, direction (as shown last) } and either { path, joining } or, for a
	-- predicted arrow, { origin, reach, seconds }.
	local active = {}
	local connection = nil
	local stopped = false

	-- Moves one shot; returns true when it is over.
	local function place(shot, now)
		local flown = now - shot.startedAt
		local position, direction, done
		if shot.path then
			position, direction, done = ShotPath.positionAt(shot.path, shot.speed, flown)
			if shot.joining and not done then
				position, direction = join(shot, position, direction, now)
			end
		else
			direction = shot.direction
			position = shot.origin + direction * math.min(shot.speed * flown, shot.reach)
			done = flown >= shot.seconds
		end
		if not done then
			shot.position, shot.direction = position, direction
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

	local function remove(index)
		local shot = table.remove(active, index)
		shot.part:Destroy()
		shot.part = nil
		if #active == 0 then
			disconnect()
		end
	end

	local function step()
		local now = os.clock()
		for index = #active, 1, -1 do
			if place(active[index], now) then
				remove(index)
			end
		end
	end

	-- Puts a new shot on screen, with the part of the oldest one when there are too many.
	local function add(shot, now)
		if #active >= BowArrowView.MAX_ACTIVE then
			local oldest = table.remove(active, 1)
			shot.part, oldest.part = oldest.part, nil
		else
			shot.part = BowArrowView.newPart()
		end
		place(shot, now)
		shot.part.Parent = Workspace
		table.insert(active, shot)
		if not connection then
			connection = RunService.Heartbeat:Connect(step)
		end
	end

	local view = {}

	function view.clear(predicted)
		local index = predicted and table.find(active, predicted)
		if index then
			remove(index)
		end
	end

	function view.show(payload, lead, from, predicted)
		local shot = if stopped then nil else ShotPath.validate(payload)
		local camera = Workspace.CurrentCamera
		if
			not shot
			or not camera
			or ShotPath.nearestDistance(shot.path, camera.CFrame.Position) > BowArrowView.CULL_DISTANCE
		then
			view.clear(predicted)
			return
		end
		local flown = lead or 0
		local _, _, done = ShotPath.positionAt(shot.path, shot.speed, flown)
		if done then
			view.clear(predicted)
			return -- a path without length, or the shot has arrived already
		end
		local now = os.clock()
		if predicted and predicted.part then
			predicted.path, predicted.speed = shot.path, shot.speed
			predicted.startedAt, predicted.joining = now - flown, true
			place(predicted, now)
			return
		end
		local entry = { path = shot.path, speed = shot.speed, startedAt = now - flown }
		if from then
			entry.position, entry.direction, entry.joining = from.Position, from.LookVector, true
		end
		add(entry, now)
	end

	function view.predict(from, target, speed, seconds)
		local way = target - from.Position
		if stopped or speed <= 0 or way.Magnitude < 0.01 then
			return nil
		end
		local now = os.clock()
		local shot = {
			origin = from.Position,
			direction = way.Unit,
			reach = way.Magnitude,
			speed = speed,
			startedAt = now,
			seconds = seconds,
		}
		add(shot, now)
		return shot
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
