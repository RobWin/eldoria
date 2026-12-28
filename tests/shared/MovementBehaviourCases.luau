--!strict
-- BEHAVIOUR tests for the REAL vendor src/shared/SurvivorCore/systems/Movement.luau (Movement 2a/2b),
-- loaded in Lune against tests/shared/RobloxFakes.luau with a fake clock (os.clock), fake Heartbeat,
-- fake RemoteEvents and a fake SurvivalStats Energy store. The real LoadGate, SpeedModifier,
-- DodgeProvider, DodgeRules and MovementConfig (with a fake foundation Config) are loaded fresh per case.
-- Lune only: no engine Humanoid, no replication, no physics, no Studio TestService run.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module }
type Case = { name: string, run: (any) -> () }

local MOVEMENT = "src/shared/SurvivorCore/systems/Movement.luau"
local LOAD_GATE = "src/shared/SurvivorCore/systems/LoadGate.luau"
local SPEED_MODIFIER = "src/shared/SurvivorCore/systems/SpeedModifier.luau"
local DODGE_PROVIDER = "src/shared/SurvivorCore/systems/DodgeProvider.luau"
local DODGE_RULES = "src/shared/Eldoria/DodgeRules.luau"
local MOVEMENT_CONFIG = "src/shared/SurvivorCore/shared/MovementConfig.luau"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: any, b: number): boolean
	return type(a) == "number" and math.abs(a - b) <= 1e-6
end

-- A started Movement plus handles. Defaults: LoadGate allows everyone, DodgeRules installed with DEFAULTS,
-- no SpeedModifier provider, vendor MovementConfig DEFAULTS (Walk 16, Sprint 24, Exhausted 6).
local function harness(s: any, configOverride: any?): any
	local F = s.fakes
	local world = F.newEnvironment()
	local h: any = { world = world, clock = world.clock, players = world.players, run = world.runService }
	h.loadGate = s.load(LOAD_GATE)
	h.speed = s.load(SPEED_MODIFIER)
	h.provider = s.load(DODGE_PROVIDER)
	h.rules = s.load(DODGE_RULES)
	h.blockProvider = s.load("src/shared/SurvivorCore/systems/BlockProvider.luau")
	local noop = function() end
	local movementConfig = s.load(MOVEMENT_CONFIG, {
		script = F.node({ "shared", "MovementConfig" }),
		require = F.makeRequire({
			["foundation/Config"] = {
				defineSection = noop,
				get = function(): any
					return configOverride
				end,
			},
		}, "MovementConfig"),
	})
	h.remotes = {}
	local remotes = {
		event = function(name: string): any
			if h.remotes[name] == nil then
				h.remotes[name] = F.newRemoteEvent()
			end
			return h.remotes[name]
		end,
	}
	h.energy = {}
	h.adjustments = {}
	local stats = {
		getValue = function(player: any, name: string): any
			if name == "Energy" then
				return h.energy[player]
			end
			return nil
		end,
		getDefinition = function(_name: string): any
			return nil
		end,
		adjust = function(player: any, name: string, delta: number)
			table.insert(h.adjustments, { player = player, name = name, delta = delta })
			if name == "Energy" then
				h.energy[player] = math.clamp((h.energy[player] or 0) + delta, 0, 100)
			end
		end,
	}
	local env = table.clone(world.env)
	env.script = F.node({ "systems", "Movement" })
	env.require = F.makeRequire({
		["shared/MovementConfig"] = movementConfig,
		["shared/Remotes"] = remotes,
		["systems/SurvivalStats"] = stats,
		["systems/LoadGate"] = h.loadGate,
		["systems/SpeedModifier"] = h.speed,
		["systems/DodgeProvider"] = h.provider,
		["systems/BlockProvider"] = h.blockProvider,
	}, "Movement")
	h.movement = s.load(MOVEMENT, env)
	h.loadGate.set(function(): boolean
		return true
	end)
	h.provider.set(h.rules, table.clone(h.rules.DEFAULTS))
	h.movement.start()
	function h.join(name: string, energy: number?): (any, any, any)
		local player = F.newPlayer(name)
		h.energy[player] = energy or 100
		h.players:join(player)
		local humanoid = F.newHumanoid()
		local character = F.newCharacter(humanoid)
		h.players:spawn(player, character)
		return player, humanoid, character
	end
	function h.respawn(player: any): (any, any)
		local humanoid = F.newHumanoid()
		local character = F.newCharacter(humanoid)
		h.players:spawn(player, character)
		return humanoid, character
	end
	function h.tick(count: number?)
		for _ = 1, count or 1 do
			h.run:step(0.1)
		end
	end
	function h.energyAdjustments(player: any): { number }
		local out = {}
		for _, entry in ipairs(h.adjustments) do
			if entry.player == player and entry.name == "Energy" then
				table.insert(out, entry.delta)
			end
		end
		return out
	end
	function h.send(remote: string, player: any, ...: any)
		h.remotes[remote]:Fire(player, ...)
	end
	return h
