--!strict
-- Central registry of stable animation ids (pure; the only Roblox access is the optional default clip loader, which
-- is wrapped in pcall). Presentation only: nothing here decides gameplay.
--
-- An entry maps a stable id ("harvest.chop") to a procedural clip module in AnimationClips/ (keyframe format of
-- PoseSample: { markers = { [name] = seconds }, keyframes = { { time, poses, easing, direction, neutral } } }), with
-- priority (layer order on the CharacterJointWriter), loop, marker names and weapon type/category.
-- robloxAssetId is nil on purpose: no clip is uploaded. NOTE for later: a native AnimationTrack played by its owner
-- replicates to the other clients, joint Transforms written by the client do not, so a clip with an asset id would be
-- played by the owner only and every other client would still run the procedural clip.
--
-- Harvest cue: the server (Port.announceHarvest) sets the character attributes HARVEST_TYPE_ATTRIBUTE (item type of the
-- node, node attribute _Resource) and then HARVEST_SEQ_ATTRIBUTE (counter). The names are mirrored in the Port (it does
-- not require this module); tests/shared/AnimationRegistryCases.luau guards that both agree.

export type Entry = {
	id: string,
	clip: string, -- module name in AnimationClips
	robloxAssetId: string?,
	priority: number, -- CharacterJointWriter layer order
	loop: boolean,
	markers: { string },
	category: string,
	weaponType: string?,
	speed: number?, -- studs per second of a movement loop (root travel of the root-motion twin x scale / duration); nil otherwise
}

local AnimationRegistry = {}

AnimationRegistry.HARVEST_TYPE_ATTRIBUTE = "EldoriaHarvestType"
AnimationRegistry.HARVEST_SEQ_ATTRIBUTE = "EldoriaHarvestSeq"
AnimationRegistry.HARVEST_FALLBACK = "harvest.gather"
AnimationRegistry.HARVEST_PRIORITY = 80 -- over the movement poses (50), under melee, bow and throw (100)
AnimationRegistry.MOVEMENT_PRIORITY = 35 -- lowest layer (MovementClips.ORDER), under the race guard (40)
AnimationRegistry.COMBAT_PRIORITY = 100 -- the melee layer; MeleeAnimator plays the KayKit combat.* cuts through CombatClips
-- combat.sword* and combo.sword (UAL2, sword grip) are data only so far. A combo numbers its markers per damaging strike.
-- PROVISIONAL: the shield clips are full-body (UAL2), so at the melee layer they would override the whole pose. Real
-- value and a left-arm-only mask are decided when the shield playback is wired in; nothing plays them yet.
AnimationRegistry.SHIELD_PRIORITY = 90
-- Enemy loops share MOVEMENT_PRIORITY; enemy attack and hit lie over them. Impact is a visual cue, never a damage time.
AnimationRegistry.ENEMY_ACTION_PRIORITY = 100
-- PROVISIONAL, like SHIELD_PRIORITY: the reaction.* and attack.* clips are full-body and nothing plays them yet. A hit,
-- knockback or get-up must win over every other layer when it is wired in; the value is decided then.
AnimationRegistry.REACTION_PRIORITY = 110
-- Server hits come every ~0.45 s but clips are longer. A cue with a DIFFERENT harvest id restarts at once; a cue with
-- the SAME id is ignored until the running clip reached this fraction of its duration (then it restarts).
AnimationRegistry.RESTART_FRACTION = 0.9
AnimationRegistry.BLEND_IN = 0.08 -- seconds, weight 0 -> 1 at the start of a run
AnimationRegistry.BLEND_OUT = 0.12 -- seconds, weight 1 -> 0 before the end of a run

