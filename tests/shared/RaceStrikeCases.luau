--!strict
-- Race character of one-handed strikes on the COMPOSED pose (race guard + melee clip + race sweep of the weapon arm + race
-- lean): MeleePoseDriver.sweep / evaluate(..., sweep), RaceMotion.swingOffset, on the offline R15 model of WeaponGripCases
-- (via the kit of RaceGuardCases). All four races x all nine melee weapon types x every step. Lune only, no Studio run.
-- Subject: the one of RaceGuardCases ({ guard, motion, driver, animations, poses, model, roblox, ... }).
type Case = { name: string, run: (any) -> () }

local kit = (require("./RaceGuardCases") :: any).kit
local RACES: { string } = kit.RACES
local TYPES: { string } = kit.TYPES
local TWO_HANDED: { [string]: boolean } = { sword2h = true, axe2h = true, spear2h = true, hammer2h = true }
local ARM = "RightUpperArm"
-- The gates of RaceGuardCases (strike ground, hand-over), unchanged: the race may not loosen them.
local STRIKE = { ground = 0.05, scaledGround = 0.15 }
local HANDOVER = { body = 0.2, head = 0.05 }
-- Weapon pop per 60 fps frame (same limits as RaceGuardCases POP).
local POP = { roll = 45, total = 90 }
-- Allowed worsening against the Human of the same step.
local EDGE_MARGIN = 10 -- degrees between the leading edge and the tip velocity at contact
local BODY_MARGIN = 0.05 -- studs of strike clearance to the body

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "race strike: " .. name, run = run })
end

local function toCFrame(s: any, pose: any): any
	return s.roblox.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* s.roblox.CFrame.fromEulerAnglesYXZ(
			math.rad(pose.rx or 0),
			math.rad(pose.ry or 0),
			math.rad(pose.rz or 0)
		)
end

-- The joint Transforms `t` seconds into a swing as the client writes them. options: noSweep, noLean (the parts to compare).
local function composed(
	s: any,
	race: string,
	weaponType: string,
	step: number,
	t: number,
	options: { noSweep: boolean?, noLean: boolean? }?
): { [string]: any }
	local out = kit.guardFrames(s, race, weaponType)
	local duration = s.driver.stepDuration(weaponType, step)
	local weight = s.driver.weight(t, duration)
	local sweep = if options and options.noSweep then 1 else s.driver.sweep(race, weaponType, nil)
	for _, sample in ipairs(s.driver.evaluate(weaponType, step, t, nil, sweep)) do
		local guarded = out[sample.part] ~= nil
		local below = out[sample.part] or s.roblox.CFrame.identity
		local from = if guarded and sample.fromNeutral then below else toCFrame(s, sample.from)
		local to = if guarded and sample.toNeutral then below else toCFrame(s, sample.to)
		out[sample.part] = below:Lerp(from:Lerp(to, sample.alpha), weight)
	end
	if not (options and options.noLean) then
		local lean, twist = s.motion.swingOffset(
			race,
			s.driver.markers(weaponType, step),
			t,
			s.driver.swingSide(weaponType, step)
		)
		out.UpperTorso *= s.roblox.CFrame.fromEulerAnglesYXZ(-math.rad(lean), math.rad(twist), 0)
	end
	return out
end

local function eachSwing(s: any, run: (string, string, number, any, number) -> ())
	for _, race in ipairs(RACES) do
		for _, weaponType in ipairs(TYPES) do
			for step in ipairs(s.animations.weapons[weaponType].steps) do
				run(
					race,
					weaponType,
					step,
					s.driver.markers(weaponType, step),
					s.driver.stepDuration(weaponType, step)
				)
			end
		end
	end
end

local function scalesOf(race: string): { { number } }
	return if race == "Orc" then { kit.DEFAULT_SCALE, kit.ORC_SCALE } else { kit.DEFAULT_SCALE }
end

