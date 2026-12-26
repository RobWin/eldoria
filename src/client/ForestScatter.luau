--!strict
-- Shows one layer of ForestScatterRules (floor, trees or giants) around the camera: cells are planned, set on the real ground, taken from
-- a pool and given back, all within a budget per step. No Roblox services here; the composition root
-- (EldoriaForestScatter.client.luau) passes everything in, the Lune tests pass fakes.
--
-- A cell appears as a whole or not at all: when one ground ray finds nothing (terrain not streamed in), the cell waits
-- and is tried again. There is no fallback height.
--
-- deps:
--   rules                                  ForestScatterRules.floorLayer / treeLayer / giantLayer(field); plan() may give
--                                          nil = not ready, asked again in the next step
--   cameraXZ() -> x?, z?
--   ground(x, z) -> { y, nx, ny, nz, material }?     nil = nothing there (yet)
--   obstacles(x, z, half, lowY, highY) -> { boxes = { { x0, x1, z0, z1 } }, discs = { { x, z, r } }, trunks = { same } }
--   create(id) -> handle, place(handle, id, placement, item), hide(handle), destroy(handle)
--   now() -> seconds, connectStep(fn) -> disconnect
--   load() -> 0..1                         optional: share of the plant and triangle caps in use (governor); what is over
--                                          the caps goes away from the farthest cell on

local ForestScatter = {}

local REFRESH_SECONDS = 0.25
local REFRESH_DISTANCE = 8
local HIDES_PER_PLACE = 3 -- hiding is cheaper than placing

-- One share for all layers from the frame times: down when the frame rate stays low, slowly up again when it is good.
-- step(dt) -> share. The numbers are placeholders until somebody has measured the place.
ForestScatter.LOAD =
	table.freeze({ WINDOW = 3, LOW_FPS = 35, GOOD_FPS = 50, CALM_WINDOWS = 5, STEP = 0.1, SMALLEST = 0.4 })
function ForestScatter.governor(): (number) -> number
	local L = ForestScatter.LOAD
	local share, time, frames, calm = 1, 0, 0, 0
	return function(dt: number): number
		if dt > 0.5 then
			return share -- loading or a window without focus, not a frame rate
		end
		time += dt
		frames += 1
		if time >= L.WINDOW then
			local fps = frames / time
			time, frames = 0, 0
			calm = if fps > L.GOOD_FPS then calm + 1 else 0
			if fps < L.LOW_FPS then
				share = math.max(L.SMALLEST, share - L.STEP)
			elseif calm >= L.CALM_WINDOWS then
				share, calm = math.min(1, share + L.STEP), 0
			end
		end
		return share
	end
end

