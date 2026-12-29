--!strict
--[[
	Eldoria - swing of a skinned cloak (pure numbers, no engine globals, so Lune tests it). One spring-damper per bone of three
	hanging chains L, M, R of three bones each; the bones Cloak_<chain><1..3> come from
	tools/gen/characters/export_robelior_cloak.py. Presentation only, client-local.

	  ClothSim.new() -> state
	  ClothSim.step(state, input) -> state    input = { dt, time, x, y, z = host position; right, up, back = the host's axes in
	                                          world space, unit { x, y, z }; wind? = world { x, y, z } }
	      state.swing[bone], state.side[bone]: radians, bone = (chain - 1) * 3 + 1..3 (BONES). The caller sets
	      Bone.Transform = CFrame.Angles(swing, 0, -side); a positive swing leads away from the back.
	  ClothSim.reset(state)                   hanging still, no memory of the last position
	  ClothSim.nearest(distances, limit, count) -> { [key] = true }   the keys to simulate

	Bad input (NaN, inf, missing) never reaches the state: that frame changes nothing.
]]

local ClothSim = {}

ClothSim.BONES = {
	"Cloak_L1",
	"Cloak_L2",
	"Cloak_L3",
	"Cloak_M1",
	"Cloak_M2",
	"Cloak_M3",
	"Cloak_R1",
	"Cloak_R2",
	"Cloak_R3",
}
-- The light breeze every cloak feels, world axes, in the units of GRAVITY.
ClothSim.WIND = { 2, 0, 1.5 }
ClothSim.MAX_SWING = 1.5 -- radians per bone
ClothSim.MIN_SWING = -0.03 -- towards the body: hardly at all
ClothSim.MAX_SIDE = 0.7
ClothSim.TELEPORT = 20 -- studs between two frames: start again at rest

local GRAVITY = 40
local DRAG = 2.4 -- pull per stud/s, horizontal
local LIFT = 0.9 -- the same, vertical
local MAX_FALL, MAX_RISE = -60, 30
local FOLLOW = 14 -- 1/s, smoothing of the measured velocity
local MAX_SPEED = 200 -- studs/s; a faster sample is a correction, not a movement
local MAX_PULLED = 2.3 -- radians of a whole chain
local SHARE = { 0.45, 0.33, 0.22 } -- of the chain's angle, from the shoulder to the hem
local PHASE = { 0, 1.9, 3.7 } -- flutter of L, M, R
local MAX_DT = 0.1 -- a longer frame is simulated as this long
local STEP = 1 / 60 -- longest integration step; the springs stay stable with it

type Triple = { number }
export type State = {
	swing: { number },
	side: { number },
	swingSpeed: { number },
	sideSpeed: { number },
	vx: number,
	vy: number,
	vz: number,
	px: number?,
	py: number,
	pz: number,
}
export type Input = {
	dt: number,
	time: number,
	x: number,
	y: number,
	z: number,
	right: Triple,
	up: Triple,
	back: Triple,
	wind: Triple?,
}

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < 1e9
end

local function finiteTriple(t: any): boolean
	return type(t) == "table" and finite(t[1]) and finite(t[2]) and finite(t[3])
end

function ClothSim.new(): State
	local state: State = {
		swing = table.create(9, 0),
		side = table.create(9, 0),
		swingSpeed = table.create(9, 0),
		sideSpeed = table.create(9, 0),
		vx = 0,
		vy = 0,
		vz = 0,
		px = nil,
		py = 0,
		pz = 0,
	}
	return state
end

function ClothSim.reset(state: State)
	for bone = 1, 9 do
		state.swing[bone], state.side[bone] = 0, 0
		state.swingSpeed[bone], state.sideSpeed[bone] = 0, 0
	end
	state.vx, state.vy, state.vz = 0, 0, 0
	state.px = nil
end

-- Semi-implicit Euler of one bone angle; at a limit it stops there.
local function spring(
	angle: number,
	speed: number,
	target: number,
	k: number,
	d: number,
	h: number,
	low: number,
	high: number
): (number, number)
	speed += (k * (target - angle) - d * speed) * h
	angle += speed * h
	if angle < low then
		return low, math.max(speed, 0)
	elseif angle > high then
		return high, math.min(speed, 0)
	end
	return angle, speed
