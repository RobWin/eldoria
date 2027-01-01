--!strict
-- Visible swings of other players: the pure SwingObserver, the counter EldoriaSwingSeq in the REAL vendor Combat.luau,
-- MeleeAnimator:playRemote and the REAL EldoriaSwingObserver.client.luau with the real CharacterJointWriter in a small
-- fake world. Lune only: signals fire at once, nothing replicates, no Studio run.
-- Subject: { observer = SwingObserver, newCombat, newArcher, fakes = RobloxFakes, load(path, environment), read, roblox,
-- modules = { [name] = real shared module } }.
type Case = { name: string, run: (any) -> () }

local SEQ = "EldoriaSwingSeq"
local CLIENT = "src/client/EldoriaSwingObserver.client.luau"
local COMBAT = "src/shared/SurvivorCore/systems/Combat.luau"

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function contains(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- Runs fn while step `index` of a weapon has an authored animation id; always restores the shared config.
local function withAuthoredStep(s: any, weaponType: string, index: number, fn: () -> ())
	local step = s.modules.MeleeAnimations.weapons[weaponType].steps[index]
	step.animationId = "rbxassetid://1"
	local ok, err = pcall(function(): any
		fn()
		return nil
	end)
	step.animationId = ""
	assert(ok, tostring(err))
end

-- ===== fake client world =====

local function newInstance(s: any, className: string, name: string): any
	local inst: any = { ClassName = className, Name = name, children = {}, attributes = {}, signals = {} }
	for _, event in ipairs({ "ChildRemoved", "AncestryChanged" }) do
		inst[event] = s.fakes.newSignal()
	end
	if className == "Trail" then
		function inst.Clear(self: any)
			self.clearCount = (self.clearCount or 0) + 1
		end
	end
	function inst.IsA(_: any, class: string): boolean
		return class == className or (class == "BasePart" and className == "Part")
	end
	function inst.FindFirstChild(_: any, childName: string): any
		for _, child in ipairs(inst.children) do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	function inst.WaitForChild(_: any, childName: string): any
		return inst:FindFirstChild(childName)
	end
	function inst.FindFirstChildOfClass(_: any, class: string): any
		for _, child in ipairs(inst.children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function inst.GetDescendants(_: any): { any }
		local out = {}
		for _, child in ipairs(inst.children) do
			table.insert(out, child)
			for _, below in ipairs(child:GetDescendants()) do
				table.insert(out, below)
			end
		end
		return out
	end
	function inst.GetAttribute(_: any, key: string): any
		return inst.attributes[key]
	end
	function inst.GetAttributeChangedSignal(_: any, key: string): any
		inst.signals[key] = inst.signals[key] or s.fakes.newSignal()
		return inst.signals[key]
	end
	function inst.set(key: string, value: any)
		inst.attributes[key] = value
		inst:GetAttributeChangedSignal(key):Fire()
	end
	return inst
end

local function attach(child: any, parent: any): any
	child.Parent = parent
	table.insert(parent.children, child)
	return child
end

local function newCharacter(s: any, position: any?): any
	local character = newInstance(s, "Model", "Character")
	character.Parent = {}
	local root = attach(newInstance(s, "Part", "HumanoidRootPart"), character)
	root.Position = position or s.roblox.Vector3.new(0, 3, 0)
	root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = 0 }
	character.root = root
	character.joints = {}
	for _, entry in ipairs(s.modules.MovementPose.PARTS) do
		local part = attach(newInstance(s, "Part", entry.key), character)
		local joint = attach(newInstance(s, "Motor6D", entry.joint), part)
		joint.Part1 = part
		joint.Transform = s.roblox.CFrame.identity
		character.joints[entry.key] = joint
	end
	local humanoid = attach(newInstance(s, "Humanoid", "Humanoid"), character)
	humanoid.Health = 100
	humanoid.MoveDirection = { Magnitude = 0 }
	character.humanoid = humanoid
	attach(newInstance(s, "Animator", "Animator"), humanoid).EvaluationThrottled = false
	function character.hold(itemId: string?): any
		local old = character:FindFirstChildOfClass("Tool")
		if old then
			table.remove(character.children, table.find(character.children, old))
			old.Parent = nil
			character.ChildRemoved:Fire(old)
		end
		if not itemId then
			return nil
		end
		local tool = newInstance(s, "Tool", itemId)
		tool.attributes._ItemId = itemId
		local blade = attach(newInstance(s, "Part", "Blade"), tool)
		attach(newInstance(s, "Trail", "EldoriaMeleeTrail"), blade).Enabled = false
		return attach(tool, character)
	end
	function character.posed(): boolean
		return character.joints.RightUpperArm.Transform ~= s.roblox.CFrame.identity
	end
	function character.swing()
		character.set(SEQ, (character.attributes[SEQ] or 0) + 1)
	end
	return character
end

local function newPlayer(s: any, character: any): any
	return {
		Character = character,
		CharacterAdded = s.fakes.newSignal(),
		CharacterRemoving = s.fakes.newSignal(),
	}
end

-- The real writer and animator modules on a fake clock; `plays` records every playRemote as "type step".
local function newWorld(s: any): any
	local clock = s.fakes.newClock(100)
	local signal = s.fakes.newSignal()
	local world: any = { clock = clock, signal = signal, plays = {}, options = {}, log = {}, delayed = 0 }
	local storage = newInstance(s, "ReplicatedStorage", "ReplicatedStorage")
	local eldoria: any = attach(newInstance(s, "Folder", "Eldoria"), storage)
	storage.Eldoria = eldoria
	for name, module in pairs(s.modules) do
		local node = attach(newInstance(s, "ModuleScript", name), eldoria)
		node.module = module
		eldoria[name] = node
	end
	world.players = {
		PlayerAdded = s.fakes.newSignal(),
		PlayerRemoving = s.fakes.newSignal(),
		list = {},
	}
	function world.players.GetPlayers(): { any }
		return world.players.list
	end
	world.workspace = {
		CurrentCamera = { CFrame = { Position = s.roblox.Vector3.new(0, 5, 10) } },
		GetServerTimeNow = function(): number
			return clock.now + 5000
		end,
	}
	local services: any = {
		Players = world.players,
		ReplicatedStorage = storage,
		RunService = { PreSimulation = signal },
		Workspace = world.workspace,
	}
	local scripts = newInstance(s, "Folder", "PlayerScripts")
	local function note(line: string)
		table.insert(world.log, line)
	end
	world.environment = {
		game = {
			GetService = function(_: any, name: string): any
				return assert(services[name], "no fake service " .. name)
			end,
		},
		script = { Parent = scripts },
		require = function(node: any): any
			return node.module
		end,
		os = { clock = clock.read },
		task = {
			delay = function()
				world.delayed += 1
			end,
		},
		CFrame = s.roblox.CFrame,
		print = note,
		warn = note,
	}
	local writerNode = attach(newInstance(s, "ModuleScript", "CharacterJointWriter"), scripts)
	writerNode.module = s.load("src/client/CharacterJointWriter.luau", world.environment)
	world.writers = writerNode.module
	if s.modules.ShieldDefs then
		local watchNode = attach(newInstance(s, "ModuleScript", "ShieldWatch"), scripts)
		watchNode.module = s.load("src/client/ShieldWatch.luau", world.environment)
	end
	local animatorNode = attach(newInstance(s, "ModuleScript", "MeleeAnimator"), scripts)
	animatorNode.module = s.load("src/client/MeleeAnimator.luau", world.environment)
	world.animator = animatorNode.module
	world.animator.setClock(clock.read)
	function world.start()
		local playRemote = world.animator.playRemote
		world.animator.playRemote = function(
			self: any,
			tool: any,
			weaponType: string,
			step: number,
			writer: any
		)
			local started = playRemote(self, tool, weaponType, step, writer)
			table.insert(world.plays, weaponType .. " " .. step .. (if started then "" else " failed"))
			return started
		end
		s.load(CLIENT, world.environment)
	end
	function world.frames(count: number)
		for _ = 1, count do
			clock:advance(1 / 60)
			signal:Fire()
		end
	end
	function world.take(): string
		local out = table.concat(world.plays, ", ")
		world.plays = {}
		return out
	end
	return world
end

-- World with the running client, the own character and one other player holding `itemId`.
local function watching(s: any, itemId: string?): (any, any, any)
	local world = newWorld(s)
	local me = newPlayer(s, newCharacter(s))
	local character = newCharacter(s)
	character.hold(itemId or "IronSword")
	local other = newPlayer(s, character)
	world.players.LocalPlayer = me
	world.players.list = { me, other }
	world.me = me
	world.start()
	return world, character, other
end

-- A second swing 0.7 s later: past the sword cooldown, inside resetAfter.
local function later(world: any, seconds: number?)
	world.clock:advance(seconds or 0.7)
end

-- ===== real Combat =====

local SWORD, BOW = "TestSword", "TestBow"

local function newArena(s: any): (any, any, (any?) -> ())
	local defs: { [string]: any } = {
		[SWORD] = { id = SWORD, weaponKind = "melee", weaponCooldown = 0.6 },
		[BOW] = { id = BOW, weaponKind = "bow" },
	}
	local rec = s.newCombat(defs)
	rec.start()
	local archer = s.newArcher()
	archer.hold(SWORD)
	return rec, archer, function(extra: any?)
		rec.handlers.CombatSwing[1](archer.player, extra)
	end
end

local function counter(archer: any): any
	return archer.player.Character:GetAttribute(SEQ)
end

local cases: { Case } = {
	{
		name = "swing observer: a missing counter is 0 so the first swing plays; an existing one never plays at first sight",
		run = function(s)
			local o = s.observer
			local fresh = o.newState(nil)
			eq(o.observe(fresh, nil), false, "still nothing")
			eq(o.observe(fresh, 1), true, "first swing")
			eq(o.observe(fresh, 1), false, "same value")
			local late = o.newState(7)
			eq(o.observe(late, 7), false, "late joiner: the old swing")
			eq(o.observe(late, 8), true, "late joiner: the next swing")
			eq(o.observe(late, 11), true, "several swings in one change are one")
			eq(o.observe(late, nil), false, "a removed counter is no swing")
			eq(o.observe(late, 1), true, "and starts again")
			eq(o.observe(o.newState(2 ^ 30), 1), true, "wrap from 2^30 to 1")
			for _, bad in ipairs({ "3", 0 / 0, true, {} } :: { any }) do
				eq(o.observe(o.newState(nil), bad), false, "not a counter: " .. tostring(bad))
			end
		end,
	},
	{
		name = "swing observer: steps follow the combo, restart after resetAfter and are never gated by the send cooldown",
		run = function(s)
			local o = s.observer
			local state = o.newState(nil)
			local seen = {}
			-- 10.05 is far inside the owner's cooldown (jitter): it must still count.
			for _, at in ipairs({ 10, 10.05, 11, 12, 13.1, 14.4 }) do
				table.insert(seen, tostring(o.nextStep(state, "sword", at)))
			end
			eq(table.concat(seen, " "), "1 2 3 1 2 1", "sword steps")
			eq(o.nextStep(state, "axe", 15), 2, "a weapon swap keeps counting, like the owner's combo")
			eq(o.nextStep(state, "whip", 15), nil, "unknown type")
			eq(state.combo.step, 2, "unknown type does not advance")
		end,
	},
	{
		name = "swing observer: weapon type as in EldoriaCombat; ranged, unknown and pose-less tools show nothing",
		run = function(s)
			local o = s.observer
			local items = s.modules.ItemData.Items
			local variants, ranged = 0, 0
			for id, item in pairs(items) do
				local shown = o.weaponType(id, item)
				if item.weaponType == "bow" or item.weaponType == "crossbow" then
					ranged += 1
					eq(shown, nil, id)
				elseif s.modules.MeleeAnimations.weapons[item.weaponType or ""] then
					eq(
						shown,
						s.modules.MeleeAnimations.typeFor(item.weaponType, id, item.twoHanded),
						id .. " type"
					)
					if item.twoHanded and shown ~= item.weaponType then
						variants += 1
					end
				else
					eq(shown, nil, id .. " has no config")
				end
			end
			assert(variants > 0 and ranged >= 2, "two-handed and ranged items are covered")
			eq(o.weaponType("IronSword", items.IronSword), "sword", "IronSword")
			eq(o.weaponType(nil, nil), nil, "no item id")
			eq(o.weaponType("NoSuchItem", nil), nil, "unknown item")
		end,
	},
	{
		name = "swing observer: an authored step is not procedural (its track replicates); range is 150 studs, NaN is out",
		run = function(s)
			local o = s.observer
			withAuthoredStep(s, "sword", 2, function()
				eq(o.isProcedural("sword", 1), true, "step 1")
				eq(o.isProcedural("sword", 2), false, "authored step 2")
				eq(o.weaponType("IronSword", s.modules.ItemData.Items.IronSword), "sword", "still counted")
			end)
			eq(o.isProcedural("sword", 9), false, "no such step")
			eq(o.isProcedural("whip", 1), false, "no such type")
			eq(o.inRange(150), true, "150")
			eq(o.inRange(150.1), false, "beyond")
			eq(o.inRange(0 / 0), false, "NaN")
		end,
	},
	{
		name = "swing counter in Combat: an accepted swing adds exactly 1 before the hit is resolved, whatever the client sends",
		run = function(s)
			local rec, archer, swing = newArena(s)
			eq(counter(archer), nil, "nothing at the start")
			local seen: any = nil
			rec.module.setWeaponResolver(function(): any
				seen = counter(archer)
				return 10
			end)
			swing(999)
			eq(seen, 1, "counted before the damage")
			eq(counter(archer), 1, "one swing, the extra argument is ignored")
			rec.now += 0.6
			swing()
			eq(counter(archer), 2, "second swing")
			archer.player.Character:SetAttribute(SEQ, 2 ^ 30)
			rec.now += 0.6
			swing()
			eq(counter(archer), 1, "wraps to 1, never to 0")
			archer.respawn()
			archer.hold(SWORD)
			rec.now += 0.6
			swing()
			eq(counter(archer), 1, "a new character starts at 1")
		end,
	},
	{
		name = "swing counter in Combat: cooling down, gated, dead, unarmed, unregistered and bow swings change nothing",
		run = function(s)
			local rec, archer, swing = newArena(s)
			swing()
			rec.now += 0.59
			swing()
			eq(counter(archer), 1, "cooldown")
			rec.now += 10
			for _, answer in ipairs({ false, 1, "error" } :: { any }) do
				rec.module.setAttackGate(function(): any
					assert(answer ~= "error", "gate bug")
					return answer
				end)
				swing()
				eq(counter(archer), 1, "gate " .. tostring(answer))
			end
			rec.module.setAttackGate(nil)
			archer.hold(nil)
			swing()
			eq(counter(archer), 1, "unarmed")
			archer.hold("NotAWeapon")
			swing()
			eq(counter(archer), 1, "item the server does not know")
			archer.hold(BOW)
			swing()
			eq(counter(archer), 1, "bow")
			archer.hold(SWORD)
			archer.die()
			swing()
			eq(counter(archer), 1, "dead")
			local character = archer.player.Character
			archer.player.Character = nil
			swing()
			eq(character:GetAttribute(SEQ), 1, "no character")
			archer.player.Character = character
			character.humanoid.Health = 100
			swing()
			eq(counter(archer), 2, "control: the same swing is accepted once nothing refuses it")
		end,
	},
	{
		name = "swing counter source: one write, right after the cooldown; the handler still takes only the player",
		run = function(s)
			local combat = s.read(COMBAT)
			assert(
				contains(
					combat,
					"nextSwingAt[player] = now + cooldown\n\tlocal character = player.Character :: any\n\tcharacter:SetAttribute(SWING_SEQ_ATTRIBUTE,"
				),
				"counted right after nextSwingAt"
			)
			eq(select(2, string.gsub(combat, "SetAttribute%(SWING_SEQ_ATTRIBUTE", "")), 1, "writes")
			assert(contains(combat, `local SWING_SEQ_ATTRIBUTE = "{s.observer.SEQ_ATTRIBUTE}"`), "same name")
			assert(
				contains(
					combat,
					'Remotes.event("CombatSwing").OnServerEvent:Connect(function(player)\n\t\tonMeleeSwing(player)\n\tend)'
				),
				"CombatSwing takes only the player"
			)
		end,
	},
	{
		name = "melee animator playRemote: plays the step without send, slash, report or combo; a new swing replaces the old",
		run = function(s)
			local world = newWorld(s)
			local character = newCharacter(s)
			local tool = character.hold("IronSword")
			local calls = {}
			local function record(name: string): () -> ()
				return function()
					table.insert(calls, name)
				end
			end
			local animator = world.animator.new(
				character,
				record("send"),
				record("slash"),
				nil,
				{ report = record("report") }
			)
			local writer = world.writers.forCharacter(character)
			eq(animator:playRemote(tool, "sword", 2, writer), true, "started")
			local first = animator.procedural
			eq(first.stepIndex, 2, "the given step")
			world.frames(6)
			assert(character.posed(), "arm moves")
			eq(animator:playRemote(tool, "sword", 3, writer), true, "again, inside the cooldown")
			assert(animator.procedural ~= first and animator.procedural.stepIndex == 3, "replaced")
			eq(#writer.layers, 1, "one layer")
			world.frames(60)
			eq(character.posed(), false, "ended by itself")
			eq(world.signal:connectionCount(), 0, "no frame work left")
			eq(animator.state.step, 0, "MeleeCombo not used")
			animator:playRemote(tool, "sword", 1, writer)
			local trail = animator.trail
			local beforeCancel = trail.clearCount or 0
			animator:cancel()
			eq(trail.Enabled, false, "cancel disables the trail")
			eq(trail.clearCount, beforeCancel + 1, "cancel clears pending trail segments")
			eq(#writer.layers, 0, "cancel ends it")
			eq(animator:playRemote(tool, "sword", 9, writer), false, "no such step")
			eq(animator:playRemote(tool, "sword", 1, nil), false, "no writer")
			animator:destroy()
			eq(animator:playRemote(tool, "sword", 1, writer), false, "destroyed")
			eq(table.concat(calls, " "), "", "nothing sent, slashed or reported")
			eq(#world.log + world.delayed, 0, "nothing printed or scheduled")
		end,
	},
	{
		name = "melee animator playRemote: isMoving replaces MoveDirection for the locomotion joints; default unchanged",
		run = function(s)
			local world = newWorld(s)
			local character = newCharacter(s)
			local tool = character.hold("IronSword")
			local writer = world.writers.forCharacter(character)
			local function noop() end
			local moving = true
			local remote = world.animator.new(character, noop, noop, nil, {
				report = noop,
				isMoving = function(): boolean
					return moving
				end,
			})
			remote:playRemote(tool, "sword", 1, writer)
			world.frames(1)
			eq(remote.procedural.moving, true, "asked")
			moving = false
			character.humanoid.MoveDirection = { Magnitude = 1 }
			world.frames(1)
			eq(remote.procedural.moving, false, "MoveDirection is ignored")
			remote:destroy()
			local own = world.animator.new(character, noop, noop, writer, { report = noop })
			own:playRemote(tool, "sword", 1, writer)
			world.frames(1)
			eq(own.procedural.moving, true, "default: MoveDirection")
		end,
	},
	{
		name = "swing observer client: each swing of another player plays the next step; own swings and old counters do not",
		run = function(s)
			local world, character = watching(s)
			character.swing()
			eq(world.take(), "sword 1", "first swing from a missing counter")
			world.frames(6)
			assert(character.posed(), "the arm moves")
			later(world)
			character.swing()
			later(world)
			character.swing()
			later(world, 1.3)
			character.swing()
			eq(world.take(), "sword 2, sword 3, sword 1", "combo and reset")
			local own = world.me.Character
			own.hold("IronSword")
			own.swing()
			world.frames(3)
			eq(world.take(), "", "own swing is left to EldoriaCombat")
			eq(own.posed(), false, "own body untouched")
			eq(own:GetAttributeChangedSignal(SEQ):connectionCount(), 0, "own character is not watched")
			-- A player who joins with a counter that is already running.
			local veteran = newCharacter(s)
			veteran.hold("IronSword")
			veteran.attributes[SEQ] = 41
			world.players.PlayerAdded:Fire(newPlayer(s, veteran))
			eq(world.take(), "", "old swing not replayed")
			veteran.swing()
			eq(world.take(), "sword 1", "next one is")
			eq(#world.log + world.delayed, 0, "nothing printed or scheduled")
		end,
	},
	{
		name = "swing observer client: far, authored and unsupported swings play nothing; far and authored ones still count",
		run = function(s)
			local world, character = watching(s)
			character.root.Position = s.roblox.Vector3.new(0, 3, -200)
			character.swing()
			eq(world.take(), "", "200 studs away")
			character.root.Position = s.roblox.Vector3.new(0, 3, 0)
			later(world)
			character.swing()
			eq(world.take(), "sword 2", "the far swing was step 1")
			withAuthoredStep(s, "sword", 3, function()
				later(world)
				character.swing()
				eq(world.take(), "", "authored step 3 replicates by itself")
			end)
			later(world)
			character.swing()
			eq(world.take(), "sword 1", "after step 3")
			world.workspace.CurrentCamera = nil
			later(world)
			character.swing()
			eq(world.take(), "", "no camera")
			world.workspace.CurrentCamera = { CFrame = { Position = s.roblox.Vector3.new(0, 5, 10) } }
			for _, itemId in ipairs({ "Shortbow", "StonePickaxe", "NoSuchItem" }) do
				character.hold(itemId)
				character.swing()
				eq(world.take(), "", itemId)
			end
			character.hold(nil)
			character.swing()
			eq(world.take(), "", "empty hand")
		end,
	},
	{
		name = "swing observer client: Tool gone, shield, action lock and death end the swing; none starts while locked",
		run = function(s)
			local world, character = watching(s)
			local now = world.workspace.GetServerTimeNow
			local function swinging(label: string)
				later(world, 2)
				character.swing()
				world.frames(6)
				eq(world.take(), "sword 1", label .. ": plays")
				assert(character.posed(), label .. ": posed")
			end
			swinging("tool")
			character.hold(nil)
			eq(character.posed(), false, "Tool gone")
			character.hold("IronSword")
			swinging("shield")
			character.set("EldoriaBlocking", true)
			eq(character.posed(), false, "shield up")
			character.swing()
			eq(world.take(), "", "none while blocking")
			character.set("EldoriaBlocking", false)
			swinging("lock")
			character.set("EldoriaActionLockUntil", now() - 1)
			assert(character.posed(), "an expired lock changes nothing")
			character.set("EldoriaActionLockUntil", now() + 1)
			eq(character.posed(), false, "locked")
			character.swing()
			eq(world.take(), "", "none while locked")
			swinging("death")
			character.humanoid.Health = 0
			world.frames(1)
			eq(world.signal:connectionCount(), 0, "death ends it")
			character.swing()
			eq(world.take(), "", "none when dead")
		end,
	},
	{
		name = "swing observer client: streaming gets a new writer; removal, respawn and leaving release everything",
		run = function(s)
			local world, character, other = watching(s)
			character.swing()
			world.frames(3)
			local old = world.writers.forCharacter(character)
			local parent = character.Parent
			character.Parent = nil
			character.AncestryChanged:Fire()
			eq(old.destroyed, true, "the writer ends with the stream-out")
			eq(world.signal:connectionCount(), 0, "no frame work")
			character.swing()
			eq(world.take(), "sword 1", "nothing plays while it is away")
			character.Parent = parent
			character.AncestryChanged:Fire()
			later(world, 2)
			character.swing()
			eq(world.take(), "sword 1", "back: plays again")
			world.frames(6)
			assert(character.posed(), "on a living writer")

			-- Respawn: CharacterRemoving, then a new character.
			other.CharacterRemoving:Fire(character)
			eq(character.posed(), false, "removed character is released")
			eq(character:GetAttributeChangedSignal(SEQ):connectionCount(), 0, "not watched any more")
			eq(character.ChildRemoved:connectionCount(), 0, "no Tool listener")
			local second = newCharacter(s)
			second.hold("IronSword")
			other.Character = second
			other.CharacterAdded:Fire(second)
			second.swing()
			eq(world.take(), "sword 1", "a new life starts at step 1")
			world.players.PlayerRemoving:Fire(other)
			eq(world.signal:connectionCount(), 0, "leaving ends the swing")
			for _, name in ipairs({ SEQ, "EldoriaBlocking", "EldoriaActionLockUntil" }) do
				eq(second:GetAttributeChangedSignal(name):connectionCount(), 0, name .. " listener")
			end
			eq(other.CharacterAdded:connectionCount(), 0, "player listeners")
			second.swing()
			eq(world.take(), "", "gone")
		end,
	},
	{
		name = "swing observer client: a directional swing starts at the elapsed server time, fades in and lands with the server",
		run = function(s)
			local world, character = watching(s)
			local now = world.workspace.GetServerTimeNow
			local function intent(sequence: number, direction: string, ago: number)
				local rules = s.modules.DirectionalMeleeRules
				character.set("EldoriaDirSwing", rules.pack(sequence, direction, now() - ago, 0.6))
			end
			local writer = world.writers.forCharacter(character)
			local function marker(name: string): number
				return writer:swing().markers[name]
			end
			intent(1, "left", 0.2)
			eq(writer:swing().weaponType, "swordDirectional", "a clip of its own")
			eq(writer:swing().stepIndex, 2, "the left one")
			local driver = s.modules.MeleePoseDriver
			eq(writer:swing().variant, driver.DIRECTIONAL_LIBRARY, "its library cut, as for the own swing")
			world.frames(1)
			assert(character.posed(), "moves at once")
			assert(writer:swing().weight < 0.5, "no jump into the wind-up")
			world.frames(17) -- 0.5 s
			assert(math.abs(writer:swing().elapsed - 0.5) < 1e-6, "clip time = server time")
			eq(writer:swing().weight, 1, "faded in")
			world.frames(7) -- 0.617 s
			assert(
				writer:swing().elapsed >= marker("Hit"),
				"hits at 0.6 s of server time, not 0.6 s after it was seen"
			)
			character.set("EldoriaDirSwing", nil)
			assert(writer:swing(), "landed: the follow-through finishes")
			world.frames(60)
			eq(world.signal:connectionCount(), 0, "ended by itself")

			intent(2, "right", 0)
			world.frames(12)
			character.set("EldoriaDirSwing", nil)
			world.frames(3)
			assert(character.posed() and writer:swing().weight < 0.6, "fading")
			world.frames(4)
			eq(character.posed(), false, "cancelled in the wind-up")
			intent(3, "middle", 0)
			world.frames(6)
			character.set("EldoriaGuardDir", "left")
			world.frames(7)
			eq(character.posed(), false, "a raised sword guard ends it")
			intent(4, "right", 0)
			eq(writer:swing(), nil, "none while guarding")
			character.set("EldoriaGuardDir", nil)
			character.hold("StoneAxe")
			intent(5, "right", 0)
			eq(writer:swing(), nil, "not a one-handed sword")
			eq(world.take(), "", "never through playRemote")
		end,
	},
	{
		name = "swing observer client: a directional swing that is already there at first sight is not shown, the next one is",
		run = function(s)
			local world = watching(s)
			local rules = s.modules.DirectionalMeleeRules
			local late = newCharacter(s)
			late.hold("IronSword")
			local function text(sequence: number): any
				return rules.pack(sequence, "right", world.workspace.GetServerTimeNow(), 0.6)
			end
			late.attributes.EldoriaDirSwing = text(7)
			local other = newPlayer(s, late)
			world.players.PlayerAdded:Fire(other)
			local writer = world.writers.forCharacter(late)
			late:GetAttributeChangedSignal("EldoriaDirSwing"):Fire()
			eq(writer:swing(), nil, "old swing")
			late.set("EldoriaDirSwing", nil)
			late.set("EldoriaDirSwing", text(8))
			assert(writer:swing(), "next swing")
			world.players.PlayerRemoving:Fire(other)
			eq(world.signal:connectionCount(), 0, "leaving ends it")
			for _, name in ipairs({ "EldoriaDirSwing", "EldoriaGuardDir" }) do
				eq(late:GetAttributeChangedSignal(name):connectionCount(), 0, name .. " listener")
			end
		end,
	},
	{
		name = "swing observer client: walking by root velocity keeps the leg and root keys out",
		run = function(s)
			local world, character = watching(s)
			local pelvis = character.joints.LowerTorso
			character.root.AssemblyLinearVelocity = { X = 16, Y = 0, Z = 0 }
			character.swing()
			world.frames(6)
			eq(pelvis.Transform, s.roblox.CFrame.identity, "walking: the walk cycle keeps the pelvis")
			assert(character.posed(), "the arm still swings")
			character.root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = 0 }
			character.humanoid.MoveDirection = { Magnitude = 1 }
			world.frames(3)
			assert(pelvis.Transform ~= s.roblox.CFrame.identity, "standing: MoveDirection does not count")
		end,
	},
	{
		name = "swing observer source guards: nothing sent, no frame loop, own player skipped, writer asked per swing",
		run = function(s)
			local client = s.read(CLIENT)
			for _, banned in ipairs({
				"FireServer",
				"RemoteEvent",
				"SetAttribute",
				"RunService",
				":swing(",
				"task.",
			}) do
				assert(not contains(client, banned), "client must not use " .. banned)
			end
			assert(contains(client, "if player == Players.LocalPlayer or"), "own player skipped")
			assert(
				contains(client, "step, CharacterJointWriter.forCharacter(character))"),
				"writer asked for per swing"
			)
			assert(contains(client, "MeleeAnimator.new(character, noop, noop, nil, {"), "no send, no slash")
			assert(contains(client, "report = noop"), "silent path log")
			assert(contains(client, 'local sessions = setmetatable({}, { __mode = "k" })'), "weak-keyed")
			assert(not contains(s.read("src/shared/Eldoria/SwingObserver.luau"), "GetService"), "pure rules")
			assert(
				not contains(s.read("src/client/EldoriaCombat.client.luau"), "playRemote"),
				"the own swing path does not use the remote entry"
			)
		end,
	},
}

return cases
