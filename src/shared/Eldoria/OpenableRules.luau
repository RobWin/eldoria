--!strict
-- Pure rules for openable doors and window shutters (no Roblox services, no Instances).
-- The server owns the state; this module only decides whether a toggle request is allowed and which
-- collision flags a collider or leaf part must carry. The Roblox side is src/server/EldoriaDoors.server.luau.

export type Config = { range: number, cooldown: number }
export type State = { open: boolean, readyAt: number }
export type Request = {
	now: number,
	distance: number, -- requester to the openable, studs
	alive: boolean, -- requester has a living humanoid
	occupants: number, -- living humanoids standing in the doorway
}
export type Result = { ok: boolean, reason: string?, open: boolean }

local OpenableRules = {}

OpenableRules.DEFAULT_RANGE = 10
OpenableRules.DEFAULT_COOLDOWN = 0.5
OpenableRules.MAX_RANGE = 30
OpenableRules.MAX_COOLDOWN = 10

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function pick(value: any, default: number, lo: number, hi: number): number
	if not finite(value) then
		return default
	end
	return math.clamp(value, lo, hi)
end

-- Reads range and cooldown from attribute values; invalid or missing values fall back, extremes are clamped.
function OpenableRules.config(range: any, cooldown: any): Config
	return {
		range = pick(range, OpenableRules.DEFAULT_RANGE, 1, OpenableRules.MAX_RANGE),
		cooldown = pick(cooldown, OpenableRules.DEFAULT_COOLDOWN, 0, OpenableRules.MAX_COOLDOWN),
	}
end

function OpenableRules.newState(open: boolean?): State
	return { open = open == true, readyAt = 0 }
end

-- Closing is allowed only when nobody living stands in the doorway. Opening is always allowed.
function OpenableRules.canClose(occupants: number): boolean
	return finite(occupants) and occupants <= 0
end

-- Decides a toggle. On ok the state is changed and the cooldown starts; on refusal the state is untouched.
function OpenableRules.tryToggle(state: State, config: Config, request: Request): Result
	local function refuse(reason: string): Result
		return { ok = false, reason = reason, open = state.open }
	end
	if not (finite(request.now) and finite(request.distance) and finite(request.occupants)) then
		return refuse("invalid")
	end
	if not request.alive then
		return refuse("dead")
	end
	if request.distance > config.range then
		return refuse("range")
	end
	if request.now < state.readyAt then
		return refuse("cooldown")
	end
	if state.open and not OpenableRules.canClose(request.occupants) then
		return refuse("blocked")
	end
	state.open = not state.open
	state.readyAt = request.now + config.cooldown
	return { ok = true, reason = nil, open = state.open }
end

-- CanCollide and CanQuery always change together: Combat raycasts ignore CanCollide, so a door that is
-- only CanCollide=false would still stop arrows and melee rays while open.
function OpenableRules.colliderFlags(open: boolean): { CanCollide: boolean, CanQuery: boolean }
	local solid = not open
	return { CanCollide = solid, CanQuery = solid }
end

-- Visual leaves never collide and are never hit by rays; the collider part carries the closed state.
function OpenableRules.leafFlags(): { CanCollide: boolean, CanQuery: boolean }
	return { CanCollide = false, CanQuery = false }
end

return OpenableRules
