--!strict
--[[
	CreatureCue — pure body cue for the attack of a factory-built creature (RigStyle == "Body").
	No Instances and no clock: the caller passes elapsed = workspace:GetServerTimeNow() - AttackStamp.

	Sample(archetype, elapsed, windup, out) fills and returns `out` = { x, y, z, rx, ry, rz }, the
	offset of the single Motor6D "Root" (Part0 = invisible HumanoidRootPart, Part1 = visible "Body").
	x, y, z are studs (translation), rx, ry, rz are degrees; the caller writes
	Root.Transform = CFrame.new(x, y, z) * CFrame.Angles(rad(rx), rad(ry), rad(rz)).

	Joint axes: Root.Transform acts in the ground-pivot frame, not simply relative to the root CFrame.
	That frame has the root's orientation and its origin at ground level (root bottom minus HipHeight):
	CreatureFactory sets C0 = C1 = CFrame.new(0, -(RootSize.Y / 2 + HipHeight), 0), so rotations pivot
	at the feet and the rest pose (Transform = identity) is unchanged. Front = -Z (the model's look
	direction), +Y = up, so +rx pitches the nose UP and -rx pitches it forward/down; z < 0 is a lunge.

	Phases (value-continuous at every border):
	  wind-up  0 .. windup                       smoothstep from zero to the anticipation pose
	  strike   windup .. windup + STRIKE         ease-out snap to the lunge pose (z = -lunge, pitch forward)
	  recover  windup + STRIKE .. + RECOVER      smoothstep back to zero
	  outside  before 0, after the recover, unknown archetype or non-finite input: exactly zero
	Presentation only; never read by the server.

	SampleArm(style, elapsed, windup, restElevation) returns the X rotation in degrees of the Motor6Ds "WeaponArm"
	(shoulder) and "WeaponWrist" of an armed humanoid. Both joint frames have the orientation of Body, positive X
	raises forward, and the wrist turns with the arm, so
	  blade elevation = restElevation + shoulder + wrist   (0 = level forward, 90 = up, 180 = level backward)
	relative to Body (the pitch of the Root cue comes on top). The strike lands at the END of the wind-up, which is
	the moment of the damage: draw 0 .. 0.6 windup, strike .. windup, hold + STRIKE, return + RECOVER.
	Styles: "swing", "thrust" (item weapon on the wrist) and "builtin" (part weapon fixed to the arm, wrist always 0).
]]

export type Cue = { x: number, y: number, z: number, rx: number, ry: number, rz: number }

type Pose = { x: number, y: number, z: number, rx: number, ry: number, rz: number }
type Profile = { anticipation: Pose, strike: Pose }

local CreatureCue = {}

CreatureCue.DefaultWindup = 0.35
CreatureCue.Strike = 0.12
CreatureCue.Recover = 0.30
CreatureCue.MaxWindup = 3

local function pose(x: number, y: number, z: number, rx: number): Pose
	return { x = x, y = y, z = z, rx = rx, ry = 0, rz = 0 }
end

-- anticipation: wind-up target; strike: lunge target (z = -lungeStuds).
local PROFILES: { [string]: Profile } = {
	biped = { anticipation = pose(0, -0.15, 0, 10), strike = pose(0, 0, -0.8, -12) },
	quad = { anticipation = pose(0, -0.35, 0.3, 8), strike = pose(0, 0, -1.6, -12) },
	crawler = { anticipation = pose(0, -0.25, 0, 12), strike = pose(0, 0, -1.0, -12) },
	blob = { anticipation = pose(0, -0.4, 0, 0), strike = pose(0, 0, -1.2, -12) },
	giant = { anticipation = pose(0, 0.4, 0, 18), strike = pose(0, 0, -0.9, -20) },
}

local ZERO: Pose = pose(0, 0, 0, 0)

CreatureCue.Archetypes = { "biped", "quad", "crawler", "blob", "giant" }

local function isFinite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- The wind-up used for sampling: the attribute if it is a finite positive number, else the default.
function CreatureCue.ResolveWindup(windup: any): number
	if isFinite(windup) and windup > 0 then
		return math.min(windup, CreatureCue.MaxWindup)
	end
	return CreatureCue.DefaultWindup
end

-- Total cue length in seconds for a wind-up value (wind-up + strike + recover).
function CreatureCue.Duration(windup: any): number
	return CreatureCue.ResolveWindup(windup) + CreatureCue.Strike + CreatureCue.Recover
end

local function smoothstep(t: number): number
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	end
	return t * t * (3 - 2 * t)
end

