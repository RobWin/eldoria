--!nonstrict
--[[
	Movement — server-side sprinting, jumping and energy. SERVER-ONLY.

	Ported from The Counter Earth's PlayerStateService. The client sends sprint intent over the
	`SprintIntent` RemoteEvent; the server is authoritative:
	  • While sprinting AND moving AND energy > 0 → drain energy, set WalkSpeed = SprintSpeed.
	  • At 0 energy → forced to ExhaustedSpeed (can't sprint until it recovers).
	  • Idle for RegenDelaySeconds after the last exertion → energy regenerates.
	  • Jumps cost energy and are gated below MinToJump (JumpPower drops to 0).
	Energy is the engine's "Energy" stat (a Player Attribute) written through the stat-effects
	layer (Stats.adjust), so it replicates to the HUD with no extra RemoteEvents.

	Tuning lives in MovementConfig ("Movement" Config section). Started by SurvivorCore.start().

	Eldoria change (Movement 2a): a second boolean remote `StanceIntent` carries the ABSOLUTE sneak
	stance (true = sneaking, no toggle). Entering sneak is refused while dead or before the profile
	is loaded (LoadGate); standing up is always accepted. The stance is kept in the per-player state,
	reset on every spawn and published as the CHARACTER attribute EldoriaSneaking (read-only for
	clients). Each tick asks SpeedModifier.get (one provider slot, installed by the Port) for a speed
	factor and whether sprinting is allowed; the factor multiplies the base speed in addition to
	EldoriaSpeedMult, and shouldSprint also requires sprintAllowed. Movement stays the only WalkSpeed
	writer. Runtime behaviour is UNVERIFIED in Studio.

	Eldoria change (Movement 2b): a third remote `DodgeIntent` carries NO payload (any payload is
	ignored; the client keeps the dash direction itself). The rules come from the require-free
	DodgeProvider slot (the Port installs Eldoria DodgeRules). A dodge is accepted only with a player
	state, a live parented Humanoid, LoadGate.allows(player) and DodgeRules.canDodge (cooldown, current
	Energy). On accept the Energy cost is spent EXACTLY ONCE through SurvivalStats.adjust (same path as
	the sprint drain and jump cost), lastEnergyUseTime is reset (regen waits as after any exertion),
	the i-frames/cooldown start, and the CHARACTER attributes EldoriaDodgeSeq (+1 per accepted dodge)
	EldoriaDodgeUntil (server time + dashDuration) and EldoriaDodgeDuration (dashDuration, so the client
	dash length does not depend on replication latency) are published. Dodge state is cleared on every
	spawn and on PlayerRemoving. Movement.isDodging(player) reports active i-frames. The dash itself is
	client-owned physics and is NOT verified here. Runtime behaviour is UNVERIFIED in Studio.

	Eldoria change (Combat 3): no permanent dodging. During the roll and the recovery after it
	(DodgeRules.isBusy) Movement.canAttack(player) is false (the Port installs it as the vendor Combat
	swing gate), the walk speed is scaled by busySpeedMult and sprinting is refused; Energy does not
	regenerate before DodgeRules.mayRegen. The CHARACTER attribute EldoriaActionLockUntil holds the
	server time (GetServerTimeNow) until which attacks are refused, for the client's own gate.

	Eldoria change (Combat 3, shield block): the remote `BlockIntent` carries the ABSOLUTE boolean "block button
	held". The rules and the worn-shield question come from the require-free BlockProvider slot (nothing
	installed = no block). The request is only a flag; updateBlock (on the intent and on every tick) raises
	the shield when the player is alive, loaded (LoadGate) and wears a shield, and lowers it as soon as one of
	these ends (the request is dropped then). A roll, its recovery and a guard break only postpone a held
	request, and so does Energy below BlockRules minRaiseEnergy (it gates only the raise: a shield that is up
	stays up); raise attempts are rate limited. The shield state is published as the CHARACTER attribute
	EldoriaBlocking. While it is up: no attack, no sprint, slower walking, no Energy regeneration.
	Movement.tryBlock (called by the Port's IncomingDamage hook) checks everything again per hit, spends the
	Energy and starts the guard break. The victim's facing is client-owned like all character physics.

	Eldoria change (directional melee prototype, docs/DIRECTIONAL-MELEE.md): when the Port installed
	BlockProvider.setDirectional, a player without a shield can guard with a worn one-handed sword. The same request and
	rate limit apply; blocking has no direction. A sword guard lets half of a melee hit from the front through, a shield
	stops all of it. A guard belongs to one worn piece: any other piece lowers it. The sword guard publishes the CHARACTER
	attribute EldoriaGuardDir instead of EldoriaBlocking; a shield also publishes EldoriaBlockDir. Both hold the side the
	POSE shows (State.guardShown) while the guard is up, else nil. Nothing installed = shield block only.
	Fighting costs no Energy then (fightsForFree): the Port installs block and dodge rules without a cost, and neither a
	block nor a roll counts as an exertion or holds the regeneration back.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "SurvivorCore.Movement is server-only — require it via SurvivorCore.start()")

local MovementConfig = require(script.Parent.Parent.shared.MovementConfig)
local Remotes = require(script.Parent.Parent.shared.Remotes)
local SurvivalStats = require(script.Parent.SurvivalStats)
local LoadGate = require(script.Parent.LoadGate)
local SpeedModifier = require(script.Parent.SpeedModifier)
local DodgeProvider = require(script.Parent.DodgeProvider)
local BlockProvider = require(script.Parent.BlockProvider)

local Movement = {}

local TICK_INTERVAL = 0.1 -- 10 Hz: energy + walk-speed updates (jumps are event-driven)
local JUMP_DRAIN_THROTTLE = 0.15 -- seconds; jumps fire several Humanoid signals at once
local MOVING_MAGNITUDE = 0.05
local SNEAK_ATTRIBUTE = "EldoriaSneaking" -- character attribute: the authoritative stance
local DODGE_SEQ_ATTRIBUTE = "EldoriaDodgeSeq" -- character attribute: +1 per accepted dodge
local DODGE_UNTIL_ATTRIBUTE = "EldoriaDodgeUntil" -- character attribute: server time the dash ends
local BLOCK_SEQ_ATTRIBUTE = "EldoriaBlockSeq" -- character attribute: +1 per blocked hit (feedback only)
local GUARD_BREAK_SEQ_ATTRIBUTE = "EldoriaGuardBreakSeq" -- character attribute: +1 per guard break (feedback only)
local DODGE_DURATION_ATTRIBUTE = "EldoriaDodgeDuration" -- character attribute: configured dash length (s)

local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil" -- character attribute: server time attacks are refused until
local BLOCKING_ATTRIBUTE = "EldoriaBlocking" -- character attribute: the shield is up
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir" -- character attribute: side a raised sword guard shows, else nil
local BLOCK_DIRECTION_ATTRIBUTE = "EldoriaBlockDir" -- character attribute: side a raised shield shows, display only
local ACTION_SPEED_FLOOR = 0.35 -- roll recovery and blocking never slow below this factor (MovementModifiers floorMult)

local started = false

type State = {
	humanoid: Humanoid?,
	character: Model?,
	sprintRequested: boolean,
	sneakRequested: boolean,
	dodge: any?, -- DodgeRules state of the current life; nil = never dodged since spawn
	dodgeSeq: number,
	blockSeq: number, -- like dodgeSeq: kept across respawns
	guardBreakSeq: number,
	blockRequested: boolean, -- the client holds the block button
	blockHeld: boolean, -- the last BlockIntent; unlike blockRequested it is not dropped with the guard
	block: any?, -- BlockRules state of the current life
	guard: any?, -- DirectionalMeleeRules guard state of the current life (prototype only)
	guardShown: string?, -- prototype only: the side the pose of the raised guard shows. DISPLAY ONLY, no rule may read it
	guardKind: string?, -- "shield" or "sword" while a guard is up
	guardKey: string?, -- the worn piece it was raised with (BlockProvider.guard)
	staggerUntil: number, -- os.clock time; no attack before it (Movement.stagger)
	lastEnergyUseTime: number,
	lastJumpDrainTime: number,
	currentWalkSpeed: number,
	jumpEnabled: boolean,
	connections: { RBXScriptConnection },
}

local states: { [Player]: State } = {}
local dodgeListener: ((player: Player) -> ())? = nil
local blockListener: ((player: Player) -> ())? = nil

local function cfg(): any
	return MovementConfig.get()
end

local function energyOf(player: Player): number
	return SurvivalStats.getValue(player, "Energy") or 0
end

-- Energy refuses to regenerate while a survival need is at its dangerous extreme: starving
-- (Hunger maxed), dehydrated (Thirst maxed) or fully fatigued (Fatigue maxed) — this overrides
-- the normal post-exertion regen, so a depleted player stays depleted until they recover.
local function regenBlocked(player: Player): boolean
	local function atMax(name: string): boolean
		local def = SurvivalStats.getDefinition(name)
		local value = SurvivalStats.getValue(player, name)
		return def ~= nil and value ~= nil and value >= def.max
	end
	return atMax("Hunger") or atMax("Thirst") or atMax("Fatigue")
end

-- Eldoria change (migration plan, Layer 6): the speed the Humanoid should have = base speed * the per-player
-- race factor attribute (missing or non-numeric = 1). Every WalkSpeed decision compares against it.
local function desiredWalkSpeed(humanoid: Humanoid, speed: number): number
	return speed * (tonumber(humanoid:GetAttribute("EldoriaSpeedMult")) or 1)
end

-- Eldoria change (race locomotion PR1): the JumpPower the Humanoid should have = base JumpPower * the
-- per-player race jump factor attribute. Missing, non-numeric, NaN, infinite or non-positive = 1; the factor
-- is clamped to 0.5..1.2 (base 50 * 1.2 = 60 = the validated JumpPower ceiling). Used by BOTH the spawn
-- write and setJumpEnabled; the jump gate (0 below MinToJump) is applied by the caller.
local function desiredJumpPower(humanoid: Humanoid, jumpPower: number): number
	local raw = humanoid:GetAttribute("EldoriaJumpMult")
	local factor = if type(raw) == "number" then raw else 1
	if factor ~= factor or factor <= 0 or factor == math.huge then
		factor = 1
	end
	return jumpPower * math.clamp(factor, 0.5, 1.2)
end

local function setWalkSpeed(state: State, speed: number)
	local humanoid = state.humanoid
	if not humanoid then
		return
	end
	local desired = desiredWalkSpeed(humanoid, speed)
	if state.currentWalkSpeed ~= desired or not (math.abs(humanoid.WalkSpeed - desired) <= 1e-3) then
		state.currentWalkSpeed = desired
		humanoid.WalkSpeed = desired
	end
end

-- Directional prototype: a block, a roll or a combo costs no Energy and never holds its regeneration back.
local function fightsForFree(): boolean
	return BlockProvider.directionalRules() ~= nil
end

-- The only stance writer: per-player state plus the character attribute clients read.
local function setSneaking(state: State, sneaking: boolean)
	state.sneakRequested = sneaking
	local character = state.character
	if character and character:GetAttribute(SNEAK_ATTRIBUTE) ~= sneaking then
		character:SetAttribute(SNEAK_ATTRIBUTE, sneaking)
	end
end

-- The only EldoriaGuardDir writer.
local function publishGuardDirection(state: State, direction: string?)
	local character = state.character
	if character and character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= direction then
		character:SetAttribute(GUARD_DIRECTION_ATTRIBUTE, direction)
	end
end

-- The only EldoriaBlockDir writer.
local function publishBlockDirection(state: State, direction: string?)
	local character = state.character
	if character and character:GetAttribute(BLOCK_DIRECTION_ATTRIBUTE) ~= direction then
		character:SetAttribute(BLOCK_DIRECTION_ATTRIBUTE, direction)
	end
end

-- The only EldoriaBlocking writer.
local function publishBlocking(state: State, blocking: boolean)
	local character = state.character
	if character and character:GetAttribute(BLOCKING_ATTRIBUTE) ~= blocking then
		character:SetAttribute(BLOCKING_ATTRIBUTE, blocking)
	end
end

local function setJumpEnabled(state: State, enabled: boolean, jumpPower: number)
	local humanoid = state.humanoid
	if not humanoid then
		return
	end
	local desired = if enabled then desiredJumpPower(humanoid, jumpPower) else 0
	if state.jumpEnabled ~= enabled or not (math.abs(humanoid.JumpPower - desired) <= 1e-3) then
		state.jumpEnabled = enabled
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, enabled)
		humanoid.UseJumpPower = true
		humanoid.JumpPower = desired
		if not enabled and humanoid.Jump then
			humanoid.Jump = false
		end
	end
end

-- A jump fires Humanoid.Jump + Jumping + StateChanged at once, so throttle the energy cost.
local function drainJumpEnergy(player: Player, state: State)
	local c = cfg()
	local now = os.clock()
	if now - state.lastJumpDrainTime < JUMP_DRAIN_THROTTLE then
		return
	end
	state.lastJumpDrainTime = now
	if energyOf(player) < c.Energy.MinToJump then
		setJumpEnabled(state, false, c.Movement.JumpPower)
		local humanoid = state.humanoid
		if humanoid and humanoid.Jump then
			humanoid.Jump = false
		end
		return
	end
	SurvivalStats.adjust(player, "Energy", -c.Energy.JumpCost)
	state.lastEnergyUseTime = now
end

local function setupCharacter(player: Player, character: Model)
	local state = states[player]
	if not state then
		return
	end
	-- Every spawn starts standing. sprintRequested is kept: it mirrors a held key the client only
	-- re-sends on change, and the tick still requires moving + Energy + sprintAllowed.
	state.humanoid = nil
	state.character = character
	setSneaking(state, false)
	state.dodge = nil -- every spawn starts without dodge cooldown or i-frames
	state.blockRequested = false -- the client has to press again
	state.blockHeld = false
	state.block = nil
	state.guard, state.guardShown, state.guardKind, state.guardKey = nil, nil, nil, nil
	state.staggerUntil = 0
	publishBlocking(state, false)
	publishGuardDirection(state, nil)
	publishBlockDirection(state, nil)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end

	for _, conn in state.connections do
		conn:Disconnect()
	end
	table.clear(state.connections)

	local c = cfg()
	state.humanoid = humanoid
	state.currentWalkSpeed = desiredWalkSpeed(humanoid, c.Movement.WalkSpeed)
	state.jumpEnabled = true
	state.lastEnergyUseTime = os.clock()
	state.lastJumpDrainTime = 0

	humanoid.UseJumpPower = true
	humanoid.WalkSpeed = state.currentWalkSpeed
	humanoid.JumpPower = desiredJumpPower(humanoid, c.Movement.JumpPower)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)

	table.insert(
		state.connections,
		humanoid:GetPropertyChangedSignal("Jump"):Connect(function()
			if humanoid.Jump then
				drainJumpEnergy(player, state)
			end
		end)
	)
	table.insert(
		state.connections,
		humanoid.Jumping:Connect(function(isJumping)
			if isJumping then
				drainJumpEnergy(player, state)
			end
		end)
	)
	table.insert(
		state.connections,
		humanoid.StateChanged:Connect(function(_, newState)
			if newState == Enum.HumanoidStateType.Jumping then
				drainJumpEnergy(player, state)
			end
		end)
	)
