--!strict
-- Tests for MeleeSwingPose (pure), the MeleeAnimations pose data rules and source guards of the procedural swing.
type Case = { name: string, run: (any) -> () }

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-6)
end

local function eachStep(animations: any, fn: (string, number, any) -> ())
	for weaponType, weapon in animations.weapons do
		for index, step in ipairs(weapon.steps) do
			fn(weaponType, index, step)
		end
	end
end

local function copyConfig(animations: any, weaponType: string): any
	-- Deep copy of one weapon so a test can mutate ids without touching the shared module table.
	local original = animations.weapons[weaponType]
	local copy = { resetAfter = original.resetAfter, steps = {} }
	for index, step in ipairs(original.steps) do
		copy.steps[index] = {
			animationId = step.animationId,
			hitDelay = step.hitDelay,
			duration = step.duration,
			pose = step.pose,
		}
	end
	return copy
end

local function contains(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local cases: { Case } = {
	{
		name = "meleeswingpose evaluate is zero at or before the start and at or after the end",
		run = function(s)
			local pose = s.animations.weapons.sword.steps[1].pose
			for _, t in ipairs({ -5, -0.001, 0, 0.5, 0.51, 100 }) do
				local a = s.pose.evaluate(pose, t)
				assert(a.pitch == 0 and a.roll == 0 and a.yaw == 0 and a.waist == 0, "zero at t=" .. t)
			end
			local none = s.pose.evaluate(nil, 0.2)
			assert(none.pitch == 0 and none.waist == 0, "nil pose is zero")
		end,
	},
	{
		name = "meleeswingpose windup peak and strike direction match the keyframes",
		run = function(s)
			local pose = s.animations.weapons.sword.steps[1].pose
			local windup = s.pose.evaluate(pose, 0.1)
			assert(near(windup.pitch, math.rad(70), 1e-4), "pitch 70deg at 0.10")
			assert(near(windup.waist, math.rad(-20), 1e-4), "waist -20deg at 0.10")
			local strike = s.pose.evaluate(pose, 0.2)
			assert(strike.pitch < 0 and near(strike.pitch, math.rad(-20), 1e-4), "strike pitch negative")
			assert(near(strike.roll, math.rad(-25), 1e-4), "strike roll -25deg")
			local mid = s.pose.evaluate(pose, 0.15)
			assert(mid.pitch > strike.pitch and mid.pitch < windup.pitch, "smooth in between")
			assert(near(mid.pitch, math.rad(25), 1e-4), "smoothstep midpoint is the average")
		end,
	},
	{
		name = "meleeswingpose never returns NaN or infinity",
		run = function(s)
			local values = { -math.huge, -1e9, -1, 0, 1e-9, 0.1, 0.25, 0.5, 0.55, 1, 1e9, math.huge, 0 / 0 }
			eachStep(s.animations, function(_, _, step)
				for _, t in ipairs(values) do
					local a = s.pose.evaluate(step.pose, t)
					for _, v in ipairs({ a.pitch, a.roll, a.yaw, a.waist }) do
						assert(v == v and v ~= math.huge and v ~= -math.huge, "finite at t=" .. tostring(t))
					end
				end
			end)
		end,
	},
	{
		name = "meleeanimations every pose obeys the timing rules",
		run = function(s)
			local count = 0
			eachStep(s.animations, function(weaponType, index, step)
				count += 1
				local label = weaponType .. " step " .. index
				local pose = step.pose
				assert(pose ~= nil and #pose >= 4, label .. " has a pose")
				assert(step.duration < 0.6, label .. " duration below the 0.6 s server cooldown")
				assert(step.hitDelay <= 0.15 and step.hitDelay > 0, label .. " hitDelay <= 0.15")
				local first, last = pose[1], pose[#pose]
				assert(first.t == 0, label .. " first keyframe at 0")
				assert(near(last.t, step.duration), label .. " last keyframe at duration")
				for _, frame in ipairs({ first, last }) do
					assert(
						frame.pitch == 0 and frame.roll == 0 and frame.yaw == 0 and frame.waist == 0,
						label .. " zero ends"
					)
				end
				for i = 2, #pose do
					assert(pose[i].t > pose[i - 1].t, label .. " times strictly increasing")
				end
				local from, to = s.pose.strikeWindow(pose)
				assert(from and to, label .. " has a strike window")
				assert(
					step.hitDelay >= from - 0.02 - 1e-9 and step.hitDelay <= to + 1e-9,
					label .. " hitDelay inside strike phase"
				)
				assert(pose[2].pitch > 0, label .. " windup raises the arm")
			end)
			assert(count == 5, "3 sword steps and 2 axe steps")
		end,
	},
	{
		name = "meleeanimations hasAnimation is true with empty ids because of the pose",
		run = function(s)
			assert(s.animations.hasAnimation("sword"), "sword procedural")
			assert(s.animations.hasAnimation("axe"), "axe procedural")
			assert(not s.animations.hasAnimation("pickaxe"), "unknown type")
			assert(not s.animations.hasAnimation(nil), "nil type")
			eachStep(s.animations, function(_, _, step)
				assert(step.animationId == "", "all authored ids still empty")
			end)
		end,
	},
	{
		name = "meleeanimations getConfig keeps hitDelay with a pose and returns it per step",
		run = function(s)
			local config = s.animations.getConfig("sword")
			assert(config.steps[1].hitDelay == 0.12 and config.steps[2].hitDelay == 0.1, "hitDelay kept")
			assert(config.steps[3].hitDelay == 0.15, "hitDelay kept step 3")
			assert(config.steps[1].pose == s.animations.weapons.sword.steps[1].pose, "pose returned")
			assert(config.animationIds[1] == "", "empty id kept")
			assert(s.animations.getConfig("pickaxe") == nil, "unknown type has no config")
		end,
	},
	{
		name = "meleeanimations an authored id wins and a step with neither keeps hitDelay 0",
		run = function(s)
			local original = s.animations.weapons.sword
			local copy = copyConfig(s.animations, "sword")
			copy.steps[1].animationId = "rbxassetid://1"
			copy.steps[2].pose = nil
			s.animations.weapons.sword = copy
			local ok, err = pcall(function()
				local config = s.animations.getConfig("sword")
				assert(
					config.animationIds[1] == "rbxassetid://1",
					"authored id returned (animator prefers it over the pose)"
				)
				assert(config.steps[1].hitDelay == 0.12, "id keeps hitDelay")
				assert(config.steps[2].hitDelay == 0, "neither id nor pose: hitDelay 0 (default toolslash)")
				assert(config.steps[2].pose == nil, "no pose")
				assert(config.steps[3].hitDelay == 0.15, "pose step unchanged")
				for _, step in ipairs(copy.steps) do
					step.animationId = ""
					step.pose = nil
				end
				assert(not s.animations.hasAnimation("sword"), "neither anywhere: hasAnimation false")
			end)
			s.animations.weapons.sword = original
			assert(ok, tostring(err))
		end,
	},
	{
		name = "meleeswingpose source guards: animator, combat contract, server grip and weld",
		run = function(s)
			local animator = s.read("src/client/MeleeAnimator.luau")
			assert(contains(animator, "PreSimulation"), "animator uses PreSimulation")
			assert(contains(animator, "EvaluationThrottled"), "animator checks EvaluationThrottled")
			assert(contains(animator, ".Transform = CFrame.Angles("), "animator writes Transform")
			assert(
				not string.find(animator, "%.C0") and not string.find(animator, "%.C1"),
				"animator never touches C0/C1"
			)
			assert(contains(animator, "_stopProcedural"), "animator disconnects the swing")
			local cancelBody = string.match(animator, "function MeleeAnimator:cancel%(%).-\nend")
			assert(cancelBody and contains(cancelBody, "_stopProcedural"), "cancel disconnects")

			local combat = s.read("src/client/EldoriaCombat.client.luau")
			assert(
				contains(combat, "animator:swing(tool, item and item.weaponType)"),
				"combat still delegates to swing"
			)
			assert(
				contains(combat, "playDefaultSlash(tool)\n\t\tif animator then"),
				"fallback path unchanged"
			)
			assert(not contains(combat, "MeleeSwingPose"), "combat does not know the pose module")

			local server = s.read("src/server/EldoriaServer.server.luau")
			local grips =
				select(2, string.gsub(server, "tool%.Grip = CFrame%.Angles%(math%.rad%(%-50%), 0, 0%)", ""))
			assert(grips == 2, "exactly the sword prototype and the gated melee prototype set the grip")
			assert(
				contains(server, "if data.weaponType ~= nil then\n\t\t\ttool.Grip"),
				"generic branch grip gated by weaponType"
			)
			assert(
				contains(server, "tip.CFrame = handle.CFrame * CFrame.new(0, 0, -3)\n\t\ttip.Parent = tool"),
				"tip placed before parenting"
			)
			assert(contains(server, "weld.Parent = tip"), "weld is parented")
			assert(contains(server, "tip.CanCollide = false"), "blade stays non-colliding")
		end,
	},
}

return cases