local entries: { [string]: Entry } = {
	["harvest.chop"] = {
		id = "harvest.chop",
		clip = "HarvestChop",
		robloxAssetId = nil,
		priority = AnimationRegistry.HARVEST_PRIORITY,
		loop = false,
		markers = { "GatheringImpact", "End" },
		category = "harvest",
		weaponType = "axe",
	},
	["harvest.mine"] = {
		id = "harvest.mine",
		clip = "HarvestMine",
		robloxAssetId = nil,
		priority = AnimationRegistry.HARVEST_PRIORITY,
		loop = false,
		markers = { "GatheringImpact", "End" },
		category = "harvest",
		weaponType = "pickaxe",
	},
	["harvest.gather"] = {
		id = "harvest.gather",
		clip = "HarvestGather",
		robloxAssetId = nil,
		priority = AnimationRegistry.HARVEST_PRIORITY,
		loop = false,
		markers = { "GatheringImpact", "End" },
		category = "harvest",
		weaponType = nil,
	},
	["movement.idle"] = {
		id = "movement.idle",
		clip = "MovementIdle",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
		speed = 0,
	},
	["movement.walk"] = {
		id = "movement.walk",
		clip = "MovementWalk",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
		speed = 2.055,
	},
	["movement.jog"] = {
		id = "movement.jog",
		clip = "MovementJog",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
		speed = 11.293,
	},
	["movement.sprint"] = {
		id = "movement.sprint",
		clip = "MovementSprint",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
		speed = 17.392,
	},
	["movement.jumpStart"] = {
		id = "movement.jumpStart",
		clip = "MovementJumpStart",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
	},
	["movement.fall"] = {
		id = "movement.fall",
		clip = "MovementFall",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
		speed = 0,
	},
	["movement.land"] = {
		id = "movement.land",
		clip = "MovementLand",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "movement",
		weaponType = nil,
	},
	["combat.chop"] = {
		id = "combat.chop",
		clip = "CombatChop",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = { "TrailOn", "Hit", "TrailOff", "End" },
		category = "combat",
		weaponType = "sword",
	},
	["combat.sliceDiagonal"] = {
		id = "combat.sliceDiagonal",
		clip = "CombatSliceDiagonal",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = { "TrailOn", "Hit", "TrailOff", "End" },
		category = "combat",
		weaponType = "sword",
	},
	["combat.sliceHorizontal"] = {
		id = "combat.sliceHorizontal",
		clip = "CombatSliceHorizontal",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = { "TrailOn", "Hit", "TrailOff", "End" },
		category = "combat",
		weaponType = "sword",
	},
	["combat.swordRight"] = {
		id = "combat.swordRight",
		clip = "CombatSwordRight",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = { "TrailOn", "Hit", "TrailOff", "End" },
		category = "combat",
		weaponType = "sword",
	},
	["combat.swordLeft"] = {
		id = "combat.swordLeft",
		clip = "CombatSwordLeft",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = { "TrailOn", "Hit", "TrailOff", "End" },
		category = "combat",
		weaponType = "sword",
	},
	["combat.swordOverhead"] = {
		id = "combat.swordOverhead",
		clip = "CombatSwordOverhead",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = { "TrailOn", "Hit", "TrailOff", "End" },
		category = "combat",
		weaponType = "sword",
	},
	["combo.sword"] = {
		id = "combo.sword",
		clip = "ComboSword",
		robloxAssetId = nil,
		priority = AnimationRegistry.COMBAT_PRIORITY,
		loop = false,
		markers = {
			"TrailOn1",
			"Hit1",
			"TrailOff1",
			"TrailOn2",
			"Hit2",
			"TrailOff2",
			"TrailOn3",
			"Hit3",
			"TrailOff3",
			"End",
		},
		category = "combo",
		weaponType = "sword",
	},
	["shield.idle"] = {
		id = "shield.idle",
		clip = "ShieldIdle",
		robloxAssetId = nil,
		priority = AnimationRegistry.SHIELD_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "shield",
		weaponType = "shield",
	},
	["shield.hit"] = {
		id = "shield.hit",
		clip = "ShieldHit",
		robloxAssetId = nil,
		priority = AnimationRegistry.SHIELD_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "shield",
		weaponType = "shield",
	},
	["enemy.zombieIdle"] = {
		id = "enemy.zombieIdle",
		clip = "EnemyZombieIdle",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "enemy",
		weaponType = nil,
		speed = 0,
	},
	["enemy.zombieWalk"] = {
		id = "enemy.zombieWalk",
		clip = "EnemyZombieWalk",
		robloxAssetId = nil,
		priority = AnimationRegistry.MOVEMENT_PRIORITY,
		loop = true,
		markers = { "End" },
		category = "enemy",
		weaponType = nil,
		speed = 2.213,
	},
	["enemy.zombieAttack"] = {
		id = "enemy.zombieAttack",
		clip = "EnemyZombieAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.attack"] = {
		id = "enemy.attack",
		clip = "EnemyAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.jabAttack"] = {
		id = "enemy.jabAttack",
		clip = "EnemyJabAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.crossAttack"] = {
		id = "enemy.crossAttack",
		clip = "EnemyCrossAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.slashAttack"] = {
		id = "enemy.slashAttack",
		clip = "EnemySlashAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.hookAttack"] = {
		id = "enemy.hookAttack",
		clip = "EnemyHookAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.backhandAttack"] = {
		id = "enemy.backhandAttack",
		clip = "EnemyBackhandAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.overheadAttack"] = {
		id = "enemy.overheadAttack",
		clip = "EnemyOverheadAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.smashAttack"] = {
		id = "enemy.smashAttack",
		clip = "EnemySmashAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.sweepAttack"] = {
		id = "enemy.sweepAttack",
		clip = "EnemySweepAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.bowAttack"] = {
		id = "enemy.bowAttack",
		clip = "EnemyBowAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.spellAttack"] = {
		id = "enemy.spellAttack",
		clip = "EnemySpellAttack",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "enemy",
		weaponType = nil,
	},
	["enemy.hit"] = {
		id = "enemy.hit",
		clip = "EnemyHit",
		robloxAssetId = nil,
		priority = AnimationRegistry.ENEMY_ACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "enemy",
		weaponType = nil,
	},
	["reaction.hitChest"] = {
		id = "reaction.hitChest",
		clip = "ReactionHitChest",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "reaction",
		weaponType = nil,
	},
	["reaction.hitHead"] = {
		id = "reaction.hitHead",
		clip = "ReactionHitHead",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "reaction",
		weaponType = nil,
	},
	["reaction.knockback"] = {
		id = "reaction.knockback",
		clip = "ReactionKnockback",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "reaction",
		weaponType = nil,
	},
	["reaction.getUp"] = {
		id = "reaction.getUp",
		clip = "ReactionGetUp",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "reaction",
		weaponType = nil,
	},
	["reaction.shieldBreak"] = {
		id = "reaction.shieldBreak",
		clip = "ReactionShieldBreak",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "reaction",
		weaponType = "shield",
	},
	["reaction.swordBlock"] = {
		id = "reaction.swordBlock",
		clip = "ReactionSwordBlock",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "reaction",
		weaponType = "sword",
	},
	["attack.swordA"] = {
		id = "attack.swordA",
		clip = "AttackSwordA",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "attack",
		weaponType = "sword",
	},
	["attack.swordARec"] = {
		id = "attack.swordARec",
		clip = "AttackSwordARec",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "attack",
		weaponType = "sword",
	},
	["attack.swordB"] = {
		id = "attack.swordB",
		clip = "AttackSwordB",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "attack",
		weaponType = "sword",
	},
	["attack.swordBRec"] = {
		id = "attack.swordBRec",
		clip = "AttackSwordBRec",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "End" },
		category = "attack",
		weaponType = "sword",
	},
	["attack.swordC"] = {
		id = "attack.swordC",
		clip = "AttackSwordC",
		robloxAssetId = nil,
		priority = AnimationRegistry.REACTION_PRIORITY,
		loop = false,
		markers = { "Impact", "End" },
		category = "attack",
		weaponType = "sword",
	},
}

