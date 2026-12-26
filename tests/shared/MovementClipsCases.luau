--!strict
-- Library movement: the pure MovementClips, the REAL EldoriaLibraryMovement with the real joint writer, WalkCycle and clips
-- on fake characters, and the server switch. Lune only, no Studio run.
-- Subject: the one of StrafeYawCases plus { clips = MovementClips, registry, races, adapter, movementModules }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit

local SCRIPT = "src/client/EldoriaLibraryMovement.client.luau"
local SERVER = "src/server/EldoriaLibraryMovement.server.luau"
local SWITCH = "EldoriaLibraryMovement"
local DT = 1 / 60

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

-- ===== pure =====

local function catalog(s: any): any
	local out = {}
	for _, id in ipairs(s.clips.IDS) do
		out[id] = { duration = 1, speed = s.registry.get(id).speed }
	end
	return out
end

local function input(speed: number, more: any?): any
	local out = {
		dt = DT,
		speed = speed,
		vertical = 0,
		base = 16,
		airborne = false,
		reversed = false,
		yield = false,
		tool = false,
	}
	for key, value in pairs(more or {}) do
		(out :: any)[key] = value
	end
	return out
end

local function run(s: any, motion: any, frames: number, step: any)
	for _ = 1, frames do
		s.clips.step(motion, step)
	end
end

-- ===== the real client script =====

local function newWorkspace(s: any): any
	local workspace: any = { attributes = {}, changed = kit.newSignal() }
	workspace.CurrentCamera = { CFrame = { Position = s.Vector3.new(0, 5, 10) } }
	function workspace.GetAttribute(_: any, name: string): any
		return workspace.attributes[name]
	end
	function workspace.GetAttributeChangedSignal(_: any, name: string): any
		assert(name == SWITCH, name)
		return workspace.changed
	end
	function workspace.switch(on: boolean?)
		workspace.attributes[SWITCH] = on
		workspace.changed:fire()
	end
	return workspace
end

local function newFighter(s: any, race: string): any
	local character = stance.newFighter(s, race)
	character.animator = character.humanoid:FindFirstChildOfClass("Animator")
	character.animator.AnimationPlayed = kit.newSignal()
	local animate = kit.attach(kit.newInstance("LocalScript", "Animate"), character)
	for set, entry in pairs({
		idle = { "Animation1", "10" },
		walk = { "WalkAnim", "11" },
		run = { "RunAnim", "22" },
		jump = { "JumpAnim", "33" },
		fall = { "FallAnim", "44" },
		toolnone = { "ToolNoneAnim", "55" },
		climb = { "ClimbAnim", "66" },
	}) do
		local folder = kit.attach(kit.newInstance("StringValue", set), animate)
		function folder.GetChildren(): any
			return folder.children
		end
		kit.attach(kit.newInstance("Animation", entry[1]), folder).AnimationId = "rbxassetid://" .. entry[2]
	end
	function character.play(id: string, speed: number?): any
		local track =
			{ Animation = { Name = "Animation", AnimationId = "rbxassetid://" .. id }, Speed = speed or 1 }
		table.insert(character.tracks, track)
		character.animator.AnimationPlayed:fire(track)
		return track
	end
	return character
end

local function newWorld(s: any, characters: { any }): any
	local players = {}
	for _, character in ipairs(characters) do
		table.insert(players, kit.newPlayer(character))
	end
	local workspace = newWorkspace(s)
	local client = kit.newClient(s, players, {
		modules = s.movementModules,
		services = { Workspace = workspace },
		scripts = { SCRIPT },
	})
	client.world, client.all = workspace, players
	return client
end

local function layerOf(client: any, character: any): any
	for _, layer in ipairs(client.writers.forCharacter(character).layers) do
		if layer.order == 35 then
			return layer
		end
	end
	return nil
end

-- Whether the layer writes the part now.
local function drives(client: any, character: any, part: string): boolean
	local layer = layerOf(client, character)
	return layer ~= nil and not layer.skip(part)
