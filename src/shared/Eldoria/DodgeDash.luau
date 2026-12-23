--!strict
--[[
	DodgeDash — pure client-side dash maths for Movement 2b. No requires, no Instances, no services.
	Vectors are plain { x = number, z = number } tables (the caller converts engine vectors). Non-finite or
	missing input falls back safely; the result is always a finite unit vector on the XZ plane.

	DEFAULTS { speed = 36, maxDuration = 0.5, staleWindow = 0.5 }
	                                              studs/second, the client cap on the dash length (above
	                                              the server default 0.25 so a configured value up to 0.5
	                                              works; a bogus larger value is capped) and the age in
	                                              seconds after which a confirmation is stale
	dashDirection(moveDir, lookDir) -> { x, z }   move direction if there is input, else BACKWARD
	                                              (-look); if both are zero {x=0, z=-1}
	dashDuration(untilTime, now, published, maxDuration, staleWindow?) -> number
	                                              latency independent: min(published, maxDuration) when
	                                              the confirmation is fresh (untilTime - now > -staleWindow),
	                                              else 0 (stale/replayed); 0 when any value is not finite
	                                              or published <= 0
]]

local DodgeDash = {}

DodgeDash.DEFAULTS = { speed = 36, maxDuration = 0.5, staleWindow = 0.5 }

local EPSILON = 1e-4

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Flattens to XZ and normalises. Returns nil for a missing, non-finite or ~zero vector.
local function unitXZ(vector: any): { x: number, z: number }?
	if type(vector) ~= "table" then
		return nil
	end
	local x, z = vector.x, vector.z
	if not (finite(x) and finite(z)) then
		return nil
	end
	local length = math.sqrt(x * x + z * z)
	if length ~= length or length < EPSILON then
		return nil
	end
	return { x = x / length, z = z / length }
end

function DodgeDash.dashDirection(moveDir: any, lookDir: any): { x: number, z: number }
	local move = unitXZ(moveDir)
	if move then
		return move
	end
	local look = unitXZ(lookDir)
	if look then
		return { x = -look.x, z = -look.z }
	end
	return { x = 0, z = -1 }
end

function DodgeDash.dashDuration(
	untilTime: any,
	now: any,
	published: any,
	maxDuration: any,
	staleWindow: any
): number
	if staleWindow == nil then
		staleWindow = DodgeDash.DEFAULTS.staleWindow
	end
	if
		not (
			finite(untilTime)
			and finite(now)
			and finite(published)
			and finite(maxDuration)
			and finite(staleWindow)
		)
	then
		return 0
	end
	if published <= 0 or maxDuration <= 0 then
		return 0
	end
	if untilTime - now <= -staleWindow then
		return 0 -- stale or replayed confirmation
	end
	return math.min(published, maxDuration)
end

return DodgeDash
