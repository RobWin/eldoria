--!strict
-- The left hand on the haft of the two-handed weapons (src/shared/Eldoria/HaftHand.luau) and the face/body clearance of the
-- two-handed guard rows, on the default R15 model of WeaponGripCases and on the bodies of RosterManifest, KitManifest,
-- KitManifestHumanF and KitManifestRobeliorHumanM (tests/shared/GuardRigs). Offline Lune forward kinematics, not Studio
-- evidence. The client layer itself is tested in RaceGuardCases ("client: haft hand ...").
-- Subject: { guard, driver, poses, animations, grips, model, haft, roblox, load, decode, specs }.
local GuardRigs = require("./GuardRigs")

type Case = { name: string, run: (any) -> () }

local RACES = { "Human", "Elf", "Dwarf", "Orc" }
local VARIANTS = { "axe2h", "hammer2h", "sword2h" }
local BASE: { [string]: string } = { axe2h = "axe", hammer2h = "hammer", sword2h = "sword" }

local FACE_MIN = 0.10 -- studs outside the face rectangle in the front view (the solver aims at 0.12)
local GAP_MAX = 0.25 -- the limit of WeaponGripCases (LEFT_GAP_MAX), now on every body and in every swing
local MEASURED_MIN = 0.04 -- (Dwarf axe2h on the KitManifest torso box measures 0.049) -- haft and head to the torso and head boxes of a measured body
local MODEL_E = 0.42 -- WeaponGripCases.MODEL_E: the default model asks for it, the measured bodies do not

-- Unreachable left grips: "race/body/variant" = largest gap measured (studs). A number here is a documented exception, never
-- a loosened threshold: the case fails when the gap differs from it by more than 0.02 or reaches GAP_MAX.
local GAP_EXCEPTIONS: { [string]: number } = {
	-- the Orc sword2h swing keys on the default model with the Orc scales: the arm is stretched in one key (measured 0.285)
	["Orc/default R15, Orc scales/sword2h"] = 0.285,
}

local function toCFrame(s: any, pose: any): any
	return s.roblox.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* s.roblox.CFrame.fromEulerAnglesYXZ(
			math.rad(pose.rx or 0),
			math.rad(pose.ry or 0),
			math.rad(pose.rz or 0)
		)
end

local function rowFrames(s: any, race: string, variant: string): { [string]: any }
	local out = {}
	for part, pose in pairs(s.guard.get(race, variant)) do
		out[part] = toCFrame(s, pose)
	end
	return out
end

-- The joint values `t` seconds into a swing over the guard, as RaceGuardCases.swingFrames (MeleeAnimator and the guard layer).
local function swingFrames(s: any, race: string, variant: string, step: number, t: number): { [string]: any }
	local out = rowFrames(s, race, variant)
	local duration = s.driver.stepDuration(variant, step)
	local weight = s.driver.weight(t, duration)
	local sweep = s.driver.sweep(race, variant, nil)
	for _, sample in ipairs(s.driver.evaluate(variant, step, t, nil, sweep)) do
		local guarded = out[sample.part] ~= nil
		local below = out[sample.part] or s.roblox.CFrame.identity
		local from = if guarded and sample.fromNeutral then below else toCFrame(s, sample.from)
		local to = if guarded and sample.toNeutral then below else toCFrame(s, sample.to)
		out[sample.part] = below:Lerp(from:Lerp(to, sample.alpha), weight)
	end
	return out
end

local function rigsOf(s: any, race: string): { any }
	local all = GuardRigs.all(s.roblox, function(path: string): any
		return s.load(path, {})
	end)
	local list = {}
	for _, rig in ipairs(all) do
		if table.find(rig.races, race) then
			table.insert(list, rig)
		end
	end
	return list
end

local function envelopes(s: any): { [string]: { any } }
	local v3 = GuardRigs.axeV3Envelope(s.model.TWO_HANDED.axe2h, s.specs(), 0.05)
	local out = {}
	for _, variant in ipairs(VARIANTS) do
		local grip = s.grips.get(BASE[variant])
		out[variant] =
			GuardRigs.guardSamples(s.model, variant, grip.gripPosZ, if variant == "axe2h" then v3 else nil)
	end
	return out