end

function ClothSim.step(state: State, input: Input): State
	local dt = input.dt
	if
		not (finite(dt) and dt > 0 and finite(input.time) and finite(input.x) and finite(input.y))
		or not (finite(input.z) and finiteTriple(input.right) and finiteTriple(input.up))
		or not finiteTriple(input.back)
	then
		return state
	end
	local wind: Triple = if finiteTriple(input.wind) then input.wind :: Triple else ClothSim.WIND

	local px = state.px
	if px then
		local mx, my, mz = input.x - px, input.y - state.py, input.z - state.pz
		local moved = math.sqrt(mx * mx + my * my + mz * mz)
		if moved > ClothSim.TELEPORT then
			ClothSim.reset(state)
		elseif moved / dt <= MAX_SPEED then
			local follow = 1 - math.exp(-dt * FOLLOW)
			state.vx += (mx / dt - state.vx) * follow
			state.vy += (my / dt - state.vy) * follow
			state.vz += (mz / dt - state.vz) * follow
		end
	end
	state.px, state.py, state.pz = input.x, input.y, input.z

	-- What pulls at the cloth: gravity, the air it is moved through and the gusty wind.
	local time = input.time
	local gust = 1 + 0.45 * math.sin(5.3 * time) + 0.25 * math.sin(11.7 * time)
	local x = -state.vx * DRAG + wind[1] * gust
	local y = -GRAVITY - math.clamp(state.vy, MAX_FALL, MAX_RISE) * LIFT + wind[2] * gust
	local z = -state.vz * DRAG + wind[3] * gust
	local right, up, back = input.right, input.up, input.back
	local lx = x * right[1] + y * right[2] + z * right[3]
	local ly = x * up[1] + y * up[2] + z * up[3]
	local lz = x * back[1] + y * back[2] + z * back[3]

	-- Pulled straight up the direction is undefined: the cloth flies up behind the back.
	local swing = if ly > 0 and math.abs(lz) < 4
		then MAX_PULLED
		else math.clamp(math.atan2(lz, -ly), 0, MAX_PULLED)
	local side = math.clamp(math.atan2(lx, math.max(8, math.abs(ly))), -ClothSim.MAX_SIDE, ClothSim.MAX_SIDE)
	local speed = math.min(math.sqrt(state.vx ^ 2 + state.vy ^ 2 + state.vz ^ 2), 40)

	local left = math.min(dt, MAX_DT)
	local steps = math.max(1, math.ceil(left / STEP - 1e-6))
	local h = left / steps
	for chain = 1, 3 do
		for i = 1, 3 do
			local bone = (chain - 1) * 3 + i
			local flutter = math.sin(9 * time - 1.4 * i + PHASE[chain]) * 0.0035 * speed * i / 3
			local k, d = 90 - 18 * i, 9 - 1.3 * i
			for _ = 1, steps do
				state.swing[bone], state.swingSpeed[bone] = spring(
					state.swing[bone],
					state.swingSpeed[bone],
					swing * SHARE[i] + flutter,
					k,
					d,
					h,
					ClothSim.MIN_SWING,
					ClothSim.MAX_SWING
				)
				state.side[bone], state.sideSpeed[bone] = spring(
					state.side[bone],
					state.sideSpeed[bone],
					side * SHARE[i],
					k,
					d,
					h,
					-ClothSim.MAX_SIDE,
					ClothSim.MAX_SIDE
				)
			end
		end
	end
	return state
end

-- The `count` keys with the smallest distance within `limit`; a distance that is no finite number is left out.
function ClothSim.nearest(distances: { [any]: number }, limit: number, count: number): { [any]: boolean }
	local keys = {}
	for key, distance in distances do
		if finite(distance) and distance <= limit then
			table.insert(keys, key)
		end
	end
	if #keys > count then
		table.sort(keys, function(a, b)
			return distances[a] < distances[b]
		end)
	end
	local chosen: { [any]: boolean } = {}
	for index = 1, math.min(#keys, count) do
		chosen[keys[index]] = true
	end
	return chosen
end

return ClothSim
