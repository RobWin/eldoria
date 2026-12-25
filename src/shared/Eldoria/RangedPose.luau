--!strict
-- Pure state machine and sampler for the bow pose (requires only RangedPoseData, PoseSample and MeleePoseData; no
-- Roblox services). Client presentation only: the server decides draw, shot and refusal. Played by EldoriaBow.client.luau
-- (docs/RANGED-ANIMATION.md, slice 3d).
--
-- STATES idle, drawing, holding, releasing; EVENTS
--   press    local input; asks the server. Sets the flag `pending`, shows nothing (pending is a flag, not a state)
--   ack      BowState "drawing": the server accepted. Starts the draw ONLY while pending, so an ack that arrives
--            after a release or cancel cannot start a draw that nothing would end
--   release  local release; allowed at any moment of the draw (the server decides whether it counts)
--   cancel   BowState "cancelled", unequip, death, respawn: drops the draw and a pending press
--   expire   local timeout: no answer to a press, or a draw held longer than the server keeps it
-- TIME moves drawing -> holding and releasing -> idle (settle), not an event.
--
-- FOR THE CLIENT (3d): keep { state, pending, startedAt, from }. On an event call transition(); when the state changes,
-- first take `from` = the pose shown now, then restart the clock. evaluate(..., from) then continues from that pose
-- without a pop. The shown pose of a part is resolve(sample, weight, below), below = the pose under the layer (the ready
-- stance of the race, the crouch or the Animator): like a melee swing, the neutral start of the draw is that pose. The
-- samples have the MeleePoseDriver format; their numbers take MeleePoseData.NEUTRAL there, which only the offline model uses.
-- There is no request id: the ack of an earlier press cannot be told from the ack of the current one.

local MeleePoseData = require(script.Parent.MeleePoseData)
local PoseSample = require(script.Parent.PoseSample)
local RangedPoseData = require(script.Parent.RangedPoseData)

export type State = "idle" | "drawing" | "holding" | "releasing"
export type Event = "press" | "ack" | "release" | "cancel" | "expire"
export type Snapshot = { [string]: PoseSample.Pose }
export type Result = { supported: boolean, samples: { PoseSample.Sample }, weight: number }
export type Cell = { to: State, pending: "set" | "clear" | "keep", needsPending: boolean? }

local RangedPose = {}

RangedPose.MIN_DRAW_TIME = RangedPoseData.MIN_DRAW_TIME
RangedPose.FADE_IN = 0.05 -- weight 0 -> 1 over the Animator pose at the start of a draw (as the melee swing)
RangedPose.BLEND = 0.1 -- draw started while an old pose is still shown: seconds from that pose into the draw
RangedPose.FADE_OUT = 0.2 -- weight 1 -> 0 of the last pose after a cancel, expire or a finished release

RangedPose.REMOTE_RADIUS = 150 -- studs from the camera in which draws of other players are posed
RangedPose.REMOTE_CAP = 8 -- how many of them at once

RangedPose.STATES = { "idle", "drawing", "holding", "releasing" }
RangedPose.EVENTS = { "press", "ack", "release", "cancel", "expire" }

-- TOTAL table: every state x every event. A cell with needsPending does nothing at all without a pending press.
RangedPose.TRANSITIONS = {
	idle = {
		press = { to = "idle", pending = "set" },
		ack = { to = "drawing", pending = "clear", needsPending = true }, -- stale without a press
		release = { to = "idle", pending = "clear" }, -- released before the answer
		cancel = { to = "idle", pending = "clear" },
		expire = { to = "idle", pending = "clear" },
	},
	drawing = {
		press = { to = "drawing", pending = "keep" }, -- already drawing; the server refuses a second draw too
		ack = { to = "drawing", pending = "keep" }, -- duplicate answer: no restart
		release = { to = "releasing", pending = "clear" },
		cancel = { to = "idle", pending = "clear" },
		expire = { to = "idle", pending = "clear" },
	},
	holding = {
		press = { to = "holding", pending = "keep" },
		ack = { to = "holding", pending = "keep" },
		release = { to = "releasing", pending = "clear" },
		cancel = { to = "idle", pending = "clear" },
		expire = { to = "idle", pending = "clear" },
	},
	releasing = {
		press = { to = "releasing", pending = "set" }, -- next draw asked for during the recoil
		ack = { to = "drawing", pending = "clear", needsPending = true },
		release = { to = "releasing", pending = "clear" }, -- next press given up; the recoil goes on
		cancel = { to = "idle", pending = "clear" }, -- the shot was refused: no further recoil
		expire = { to = "releasing", pending = "clear" }, -- only the next press timed out
	},
} :: { [string]: { [string]: Cell } }