-- Item type of a harvest node (_Resource) -> animation id. Unknown kinds use HARVEST_FALLBACK.
local harvestIds: { [string]: string } = {
	Wood = "harvest.chop",
	Stone = "harvest.mine",
	IronOre = "harvest.mine",
}

function AnimationRegistry.get(id: any): Entry?
	if type(id) ~= "string" then
		return nil
	end
	return entries[id]
end

function AnimationRegistry.ids(): { string }
	local out = {}
	for id in pairs(entries) do
		table.insert(out, id)
	end
	table.sort(out)
	return out
end

function AnimationRegistry.harvestId(itemType: any): string
	local id = if type(itemType) == "string" then harvestIds[itemType] else nil
	return id or AnimationRegistry.HARVEST_FALLBACK
end

-- Cue state of one character: the counter value seen when the character was first observed. The value at stream-in or
-- respawn is only remembered (no replay); every later CHANGE to a positive number is one cue (so the wrap to 1 plays).
function AnimationRegistry.newCue(value: any): { last: number }
	return { last = if type(value) == "number" and value == value and value > 0 then value else 0 }
end

function AnimationRegistry.observeCue(state: { last: number }, value: any): boolean
	local seq = if type(value) == "number" and value == value and value > 0 then value else 0
	local changed = seq ~= state.last
	state.last = seq
	return changed and seq ~= 0