end

-- Pose with the left arm of HaftHand.solve over `pose`; also the solve itself. nil when the body cannot be measured.
local function withHaft(s: any, rig: any, variant: string, pose: { [string]: any }): ({ [string]: any }?, any)
	local grip = s.grips.get(BASE[variant])
	local hand = s.haft.rig(GuardRigs.measured(s.roblox, rig, grip))
	if not hand then
		return nil, nil
	end
	local solved = s.haft.solve(hand, variant, pose)
	if not solved then
		return nil, nil
	end
	local out = table.clone(pose)
	out.LeftUpperArm, out.LeftLowerArm, out.LeftHand =
		solved.LeftUpperArm, solved.LeftLowerArm, solved.LeftHand
	return out, solved
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "haft hand: " .. name, run = run })
end

case(
	"the grip ranges lie on every two-handed haft and clear of head and guard; spear2h and unknown types have none",
	function(s)
		for _, variant in ipairs(VARIANTS) do
			local haft = s.haft.HAFTS[variant]
			local e = s.model.TWO_HANDED[variant]
			assert(haft.at == e.leftAt, variant .. " nominal grip is the leftAt of the envelope")
			assert(haft.min <= haft.at and haft.at <= haft.max, variant .. " nominal inside the range")
			assert(haft.min >= e.butt + 0.25, variant .. " range clear of the butt")
			assert(
				haft.max <= (if variant == "sword2h" then 0.7 else e.from) - 0.2,
				variant .. " range clear of head and guard"
			)
			assert(s.haft.applies(variant), variant)
		end
		for _, other in ipairs({ "spear2h", "sword", "axe", "bow", "staff", 5 } :: { any }) do
			assert(not s.haft.applies(other), tostring(other))
		end
		local rig = s.haft.rig(
			GuardRigs.measured(s.roblox, GuardRigs.default(s.roblox, { 1, 1, 1, 1 }, "d"), s.grips.get("axe"))
		)
		assert(rig and s.haft.solve(rig, "spear2h", {} :: any) == nil, "no solve for spear2h")
		assert(
			s.haft.ORDER > 100 and s.haft.ORDER < 150 and s.haft.ORDER ~= 120,
			"between melee, shield arm and block"
		)
	end
)

