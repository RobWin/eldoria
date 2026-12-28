--!strict
-- Which race has its own directional one-handed sword poses and how they are reached: raceId -> entry. Pure data
-- (no Roblox services); client presentation only, no gameplay rule depends on it.
-- The Orc (OrcSwordPoses, shield clips and blocks) and the Human (HumanSwordPoses, blocks without a shield only) have an
-- entry. A race without an entry keeps the shared DirectionalPoseData clips.
-- Entry fields:
-- - variant: the MeleePoseDriver variant id of its shield swing clips ("orcShield"; the drivers look up by variant).
-- - poseRev: revision of the race's pose data.
-- - shieldClips / shieldBlocks: the swing clips with a worn shield (by step) and the whole-body block poses (by direction).
-- - swordClips / swordBlocks: the same without a shield; nil = none yet.
-- - grip: hold of the race for its one-handed swords (WeaponGrips.raceOverride): the pitch, and gripPosZ by item id.
--   nil = the race keeps the shared grip (the Human).

local HumanSwordPoses = require(script.Parent.HumanSwordPoses)
local OrcSwordPoses = require(script.Parent.OrcSwordPoses)

export type Grip = { gripPitchDeg: number, gripPosZByItem: { [string]: number } }
export type Entry = {
	variant: string,
	poseRev: number,
	shieldClips: any,
	shieldBlocks: any,
	swordClips: any,
	swordBlocks: any,
	grip: Grip?,
}
-- What the pose layer knows of a character (directions as pose keys, DirectionalMeleeRules.guardClipFor); every field as the client reads it (any type is tolerated).
export type BlockState = {
	blockDirection: any, -- EldoriaBlockDir: the shield block
	shielding: any, -- EldoriaBlocking
	shieldEquipped: any,
	guardDirection: any, -- EldoriaGuardDir, set by the server only while the directional prototype runs
	oneHandedSword: any,
	sneaking: any,
}

local RaceSwordPoses = {}

RaceSwordPoses.byRace = {
	Orc = {
		variant = "orcShield",
		poseRev = OrcSwordPoses.POSE_REV,
		shieldClips = OrcSwordPoses.clips,
		shieldBlocks = OrcSwordPoses.blocks,
		swordClips = nil,
		swordBlocks = nil,
		grip = { gripPitchDeg = -50, gripPosZByItem = { SwordUndeadGrave = 1.75 } },
	},
	Human = {
		variant = "humanSolo", -- no clips: the driver never picks it
		poseRev = HumanSwordPoses.POSE_REV,
		shieldClips = nil,
		shieldBlocks = nil,
		swordClips = nil,
		swordBlocks = HumanSwordPoses.blocks,
		grip = nil, -- the shared grip (pitch -70); the wrist of the poses is corrected for it
	},
} :: { [string]: Entry }

-- The entry of a race, or nil (another race, not a string).
function RaceSwordPoses.get(raceId: any): Entry?
	if type(raceId) ~= "string" then
		return nil
	end
	return RaceSwordPoses.byRace[raceId]
end

-- Which whole-body block pose a character shows: "shield" or "sword" and the direction, or nil (no whole-body block).
-- shield: a shield worn and raised with a direction (EldoriaBlockDir) and a race with shieldBlocks; sword: no shield
-- worn, a raised sword guard (EldoriaGuardDir) and a race with swordBlocks. Both need a one-handed sword and no sneaking.
function RaceSwordPoses.blockChoice(raceId: any, state: BlockState): (string?, string?)
	local entry = RaceSwordPoses.get(raceId)
	if not entry or state.sneaking == true or state.oneHandedSword ~= true then
		return nil, nil
	end
	local direction = state.blockDirection
	if
		state.shieldEquipped == true
		and state.shielding == true
		and type(direction) == "string"
		and entry.shieldBlocks
		and entry.shieldBlocks[direction]
	then
		return "shield", direction
	end
	direction = state.guardDirection
	if
		state.shieldEquipped ~= true
		and type(direction) == "string"
		and entry.swordBlocks
		and entry.swordBlocks[direction]
	then
		return "sword", direction
	end
	return nil, nil
end

-- The entry whose clips a driver variant plays, or nil.
function RaceSwordPoses.byVariant(variant: any): Entry?
	if type(variant) ~= "string" then
		return nil
	end
	for _, entry in pairs(RaceSwordPoses.byRace) do
		if entry.variant == variant then
			return entry
		end
	end
	return nil
end

return RaceSwordPoses
