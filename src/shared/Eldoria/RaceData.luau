--[[
	Eldoria – Race Database
	Each race grants unique stats and a distinct look.
	JumpMult scales the base JumpPower (server writes it via the Humanoid attribute EldoriaJumpMult,
	see SurvivorCoreAdapter.raceJumpFactor); standing jump heights matched JumpPower^2 ratios in a scratch Studio place (commit 0ae9524); values remain tuning guesses.
	FallMult scales the height of a fall before FallDamageRules judges it (a game decision, not a measurement).
]]

local RaceData = {}

RaceData.Races = {
	Elf = {
		Name = "Elf of Silverwood",
		Description = "Swift and graceful. +25% walk speed, slightly frail.",
		MaxHealth = 80,
		WalkSpeedMult = 1.25,
		JumpMult = 1.15,
		FallMult = 0.75,
		DamageMult = 1.0,
		HarvestBonus = 0,
		SkinColor = Color3.fromRGB(240, 220, 200),
		BodyColor = Color3.fromRGB(120, 200, 140),
	},
	Dwarf = {
		Name = "Dwarf of Ironpeak",
		Description = "Stout and tough. +50% max health, +1 bonus yield when harvesting.",
		MaxHealth = 150,
		WalkSpeedMult = 0.9,
		JumpMult = 0.85,
		FallMult = 0.9,
		DamageMult = 1.0,
		HarvestBonus = 1,
		SkinColor = Color3.fromRGB(235, 195, 160),
		BodyColor = Color3.fromRGB(140, 105, 70),
	},
	Human = {
		Name = "Human of Eldoria",
		Description = "Versatile and adaptable. Balanced stats, +10% harvest speed feel, no penalties.",
		MaxHealth = 100,
		WalkSpeedMult = 1.0,
		JumpMult = 1.0,
		FallMult = 1.0,
		DamageMult = 1.0,
		HarvestBonus = 0,
		SkinColor = Color3.fromRGB(232, 197, 166),
		BodyColor = Color3.fromRGB(70, 90, 130),
	},
	Orc = {
		Name = "Orc of the Wastes",
		Description = "Fierce and strong. +25% damage with all weapons.",
		MaxHealth = 100,
		WalkSpeedMult = 1.0,
		JumpMult = 0.95,
		FallMult = 1.1,
		DamageMult = 1.25,
		HarvestBonus = 0,
		SkinColor = Color3.fromRGB(110, 140, 85),
		BodyColor = Color3.fromRGB(90, 110, 70),
	},
}

function RaceData.Get(raceId)
	return RaceData.Races[raceId]
end

return RaceData
