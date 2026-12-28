--!strict
-- The per-spell cast clips (src/shared/Eldoria/SpellPoseData.luau, weapon type spellCast) through the real MeleePoseDriver,
-- and the staff direction of the ember_lance clip on the offline R15 model of WeaponGripCases. The model is approximate and
-- nothing here ran in Studio.
-- Subject: { spell = SpellPoseData, driver = MeleePoseDriver, poses = MeleePoseData, grips = WeaponGrips,
--            catalog = SpellCatalog, read = fs.readFile }
type Case = { name: string, run: (any) -> () }

local model = (require("./WeaponGripCases") :: any).model
local checksum = (require("./MeleePathReportCases") :: any).checksum

-- Pinned pair: when a clip changes, bump SpellPoseData.POSE_REV and update both.
local PINNED_POSE_REV = 2
local PINNED_CHECKSUM = "869e2b10"

local TYPE = "spellCast"
local FRAME = 1 / 60
-- Thresholds, declared before the final tuning (offline FK, not Studio). Staff shapes: butt / head studs from the fist.
local SHAPES: { { any } } = {
	{ "elder 2.21/3.79", 2.21, 3.79 },
	{ "dwarf 2.35/2.65", 2.35, 2.65 },
	{ "archmage 2.43/4.07", 2.43, 4.07 },
	{ "total 4 butt 1.4", 1.4, 2.6 },
	{ "total 6 butt 2.3", 2.3, 3.7 },
}
local SHAFT_RADIUS = 0.25
local BODY_CLEARANCE = 0.1 -- shaft surface to torso, thigh and head boxes over the whole clip
local GROUND_CLEARANCE = 0.5 -- every shaft sample above the ground plane of the model
local DRAW_LEAN_BACK = 15 -- degrees past the vertical at the full draw
local DRAW_TIP_BEHIND = 1 -- studs behind the root at the full draw (tip z, +z = back)
local RELEASE_ELEVATION = { 10, 40 } -- staff head above horizontal at Hit
local RELEASE_AZIMUTH = 15 -- degrees off straight ahead at Hit
local RELEASE_REACH = 3.5 -- studs of the tip ahead of the root at Hit
local TIP_TRAVEL = 6 -- studs the tip moves from the full draw to Hit
local MAX_STEP = 60 -- degrees one rotation field may change within one 1/60 s frame

local function apply(m: any, v: { number }): { number }
	return {
		m[1][1] * v[1] + m[1][2] * v[2] + m[1][3] * v[3],
		m[2][1] * v[1] + m[2][2] * v[2] + m[2][3] * v[3],
		m[3][1] * v[1] + m[3][2] * v[2] + m[3][3] * v[3],
	}
end

local function clipOf(s: any): any
	return s.spell.get(s.spell.stepFor("ember_lance"))
end

-- Staff head direction at time t: degrees past the vertical towards the front (negative = leaning back), elevation above
-- horizontal, azimuth from straight ahead (+ = left).
local function aim(s: any, t: number): (number, number, number)
	local grip = s.grips.get("staff")
	local f = model.frames(clipOf(s).keyframes, t, grip.gripPitchDeg, 0)
	local d = apply(f.handle.R, { 0, 0, -1 })
	return math.deg(math.atan2(-d[3], d[2])),
		math.deg(math.asin(math.clamp(d[2], -1, 1))),
		math.deg(math.atan2(-d[1], -d[3]))
end

local function tipAt(s: any, t: number, head: number): { number }
	local grip = s.grips.get("staff")
	local f = model.frames(clipOf(s).keyframes, t, grip.gripPitchDeg, 0)
	return model.point(f.handle, { 0, 0, -head })
end