end

-- Pure restart rule. run: the running clip { id, startedAt, duration } or nil; now: same clock as startedAt.
function AnimationRegistry.shouldRestart(
	run: { id: string, startedAt: number, duration: number }?,
	id: string,
	now: number
): boolean
	if run == nil or run.id ~= id then
		return true
	end
	if run.duration <= 0 then
		return true
	end
	return now - run.startedAt >= run.duration * AnimationRegistry.RESTART_FRACTION
end

-- Pure blend weight in [0, 1] at `elapsed` seconds of a run of `duration` seconds: smoothstep in over blendIn, smoothstep
-- out over blendOut. When both would overlap (very short clip) the smaller of the two applies. Bad input gives 0.
function AnimationRegistry.blendWeight(
	elapsed: number,
	duration: number,
	blendIn: number?,
	blendOut: number?
): number
	if
		type(elapsed) ~= "number"
		or type(duration) ~= "number"
		or elapsed ~= elapsed
		or duration ~= duration
	then
		return 0
	end
	if duration <= 0 or elapsed <= 0 or elapsed >= duration then
		return 0
	end
	local bIn = math.max(blendIn or AnimationRegistry.BLEND_IN, 0)
	local bOut = math.max(blendOut or AnimationRegistry.BLEND_OUT, 0)
	local weight = 1
	if bIn > 0 and elapsed < bIn then
		local u = elapsed / bIn
		weight = math.min(weight, u * u * (3 - 2 * u))
	end
	local remaining = duration - elapsed
	if bOut > 0 and remaining < bOut then
		local u = remaining / bOut
		weight = math.min(weight, u * u * (3 - 2 * u))
	end
	return weight
end

local function defaultLoader(name: string): any?
	local ok, found = pcall(function(): any
		local folder = (script :: any).Parent:FindFirstChild("AnimationClips")
		local module = folder and folder:FindFirstChild(name)
		return if module then require(module) else nil
	end)
	return if ok then found else nil
end

-- The clip table of an id, or nil when the id is unknown, the module is missing, fails to load or has no keyframes.
-- loader: optional (moduleName) -> clip, for tests.
function AnimationRegistry.clip(id: any, loader: ((string) -> any)?): any?
	local entry = AnimationRegistry.get(id)
	if not entry then
		return nil
	end
	local ok, clip = pcall(loader or defaultLoader, entry.clip)
	if not ok or type(clip) ~= "table" or type((clip :: any).keyframes) ~= "table" then
		return nil
	end
	if #(clip :: any).keyframes == 0 then
		return nil
	end
	return clip
end

-- Last keyframe time (seconds) of a clip; markers.End wins when present.
function AnimationRegistry.duration(clip: any): number
	local markerEnd = type(clip.markers) == "table" and clip.markers.End
	if type(markerEnd) == "number" and markerEnd > 0 and markerEnd < math.huge then
		return markerEnd
	end
	local last = 0
	for _, keyframe in ipairs(clip.keyframes) do
		if type(keyframe.time) == "number" and keyframe.time > last and keyframe.time < math.huge then
			last = keyframe.time
		end
	end
	return last
end

-- Sorted list of the part names any keyframe of the clip keys.
function AnimationRegistry.parts(clip: any): { string }
	local seen: { [string]: boolean } = {}
	local out = {}
	for _, keyframe in ipairs(clip.keyframes) do
		if type(keyframe.poses) == "table" then
			for part in pairs(keyframe.poses) do
				if type(part) == "string" and not seen[part] then
					seen[part] = true
					table.insert(out, part)
				end
			end
		end
	end
	table.sort(out)
	return out
end

return AnimationRegistry
