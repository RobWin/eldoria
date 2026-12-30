--!nonstrict
--[[
	Combat — server. Server-authoritative melee + ranged (#12), reusing the v0.4.0 client-input →
	RemoteEvent → server-validated-hit pipeline (the same shape as Harvesting). The client only
	REQUESTS an attack; the server validates everything and decides the hit. NEVER trusts the client.

	A weapon is just an Item with a `toolType` (so the hotbar→Tool bridge equips it) plus flat
	`weapon*` fields: `weaponKind` ("melee" | "bow"), `weaponDamage`, `weaponRange`, `weaponCooldown`,
	and for bows `weaponDrawTime`, `weaponProjectileSpeed`, `weaponMaxRange`, `weaponAmmo`. Flat
	attributes so a weapon is fully no-code-authorable (the admin plugin's Weapons editor writes them).

	Targets are anything with a Humanoid: engine `Mobs` (damaged via `Mobs.damage`, so the FSM gets
	attribution + a `mob:hit` reaction) and — when `Config "Combat".FriendlyFire` is on — other
	players. The kill-event schema is designed ONCE here:

		combat:hit  { attacker, victim, weapon, source, damage, victimHpLeft }
		combat:kill { attacker, victim, weapon, source }      -- source = "melee" | "bow" | "throw"

	fired via BOTH `Hooks` (engine extension) and `EventBridge` (analytics/quests/achievements), and
	replacing TCE's overlapping zombie_killed / animal_killed / pvp_kill / bow_kill / spear_kill.
	Tuning: the "Combat" Config section. Started by SurvivorCore.start().
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "SurvivorCore.Combat is server-only — require it via SurvivorCore.start()")

local Registries = require(script.Parent.Parent.registries)
local Mobs = require(script.Parent.Mobs)
local Ballistics = require(script.Parent.Ballistics)
local ShotBroadcast = require(script.Parent.ShotBroadcast)
local IncomingDamage = require(script.Parent.IncomingDamage)
local LoadGate = require(script.Parent.LoadGate)
local Inventory = require(script.Parent.Inventory)
local Hooks = require(script.Parent.Parent.foundation.Hooks)
local EventBridge = require(script.Parent.Parent.foundation.EventBridge)
local Remotes = require(script.Parent.Parent.shared.Remotes)
local CombatConfig = require(script.Parent.Parent.shared.CombatConfig)

local Combat = {}

local started = false
local nextSwingAt: { [Player]: number } = {} -- earliest next melee swing: set by the weapon that swung
local lastShot: { [Player]: number } = {} -- time of the last ACCEPTED bow shot (cooldown)

-- Bow draw state (SC-03 hardening, docs/RANGED-ANIMATION.md slice 3a). A draw is bound to the character AND
-- the Tool instance it was accepted with; only clearDraw removes it.
type Draw = {
	character: any,
	tool: any,
	itemId: string,
	startedAt: number, -- os.clock()
	maxAge: number,
	connections: { any },
	timer: any,
}
-- On the character: +1 per ACCEPTED melee swing, so that other clients can show it (display only). Wraps to 1, never 0.
local SWING_SEQ_ATTRIBUTE = "EldoriaSwingSeq"
local SWING_SEQ_MAX = 2 ^ 30
local BOW_DRAW_ATTRIBUTE = "EldoriaBowDrawStart" -- on the character: server time of the accepted draw (display only)
local BOW_DRAW_MIN_INTERVAL = 0.1 -- seconds between processed BowDraw requests per player
local BOW_REJECT_MIN_INTERVAL = 0.25 -- seconds between BowState rejects per player
-- Aim points at this share of the bow's range or beyond fly direct, without the aim compensation. With nothing under the
-- crosshair the client sends the point at the end of the range, for 300 studs that is 298.5 to 301.5 studs from the
-- arrow's origin. Such a shot stays level, like a normal bow aimed at the horizon.
local HORIZON_FRACTION = 0.97
local BOW_MAX_DRAW_TIME = 10 -- seconds a draw may stay open (at least 2x the bow's own draw time); placeholder
local draws: { [Player]: Draw } = {}
local lastDrawRequest: { [Player]: number } = {}
local lastReject: { [Player]: number } = {}
local bowStateRemote: any = nil -- created by Combat.start only when the bow is enabled
local bowShotRemote: any = nil -- the same
local spearShotRemote: any = nil -- created by Combat.start only when the throw is enabled
local lastThrowAttempt: { [Player]: number } = {} -- time of the last PROCESSED SpearThrow request
-- Ledger check of the bow and the throw (carried or worn): options.owns, else vendor Inventory.has.
local ownsItem: (player: any, itemId: string) -> any = function(player, itemId)
	return Inventory.has(player, itemId)
end
-- Server time for the replicated draw and swing attributes: options.serverNow, else Workspace:GetServerTimeNow().
local serverNow: () -> number = function()
	return Workspace:GetServerTimeNow()
end

-- The front arc of every melee blow: (lookX, lookZ, toX, toZ) -> boolean. options.inFrontCone, always required, because
-- it also holds in live servers, where `directional` below is nil.
local inFrontCone: (lookX: number, lookZ: number, toX: number, toZ: number) -> boolean

--[[
	Directional melee (Studio-only prototype, docs/DIRECTIONAL-MELEE.md). nil = off: no remote, legacy melee only. The
	Port injects it through Combat.start, because Combat knows neither the item data nor the equipment:
	  rules                              DirectionalMeleeRules
	  isDirectional(itemId) -> boolean   weapons that swing through MeleeIntent and no longer through CombatSwing
	  identity(player, tool, itemId) -> string?   the worn piece the held Tool stands for; nil refuses
	  mobHit(model, from, shoved)        optional: a mob took damage from any attack and lives. from = the attacker's place,
	                                     shoved = a listener of combat:hit set ctx.shoved (the push was accepted)
	  combo = { rules, canPay, pay }     optional: the three-hit combo, the only way to create the ComboIntent remote.
	                                     rules = ComboRules, canPay(player) -> boolean (enough Energy, spends nothing),
	                                     pay(player) -> boolean (spends it once)
	None of them may yield. A swing is bound to the character, the Tool instance and the worn piece it was accepted
	with; only clearSwing removes it. The same holds for a combo and clearCombo.
]]
type Swing = {
	character: any,
	tool: any,
	itemId: string,
	identity: string,
	direction: string,
	connections: { any },
	timer: any,
}
local DIR_SWING_ATTRIBUTE = "EldoriaDirSwing" -- on the character: DirectionalMeleeRules.pack of the pending swing (display only)
local directional: any = nil
local swings: { [Player]: Swing } = {}
local swingSequence: { [Player]: number } = {} -- kept across respawns
-- The last ACCEPTED swing, also a cancelled one: rules.nextAttack counts from it. Another character starts again.
local lastSwings: { [Player]: { character: any, direction: string, readyAt: number } } = {}

type Combo = {
	character: any,
	tool: any,
	itemId: string,
	identity: string,
	sequence: number,
	step: number, -- the blow that is on its way
	startedAt: number, -- os.clock()
	recovery: number, -- seconds of the normal swing time, counted from the end of the combo
	target: any, -- the model that was hit first; later blows hit nobody else
	connections: { any },
	timer: any,
}
local combos: { [Player]: Combo } = {}
local comboSequence: { [Player]: number } = {} -- kept across respawns
local nextComboAt: { [Player]: number } = {} -- the combo's own cooldown; survives a respawn
local lastComboAttempt: { [Player]: number } = {}

-- Optional per-instance melee damage (same shape as IncomingDamage.set). The resolver is server state only;
-- anything but a finite number in [1, 10000] keeps the definition damage. Range and cooldown are not affected.
local MAX_RESOLVED_DAMAGE = 10000
local weaponResolver: ((player: any, tool: any, def: any, itemId: string) -> any)? = nil

function Combat.setWeaponResolver(fn: ((player: any, tool: any, def: any, itemId: string) -> any)?)
	assert(fn == nil or type(fn) == "function", "Combat.setWeaponResolver expects a function or nil")
	weaponResolver = fn
end

-- Optional choice of the ammunition of a bow release (Eldoria: Studio-only picker). fn(player, itemId) -> ammo id. Asked
-- only for a bow that needs ammunition; an error or anything but a registered item with ammoDamage keeps weaponAmmo.
local ammoResolver: ((player: any, itemId: string) -> any)? = nil

function Combat.setAmmoResolver(fn: ((player: any, itemId: string) -> any)?)
	assert(fn == nil or type(fn) == "function", "Combat.setAmmoResolver expects a function or nil")
	ammoResolver = fn
end

local function ammoOf(player: any, def: any, itemId: string): string
	local own = tostring(def.weaponAmmo or "")
	if own == "" or ammoResolver == nil then
		return own
	end
	local ok, chosen = pcall(ammoResolver, player, itemId)
	local ammoDef = if ok and type(chosen) == "string" then Registries.Items.get(chosen) else nil
	return if ammoDef and ammoDef.ammoDamage ~= nil then chosen else own
end

-- Optional attack gate (Eldoria: roll recovery, shield block). fn(player, action) must answer exactly true; an error
-- refuses. A refused attack changes nothing (no cooldown starts), except that a refused bow release ends its
-- draw. Asked for a "swing", a bow "draw", a bow "release" and a "throw". nil = no gate.
local attackGate: ((player: any, action: string) -> any)? = nil

function Combat.setAttackGate(fn: ((player: any, action: string) -> any)?)
	assert(fn == nil or type(fn) == "function", "Combat.setAttackGate expects a function or nil")
	attackGate = fn
end

--[[
	Throwing the held weapon (Eldoria: spears). Combat does not know the inventory or the item rules, so they come late
	bound: they exist only after Combat.start. nil refuses every throw. Neither function may yield.
	  rules    COOLDOWN, SPEED, GRAVITY, AIM_RANGE, MAX_ARC, ATTEMPT_INTERVAL
	  prepare(player, itemId, tool) -> { stackId, damage } or nil, reason     picks the unit the held Tool stands for;
	           changes no inventory. Asked before the attack gate: a refusal costs nothing at all.
	  commit(player, stackId, impact, from, victim?, flightTime) -> boolean   takes exactly that unit from the player and
	           lays it down near `impact`. `from` = the waypoint before it, flightTime = the seconds until the
	           shown spear arrives there. Anything but true = no damage.
]]
local throwProvider: any = nil

function Combat.setThrowProvider(provider: any)
	assert(
		provider == nil
			or (
				type(provider) == "table"
				and type(provider.rules) == "table"
				and type(provider.prepare) == "function"
				and type(provider.commit) == "function"
			),
		"Combat.setThrowProvider expects { rules, prepare, commit } or nil"
	)
	throwProvider = provider
end

local function gateAllows(player: Player, action: string): boolean
	if attackGate == nil then
		return true
	end
	local ok, allowed = pcall(attackGate, player, action)
	return ok and allowed == true
end

local function resolveMeleeDamage(player: Player, tool: any, def: any, itemId: string): number
	local base = tonumber(def.weaponDamage) or 10
	if weaponResolver == nil then
		return base
	end
	local ok, value = pcall(weaponResolver, player, tool, def, itemId)
	-- NaN fails both comparisons.
	if ok and type(value) == "number" and value >= 1 and value <= MAX_RESOLVED_DAMAGE then
		return math.floor(value + 0.5)
	end
	return base
end

-- A client-supplied aim point must be a real, finite, sanely-bounded position. `typeof == "Vector3"`
-- alone is not enough: a NaN/inf component defeats magnitude comparisons (every comparison against
-- NaN is false), which would poison the arc simulation's raycasts.
local MAX_AIM_MAGNITUDE = 1e6
local function isSanePoint(p: Vector3): boolean
	local x, y, z = p.X, p.Y, p.Z
	-- NaN never equals itself; the abs() bound rejects ±inf and absurd coordinates alike.
	if x ~= x or y ~= y or z ~= z then
		return false
	end
	return math.abs(x) < MAX_AIM_MAGNITUDE and math.abs(y) < MAX_AIM_MAGNITUDE and math.abs(z) < MAX_AIM_MAGNITUDE
end

local function playerRoot(player: Player): BasePart?
	local char = player.Character
	if not char then
		return nil
	end
	return (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart) :: BasePart?
end

local function isAlive(player: Player): boolean
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0
end

-- The def for the player's equipped weapon (the held engine Tool's _ItemId → Items registry), or nil
-- if they're not holding a weapon of the wanted kind. Third result: the held Tool.
local function equippedWeapon(player: Player, wantKind: string): (any?, string?, any?)
	local char = player.Character
	local tool = char and char:FindFirstChildOfClass("Tool")
	if not tool then
		return nil, nil
	end
	local itemId = tostring(tool:GetAttribute("_ItemId") or tool.Name)
	local def = Registries.Items.get(itemId)
	if not def then
		return nil, nil
	end
	local kind = tostring(def.weaponKind or "")
	if kind ~= wantKind then
		return nil, nil
	end
	return def, itemId, tool
end

-- A clear raycast from one point to another, ignoring the attacker + target instances.
local function clearShot(from: Vector3, to: Vector3, ignore: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local result = Workspace:Raycast(from, to - from, params)
	return result == nil
end

-- The fired hooks/events for a landed hit (and a kill, if the victim died). Designed once, here. Returns ctx.shoved, which
-- a listener that does not yield may set to true when the hit pushed the victim. ctx.comboStep and ctx.comboLast exist only
-- for a blow of the combo (prototype).
local function fireHit(
	attacker: Player,
	victim: Instance,
	weapon: string,
	source: string,
	damage: number,
	hum: Humanoid,
	rawDamage: number,
	comboStep: number?
): boolean
	local hpLeft = math.max(0, hum.Health)
	local ctx: any = {
		attacker = attacker,
		victim = victim,
		weapon = weapon,
		source = source,
		damage = damage,
		rawDamage = rawDamage,
		victimHpLeft = hpLeft,
	}
	if comboStep ~= nil then
		ctx.comboStep, ctx.comboLast = comboStep, directional.combo.rules.isLast(comboStep)
	end
	Hooks.run("combat:hit", ctx)
	EventBridge.fire("combat:hit", attacker, { victim = victim, weapon = weapon, source = source, damage = damage, rawDamage = rawDamage })
	if hum.Health <= 0 then
		local kctx = { attacker = attacker, victim = victim, weapon = weapon, source = source }
		Hooks.run("combat:kill", kctx)
		EventBridge.fire("combat:kill", attacker, { victim = victim, weapon = weapon, source = source })
	end
	return ctx.shoved == true
end

--[[
	One landed hit has three steps, always in this order and without a yield: decideHit, then every message about it (the
	shot, the CombatResult), then landHit. The messages go first so that the attacker's client knows the outcome and, for a
	projectile, the arrival time before it sees the health drop.
]]
type Hit = { model: Model, hum: Humanoid, raw: number, dealt: number, outcome: string, toPlayer: boolean }

-- What the hit does to the victim. Changes no health, but the incoming-damage hook spends the Energy of a block.
local function decideHit(
	attacker: Player,
	model: Model,
	hum: Humanoid,
	damage: number,
	source: string,
	direction: string?, -- directional melee only
	tier: string? -- combo only: "heavy" staggers a player
): Hit
	local dealt, outcome = damage, "hit"
	local victim = if Mobs.isMob(model) then nil else Players:GetPlayerFromCharacter(model)
	if victim then
		-- Incoming-damage hook (i-frames, shield block, armor) applies only to a player victim, once.
		local attackerRoot = playerRoot(attacker)
		local from = attackerRoot and attackerRoot.Position
		dealt, outcome = IncomingDamage.apply(victim, damage, source, from, direction, nil, tier)
	end
	return {
		model = model,
		hum = hum,
		raw = damage,
		dealt = dealt,
		outcome = outcome or "hit",
		toPlayer = victim ~= nil,
	}
end

-- Messages about an attack are feedback only: one that raises must not lose the damage decided before it.
local function tryFeedback(send: (...any) -> (), ...: any)
	local ok, err = pcall(send, ...)
	if not ok then
		warn("[Combat] feedback failed: " .. tostring(err))
	end
end

-- Apply the damage. Mobs route through Mobs.damage (attribution + reaction); a player victim takes Humanoid damage
-- directly (which syncs to their survival Health HUD).
local function landHit(attacker: Player, hit: Hit, weapon: string, source: string, comboStep: number?)
	local isMob, before = Mobs.isMob(hit.model), hit.hum.Health
	if isMob then
		Mobs.damage(hit.model, hit.raw, attacker)
	else
		hit.hum:TakeDamage(hit.dealt)
	end
	local shoved = fireHit(attacker, hit.model, weapon, source, hit.dealt, hit.hum, hit.raw, comboStep)
	-- Hit reaction, prototype only: after the hooks, because one of them pushes the mob.
	local left = hit.hum.Health
	if isMob and directional ~= nil and directional.mobHit ~= nil and left > 0 and left < before then
		local root = playerRoot(attacker)
		tryFeedback(directional.mobHit, hit.model, root and root.Position, shoved)
	end
end

-- The CombatResult of an accepted attack, for the attacker's feedback only. A hit names the victim and the outcome
-- (IncomingDamage), and for a player victim the damage: the attacker's client watches the health of mobs, not of players.
-- `hit` stays true for a blocked or dodged hit. A ForceField makes TakeDamage do nothing, so the damage is 0 then.
local function attackResult(source: string, hit: Hit?): { [string]: any }
	local result: { [string]: any } = { ok = true, source = source, hit = hit ~= nil }
	if hit then
		result.victim = hit.model
		result.outcome = hit.outcome
		if hit.toPlayer then
			result.damage = if hit.model:FindFirstChildOfClass("ForceField") then 0 else hit.dealt
		end
	end
	return result
end

-- Whom a projectile may damage: mobs, and other players only with FriendlyFire. Never the shooter.
local function mayHit(player: Player, model: Model): boolean
	local victimPlayer = Players:GetPlayerFromCharacter(model)
	return Mobs.isMob(model)
		or (victimPlayer ~= nil and victimPlayer ~= player and CombatConfig.get().FriendlyFire == true)
end

local function fireResult(player: Player, payload: { [string]: any })
	Remotes.event("CombatResult"):FireClient(player, payload)
end

-- Tells a living victim what became of a hit (IncomingDamage outcome) and where the attacker stands: feedback only. The
-- Port's IncomingDamage hook calls it, so it covers the hits of players and mobs. A ForceField takes no damage.
function Combat.tellVictim(player: Player, raw: number, dealt: number, outcome: string, from: Vector3?)
	local character = player.Character
	if not character or not isAlive(player) then
		return
	end
	Remotes.event("IncomingHit"):FireClient(player, {
		outcome = outcome,
		damage = if character:FindFirstChildOfClass("ForceField") then 0 else math.clamp(dealt, 0, raw),
		from = from,
	})
end

-- ===== Melee =================================================================

-- The horizontal offset from `origin` to the nearest point of the footprint of `root`'s box (its shadow on the ground).
-- Each pass moves along one box axis at a time: exact after the first pass for an upright box, turned or not; the other
-- passes are for a tilted one.
local FOOTPRINT_PASSES = 8
local function nearestOffset(origin: Vector3, root: BasePart): (number, number)
	local x, z = root.Position.X - origin.X, root.Position.Z - origin.Z
	local frame, size = root.CFrame, root.Size
	local axes = { frame.RightVector * (size.X / 2), frame.UpVector * (size.Y / 2), frame.LookVector * (size.Z / 2) }
	local along = { 0, 0, 0 } -- -1 to 1 on each axis
	for _ = 1, FOOTPRINT_PASSES do
		for i, axis in axes do
			local lengthSquared = axis.X * axis.X + axis.Z * axis.Z
			if lengthSquared > 1e-9 then
				local wanted = math.clamp(along[i] - (x * axis.X + z * axis.Z) / lengthSquared, -1, 1)
				x += (wanted - along[i]) * axis.X
				z += (wanted - along[i]) * axis.Z
				along[i] = wanted
			end
		end
	end
	return x, z
end

-- Whether a melee blow of the attacker reaches `root` in front of him: legacy swing, directional swing and combo alike.
-- The centre OR the nearest point of its box must be in the arc; standing inside or exactly above or below it counts as
-- front. This is a deliberate approximation, not a full overlap of box and arc: a box that only reaches into the arc with
-- some other part is not hit.
local ON_TOP_SQUARED = 1e-4 -- (0.01 studs)^2
local function isInFront(aroot: BasePart, root: BasePart): boolean
	local origin, look = aroot.Position, aroot.CFrame.LookVector
	local function accepts(x: number, z: number): boolean
		return x * x + z * z < ON_TOP_SQUARED or inFrontCone(look.X, look.Z, x, z)
	end
	return accepts(root.Position.X - origin.X, root.Position.Z - origin.Z) or accepts(nearestOffset(origin, root))
end

-- Find the nearest valid melee target (mob, or another player if FriendlyFire) within range, in front and in LoS. A
-- refused candidate never hides an accepted one behind it. `only` (optional): nobody but this model is considered.
local function findMeleeTarget(attacker: Player, range: number, only: any?): (Humanoid?, Model?)
	local aroot = playerRoot(attacker)
	if not aroot then
		return nil, nil
	end
	local origin = aroot.Position
	local achar = attacker.Character :: any
	local cfg = CombatConfig.get()

	local bestHum, bestModel, bestDist = nil, nil, range

	local function consider(model: Model)
		if only ~= nil and model ~= only then
			return
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
		if not hum or hum.Health <= 0 or not root then
			return
		end
		local d = (root.Position - origin).Magnitude
		if d > bestDist then
			return
		end
		if not isInFront(aroot, root) then
			return
		end
		if cfg.RequireLineOfSight and not clearShot(origin, root.Position, { achar, model }) then
			return
		end
		bestHum, bestModel, bestDist = hum, model, d
	end

	for _, model in Mobs.getActive() do
		consider(model)
	end
	if cfg.FriendlyFire then
		for _, other in Players:GetPlayers() do
			if other ~= attacker and other.Character then
				consider(other.Character)
			end
		end
	end
	return bestHum, bestModel
end

-- Holds a weapon that swings through MeleeIntent. Always false while the prototype is off.
local function holdsDirectional(player: Player): boolean
	if directional == nil then
		return false
	end
	local def, itemId = equippedWeapon(player, "melee")
	return def ~= nil and directional.isDirectional(itemId) == true
end

local function onMeleeSwing(player: Player)
	-- Before the gate: an allowing gate ends a healing use, and this swing is never accepted.
	if holdsDirectional(player) then
		return
	end
	if not isAlive(player) or not gateAllows(player, "swing") then
		return
	end
	local def, itemId, tool = equippedWeapon(player, "melee")
	if not def then
		return
	end

	local cfg = CombatConfig.get()
	local cooldown = tonumber(def.weaponCooldown) or tonumber(cfg.MeleeCooldown) or 0.6
	local now = os.clock()
	-- The wait belongs to the weapon that swung: swapping weapons neither shortens nor lengthens it. It survives a
	-- respawn, and a swing without a hit counts too. Bow shots have their own cooldown (lastShot).
	if now < (nextSwingAt[player] or 0) then
		return
	end
	nextSwingAt[player] = now + cooldown
	local character = player.Character :: any
	character:SetAttribute(SWING_SEQ_ATTRIBUTE, (character:GetAttribute(SWING_SEQ_ATTRIBUTE) or 0) % SWING_SEQ_MAX + 1)

	local range = tonumber(def.weaponRange) or tonumber(cfg.MeleeRange) or 8
	local damage = resolveMeleeDamage(player, tool, def, itemId)
	local hum, model = findMeleeTarget(player, range)
	local hit = if hum and model then decideHit(player, model, hum, damage, "melee") else nil
	tryFeedback(fireResult, player, attackResult("melee", hit))
	if hit then
		landHit(player, hit, itemId :: string, "melee")
	end
end

-- ===== Directional melee (prototype) =========================================

-- The ONLY way a pending swing ends, landing included. The swing time stays spent. Idempotent.
local function clearSwing(player: Player)
	local swing = swings[player]
	if not swing then
		return
	end
	swings[player] = nil
	for _, connection in swing.connections do
		connection:Disconnect()
	end
	if swing.timer then
		task.cancel(swing.timer)
		swing.timer = nil
	end
	swing.character:SetAttribute(DIR_SWING_ATTRIBUTE, nil)
end

-- The ONLY way a combo ends, the last blow included. From here on the attacker waits the normal swing time; the Energy
-- and the combo's own cooldown stay spent. Idempotent.
local function clearCombo(player: Player)
	local combo = combos[player]
	if not combo then
		return
	end
	combos[player] = nil
	for _, connection in combo.connections do
		connection:Disconnect()
	end
	if combo.timer then
		task.cancel(combo.timer)
		combo.timer = nil
	end
	nextSwingAt[player] = os.clock() + combo.recovery
	local rules = directional.combo.rules
	combo.character:SetAttribute(rules.ATTRIBUTE, rules.pack(combo.sequence, 0, serverNow()))
end

-- Ends only the pending swing or combo and leaves a bow draw alone (the Port: the block button).
function Combat.cancelSwing(player: Player)
	clearSwing(player)
	clearCombo(player)
end

-- What ends a pending swing or combo by itself: death, a new character, the Tool leaving the hand.
local function watchHeld(player: Player, character: any, tool: any, onLost: () -> ()): { any }
	return {
		character:FindFirstChildOfClass("Humanoid").Died:Connect(onLost),
		player.CharacterAdded:Connect(onLost),
		tool.Unequipped:Connect(onLost),
		tool.AncestryChanged:Connect(function()
			if tool.Parent ~= character then
				onLost()
			end
		end),
	}
end

local function wornIdentity(player: Player, tool: any, itemId: string): string?
	local ok, identity = pcall(directional.identity, player, tool, itemId)
	return if ok and type(identity) == "string" then identity else nil
end

-- Whether the player may still land what he began (a Swing or a Combo): the weapon and his root, else nil. The gate is last.
local function stillHeld(player: Player, begun: any): (any?, BasePart?)
	if player.Character ~= begun.character or not isAlive(player) then
		return nil, nil
	end
	local def, itemId, tool = equippedWeapon(player, "melee")
	if not def or tool ~= begun.tool or itemId ~= begun.itemId then
		return nil, nil
	end
	if wornIdentity(player, tool, begun.itemId) ~= begun.identity then
		return nil, nil
	end
	local aroot = playerRoot(player)
	if not aroot or not gateAllows(player, "swing") then
		return nil, nil
	end
	return def, aroot
end

-- The end of the wind-up. Everything is checked again; the damage (and the wear of the weapon) is resolved only here.
local function landSwing(player: Player, swing: Swing)
	clearSwing(player)
	local def, aroot = stillHeld(player, swing)
	if not def or not aroot then
		return
	end
	local tool = swing.tool

	local range = tonumber(def.weaponRange) or tonumber(CombatConfig.get().MeleeRange) or 8
	local damage = resolveMeleeDamage(player, tool, def, swing.itemId)
	local hum, model = findMeleeTarget(player, range)
	local hit = if hum and model then decideHit(player, model, hum, damage, "melee", swing.direction) else nil
	tryFeedback(fireResult, player, attackResult("melee", hit))
	if hit then
		landHit(player, hit, swing.itemId, "melee")
	end
end

-- The client sends only that it attacks; the direction is counted here (rules.nextAttack). Every refusal is silent and
-- changes nothing, the cycle included, like a refused CombatSwing.
local function onMeleeIntent(player: Player)
	local rules = directional.rules
	if swings[player] ~= nil or not isAlive(player) then
		return
	end
	local def, itemId, tool = equippedWeapon(player, "melee")
	if not def or directional.isDirectional(itemId) ~= true then
		return
	end
	local now = os.clock()
	if now < (nextSwingAt[player] or 0) then
		return
	end
	local cooldown = tonumber(def.weaponCooldown) or tonumber(CombatConfig.get().MeleeCooldown) or 0.6
	local nextSwing = rules.nextSwingTime(now, cooldown)
	local identity = wornIdentity(player, tool, itemId :: string)
	-- The gate is last, because an allowing gate ends a healing use.
	if nextSwing == nil or identity == nil or not gateAllows(player, "swing") then
		return
	end

	-- Accepted: the same swing time as legacy melee and throws. A cancelled swing does not give it back.
	nextSwingAt[player] = nextSwing
	local character = player.Character :: any
	local last = lastSwings[player]
	local direction = if last and last.character == character
		then rules.nextAttack(last.direction, last.readyAt, now)
		else rules.nextAttack(nil, nil, now)
	lastSwings[player] = { character = character, direction = direction, readyAt = nextSwing }
	local swing: Swing = {
		character = character,
		tool = tool,
		itemId = itemId :: string,
		identity = identity,
		direction = direction,
		connections = {},
		timer = nil,
	}
	swings[player] = swing
	-- Late (deferred) signals of an older swing must not touch a newer one.
	local function clearIfCurrent()
		if swings[player] == swing then
			clearSwing(player)
		end
	end
	swing.connections = watchHeld(player, character, tool, clearIfCurrent)
	swing.timer = task.delay(rules.WINDUP, function()
		swing.timer = nil -- running now: clearSwing must not cancel its own thread
		if swings[player] == swing then
			landSwing(player, swing)
		end
	end)
	local sequence = (swingSequence[player] or 0) + 1
	swingSequence[player] = sequence
	character:SetAttribute(DIR_SWING_ATTRIBUTE, rules.pack(sequence, direction, serverNow(), rules.WINDUP))
end

-- ===== Combo (prototype) =====================================================

-- The model hit first can no longer be hit: dead, removed, or a player who respawned or left.
local function isGone(player: Player, model: any): boolean
	local hum = model:FindFirstChildOfClass("Humanoid")
	return hum == nil or hum.Health <= 0 or not mayHit(player, model)
end

-- One blow of the combo. False = the combo ends here. Range, cone and everything the attacker needs are checked per blow, and
-- a guard or dodge of the victim works against the direction of this blow. A blow that hits nobody does not end it.
local function landComboBlow(player: Player, combo: Combo): boolean
	local rules, step = directional.combo.rules, combo.step
	if combo.target ~= nil and isGone(player, combo.target) then
		return false
	end
	local def, aroot = stillHeld(player, combo)
	if not def or not aroot then
		return false
	end
	local range = tonumber(def.weaponRange) or tonumber(CombatConfig.get().MeleeRange) or 8
	if combo.target ~= nil then
		range += rules.REACH_GRACE
	end
	local damage = rules.damageOf(step, resolveMeleeDamage(player, combo.tool, def, combo.itemId))
	local hum, model = findMeleeTarget(player, range, combo.target)
	local hit = nil
	if hum and model then
		combo.target = model
		hit = decideHit(player, model, hum, damage, "melee", rules.DIRECTIONS[step], rules.tierOf(step))
	end
	tryFeedback(fireResult, player, attackResult("melee", hit))
	if hit then
		-- First, so that the push of the last blow meets an enemy that is no longer in the middle of its own.
		if Mobs.isMob(hit.model) then
			Mobs.interrupt(hit.model, rules.holdSeconds(step))
		end
		landHit(player, hit, combo.itemId, "melee", step)
	end
	return combo.target == nil or not isGone(player, combo.target)
end

local function publishCombo(combo: Combo)
	local rules = directional.combo.rules
	combo.character:SetAttribute(rules.ATTRIBUTE, rules.pack(combo.sequence, combo.step, serverNow()))
end

local function scheduleCombo(player: Player, combo: Combo)
	local rules = directional.combo.rules
	combo.timer = task.delay(rules.waitFor(combo.step, os.clock() - combo.startedAt), function()
		combo.timer = nil -- running now: clearCombo must not cancel its own thread
		if combos[player] ~= combo then
			return
		end
		-- A mistake must not leave a combo open: its attribute stops the owner's other swings.
		local ok, goesOn = pcall(landComboBlow, player, combo)
		if not ok then
			warn("[Combat] combo blow failed: " .. tostring(goesOn))
		end
		if combos[player] ~= combo then
			return -- a listener of the hit ended it
		end
		if not ok or not goesOn or rules.isLast(combo.step) then
			clearCombo(player)
			return
		end
		combo.step += 1
		publishCombo(combo)
		scheduleCombo(player, combo)
	end)
end

-- The client sends nothing but the wish. Every refusal is silent and costs nothing.
local function onComboIntent(player: Player)
	local rules = directional.combo.rules
	local now = os.clock()
	local last = lastComboAttempt[player]
	if last and now - last < rules.ATTEMPT_INTERVAL then
		return
	end
	lastComboAttempt[player] = now
	if combos[player] ~= nil or swings[player] ~= nil or not isAlive(player) then
		return
	end
	local def, itemId, tool = equippedWeapon(player, "melee")
	if not def or directional.isDirectional(itemId) ~= true then
		return
	end
	if now < (nextSwingAt[player] or 0) or now < (nextComboAt[player] or 0) then
		return
	end
	local cooldown = tonumber(def.weaponCooldown) or tonumber(CombatConfig.get().MeleeCooldown) or 0.6
	local recovery = directional.rules.nextSwingTime(0, cooldown)
	local identity = wornIdentity(player, tool, itemId :: string)
	if recovery == nil or identity == nil or directional.combo.canPay(player) ~= true then
		return
	end
	-- After the Energy check, because an allowing gate ends a healing use.
	if not gateAllows(player, "swing") or directional.combo.pay(player) ~= true then
		return
	end

	nextComboAt[player] = now + rules.COOLDOWN
	-- No other attack while it runs; clearCombo sets the real time.
	nextSwingAt[player] = now + rules.HITS[rules.count()] + recovery
	local character = player.Character :: any
	local sequence = (comboSequence[player] or 0) + 1
	comboSequence[player] = sequence
	local combo: Combo = {
		character = character,
		tool = tool,
		itemId = itemId :: string,
		identity = identity,
		sequence = sequence,
		step = 1,
		startedAt = now,
		recovery = recovery,
		target = nil,
		connections = {},
		timer = nil,
	}
	combos[player] = combo
	combo.connections = watchHeld(player, character, tool, function()
		if combos[player] == combo then
			clearCombo(player)
		end
	end)
	scheduleCombo(player, combo)
	publishCombo(combo)
end

-- ===== Ranged (bow) ==========================================================

-- Per-shot arrow modifiers from the ammo item def (or neutral defaults for an ammo-free bow).
-- ammoDamage / ammoSpeed scale the bow's values; ammoDrop scales gravity (heavier arrow = more
-- curve/drop); ammoRange caps the flight independently; ammoDrag slows the arrow along its way. This is what
-- makes arrow TYPES differ.
local function arrowMods(ammoId: string)
	local d = ammoId ~= "" and Registries.Items.get(ammoId) or nil
	return {
		damage = (d and tonumber(d.ammoDamage)) or 1, -- damage multiplier
		speed = (d and tonumber(d.ammoSpeed)) or 0, -- speed multiplier; 0 = use bow speed as-is
		drop = (d and tonumber(d.ammoDrop)) or 1, -- gravity multiplier (curve); >1 drops faster
		range = (d and tonumber(d.ammoRange)) or 0, -- max studs; 0 = use bow/Config default
		drag = (d and tonumber(d.ammoDrag)) or 0, -- quadratic drag in 1/stud; 0 = none
	}
end

-- Step a gravity-affected projectile via short raycasts. Returns the first Humanoid hit, its model,
-- the impact point, and a downsampled `path` of waypoints along the ARC (origin → impact) so the
-- client can render the curving flight that the server actually computed (no client-side guessing).
-- The flight itself is Ballistics.simulate.
local function simulateArrow(
	origin: Vector3,
	dir: Vector3,
	speed: number,
	gravity: number,
	maxRange: number,
	ignore: { Instance },
	drag: number?
): (Humanoid?, Model?, Vector3, { Vector3 })
	local step = math.max(1, tonumber(CombatConfig.get().Bow.StepSize) or 4)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore

	local function raycast(from: Vector3, segment: Vector3): RaycastResult?
		return Workspace:Raycast(from, segment, params)
	end
	local result, position, path =
		Ballistics.simulate(raycast, origin, dir, speed, gravity, maxRange, step, drag)
	local model = result and result.Instance:FindFirstAncestorWhichIsA("Model")
	local hum = model and model:FindFirstChildOfClass("Humanoid")
	return hum, model, position, path
end

-- BowState goes to the owner only: { state = "drawing" | "fired" | "rejected" | "cancelled", reason? }.
local function sendBowState(player: Player, state: string, reason: string?)
	if bowStateRemote then
		bowStateRemote:FireClient(player, { state = state, reason = reason })
	end
end

-- BowShot and SpearShot go to the shooter and everyone near the start or the end of the flight, so that they can show
-- it: { path, speed }, for a bow also ammoId (which arrow flies), for a spear
-- also itemId (what flies), userId (who threw it, for the throw pose) and blocked (a
-- shield stopped it, guard break included: no hit sound where it lands). Display only: the hit is decided before this and
-- no client answers.
local function broadcastShot(
	remote: any,
	shooter: Player,
	path: { Vector3 },
	speed: number,
	itemId: string?,
	blocked: boolean?,
	ammoId: string?
)
	local payload: any = ShotBroadcast.payload(path, speed)
	if not payload or not remote then
		return
	end
	if itemId then
		payload.itemId, payload.userId = itemId, shooter.UserId
		payload.blocked = blocked == true
	end
	if ammoId and ammoId ~= "" then
		payload.ammoId = ammoId
	end
	local candidates = {}
	for _, player in Players:GetPlayers() do
		local root = if isAlive(player) then playerRoot(player) else nil
		table.insert(candidates, { player = player, position = root and root.Position })
	end
	local radius = ShotBroadcast.radius(CombatConfig.get().Bow.ShotBroadcastRadius)
	for _, player in ShotBroadcast.recipients(candidates, payload.path, radius, shooter) do
		remote:FireClient(player, payload)
	end
end

-- Rate-bounded: a spammed invalid request must not be amplified into one reply each.
local function rejectBow(player: Player, reason: string)
	local now = os.clock()
	local last = lastReject[player]
	if last and now - last < BOW_REJECT_MIN_INTERVAL then
		return
	end
	lastReject[player] = now
	sendBowState(player, "rejected", reason)
end

-- The ONLY way a draw ends. Drops the state, the timer, the listeners and the replicated attribute, and
-- tells the owner "cancelled". `released` = the release passed every check: no cancel message, the
-- caller reports the outcome. Idempotent.
local function clearDraw(player: Player, reason: string, released: boolean?)
	local draw = draws[player]
	if not draw then
		return
	end
	draws[player] = nil
	for _, connection in draw.connections do
		connection:Disconnect()
	end
	if draw.timer then
		task.cancel(draw.timer)
		draw.timer = nil
	end
	draw.character:SetAttribute(BOW_DRAW_ATTRIBUTE, nil)
	if not released then
		sendBowState(player, "cancelled", reason)
	end
end

-- Ends an open draw and a pending directional swing or combo from outside (the Port: an accepted dodge, the start of a
-- healing use, a stagger). Costs nothing; nothing open = no effect.
function Combat.cancelDraw(player: Player, reason: string)
	clearDraw(player, reason)
	clearSwing(player)
	clearCombo(player)
end

local function ownsHeld(player: Player, tool: any, itemId: string): boolean
	-- No tool.Name fallback here: the server-set _ItemId must name the item the ledger is asked for.
	if tool:GetAttribute("_ItemId") ~= itemId then
		return false
	end
	local ok, owned = pcall(ownsItem, player, itemId)
	return ok and owned == true
end

-- Why `draw` can no longer be used, or nil while it is valid. Reads current state only: the listeners in
-- openDraw clear eagerly, but this check is what protects the release.
local function drawProblem(player: Player, draw: Draw): string?
	if os.clock() - draw.startedAt >= draw.maxAge then
		return "expired"
	end
	if player.Character ~= draw.character then
		return "respawned"
	end
	if draw.tool.Parent ~= draw.character then
		return "unequipped"
	end
	local _, itemId, tool = equippedWeapon(player, "bow")
	if tool ~= draw.tool or itemId ~= draw.itemId then
		return "unequipped"
	end
	return nil
end

local function openDraw(player: Player, def: any, itemId: string, tool: any)
	local character = player.Character :: any
	local draw: Draw = {
		character = character,
		tool = tool,
		itemId = itemId,
		startedAt = os.clock(),
		maxAge = math.max(BOW_MAX_DRAW_TIME, 2 * (tonumber(def.weaponDrawTime) or 1)),
		connections = {},
		timer = nil,
	}
	draws[player] = draw

	-- Late (deferred) signals of an older draw must not touch a newer one.
	local function clearIfCurrent(reason: string)
		if draws[player] == draw then
			clearDraw(player, reason)
		end
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	draw.connections = {
		hum.Died:Connect(function()
			clearIfCurrent("died")
		end),
		player.CharacterAdded:Connect(function()
			clearIfCurrent("respawned")
		end),
		tool.Unequipped:Connect(function()
			clearIfCurrent("unequipped")
		end),
		tool.AncestryChanged:Connect(function()
			if tool.Parent ~= character then
				clearIfCurrent("unequipped")
			end
		end),
	}
	-- One bounded timer per draw: a lost BowRelease must not leave the attribute set.
	draw.timer = task.delay(draw.maxAge, function()
		draw.timer = nil -- running now: clearDraw must not cancel its own thread
		clearIfCurrent("expired")
	end)

	character:SetAttribute(BOW_DRAW_ATTRIBUTE, serverNow())
	sendBowState(player, "drawing")
end

-- Only a living player holding an owned bow may open a draw (the timestamp feeds the release's damage).
local function onBowDraw(player: Player)
	local now = os.clock()
	local last = lastDrawRequest[player]
	if last and now - last < BOW_DRAW_MIN_INTERVAL then
		rejectBow(player, "rate_limited")
		return
	end
	lastDrawRequest[player] = now

	local current = draws[player]
	if current then
		local problem = drawProblem(player, current)
		if not problem then
			rejectBow(player, "already_drawing")
			return
		end
		clearDraw(player, problem)
	end
	if not isAlive(player) then
		rejectBow(player, "dead")
		return
	end
	if not gateAllows(player, "draw") then
		rejectBow(player, "attack_locked")
		return
	end
	local def, itemId, tool = equippedWeapon(player, "bow")
	if not def then
		rejectBow(player, "no_bow")
		return
	end
	if not ownsHeld(player, tool, itemId :: string) then
		rejectBow(player, "not_owned")
		return
	end
	openDraw(player, def, itemId :: string, tool)
end

-- `targetPoint` is the world point the client's crosshair (camera-centre ray) is aimed at; the
-- server recomputes the true fire direction from the bow's own origin, eliminating shoulder-camera
-- parallax and any client direction spoofing. With Bow.AimCompensation it also raises the launch by the
-- drop of the arc (Ballistics.solveLaunch), except for a point near the end of the range (HORIZON_FRACTION).
local function onBowRelease(player: Player, targetPoint: any, _clientAlpha: any)
	-- A refused release always ends the draw and costs nothing: no ammo, no cooldown, no raycast.
	local function refuse(reason: string)
		clearDraw(player, reason)
		rejectBow(player, reason)
	end

	if not isAlive(player) then
		refuse("dead")
		return
	end
	if not gateAllows(player, "release") then
		refuse("attack_locked")
		return
	end
	if typeof(targetPoint) ~= "Vector3" or not isSanePoint(targetPoint) then
		refuse("invalid_aim")
		return
	end
	-- A release with no matching draw is not a real shot (also the replay guard: an accepted release
	-- cleared its draw). Without this, a spammed release would land damage at the MinDrawDamageMult floor.
	local draw = draws[player]
	if not draw then
		refuse("no_draw")
		return
	end
	local problem = drawProblem(player, draw)
	if problem then
		refuse(problem)
		return
	end
	local itemId = draw.itemId
	local def = Registries.Items.get(itemId)
	if not ownsHeld(player, draw.tool, itemId) then
		refuse("not_owned")
		return
	end
	local aroot = playerRoot(player)
	if not aroot then
		refuse("no_root")
		return
	end

	local cfg = CombatConfig.get()

	-- Rate limit, mirroring the melee path. This gate sits BEFORE the ammo spend and before
	-- simulateArrow on purpose: a release costs up to MaxRange/StepSize server raycasts, so an
	-- ungated handler lets one client burn the server's heartbeat regardless of ammo — and an
	-- ammo-free bow (weaponAmmo = "", the authoring default) would otherwise have no limit at all.
	-- Honours a bow's own weaponCooldown, which until now only the melee path read.
	local cooldown = tonumber(def.weaponCooldown) or tonumber(cfg.Bow.Cooldown) or 0.35
	local now = os.clock()
	if lastShot[player] and now - lastShot[player] < cooldown then
		refuse("cooldown")
		return
	end

	-- Server-timed draw (anti-cheat): how long the player actually held, clamped to the draw time.
	local drawTime = math.max(0.01, tonumber(def.weaponDrawTime) or 1)
	local alpha = math.clamp((now - draw.startedAt) / drawTime, 0, 1)

	-- The draw is consumed BEFORE the spend: a replayed or re-entrant release finds no draw.
	clearDraw(player, "released", true)

	-- Consume ammo if the bow requires it (arrows must be in the inventory).
	local ammo = ammoOf(player, def, itemId)
	if ammo ~= "" then
		-- Profile load gate: vendor Inventory.remove is not gated by the Port, so check here first.
		if not LoadGate.allows(player) then
			sendBowState(player, "cancelled", "unavailable")
			rejectBow(player, "unavailable")
			fireResult(player, { ok = false, source = "bow", reason = "unavailable" })
			return
		end
		if not Inventory.remove(player, ammo, 1) then
			sendBowState(player, "cancelled", "ammo")
			rejectBow(player, "ammo")
			fireResult(player, { ok = false, source = "bow", reason = "ammo" })
			return
		end
	end

	-- Accepted: only now does the cooldown start.
	lastShot[player] = now
	sendBowState(player, "fired")

	-- Combine BOW stats (pullback: base speed/damage/draw) with ARROW stats (weight→drop, damage,
	-- range, speed) and the draw strength.
	local mods = arrowMods(ammo)
	local drawScale = tonumber(cfg.Bow.MinDrawDamageMult) or 0.3
	drawScale = drawScale + (1 - drawScale) * alpha
	local baseSpeed = tonumber(def.weaponProjectileSpeed) or tonumber(cfg.Bow.ProjectileSpeed) or 180
	local speed = (mods.speed > 0 and baseSpeed * mods.speed or baseSpeed) * drawScale
	local gravity = (tonumber(cfg.Bow.Gravity) or 80) * mods.drop
	-- The range the client aims with; it does not know the ammo's own range.
	local clientRange = tonumber(def.weaponMaxRange) or tonumber(cfg.Bow.MaxRange) or 300
	local maxRange = (mods.range > 0 and mods.range) or clientRange
	local damage = (tonumber(def.weaponDamage) or 10) * mods.damage * drawScale

	local origin = aroot.Position + Vector3.new(0, 1.5, 0)
	local dir = targetPoint - origin
	if dir.Magnitude < 0.01 then
		dir = aroot.CFrame.LookVector
	elseif cfg.Bow.AimCompensation == true and dir.Magnitude < HORIZON_FRACTION * clientRange then
		-- Raise the launch so that the arc passes through the aim point. Same speed and gravity as the flight
		-- below; drag is not compensated. The ammo is already spent, so a bad solve keeps the direct direction.
		local solved, status = Ballistics.solveLaunch(origin, targetPoint, speed, gravity)
		if status ~= "degenerate" then
			dir = solved
		end
	end
	local hum, model, _hitPos, path =
		simulateArrow(origin, dir.Unit, speed, gravity, maxRange, { player.Character :: any }, mods.drag)

	local hit = nil
	if hum and model and hum.Health > 0 and mayHit(player, model) then
		hit = decideHit(player, model, hum, damage, "bow")
	end
	tryFeedback(broadcastShot, bowShotRemote, player, path, speed, nil, nil, ammo)
	-- `path` is the arc (origin → impact); BowShot above is what clients render, this one is the shooter's result.
	local result = attackResult("bow", hit)
	result.path, result.speed = path, speed
	tryFeedback(fireResult, player, result)
	if hit then
		landHit(player, hit, itemId, "bow")
	end
end

-- ===== Throw =================================================================

--[[
	One throw of the held melee weapon. The client sends only the world point under its crosshair. Order: every refusal
	that costs nothing (the provider's plan included), then the attack gate, which also ends a healing use, then the
	shared swing time, then the flight, then the item leaves the player, then the damage. A failed commit (no ground, no
	bag) costs the swing time and has already ended the healing use. A repeated request meets the swing time and
	afterwards needs another held unit. This is session state: no operation id, no durable confirmation.
]]
local function onSpearThrow(player: Player, targetPoint: any)
	local provider = throwProvider
	if provider == nil then
		return
	end
	local rules = provider.rules
	local now = os.clock()
	local last = lastThrowAttempt[player]
	if last and now - last < rules.ATTEMPT_INTERVAL then
		return
	end
	lastThrowAttempt[player] = now

	-- At most one answer per ATTEMPT_INTERVAL.
	local function refuse(reason: string)
		fireResult(player, { ok = false, source = "throw", reason = reason })
	end

	if not isAlive(player) then
		refuse("dead")
		return
	end
	if typeof(targetPoint) ~= "Vector3" or not isSanePoint(targetPoint) then
		refuse("invalid_aim")
		return
	end
	local def, itemId, tool = equippedWeapon(player, "melee")
	if not def then
		refuse("no_weapon")
		return
	end
	if not ownsHeld(player, tool, itemId :: string) then
		refuse("not_owned")
		return
	end
	if now < (nextSwingAt[player] or 0) then
		refuse("cooldown")
		return
	end
	local aroot = playerRoot(player)
	if not aroot then
		refuse("no_root")
		return
	end
	local okPlan, plan, reason = pcall(provider.prepare, player, itemId, tool)
	if not okPlan or type(plan) ~= "table" then
		refuse(if okPlan and type(reason) == "string" then reason else "unavailable")
		return
	end
	local damage = plan.damage
	-- NaN fails both comparisons.
	if not (type(damage) == "number" and damage >= 1 and damage <= MAX_RESOLVED_DAMAGE) then
		refuse("unavailable")
		return
	end

	-- Last, because an allowing gate ends a healing use.
	if not gateAllows(player, "throw") then
		refuse("attack_locked")
		return
	end

	-- Accepted: the same swing time as melee, so a throw is no extra attack between two swings.
	nextSwingAt[player] = now + rules.COOLDOWN

	local origin = aroot.Position + Vector3.new(0, 1.5, 0)
	local launch = targetPoint - origin
	if launch.Magnitude < 0.01 then
		launch = aroot.CFrame.LookVector
	elseif launch.Magnitude < HORIZON_FRACTION * rules.AIM_RANGE then
		local solved, status = Ballistics.solveLaunch(origin, targetPoint, rules.SPEED, rules.GRAVITY)
		if status ~= "degenerate" then
			launch = solved
		end
	end
	local hum, model, impact, path = simulateArrow(
		origin,
		launch.Unit,
		rules.SPEED,
		rules.GRAVITY,
		rules.MAX_ARC,
		{ player.Character :: any }
	)

	local length = 0
	for index = 2, #path do
		length += (path[index] - path[index - 1]).Magnitude
	end
	-- The path always has the origin before the impact.
	local okCommit, committed = pcall(
		provider.commit,
		player,
		plan.stackId,
		impact,
		path[#path - 1],
		if hum then model else nil,
		length / rules.SPEED
	)
	if not okCommit or committed ~= true then
		refuse("not_thrown")
		return
	end

	local hit = nil
	if hum and model and hum.Health > 0 and mayHit(player, model) then
		hit = decideHit(player, model, hum, damage, "throw")
	end
	-- The Tool left the hand in the commit, so clients build the flying spear from the item id of this message.
	local blocked = hit ~= nil and (hit.outcome == "blocked" or hit.outcome == "guardBreak")
	tryFeedback(broadcastShot, spearShotRemote, player, path, rules.SPEED, itemId :: string, blocked)
	local result = attackResult("throw", hit)
	result.path, result.speed = path, rules.SPEED
	tryFeedback(fireResult, player, result)
	if hit then
		landHit(player, hit, itemId :: string, "throw")
	end
end

-- Boot options: `options.bow == true` (strict boolean; "true", 1 and absent all stay closed) is the
-- only way to create the BowDraw / BowRelease / BowState / BowShot remotes and listen on the first two (SC-03: no
-- unused client-fireable bow handlers; BowState and BowShot are server to client only).
-- Melee (CombatSwing) and CombatResult are always registered. The first call wins: a later start() returns early and never enables the bow path afterwards.
-- `options.throw == true` (the same strict rule) is the only way to create the SpearThrow remote and SpearShot, which is
-- server to client only; a throw also needs Combat.setThrowProvider.
-- Both optional: `options.owns(player, itemId) -> boolean` = the inventory ledger check of bow and throw (must not
-- yield; default Inventory.has; an error or anything but true refuses), `options.serverNow() -> number` =
-- clock of the replicated draw attribute (bow only).
-- `options.directional = { rules, isDirectional, identity, mobHit?, combo? }` (see the top of the file) is the only way to
-- create the MeleeIntent remote and, with `combo`, ComboIntent; absent = off.
-- options.inFrontCone is required (see the top of this file); everything else is optional.
function Combat.start(options: { [string]: any }?)
	if started then
		return
	end
	assert(
		options ~= nil and type(options.inFrontCone) == "function",
		"Combat.start: options.inFrontCone must be a function"
	)
	started = true
	inFrontCone = options.inFrontCone

	-- Eager so clients can connect at startup (server→client feedback).
	Remotes.event("CombatResult")
	-- For Combat.tellVictim. Created here and not later, because Port.startMovement destroys every remote that appears
	-- during Movement.start and is not on its list.
	Remotes.event("IncomingHit")

	Remotes.event("CombatSwing").OnServerEvent:Connect(function(player)
		onMeleeSwing(player)
	end)
	if options ~= nil and options.owns ~= nil then
		assert(type(options.owns) == "function", "Combat.start: options.owns must be a function")
		ownsItem = options.owns
	end
	if options ~= nil and options.throw == true then
		spearShotRemote = Remotes.event("SpearShot")
		Remotes.event("SpearThrow").OnServerEvent:Connect(function(player, targetPoint)
			onSpearThrow(player, targetPoint)
		end)
	end
	if options ~= nil and options.bow == true then
		if options.serverNow ~= nil then
			assert(type(options.serverNow) == "function", "Combat.start: options.serverNow must be a function")
			serverNow = options.serverNow
		end
		bowStateRemote = Remotes.event("BowState")
		bowShotRemote = Remotes.event("BowShot")
		Remotes.event("BowDraw").OnServerEvent:Connect(function(player)
			onBowDraw(player)
		end)
		Remotes.event("BowRelease").OnServerEvent:Connect(function(player, targetPoint, clientAlpha)
			onBowRelease(player, targetPoint, clientAlpha)
		end)
	end

	if options ~= nil and options.directional ~= nil then
		local given = options.directional
		assert(
			type(given) == "table"
				and type(given.rules) == "table"
				and type(given.isDirectional) == "function"
				and type(given.identity) == "function"
				and (given.mobHit == nil or type(given.mobHit) == "function"),
			"Combat.start: options.directional must be { rules, isDirectional, identity, mobHit?, combo? }"
		)
		local combo = given.combo
		assert(
			combo == nil
				or (
					type(combo) == "table"
					and type(combo.rules) == "table"
					and type(combo.canPay) == "function"
					and type(combo.pay) == "function"
				),
			"Combat.start: options.directional.combo must be { rules, canPay, pay } or nil"
		)
		directional = given
		Remotes.event("MeleeIntent").OnServerEvent:Connect(function(player) -- whatever is sent along is ignored
			onMeleeIntent(player)
		end)
		if combo ~= nil then
			Remotes.event("ComboIntent").OnServerEvent:Connect(function(player)
				onComboIntent(player)
			end)
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		Combat.cancelDraw(player, "left")
		swingSequence[player] = nil
		lastSwings[player] = nil
		comboSequence[player] = nil
		nextComboAt[player] = nil
		lastComboAttempt[player] = nil
		nextSwingAt[player] = nil
		lastShot[player] = nil
		lastDrawRequest[player] = nil
		lastReject[player] = nil
		lastThrowAttempt[player] = nil
	end)
end

return Combat