end

local function addPlayer(player: Player)
	states[player] = {
		humanoid = nil,
		character = nil,
		sprintRequested = false,
		sneakRequested = false,
		dodge = nil,
		dodgeSeq = 0,
		blockSeq = 0,
		guardBreakSeq = 0,
		blockRequested = false,
		blockHeld = false,
		block = nil,
		guard = nil,
		guardShown = nil,
		guardKind = nil,
		guardKey = nil,
		staggerUntil = 0,
		lastEnergyUseTime = os.clock(),
		lastJumpDrainTime = 0,
		currentWalkSpeed = cfg().Movement.WalkSpeed,
		jumpEnabled = true,
		connections = {},
	}
	player.CharacterAdded:Connect(function(character)
		setupCharacter(player, character)
	end)
	if player.Character then
		setupCharacter(player, player.Character)
	end
end

local function removePlayer(player: Player)
	local state = states[player]
	if state then
		for _, conn in state.connections do
			conn:Disconnect()
		end
		state.dodge = nil
	end
	states[player] = nil
end

-- Eldoria change (Movement 2a): the authoritative stance, for the Port's SpeedModifier provider.
function Movement.isSneaking(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.sneakRequested == true
end

-- Eldoria change (Movement 2b): i-frames active (for the Port's IncomingDamage hook).
function Movement.isDodging(player: Player): boolean
	local state = states[player]
	local rules = DodgeProvider.get()
	if state == nil or state.dodge == nil or rules == nil then
		return false
	end
	return rules.isInvulnerable(state.dodge, os.clock()) == true
end

local function isDodgeBusy(state: State, now: number): boolean
	local rules = DodgeProvider.get()
	return rules ~= nil and state.dodge ~= nil and rules.isBusy(state.dodge, now) == true
end

-- Publishes the end of an attack lock; an earlier end never shortens a running one.
local function publishActionLock(character: Model, seconds: number)
	local untilTime = workspace:GetServerTimeNow() + seconds
	local current = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
	if type(current) ~= "number" or current < untilTime then
		character:SetAttribute(ACTION_LOCK_ATTRIBUTE, untilTime)
	end
end

-- Eldoria change (directional melee prototype): a strong hit staggers the player: no attack for `seconds`. Blocking and
-- dodging stay allowed. Whether it staggers at all is the Port's decision; a shorter stagger never ends a longer one.
function Movement.stagger(player: Player, seconds: number)
	local state = states[player]
	local character = state and state.character
	if state == nil or not character or not (seconds > 0 and seconds < math.huge) then
		return
	end
	state.staggerUntil = math.max(state.staggerUntil, os.clock() + seconds)
	publishActionLock(character, seconds)
end

local function isBlocking(state: State): boolean
	local rules = BlockProvider.get()
	return rules ~= nil and rules.isRaised(state.block) == true
end

local function isGuardBroken(state: State, now: number): boolean
	local rules = BlockProvider.get()
	return rules ~= nil and rules.isBroken(state.block, now) == true
end

local function lowerBlock(state: State)
	local rules = BlockProvider.get()
	if rules ~= nil and state.block ~= nil then
		rules.lower(state.block)
	end
	local directional = BlockProvider.directionalRules()
	if directional ~= nil and state.guard ~= nil then
		directional.lower(state.guard)
	end
	state.guardShown, state.guardKind, state.guardKey = nil, nil, nil
	publishBlocking(state, false)
	publishGuardDirection(state, nil)
	publishBlockDirection(state, nil)
end

-- Publishes the side the raised guard shows; nil without the prototype.
local function publishDirection(state: State)
	if state.guardKind == "sword" then
		publishGuardDirection(state, state.guardShown)
	elseif state.guardKind == "shield" then
		publishBlockDirection(state, state.guardShown)
	end
end

-- What an alive, loaded player can block with now: "shield" or "sword" (prototype only) and the key of the worn piece;
-- nil = nothing. Checked to raise, on every tick while raised and on every hit.
local function usableGuard(player: Player, state: State): (string?, string?)
	local humanoid = state.humanoid
	if humanoid == nil or humanoid.Parent == nil or humanoid.Health <= 0 or not LoadGate.allows(player) then
		return nil, nil
	end
	return BlockProvider.guard(player)
end

-- Brings the guard in line with the request (see the header).
local function updateBlock(player: Player, state: State, now: number)
	if not state.blockRequested then
		if isBlocking(state) then
			lowerBlock(state)
		end
		return
	end
	local rules, blockCfg = BlockProvider.get()
	if rules == nil then
		state.blockRequested = false
		return
	end
	if isBlocking(state) then
		local kind, key = usableGuard(player, state)
		if kind ~= nil and key == state.guardKey then
			publishDirection(state)
			return
		end
		lowerBlock(state)
		if kind == nil then
			state.blockRequested = false
			return
		end
		-- Another piece took over: it has to be raised like a new guard.
	end
	if isDodgeBusy(state, now) or isGuardBroken(state, now) then
		return -- the held request waits
	end
	state.block = state.block or rules.newState()
	if not rules.takeAttempt(state.block, now, blockCfg) then
		return -- rate limited: the next tick tries again
	end
	local kind, key = usableGuard(player, state)
	if kind == nil then
		state.blockRequested = false
		lowerBlock(state)
	elseif energyOf(player) >= blockCfg.minRaiseEnergy then -- else the held request waits
		rules.raise(state.block, now, blockCfg)
		state.guardKind, state.guardKey = kind, key
		local directional = BlockProvider.directionalRules()
		if directional ~= nil then
			state.guard = state.guard or directional.newState()
			directional.raise(state.guard, now)
			state.guardShown = directional.mirror(BlockProvider.attackDirection(player)) or directional.FRONT
		end
		publishDirection(state)
		if kind == "shield" then
			publishBlocking(state, true)
		end
		if blockListener then
			blockListener(player)
		end
	end
end

-- Eldoria change (Combat 3): may this player start an attack now? Unknown player = no.
function Movement.canAttack(player: Player): boolean
	local state = states[player]
	local now = os.clock()
	return state ~= nil
		and not isDodgeBusy(state, now)
		and not isBlocking(state)
		and not isGuardBroken(state, now)
		and now >= state.staggerUntil
end

-- Eldoria change (directional melee prototype): may this player spend `amount` Energy now? Spends nothing.
function Movement.canSpend(player: Player, amount: number): boolean
	local state = states[player]
	local humanoid = state and state.humanoid
	return humanoid ~= nil
		and humanoid.Parent ~= nil
		and humanoid.Health > 0
		and amount >= 0
		and amount < math.huge
		and LoadGate.allows(player)
		and energyOf(player) >= amount
end

-- Eldoria change (directional melee prototype): spends `amount` Energy once, or nothing and false. Like every exertion it
-- delays the regeneration; an amount of 0 is none.
function Movement.spend(player: Player, amount: number): boolean
	if not Movement.canSpend(player, amount) then
		return false
	end
	if amount > 0 then
		SurvivalStats.adjust(player, "Energy", -amount)
		states[player].lastEnergyUseTime = os.clock()
	end
	return true
end

-- Eldoria change (air and swimming, issue #590): takes up to `amount` Energy and returns what is left, nil before the player is
-- known here. An amount above 0 is an exertion and delays the regeneration, also at 0 Energy: nobody recovers while swimming.
function Movement.drain(player: Player, amount: number): number?
	local state = states[player]
	if state == nil or not (amount >= 0 and amount < math.huge) then
		return nil
	end
	if amount > 0 then
		SurvivalStats.adjust(player, "Energy", -amount)
		state.lastEnergyUseTime = os.clock()
	end
	return energyOf(player)
end

-- Eldoria change (Combat 3): the kind of guard ("shield" or "sword") that stops this hit, else false. Spends the
-- Energy; a hit that uses it up is still blocked but breaks the guard. An unknown attacker position, a hit from outside the arc or a guard that is not up yet is not blocked and changes nothing. A sword guard (prototype)
-- stops only a share of a hit whose `source` (IncomingDamage: "melee", "mob", "bow", "throw") is melee; a shield ignores
-- it. `direction` never decides anything: with the prototype it only turns the pose of the guard. One blocked hit raises
-- exactly one of the character attributes EldoriaBlockSeq / EldoriaGuardBreakSeq (client feedback only). Second result:
-- true when this blocked hit broke the guard (nil when nothing was blocked). Third result: the share of the damage that
-- still comes through (0 = fully blocked), also for the hit that breaks the guard. Energy pays only for the stopped share.
function Movement.tryBlock(
	player: Player,
	raw: number,
	attackerPosition: any,
	direction: any,
	source: any
): (string | boolean, boolean?, number?)
	local state = states[player]
	local rules, blockCfg = BlockProvider.get()
	local now = os.clock()
	if state == nil or rules == nil or not isBlocking(state) then
		return false
	end
	local kind = state.guardKind
	local directional = BlockProvider.directionalRules()
	local up -- a sword has its own raise time
	if kind == "sword" then
		up = directional.protects(state.guard, now)
	else
		up = rules.protects(state.block, now)
	end
	if not up then
		return false
	end
	local character = state.character
	local usableKind, usableKey = usableGuard(player, state)
	if not character or usableKey ~= state.guardKey then
		if usableKind == nil then
			state.blockRequested = false
		end
		lowerBlock(state) -- another piece took over: the held request raises it anew
		return false
	end
	local through = 0
	if kind == "sword" then
		through = directional.guardThrough(source)
		if through >= 1 then
			return false
		end
	end
	local root: any = character:FindFirstChild("HumanoidRootPart")
	if not root or typeof(attackerPosition) ~= "Vector3" then
		return false
	end
	local look, from = root.CFrame.LookVector, root.Position
	if not rules.inArc(look.X, look.Z, attackerPosition.X - from.X, attackerPosition.Z - from.Z, blockCfg) then
		return false
	end
	local cost, broke = rules.absorb(state.block, now, energyOf(player), raw * (1 - through), blockCfg)
	if not fightsForFree() then
		SurvivalStats.adjust(player, "Energy", -cost)
		state.lastEnergyUseTime = now
	end
	if broke then
		publishActionLock(character, blockCfg.breakSeconds)
		lowerBlock(state)
		state.guardBreakSeq += 1
		character:SetAttribute(GUARD_BREAK_SEQ_ATTRIBUTE, state.guardBreakSeq)
	else
		if directional ~= nil then
			-- Before the counter: the clients react to that one. A hit without a direction leaves the pose alone.
			state.guardShown = directional.mirror(direction) or state.guardShown
			publishDirection(state)
		end
		state.blockSeq += 1
		character:SetAttribute(BLOCK_SEQ_ATTRIBUTE, state.blockSeq)
	end
	return kind or false, broke == true, through
end

-- Eldoria change: one optional listener, called after every ACCEPTED dodge (the Port ends an open bow draw).
function Movement.setDodgeListener(fn: ((player: Player) -> ())?)
	assert(fn == nil or type(fn) == "function", "Movement.setDodgeListener expects a function or nil")
	dodgeListener = fn
end

-- Eldoria change (directional melee prototype): one optional listener, called when the block button goes down (not for a
-- repeated BlockIntent(true)), with or without a guard, and again when the guard goes up (a held request may raise it
-- later, from the tick). One press may call it twice.
function Movement.setBlockListener(fn: ((player: Player) -> ())?)
	assert(fn == nil or type(fn) == "function", "Movement.setBlockListener expects a function or nil")
	blockListener = fn
end

-- Eldoria change (Movement 2b): one dodge intent. No payload is read; every refusal changes nothing.
local function onDodgeIntent(player: Player)
	local state = states[player]
	if not state then
		return
	end
	local humanoid = state.humanoid
	local character = state.character
	if not humanoid or humanoid.Parent == nil or humanoid.Health <= 0 or not character then
		return -- dead or not spawned: refuse
	end
	if not LoadGate.allows(player) then
		return -- profile not loaded: refuse
	end
	local rules, dodgeCfg = DodgeProvider.get()
	if rules == nil then
		return -- no rules installed: fail closed
	end
	local now = os.clock()
	local dodge = state.dodge or rules.newState()
	if not rules.canDodge(dodge, now, energyOf(player), dodgeCfg) then
		return -- cooldown or not enough Energy: refuse, no cooldown starts
	end
	state.dodge = dodge
	rules.start(dodge, now, dodgeCfg)
	if not fightsForFree() then
		SurvivalStats.adjust(player, "Energy", -dodgeCfg.energyCost)
		state.lastEnergyUseTime = now
	end
	lowerBlock(state) -- a dodge ends the block; a button still held raises it again after the recovery
	state.dodgeSeq += 1
	-- Duration and Until are set before Seq (same frame) so the client sees them at confirmation time.
	character:SetAttribute(DODGE_DURATION_ATTRIBUTE, dodgeCfg.dashDuration)
	character:SetAttribute(DODGE_UNTIL_ATTRIBUTE, workspace:GetServerTimeNow() + dodgeCfg.dashDuration)
	publishActionLock(character, rules.busySeconds(dodgeCfg))
	character:SetAttribute(DODGE_SEQ_ATTRIBUTE, state.dodgeSeq)
	if dodgeListener then
		dodgeListener(player)
	end
end

function Movement.start(_options: { [string]: any }?)
	assert(not started, "Movement.start() called twice")
	started = true

	local sprintRemote = Remotes.event("SprintIntent")
	sprintRemote.OnServerEvent:Connect(function(player, wantsToSprint)
		if typeof(wantsToSprint) ~= "boolean" then
			return -- ignore malformed client input
		end
		local state = states[player]
		if state then
			state.sprintRequested = wantsToSprint
		end
	end)

	-- Eldoria change (Movement 2a): absolute boolean stance, no toggle.
	local stanceRemote = Remotes.event("StanceIntent")
	stanceRemote.OnServerEvent:Connect(function(player, wantsToSneak)
		if typeof(wantsToSneak) ~= "boolean" then
			return -- ignore malformed client input
		end
		local state = states[player]
		if not state or state.sneakRequested == wantsToSneak then
			return
		end
		if wantsToSneak then
			local humanoid = state.humanoid
			if not humanoid or humanoid.Parent == nil or humanoid.Health <= 0 then
				return -- dead or not spawned: refuse
			end
			if not LoadGate.allows(player) then
				return -- profile not loaded: refuse
			end
		end
		setSneaking(state, wantsToSneak)
	end)

	-- Eldoria change (Movement 2b): payload-free dodge intent; any arguments are ignored.
	local dodgeRemote = Remotes.event("DodgeIntent")
	dodgeRemote.OnServerEvent:Connect(function(player)
		onDodgeIntent(player)
	end)

	-- Eldoria change (Combat 3): absolute boolean, no toggle. The flag alone has no effect; see updateBlock. Anything
	-- sent along is ignored.
	local blockRemote = Remotes.event("BlockIntent")
	blockRemote.OnServerEvent:Connect(function(player, wantsToBlock)
		if typeof(wantsToBlock) ~= "boolean" then
			return -- ignore malformed client input
		end
		local state = states[player]
		if not state then
			return
		end
		if wantsToBlock and not state.blockHeld and blockListener then
			blockListener(player)
		end
		state.blockHeld = wantsToBlock
		if state.blockRequested ~= wantsToBlock then
			state.blockRequested = wantsToBlock
			updateBlock(player, state, os.clock())
		end
	end)

	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(removePlayer)

	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < TICK_INTERVAL then
			return
		end
		local step = accumulator
		accumulator = 0
		local c = cfg()

		for player, state in states do
			updateBlock(player, state, os.clock()) -- also lowers the shield of a dead player
			local humanoid = state.humanoid
			if not humanoid or humanoid.Parent == nil or humanoid.Health <= 0 then
				continue
			end

			local moving = humanoid.MoveDirection.Magnitude > MOVING_MAGNITUDE
			local swimming = humanoid:GetState() == Enum.HumanoidStateType.Swimming
			local energy = energyOf(player)
			-- Eldoria change (Movement 2a): speed factor and sprint permission from the provider slot.
			local speedMult, sprintAllowed = SpeedModifier.get(player, humanoid, os.clock())
			-- Eldoria change (Combat 3): roll recovery and blocking slow down and refuse sprinting.
			local dodgeRules, dodgeCfg = DodgeProvider.get()
			local _, blockCfg = BlockProvider.get()
			local blocking = isBlocking(state)
			local actionMult = if isDodgeBusy(state, os.clock())
				then dodgeCfg.busySpeedMult
				elseif blocking then blockCfg.speedMult
				else nil
			if actionMult then
				speedMult = math.min(speedMult, math.max(speedMult * actionMult, ACTION_SPEED_FLOOR))
				sprintAllowed = false
			end
			local free = fightsForFree() -- neither block nor roll holds the regeneration back
			local mayRegen = free
				or (not blocking and (dodgeRules == nil or dodgeRules.mayRegen(state.dodge, os.clock())))
			-- Eldoria change (issue #590): no sprint while sinking without Energy (attribute set by EldoriaBreath); a held
			-- key would use up what comes back over the bed.
			local sinking = player.Character ~= nil and player.Character:GetAttribute("EldoriaSinking") == true
			if sinking then
				sprintAllowed = false
			end
			local shouldSprint = state.sprintRequested and sprintAllowed and moving and energy > 0

			if shouldSprint then
				SurvivalStats.adjust(player, "Energy", -c.Energy.SprintDrainPerSecond * step)
				state.lastEnergyUseTime = os.clock()
			elseif
				-- Eldoria change (issue #590): with the bed under the feet (attribute set by EldoriaBreath) a swimmer recovers.
				(not swimming or (player.Character and player.Character:GetAttribute("EldoriaWaterFooting") == true))
				and mayRegen
				-- Eldoria change: walking regenerates slowly, but not while sprint or block is requested
				-- (a guard-broken held shield therefore does not recover while walking either). Prototype: block never counts.
				and (not moving or ((sinking or not state.sprintRequested) and (free or not state.blockRequested)))
				and not regenBlocked(player)
				and os.clock() - state.lastEnergyUseTime >= c.Energy.RegenDelaySeconds
			then
				local rate = if moving then c.Energy.WalkRegenPerSecond else c.Energy.RegenPerSecond
				SurvivalStats.adjust(player, "Energy", rate * step)
			end

			-- Jump gate: no jump below MinToJump (drop JumpPower to 0).
			setJumpEnabled(state, energy >= c.Energy.MinToJump, c.Movement.JumpPower)

			-- Movement speed reflects energy state.
			if energy <= 0 then
				setWalkSpeed(state, c.Movement.ExhaustedSpeed * speedMult)
			elseif shouldSprint then
				setWalkSpeed(state, c.Movement.SprintSpeed * speedMult)
			else
				setWalkSpeed(state, c.Movement.WalkSpeed * speedMult)
			end
		end
	end)
end

return Movement