end

local cases: { Case } = {
	{
		name = "MovementBehaviour: start connects 4 remotes, Heartbeat and player signals; a second start raises",
		run = function(s)
			local h = harness(s)
			for _, name in ipairs({ "SprintIntent", "StanceIntent", "DodgeIntent", "BlockIntent" }) do
				expect(h.remotes[name] and h.remotes[name].OnServerEvent:connectionCount() == 1, name)
			end
			expect(h.run.Heartbeat:connectionCount() == 1, "one Heartbeat connection")
			expect(h.players.PlayerAdded:connectionCount() == 1, "PlayerAdded")
			expect(h.players.PlayerRemoving:connectionCount() == 1, "PlayerRemoving")
			expect(not pcall(h.movement.start), "second start must raise")
		end,
	},
	{
		name = "MovementBehaviour: spawn writes base x EldoriaSpeedMult; first tick applies the SpeedModifier mult",
		run = function(s)
			local h = harness(s)
			local F = s.fakes
			h.speed.set(function(): (any, any)
				return 0.5, true
			end)
			local player = F.newPlayer("A")
			h.energy[player] = 100
			h.players:join(player)
			local humanoid = F.newHumanoid()
			humanoid:SetAttribute("EldoriaSpeedMult", 1.25)
			h.players:spawn(player, F.newCharacter(humanoid))
			expect(
				near(humanoid.WalkSpeed, 20),
				"spawn: 16 x 1.25 (SpeedModifier not applied until the tick)"
			)
			expect(humanoid.UseJumpPower == true and near(humanoid.JumpPower, 80), "spawn jump power")
			h.tick()
			expect(
				near(humanoid.WalkSpeed, 10),
				"tick: 16 x 0.5 x 1.25, got " .. tostring(humanoid.WalkSpeed)
			)
		end,
	},
	{
		name = "MovementBehaviour: players present before start and with an existing Character are set up",
		run = function(s)
			local F = s.fakes
			-- Join with Character already set (PlayerAdded path, not CharacterAdded).
			local h = harness(s)
			local player = F.newPlayer("Late")
			local humanoid = F.newHumanoid()
			humanoid:SetAttribute("EldoriaSpeedMult", 0.9)
			player.Character = F.newCharacter(humanoid)
			h.energy[player] = 100
			h.players:join(player) -- PlayerAdded with Character already set: addPlayer sets it up directly
			expect(near(humanoid.WalkSpeed, 16 * 0.9), "existing character set up on join")
		end,
	},
	{
		name = "MovementBehaviour: SprintIntent accepts booleans only; sprint raises speed and drains Energy per tick",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A")
			humanoid:setMoving(true)
			h.send("SprintIntent", player) -- nil payload
			-- Truthy non-booleans last: a missing type check would leave sprintRequested truthy.
			local bads: { any } = { 1, {}, "true" }
			for _, bad in ipairs(bads) do
				h.send("SprintIntent", player, bad)
			end
			h.tick()
			expect(near(humanoid.WalkSpeed, 16), "non-boolean sprint ignored")
			expect(#h.energyAdjustments(player) == 0, "no drain while walking")
			h.send("SprintIntent", player, true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 24), "sprint speed")
			expect(
				near(h.energy[player], 100 - 1.6),
				"drain 16/s x 0.1 s, got " .. tostring(h.energy[player])
			)
			h.send("SprintIntent", player, "false") -- malformed: still sprinting
			h.tick()
			expect(near(humanoid.WalkSpeed, 24) and near(h.energy[player], 100 - 3.2), "still sprinting")
			humanoid:setMoving(false)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16), "standing still: no sprint")
			expect(near(h.energy[player], 100 - 3.2), "no drain while still (regen still delayed)")
			h.send("SprintIntent", player, false)
			humanoid:setMoving(true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16), "sprint released")
		end,
	},
	{
		name = "MovementBehaviour: sprintAllowed=false (sneak) blocks sprint and drain; exhaustion falls back",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A", 2)
			-- Port-like provider: sneaking slows and forbids sprint.
			h.speed.set(function(p: any): (any, any)
				if h.movement.isSneaking(p) then
					return 0.5, false
				end
				return 1, true
			end)
			humanoid:setMoving(true)
			h.send("SprintIntent", player, true)
			h.send("StanceIntent", player, true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 8), "sneak speed, no sprint")
			expect(#h.energyAdjustments(player) == 0, "no drain while sneaking")
			h.send("StanceIntent", player, false)
			h.tick()
			expect(near(humanoid.WalkSpeed, 24) and near(h.energy[player], 0.4), "sprint after standing up")
			h.tick()
			expect(near(h.energy[player], 0), "drained to 0 (clamped)")
			h.tick()
			expect(
				near(humanoid.WalkSpeed, 6),
				"exhausted speed at 0 Energy, got " .. tostring(humanoid.WalkSpeed)
			)
			expect(humanoid.JumpPower == 0, "jump gated below MinToJump")
			expect(#h.energyAdjustments(player) == 2, "no drain at 0 Energy")
		end,
	},
	{
		name = "MovementBehaviour: Energy regenerates only after RegenDelaySeconds while standing still",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A", 50)
			humanoid:setMoving(true)
			h.send("SprintIntent", player, true)
			h.tick()
			humanoid:setMoving(false)
			local afterSprint = h.energy[player]
			h.tick(7) -- 0.7 s < 0.75 s
			expect(near(h.energy[player], afterSprint), "no regen inside the delay")
			h.tick(1)
			expect(h.energy[player] > afterSprint, "regen after the delay")
		end,
	},
	{
		name = "MovementBehaviour: walking regenerates at WalkRegenPerSecond after the delay; standing keeps RegenPerSecond",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A", 50)
			humanoid:setMoving(true)
			h.tick(7) -- 0.7 s < 0.75 s delay
			expect(#h.energyAdjustments(player) == 0, "no walk regen inside the delay")
			h.tick(1)
			local adjustments = h.energyAdjustments(player)
			expect(#adjustments == 1 and near(adjustments[1], 6 * 0.1), "walk rate 6/s x 0.1 s")
			humanoid:setMoving(false)
			h.tick()
			adjustments = h.energyAdjustments(player)
			expect(#adjustments == 2 and near(adjustments[2], 14 * 0.1), "standing rate 14/s unchanged")
		end,
	},
	{
		name = "MovementBehaviour: no walk regen while sprint is requested (even at 0 Energy) or after a sprint inside the delay",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A", 0)
			humanoid:setMoving(true)
			h.send("SprintIntent", player, true)
			h.clock:advance(5)
			h.tick(3)
			expect(#h.energyAdjustments(player) == 0, "sprint requested at 0 Energy: no regen")
			h.send("SprintIntent", player, false)
			h.tick()
			local adjustments = h.energyAdjustments(player)
			expect(
				#adjustments == 1 and near(adjustments[1], 0.6),
				"walk regen resumes once sprint is released"
			)
		end,
	},
	{
		name = "MovementBehaviour: no walk regen while block is requested or raised",
		run = function(s)
			local h = harness(s)
			local rules = s.load("src/shared/Eldoria/BlockRules.luau")
			h.blockProvider.set(rules, table.clone(rules.DEFAULTS), function(): boolean
				return true
			end)
			local player, humanoid = h.join("A", 50)
			humanoid:setMoving(true)
			h.clock:advance(5)
			h.send("BlockIntent", player, true)
			h.tick(3)
			for _, delta in ipairs(h.energyAdjustments(player)) do
				expect(delta < 0, "no positive Energy write while blocking, got " .. tostring(delta))
			end
			local before = #h.energyAdjustments(player)
			h.send("BlockIntent", player, false)
			h.tick()
			local after = h.energyAdjustments(player)
			expect(
				#after == before + 1 and near(after[#after], 0.6),
				"walk regen after the shield is lowered"
			)
		end,
	},
	{
		name = "MovementBehaviour: spend takes Energy once or nothing, needs life and a loaded profile, delays regeneration",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A", 20)
			expect(h.movement.canSpend(player, 15) and h.energy[player] == 20, "asking is free")
			expect(not h.movement.canSpend(player, 21) and not h.movement.spend(player, 21), "too much")
			for _, bad in ipairs({ -1, 0 / 0, math.huge }) do
				expect(not h.movement.spend(player, bad), "amount " .. bad)
			end
			expect(not h.movement.spend(s.fakes.newPlayer("Nobody"), 1), "unknown player")
			h.loadGate.set(function(): boolean
				return false
			end)
			expect(not h.movement.spend(player, 1), "not loaded")
			h.loadGate.set(function(): boolean
				return true
			end)
			expect(#h.energyAdjustments(player) == 0, "nothing spent yet")
			h.clock:advance(10)
			expect(h.movement.spend(player, 15) and h.energy[player] == 5, "spent")
			h.run:step(0.1)
			expect(h.energy[player] == 5, "no regeneration right after it")
			humanoid.Health = 0
			expect(not h.movement.spend(player, 1), "dead")
		end,
	},
	{
		name = "MovementBehaviour: a stagger refuses attacks and publishes the lock; block and dodge stay, a new life is free",
		run = function(s)
			local h = harness(s)
			local rules = s.load("src/shared/Eldoria/BlockRules.luau")
			h.blockProvider.set(rules, table.clone(rules.DEFAULTS), function(): boolean
				return true
			end)
			local player, _, character = h.join("A")
			local function lock(): any
				return character:GetAttribute("EldoriaActionLockUntil")
			end
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge }) do
				h.movement.stagger(player, bad)
			end
			h.movement.stagger(s.fakes.newPlayer("Nobody"), 1)
			expect(h.movement.canAttack(player) and lock() == nil, "nothing happened")
			h.movement.stagger(player, 0.5)
			local untilTime = h.world.workspace:GetServerTimeNow() + 0.5
			expect(not h.movement.canAttack(player) and near(lock(), untilTime), "locked")
			h.clock:advance(0.2)
			h.movement.stagger(player, 0.1)
			expect(near(lock(), untilTime), "a shorter one does not end it")
			h.clock:advance(0.2)
			expect(not h.movement.canAttack(player), "still")
			h.send("BlockIntent", player, true)
			expect(character:GetAttribute("EldoriaBlocking") == true, "may block")
			h.send("BlockIntent", player, false)
			h.send("DodgeIntent", player)
			expect(character:GetAttribute("EldoriaDodgeSeq") == 1, "may dodge")
			h.clock:advance(5)
			expect(h.movement.canAttack(player), "over")
			h.movement.stagger(player, 0.5)
			h.respawn(player)
			expect(h.movement.canAttack(player), "a new life")
		end,
	},
	{
		name = "MovementBehaviour: the block listener hears a tap, a press without a shield and the raise of a held request",
		run = function(s)
			local h = harness(s)
			local rules = s.load("src/shared/Eldoria/BlockRules.luau")
			local shield = true
			h.blockProvider.set(rules, table.clone(rules.DEFAULTS), function(): boolean
				return shield
			end)
			local heard: { any } = {}
			h.movement.setBlockListener(function(player: any)
				table.insert(heard, player)
			end)
			local player, _, character = h.join("A")
			local function take(): number
				local n = #heard
				for _, who in ipairs(heard) do
					expect(who == player, "the own player")
				end
				table.clear(heard)
				return n
			end
			for _, bad in ipairs({ 1, "true", {} } :: { any }) do
				h.send("BlockIntent", player, bad)
			end
			h.send("BlockIntent", player, false)
			expect(take() == 0, "malformed and false are silent")
			h.send("BlockIntent", player, true)
			h.send("BlockIntent", player, false)
			expect(take() >= 1, "tap")
			h.tick(5)
			expect(take() == 0, "nothing after the tap")
			shield = false
			h.send("BlockIntent", player, true)
			expect(
				take() == 1 and character:GetAttribute("EldoriaBlocking") ~= true,
				"no shield, still heard"
			)
			h.send("BlockIntent", player, false)
			-- Held below the Energy to raise: the press is heard, and later the raise itself from the Heartbeat.
			shield = true
			h.tick(5)
			h.energy[player] = 5
			h.send("BlockIntent", player, true)
			expect(take() == 1, "the press")
			h.tick(5)
			expect(take() == 0 and character:GetAttribute("EldoriaBlocking") ~= true, "waiting")
			h.energy[player] = 100
			h.tick(5)
			expect(
				character:GetAttribute("EldoriaBlocking") == true and take() == 1,
				"raised by the tick, once"
			)
			h.movement.setBlockListener(nil)
			h.send("BlockIntent", player, false)
			h.send("BlockIntent", player, true)
			expect(take() == 0, "removed")
			expect(not pcall(h.movement.setBlockListener, 1), "function or nil only")
		end,
	},
	{
		name = "MovementBehaviour: StanceIntent boolean-only and absolute; attribute EldoriaSneaking follows",
		run = function(s)
			local h = harness(s)
			local player, _, character = h.join("A")
			local bads: { any } = { "true", 1, {} }
			for _, bad in ipairs(bads) do
				h.send("StanceIntent", player, bad)
			end
			h.send("StanceIntent", player)
			expect(h.movement.isSneaking(player) == false, "non-boolean ignored")
			expect(character:GetAttribute("EldoriaSneaking") == false, "spawn publishes false")
			h.send("StanceIntent", player, true)
			expect(
				h.movement.isSneaking(player) and character:GetAttribute("EldoriaSneaking") == true,
				"sneak"
			)
			local writes = character.attributeWrites
			h.send("StanceIntent", player, true) -- absolute: repeat is a no-op, not a toggle
			expect(h.movement.isSneaking(player) and character.attributeWrites == writes, "no toggle")
			h.send("StanceIntent", player, false)
			expect(
				not h.movement.isSneaking(player) and character:GetAttribute("EldoriaSneaking") == false,
				"stand"
			)
		end,
	},
	{
		name = "MovementBehaviour: entering sneak refused when LoadGate refuses, dead or not spawned; standing up always accepted",
		run = function(s)
			local h = harness(s)
			local F = s.fakes
			local player, humanoid, character = h.join("A")
			h.loadGate.set(nil)
			h.send("StanceIntent", player, true)
			expect(not h.movement.isSneaking(player), "LoadGate closed refuses")
			h.loadGate.set(function(): boolean
				return true
			end)
			h.send("StanceIntent", player, true)
			expect(h.movement.isSneaking(player), "accepted once loaded")
			h.loadGate.set(nil)
			humanoid:kill()
			h.send("StanceIntent", player, false)
			expect(not h.movement.isSneaking(player), "standing up accepted while dead and gate closed")
			expect(character:GetAttribute("EldoriaSneaking") == false, "attribute follows")
			h.loadGate.set(function(): boolean
				return true
			end)
			h.send("StanceIntent", player, true)
			expect(not h.movement.isSneaking(player), "dead refuses")
			local fresh = F.newPlayer("NoCharacter")
			h.players:join(fresh)
			h.send("StanceIntent", fresh, true)
			expect(not h.movement.isSneaking(fresh), "not spawned refuses")
			local stranger = F.newPlayer("Stranger") -- never joined: no state
			h.send("StanceIntent", stranger, true)
			expect(not h.movement.isSneaking(stranger), "unknown player ignored")
		end,
	},
	{
		name = "MovementBehaviour: respawn resets stance and dodge state on the new character",
		run = function(s)
			local h = harness(s)
			local player = h.join("A")
			h.send("StanceIntent", player, true)
			h.send("DodgeIntent", player)
			expect(h.movement.isSneaking(player) and h.movement.isDodging(player), "precondition")
			local _, character = h.respawn(player)
			expect(not h.movement.isSneaking(player), "stance reset")
			expect(character:GetAttribute("EldoriaSneaking") == false, "new character attribute false")
			expect(not h.movement.isDodging(player), "i-frames cleared")
			h.send("DodgeIntent", player) -- cooldown cleared: immediately allowed again
			expect(h.movement.isDodging(player), "dodge allowed right after respawn")
			expect(character:GetAttribute("EldoriaDodgeSeq") == 2, "sequence continues across lives")
		end,
	},
	{
		name = "MovementBehaviour: accepted dodge spends Energy once, publishes 3 attributes in one call, i-frames end",
		run = function(s)
			local h = harness(s)
			local player, _, character = h.join("A")
			local cfg = h.rules.DEFAULTS
			h.send("DodgeIntent", player, "payload", { x = 99 }, 12) -- payload ignored
			local spends = h.energyAdjustments(player)
			expect(#spends == 1 and spends[1] == -cfg.energyCost, "exactly one Energy spend of the cost")
			expect(near(h.energy[player], 100 - cfg.energyCost), "Energy 75")
			expect(character:GetAttribute("EldoriaDodgeSeq") == 1, "seq 1")
			expect(near(character:GetAttribute("EldoriaDodgeDuration"), cfg.dashDuration), "duration")
			local untilValue = character:GetAttribute("EldoriaDodgeUntil")
			expect(
				near(untilValue, h.world.workspace:GetServerTimeNow() + cfg.dashDuration),
				"until = server now + dash"
			)
			expect(h.movement.isDodging(player), "i-frames active")
			h.clock:advance(cfg.iframeSeconds - 0.01)
			expect(h.movement.isDodging(player), "still inside i-frames")
			h.clock:advance(0.02)
			expect(not h.movement.isDodging(player), "i-frames over")
		end,
	},
	{
		name = "MovementBehaviour: dodge resets the regen delay (lastEnergyUseTime)",
		run = function(s)
			local h = harness(s)
			local player = h.join("A", 60)
			h.tick(10) -- 1 s idle: regen running
			expect(h.energy[player] > 60, "regen before dodge")
			h.send("DodgeIntent", player)
			local after = h.energy[player]
			h.tick(14)
			expect(near(h.energy[player], after), "no regen within 1 s after the 0.45 s roll")
			h.tick(1)
			expect(h.energy[player] > after, "regen resumes after the delay")
		end,
	},
	{
		name = "MovementBehaviour: roll and recovery refuse attacks, halve the speed, stop sprinting and publish the lock",
		run = function(s)
			local h = harness(s)
			local player, humanoid, character = h.join("A")
			humanoid:setMoving(true)
			h.send("SprintIntent", player, true)
			expect(h.movement.canAttack(player), "free before the dodge")
			h.send("DodgeIntent", player)
			expect(
				near(
					character:GetAttribute("EldoriaActionLockUntil"),
					h.world.workspace:GetServerTimeNow() + 0.85
				),
				"lock end in server time"
			)
			expect(not h.movement.canAttack(player), "no attack while rolling")
			local spent = h.energy[player]
			h.tick(5)
			expect(not h.movement.isDodging(player), "vulnerable while getting up")
			expect(not h.movement.canAttack(player), "no attack while recovering")
			expect(near(humanoid.WalkSpeed, 8), "half walk speed, got " .. tostring(humanoid.WalkSpeed))
			expect(near(h.energy[player], spent), "no sprint drain")
			h.tick(4) -- 0.9 s
			expect(h.movement.canAttack(player), "attack allowed again")
			expect(near(humanoid.WalkSpeed, 24), "sprinting again")
			h.send("DodgeIntent", player)
			expect(character:GetAttribute("EldoriaDodgeSeq") == 1, "next roll only after the cooldown")
			h.speed.set(function(): (any, any)
				return 0.5, false
			end)
			h.clock:advance(1)
			h.send("DodgeIntent", player)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16 * 0.35), "sneaking and recovering stops at the floor")
			h.speed.set(function(): (any, any)
				return 0.2, false
			end)
			h.tick()
			expect(near(humanoid.WalkSpeed, 3.2), "the floor never speeds a slower player up")
			expect(not h.movement.canAttack(s.fakes.newPlayer("Stranger")), "unknown player refused")
		end,
	},
	{
		name = "MovementBehaviour: dodge refused (no change) when dead, unspawned, LoadGate closed, no rules or low Energy",
		run = function(s)
			local F = s.fakes
			local function assertRefused(h: any, player: any, character: any?, label: string)
				expect(#h.energyAdjustments(player) == 0, label .. ": no Energy spent")
				expect(not h.movement.isDodging(player), label .. ": no i-frames")
				if character then
					expect(character:GetAttribute("EldoriaDodgeSeq") == nil, label .. ": no seq")
					expect(character:GetAttribute("EldoriaDodgeUntil") == nil, label .. ": no until")
				end
			end
			do
				local h = harness(s)
				local player, humanoid, character = h.join("A")
				humanoid:kill()
				h.send("DodgeIntent", player)
				assertRefused(h, player, character, "dead")
			end
			do
				local h = harness(s)
				local player, humanoid, character = h.join("A")
				humanoid.Parent = nil
				h.send("DodgeIntent", player)
				assertRefused(h, player, character, "unparented humanoid")
			end
			do
				local h = harness(s)
				local player = F.newPlayer("A")
				h.energy[player] = 100
				h.players:join(player)
				h.send("DodgeIntent", player)
				assertRefused(h, player, nil, "not spawned")
			end
			do
				local h = harness(s)
				local player, _, character = h.join("A")
				h.loadGate.set(function(): any
					return "yes" -- not exactly true
				end)
				h.send("DodgeIntent", player)
				assertRefused(h, player, character, "LoadGate refuses")
			end
			do
				local h = harness(s)
				local player, _, character = h.join("A")
				h.provider.set(nil)
				h.send("DodgeIntent", player)
				assertRefused(h, player, character, "no DodgeProvider rules")
			end
			do
				local h = harness(s)
				local player, _, character = h.join("A", 24)
				h.send("DodgeIntent", player)
				assertRefused(h, player, character, "Energy below cost")
				h.energy[player] = 25 -- a refusal started no cooldown
				h.send("DodgeIntent", player)
				expect(
					h.movement.isDodging(player) and near(h.energy[player], 0),
					"accepted at exactly the cost"
				)
			end
		end,
	},
	{
		name = "MovementBehaviour: dodge spam inside the cooldown accepts exactly one; next after cooldown",
		run = function(s)
			local h = harness(s)
			local player, _, character = h.join("A")
			for _ = 1, 10 do
				h.send("DodgeIntent", player)
			end
			expect(
				#h.energyAdjustments(player) == 1 and character:GetAttribute("EldoriaDodgeSeq") == 1,
				"one accepted"
			)
			h.clock:advance(h.rules.DEFAULTS.cooldown - 0.01)
			h.send("DodgeIntent", player)
			expect(character:GetAttribute("EldoriaDodgeSeq") == 1, "still cooling down")
			h.clock:advance(0.02)
			h.send("DodgeIntent", player)
			expect(
				character:GetAttribute("EldoriaDodgeSeq") == 2 and near(h.energy[player], 50),
				"second accepted"
			)
		end,
	},
	{
		name = "MovementBehaviour: PlayerRemoving clears dodge state, disconnects and ignores later intents",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A")
			h.send("DodgeIntent", player)
			expect(h.movement.isDodging(player), "precondition")
			expect(humanoid.Jumping:connectionCount() == 1, "jump listener connected")
			h.players:leave(player)
			expect(not h.movement.isDodging(player), "dodge cleared on leave")
			expect(humanoid.Jumping:connectionCount() == 0, "humanoid listeners disconnected")
			h.send("DodgeIntent", player)
			h.send("SprintIntent", player, true)
			h.send("StanceIntent", player, true)
			h.tick()
			expect(#h.energyAdjustments(player) == 1, "no effect after leaving")
			expect(not h.movement.isSneaking(player), "no stance after leaving")
		end,
	},
	{
		name = "MovementBehaviour: one jump (three Humanoid signals) costs JumpCost once; respawn replaces listeners",
		run = function(s)
			local h = harness(s)
			local F = s.fakes
			local player, humanoid = h.join("A")
			humanoid.Jump = true
			humanoid:GetPropertyChangedSignal("Jump"):Fire()
			humanoid.Jumping:Fire(true)
			humanoid.StateChanged:Fire(F.Enum.HumanoidStateType.Running, F.Enum.HumanoidStateType.Jumping)
			local spends = h.energyAdjustments(player)
			expect(#spends == 1 and spends[1] == -10, "throttled to one JumpCost")
			local newHumanoid = h.respawn(player)
			expect(humanoid.Jumping:connectionCount() == 0, "old humanoid listeners disconnected")
			expect(newHumanoid.Jumping:connectionCount() == 1, "new humanoid listener")
		end,
	},
	{
		name = "MovementBehaviour: SpeedModifier fails open in the tick (throwing provider = 1, sprint allowed); mult clamped",
		run = function(s)
			local h = harness(s)
			local player, humanoid = h.join("A")
			humanoid:setMoving(true)
			h.speed.set(function(): (any, any)
				error("provider bug")
			end)
			h.send("SprintIntent", player, true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 24), "throwing provider -> (1, true): sprint")
			h.send("SprintIntent", player, false)
			h.speed.set(function(): (any, any)
				return 0.01, true
			end)
			h.tick()
			expect(
				near(humanoid.WalkSpeed, 1.6),
				"mult clamped up to 0.1, got " .. tostring(humanoid.WalkSpeed)
			)
			h.speed.set(function(): (any, any)
				return 3, true
			end)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16), "mult clamped down to 1")
			h.speed.set(function(): (any, any)
				return 0 / 0, "no"
			end)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16), "NaN / bad flag -> neutral")
		end,
	},
	{
		name = "MovementBehaviour: Eldoria MOVEMENT_CONFIG override (exhaustion keeps walk speed 16)",
		run = function(s)
			local h = harness(s, {
				Energy = {
					Max = 100,
					SprintDrainPerSecond = 16,
					JumpCost = 0,
					RegenPerSecond = 14,
					WalkRegenPerSecond = 6,
					RegenDelaySeconds = 0.75,
					MinToJump = 0,
				},
				Movement = { WalkSpeed = 16, SprintSpeed = 24, ExhaustedSpeed = 16, JumpPower = 50 },
			})
			local player, humanoid = h.join("A", 0)
			humanoid:setMoving(true)
			h.send("SprintIntent", player, true)
			h.tick()
			expect(near(humanoid.WalkSpeed, 16), "exhausted = walk speed")
			expect(near(humanoid.JumpPower, 50), "MinToJump 0 keeps jumping at 0 Energy")
		end,
	},
}

return cases