-- Smallest shaft surface distance to the torso, thigh and head boxes, and the lowest shaft sample above the ground.
local function clearance(s: any, t: number, butt: number, head: number): (number, number)
	local grip = s.grips.get("staff")
	local f = model.frames(clipOf(s).keyframes, t, grip.gripPitchDeg, 0)
	local boxes: { { any } } = {
		{ f.lower, { 1, 0.2, 0.5 } },
		{ f.upper, { 1, 0.8, 0.5 } },
		{ f.rightThigh, { 0.5, 0.61, 0.5 } },
		{ f.leftThigh, { 0.5, 0.61, 0.5 } },
		{ model.cmul(f.upper, model.T(0, 1.4, 0)), { 0.6, 0.6, 0.6 } },
	}
	local body, ground = math.huge, math.huge
	for i = 0, 24 do
		local p = model.point(f.handle, { 0, 0, butt - (butt + head) * i / 24 })
		ground = math.min(ground, p[2] - SHAFT_RADIUS - model.GROUND_Y)
		for _, box in ipairs(boxes) do
			body = math.min(body, model.boxDistance(box[1], box[2], p) - SHAFT_RADIUS)
		end
	end
	return body, ground
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "spell poses: " .. name, run = run })
end

case(
	"ember_lance has one valid clip, played only as the type spellCast, Hit at the end of the spell's windup",
	function(s)
		local clip = clipOf(s)
		local windup = s.catalog.spells.ember_lance.phases[1]
		assert(windup.name == "windup" and windup.seconds == 0.55, "the catalogue windup is 0.55 s")
		assert(s.spell.WEAPON_TYPE == TYPE and #s.spell.clips == #s.spell.ids, "one clip per id")
		assert(s.spell.stepFor("ember_lance") == 1 and s.spell.get(1) == clip, "ember_lance is step 1")
		local errors = s.spell.validate(clip, windup.seconds)
		assert(#errors == 0, table.concat(errors, "; "))
		assert(clip.markers.End > 1.1 and clip.markers.End < 1.3, "about 1.2 s")
		assert(s.poses.animations[TYPE] == nil and s.poses.get(TYPE, 1) == nil, "not a MeleePoseData type")
		assert(s.driver.stepDuration(TYPE, 1) == clip.markers.End, "driver duration")
		assert(s.driver.markers(TYPE, 1).Hit == windup.seconds, "driver Hit")
		assert(s.driver.markers(TYPE, 1).Hit ~= clip.markers.End, "markers are a copy of the clip")
		assert(#s.driver.evaluate(TYPE, 1, 0.3) > 0, "driver samples the clip")
		assert(s.driver.markers(TYPE, 14) == nil and #s.driver.evaluate(TYPE, 14, 0) == 0, "no clip 14")
		assert(s.driver.stepDuration(TYPE, 14) == 0, "no duration without a clip")
		assert(s.spell.FADE_OUT == s.driver.FADE_OUT, "the fade-out of the driver")
		assert(
			clip.markers.End + s.driver.FADE_OUT <= s.spell.MAX_LENGTH,
			"over before the next cast (1.5 s)"
		)
		assert(s.driver.variant(TYPE, 1, true) == nil, "no shield variant")
	end
)

case("dispatch: its own revision, the other weapon types keep theirs and their clips", function(s)
	assert(s.driver.poseRev(TYPE) == s.spell.POSE_REV, "own revision in the path log")
	assert(
		s.driver.poseRev(TYPE, s.driver.SHIELD) == s.poses.SHIELD_REV,
		"a shield variant is not a spell clip"
	)
	assert(
		s.driver.poseRev("staff") == s.poses.POSE_REV and s.driver.poseRev("sword") == s.poses.POSE_REV,
		"melee"
	)
	assert(s.driver.poseRev("swordDirectional") ~= nil, "directional keeps its own")
	local staff = s.driver.markers("staff", 1)
	assert(staff.Hit == 0.15 and staff.End == 0.5, "the generic staff cast is unchanged")
	assert(s.driver.stepDuration("staff", 1) == 0.5, "generic duration")
	assert(s.driver.markers("sword", 1) ~= nil and s.driver.markers("bow", 1) == nil, "others unchanged")
	assert(s.driver.markers(nil, 1) == nil and s.driver.markers(TYPE, nil) == nil, "bad input")
	assert(s.driver.swingSide(TYPE, 1) == 1 or s.driver.swingSide(TYPE, 1) == -1, "a side")
end)

case("stepFor: every catalogue spell has its own step, ember_lance stays 1, bad input has none", function(s)
	assert(#s.spell.ids == #s.catalog.IDS and #s.spell.clips == #s.spell.ids, "one clip per catalogue spell")
	for _, id in ipairs(s.catalog.IDS) do
		assert(s.spell.stepFor(id) ~= nil, id)
	end
	assert(s.spell.stepFor("ember_lance") == 1, "ember_lance is step 1")
	local bads: { any } = { 1, true, false, {}, "", "nope" }
	for _, bad in ipairs(bads) do
		assert(s.spell.stepFor(bad) == nil, "bad id " .. tostring(bad))
	end
	assert(s.spell.stepFor(nil) == nil, "nil")
end)

case(
	"every spell clip is valid, Hit is the end of its first phase, End plus fade-out fits, grove_bloom is short",
	function(s)
		local names: { [string]: boolean } = {}
		for _, id in ipairs(s.catalog.IDS) do
			local step = s.spell.stepFor(id)
			local clip = s.spell.get(step)
			local first = s.catalog.spells[id].phases[1]
			assert(first.seconds ~= nil, id .. " first phase has a duration")
			local errors = s.spell.validate(clip, first.seconds)
			assert(#errors == 0, id .. ": " .. table.concat(errors, "; "))
			assert(s.driver.markers(TYPE, step).Hit == first.seconds, id .. " driver Hit")
			assert(s.driver.stepDuration(TYPE, step) == clip.markers.End, id .. " driver duration")
			assert(clip.markers.End + s.driver.FADE_OUT <= 1.5 + 1e-9, id .. " over before the next cast")
			assert(
				clip.markers.TrailOn < clip.markers.Hit and clip.markers.Hit < clip.markers.TrailOff,
				id .. " order"
			)
			assert(clip.markers.End - clip.markers.TrailOff >= 0.15 - 1e-9, id .. " has a recovery")
			assert(names[clip.name] == nil and clip.name == "spell_" .. id, id .. " own name")
			names[clip.name] = true
			-- Natural arms: the elbows and wrists bend on one axis only (no twisted forearms or hands).
			for _, keyframe in ipairs(clip.keyframes) do
				for _, part in ipairs({ "RightLowerArm", "LeftLowerArm", "RightHand", "LeftHand" }) do
					local pose = keyframe.poses[part]
					assert(
						pose == nil or ((pose.ry or 0) == 0 and (pose.rz or 0) == 0),
						id .. " " .. part .. " twisted"
					)
				end
			end
		end
		local grove = s.spell.get(s.spell.stepFor("grove_bloom"))
		assert(
			grove.markers.End + s.driver.FADE_OUT <= 1.33 + 1e-9,
			"grove_bloom fits the 80-frame client test"
		)
	end
)

case(
	"the families are distinct poses: thrust, sweep, raise, plant, ward and offering differ at the release",
	function(s)
		local function release(id: string): any
			local clip = s.spell.get(s.spell.stepFor(id))
			for _, keyframe in ipairs(clip.keyframes) do
				if keyframe.time == clip.markers.Hit then
					return keyframe.poses
				end
			end
			error("no release key")
		end
		local thrust, sweep, raise = release("storm_thread"), release("moon_crescent"), release("shard_rain")
		local plant, ward, offering = release("thorn_grasp"), release("prism_ward"), release("silver_pool")
		assert(raise.RightUpperArm.rx >= 120 and raise.LeftUpperArm.rx >= 120, "raise: both arms overhead")
		assert(plant.LowerTorso.y <= -0.18 and plant.UpperTorso.rx <= -18, "plant: crouch and lean down")
		assert(ward.LeftHand.rx <= -50 and ward.LeftUpperArm.rx >= 85, "ward: the palm pushes out")
		assert(sweep.UpperTorso.ry >= 25 and sweep.RightUpperArm.ry >= 20, "sweep: the arm crosses the body")
		assert(thrust.RightLowerArm.rx <= 10 and thrust.LowerTorso.z <= -0.25, "thrust: straight arm, lunge")
		assert(offering.RightUpperArm.rz >= 20 and offering.LeftUpperArm.rz >= 20, "offering: arms open")
		assert(thrust.RightUpperArm.rx < raise.RightUpperArm.rx - 50, "thrust differs from raise")
		-- The same family is retimed and scaled per spell, not copied.
		assert(release("light_thread").LowerTorso.z > thrust.LowerTorso.z, "light_thread is a softer thrust")
	end
)

case("validate names every broken rule", function(s)
	local function broken(change: (any) -> ()): string
		local clip = clipOf(s)
		local copy: any = { markers = table.clone(clip.markers), keyframes = {} }
		for index, keyframe in ipairs(clip.keyframes) do
			copy.keyframes[index] = table.clone(keyframe)
			copy.keyframes[index].poses = table.clone(keyframe.poses)
		end
		change(copy)
		return table.concat(s.spell.validate(copy, 0.55), "; ")
	end
	local function expect(needle: string, change: (any) -> ())
		local text = broken(change)
		assert(string.find(text, needle, 1, true), needle .. " in: " .. text)
	end
	assert(broken(function() end) == "", "the clip itself is valid")
	expect("needs keyframes", function(copy)
		copy.keyframes = nil
	end)
	expect("time is not increasing", function(copy)
		copy.keyframes[3].time = copy.keyframes[2].time
	end)
	expect("unknown part", function(copy)
		copy.keyframes[2].poses.Tail = { rx = 1 }
	end)
	expect("RightHand.rx", function(copy)
		copy.keyframes[2].poses.RightHand = { rx = 0 / 0 }
	end)
	expect("easing", function(copy)
		copy.keyframes[2].easing = "Bounce"
	end)
	expect("marker Hit has no keyframe", function(copy)
		copy.markers.Hit = 0.551
	end)
	expect("Hit is not the end of the wind-up", function(copy)
		copy.markers.Hit = 0.7 -- a keyframe, but not the end of the windup
	end)
	expect("End is not the last keyframe", function(copy)
		copy.markers.End = 0.85
	end)
	expect("longer than MAX_LENGTH", function(copy)
		copy.keyframes[#copy.keyframes].time = 1.6
		copy.markers.End = 1.6
	end)
	expect("is not neutral", function(copy)
		copy.keyframes[#copy.keyframes].poses.UpperTorso = { ry = 3 }
	end)
end)

case(
	"keyframes: crouch and twist back, reach with the off hand, drive forward at the release, hold, recover",
	function(s)
		local clip = clipOf(s)
		local keys = clip.keyframes
		local function at(time: number): any
			for _, keyframe in ipairs(keys) do
				if keyframe.time == time then
					return keyframe.poses
				end
			end
			error("no keyframe at " .. time)
		end
		local draw, release, recoil = at(clip.markers.TrailOn), at(clip.markers.Hit), at(0.7)
		assert(keys[1].time == 0 and keys[#keys].time == clip.markers.End, "from 0 to End")
		assert(draw.LowerTorso.y < 0 and draw.LowerTorso.z > 0, "anticipation: a small crouch, weight back")
		assert(
			draw.UpperTorso.ry <= -25 and draw.Head.ry >= 20,
			"the torso turns back, the head keeps the target"
		)
		assert(draw.LeftUpperArm.rx >= 85 and draw.LeftUpperArm.ry >= 20, "the off hand reaches forward")
		assert(draw.RightUpperArm.rx >= 100, "the staff arm is raised")
		assert(
			release.UpperTorso.ry > 0 and release.UpperTorso.ry - draw.UpperTorso.ry >= 35,
			"torso drives through"
		)
		assert(
			release.UpperTorso.rx <= -10 and release.LowerTorso.z <= -0.3,
			"forward lean and step-like lunge"
		)
		assert(release.LowerTorso.z - draw.LowerTorso.z <= -0.45, "the lunge is at least 0.45 studs")
		assert(release.RightLowerArm.rx <= 20, "the thrust straightens the elbow")
		assert(recoil.UpperTorso.rx > release.UpperTorso.rx, "recoil: the body rocks back")
		local _, hitElevation = aim(s, clip.markers.Hit)
		local _, recoilElevation = aim(s, 0.7)
		assert(recoilElevation > hitElevation + 5, "recoil: the staff head kicks up")
		assert(
			clip.markers.TrailOff > clip.markers.Hit and clip.markers.End - clip.markers.TrailOff >= 0.3,
			"recovery"
		)
		assert(at(0.85).RightUpperArm.rx > 0, "a hold key before the recovery")
		-- Easing: the release is reached fast (In into it, Out away from it), every other leg is a smooth one.
		for _, keyframe in ipairs(keys) do
			assert(keyframe.easing == "Linear" or keyframe.easing == "CubicV2", "supported easing")
		end
		assert(keys[3].easing == "CubicV2" and keys[3].direction == "In", "accelerates into the release")
		assert(keys[4].easing == "CubicV2" and keys[4].direction == "Out", "decelerates after it")
	end
)

case(
	"offline FK: full draw leans the staff back, release points its head forward and up at the target",
	function(s)
		local clip = clipOf(s)
		local lean = aim(s, clip.markers.TrailOn)
		assert(lean <= -DRAW_LEAN_BACK, string.format("draw lean %.1f", lean))
		local _, elevation, azimuth = aim(s, clip.markers.Hit)
		assert(
			elevation >= RELEASE_ELEVATION[1] and elevation <= RELEASE_ELEVATION[2],
			string.format("release elevation %.1f", elevation)
		)
		assert(math.abs(azimuth) <= RELEASE_AZIMUTH, string.format("release azimuth %.1f", azimuth))
		for _, shape in ipairs(SHAPES) do
			local head = shape[3]
			local drawn, released = tipAt(s, clip.markers.TrailOn, head), tipAt(s, clip.markers.Hit, head)
			assert(drawn[3] >= DRAW_TIP_BEHIND, string.format("%s draw tip z %.2f", shape[1], drawn[3]))
			assert(drawn[2] >= 3, string.format("%s draw tip high %.2f", shape[1], drawn[2]))
			assert(
				released[3] <= -RELEASE_REACH,
				string.format("%s release tip z %.2f", shape[1], released[3])
			)
			assert(
				released[2] >= model.GROUND_Y + 3,
				string.format("%s release tip above the ground %.2f", shape[1], released[2])
			)
			local travel = math.sqrt(
				(released[1] - drawn[1]) ^ 2 + (released[2] - drawn[2]) ^ 2 + (released[3] - drawn[3]) ^ 2
			)
			assert(travel >= TIP_TRAVEL, string.format("%s tip travel %.2f", shape[1], travel))
		end
		-- The generic staff cast must not pass this check: the clip is its own thing (control: it leans back less).
		local generic = s.poses.get("staff", 1)
		local grip = s.grips.get("staff")
		local f = model.frames(generic.keyframes, generic.markers.TrailOn, grip.gripPitchDeg, 0)
		local d = apply(f.handle.R, { 0, 0, -1 })
		assert(
			math.deg(math.atan2(-d[3], d[2])) > -DRAW_LEAN_BACK,
			"control: the generic cast does not lean back"
		)
	end
)

case("offline FK: the shaft keeps clear of torso, thighs, head and ground over the whole clip", function(s)
	local end_ = clipOf(s).markers.End
	local worstBody, worstGround = math.huge, math.huge
	for k = 0, math.floor(end_ / FRAME + 1e-6) do
		for _, shape in ipairs(SHAPES) do
			local body, ground = clearance(s, k * FRAME, shape[2], shape[3])
			worstBody, worstGround = math.min(worstBody, body), math.min(worstGround, ground)
			assert(body >= BODY_CLEARANCE, string.format("%s t=%.3f body %.3f", shape[1], k * FRAME, body))
			assert(
				ground >= GROUND_CLEARANCE,
				string.format("%s t=%.3f ground %.3f", shape[1], k * FRAME, ground)
			)
		end
	end
	-- Control: the thresholds can fail (a staff pushed into the body is rejected).
	assert(worstBody < 1.5 and worstGround < 3, "the checks measure something")
end)

case("no rotation field jumps more than 60 degrees in one frame, the ends are the ready pose", function(s)
	local clip = clipOf(s)
	local previous: { [string]: any } = {}
	local worst = 0
	for k = 0, math.floor(clip.markers.End / FRAME + 1e-6) do
		for _, sample in ipairs(s.driver.evaluate(TYPE, 1, k * FRAME)) do
			local before = previous[sample.part]
			if before then
				for _, field in ipairs({ "rx", "ry", "rz" }) do
					worst = math.max(worst, math.abs(sample[field] - before[field]))
				end
			end
			previous[sample.part] = sample
		end
	end
	assert(worst < MAX_STEP, string.format("largest step %.1f degrees per frame", worst))
	for _, sample in ipairs(s.driver.evaluate(TYPE, 1, 0)) do
		local rest = s.poses.NEUTRAL[sample.part] or {}
		assert(
			sample.rx == (rest.rx or 0) and sample.ry == 0 and sample.rz == 0,
			sample.part .. " ready at 0"
		)
	end
	for _, sample in ipairs(s.driver.evaluate(TYPE, 1, clip.markers.End)) do
		local rest = s.poses.NEUTRAL[sample.part] or {}
		assert(
			sample.rx == (rest.rx or 0) and sample.ry == 0 and sample.rz == 0,
			sample.part .. " ready at End"
		)
	end
	assert(
		#s.driver.evaluate(TYPE, 1, clip.markers.End + 1) == #s.driver.evaluate(TYPE, 1, 0),
		"held after End"
	)
end)

case("the client passes the spell id, the animator and the melee data are untouched", function(s)
	local client = s.read("src/client/EldoriaSpellCast.client.luau")
	assert(
		string.find(client, "playPose(caster, character, root, tool, message.spellId)", 1, true),
		"spell id passed"
	)
	assert(string.find(client, "SpellPoseData.stepFor(spellId)", 1, true), "step looked up")
	assert(string.find(client, "SpellPoseData.WEAPON_TYPE", 1, true), "weapon type of the clip")
	assert(
		string.find(client, 'POSE_TYPE, POSE_STEP = "staff", 1', 1, true),
		"the generic cast is the default"
	)
	for _, path in ipairs({ "src/client/MeleeAnimator.luau", "src/shared/Eldoria/MeleePoseData.luau" }) do
		assert(not string.find(s.read(path), "SpellPoseData", 1, true), path .. " does not know spell clips")
	end
	assert(s.poses.animations.staff[1].markers.Hit == 0.15, "MeleePoseData.staff keeps the 0.15 s send delay")
end)

case("the clip is pinned to POSE_REV by a checksum", function(s)
	local actual = checksum(s.spell.clips)
	assert(
		s.spell.POSE_REV == PINNED_POSE_REV and actual == PINNED_CHECKSUM,
		"clip changed: bump SpellPoseData.POSE_REV and update the pinned pair, checksum=" .. actual
	)
end)

return cases