-- Lowest ground / body / head clearance of the weapon over [from, to] in 17 samples, and the largest distance of the left
-- hand from the haft of a two-handed weapon.
local function measure(
	s: any,
	race: string,
	weaponType: string,
	step: number,
	scale: { number },
	from: number,
	to: number,
	options: any?
): (number, number, number, number)
	local m = s.model
	local ground, body, head, gap = math.huge, math.huge, math.huge, 0
	for i = 0, 16 do
		local pose = composed(s, race, weaponType, step, from + (to - from) * i / 16, options)
		local f = kit.bodyFrames(s, pose, weaponType, scale)
		local g, b, h = kit.clearance(s, f, weaponType, scale)
		ground, body, head = math.min(ground, g), math.min(body, b), math.min(head, h)
		if TWO_HANDED[weaponType] then
			local fingers = m.point(m.cmul(m.inv(f.handle), f.LeftHand), { 0, -0.15 * scale[2], 0 })
			local along = f.gripZ - m.TWO_HANDED[weaponType].leftAt
			gap = math.max(gap, math.sqrt(fingers[1] ^ 2 + fingers[2] ^ 2 + (fingers[3] - along) ^ 2))
		end
	end
	return ground, body, head, gap
end

case(
	"sweep: 1 for Human, unknown races, two-handed, staff, directional and variant clips; the others inside 0.85 - 1.15",
	function(s)
		local d = s.driver
		for _, weaponType in ipairs(TYPES) do
			for _, race in ipairs({ "Human", "Goblin", "", 5, false } :: { any }) do
				assert(d.sweep(race, weaponType, nil) == 1, "identity " .. tostring(race) .. weaponType)
			end
			for _, race in ipairs({ "Elf", "Dwarf", "Orc" }) do
				local value = d.sweep(race, weaponType, nil)
				if TWO_HANDED[weaponType] or weaponType == "axe" then
					assert(value == 1, "two-handed or axe " .. race .. weaponType)
				else
					assert(value == s.motion.getProfile(race).combat.swingAmplitudeMult, race .. weaponType)
					assert(value >= 0.85 and value <= 1.15 and value ~= 1, "bounds " .. race .. weaponType)
					assert(d.sweep(race, weaponType, d.SHIELD) == 1, "variant " .. race .. weaponType)
				end
			end
		end
		for _, weaponType in ipairs({ "staff", "swordDirectional", "bow", 7 } :: { any }) do
			assert(d.sweep("Orc", weaponType, nil) == 1, "other type " .. tostring(weaponType))
		end
		assert(d.sweep(nil, "sword", nil) == 1, "no race")
		assert(d.sweep("Orc", nil, nil) == 1, "no type")
		local p = s.motion.profiles
		assert(
			d.sweep("Orc", "sword", nil) > 1
				and d.sweep("Elf", "sword", nil) > 1
				and d.sweep("Dwarf", "sword", nil) < 1,
			"Orc and Elf wider, Dwarf narrower"
		)
		assert(p.Orc.combat.swingAmplitudeMult > p.Elf.combat.swingAmplitudeMult, "Orc widest")
	end
)