case("the v3 axe heads reach about 1.18 studs sideways and the guard envelope covers them", function(s)
	local v3 = GuardRigs.axeV3Envelope(s.model.TWO_HANDED.axe2h, s.specs(), 0)
	assert(#s.specs() >= 6, "six axe v3 specs")
	assert(v3.yMax >= 1.17 and v3.yMax <= 1.19, string.format("half width %.3f", v3.yMax))
	assert(v3.yMax > s.model.TWO_HANDED.axe2h.yMax + 0.5, "much larger than the old axe head")
	assert(v3.from >= 1.0 and v3.tip >= 3.0, "head start and tip")
end)

case(
	"guard rows: weapon, forearms and hands stay out of the front view of the face, on every body of the race",
	function(s)
		local samples = envelopes(s)
		local failures = {}
		for _, race in ipairs(RACES) do
			for _, variant in ipairs(VARIANTS) do
				local grip = s.grips.get(BASE[variant])
				for _, rig in ipairs(rigsOf(s, race)) do
					local pose = rowFrames(s, race, variant)
					local haftPose = withHaft(s, rig, variant, pose)
					for label, shown in pairs({ rows = pose, haft = haftPose or pose }) do
						local f = GuardRigs.frames(s.roblox, rig, shown, grip)
						local face, who = GuardRigs.face(s.roblox, rig, f, samples[variant])
						if face < FACE_MIN then
							table.insert(
								failures,
								string.format(
									"%s %s %s %s face %.3f (%s)",
									race,
									variant,
									rig.name,
									label,
									face,
									who
								)
							)
						end
						local ground, body, head = GuardRigs.clearance(s.roblox, rig, f, samples[variant])
						local bodyMin = if rig.groundY then MODEL_E else MEASURED_MIN
						if body < bodyMin or head < bodyMin or (ground and ground < 0.3 + MODEL_E) then
							table.insert(
								failures,
								string.format(
									"%s %s %s %s body %.3f head %.3f ground %s",
									race,
									variant,
									rig.name,
									label,
									body,
									head,
									tostring(ground)
								)
							)
						end
					end
				end
			end
		end
		assert(#failures == 0, table.concat(failures, "; "))
	end
)

case("the left fingers stay within 0.25 of the haft in every guard and swing key, on every body", function(s)
	local failures = {}
	local seen = 0
	for _, race in ipairs(RACES) do
		for _, variant in ipairs(VARIANTS) do
			local grip = s.grips.get(BASE[variant])
			for _, rig in ipairs(rigsOf(s, race)) do
				local worst = 0
				for step, data in ipairs(s.poses.animations[variant]) do
					local duration = s.driver.stepDuration(variant, step)
					local times =
						{ 0, data.markers.TrailOn, data.markers.Hit, data.markers.TrailOff, duration }
					for _, keyframe in ipairs(data.keyframes) do
						table.insert(times, keyframe.time)
					end
					for i = 0, math.floor(duration * 30) do
						table.insert(times, i / 30)
					end
					for _, t in ipairs(times) do
						local pose = swingFrames(s, race, variant, step, math.clamp(t, 0, duration))
						local shown, solved = withHaft(s, rig, variant, pose)
						assert(shown and solved, rig.name .. " can be measured")
						local f = GuardRigs.frames(s.roblox, rig, shown, grip)
						local gap = GuardRigs.gap(s.roblox, rig, f, solved.at)
						assert(
							solved.at >= s.haft.HAFTS[variant].min - 1e-6
								and solved.at <= s.haft.HAFTS[variant].max + 1e-6,
							"slide range"
						)
						worst = math.max(worst, gap)
						seen += 1
					end
				end
				local name = race .. "/" .. rig.name .. "/" .. variant
				local known = GAP_EXCEPTIONS[name]
				if known then
					if math.abs(worst - known) > 0.02 or known < GAP_MAX then
						table.insert(
							failures,
							string.format("%s documented %.3f, measured %.3f", name, known, worst)
						)
					end
				elseif worst > GAP_MAX then
					table.insert(failures, string.format("%s gap %.3f", name, worst))
				end
			end
		end
	end
	assert(seen > 2000, "many keys were measured: " .. seen)
	assert(#failures == 0, table.concat(failures, "; "))
end)

case(
	"the grip slides: at most 0.7 studs per 1/60 s frame in Dwarf sword2h_2 (measured 0.661, not smoothed)",
	function(s)
		local rig =
			GuardRigs.fromBody(s.roblox, s.load("src/server/KitManifest.luau", {}).body, "dwarf", { "Dwarf" })
		local grip = s.grips.get("sword")
		local hand = assert(s.haft.rig(GuardRigs.measured(s.roblox, rig, grip)))
		local before = nil
		for tenth = 0, 60 do
			local pose = swingFrames(
				s,
				"Dwarf",
				"sword2h",
				2,
				math.min(tenth / 60, s.driver.stepDuration("sword2h", 2))
			)
			local solved = assert(s.haft.solve(hand, "sword2h", pose :: any))
			if before then
				assert(
					math.abs(solved.at - before) < 0.7,
					string.format("grip jumps %.3f", math.abs(solved.at - before))
				)
			end
			before = solved.at
		end
	end
)

-- Sequential solves of every swing at `fps` with the previous grip and the frame time, as the client layer calls them.
-- Returns the largest gap, the largest grip move per second beyond what the limiter alone allows (the reach may force it) and
-- the largest grip move per frame.
local function limited(s: any, rig: any, race: string, variant: string, fps: number): (number, number)
	local grip = s.grips.get(BASE[variant])
	local hand = assert(s.haft.rig(GuardRigs.measured(s.roblox, rig, grip)))
	local worstGap, worstMove = 0, 0
	for step in ipairs(s.poses.animations[variant]) do
		local duration = s.driver.stepDuration(variant, step)
		local before = nil
		for i = 0, math.ceil(duration * fps) do
			local pose = swingFrames(s, race, variant, step, math.min(i / fps, duration))
			local solved =
				assert(s.haft.solve(hand, variant, pose :: any, before, if before then 1 / fps else nil))
			-- the gap of the limited solve, from the arm it returned
			local own = table.clone(pose)
			own.LeftUpperArm, own.LeftLowerArm, own.LeftHand =
				solved.LeftUpperArm, solved.LeftLowerArm, solved.LeftHand
			local f = GuardRigs.frames(s.roblox, rig, own, grip)
			worstGap = math.max(worstGap, GuardRigs.gap(s.roblox, rig, f, solved.at))
			if before then
				worstMove = math.max(worstMove, math.abs(solved.at - before))
			end
			before = solved.at
		end
	end
	return worstGap, worstMove
end

case("the grip limiter keeps the documented gaps in every swing, at 30 and 60 fps, on every body", function(s)
	local failures = {}
	for _, race in ipairs(RACES) do
		for _, variant in ipairs(VARIANTS) do
			for _, rig in ipairs(rigsOf(s, race)) do
				for _, fps in ipairs({ 30, 60 }) do
					local gap, move = limited(s, rig, race, variant, fps)
					local name = race .. "/" .. rig.name .. "/" .. variant
					local known = GAP_EXCEPTIONS[name]
					-- The reach, not the limiter, forces the large moves (measured 0.936 per frame, Dwarf sword2h): a ceiling only.
					if move > 1 then
						table.insert(
							failures,
							string.format("%s@%d grip moves %.3f in a frame", name, fps, move)
						)
					end
					if known then
						if math.abs(gap - known) > 0.02 or known < GAP_MAX then
							table.insert(
								failures,
								string.format("%s@%d documented %.3f, measured %.3f", name, fps, known, gap)
							)
						end
					elseif gap > GAP_MAX then
						table.insert(failures, string.format("%s@%d gap %.3f", name, fps, gap))
					end
				end
			end
		end
	end
	assert(#failures == 0, table.concat(failures, "; "))
end)

case(
	"the grip limiter: one frame never moves the grip farther than the unlimited solve; invalid input is ignored",
	function(s)
		local rig = GuardRigs.default(s.roblox, { 1, 1, 1, 1 }, "d")
		local hand = assert(s.haft.rig(GuardRigs.measured(s.roblox, rig, s.grips.get("axe"))))
		local pose = rowFrames(s, "Human", "axe2h")
		local free = assert(s.haft.solve(hand, "axe2h", pose :: any))
		local range = s.haft.HAFTS.axe2h
		-- From any previous grip one frame never moves the grip farther than the unlimited solve does (or SLIDE_RATE / 60).
		-- In this pose the reach alone decides, so the limiter has no visible effect here (not demonstrated by this case).
		local step = s.haft.SLIDE_RATE / 60
		for i = 0, 17 do
			local previous = range.min + (range.max - range.min) * i / 17
			local moved = assert(s.haft.solve(hand, "axe2h", pose :: any, previous, 1 / 60))
			assert(
				math.abs(moved.at - previous) <= math.max(step, math.abs(free.at - previous)) + 1e-6,
				string.format("from %.3f to %.3f (unlimited %.3f)", previous, moved.at, free.at)
			)
		end
		local after = assert(s.haft.solve(hand, "axe2h", pose :: any, free.at, 1 / 60))
		assert(math.abs(after.at - free.at) < 1e-6, "at rest the grip stays")
		for _, bad in ipairs({ 0 / 0, math.huge } :: { number }) do
			local same = assert(s.haft.solve(hand, "axe2h", pose :: any, bad, 1 / 60))
			assert(math.abs(same.at - free.at) < 1e-6, "invalid previous grip ignored")
			same = assert(s.haft.solve(hand, "axe2h", pose :: any, range.min, bad))
			assert(math.abs(same.at - free.at) < 1e-6, "invalid dt ignored")
		end
	end
)

return cases