-- New state and pending flag. An unknown event changes nothing; an unknown state counts as idle.
function RangedPose.transition(state: any, pending: boolean, event: any): (State, boolean)
	local current: State = if type(state) == "string" and RangedPose.TRANSITIONS[state]
		then state :: any
		else "idle"
	local cell = if type(event) == "string" then RangedPose.TRANSITIONS[current][event] else nil
	if cell == nil or (cell.needsPending and not pending) then
		return current, pending
	end
	if cell.pending == "keep" then
		return cell.to, pending
	end
	return cell.to, cell.pending == "set"
end

-- Whether one more draw of another player may be posed while `active` others are.
function RangedPose.allowsRemote(active: number, distance: number): boolean
	return active < RangedPose.REMOTE_CAP and distance <= RangedPose.REMOTE_RADIUS -- false for NaN
end

-- Never below MIN_DRAW_TIME; NaN, infinite, zero, negative and non-number values give MIN_DRAW_TIME.
local function safeDrawTime(drawTime: any): number
	if type(drawTime) ~= "number" then
		return RangedPose.MIN_DRAW_TIME
	end
	return math.max(PoseSample.finite(drawTime), RangedPose.MIN_DRAW_TIME)
end

local function safeElapsed(elapsed: any): number
	return if type(elapsed) == "number" then math.max(PoseSample.finite(elapsed), 0) else 0
end

-- The state after `elapsed` seconds without an event: drawing -> holding at the draw time, releasing -> idle at End.
function RangedPose.settle(weaponType: any, state: State, elapsed: number, drawTime: number): State
	local data = RangedPoseData.get(weaponType)
	local t = safeElapsed(elapsed)
	if state == "drawing" and t >= safeDrawTime(drawTime) then
		return "holding"
	elseif state == "releasing" and (data == nil or t >= data.release.markers.End) then
		return "idle"
	end
	return state
end

-- Draw fraction 0..1 for the key times: 1 in the hold, nil when nothing is drawn.
function RangedPose.drawFraction(state: State, elapsed: number, drawTime: number): number?
	if state == "holding" then
		return 1
	end
	return if state == "drawing" then math.min(safeElapsed(elapsed) / safeDrawTime(drawTime), 1) else nil
end

-- Whether the left hand holds the string `elapsed` seconds after `state` began: from the nock key on and in the hold.
-- Always false for a weapon without a nock (crossbow) or without pose data. shownFor as in evaluate: while a draw seen
-- late still blends in, the hand is not at the string yet.
function RangedPose.strung(
	weaponType: any,
	state: State,
	elapsed: number,
	drawTime: number,
	shownFor: number?
): boolean
	local data = RangedPoseData.get(weaponType)
	local nock = data and data.draw.nock
	if nock == nil then
		return false
	end
	local duration = safeDrawTime(drawTime)
	if shownFor ~= nil and safeElapsed(shownFor) < math.min(RangedPose.BLEND, duration) then
		return false
	end
	return state == "holding" or (state == "drawing" and safeElapsed(elapsed) >= nock * duration)
end

-- Copy of the release markers { Release, End } (seconds from the release), or nil without pose data.
function RangedPose.markers(weaponType: any): { Release: number, End: number }?
	local data = RangedPoseData.get(weaponType)
	return if data then { Release = data.release.markers.Release, End = data.release.markers.End } else nil
end