end

local function untouched(s: any, character: any): boolean
	for _, joint in pairs(character.joints) do
		if joint.Transform ~= s.CFrame.identity then
			return false
		end
	end
	return true
end

local cases: { Case } = {}
local function case(name: string, body: (any) -> ())
	table.insert(cases, { name = "library movement: " .. name, run = body })
end

case(
	"bands by speed; sprint relative to the race's own base with hysteresis, reached by the real sprint",
	function(s)
		local c = s.clips
		expect(c.band("movement.idle", 0.49, 16) == "movement.idle", "idle")
		expect(c.band("movement.idle", 0.5, 16) == "movement.walk", "walk from 0.5")
		expect(c.band("movement.idle", 5.99, 16) == "movement.walk", "walk below 6")
		expect(c.band("movement.idle", 6, 16) == "movement.jog", "jog from 6")
		local config = s.adapter.MOVEMENT_CONFIG.Movement
		expect(
			c.BASE_WALK_SPEED == s.adapter.BASE_WALK_SPEED and c.BASE_WALK_SPEED == config.WalkSpeed,
			"base"
		)
		for id, race in pairs(s.races.Races) do
			local base = c.baseSpeed(race.WalkSpeedMult)
			local sprint = config.SprintSpeed * race.WalkSpeedMult
			expect(near(base, 16 * race.WalkSpeedMult, 1e-9), id .. " base")
			expect(c.band("movement.jog", base, base) == "movement.jog", id .. " runs at base speed")
			expect(c.band("movement.jog", sprint, base) == "movement.sprint", id .. " sprints")
			expect(c.band("movement.jog", base * 1.15, base) == "movement.jog", id .. " not yet")
			expect(c.band("movement.sprint", base * 1.15, base) == "movement.sprint", id .. " still")
			expect(c.band("movement.sprint", base * 1.09, base) == "movement.jog", id .. " no longer")
		end
		for _, bad in ipairs({ 0 / 0, math.huge, -1, "x" } :: { any }) do
			expect(c.baseSpeed(bad) == 16, "bad factor")
		end
		expect(c.baseSpeed(nil) == 16, "no race")
	end
)

case("rates follow the speed inside their limits and turn negative while reversed", function(s)
	local clips = catalog(s)
	local samples: { { any } } = {
		{ "movement.walk", 2.055, 1 },
		{ "movement.walk", 0.6, 0.5 },
		{ "movement.walk", 5.9, 2 },
		{ "movement.jog", 11.293, 1 },
		{ "movement.jog", 6, 0.7 },
		{ "movement.jog", 40, 1.8 },
		{ "movement.sprint", 17.392, 1 },
		{ "movement.sprint", 5, 0.7 },
		{ "movement.sprint", 40, 1.6 },
	}
	for _, sample in ipairs(samples) do
		local id, speed, wanted = sample[1], sample[2], sample[3]
		expect(near(s.clips.rate(id, clips[id], speed, false), wanted, 1e-9), id .. " at " .. speed)
		expect(near(s.clips.rate(id, clips[id], speed, true), -wanted, 1e-9), id .. " reversed")
	end
	expect(s.clips.rate("movement.idle", clips["movement.idle"], 0, true) == 1, "idle never reversed")
	local motion = s.clips.new(clips)
	run(s, motion, 6, input(11.293, { reversed = true }))
	expect(near(motion.phase, 0.9, 1e-6), "phase runs backward and wraps: " .. motion.phase)
end)

