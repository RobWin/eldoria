--!strict
--[[
	World queries for animals that stand on built floors (hub slate, streets, rooms), where GroundProbe only accepts open
	terrain. Only collidable things count; `ignored` returns the instances to look through (characters, animals).
	Studio behaviour is UNVERIFIED.

	  local floor = FloorProbe.new(ignored)
	  floor.floorAt(x, z, nearY, headroom) -- height of the walkable surface nearest to nearY, or nil
	  floor.clear(x, y, z, radius)         -- nothing solid around the spot at body height
	  floor.passable(from, to)             -- no wall between two neighbouring { x, y, z }
]]

local FloorProbe = {}

local ABOVE, BELOW = 30, 15
local MAX_LAYERS = 8
local MIN_NORMAL_Y = 0.8
local BODY_HEIGHT = 1.5
local HALF_WIDTH = 1.2
local IGNORED_SECONDS = 1

function FloorProbe.new(ignored: () -> { Instance }): any
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.IgnoreWater = false
	local refreshAt = -math.huge

	local function cast(origin: Vector3, direction: Vector3): any
		if os.clock() >= refreshAt then
			refreshAt = os.clock() + IGNORED_SECONDS
			params.FilterDescendantsInstances = ignored()
		end
		return workspace:Raycast(origin, direction, params)
	end

	local probe = {}

	function probe.floorAt(x: number, z: number, nearY: number, headroom: number): number?
		local from, bottom = nearY + ABOVE, nearY - BELOW
		local best: number? = nil
		for layer = 1, MAX_LAYERS do
			local hit = cast(Vector3.new(x, from, z), Vector3.new(0, bottom - from, 0))
			if not hit or hit.Material == Enum.Material.Water then
				break
			end
			local y = hit.Position.Y
			if
				hit.Normal.Y >= MIN_NORMAL_Y and (best == nil or math.abs(y - nearY) < math.abs(best - nearY))
			then
				local roof = cast(Vector3.new(x, y + 0.1, z), Vector3.new(0, ABOVE + BELOW, 0))
				-- Below another surface the ray up must meet its underside; if it does not, the spot is inside a solid.
				if (roof == nil and layer == 1) or (roof ~= nil and roof.Position.Y - y >= headroom) then
					best = y
				end
			end
			from = y - 0.05
			if from <= bottom then
				break
			end
		end
		return best
	end

	function probe.clear(x: number, y: number, z: number, radius: number): boolean
		for i = 0, 7 do
			local angle = i * math.pi / 4
			local direction = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			if cast(Vector3.new(x, y + BODY_HEIGHT, z), direction) then
				return false
			end
		end
		return true
	end

	function probe.passable(from: any, to: any): boolean
		local start = Vector3.new(from.x, from.y + BODY_HEIGHT, from.z)
		local way = Vector3.new(to.x, to.y + BODY_HEIGHT, to.z) - start
		if way.Magnitude < 1e-3 then
			return true
		end
		local side = Vector3.new(-way.Z, 0, way.X) / way.Magnitude * HALF_WIDTH
		for k = -1, 1 do
			if cast(start + side * k, way) then
				return false
			end
		end
		return true
	end

	return probe
end

return FloorProbe
