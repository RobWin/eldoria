--[[
	Shows thrown spears of all nearby players, the own ones included (docs/RANGED-ANIMATION.md, section 14). Presentation
	only: the server decided the hit and moved the spear before it sent the path; nothing here is reported back. The
	maths is the pure module ShotPath, as for the arrows (BowArrowView).

	Requiring the module does nothing. SpearFlightView.start(onImpact?, meshOf?) returns a view:
	  view.show(payload, from?, released?)  shows one flight { path, speed, itemId, blocked? }; an unusable or too distant one is
	                      ignored. from = where the throwing hand is: the spear leaves it and joins the path, whose end
	                      always counts. released = true: from is the hand of the own release, carried along with the
	                      root, so it may be farther from the path (MAX_OWN_OFFSET)
	  view.clear()        removes every flying spear and the frame listener; later ones are shown again
	  view.stop()         clear(), and the view stays off
	onImpact(position, blocked, userId) is called when a spear reaches the end of its path, not when it is removed earlier.
	blocked = true when the server said that a shield stopped it (exactly `true` in the payload); userId = its thrower.

	meshOf(itemId) returns a new part with the real mesh of the item (WeaponVisualCache.get) or nil; without one the spear
	is built from WeaponDefs.prototypeParts. At most MAX_ACTIVE at once: one more
	removes the oldest. A spear is destroyed at the end of its path and nothing can be picked up
	here: the stuck spear is the server's ground bag, which appears when the flight is over. The frame listener exists only while something flies. Not run in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local ShotPath = require(Eldoria:WaitForChild("ShotPath"))
local SpearThrow = require(Eldoria:WaitForChild("SpearThrow"))
local WeaponDefs = require(Eldoria:WaitForChild("WeaponDefs"))
local WeaponGrips = require(Eldoria:WaitForChild("WeaponGrips"))

local SpearFlightView = {}

SpearFlightView.MAX_ACTIVE = 8
SpearFlightView.CULL_DISTANCE = 300 -- studs from the camera to the nearest waypoint
SpearFlightView.JOIN = 12 -- studs along the path after which a spear that left the hand is on it; longer for a far hand
SpearFlightView.MAX_OFFSET = 6 -- studs; a hand farther from the path (lag, teleport) is ignored
-- The same for the own release: 0.3 s of latency at a sprint of 30 studs/s, 2 for the grip, 3 for the reach of the hand.
SpearFlightView.MAX_OWN_OFFSET = 14
-- The offset ahead is at most this share of the way it fades on, so the spear keeps at least half its speed.
SpearFlightView.MAX_LEAD = 0.5

-- The prototype colours of EldoriaServer.buildPrototypeParts.
local METAL = Color3.fromRGB(220, 220, 230)
local WOOD = Color3.fromRGB(90, 60, 40)

-- The item and its part list, or nil for anything but a throwable spear.
local function spearOf(itemId)
	local item = if type(itemId) == "string" then ItemData.Get(itemId) else nil
	local row = if SpearThrow.canThrow(item) then WeaponDefs.byId[itemId] else nil
	local specs = row and WeaponDefs.prototypeParts(row)
	if not specs then
		return nil, nil
	end
	return item, specs
end

-- The real mesh as the one part of the flight, its grip as in the hand (tip to -Z, as every code mesh); nil without one.
local function fromMesh(mesh, itemId)
	if not mesh then
		return nil, nil, nil
	end
	local model = Instance.new("Model")
	model.Name = "EldoriaSpearShot"
	mesh.Parent = model
	local entry = WeaponDefs.codeMeshEntry(WeaponDefs.byId[itemId])
	return model, { { part = mesh, offset = CFrame.identity } }, entry and entry.gripPosZ
end

-- An unparented Model of anchored parts, and the list { part, offset } to move them. The spear points to -Z.
local function build(item, specs)
	local model = Instance.new("Model")
	model.Name = "EldoriaSpearShot"
	local parts = {}
	for _, spec in ipairs(specs) do
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Anchored = true
		part.Massless = true
		part.CanCollide = false
		part.CanQuery = false -- the aim rays must not hit it
		part.CanTouch = false
		part.CastShadow = false
		part.Size = Vector3.new(spec.size.x, spec.size.y, spec.size.z)
		part.Color = if spec.tint == "metal" then METAL elseif spec.tint == "wood" then WOOD else item.Color
		part.Material = if spec.tint == "metal" then Enum.Material.Metal else Enum.Material.Wood
		part.Parent = model
		table.insert(parts, { part = part, offset = CFrame.new(0, 0, spec.z) })
	end
	return model, parts
end

-- From the start of the path to the middle of a spear held in the hand at `from`, or nil when that is no usable start.
-- The hand holds the spear gripPosZ behind its middle.
local function handOffset(from, path, speed, gripPosZ, limit)
	if typeof(from) ~= "Vector3" then
		return nil
	end
	local _, direction = ShotPath.positionAt(path, speed, 0)
	local offset = from + direction * gripPosZ - path[1]
	return if offset.Magnitude <= limit then offset else nil -- false for NaN
end

-- The offset to start with and the seconds until it is used up. It fades with the distance flown along the path (an arc
-- comes back near its start). On a path too short for that the part of the offset ahead is cut: the end point wins.
local function joinOf(offset, path, speed)
	local length = 0
	for index = 2, #path do
		length += (path[index] - path[index - 1]).Magnitude
	end
	local join = math.min(math.max(SpearFlightView.JOIN, offset.Magnitude / SpearFlightView.MAX_LEAD), length)
	for index = 2, #path do
		local segment = path[index] - path[index - 1]
		if segment.Magnitude > 0 then
			local ahead = segment.Unit
			offset -= ahead * math.max(0, offset:Dot(ahead) - join * SpearFlightView.MAX_LEAD)
		end
	end
	return offset, ShotPath.duration(path, speed) * join / length
end

function SpearFlightView.start(onImpact, meshOf)
	local active = {} -- oldest first: { model, parts, path, speed, startedAt, offset, joinTime, blocked, userId }
	local connection = nil
	local stopped = false

	-- Moves one spear; returns true when it has arrived.
	local function place(flight, now)
		local position, direction, done =
			ShotPath.positionAt(flight.path, flight.speed, now - flight.startedAt)
		if not done then
			if flight.offset then
				position += flight.offset * math.max(0, 1 - (now - flight.startedAt) / flight.joinTime)
			end
			local frame = CFrame.lookAt(position, position + direction)
			for _, entry in ipairs(flight.parts) do
				entry.part.CFrame = frame * entry.offset
			end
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
		local landed = {}
		for index = #active, 1, -1 do
			if place(active[index], now) then
				local flight = table.remove(active, index)
				flight.model:Destroy()
				table.insert(landed, flight)
			end
		end
		if #active == 0 then
			disconnect()
		end
		if onImpact then
			for _, flight in ipairs(landed) do
				onImpact(flight.path[#flight.path], flight.blocked, flight.userId)
			end
		end
	end

	local view = {}

	function view.show(payload, from, released)
		local shot = if stopped then nil else ShotPath.validate(payload)
		if not shot then
			return
		end
		local item, specs = spearOf(payload.itemId)
		local camera = Workspace.CurrentCamera
		if
			not item
			or not camera
			or ShotPath.nearestDistance(shot.path, camera.CFrame.Position) > SpearFlightView.CULL_DISTANCE
		then
			return
		end
		local _, _, done = ShotPath.positionAt(shot.path, shot.speed, 0)
		if done then
			return -- a path without length
		end
		if #active >= SpearFlightView.MAX_ACTIVE then
			table.remove(active, 1).model:Destroy()
		end
		local now = os.clock()
		local model, parts, gripPosZ = fromMesh(meshOf and meshOf(payload.itemId), payload.itemId)
		if not model then
			model, parts = build(item, specs)
		end
		gripPosZ = gripPosZ or WeaponGrips.getForItem("spear", payload.itemId).gripPosZ
		local limit = if released then SpearFlightView.MAX_OWN_OFFSET else SpearFlightView.MAX_OFFSET
		local offset, joinTime = handOffset(from, shot.path, shot.speed, gripPosZ, limit), nil
		if offset then
			offset, joinTime = joinOf(offset, shot.path, shot.speed)
		end
		local flight = {
			model = model,
			parts = parts,
			path = shot.path,
			speed = shot.speed,
			startedAt = now,
			offset = offset,
			joinTime = joinTime,
			blocked = payload.blocked == true,
			userId = payload.userId,
		}
		place(flight, now)
		model.Parent = Workspace
		table.insert(active, flight)
		if not connection then
			connection = RunService.Heartbeat:Connect(step)
		end
	end

	function view.clear()
		disconnect()
		for _, flight in ipairs(active) do
			flight.model:Destroy()
		end
		table.clear(active)
	end

	function view.stop()
		stopped = true
		view.clear()
	end

	return view
end

return SpearFlightView
