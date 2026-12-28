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
]]

local DirectionIntent = {}

DirectionIntent.WINDOW = 0.15
DirectionIntent.DEAD_ZONE = 6
DirectionIntent.HYSTERESIS = 1.25
DirectionIntent.INITIAL = "right"

export type Sampler = { samples: { { t: number, dx: number, dy: number } }, last: string }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DirectionIntent.new(): Sampler
	return { samples = {}, last = DirectionIntent.INITIAL }
end

function DirectionIntent.reset(sampler: Sampler)
	table.clear(sampler.samples)
	sampler.last = DirectionIntent.INITIAL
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
