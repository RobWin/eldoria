--!strict
-- Tests for src/shared/Eldoria/MeleePoseDriver.luau (procedural swing sampler over the real MeleePoseData),
-- the MeleeAnimations procedural/authored rules, and source guards of the client driver, the combat
-- contract and the server grip/blade weld.
-- subject = { driver = MeleePoseDriver, poses = MeleePoseData, animations = MeleeAnimations, read = fs.readFile }
type Case = { name: string, run: (any) -> () }

local FIELDS = { "rx", "ry", "rz", "x", "y", "z" }

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-6)
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function field(pose: any, name: string): number
	local value = pose and pose[name]
	return if type(value) == "number" then value else 0
end

local function eachStep(animations: any, fn: (string, number, any) -> ())
	for weaponType, weapon in pairs(animations.weapons) do
		for index, step in ipairs(weapon.steps) do
			fn(weaponType, index, step)
		end
	end
end

local function byPart(samples: { any }): { [string]: any }
	local map = {}
	for _, sample in ipairs(samples) do
		map[sample.part] = sample
	end
	return map
end

local function contains(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- Deep copy of one weapon so a test can mutate it without touching the shared module table.
local function copyWeapon(animations: any, weaponType: string): any
	local original = animations.weapons[weaponType]
	local copy = { resetAfter = original.resetAfter, steps = {} }
	for index, step in ipairs(original.steps) do
		copy.steps[index] = {
			animationId = step.animationId,
			hitDelay = step.hitDelay,
			duration = step.duration,
			procedural = step.procedural,
		}
	end
	return copy
end

local cases: { Case } = {
	{
		name = "meleedriver evaluate equals MeleePoseData.sample at every keyframe time",
		run = function(s)
			local checked = 0
			eachStep(s.animations, function(weaponType, index)
				local data = s.poses.get(weaponType, index)
				local parts = s.poses.partsUsed(data)
				for _, keyframe in ipairs(data.keyframes) do
					local samples = s.driver.evaluate(weaponType, index, keyframe.time)
					assert(#samples == #parts, weaponType .. " " .. index .. " one sample per used part")
					local expected = s.poses.sample(data.keyframes, keyframe.time)
					for _, sample in ipairs(samples) do
						for _, name in ipairs(FIELDS) do
							assert(
								near(sample[name], field(expected[sample.part], name)),
								string.format(
									"%s %d t=%.3f %s.%s driver %.4f sample %.4f",
									weaponType,
									index,
									keyframe.time,
									sample.part,
									name,
									sample[name],
									field(expected[sample.part], name)
								)
							)
						end
						checked += 1
					end
				end
			end)
			assert(checked > 100, "checked " .. checked .. " part samples")
		end,
	},
	{
		name = "meleedriver is neutral at t <= 0 and from the last keyframe on (clamped)",
		run = function(s)
			eachStep(s.animations, function(weaponType, index)
				local duration = s.driver.stepDuration(weaponType, index)
				for _, t in ipairs({ -1, 0, duration, duration + 0.01, duration + 5 }) do
					for _, sample in ipairs(s.driver.evaluate(weaponType, index, t)) do
						local neutral = s.poses.NEUTRAL[sample.part]
						for _, name in ipairs(FIELDS) do
							assert(
								near(sample[name], field(neutral, name)),
								string.format(
									"%s %d t=%.3f %s.%s neutral",
									weaponType,
									index,
									t,
									sample.part,
									name
								)
							)
						end
					end
				end
			end)
		end,
	},
	{
		name = "meleedriver is continuous: no pop at keyframes and a bounded per-frame step at 60 fps",
		run = function(s)
			local dt = 1 / 60
			eachStep(s.animations, function(weaponType, index)
				local data = s.poses.get(weaponType, index)
				-- Lipschitz bound from the data: CubicV2 slope is at most 3, Linear 1.
				local maxRate = 0
				for k = 2, #data.keyframes do
					local a, b = data.keyframes[k - 1], data.keyframes[k]
					local slope = if a.easing == "CubicV2" then 3 else 1
					for part in pairs(b.poses) do
						for _, name in ipairs(FIELDS) do
							local delta = math.abs(field(b.poses[part], name) - field(a.poses[part], name))
							maxRate = math.max(maxRate, slope * delta / (b.time - a.time))
						end
					end
				end
				local bound = maxRate * dt + 1e-6
				assert(
					bound < 60,
					string.format("%s %d per-frame bound %.1f deg < 60", weaponType, index, bound)
				)
				local duration = s.driver.stepDuration(weaponType, index)
				local previous = byPart(s.driver.evaluate(weaponType, index, -dt))
				local t = 0
				while t <= duration + 2 * dt do
					local current = byPart(s.driver.evaluate(weaponType, index, t))
					for part, sample in pairs(current) do
						for _, name in ipairs(FIELDS) do
							local step = math.abs(sample[name] - previous[part][name])
							assert(
								step <= bound,
								string.format(
									"%s %d t=%.3f %s.%s jumps %.2f > %.2f",
									weaponType,
									index,
									t,
									part,
									name,
									step,
									bound
								)
							)
						end
					end
					previous = current
					t += dt
				end
				for k = 2, #data.keyframes - 1 do
					local at = data.keyframes[k].time
					local left = byPart(s.driver.evaluate(weaponType, index, at - 1e-7))
					local right = byPart(s.driver.evaluate(weaponType, index, at + 1e-7))
					for part, sample in pairs(left) do
						for _, name in ipairs(FIELDS) do
							assert(
								near(sample[name], right[part][name], 1e-3),
								string.format("%s %d pop at %.3f %s.%s", weaponType, index, at, part, name)
							)
						end
					end
				end
			end)
		end,
	},
	{
		name = "meleedriver samples are consistent: alpha in [0,1], value = from + (to - from) * alpha, no NaN",
		run = function(s)
			local times =
				{ -math.huge, -1e9, -1, 0, 1e-9, 0.033, 0.1, 0.123, 0.25, 0.5, 1, 1e9, math.huge, 0 / 0 }
			eachStep(s.animations, function(weaponType, index)
				for _, t in ipairs(times) do
					local samples = s.driver.evaluate(weaponType, index, t)
					assert(#samples > 0, "samples at t=" .. tostring(t))
					for _, sample in ipairs(samples) do
						assert(
							isFinite(sample.alpha) and sample.alpha >= 0 and sample.alpha <= 1,
							"alpha range"
						)
						for _, name in ipairs(FIELDS) do
							local a, b = sample.from[name], sample.to[name]
							assert(
								isFinite(sample[name]) and isFinite(a) and isFinite(b),
								"finite at " .. tostring(t)
							)
							assert(
								near(sample[name], a + (b - a) * sample.alpha),
								"component lerp with alpha"
							)
						end
					end
				end
			end)
			assert(#s.driver.evaluate("pickaxe", 1, 0.1) == 0, "no data: empty list")
			assert(#s.driver.evaluate("sword", 9, 0.1) == 0, "no step: empty list")
			assert(#s.driver.evaluate(nil, nil, 0.1) == 0, "nil: empty list")
		end,
	},
	{
		name = "meleedriver ease: Linear and CubicV2 In/Out/InOut, clamped, others fall back to Linear",
		run = function(s)
			local ease = s.driver.ease
			assert(near(ease("Linear", "In", 0.5), 0.5), "linear")
			assert(near(ease("CubicV2", "In", 0.5), 0.125), "cubic in")
			assert(near(ease("CubicV2", "Out", 0.5), 0.875), "cubic out")
			assert(near(ease("CubicV2", "InOut", 0.5), 0.5), "cubic inout midpoint")
			assert(near(ease("CubicV2", "InOut", 0.25), 0.0625), "cubic inout first half")
			assert(near(ease("CubicV2", nil, 0.5), 0.125), "default direction In")
			assert(
				near(ease("Elastic", "Out", 0.3), 0.3),
				"unsupported style is linear here (validate rejects it)"
			)
			for _, style in ipairs({ "Linear", "CubicV2" }) do
				for _, direction in ipairs({ "In", "Out", "InOut" }) do
					assert(ease(style, direction, 0) == 0 and near(ease(style, direction, 1), 1), "endpoints")
					assert(ease(style, direction, -3) == 0 and near(ease(style, direction, 7), 1), "clamped")
					assert(ease(style, direction, 0 / 0) == 0, "NaN is 0")
				end
			end
		end,
	},
	{
		name = "meleedriver weight fades 0 -> 1 at the start and 1 -> 0 after the last keyframe, monotone",
		run = function(s)
			local w = s.driver.weight
			local duration = 0.44
			assert(w(0, duration) == 0 and w(-1, duration) == 0, "0 at and before the start")
			assert(near(w(0.025, duration), 0.5), "half way through the 0.05 fade-in")
			assert(w(0.05, duration) == 1 and w(duration, duration) == 1, "1 from fadeIn to duration")
			assert(near(w(duration + 0.04, duration), 0.5), "half way through the 0.08 fade-out")
			assert(w(duration + 0.08, duration) == 0 and w(9, duration) == 0, "0 after the fade-out")
			assert(w(0 / 0, duration) == 0 and w(0.1, 0 / 0) == 0, "NaN gives 0")
			assert(
				w(0.001, duration, 0, 0) == 1 and w(duration + 0.001, duration, 0, 0) == 0,
				"zero fades step"
			)
			local previous = 0
			local t = -0.05
			while t <= duration + 0.2 do
				local value = w(t, duration)
				assert(value >= 0 and value <= 1, "within [0, 1]")
				if t <= duration then
					assert(
						value >= previous - 1e-12,
						string.format("non-decreasing up to duration (t=%.3f)", t)
					)
				else
					assert(
						value <= previous + 1e-12,
						string.format("non-increasing after duration (t=%.3f)", t)
					)
				end
				previous = value
				t += 0.001
			end
			assert(s.driver.FADE_IN == 0.05 and s.driver.FADE_OUT == 0.08, "documented defaults")
		end,
	},
	{
		name = "meleedriver markers and stepDuration equal the pose data",
		run = function(s)
			eachStep(s.animations, function(weaponType, index)
				local data = s.poses.get(weaponType, index)
				local markers = s.driver.markers(weaponType, index)
				for _, name in ipairs(s.poses.MARKER_ORDER) do
					assert(
						markers[name] == data.markers[name],
						weaponType .. " " .. index .. " marker " .. name
					)
				end
				local last = data.keyframes[#data.keyframes].time
				assert(s.driver.stepDuration(weaponType, index) == last, "stepDuration is the last keyframe")
				assert(near(markers.End, last), "End on the last keyframe")
				markers.Hit = 99
				assert(data.markers.Hit ~= 99, "markers() returns a copy")
			end)
			assert(
				s.driver.markers("pickaxe", 1) == nil and s.driver.stepDuration("pickaxe", 1) == 0,
				"no data"
			)
		end,
	},
	{
		name = "meleeanimations hasAnimation is true with empty ids because of the procedural steps",
		run = function(s)
			assert(s.animations.hasAnimation("sword"), "sword procedural")
			assert(s.animations.hasAnimation("axe"), "axe procedural")
			assert(not s.animations.hasAnimation("pickaxe"), "unknown type")
			assert(not s.animations.hasAnimation(nil), "nil type")
			-- Expected steps per weapon type (one line per weapon: parallel weapon branches merge line by line).
			local expected: { [string]: number } = {
				sword = 3,
				axe = 2,
				hammer = 2,
				dagger = 3,
				staff = 1,
				spear = 3,
				axe2h = 2,
				hammer2h = 2,
				spear2h = 3,
				sword2h = 3,
			}
			local counts: { [string]: number } = {}
			eachStep(s.animations, function(weaponType, index, step)
				local label = weaponType .. " step " .. index
				assert(step.animationId == "", label .. " authored ids still empty")
				assert(step.pose == nil, label .. " no legacy pose keyframes")
				assert(step.duration < 0.6, label .. " duration below the 0.6 s server cooldown")
				assert(step.hitDelay > 0 and step.hitDelay <= 0.15, label .. " hitDelay <= 0.15")
				counts[weaponType] = (counts[weaponType] or 0) + 1
			end)
			for weaponType, n in pairs(expected) do
				assert(s.animations.hasAnimation(weaponType), weaponType .. " procedural")
				assert(
					counts[weaponType] == n,
					string.format("%s: %d steps, got %s", weaponType, n, tostring(counts[weaponType]))
				)
			end
			for weaponType in pairs(counts) do
				assert(expected[weaponType] ~= nil, "unexpected weapon type " .. weaponType)
			end
		end,
	},
	{
		name = "meleeanimations getConfig keeps hitDelay for procedural steps and passes the flag",
		run = function(s)
			local config = s.animations.getConfig("sword")
			assert(config.steps[1].hitDelay == 0.12 and config.steps[2].hitDelay == 0.1, "hitDelay kept")
			assert(config.steps[3].hitDelay == 0.15, "hitDelay kept step 3")
			assert(config.steps[1].procedural == true, "procedural flag returned")
			assert(config.animationIds[1] == "", "empty id kept")
			assert(s.animations.getConfig("pickaxe") == nil, "unknown type has no config")
		end,
	},
	{
		name = "meleeanimations an authored id wins and a step with neither keeps hitDelay 0",
		run = function(s)
			local original = s.animations.weapons.sword
			local copy = copyWeapon(s.animations, "sword")
			copy.steps[1].animationId = "rbxassetid://1"
			copy.steps[2].procedural = nil
			s.animations.weapons.sword = copy
			local ok, err = pcall(function()
				local config = s.animations.getConfig("sword")
				assert(
					config.animationIds[1] == "rbxassetid://1",
					"authored id returned (animator prefers it)"
				)
				assert(config.steps[1].hitDelay == 0.12, "id keeps hitDelay")
				assert(
					config.steps[2].hitDelay == 0,
					"neither id nor procedural: hitDelay 0 (default toolslash)"
				)
				assert(config.steps[2].procedural == false, "no procedural flag")
				assert(config.steps[3].hitDelay == 0.15, "procedural step unchanged")
				for _, step in ipairs(copy.steps) do
					step.animationId = ""
					step.procedural = nil
				end
				assert(not s.animations.hasAnimation("sword"), "neither anywhere: hasAnimation false")
			end)
			s.animations.weapons.sword = original
			assert(ok, tostring(err))
		end,
	},
	{
		name = "meleeanimations procedural flag is set exactly for the steps that have MeleePoseData",
		run = function(s)
			eachStep(s.animations, function(weaponType, index, step)
				local hasData = s.poses.get(weaponType, index) ~= nil
				assert(
					(step.procedural == true) == hasData,
					string.format(
						"%s step %d procedural=%s data=%s",
						weaponType,
						index,
						tostring(step.procedural),
						tostring(hasData)
					)
				)
			end)
			for weaponType, list in pairs(s.poses.animations) do
				local weapon = s.animations.weapons[weaponType]
				assert(weapon ~= nil, "pose data weapon " .. weaponType .. " has a MeleeAnimations entry")
				for index in ipairs(list) do
					local step = weapon.steps[index]
					assert(
						step and step.procedural == true,
						weaponType .. " " .. index .. " data has a procedural step"
					)
				end
			end
		end,
	},
	{
		name = "meleedriver source guards: animator driver, combat contract, server grip and blade weld",
		run = function(s)
			local animator = s.read("src/client/MeleeAnimator.luau")
			local writer = s.read("src/client/CharacterJointWriter.luau")
			assert(contains(writer, "RunService.PreSimulation"), "the joint writer uses PreSimulation")
			assert(not contains(animator, "RunService"), "the animator has no frame connection of its own")
			assert(contains(writer, "EvaluationThrottled"), "the writer keeps the EvaluationThrottled guard")
			assert(
				contains(animator, "if not writing then"),
				"the melee layer writes nothing while throttled"
			)
			assert(
				contains(animator, "require(ReplicatedStorage.Eldoria.MeleePoseDriver)"),
				"uses the driver"
			)
			assert(not contains(animator, "MeleeSwing" .. "Pose"), "old two-joint module gone")
			assert(contains(animator, "below:Lerp(target, weight)"), "melee layer blends below -> target")
			assert(contains(animator, "MeleePoseDriver.FADE_IN, MeleePoseDriver.FADE_OUT"), "fades unchanged")
			for label: string, source: string in pairs({ animator = animator, writer = writer }) do
				assert(
					not string.find(source, "%*%s*[%w_%.]*Transform"),
					label .. " never multiplies onto Transform"
				)
				assert(
					not string.find(source, "%.C0") and not string.find(source, "%.C1"),
					label .. " never touches C0/C1"
				)
			end
			assert(
				contains(animator, "MoveDirection.Magnitude > 0"),
				"locomotion joints skipped while walking"
			)
			assert(
				contains(writer, "AnimationConstraint") and contains(writer, "Motor6D"),
				"both joint kinds"
			)
			assert(contains(writer, "current ~= state.lastWritten"), "writer keeps the foreign-write rule")
			assert(
				contains(animator, "return writer:resolve(requests)"),
				"joints resolved per swing through the writer (no cache)"
			)
			assert(contains(animator, "function MeleeAnimator.setClock("), "injectable clock")
			assert(contains(animator, "local clock = os.clock"), "default clock os.clock")
			local cancelBody = string.match(animator, "function MeleeAnimator:cancel%(%).-\nend")
			assert(cancelBody and contains(cancelBody, "_stopProcedural"), "cancel stops and restores")
			local stopBody = string.match(animator, "function MeleeAnimator:_stopProcedural%(%).-\nend")
			assert(
				stopBody and contains(stopBody, "removeLayer(run.layer)"),
				"stop removes the layer (writer restores)"
			)
			local swingBody =
				string.match(animator, "function MeleeAnimator:swing%(tool, weaponType, cooldown%).-\nend")
			assert(
				swingBody and contains(swingBody, "_playable(weaponType, config)"),
				"soft fail before the combo"
			)

			local combat = s.read("src/client/EldoriaCombat.client.luau")
			assert(
				contains(
					combat,
					"local animationType =\n\t\t\tMeleeAnimations.typeFor(item and item.weaponType, itemId, item and item.twoHanded)\n\t\tif animator and animator:swing(tool, animationType, cooldown) then"
				),
				"combat still delegates to swing, with the item-aware animation type and the item cooldown"
			)
			assert(
				contains(combat, "playDefaultSlash(tool)\n\t\tif animator then"),
				"fallback path unchanged"
			)
			assert(not contains(combat, "MeleePoseDriver"), "combat does not know the driver")
			assert(
				contains(combat, 'script.Parent:WaitForChild("CharacterJointWriter", 10)'),
				"combat waits for the joint writer module"
			)
			assert(
				contains(combat, "MeleeAnimator.new(character, fireSwing, playDefaultSlash, writer)"),
				"writer injected as the trailing parameter"
			)
			assert(
				contains(combat, "CharacterJointWriter.forCharacter(character)"),
				"combat shares the one writer per character"
			)
			assert(
				not contains(combat, "riter:destroy()") and not contains(combat, "CharacterJointWriter.new("),
				"the shared writer is ended by its own module on character removal, never by combat"
			)

			local server = s.read("src/server/EldoriaServer.server.luau")
			local grips =
				select(2, string.gsub(server, "tool%.Grip = prototypeGrip%(data%.weaponType, itemId%)", ""))
			assert(
				grips == 3,
				"exactly the sword, the spear/hammer/dagger and the gated melee prototype set the grip"
			)
			-- Deliberate: a fourth write is the INTERIM code-mesh branch (CodeWeaponVisual, IronSword v3). It reads the
			-- pitch from WeaponGrips and is pinned in CodeWeaponVisualCases. A fifth write turns the Grip of an approved
			-- OldSword/IronSword template authored with Rx(+90) (WeaponGripCases); other templates keep their grip.
			assert(
				select(2, string.gsub(server, "tool%.Grip =", "")) == 5,
				"no other Grip write (code-mesh branch is the fourth, the gated sword template turn the fifth)"
			)
			assert(
				contains(server, "gripRotation(WeaponGrips.getForItem(codeEntry.weaponType, itemId))"),
				"the code-mesh grip pitch comes from WeaponGrips"
			)
			assert(not contains(server, "math.rad(-50)"), "no hard-coded grip pitch left in the server")
			assert(
				contains(server, "local WeaponGrips = require(ReplicatedStorage.Eldoria.WeaponGrips)"),
				"grip data comes from WeaponGrips"
			)
			assert(
				contains(
					server,
					"local grip = WeaponGrips.getForItem(weaponType, itemId)\n\treturn CFrame.new(grip.gripPosX, grip.gripPosY, grip.gripPosZ) * gripRotation(grip)"
				),
				"prototypeGrip composes the WeaponGrips numbers"
			)
			assert(
				contains(
					server,
					"return CFrame.Angles(0, 0, math.rad(grip.gripRollDeg or 0))\n\t\t* CFrame.Angles(math.rad(grip.gripPitchDeg), 0, 0)"
				),
				"roll composed BEFORE pitch (the other order swings the blade)"
			)
			assert(not contains(server, "WeaponGrips.get("), "every server grip is item-aware")
			assert(
				contains(
					server,
					"if data.weaponType ~= nil then\n\t\t\ttool.Grip = prototypeGrip(data.weaponType, itemId)"
				),
				"generic branch grip gated by weaponType"
			)
			local driverSource = s.read("src/shared/Eldoria/MeleePoseDriver.luau")
			assert(not contains(driverSource, "WeaponGrips"), "the driver does not depend on the grip data")
			assert(
				-- the prototype axe (weaponType "axe") has its own head offset; pickaxe/staff keep -3
				contains(
					server,
					"tip.CFrame = handle.CFrame * CFrame.new(0, 0, if isAxe then AXE_HEAD_Z else -3)\n\t\ttip.Parent = tool"
				),
				"tip placed before parenting"
			)
			assert(contains(server, "weld.Parent = tip"), "weld is parented")
			local builder = string.match(server, "local function buildPrototypeParts%(.-\nend\n")
			assert(builder, "spear/hammer/dagger builder")
			assert(
				contains(builder, "part.CFrame = handle.CFrame * CFrame.new(0, 0, spec.z)")
					and contains(builder, "weld.Parent = part")
					and contains(builder, "part.CanCollide = false")
					and contains(builder, "part.Massless = true"),
				"parts placed, welded, massless and non-colliding"
			)
			assert(
				contains(
					server,
					"elseif not weaponTemplate and prototypeParts then\n\t\tbuildPrototypeParts(tool, prototypeParts, data.Color)"
				),
				"spear/hammer/dagger rows use the tested geometry"
			)
			assert(contains(server, "tip.CanCollide = false"), "blade stays non-colliding")
		end,
	},
}

table.insert(cases, {
	name = "meleeanimations typeFor: empty table is identity; only an alias of a known weapon applies",
	run = function(s)
		local a = s.animations
		assert(next(a.itemAnimationType) == nil, "no item alias today")
		for weaponType in pairs(a.weapons) do
			assert(a.typeFor(weaponType, "IronSword") == weaponType, weaponType .. " unchanged")
		end
		assert(a.typeFor("staff", "ElderStaff", true) == "staff", "two-handed staff has no 2h variant")
		assert(a.typeFor(nil, "Staff") == nil and a.typeFor("sword") == "sword", "nil type / nil item id")
		local overrides = { Cleaver = "axe", Odd = "whip", Bad = 5 }
		assert(a.typeFor("sword", "Cleaver", nil, overrides) == "axe", "alias applies")
		assert(a.typeFor("sword", "Odd", nil, overrides) == "sword", "unknown alias ignored")
		assert(a.typeFor("sword", "Bad", nil, overrides) == "sword", "non-string alias ignored")
		assert(a.typeFor("sword", "Other", nil, overrides) == "sword", "other items unaffected")
	end,
})

table.insert(cases, {
	name = "meleeanimations typeFor: twoHanded picks the variant with the base timing; alias wins, bow and staff unchanged",
	run = function(s)
		local a = s.animations
		local variants = 0
		for base, variant in pairs(a.twoHandedType) do
			variants += 1
			assert(a.typeFor(base, "Item", true) == variant, base .. " two-handed plays " .. variant)
			for _, flag in ipairs({ false, 1, "true" } :: { any }) do
				assert(a.typeFor(base, "Item", flag) == base, base .. " only twoHanded == true switches")
			end
			local from, to = a.weapons[base], a.weapons[variant]
			assert(
				#from.steps == #to.steps and from.resetAfter == to.resetAfter,
				variant .. " combo as " .. base
			)
			for index, step in ipairs(from.steps) do
				local other = to.steps[index]
				assert(
					step.hitDelay == other.hitDelay and step.duration == other.duration,
					variant .. " " .. index .. " timing as the base step"
				)
				local x, y = s.driver.markers(base, index), s.driver.markers(variant, index)
				for _, name in ipairs(s.poses.MARKER_ORDER) do
					assert(near(x[name], y[name]), variant .. " " .. index .. " marker " .. name)
				end
			end
		end
		assert(variants == 4, "axe, hammer, spear, sword")
		for _, weaponType in ipairs({ "bow", "crossbow", "dagger", "whip" }) do
			assert(a.typeFor(weaponType, "Item", true) == weaponType, weaponType .. " has no variant")
		end
		assert(a.typeFor(nil, "ElderStaff", true) == nil, "a two-handed item without weaponType stays nil")
		assert(a.typeFor("axe", "Cleaver", true, { Cleaver = "axe" }) == "axe", "the item alias wins")
	end,
})

return cases
