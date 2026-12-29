--!strict
-- Pure table spell id -> context of SpellFxSpells.playSpell for the Studio-only cast preview. Every receiving client
-- builds the context from the broadcast and from what it sees of the caster. No services, no raycasts: the caller
-- resolves the facts. Without the facts a spell needs (caster streamed out) build returns nil: nothing is shown.
-- See docs/FX-KIT.md ("Spell set", "Cast preview").

local SpellCatalog = require(script.Parent.SpellCatalog)
local SpellFxLogic = require(script.Parent.SpellFxLogic)

export type Facts = {
	owner: number, -- UserId of the caster (effect budget)
	seed: number,
	aim: Vector3,
	tool: any?, -- the held Tool when it has a tip; followed by the effect
	tip: Vector3?, -- tip of the Tool, else a point at the caster; nil without a caster
	body: any?, -- HumanoidRootPart of the caster
	feet: any?, -- what a ground anchor follows: the character Model with a PrimaryPart, else the root
	feetY: number?, -- height of the ground under the caster
	groundY: number?, -- height of the ground close under the aim point
	ally: { part: any, position: Vector3 }?, -- another player at the aim point
	allies: { any }?, -- feet of other players near the caster, nearest first
}

local SpellCastContexts = {}

SpellCastContexts.MIN_SHOT = 3 -- studs from the tip; a nearer target has no visible flight or beam
SpellCastContexts.MARGIN = 1 -- studs inside the validator's limits (float noise, a tip that moves on)
SpellCastContexts.STORM_LEG = 24 -- studs per bolt leg
SpellCastContexts.STORM_SWAY = 3 -- studs an inner bolt point stands beside the line
SpellCastContexts.GROUND_STEP = 6 -- greatest height between the caster's ground and the target's

-- The aim point moved along the line from the tip into MIN_SHOT .. maxRange - MARGIN.
local function reach(tip: Vector3, aim: Vector3, maxRange: number): Vector3
	local offset = aim - tip
	local distance = offset.Magnitude
	if distance < 1e-3 then
		return tip + Vector3.new(0, 0, -SpellCastContexts.MIN_SHOT)
	end
	local wanted = math.clamp(distance, SpellCastContexts.MIN_SHOT, maxRange - SpellCastContexts.MARGIN)
	return if wanted == distance then aim else tip + offset * (wanted / distance)
end

-- The optional context.groundY of EVERY spell, one rule (SpellFxLogic.groundHeight: at most 2 studs over the target's own
-- height and at most GROUND_STEP from the caster's ground). When the two grounds differ too much it is left out: the rig
-- plays without a ground (rings at the staff tip, no scorch). The ground under the aim point serves spells that act at
-- the aim; spells that act on the caster's own feet use feetY.
local function withGround(context: any, ground: number?, targetY: number?, casterY: number?): any
	if context ~= nil and targetY ~= nil then
		context.groundY = SpellFxLogic.groundHeight(ground, targetY, casterY, SpellCastContexts.GROUND_STEP)
	end
	return context
end

local function atAim(context: any, facts: Facts, targetY: number?): any
	return withGround(context, facts.groundY, targetY, facts.feetY)
end

local function atFeet(context: any, facts: Facts): any
	local tip = facts.tip
	return withGround(context, facts.feetY, if tip ~= nil then tip.Y else facts.feetY, nil)
end

local function shot(facts: Facts, maxRange: number): any
	if facts.tip == nil then
		return nil
	end
	local to = reach(facts.tip, facts.aim, maxRange)
	return atAim({ from = facts.tool or facts.tip, to = to }, facts, to.Y)
end

local function onGround(facts: Facts): any
	return atAim({ center = facts.aim, from = facts.tool or facts.tip }, facts, facts.aim.Y)
end

local function onBody(facts: Facts): any
	return if facts.body ~= nil
		then atFeet({ target = facts.body, from = facts.tool or facts.tip }, facts)
		else nil
end

-- Up to maxPoints hops from the tip to the target; inner hops sway left and right (same for every client: seed).
local function stormPoints(facts: Facts, tip: Vector3, maxRange: number): { Vector3 }
	local target = reach(tip, facts.aim, maxRange - SpellCastContexts.STORM_SWAY)
	local offset = target - tip
	local count = math.clamp(
		math.ceil(offset.Magnitude / SpellCastContexts.STORM_LEG),
		1,
		SpellCatalog.limits.maxPoints
	)
	local flat = Vector3.new(-offset.Z, 0, offset.X)
	local side = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(1, 0, 0)
	local sign = if facts.seed % 2 == 0 then 1 else -1
	local points = {}
	for index = 1, count - 1 do
		local sway = side * (SpellCastContexts.STORM_SWAY * sign)
		table.insert(points, tip + offset * (index / count) + sway)
		sign = -sign
	end
	table.insert(points, target)
	return points
end

SpellCastContexts.BUILD = table.freeze({
	-- One height serves the rune rings at the caster and the scorch at the target (ember_lance and moon_crescent).
	ember_lance = function(facts: Facts, params: any): any
		return shot(facts, params.maxRange)
	end,
	moon_crescent = function(facts: Facts, params: any): any
		return shot(facts, params.maxRange)
	end,
	storm_thread = function(facts: Facts, params: any): any
		if facts.tip == nil then
			return nil
		end
		local points = stormPoints(facts, facts.tip, params.reach)
		return atAim({ from = facts.tool or facts.tip, points = points }, facts, points[#points].Y)
	end,
	light_thread = function(facts: Facts, params: any): any
		local tip = facts.tip
		if tip == nil then
			return nil
		end
		local ally = facts.ally
		local target: any = nil
		local targetY: number? = nil
		if ally ~= nil then
			local distance = (ally.position - tip).Magnitude
			if
				distance >= SpellCastContexts.MIN_SHOT
				and distance <= params.maxRange - SpellCastContexts.MARGIN
			then
				target = ally.part
				targetY = ally.position.Y
			end
		end
		local to: any = if target ~= nil then nil else reach(tip, facts.aim, params.maxRange)
		return atAim(
			{ from = facts.tool or tip, target = target or to },
			facts,
			if target ~= nil then targetY else to.Y
		)
	end,
	shard_rain = onGround,
	thorn_grasp = onGround,
	rime_ring = onGround,
	leaf_wall = onGround,
	silver_pool = onGround,
	prism_ward = onBody,
	bark_mantle = onBody,
	dew_blessing = function(facts: Facts): any
		return if facts.feet ~= nil
			then atFeet({ target = facts.feet, from = facts.tool or facts.tip }, facts)
			else nil
	end,
	grove_bloom = function(facts: Facts): any
		if facts.feet == nil then
			return nil
		end
		local targets = { facts.feet }
		for _, ally in ipairs(facts.allies or {}) do
			if #targets < SpellCatalog.limits.maxTargets then
				table.insert(targets, ally)
			end
		end
		return atFeet({ targets = targets, from = facts.tool or facts.tip }, facts)
	end,
}) :: { [string]: (Facts, any) -> any }

-- The context for playSpell, or nil when the spell is unknown or cannot be shown.
function SpellCastContexts.build(spellId: string, facts: Facts): any
	local builder = SpellCastContexts.BUILD[spellId]
	local spell = SpellCatalog.spells[spellId]
	local context = if builder and spell then builder(facts, spell.params) else nil
	if context == nil then
		return nil
	end
	context.owner = facts.owner
	context.seed = facts.seed
	return context
end

return table.freeze(SpellCastContexts)
