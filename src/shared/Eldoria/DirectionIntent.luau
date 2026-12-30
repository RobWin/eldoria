--!strict
--[[
	DirectionIntent - pure rules that turn input into one of three attack/guard directions ("left", "right", "middle").
	No requires, no services; time is injected.

	KEYBOARD (keyboard and mouse; WASD instead of mouse movement). a, d, w = the key is held; S is ignored.
	  attackFromKeys(a, d, w) -> direction   A -> "left", D -> "right", W -> "middle" (overhead), no key -> "right";
	                                         W+A -> "left", W+D -> "right"; A+D together -> W ? "middle" : "right"
	  guardFromKeys(a, d, w) -> direction?   the same, but nil without a direction key and for A+D without W: the
	                                         caller guards "front" then, exactly as on the gamepad

	EXPLICIT DIRECTION (gamepad stick, touch swipe; no cursor lock needed)
	  new() -> sampler                       holds the chosen direction; initial direction "right"
	  set(sampler, direction, now, keep?)    a chosen direction, kept `keep` seconds (default KEEP, math.huge = until
	                                         clearExplicit/reset). Invalid direction or time: nothing changes.
	  explicit(sampler, now) -> direction?   the chosen direction while it is kept, else nil
	  clearExplicit(sampler), reset(sampler)
	  stick(x, y) -> direction?              left stick (y up = positive): beyond STICK_THRESHOLD, left -> "left",
	                                         right -> "right", up -> "middle"; down or inside the threshold -> nil
	  swipe(dx, dy) -> direction?            finger offset in pixels (y down): beyond SWIPE_THRESHOLD the dominant axis
	                                         decides, horizontal -> left/right, vertical -> "middle"; else nil
]]

local DirectionIntent = {}

DirectionIntent.INITIAL = "right"
DirectionIntent.PAD_DEFAULT = "middle" -- gamepad and touch attack without a chosen direction
DirectionIntent.KEEP = 0.4 -- seconds a stick direction stays after the stick returned
DirectionIntent.STICK_THRESHOLD = 0.5
DirectionIntent.SWIPE_THRESHOLD = 20

export type Sampler = {
	last: string,
	setUntil: number?,
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DirectionIntent.new(): Sampler
	return { last = DirectionIntent.INITIAL }
end

function DirectionIntent.reset(sampler: Sampler)
	sampler.last = DirectionIntent.INITIAL
	sampler.setUntil = nil
end

local function isDirection(direction: any): boolean
	return direction == "left" or direction == "right" or direction == "middle"
end

function DirectionIntent.set(sampler: Sampler, direction: any, now: number, keep: number?)
	local seconds = if keep == nil then DirectionIntent.KEEP else keep
	if
		not isDirection(direction)
		or not isFinite(now)
		or type(seconds) ~= "number"
		or seconds ~= seconds
		or seconds < 0
	then
		return
	end
	sampler.last = direction
	sampler.setUntil = now + seconds
end

function DirectionIntent.explicit(sampler: Sampler, now: number): string?
	local until_ = sampler.setUntil
	if until_ ~= nil and isFinite(now) and now <= until_ then
		return sampler.last
	end
	return nil
end

function DirectionIntent.clearExplicit(sampler: Sampler)
	sampler.setUntil = nil
end

function DirectionIntent.stick(x: number, y: number): string?
	if not isFinite(x) or not isFinite(y) then
		return nil
	end
	local limit = DirectionIntent.STICK_THRESHOLD
	local ax = math.abs(x)
	if ax > limit and ax >= math.abs(y) then
		return if x < 0 then "left" else "right"
	elseif y > limit then
		return "middle"
	end
	return nil
end

function DirectionIntent.swipe(dx: number, dy: number): string?
	if not isFinite(dx) or not isFinite(dy) then
		return nil
	end
	local ax, ay = math.abs(dx), math.abs(dy)
	if math.max(ax, ay) < DirectionIntent.SWIPE_THRESHOLD then
		return nil
	end
	if ax >= ay then
		return if dx < 0 then "left" else "right"
	end
	return "middle"
end

-- Keys held at this moment (a = A, d = D, w = W); S never counts. nil = no direction key decides.
local function fromKeys(a: boolean, d: boolean, w: boolean): string?
	if a and d then
		return if w then "middle" else nil
	elseif a then
		return "left"
	elseif d then
		return "right"
	elseif w then
		return "middle"
	end
	return nil
end

function DirectionIntent.attackFromKeys(a: boolean, d: boolean, w: boolean): string
	return fromKeys(a == true, d == true, w == true) or DirectionIntent.INITIAL
end

function DirectionIntent.guardFromKeys(a: boolean, d: boolean, w: boolean): string?
	return fromKeys(a == true, d == true, w == true)
end

return DirectionIntent
