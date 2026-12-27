--!strict
-- Switches and numbers of the starter mission "Erster Erfolg" (issue #443, first slice). Pure constants, no Roblox
-- services. One weak bandit beside a cart, a chest behind it, a fixed reward: a first success within 60 seconds of
-- the run start.
--
-- STUDIO_ENABLED lets every Studio test of a realm place (also a direct start without the hub) run the mission.
-- LIVE_ENABLED is the separate switch for published servers and stays false until the owner decides after the
-- Studio feedback; with it false a published server never creates anything of the mission.

local FirstSuccessConfig = {
	STUDIO_ENABLED = true,
	LIVE_ENABLED = false,
	-- Horizontal distance from the start point to the chest.
	MIN_DISTANCE = 30,
	MAX_DISTANCE = 36,
	-- The weak guard: a reduced health value on the Bandit archetype (rank Normal, no random rank).
	GUARD_HEALTH = 30,
	GUARD_DAMAGE = 6,
	GUARD_AGGRO_RANGE = 20,
	-- Fixed reward: no roll. One per player and server session.
	REWARD_ITEM = "LeatherCap",
	REWARD_COUNT = 1,
	REWARD_SLOT = "head", -- where the reward is put on (an empty slot only)
	-- Longest wait for the bandit figures to be built before the guard is made anyway.
	FIGURE_WAIT_SECONDS = 6,
	-- Studio-only: a realm opened directly has no race, so no starter kit.
	STUDIO_FALLBACK_RACE = "Human",
	-- The hand-built start area that exists only in the place: workspace.VierReiche.SAMPLE_MODEL.
	SAMPLE_MODEL = "StartSample",
	SAMPLE_START = "SampleSpot_Start",
	SAMPLE_CHEST = "SampleSpot_Chest",
	SAMPLE_BANDIT = "SampleSpot_Bandit",
	SAMPLE_CHEST_MODEL = "SampleChest",
}

-- The start area is usable only with terrain (a finite height) under the Start, Chest and Bandit markers.
function FirstSuccessConfig.sampleUsable(startY: any, chestY: any, banditY: any): boolean
	for _, height in ipairs({ startY or false, chestY or false, banditY or false }) do
		if type(height) ~= "number" or height ~= height or height == math.huge or height == -math.huge then
			return false
		end
	end
	return true
end

-- The effective switch: only in a realm place, and in Studio or on a live server by its own flag.
function FirstSuccessConfig.enabled(role: any, isStudio: boolean): boolean
	if role ~= "realm" then
		return false
	end
	if isStudio then
		return FirstSuccessConfig.STUDIO_ENABLED == true
	end
	return FirstSuccessConfig.LIVE_ENABLED == true
end

table.freeze(FirstSuccessConfig)

return FirstSuccessConfig
