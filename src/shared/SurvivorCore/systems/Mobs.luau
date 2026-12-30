--!nonstrict
--[[
	Mobs — server. The shared mob & AI engine (issue #17): the substrate combat (#12), animals (#13)
	and monsters (#14) all build on. A "mob" is the engine's unified, content-free creature contract:

		a Model, tagged "Mob", containing a Humanoid + a PrimaryPart (HumanoidRootPart).

	Because a mob IS a Humanoid, combat damages it EXACTLY like a player (`Humanoid:TakeDamage`),
	its health IS `Humanoid.Health`, and its death IS `Humanoid.Died` — one code path for players and
	mobs. The engine ships ZERO creature content; a creator supplies the rigged model (or the engine
	builds a minimal blocky placeholder), the `Mobs` registry def (health/speed/ranges/faction), and
	the death/spawn juice via `SurvivorCore.Mobs.onReaction`.

	Behavior is chosen by DATA (the def's `faction`):
	  • "hostile" → decided by the brain installed with Mobs.setBrain (Eldoria: EnemyBrain, ADR 0026). This module
	    keeps the body: health, wind-up, damage, death. Without a brain a hostile mob stands still.
	  • "passive" → idle/wander → flee from a near (or attacking) player.
	  • "neutral" → idle/wander only; flees when struck.

	One shared scheduler ticks every active mob at `Config "Mobs".TickRate`. Movement is idiomatic
	`Humanoid:MoveTo` (a creator's rig walks/animates naturally).
	Tuning: the "Mobs" Config section. Started by SurvivorCore.start().
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "SurvivorCore.Mobs is server-only — require it via SurvivorCore.start()")

local Registries = require(script.Parent.Parent.registries)
local Reactions = require(script.Parent.Parent.foundation.Reactions)
local Hooks = require(script.Parent.Parent.foundation.Hooks)
local EventBridge = require(script.Parent.Parent.foundation.EventBridge)
local Assets = require(script.Parent.Parent.foundation.Assets)
local MobsConfig = require(script.Parent.Parent.shared.MobsConfig)
local AttackWindup = require(script.Parent.AttackWindup)
local IncomingDamage = require(script.Parent.IncomingDamage)

local Mobs = {}

local MOB_TAG = "Mob"
local BOUND_ATTR = "_MobBound"
local started = false
local schedulerRunning = false
-- { adopt(model, mind), step(model), struck(model, source), push(model, from, studs, force?), interrupt(model, seconds),
-- forget(model, died) }; see Mobs.setBrain.
local brain: any = nil
-- { launch({ kind, model, from, direction, hit }) -> boolean }; see Mobs.setShots.
local shots: any = nil

-- Asks the brain and returns its answer. A mistake in it must never stop a hit, a death or the loot after it: nil then.
local function think(what: string, ...: any): any
	if brain then
		local ok, answer = pcall(brain[what], ...)
		if ok then
			return answer
		end
		warn(`[SurvivorCore.Mobs] brain.{what} failed: {tostring(answer)}`)
	end
	return nil
end

-- model -> live AI state. The shared scheduler iterates this every tick.
local activeMobs: { [Model]: any } = {}

-- A non-empty number/string attribute, else nil — so "" / 0 fall through to the def / config default.
local function attrOr(model: Instance, name: string): any
	local v = model:GetAttribute(name)
	if v == nil or v == "" or v == 0 then
		return nil
	end
	return v
end

-- Resolve a mob's effective fields: per-instance override attribute › registry def › "Mobs" Config.
-- One merge path, shared by tagged in-world mobs (the `Mob` component) and `Mobs.spawn` alike.
local function resolveMob(model: Model)
	local mobType = tostring(model:GetAttribute("MobType") or model:GetAttribute("_MobType") or model.Name)
	local def = Registries.Mobs.get(mobType) or {}
	local cfg = MobsConfig.get()

	local faction = tostring(attrOr(model, "Faction") or def.faction or "neutral")
	if faction ~= "hostile" and faction ~= "passive" and faction ~= "neutral" then
		faction = "neutral"
	end

	local function num(attr: string, defField: string, cfgField: string): number
		return tonumber(attrOr(model, attr)) or tonumber(def[defField]) or tonumber(cfg[cfgField]) or 0
	end

	return {
		mobType = mobType,
		faction = faction,
		health = tonumber(attrOr(model, "Health")) or tonumber(def.health) or 50,
		walkSpeed = tonumber(attrOr(model, "WalkSpeed")) or tonumber(def.walkSpeed) or 6,
		runSpeed = tonumber(attrOr(model, "RunSpeed")) or tonumber(def.runSpeed) or 14,
		aggroRange = num("AggroRange", "aggroRange", "DefaultAggroRange"),
		leashRange = num("LeashRange", "leashRange", "DefaultLeashRange"),
		attackRange = num("AttackRange", "attackRange", "DefaultAttackRange"),
		attackDamage = num("AttackDamage", "attackDamage", "DefaultAttackDamage"),
		attackCooldown = num("AttackCooldown", "attackCooldown", "DefaultAttackCooldown"),
		-- Attack wind-up (seconds) and the extra reach (studs) a target may gain during it; 0 = instant.
		attackWindup = math.max(
			0,
			tonumber(attrOr(model, "AttackWindup")) or tonumber(def.attackWindup) or 0
		),
		attackReach = math.max(0, tonumber(attrOr(model, "AttackReach")) or tonumber(def.attackReach) or 0),
		wanderRadius = num("WanderRadius", "wanderRadius", "DefaultWanderRadius"),
		-- Carcass (hunting/butchering): blank carcassItem = no carcass on death.
		carcassItem = tostring(attrOr(model, "CarcassItem") or def.carcassItem or ""),
		carcassHp = math.floor(tonumber(attrOr(model, "CarcassHp")) or tonumber(def.carcassHp) or 3),
		carcassTool = tostring(attrOr(model, "CarcassTool") or def.carcassTool or ""),
		carcassYieldMin = math.floor(
			tonumber(attrOr(model, "CarcassYieldMin")) or tonumber(def.carcassYieldMin) or 1
		),
		carcassYieldMax = math.floor(
			tonumber(attrOr(model, "CarcassYieldMax")) or tonumber(def.carcassYieldMax) or 1
		),
		carcassSeconds = tonumber(attrOr(model, "CarcassSeconds"))
			or tonumber(def.carcassSeconds)
			or tonumber(cfg.DefaultCarcassSeconds)
			or 120,
	}
end

-- A minimal, content-free placeholder rig: one upright block (the HumanoidRootPart) + a Humanoid,
-- so the default mob walks via MoveTo with no creator model. Real games supply their own rigged
-- model template under ReplicatedStorage.SurvivorCoreContent.MobModels.<mobType>.
local function buildDefaultRig(name: string, faction: string): Model
	local model = Instance.new("Model")
	model.Name = name

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 3, 1)
	root.Color = if faction == "hostile" then Color3.fromRGB(150, 60, 60) else Color3.fromRGB(120, 130, 90)
	root.Material = Enum.Material.SmoothPlastic
	root.Parent = model

	-- A small "head" for personality (welded, no collision, massless so it doesn't affect movement).
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(1.4, 1.4, 1.4)
	head.Color = root.Color
	head.CanCollide = false
	head.Massless = true
	head.CFrame = root.CFrame * CFrame.new(0, 2, 0)
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = root

	local hum = Instance.new("Humanoid")
	hum.Parent = model

	model.PrimaryPart = root
	return model
end

local function mobRoot(model: Model): BasePart?
	return model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- The nearest LIVE player within `maxDist` of a point (and their root). Mobs only target players.
local function nearestPlayer(pos: Vector3, maxDist: number): (Player?, number, BasePart?)
	local best, bestDist, bestRoot = nil, maxDist, nil
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and root then
			local d = (root.Position - pos).Magnitude
			if d <= bestDist then
				best, bestDist, bestRoot = player, d, root
			end
		end
	end
	return best, bestDist, bestRoot
end

local function moveTo(s: any, pos: Vector3, speed: number)
	if s.humanoid.WalkSpeed ~= speed then
		s.humanoid.WalkSpeed = speed
	end
	s.humanoid:MoveTo(pos)
end

-- Pick a fresh wander destination near spawn (used while idle/unaggroed).
local function wanderPoint(s: any): Vector3
	local r = s.wanderRadius
	local off = Vector3.new(math.random(-r, r), 0, math.random(-r, r))
	return s.spawnPos + off
end

local function playMobAnim(s: any, state: string)
	local animId = Assets.tryGet("MobAnims", s.mobType .. "_" .. state)
	if animId == "" then
		return
	end
	local animator = s.humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if ok and track then
		track:Play()
	end
end

-- Damage the target and fire the `mob:attack` lifecycle (Hooks + Reactions + EventBridge). `direction` only in the
-- directional melee prototype, else nil. `tier` = how strong the blow is (move.tier), for the hook only.
-- `shot` = { source, origin } when an arrow or a bolt hit: where it was released counts, not where the mob stands now.
local function landHit(
	s: any,
	target: Player,
	position: Vector3,
	attackDamage: number,
	direction: string?,
	tier: string?,
	shot: any?
)
	local hum = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	-- Incoming-damage hook (i-frames, shield block, armor): mitigated once, when the hit resolves. `position` is
	-- the victim's; the block arc needs the mob's. The model goes last: the hook may know this very mob (quest guard).
	local root = mobRoot(s.model)
	local source, from = "mob", root and root.Position
	if shot then
		source, from = shot.source, shot.origin
	end
	local dealt = IncomingDamage.apply(target, attackDamage, source, from, direction, s.model, tier)
	if hum and hum.Health > 0 then
		hum:TakeDamage(dealt)
	end
	local ctx = {
		instance = s.model,
		mobType = s.mobType,
		player = target,
		damage = dealt,
		rawDamage = attackDamage,
		position = position,
	}
	Hooks.run("mob:attack", ctx)
	Reactions.run(s.mobType, "attack", ctx)
	EventBridge.fire("mob:attack", target, {
		mob = s.model,
		mobType = s.mobType,
		damage = dealt,
		rawDamage = attackDamage,
	})
end

-- Cancel a pending wind-up (death/removal): the delayed resolution sees a stale token and returns.
local function cancelWindup(s: any)
	s.winding = false
	s.windToken = (s.windToken or 0) + 1
end

-- A blow hits only what is in front: this many degrees, a sweep the whole half circle.
local BLOW_ARC, SWEEP_ARC = 120, 180

-- Whether a blow gets from one root to the other: nothing solid in between, or only something low (a second look
-- 1.5 studs higher). Creatures and characters are no cover.
local function nothingBetween(from: Vector3, to: Vector3): boolean
	local ignore: { Instance } = {}
	for model in activeMobs do
		table.insert(ignore, model)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	params.IgnoreWater = true
	return Workspace:Raycast(from, to - from, params) == nil
		or Workspace:Raycast(from + Vector3.new(0, 1.5, 0), to - from, params) == nil
end

-- Whether a wind-up lands on this player: alive, within attackRange + reach of the mob, in front of it and not behind
-- something solid.
local function lands(s: any, root: BasePart, target: Player, blow: any): (boolean, BasePart?)
	local char = target.Character
	local targetHum = char and char:FindFirstChildOfClass("Humanoid")
	local targetRoot = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local offset = if targetRoot then targetRoot.Position - root.Position else Vector3.zero
	local look = root.CFrame.LookVector
	local inputs: AttackWindup.Inputs = {
		mobAlive = true,
		targetAlive = targetHum ~= nil and targetHum.Health > 0 and targetRoot ~= nil,
		distance = if targetRoot then offset.Magnitude else math.huge,
		attackRange = s.attackRange,
		reach = blow.reach,
		inArc = AttackWindup.inArc(
			look.X,
			look.Z,
			offset.X,
			offset.Z,
			if blow.sweep then SWEEP_ARC else BLOW_ARC
		),
	}
	-- The look through the world only where it can matter.
	if targetRoot and AttackWindup.Decide(inputs) == "land" then
		inputs.clear = nothingBetween(root.Position, targetRoot.Position)
	end
	return AttackWindup.Decide(inputs) == "land", targetRoot
end

-- Resolve a wind-up when its delay ends: land or whiff. Ignored when the token is stale or the mob is dead or
-- removed. A sweep reaches every player in the half circle the mob faces.
local function resolveWindup(s: any, token: number, target: Player, blow: any)
	if s.windToken ~= token then
		return
	end
	s.winding = false
	local model = s.model
	local mobHum = s.humanoid
	local root = mobRoot(model)
	if s.dead or not model.Parent or not mobHum or mobHum.Health <= 0 or not root then
		return
	end
	local landed = false
	for _, victim in if blow.sweep then Players:GetPlayers() else { target } do
		local hit, victimRoot = lands(s, root, victim, blow)
		if hit and victimRoot then
			landed = true
			landHit(s, victim, victimRoot.Position, blow.damage, blow.direction, blow.tier)
		end
	end
	if not landed then
		Hooks.run("mob:whiff", {
			instance = model,
			mobType = s.mobType,
			player = target,
			position = root.Position,
		})
	end
end

-- The end of the wind-up of a move with a `shot`: it is released at where the target stands now and never turns after
-- that. Ignored like a blow when the token is stale (death, interrupt, removal); afterwards the shot no longer needs
-- the mob. Whoever got out of the arc in front of the mob is not aimed at: it goes straight on. The ray of the shot
-- starts inside the body, so it cannot begin behind a wall.
local function releaseShot(s: any, token: number, target: Player, shot: any)
	if s.windToken ~= token then
		return
	end
	s.winding = false
	local root = mobRoot(s.model)
	if s.dead or not s.model.Parent or s.humanoid.Health <= 0 or not root then
		return
	end
	local char = target.Character
	local targetHum = char and char:FindFirstChildOfClass("Humanoid")
	local targetRoot = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local origin = root.Position + Vector3.new(0, 1, 0)
	local released = false
	if targetHum and targetHum.Health > 0 and targetRoot then
		local look, aim = root.CFrame.LookVector, targetRoot.Position - origin
		if not AttackWindup.inArc(look.X, look.Z, aim.X, aim.Z, BLOW_ARC) then
			aim = look
		end
		released = shots.launch({
			kind = shot.kind,
			model = s.model,
			from = origin,
			direction = aim,
			hit = function(player: Player, position: Vector3, source: string)
				landHit(s, player, position, shot.damage, nil, nil, { source = source, origin = origin })
			end,
		})
	end
	if not released then
		Hooks.run("mob:whiff", {
			instance = s.model,
			mobType = s.mobType,
			player = target,
			position = root.Position,
		})
	end
end

-- What the clients may know of a move. A feint looks like an ordinary strike, the fake and the real blow after it.
local function shownMove(id: any): string?
	if id == "feint" then
		return "strike"
	end
	return if type(id) == "string" then id else nil
end

-- Turns to the target (unless `keepFacing`) and shows the beginning of a blow (`mob:windup`). With a `direction` the
-- clients also get it and then its own stamp (EldoriaAttackDirection); the port's stamp exists on some rigs only.
local function windUp(
	s: any,
	target: Player,
	targetRoot: BasePart,
	windup: number,
	moveId: any,
	keepFacing: boolean?,
	direction: string?
)
	local root = mobRoot(s.model)
	if root and not keepFacing then
		-- Face the target horizontally; skip when the horizontal delta is tiny (NaN guard).
		local tx, tz = targetRoot.Position.X, targetRoot.Position.Z
		local flat = Vector3.new(tx - root.Position.X, 0, tz - root.Position.Z)
		if flat.Magnitude >= 0.1 then
			root.CFrame = CFrame.lookAt(root.Position, Vector3.new(tx, root.Position.Y, tz))
		end
	end
	s.model:SetAttribute("AttackWindup", windup) -- the client animation lasts as long as the wind-up
	s.model:SetAttribute("AttackMove", shownMove(moveId)) -- before the hook, which stamps the blow
	if direction ~= nil then
		s.model:SetAttribute("AttackDirection", direction)
		s.model:SetAttribute("AttackDirectionStamp", Workspace:GetServerTimeNow())
	end
	playMobAnim(s, "attack")
	Hooks.run("mob:windup", {
		instance = s.model,
		mobType = s.mobType,
		player = target,
		windup = windup,
		position = if root then root.Position else targetRoot.Position,
	})
end

local function strikeTarget(model: Model, target: Player): (any, BasePart?)
	local s = activeMobs[model]
	local char = target.Character
	local targetRoot = char and char:FindFirstChild("HumanoidRootPart")
	if not s or s.dead or s.winding or not targetRoot then
		return nil, nil
	end
	return s, targetRoot :: BasePart
end

-- For the brain: one blow at a player. move = { id?, windup?, reach?, damage (factor), sweep?, dash?, tier? }; a missing value
-- is the mob type's own. After a dash it does not turn to the target any more. The blow resolves after the wind-up via task.delay (land -> `mob:attack`, else `mob:whiff`).
-- direction: where the blow comes from, only in the directional melee prototype. False when the mob cannot strike now.
-- move.shot ("arrow", "bolt"): nothing is hit at the end of the wind-up, the shot is released (Mobs.setShots, else false).
function Mobs.strike(model: Model, target: Player, move: any, direction: string?): boolean
	local s, targetRoot = strikeTarget(model, target)
	if not s or not targetRoot or (move.shot and not shots) then
		return false
	end
	local windup = math.max(move.windup or s.attackWindup, 0.05)
	s.winding = true
	local token = (s.windToken or 0) + 1
	s.windToken = token
	windUp(s, target, targetRoot, windup, move.id, move.dash ~= nil, direction)
	local damage = math.max(1, math.round(s.attackDamage * (move.damage or 1)))
	if move.shot then
		task.delay(windup, releaseShot, s, token, target, { kind = move.shot, damage = damage })
		return true
	end
	task.delay(windup, resolveWindup, s, token, target, {
		reach = move.reach or s.attackReach,
		damage = damage,
		sweep = move.sweep == true,
		direction = direction,
		tier = move.tier,
	})
	return true
end

-- For the brain: only the beginning of a blow; nothing resolves.
function Mobs.feint(model: Model, target: Player, windup: number, direction: string?)
	local s, targetRoot = strikeTarget(model, target)
	if s and targetRoot then
		windUp(s, target, targetRoot, windup, "feint", nil, direction)
	end
end

function Mobs.isStriking(model: Model): boolean
	local s = activeMobs[model]
	return s ~= nil and s.winding == true
end

-- One FSM tick for one mob. Behavior profile is chosen by faction (data), not by subclassing.
local function step(s: any)
	local root = mobRoot(s.model)
	if not root then
		return
	end
	if s.faction == "hostile" then
		think("step", s.model)
		return
	end
	local pos = root.Position
	local player, dist, targetRoot = nearestPlayer(pos, math.max(s.aggroRange, 1))

	if s.faction == "passive" then
		local threatened = player ~= nil and (dist <= s.aggroRange or os.clock() < (s.fleeUntil or 0))
		if threatened then
			s.current = "flee"
			local away = (pos - targetRoot.Position)
			away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(0, 0, 1)
			moveTo(s, pos + away * 16, s.runSpeed)
			return
		end
	else
		-- neutral: flee briefly only if recently struck, else just wander.
		if os.clock() < (s.fleeUntil or 0) and targetRoot then
			local away = (pos - targetRoot.Position)
			away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(0, 0, 1)
			moveTo(s, pos + away * 12, s.runSpeed)
			return
		end
	end

	-- Idle / wander (shared by every faction when not engaged).
	if os.clock() >= (s.wanderUntil or 0) then
		if s.current == "wander" then
			s.current = "idle"
			s.wanderUntil = os.clock() + math.random(2, 5)
		else
			s.current = "wander"
			s.wanderUntil = os.clock() + math.random(3, 6)
			moveTo(s, wanderPoint(s), s.walkSpeed)
		end
	end
end

-- Hunting/butchering (#13): a slain mob whose def sets carcassItem leaves a CARCASS — a tagged
-- `Gatherable` node, so butchering reuses the whole harvesting pipeline (knife gate, per-hit
-- yields, HP bar, gather:* hooks, counters). Reactions key on "<mobType>_carcass".
local function spawnCarcass(s: any, position: Vector3)
	-- Prefer a creator template; strip the clone of any bound/stashed state (a template saved from
	-- a live Gatherable would otherwise never bind, or spawn half-butchered).
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local content = ReplicatedStorage:FindFirstChild("SurvivorCoreContent")
	local templates = content and content:FindFirstChild("Carcasses")
	local template = templates and templates:FindFirstChild(s.mobType)

	local carcass: Instance
	if template and template:IsA("PVInstance") then
		carcass = template:Clone()
		carcass:SetAttribute("_scBound", nil)
		for attr in carcass:GetAttributes() do
			if string.sub(attr, 1, 1) == "_" then
				carcass:SetAttribute(attr, nil)
			end
		end
	else
		local part = Instance.new("Part")
		part.Name = s.mobType .. "_carcass"
		part.Size = Vector3.new(3, 1, 1.6) -- a low, lying body shape
		part.Color = Color3.fromRGB(115, 62, 52)
		part.Material = Enum.Material.SmoothPlastic
		carcass = part
	end

	-- Rest the carcass on the ground below the death position (mid-air deaths clamp down).
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { s.model, carcass }
	local hit = Workspace:Raycast(position + Vector3.new(0, 2, 0), Vector3.new(0, -60, 0), params)
	local groundY = if hit then hit.Position.Y else position.Y
	local height = if carcass:IsA("BasePart") then carcass.Size.Y else 1
	(carcass :: PVInstance):PivotTo(CFrame.new(position.X, groundY + height / 2 + 0.05, position.Z))
	for _, p in carcass:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
		end
	end
	if carcass:IsA("BasePart") then
		carcass.Anchored = true
	end

	-- ALL attributes before the tag — the Gatherable component binds synchronously on tag-added.
	carcass:SetAttribute("Resource", s.mobType .. "_carcass") -- reaction/prompt key (no def needed)
	carcass:SetAttribute("ItemId", s.carcassItem)
	carcass:SetAttribute("HP", s.carcassHp)
	carcass:SetAttribute("RequireTool", s.carcassTool)
	carcass:SetAttribute("YieldMin", s.carcassYieldMin)
	carcass:SetAttribute("YieldMax", s.carcassYieldMax)
	carcass:SetAttribute("Interaction", "prompt")
	carcass:SetAttribute("PromptText", "Butcher")
	carcass:SetAttribute("PromptObject", s.mobType .. " carcass")
	carcass:SetAttribute("DestroyOnDeplete", true)
	CollectionService:AddTag(carcass, "Gatherable")
	-- NEVER parent to the mob model — the CorpseSeconds cleanup would destroy it too.
	carcass.Parent = Workspace

	if s.carcassSeconds > 0 then
		task.delay(s.carcassSeconds, function()
			if carcass.Parent then
				carcass:Destroy()
			end
		end)
	end
	return carcass
end

-- The mob died: fire the lifecycle (Hooks + per-type Reactions + EventBridge), let a death reaction
-- transform the body, then clean up — and respawn if requested.
local function onDied(s: any)
	if s.dead then
		return
	end
	s.dead = true
	s.current = "dead"
	cancelWindup(s)
	activeMobs[s.model] = nil
	think("forget", s.model, true)

	local root = mobRoot(s.model)
	local ctx = {
		instance = s.model,
		mobType = s.mobType,
		killer = s.lastDamageBy,
		position = root and root.Position or nil,
	}
	Hooks.run("mob:died", ctx)
	Reactions.run(s.mobType, "died", ctx)
	EventBridge.fire("mob:died", s.lastDamageBy, { mob = s.model, mobType = s.mobType })

	-- Leave a butcherable carcass (hunting) when the def asks for one.
	if s.carcassItem ~= "" and ctx.position then
		local ok, err = pcall(spawnCarcass, s, ctx.position)
		if not ok then
			warn(`[SurvivorCore.Mobs] carcass spawn failed for '{s.mobType}': {tostring(err)}`)
		end
	end

	local corpse = tonumber(MobsConfig.get().CorpseSeconds) or 5
	local model = s.model
	task.delay(corpse, function()
		if model and model.Parent then
			model:Destroy()
		end
	end)

	if s.respawn and s.respawnSeconds > 0 and s.spawnCFrame then
		local mobType, cf, seconds, respawn = s.mobType, s.spawnCFrame, s.respawnSeconds, true
		task.delay(seconds, function()
			Mobs.spawn(mobType, cf, { respawn = respawn, respawnSeconds = seconds })
		end)
	end
end

-- One shared scheduler ticks every active mob. Started lazily on the first adopt (so the engine
-- works whether mobs are placed in-world before start() or spawned after it).
local function ensureScheduler()
	if schedulerRunning then
		return
	end
	schedulerRunning = true
	task.spawn(function()
		while true do
			local tickRate = tonumber(MobsConfig.get().TickRate) or 0.2
			task.wait(tickRate)
			for model, s in activeMobs do
				if model.Parent and not s.dead then
					local ok, err = pcall(step, s)
					if not ok then
						warn(`[SurvivorCore.Mobs] '{s.mobType}' AI error: {tostring(err)}`)
					end
				elseif not model.Parent then
					cancelWindup(s)
					activeMobs[model] = nil
					think("forget", model, false)
				end
			end
		end
	end)
end

-- Bring a Model (tagged "Mob", with a Humanoid + PrimaryPart) under engine AI control. Idempotent —
-- safe to call from both the `Mob` component's onSetup and `Mobs.spawn`. Returns the live state.
-- mind: what the brain should know about this mob, handed on as it is.
function Mobs.adopt(model: Model, mind: any?): any?
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return nil
	end
	if model:GetAttribute(BOUND_ATTR) then
		return activeMobs[model]
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	local root = mobRoot(model)
	if not hum or not root then
		warn(`[SurvivorCore.Mobs] '{model:GetFullName()}' needs a Humanoid + PrimaryPart to be a mob`)
		return nil
	end

	local r = resolveMob(model)
	hum.MaxHealth = r.health
	hum.Health = r.health
	hum.WalkSpeed = r.walkSpeed

	local s: any = {
		model = model,
		humanoid = hum,
		mobType = r.mobType,
		faction = r.faction,
		walkSpeed = r.walkSpeed,
		runSpeed = r.runSpeed,
		aggroRange = r.aggroRange,
		leashRange = r.leashRange,
		attackRange = r.attackRange,
		attackDamage = r.attackDamage,
		attackCooldown = r.attackCooldown,
		attackWindup = r.attackWindup,
		attackReach = r.attackReach,
		winding = false,
		windToken = 0,
		wanderRadius = r.wanderRadius,
		carcassItem = r.carcassItem,
		carcassHp = r.carcassHp,
		carcassTool = r.carcassTool,
		carcassYieldMin = r.carcassYieldMin,
		carcassYieldMax = r.carcassYieldMax,
		carcassSeconds = r.carcassSeconds,
		spawnPos = root.Position,
		spawnCFrame = model:GetPivot(),
		current = "idle",
		lastAttack = 0,
		lastDamageBy = nil,
		dead = false,
		respawn = false,
		respawnSeconds = tonumber(MobsConfig.get().RespawnSeconds) or 0,
	}

	model:SetAttribute(BOUND_ATTR, true)
	model:SetAttribute("_MobType", r.mobType)
	activeMobs[model] = s
	if s.faction == "hostile" then
		think("adopt", model, mind)
	end
	ensureScheduler()

	hum.Died:Once(function()
		onDied(s)
	end)

	local ctx = { instance = model, mobType = r.mobType, position = root.Position }
	Hooks.run("mob:spawned", ctx)
	Reactions.run(r.mobType, "spawned", ctx)
	return s
end

-- Spawn a mob of `mobType` at a CFrame. Clones a creator template
-- (ReplicatedStorage.SurvivorCoreContent.MobModels.<mobType>) if present, else builds a placeholder.
-- opts.respawn = true re-spawns it (after opts.respawnSeconds, default config) when it dies.
function Mobs.spawn(mobType: string, cframe: CFrame, opts: { [string]: any }?): Model?
	local o: { [string]: any } = opts or {}
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local content = ReplicatedStorage:FindFirstChild("SurvivorCoreContent")
	local models = content and content:FindFirstChild("MobModels")
	local template = models and models:FindFirstChild(mobType)

	local def = Registries.Mobs.get(mobType) or {}
	local faction = tostring(def.faction or "neutral")

	local model: Model
	if template and template:IsA("Model") then
		model = template:Clone()
	else
		model = buildDefaultRig(mobType, faction)
	end
	model.Name = mobType
	model:SetAttribute("MobType", mobType)
	model:PivotTo(cframe)
	CollectionService:AddTag(model, MOB_TAG)
	model.Parent = Workspace

	local s = Mobs.adopt(model)
	if s then
		s.respawn = o.respawn == true
		s.respawnSeconds = tonumber(o.respawnSeconds) or s.respawnSeconds
		s.spawnCFrame = cframe
	end
	return model
end

-- Apply combat (or scripted) damage to a mob: damage its Humanoid (death is handled by Humanoid.Died)
-- and record the attacker for kill attribution + the `mob:hit` reaction. Called by the Combat system.
function Mobs.damage(model: Model, amount: number, source: Player?): boolean
	local s = activeMobs[model]
	local hum = model and model:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return false
	end
	if s then
		s.lastDamageBy = source
		-- A struck passive/neutral mob flees for a few seconds even if the player then backs off.
		s.fleeUntil = os.clock() + 5
		local ctx = {
			instance = model,
			mobType = s.mobType,
			player = source,
			damage = amount,
			hpLeft = math.max(0, hum.Health - amount),
		}
		think("struck", model, source)
		Hooks.run("mob:hit", ctx)
		Reactions.run(s.mobType, "hit", ctx)
	end
	hum:TakeDamage(amount)
	return true
end

-- Pushes a living hostile mob away from a point (Eldoria knockback). Whether and how far is the brain's decision; other
-- mobs have no brain and stay where they are. True only when it really was pushed; a mistake of the brain is false.
-- force = true: also within the immunity after the last push (last blow of a combo).
function Mobs.push(model: Model, from: Vector3, studs: number, force: boolean?): boolean
	local s = activeMobs[model]
	if not s or s.dead or s.faction ~= "hostile" or s.humanoid.Health <= 0 then
		return false
	end
	return think("push", model, from, studs, force == true) == true
end

-- Breaks off what a living hostile mob is doing and holds it for `seconds` (a blow of a player's combo, directional melee
-- prototype). The brain decides; a boss is never interrupted, and mobs without a brain are not held. A wind-up never
-- lands then, and AttackCancelStamp (server time) tells the clients to drop every blow stamped up to it. AttackStamp
-- stays: changing it would show and sound like a new blow.
function Mobs.interrupt(model: Model, seconds: number): boolean
	local s = activeMobs[model]
	if not s or s.dead or s.faction ~= "hostile" or s.humanoid.Health <= 0 then
		return false
	end
	if think("interrupt", model, seconds) ~= true then
		return false
	end
	cancelWindup(s)
	for _, name in { "AttackWindup", "AttackMove", "AttackDirection", "AttackDirectionStamp" } do
		model:SetAttribute(name, nil)
	end
	model:SetAttribute("AttackCancelStamp", Workspace:GetServerTimeNow())
	return true
end

-- True if an instance is (part of) a live engine mob — used by Combat target selection.
function Mobs.isMob(model: Instance?): boolean
	return model ~= nil and model:IsA("Model") and activeMobs[model] ~= nil
end

function Mobs.getActive(): { Model }
	local out = {}
	for model in activeMobs do
		table.insert(out, model)
	end
	return out
end

-- Installs the mind of hostile mobs; before the first adopt. No call of it may yield.
function Mobs.setBrain(newBrain: any)
	brain = newBrain
end

-- Installs what lets mobs shoot (Eldoria: EnemyShots). launch may not yield; it calls hit(player, position, source) at
-- most once per shot. Without it no mob shoots.
function Mobs.setShots(newShots: any)
	shots = newShots
end

function Mobs.start(_options: { [string]: any }?)
	if started then
		return
	end
	started = true
	ensureScheduler()
end

return Mobs
