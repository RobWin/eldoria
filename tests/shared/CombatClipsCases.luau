--!strict
-- The library sword cuts: CombatClips (retiming of the REAL converted clips), the choice of the clip in the REAL
-- MeleeAnimator on fake characters, and the server switch. Lune only, no Studio run.
-- Subject: the one of ShieldStrikeCases plus { combat = CombatClips, sample = PoseSample }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local angleBetween = (require("./RaceGuardCases") :: any).kit.angleBetween
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit

local SERVER = "src/server/EldoriaLibraryCombat.server.luau"
local SWITCH = "EldoriaLibraryCombat"
local CLIPS = { "CombatSliceDiagonal", "CombatSliceHorizontal", "CombatChop" }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "library cuts: " .. name, run = run })
end

local function cframe(s: any, pose: any): any
	return s.CFrame.new(pose.x, pose.y, pose.z)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

-- What the client shows for a sample.
local function shown(s: any, sample: any): any
	return cframe(s, sample.from):Lerp(cframe(s, sample.to), sample.alpha)
end

case("steps 1 to 3 are the three clips and pass MeleePoseData.validate", function(s)
	for step, name in ipairs(CLIPS) do
		local clip = s.combat.get("sword", step)
		expect(clip.name == name, "step " .. step .. " is " .. tostring(clip.name))
		local config = s.animations.weapons.sword.steps[step]
		local errors = s.melee.validate("sword", step, clip, config.hitDelay, config.duration)
		expect(#errors == 0, table.concat(errors, "; "))
		local first, last = clip.keyframes[1], clip.keyframes[#clip.keyframes]
		expect(first.neutral == true and last.neutral == true, name .. " neutral ends")
		expect(s.combat.get("sword", step) == clip, "built once")
	end
	expect(s.combat.get("sword", 4) == nil and s.combat.get("sword", nil) == nil, "no other step")
	expect(s.combat.get("axe", 1) == nil and s.combat.get("sword2h", 1) == nil, "no other weapon")
end)

case("markers and duration are exactly those of the replaced clip, and Hit shows the source Hit", function(s)
	for step in ipairs(CLIPS) do
		local source, normal = s.combat.SOURCES[step], s.melee.get("sword", step)
		local got = s.driver.markers("sword", step, s.driver.LIBRARY)
		local anchors = s.combat.anchors(source, normal.markers)
		for _, name in ipairs(s.melee.MARKER_ORDER) do
			expect(got[name] == normal.markers[name], step .. " " .. name)
			if name ~= "End" then
				expect(s.combat.warp(anchors, source.markers[name]) == got[name], step .. " warp " .. name)
			end
		end
		expect(
			s.driver.stepDuration("sword", step, s.driver.LIBRARY) == s.driver.stepDuration("sword", step),
			"duration"
		)
	end
end)

case("retimed(warp(t)) equals source(t) for every part, also between sparse keys", function(s)
	for step, name in ipairs(CLIPS) do
		local source = s.combat.SOURCES[step]
		local clip = s.combat.get("sword", step)
		local parts = s.melee.partsUsed(source)
		expect(#parts == 15, name .. " keys " .. #parts .. " parts")
		local anchors = s.combat.anchors(source, clip.markers)
		local previous = -1
		for index = 0, 700 do
			local t = source.duration * index / 700
			local at = s.combat.warp(anchors, t)
			expect(at > previous, "the warp increases")
			previous = at
			local want = s.sample.keyframes(source.keyframes, parts, t)
			local got = s.sample.keyframes(clip.keyframes, parts, at)
			expect(#want == #parts and #got == #parts, "all parts")
			for i, sample in ipairs(want) do
				local a, b = shown(s, sample), shown(s, got[i])
				local label = string.format("%s %s t=%.3f", name, sample.part, t)
				expect(angleBetween(a, b) < 0.1, label .. " turn")
				expect((a.Position - b.Position).Magnitude < 1e-3, label .. " position")
			end
		end
	end
end)

case("a sparse part is split at the anchors; the inputs stay as they were", function(s)
	local source = {
		name = "Sparse",
		description = "",
		markers = { TrailOn = 0.4, Hit = 0.5, TrailOff = 0.6, End = 1 },
		keyframes = {
			{ time = 0, easing = "Linear", poses = { Head = { ry = 0 } } },
			{ time = 1, easing = "Linear", poses = { Head = { ry = 100 } } },
		},
	}
	local markers = { TrailOn = 0.1, Hit = 0.12, TrailOff = 0.3, End = 0.5 }
	local clip = s.combat.retime(source, markers)
	expect(#clip.keyframes == 7, "two neutral keys and five anchors, got " .. #clip.keyframes)
	for index, degrees in ipairs({ 0, 40, 50, 60, 100 }) do
		local key = clip.keyframes[index + 1]
		expect(math.abs(key.poses.Head.ry - degrees) < 1e-6, "anchor " .. index)
	end
	expect(#source.keyframes == 2 and source.keyframes[1].poses.Head.ry == 0, "source unchanged")
	expect(clip.markers ~= markers, "markers copied")
	expect(
		not pcall(s.combat.retime, source, { TrailOn = 0.02, Hit = 0.1, TrailOff = 0.2, End = 0.5 }),
		"order"
	)
end)

case("driver: the variant exists for the sword only and leaves every other lookup alone", function(s)
	local driver = s.driver
	expect(driver.LIBRARY_SWITCH == SWITCH, "switch name")
	for step = 1, 3 do
		expect(driver.libraryVariant("sword", step) == driver.LIBRARY, "sword " .. step)
		expect(not driver.ownsBody("sword", step, driver.LIBRARY), "keeps the grip turn of the race")
	end
	for _, weaponType in ipairs({ "swordDirectional", "sword2h", "axe", "dagger", "spear" }) do
		expect(driver.libraryVariant(weaponType, 1) == nil, weaponType)
	end
	expect(driver.libraryVariant("sword", 4) == nil and driver.libraryVariant(nil, nil) == nil, "no step")
	expect(driver.poseRev("sword", driver.LIBRARY) == s.combat.REV, "revision")
	expect(driver.poseRev("sword") == s.melee.POSE_REV, "normal revision")
	expect(driver.variant("sword", 1, false, "Human") == nil, "the shield rule does not know it")
end)

-- ===== the real MeleeAnimator =====

-- options: { on, shield, sneaking, race, noWorkspace }. The animator, its character, tool and world.
local function fighter(s: any, options: any): any
	local race = options.race or "Human"
	local character = stance.newFighter(s, race, nil)
	if options.shield then
		shield.wear(character, "WoodenShield")
	end
	character.attributes.EldoriaSneaking = options.sneaking
	local client = stance.newWorld(s, { character })
	character.hold("IronSword")
	client.frames(90)
	local world: any = { on = options.on, reports = {}, client = client, character = character }
	local modules: any = s.race.modules
	local animators = s.load("src/client/MeleeAnimator.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = modules }
			end,
		},
		workspace = if options.noWorkspace
			then nil
			else {
				GetAttribute = function(_: any, name: string): any
					expect(name == SWITCH, "reads " .. name)
					return world.on
				end,
			},
		CFrame = s.CFrame,
		script = { Parent = {
			WaitForChild = function(): any
				return client.shieldWatch
			end,
		} },
		require = function(target: any): any
			return target
		end,
		os = {
			clock = function(): number
				return client.time
			end,
		},
		task = { delay = function() end },
	})
	local function noop() end
	world.writer = client.writers.forCharacter(character)
	world.tool = character:FindFirstChildOfClass("Tool")
	world.animator = animators.new(character, noop, noop, world.writer, {
		report = function(info: any)
			table.insert(world.reports, info)
		end,
		isMoving = function(): boolean
			return false
		end,
	})
	return world
end

local function started(world: any, weaponType: string, step: number): string?
	expect(world.animator:playRemote(world.tool, weaponType, step, world.writer), "started")
	return world.animator.procedural.variant
end

case("off, absent or not exactly true: the normal clips, for the own swing and other players", function(s)
	for _, options in
		ipairs({ {}, { on = false }, { on = "yes" }, { on = 1 }, { noWorkspace = true } } :: { any })
	do
		local world = fighter(s, options)
		for step = 1, 3 do
			expect(started(world, "sword", step) == nil, "remote step " .. step)
			world.client.frames(50)
		end
		for step = 1, 3 do
			expect(world.animator:swing(world.tool, "sword", 0.6), "handled")
			local run = world.animator.procedural
			expect(run.stepIndex == step and run.variant == nil, "own step " .. step)
			expect(world.reports[step].poseRev == s.melee.POSE_REV, "revision")
			world.client.frames(50)
		end
		world.animator:destroy()
	end
end)

case("on: own swings and those of other players play the library cuts, latched per swing", function(s)
	for _, race in ipairs({ "Human", "Elf", "Dwarf", "Orc" }) do
		local world = fighter(s, { on = true, race = race })
		local character, client = world.character, world.client
		for step = 1, 3 do
			expect(started(world, "sword", step) == s.driver.LIBRARY, race .. " remote " .. step)
			client.frames(50)
		end
		for step = 1, 3 do
			expect(world.animator:swing(world.tool, "sword", 0.6), "handled")
			local run = world.animator.procedural
			expect(run.stepIndex == step and run.variant == s.driver.LIBRARY, race .. " own " .. step)
			expect(world.reports[step].poseRev == s.combat.REV, "revision")
			world.on = false -- latched
			client.frames(math.floor(run.markers.Hit * 60 + 0.5))
			expect(run.variant == s.driver.LIBRARY, "latched")
			for _, sample in ipairs(s.driver.evaluate("sword", step, run.elapsed, s.driver.LIBRARY)) do
				if sample.part == "RightLowerArm" then
					local joint = character.joints.RightLowerArm.Transform
					expect(angleBetween(shown(s, sample), joint) < 0.2, race .. " elbow " .. step)
				end
			end
			world.on = true
			client.frames(50)
		end
		world.animator:destroy()
	end
end)

case("on: shield clip, sneaking, directional melee and other weapons are unchanged", function(s)
	local driver = s.driver
	local shielded = fighter(s, { on = true, shield = true })
	expect(started(shielded, "sword", 3) == driver.SHIELD, "shield clip wins")
	expect(started(shielded, "sword", 1) == driver.LIBRARY, "a step without a shield clip")
	shielded.animator:destroy()

	local sneaking = fighter(s, { on = true, sneaking = true })
	for step = 1, 3 do
		expect(started(sneaking, "sword", step) == nil, "sneaking " .. step)
	end
	sneaking.animator:destroy()

	local world = fighter(s, { on = true })
	for _, weaponType in ipairs({ "axe", "dagger", "sword2h" }) do
		expect(started(world, weaponType, 1) == nil, weaponType)
	end
	for direction in pairs(s.race.modules.DirectionalSwing.STEPS) do
		world.animator:playDirectional(world.tool, direction, 0, s.rules.WINDUP, world.writer)
		expect(world.animator.procedural.variant == nil, direction)
	end
	world.animator:destroy()
end)

case("on: every part leaves the pose below and is back in it after the swing", function(s)
	local world = fighter(s, { on = true })
	local before = kit.transformsOf(world.character)
	for step = 1, 3 do
		started(world, "sword", step)
		local run = world.animator.procedural
		world.client.frames(1)
		for part, blend in pairs(run.blends) do
			expect(blend.from == nil and run.joints[part], part .. " starts in the pose below")
		end
		expect(run.blends.LeftUpperLeg and run.blends.RightHand, "legs and arms")
		world.client.frames(60)
		expect(world.animator.procedural == nil, "over")
		for part, transform in pairs(kit.transformsOf(world.character)) do
			expect(angleBetween(before[part], transform) < 1, step .. " " .. part .. " is back")
		end
	end
	world.animator:destroy()
end)

case("server: mirrors only true to Workspace, off by default", function(s)
	local changed = kit.newSignal()
	local value: any = nil
	local mirrored: any = "unset"
	local services: any = {
		ReplicatedStorage = {
			WaitForChild = function(): any
				return {
					WaitForChild = function(_: any, name: string): any
						assert(name == "CombatClips", name)
						return s.combat
					end,
				}
			end,
		},
		ServerStorage = {
			GetAttribute = function(_: any, name: string): any
				return if name == SWITCH then value else nil
			end,
			GetAttributeChangedSignal = function(_: any, name: string): any
				assert(name == SWITCH, name)
				return changed
			end,
		},
		Workspace = {
			SetAttribute = function(_: any, name: string, new: any)
				assert(name == SWITCH, name)
				mirrored = new
			end,
		},
	}
	s.load(SERVER, {
		game = {
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		require = function(module: any): any
			return module
		end,
	})
	expect(mirrored == nil, "default off")
	for _, new in ipairs({ true, "yes", true, false } :: { any }) do
		value = new
		changed:fire()
		expect(mirrored == (if new == true then true else nil), "mirror of " .. tostring(value))
	end
end)

return cases
