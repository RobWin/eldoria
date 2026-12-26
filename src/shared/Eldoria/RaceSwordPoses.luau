--!strict
-- Which race has its own directional one-handed sword poses and how they are reached: raceId -> entry. Pure data
-- (no Roblox services); client presentation only, no gameplay rule depends on it.
-- Today only the Orc has an entry (OrcSwordPoses). A race without an entry keeps the shared DirectionalPoseData clips.
-- Entry fields:
-- - variant: the MeleePoseDriver variant id of its shield swing clips ("orcShield"; the drivers look up by variant).
-- - poseRev: revision of the race's pose data.
-- - shieldClips / shieldBlocks: the swing clips with a worn shield (by step) and the whole-body block poses (by direction).
-- - swordClips / swordBlocks: the same without a shield; nil = none yet.
-- - grip: hold of the race for its one-handed swords (WeaponGrips.raceOverride): the pitch, and gripPosZ by item id.

local OrcSwordPoses = require(script.Parent.OrcSwordPoses)

export type Grip = { gripPitchDeg: number, gripPosZByItem: { [string]: number } }
export type Entry = {
	variant: string,
	poseRev: number,
	shieldClips: any,
	shieldBlocks: any,
	swordClips: any,
	swordBlocks: any,
	grip: Grip,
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
} :: { [string]: Entry }

-- The entry of a race, or nil (another race, not a string).
function RaceSwordPoses.get(raceId: any): Entry?
	if type(raceId) ~= "string" then
		return nil
	end
	return RaceSwordPoses.byRace[raceId]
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