function ForestScatter.start(deps: any): any
	local rules = deps.rules
	local cells: { [string]: any } = {}
	local queue: { any } = {}
	local leaving: { any } = {} -- { id, handle } still visible, to be hidden
	local pool: { [string]: { any } } = {}
	local pooled, shown, triangles = 0, 0, 0
	local maxPlants, maxTriangles = rules.MAX_PLANTS, rules.MAX_TRIANGLES or math.huge
	local lastX: number?, lastZ: number?, lastRefresh = nil, nil, -math.huge
	local self = {}

	local function weight(id: string): number
		return rules.SPECIES[id].triangles or 0
	end

	local function release(key: string)
		local cell = cells[key]
		cells[key] = nil
		for _, entry in cell.entries do
			table.insert(leaving, entry)
		end
	end

	local function refresh(x: number, z: number)
		for key, cell in cells do
			cell.distance = math.sqrt((cell.x - x) ^ 2 + (cell.z - z) ^ 2)
			if cell.distance > rules.KEEP_RADIUS then
				release(key)
			end
		end
		table.clear(queue)
		for _, near in rules.cells(x, z) do
			local key = near.ix .. ":" .. near.iz
			local cell = cells[key]
			if cell == nil then
				cell = {
					key = key,
					ix = near.ix,
					iz = near.iz,
					x = near.x,
					z = near.z,
					distance = near.distance,
					entries = {},
					state = "new",
					retryAt = -math.huge,
				}
				cells[key] = cell
			end
			if cell.state ~= "shown" then
				table.insert(queue, cell)
			end
		end
	end

	-- Placement of one item on the real ground. Second result: "wait" (no ground yet) or "drop" (does not fit).
	local function settle(item: any): (any, string?)
		local info = rules.SPECIES[item.id]
		local hit = deps.ground(item.x, item.z)
		if hit == nil then
			return nil, "wait"
		end
		if not rules.groundAllowed(hit.material, hit.ny, item.realm) then
			return nil, "drop"
		end
		local out = {
			x = item.x,
			y = hit.y - info.sink * info.size[2] * item.scale,
			z = item.z,
			nx = 0,
			ny = 1,
			nz = 0,
			yaw = item.yaw,
			scale = item.scale,
		}
		if info.lie == "flat" then
			out.nx, out.ny, out.nz = hit.nx, hit.ny, hit.nz
		elseif info.lie == "log" then
			-- The ground under both ends and both sides gives the tilt; a hollow or a hump in between drops the log.
			local hx, hz = info.size[1] / 2 * item.scale * 0.8, info.size[3] / 2 * item.scale * 0.8
			local c, s = math.cos(item.yaw), math.sin(item.yaw)
			local heights = {}
			for i, at in { { hx, 0 }, { -hx, 0 }, { 0, hz }, { 0, -hz } } do
				local side = deps.ground(item.x + at[1] * c + at[2] * s, item.z - at[1] * s + at[2] * c)
				if side == nil then
					return nil, "wait"
				elseif not rules.groundAllowed(side.material, side.ny, item.realm) then
					return nil, "drop"
				end
				heights[i] = side.y
			end
			local a, b = (heights[1] + heights[2]) / 2, (heights[3] + heights[4]) / 2
			if math.abs(a - hit.y) > rules.LOG_MAX_GAP or math.abs(b - hit.y) > rules.LOG_MAX_GAP then
				return nil, "drop"
			end
			local slopeX = (heights[1] - heights[2]) / (2 * hx)
			local slopeZ = (heights[3] - heights[4]) / (2 * hz)
			local nx, nz = -slopeX * c - slopeZ * s, slopeX * s - slopeZ * c
			local length = math.sqrt(nx * nx + 1 + nz * nz)
			out.nx, out.ny, out.nz = nx / length, 1 / length, nz / length
			out.y = math.min(hit.y, a) - info.sink * info.size[2] * item.scale
		end
		return out, nil
	end

	local function hitsObstacle(item: any, around: any): boolean
		local pad = item.radius
		for _, box in around.boxes do
			if
				item.x > box.x0 - pad
				and item.x < box.x1 + pad
				and item.z > box.z0 - pad
				and item.z < box.z1 + pad
			then
				return true
			end
		end
		for _, disc in around.discs do
			if (item.x - disc.x) ^ 2 + (item.z - disc.z) ^ 2 < (disc.r + pad) ^ 2 then
				return true
			end
		end
		if rules.SPECIES[item.id].lie == "log" then -- plants may stand at a tree, a trunk may not lie through it
			for _, trunk in around.trunks do
				if (item.x - trunk.x) ^ 2 + (item.z - trunk.z) ^ 2 < (trunk.r + pad) ^ 2 then
					return true
				end
			end
		end
		return false
	end

	local function farthestCell(): any
		local farthest = nil
		for _, other in cells do
			if #other.entries > 0 and (farthest == nil or other.distance > farthest.distance) then
				farthest = other
			end
		end
		return farthest
	end

	-- Frees room for a cell by giving up a clearly farther one. False: this cell has to wait.
	local function makeRoom(cell: any): boolean
		local farthest = farthestCell()
		if farthest == nil or farthest.distance <= cell.distance + rules.CELL then
			return false
		end
		release(farthest.key)
		return true
	end

	local function step()
		local began = deps.now()
		local x, z = deps.cameraXZ()
		if x == nil or z == nil then
			return
		end
		local moved = lastX == nil or math.abs(x - lastX) + math.abs(z - lastZ :: number) > REFRESH_DISTANCE
		if moved or began - lastRefresh >= REFRESH_SECONDS then
			lastX, lastZ, lastRefresh = x, z, began
			refresh(x, z)
		end
		if deps.load ~= nil then
			local share = deps.load()
			maxPlants = rules.MAX_PLANTS * share
			maxTriangles = (rules.MAX_TRIANGLES or math.huge) * share
			if #leaving == 0 and (shown > maxPlants or triangles > maxTriangles) then
				local farthest = farthestCell()
				if farthest ~= nil then
					release(farthest.key)
				end
			end
		end

		for _ = 1, math.min(#leaving, rules.PLACES_PER_STEP * HIDES_PER_PLACE) do
			local entry = table.remove(leaving) :: any
			shown -= 1
			triangles -= weight(entry.id)
			if pooled < rules.MAX_POOL then
				deps.hide(entry.handle)
				pool[entry.id] = pool[entry.id] or {}
				table.insert(pool[entry.id], entry.handle)
				pooled += 1
			else
				deps.destroy(entry.handle)
			end
		end

		local rays, places, planned = rules.RAYS_PER_STEP, rules.PLACES_PER_STEP, false
		for _, cell in queue do
			if deps.now() - began > rules.SECONDS_PER_STEP then
				return
			end
			if cell.state == "shown" or cells[cell.key] ~= cell or cell.retryAt > began then
				continue
			end
			if cell.state == "new" then
				if planned then
					return
				end
				planned = true
				cell.items = rules.plan(cell.ix, cell.iz)
				if cell.items == nil then
					return -- the plan goes on in the next step
				end
				cell.state, cell.next, cell.found = "ground", 1, {}
			end
			if cell.state == "ground" then
				while cell.next <= #cell.items do
					local item = cell.items[cell.next]
					local cost = if rules.SPECIES[item.id].lie == "log" then 5 else 1
					if rays < cost then
						return
					end
					rays -= cost
					local placement, problem = settle(item)
					if problem == "wait" then
						break
					elseif placement ~= nil then
						table.insert(cell.found, { item = item, placement = placement })
					end
					cell.next += 1
				end
				if cell.next <= #cell.items then
					cell.next, cell.found = 1, {}
					cell.retryAt = began + rules.RETRY_SECONDS
					continue
				end
				if #cell.found > 0 then
					local low, high = math.huge, -math.huge
					for _, found in cell.found do
						low, high = math.min(low, found.placement.y), math.max(high, found.placement.y)
					end
					local around = deps.obstacles(cell.x, cell.z, rules.CELL / 2 + 12, low, high)
					local kept = {}
					for _, found in cell.found do
						if not hitsObstacle(found.item, around) then
							table.insert(kept, found)
						end
					end
					cell.found = kept
				end
				cell.state, cell.next = "place", 1
			end
			while cell.next <= #cell.found do
				if places <= 0 then
					return
				end
				local found = cell.found[cell.next]
				local id = found.item.id
				if shown + 1 > maxPlants or triangles + weight(id) > maxTriangles then
					makeRoom(cell)
					return -- the plants given up are hidden in the next step
				end
				places -= 1
				local free = pool[id]
				local handle = if free ~= nil then table.remove(free) else nil
				if handle ~= nil then
					pooled -= 1
				else
					handle = deps.create(id)
				end
				deps.place(handle, id, found.placement, found.item)
				shown += 1
				triangles += weight(id)
				table.insert(cell.entries, { id = id, handle = handle })
				cell.next += 1
			end
			cell.state, cell.items, cell.found = "shown", nil, nil
		end
	end

	-- A marker or door came into the world: the cells around it are built again, now without that spot.
	function self.dropAround(x: number, z: number, radius: number)
		local reach = radius + rules.CELL
		for key, cell in cells do
			if math.abs(cell.x - x) < reach and math.abs(cell.z - z) < reach then
				release(key)
			end
		end
		lastRefresh = -math.huge
	end

	function self.stats(): any
		return { shown = shown, pooled = pooled, leaving = #leaving, triangles = triangles }
	end

	local disconnect = deps.connectStep(step)

	function self.stop()
		if disconnect ~= nil then
			disconnect()
			disconnect = nil
		end
		for _, cell in cells do
			for _, entry in cell.entries do
				deps.destroy(entry.handle)
			end
		end
		for _, entry in leaving do
			deps.destroy(entry.handle)
		end
		for _, list in pool do
			for _, handle in list do
				deps.destroy(handle)
			end
		end
		table.clear(cells)
		table.clear(queue)
		table.clear(leaving)
		table.clear(pool)
		pooled, shown, triangles = 0, 0, 0
	end

	return self
end

return ForestScatter
