--!strict
--[[
	DirectionIntent — pure clock-based sampler that turns mouse movement into one of three attack/guard directions.
	No requires, no services; time is injected.

	Input convention (Roblox mouse delta): dx > 0 = right, dy > 0 = DOWN (screen space, Y grows downwards).
	  dominant axis of the delta summed over the last WINDOW seconds:
	    horizontal: dx < 0 -> "left", dx > 0 -> "right";  vertical, up or down -> "middle"
	  DEAD_ZONE: the winning axis needs at least this many pixels in the window, else the last direction is kept.
	  HYSTERESIS: to leave the axis of the last direction, the other axis must beat it by this factor.
	  Initial direction "right". NaN/inf input is ignored.

	new() -> sampler
	add(sampler, dx, dy, now) -> direction     records a delta and returns the current direction
	current(sampler, now) -> direction         re-evaluates at `now` (old samples drop out; nothing recent keeps the last)
	recent(sampler, now) -> direction?         the same, but nil when the window holds no movement beyond DEAD_ZONE
	reset(sampler)                             forget samples, direction back to "right"

	EXPLICIT DIRECTION (gamepad stick, touch swipe; no mouse movement, no cursor lock needed)
	  set(sampler, direction, now, keep?)      a chosen direction, kept `keep` seconds (default KEEP, math.huge = until
	                                           clearExplicit/reset). Invalid direction or time: nothing changes.
	  explicit(sampler, now) -> direction?     the chosen direction while it is kept, else nil
	  clearExplicit(sampler)
	  stick(x, y) -> direction?                left stick (y up = positive): beyond STICK_THRESHOLD, left -> "left",
	                                           right -> "right", up -> "middle"; down or inside the threshold -> nil
	  swipe(dx, dy) -> direction?              finger offset in pixels (y down): beyond SWIPE_THRESHOLD the dominant axis
	                                           decides, horizontal -> left/right, vertical -> "middle"; else nil
]]

local DirectionIntent = {}

DirectionIntent.WINDOW = 0.15
DirectionIntent.DEAD_ZONE = 6
DirectionIntent.HYSTERESIS = 1.25
DirectionIntent.INITIAL = "right"
DirectionIntent.PAD_DEFAULT = "middle" -- gamepad and touch attack without a chosen direction
DirectionIntent.KEEP = 0.4 -- seconds a stick direction stays after the stick returned
DirectionIntent.STICK_THRESHOLD = 0.5
DirectionIntent.SWIPE_THRESHOLD = 20

export type Sampler = {
	samples: { { t: number, dx: number, dy: number } },
	last: string,
	setUntil: number?,
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DirectionIntent.new(): Sampler
	return { samples = {}, last = DirectionIntent.INITIAL }
end

function DirectionIntent.reset(sampler: Sampler)
	table.clear(sampler.samples)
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

function DirectionIntent.current(sampler: Sampler, now: number): string
	if not isFinite(now) then
		return sampler.last
	end
	local kept = {}
	local sumX, sumY = 0, 0
	for _, sample in ipairs(sampler.samples) do
		if sample.t > now - DirectionIntent.WINDOW and sample.t <= now then
			table.insert(kept, sample)
			sumX += sample.dx
			sumY += sample.dy
		end
	end
	sampler.samples = kept
	local ax, ay = math.abs(sumX), math.abs(sumY)
	local lastHorizontal = sampler.last == "left" or sampler.last == "right"
	local chosenHorizontal: boolean?
	if lastHorizontal then
		if ay > ax * DirectionIntent.HYSTERESIS and ay >= DirectionIntent.DEAD_ZONE then
			chosenHorizontal = false
		elseif ax >= DirectionIntent.DEAD_ZONE and ax >= ay then
			chosenHorizontal = true
		end
	else
		if ax > ay * DirectionIntent.HYSTERESIS and ax >= DirectionIntent.DEAD_ZONE then
			chosenHorizontal = true
		elseif ay >= DirectionIntent.DEAD_ZONE and ay >= ax then
			chosenHorizontal = false
		end
	end
	if chosenHorizontal == true then
		sampler.last = if sumX < 0 then "left" else "right"
	elseif chosenHorizontal == false then
		sampler.last = "middle"
	end
	return sampler.last
end

function DirectionIntent.recent(sampler: Sampler, now: number): string?
	if not isFinite(now) then
		return nil
	end
	local direction = DirectionIntent.current(sampler, now) -- also drops the old samples
	local sumX, sumY = 0, 0
	for _, sample in ipairs(sampler.samples) do
		sumX += sample.dx
		sumY += sample.dy
	end
	local moved = math.max(math.abs(sumX), math.abs(sumY)) >= DirectionIntent.DEAD_ZONE
	return if moved then direction else nil
end

function DirectionIntent.add(sampler: Sampler, dx: number, dy: number, now: number): string
	if not isFinite(dx) or not isFinite(dy) or not isFinite(now) then
		return sampler.last
	end
	local samples = sampler.samples
	local newest = samples[#samples]
	if newest ~= nil and now < newest.t then
		return sampler.last -- time went backwards: ignore the sample
	end
	table.insert(samples, { t = now, dx = dx, dy = dy })
	return DirectionIntent.current(sampler, now)
end

return DirectionIntent