case(
	"cross-fade keeps one phase; the whole layer fades out while yielding and snaps while hidden",
	function(s)
		local motion = s.clips.new(catalog(s))
		run(s, motion, 30, input(12))
		expect(motion.weight == 1 and motion.weights["movement.jog"] == 1, "jog shown")
		local before = motion.phase
		run(s, motion, 6, input(24))
		expect(near(motion.weights["movement.sprint"], 0.5, 1e-6), "half way after 0.1 s")
		expect(near(motion.weights["movement.jog"], 0.5, 1e-6), "the other half")
		expect(near((motion.phase - before) % 1, 0.1 * 24 / 17.392, 1e-6), "phase goes on")
		expect(
			s.clips.time(motion, "movement.jog") == s.clips.time(motion, "movement.sprint"),
			"feet in step for equal durations"
		)
		run(s, motion, 3, input(24, { yield = true }))
		expect(motion.weight > 0 and motion.weight < 1, "fades")
		run(s, motion, 12, input(24, { yield = true }))
		expect(motion.weight == 0, "gone")
		run(s, motion, 2, input(0, { yield = true }))
		expect(
			motion.weights["movement.idle"] == 1 and motion.weights["movement.sprint"] == 0,
			"hidden: snaps"
		)
		run(s, motion, 15, input(0))
		expect(motion.weight == 1, "comes back")
		run(s, motion, 15, input(0, { tool = true }))
		expect(
			s.clips.share(motion, "RightHand") == 0 and s.clips.share(motion, "LeftHand") == 1,
			"right arm"
		)
	end
)

case(
	"air: take-off, fall and landing; walking off an edge only falls; a landing at a run is short",
	function(s)
		local motion = s.clips.new(catalog(s))
		run(s, motion, 20, input(0))
		run(s, motion, 1, input(0, { airborne = true, vertical = 45 }))
		expect(motion.current == "movement.jumpStart", "jump")
		run(s, motion, 32, input(0, { airborne = true, vertical = -20 }))
		expect(motion.current == "movement.fall", "then fall")
		run(s, motion, 1, input(0))
		expect(motion.current == "movement.land", "landing")
		run(s, motion, 25, input(0))
		expect(motion.current == "movement.land", "landing plays standing")
		run(s, motion, 10, input(0))
		expect(motion.current == "movement.idle", "and ends")
		run(s, motion, 1, input(16, { airborne = true, vertical = -8 }))
		expect(motion.current == "movement.fall", "no jump off an edge")
		run(s, motion, 1, input(16))
		run(s, motion, 8, input(16))
		expect(motion.current == "movement.jog", "short landing at a run")
	end
)

case("locate: keys, way between them, held ends; bad input stays finite", function(s)
	local times = { 0, 0.1, 0.3, 1 }
	for _, sample in ipairs({ { -1, 1, 0 }, { 0, 1, 0 }, { 0.05, 1, 0.5 }, { 0.2, 2, 0.5 }, { 2, 4, 0 } }) do
		local index, way = s.clips.locate(times, sample[1])
		expect(index == sample[2] and near(way, sample[3], 1e-9), "at " .. sample[1])
	end
	local motion = s.clips.new(catalog(s))
	run(s, motion, 3, input(0 / 0, { dt = 0 / 0, vertical = math.huge, airborne = true }))
	expect(motion.phase == motion.phase and motion.weight == motion.weight, "finite")
end)