case(
	"evaluate: only the weapon arm turns, by the sweep, neutral ends and everything else exactly as tuned",
	function(s)
		local d = s.driver
		local scaledSamples = 0
		eachSwing(s, function(race, weaponType, step, _, duration)
			local sweep = d.sweep(race, weaponType, nil)
			for i = -2, 44 do
				local t = duration * i / 40
				local plain = d.evaluate(weaponType, step, t)
				local swept = d.evaluate(weaponType, step, t, nil, sweep)
				assert(#plain == #swept, "same parts")
				for index, a in ipairs(plain) do
					local b = swept[index]
					assert(a.part == b.part and a.alpha == b.alpha, "part order and alpha")
					assert(a.fromNeutral == b.fromNeutral and a.toNeutral == b.toNeutral, "neutral flags")
					for _, side in ipairs({ "from", "to" }) do
						for _, field in ipairs({ "rx", "ry", "rz", "x", "y", "z" }) do
							local expected = (a :: any)[side][field]
							local neutral = (a :: any)[side .. "Neutral"]
							if a.part == ARM and not neutral and field:sub(1, 1) == "r" then
								expected *= sweep
							end
							assert(
								math.abs((b :: any)[side][field] - expected) < 1e-12,
								a.part .. " " .. field
							)
						end
					end
					if a.part == ARM and sweep ~= 1 then
						scaledSamples += 1
					end
				end
			end
		end)
		assert(scaledSamples > 1000, "the arm was scaled " .. scaledSamples)
		local nan = d.evaluate("sword", 1, 0.1, nil, 0 / 0)
		local plain = d.evaluate("sword", 1, 0.1)
		for index, a in ipairs(plain) do
			assert(a.rx == nan[index].rx and a.from.rx == nan[index].from.rx, "NaN sweep is no sweep")
		end
	end
)

case(
	"composed pose: Human is the untouched swing, every race starts and ends in its guard, markers unchanged",
	function(s)
		eachSwing(s, function(race, weaponType, step, markers, duration)
			local name = string.format("%s %s_%d", race, weaponType, step)
			local data = s.poses.get(weaponType, step)
			for _, key in ipairs({ "TrailOn", "Hit", "TrailOff", "End" }) do
				assert(markers[key] == data.markers[key], name .. " marker " .. key)
			end
			assert(duration == data.keyframes[#data.keyframes].time, name .. " duration")
			local guard = kit.guardFrames(s, race, weaponType)
			for _, t in ipairs({ 0, duration, duration + s.driver.FADE_OUT }) do
				local now = composed(s, race, weaponType, step, t)
				for part, frame in pairs(guard) do
					assert(kit.angleBetween(frame, now[part]) < 0.1, name .. " off the guard: " .. part)
				end
			end
			if race == "Human" then
				for i = 0, 40 do
					local t = duration * i / 40
					local mine, theirs =
						composed(s, race, weaponType, step, t), kit.swingFrames(s, race, weaponType, step, t)
					for part, frame in pairs(theirs) do
						assert(kit.angleBetween(frame, mine[part]) < 1e-3, name .. " Human changed: " .. part)
					end
				end
			end
		end)
	end
)

-- Angle between the leading edge (Handle -Y) and the velocity of a point near the weapon tip at the Hit marker.
local function edgeAngle(s: any, race: string, weaponType: string, step: number, scale: { number }): number
	local m = s.model
	local hit = s.driver.markers(weaponType, step).Hit
	local function tip(t: number): ({ number }, any)
		local f = kit.bodyFrames(s, composed(s, race, weaponType, step, t), weaponType, scale)
		return m.point(f.handle, { 0, 0, -2 }), f.handle
	end
	local a = tip(hit - 1 / 240)
	local b = tip(hit + 1 / 240)
	local _, handle = tip(hit)
	local v = { b[1] - a[1], b[2] - a[2], b[3] - a[3] }
	local edge = { -handle.R[1][2], -handle.R[2][2], -handle.R[3][2] }
	local dot = edge[1] * v[1] + edge[2] * v[2] + edge[3] * v[3]
	local length = math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2)
	return math.deg(math.acos(math.clamp(dot / math.max(length, 1e-9), -1, 1)))
end

case(
	"the edge leads the tip at contact no worse than for the Human, the strike keeps its ground and haft",
	function(s)
		local failures = {}
		eachSwing(s, function(race, weaponType, step, markers, duration)
			local name = string.format("%s %s_%d", race, weaponType, step)
			for _, scale in ipairs(scalesOf(race)) do
				if race ~= "Human" and not TWO_HANDED[weaponType] then
					local human = edgeAngle(s, "Human", weaponType, step, kit.DEFAULT_SCALE)
					local got = edgeAngle(s, race, weaponType, step, scale)
					if not (got <= human + EDGE_MARGIN) then
						table.insert(failures, string.format("%s edge %.1f vs Human %.1f", name, got, human))
					end
				end
				-- The strike ground gate of RaceGuardCases, on the composed pose.
				local ground = measure(s, race, weaponType, step, scale, markers.TrailOn, markers.TrailOff)
				local tuned = measure(
					s,
					race,
					weaponType,
					step,
					scale,
					markers.TrailOn,
					markers.TrailOff,
					{ noSweep = true }
				)
				local limit = if scale == kit.ORC_SCALE then STRIKE.scaledGround else STRIKE.ground
				if not (ground >= limit) then
					table.insert(failures, string.format("%s strike ground %.3f < %.2f", name, ground, limit))
				end
				-- Wind-up and follow-through: the weapon stays off the ground as far as the tuned strike does (as in RaceGuardCases, the
				-- floor comes from the strike without the race sweep), off body and head.
				for _, span in ipairs({ { 0, markers.TrailOn }, { markers.TrailOff, duration } }) do
					local g, b, h = measure(s, race, weaponType, step, scale, span[1], span[2])
					if g < math.min(0.6, tuned - 0.05) or b < HANDOVER.body or h < HANDOVER.head then
						table.insert(failures, string.format("%s hand-over %.2f %.2f %.2f", name, g, b, h))
					end
				end
			end
		end)
		assert(#failures == 0, table.concat(failures, "; "))
	end
)

case(
	"body clearance of the strike is not worse than the Human's; the two-handed left hand keeps the haft",
	function(s)
		local failures = {}
		eachSwing(s, function(race, weaponType, step, markers, duration)
			local name = string.format("%s %s_%d", race, weaponType, step)
			for _, scale in ipairs(scalesOf(race)) do
				local _, body = measure(s, race, weaponType, step, scale, markers.TrailOn, markers.TrailOff)
				local plain = select(
					2,
					measure(
						s,
						race,
						weaponType,
						step,
						scale,
						markers.TrailOn,
						markers.TrailOff,
						{ noSweep = true, noLean = true }
					)
				)
				if not (body >= plain - BODY_MARGIN) then
					table.insert(failures, string.format("%s body %.3f vs unswept %.3f", name, body, plain))
				end
				if race ~= "Human" and not TWO_HANDED[weaponType] then
					local human = select(
						2,
						measure(
							s,
							"Human",
							weaponType,
							step,
							kit.DEFAULT_SCALE,
							markers.TrailOn,
							markers.TrailOff
						)
					)
					if not (body >= math.min(human, 0.2) - BODY_MARGIN) then
						table.insert(failures, string.format("%s body %.3f vs Human %.3f", name, body, human))
					end
				end
				if TWO_HANDED[weaponType] then
					-- The lean turns the torso, which carries both arms; the arm sweep does not apply to two hands.
					local _, _, _, gap = measure(s, race, weaponType, step, scale, 0, duration)
					local _, _, _, bare = measure(
						s,
						race,
						weaponType,
						step,
						scale,
						0,
						duration,
						{ noSweep = true, noLean = true }
					)
					assert(
						math.abs(gap - bare) < 1e-6,
						string.format("%s left hand %.6f vs %.6f", name, gap, bare)
					)
				end
			end
		end)
		assert(#failures == 0, table.concat(failures, "; "))
	end
)

case("the weapon rolls <= 45 and turns < 90 deg per 60 fps frame in every composed swing", function(s)
	local failures, swings = {}, 0
	eachSwing(s, function(race, weaponType, step, _, duration)
		swings += 1
		local previous: any = nil
		for k = 0, math.ceil((duration + s.driver.FADE_OUT) * 60) do
			local handle = kit.bodyFrames(
				s,
				composed(s, race, weaponType, step, k / 60),
				weaponType,
				kit.DEFAULT_SCALE
			).handle.R
			if previous then
				local roll, total = s.model.handleTurn(previous, handle)
				if not (roll <= POP.roll and total < POP.total) then
					table.insert(
						failures,
						string.format("%s %s_%d frame %d %.1f/%.1f", race, weaponType, step, k, roll, total)
					)
				end
			end
			previous = handle
		end
	end)
	assert(#failures == 0, table.concat(failures, "; "))
	assert(swings == 92, "4 races x 23 steps: " .. swings)
end)

return cases