-- The pose of one part that a layer with this sample and weight shows over `below`; the neutral ends are `below` itself.
function RangedPose.resolve(
	sample: PoseSample.Sample,
	weight: number,
	below: PoseSample.Pose
): PoseSample.Pose
	local from = if sample.fromNeutral then below else sample.from
	local to = sample.to
	if sample.target then
		to = RangedPose.resolve(sample.target, 1, below)
	elseif sample.toNeutral then
		to = below
	end
	return PoseSample.lerp(below, PoseSample.lerp(from, to, sample.alpha), weight)
end

-- The pose a result shows, per part, over the neutral hold: for the offline model, which has no layer below. The client
-- keeps what it really showed instead. nil when nothing is shown.
function RangedPose.snapshot(result: Result): Snapshot?
	if #result.samples == 0 or result.weight <= 0 then
		return nil
	end
	local poses: Snapshot = {}
	for _, sample in ipairs(result.samples) do
		local neutral = PoseSample.fullPose(MeleePoseData.NEUTRAL[sample.part])
		poses[sample.part] = RangedPose.resolve(sample, result.weight, neutral)
	end
	return poses
end

-- Samples `state` at `elapsed` seconds since it began. `from` is the snapshot of the pose shown when it began: drawing
-- blends out of it (nil: fade in over the Animator pose), releasing recoils on top of it (nil: full draw), idle fades it out
-- (nil: nothing shown). shownFor: seconds since this client began to show the draw, when it is not the age of the draw
-- (another player's draw is seen late): the blend out of `from` and the fade-in run on it, also into the hold.
-- supported is false for a weaponType without pose data (anything but bow and crossbow).
function RangedPose.evaluate(
	weaponType: any,
	state: State,
	elapsed: number,
	drawTime: number,
	from: Snapshot?,
	shownFor: number?
): Result
	local data = RangedPoseData.get(weaponType)
	if data == nil then
		return { supported = false, samples = {}, weight = 0 }
	end
	local t = safeElapsed(elapsed)
	local parts = RangedPoseData.partsUsed(data)
	local drawKeys = data.draw.keyframes
	local samples: { PoseSample.Sample } = {}

	if state == "drawing" or state == "holding" then
		local duration = safeDrawTime(drawTime)
		samples =
			PoseSample.keyframes(drawKeys, parts, if state == "holding" then 1 else math.min(t / duration, 1))
		if state == "holding" and shownFor == nil then
			return { supported = true, samples = samples, weight = 1 }
		end
		local shown = if shownFor then safeElapsed(shownFor) else t
		if from == nil then
			return {
				supported = true,
				samples = samples,
				weight = math.clamp(shown / RangedPose.FADE_IN, 0, 1),
			}
		end
		local alpha = shown / math.min(RangedPose.BLEND, duration)
		if alpha < 1 then
			for index, sample in ipairs(samples) do
				local target = PoseSample.lerp(sample.from, sample.to, sample.alpha)
				local start = if from[sample.part] then PoseSample.fullPose(from[sample.part]) else target
				samples[index] = PoseSample.make(sample.part, start, target, alpha)
				samples[index].target = sample
			end
		end
		return { supported = true, samples = samples, weight = 1 }
	elseif state == "releasing" then
		local hold = drawKeys[#drawKeys].poses
		for _, offset in ipairs(PoseSample.keyframes(data.release.keyframes, parts, t)) do
			local base = PoseSample.fullPose(
				if from and from[offset.part] then from[offset.part] else hold[offset.part]
			)
			table.insert(
				samples,
				PoseSample.make(
					offset.part,
					PoseSample.compose(base, offset.from),
					PoseSample.compose(base, offset.to),
					offset.alpha
				)
			)
		end
		return { supported = true, samples = samples, weight = 1 }
	end

	local weight = 1 - t / RangedPose.FADE_OUT
	if from == nil or weight <= 0 then
		return { supported = true, samples = {}, weight = 0 }
	end
	for _, part in ipairs(parts) do
		if from[part] then
			local pose = PoseSample.fullPose(from[part])
			table.insert(samples, PoseSample.make(part, pose, pose, 0))
		end
	end
	return { supported = true, samples = samples, weight = weight }
end

return RangedPose