-- Strike easing: ease-out (fast snap, value-continuous at both borders). With a symmetric smoothstep
-- the crawler pitch (+12 -> -12) would be exactly 0 at the strike midpoint (windup + 0.06).
local function easeOut(t: number): number
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	end
	local r = 1 - t
	return 1 - r * r
end

local function blend(out: Cue, a: Pose, b: Pose, t: number, ease: (number) -> number): Cue
	local s = ease(t)
	out.x = a.x + (b.x - a.x) * s
	out.y = a.y + (b.y - a.y) * s
	out.z = a.z + (b.z - a.z) * s
	out.rx = a.rx + (b.rx - a.rx) * s
	out.ry = a.ry + (b.ry - a.ry) * s
	out.rz = a.rz + (b.rz - a.rz) * s
	return out
end

local function zero(out: Cue): Cue
	out.x, out.y, out.z, out.rx, out.ry, out.rz = 0, 0, 0, 0, 0, 0
	return out
end

function CreatureCue.Sample(archetype: any, elapsed: any, windup: any, out: Cue?): Cue
	local result: Cue = out or { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 }
	local profile = type(archetype) == "string" and PROFILES[archetype] or nil
	if not profile or not isFinite(elapsed) or elapsed < 0 then
		return zero(result)
	end
	local w = CreatureCue.ResolveWindup(windup)
	if elapsed >= w + CreatureCue.Strike + CreatureCue.Recover then
		return zero(result) -- same sum as Duration, so the end border is exact
	end
	if elapsed < w then
		return blend(result, ZERO, profile.anticipation, elapsed / w, smoothstep)
	end
	local t = elapsed - w
	if t < CreatureCue.Strike then
		return blend(result, profile.anticipation, profile.strike, t / CreatureCue.Strike, easeOut)
	end
	t -= CreatureCue.Strike
	if t < CreatureCue.Recover then
		return blend(result, profile.strike, ZERO, t / CreatureCue.Recover, smoothstep)
	end
	return zero(result)
end

CreatureCue.DrawFraction = 0.6 -- share of the wind-up that draws the weapon back; the rest is the strike

-- shoulder: joint angle; elevation: blade elevation, nil = no wrist (it then follows from the shoulder).
type ArmPose = { shoulder: number, elevation: number? }
local ARM_STYLES: { [string]: { draw: ArmPose, strike: ArmPose } } = {
	swing = {
		draw = { shoulder = 150, elevation = 160 }, -- hand overhead, blade behind
		strike = { shoulder = 60, elevation = 0 },
	},
	thrust = {
		draw = { shoulder = -40, elevation = 0 },
		strike = { shoulder = 70, elevation = 0 },
	},
	-- The part weapons rest at 105 to 110 degrees (tilted back), so only a negative angle brings them forward.
	builtin = {
		draw = { shoulder = 40 },
		strike = { shoulder = -50 },
	},
}

-- Elevation in degrees of a direction in the Body frame (front = -Z, up = +Y).
function CreatureCue.Elevation(y: number, z: number): number
	return math.deg(math.atan2(y, -z))
end

function CreatureCue.SampleArm(style: any, elapsed: any, windup: any, restElevation: any): (number, number)
	local profile = if type(style) == "string" then ARM_STYLES[style] else nil
	if not profile or not isFinite(elapsed) or not isFinite(restElevation) then
		return 0, 0
	end
	if elapsed <= 0 or elapsed >= CreatureCue.Duration(windup) then
		return 0, 0
	end
	local w = CreatureCue.ResolveWindup(windup)
	local drawEnd = w * CreatureCue.DrawFraction
	local rest: ArmPose = { shoulder = 0, elevation = restElevation }
	local from, to, s = rest, profile.draw, 0
	if elapsed < drawEnd then
		s = smoothstep(elapsed / drawEnd)
	elseif elapsed < w then
		local t = (elapsed - drawEnd) / (w - drawEnd)
		from, to, s = profile.draw, profile.strike, t * t -- accelerates into the hit
	elseif elapsed < w + CreatureCue.Strike then
		from, to = profile.strike, profile.strike
	else
		from, to = profile.strike, rest
		s = smoothstep((elapsed - w - CreatureCue.Strike) / CreatureCue.Recover)
	end
	local shoulder = from.shoulder + (to.shoulder - from.shoulder) * s
	if profile.strike.elevation == nil then
		return shoulder, 0
	end
	local a, b = from.elevation or restElevation, to.elevation or restElevation
	return shoulder, a + (b - a) * s - restElevation - shoulder
end

return CreatureCue