case(
	"client: off writes nothing; on poses own and remote characters; off again gives the joints back",
	function(s)
		local own, other = newFighter(s, "Human"), newFighter(s, "Elf")
		local client = newWorld(s, { own, other })
		own.go(0, 0, -16)
		other.go(0, 0, -16)
		client.frames(30)
		expect(not layerOf(client, own) and not layerOf(client, other), "off: no layer")
		expect(untouched(s, own) and untouched(s, other), "off: nothing written")
		client.world.switch(true)
		client.frames(30)
		for _, character in ipairs({ own, other }) do
			expect(
				drives(client, character, "LeftUpperLeg") and drives(client, character, "RightHand"),
				"driven"
			)
			local a = character.joints.LeftUpperLeg.Transform
			client.frames(10)
			expect(a ~= character.joints.LeftUpperLeg.Transform, "the legs move")
		end
		expect(#client.signal.connections == 2, "one frame connection per character")
		client.world.switch(nil)
		expect(not layerOf(client, own) and untouched(s, own) and untouched(s, other), "baseline restored")
		expect(#client.signal.connections == 0, "no frame connection left")
	end
)

case(
	"client: yields to foreign tracks, sneaking, block, guard, ranged weapons, states and a swing",
	function(s)
		local character = newFighter(s, "Human")
		local client = newWorld(s, { character })
		client.world.switch(true)
		for _, id in ipairs({ "10", "11", "22", "33", "44", "55" }) do
			character.play(id)
		end
		client.frames(30)
		local function shown(): boolean
			return drives(client, character, "LowerTorso")
		end
		local function check(label: string, start: () -> (), stop: () -> ())
			expect(shown(), label .. ": shown before (Animate's own tracks are allowed)")
			start()
			client.frames(20)
			expect(not shown(), label .. ": must yield")
			stop()
			client.frames(20)
			expect(shown(), label .. ": comes back")
		end
		for _, id in ipairs({ "999", "66" }) do -- an emote, Animate's climbing
			check("track " .. id, function()
				character.play(id)
			end, function()
				table.remove(character.tracks)
			end)
		end
		for name, value in
			pairs({ EldoriaSneaking = true, EldoriaBlocking = true, EldoriaGuardDir = "Up" } :: any)
		do
			check(name, function()
				character.set(name, value)
			end, function()
				character.set(name, nil)
			end)
		end
		local ranged = {}
		for id, item in pairs(s.items.Items) do
			local kind = item.weaponType
			if
				kind and (kind == "bow" or kind == "crossbow" or kind == "staff" or s.throw.canThrow(item))
			then
				ranged[kind] = id
			end
		end
		for _, kind in ipairs({ "bow", "crossbow", "staff", "spear" }) do
			expect(ranged[kind], "an item of type " .. kind)
			check(kind, function()
				character.hold(ranged[kind])
			end, function()
				character.hold(nil)
			end)
		end
		for _, state in ipairs({ "Seated", "Climbing", "Swimming", "Ragdoll" }) do
			check(state, function()
				character.state = state
			end, function()
				character.state = "Running"
			end)
		end
		local writer, layer = client.writers.forCharacter(character), nil
		check("swing", function()
			layer = writer:addLayer({ order = 100, joints = {}, swing = {}, apply = function() end })
		end, function()
			writer:removeLayer(layer)
		end)
	end
)

case("client: a held sword leaves the right arm alone; remote characters only within 150 studs", function(s)
	local own, other = newFighter(s, "Human"), newFighter(s, "Dwarf")
	local client = newWorld(s, { own, other })
	client.world.switch(true)
	own.hold("IronSword")
	other.root.Position = s.Vector3.new(0, 5, -145)
	own.root.Position = s.Vector3.new(0, 5, 900)
	client.frames(30)
	for _, part in ipairs({ "RightUpperArm", "RightLowerArm", "RightHand" }) do
		expect(not drives(client, own, part), part .. " is the weapon's")
		expect(own.joints[part].Transform == s.CFrame.identity, part .. " untouched")
	end
	expect(
		drives(client, own, "LeftUpperArm") and drives(client, own, "UpperTorso"),
		"the rest, at any distance"
	)
	expect(not drives(client, other, "LowerTorso"), "155 studs away: nothing")
	other.root.Position = s.Vector3.new(0, 5, -130)
	client.frames(20)
	expect(drives(client, other, "LowerTorso"), "140 studs: shown")
	other.root.Position = s.Vector3.new(0, 5, -300)
	client.frames(20)
	expect(not drives(client, other, "LowerTorso"), "fades out again")
end)

case(
	"client: tracks are scanned on a timer, not per frame; the cycle runs backward with Animate's",
	function(s)
		local character = newFighter(s, "Human")
		local client = newWorld(s, { character })
		client.world.switch(true)
		local calls, original = 0, character.animator.GetPlayingAnimationTracks
		function character.animator.GetPlayingAnimationTracks(): any
			calls += 1
			return original()
		end
		local track = character.play("22", 1)
		character.go(0, 0, 12)
		client.frames(60)
		expect(calls <= 26, "scans in one second: " .. calls)
		track.Speed = -1
		client.frames(8) -- the next scan sees the turned track; n frames backward and n forward end in the same pose
		local here = character.joints.LeftUpperLeg.Transform
		client.frames(12)
		track.Speed = 1
		character.animator.AnimationPlayed:fire(track)
		client.frames(12)
		local back = character.joints.LeftUpperLeg.Transform
		expect(near((here:ToEulerAnglesYXZ()), (back:ToEulerAnglesYXZ()), 1e-3), "forward undoes backward")
	end
)

case("client: respawn, streaming, death and leaving remove the layer and every connection", function(s)
	local first = newFighter(s, "Human")
	local client = newWorld(s, { first })
	local player = client.all[1]
	local function hooks(character: any): number
		return #character.ChildAdded.connections
			+ #character.ChildRemoved.connections
			+ #character.DescendantAdded.connections
			+ #character.AncestryChanged.connections
			+ #character.animator.AnimationPlayed.connections
	end
	client.frames(1)
	local before = hooks(first)
	client.world.switch(true)
	client.frames(10)
	expect(hooks(first) > before, "hooked")
	client.players.PlayerRemoving:fire(player)
	expect(#first.animator.AnimationPlayed.connections == 0, "leave: no track hook")
	expect(#client.signal.connections == 0, "leave: no frame hook")

	client.players.PlayerAdded:fire(player)
	client.frames(10)
	expect(layerOf(client, first), "back")
	player.CharacterRemoving:fire(first)
	expect(#client.signal.connections == 0, "respawn: old layer gone")
	local second = newFighter(s, "Human")
	player.Character = second
	player.CharacterAdded:fire(second)
	client.frames(10)
	expect(layerOf(client, second), "respawn: new layer")
	local parent = second.Parent
	second.Parent = nil
	second.AncestryChanged:fire()
	expect(#client.signal.connections == 0, "streamed out")
	second.Parent = parent
	second.AncestryChanged:fire()
	client.frames(10)
	expect(layerOf(client, second), "streamed in")
	second.humanoid.Health = 0
	client.frames(1)
	expect(not layerOf(client, second), "dead")
end)

case("server: mirrors only true to Workspace, off by default", function(s)
	local changed = kit.newSignal()
	local value: any = nil
	local mirrored: any = "unset"
	local services: any = {
		ReplicatedStorage = {
			WaitForChild = function(): any
				return {
					WaitForChild = function(): any
						return s.clips
					end,
				}
			end,
		},
		ServerStorage = {
			GetAttribute = function(_: any, name: string): any
				return if name == SWITCH then value else nil
			end,
			GetAttributeChangedSignal = function(): any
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
	local values: { any } = { true, "yes", true, false }
	for _, new in ipairs(values) do
		value = new
		changed:fire()
		expect(mirrored == (if new == true then true else nil), "mirror of " .. tostring(value))
	end
end)

case("source guards: pure rule, layer order, presentation only", function(s)
	expect(s.clips.ORDER == s.registry.MOVEMENT_PRIORITY, "one order")
	expect(s.clips.ORDER < s.guard.ORDER and s.clips.ORDER < s.pose.UPPER_ORDER, "lowest layer")
	local pure = s.read("src/shared/Eldoria/MovementClips.luau")
	for _, needle in ipairs({ "require(", "game:", "Instance.new", "workspace", "task." }) do
		expect(not string.find(pure, needle, 1, true), "MovementClips must not use " .. needle)
	end
	local client = s.read(SCRIPT)
	for _, needle in ipairs({
		"FireServer",
		"SetAttribute",
		"AdjustSpeed",
		".Transform",
		"PreSimulation",
		"task.wait",
		"CharacterJointWriter.new(",
		":destroy()",
		":Play(",
		"legs =",
		"stance =",
	}) do
		expect(not string.find(client, needle, 1, true), "client must not use " .. needle)
	end
end)

return cases
