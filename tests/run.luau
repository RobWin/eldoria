-- Lune test entry point: executes real ItemData with Lune's Roblox datatype.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local serde = require("@lune/serde")

local cases = require("./shared/CatalogCases")
-- ItemData merges the WeaponDefs rows (stats through WeaponStats): both requires are served from the environment.
local weaponDefs = luau.load(fs.readFile("src/shared/Eldoria/WeaponDefs.luau"), {
	debugName = "WeaponDefs",
	injectGlobals = true,
})()
local weaponStats = luau.load(fs.readFile("src/shared/Eldoria/WeaponStats.luau"), {
	debugName = "WeaponStats",
	injectGlobals = true,
})()
local shieldDefs = luau.load(fs.readFile("src/shared/Eldoria/ShieldDefs.luau"), {
	debugName = "ShieldDefs",
	environment = {
		script = { Parent = { WeaponDefs = weaponDefs } },
		require = function(module: any): any
			assert(module == weaponDefs, "ShieldDefs may only require WeaponDefs")
			return module
		end,
	},
	injectGlobals = true,
})()
local catalog = luau.load(fs.readFile("src/shared/Eldoria/ItemData.luau"), {
	debugName = "ItemData",
	environment = {
		Color3 = roblox.Color3,
		script = { Parent = { WeaponDefs = weaponDefs, WeaponStats = weaponStats } },
		require = function(module: any): any
			return module
		end,
	},
	injectGlobals = true,
})()

local quickSelect = luau.load(fs.readFile("src/shared/Eldoria/QuickSelect.luau"), {
	debugName = "QuickSelect",
	injectGlobals = true,
})()
local cooldownGate = luau.load(fs.readFile("src/shared/Eldoria/CooldownGate.luau"), {
	debugName = "CooldownGate",
	injectGlobals = true,
})()

local inventorySchema = luau.load(fs.readFile("src/shared/Eldoria/InventorySchema.luau"), {
	debugName = "InventorySchema",
	injectGlobals = true,
})()

-- Each entry runs against the module it targets.
local suites = {}
for _, case in ipairs(cases) do
	table.insert(suites, { case = case, subject = catalog })
end
for _, case in ipairs(require("./shared/QuickSelectCases")) do
	table.insert(suites, { case = case, subject = quickSelect })
end

for _, case in ipairs(require("./shared/CooldownGateCases")) do
	table.insert(suites, { case = case, subject = cooldownGate })
end

for _, case in ipairs(require("./shared/OpenableRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = luau.load(
			fs.readFile("src/shared/Eldoria/OpenableRules.luau"),
			{ debugName = "OpenableRules", injectGlobals = true }
		)(),
	})
end

local hitFeedback = luau.load(fs.readFile("src/shared/Eldoria/HitFeedback.luau"), {
	debugName = "HitFeedback",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/HitFeedbackCases")) do
	table.insert(suites, { case = case, subject = hitFeedback })
end

local mouseAim = luau.load(fs.readFile("src/shared/Eldoria/MouseAim.luau"), {
	debugName = "MouseAim",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MouseAimCases")) do
	table.insert(suites, { case = case, subject = mouseAim })
end

local inputMap = luau.load(fs.readFile("src/shared/Eldoria/InputMap.luau"), {
	debugName = "InputMap",
	injectGlobals = true,
})()
local inputRules = luau.load(fs.readFile("src/shared/Eldoria/InputRules.luau"), {
	debugName = "InputRules",
	injectGlobals = true,
})()

local meleeCombo = luau.load(fs.readFile("src/shared/Eldoria/MeleeCombo.luau"), {
	debugName = "MeleeCombo",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MeleeComboCases")) do
	table.insert(suites, { case = case, subject = meleeCombo })
end

-- Melee pose data (validate/sample) against the real MeleeAnimations config, plus the trail markers.
local function loadPure(path: string, name: string): any
	return luau.load(fs.readFile(path), { debugName = name, injectGlobals = true })()
end
local meleePoseSubject = {
	poses = loadPure("src/shared/Eldoria/MeleePoseData.luau", "MeleePoseData"),
	animations = loadPure("src/shared/Eldoria/MeleeAnimations.luau", "MeleeAnimations"),
	trail = loadPure("src/shared/Eldoria/TrailMarkers.luau", "TrailMarkers"),
}
for _, case in ipairs(require("./shared/MeleePoseDataCases")) do
	table.insert(suites, { case = case, subject = meleePoseSubject })
end

-- Rules and clips of the directional melee prototype: the driver below needs the clips.
local blockRulesPure = loadPure("src/shared/Eldoria/BlockRules.luau", "BlockRules")
local directionalMeleeRules = luau.load(fs.readFile("src/shared/Eldoria/DirectionalMeleeRules.luau"), {
	debugName = "DirectionalMeleeRules",
	environment = {
		script = { Parent = { BlockRules = blockRulesPure } },
		require = function(module: any): any
			assert(module == blockRulesPure, "DirectionalMeleeRules may only require BlockRules")
			return module
		end,
	},
	injectGlobals = true,
})()
local directionalPoseData = luau.load(fs.readFile("src/shared/Eldoria/DirectionalPoseData.luau"), {
	debugName = "DirectionalPoseData",
	environment = {
		script = {
			Parent = { DirectionalMeleeRules = directionalMeleeRules, MeleePoseData = meleePoseSubject.poses },
		},
		require = function(module: any): any
			assert(
				module == directionalMeleeRules or module == meleePoseSubject.poses,
				"DirectionalPoseData may only require DirectionalMeleeRules and MeleePoseData"
			)
			return module
		end,
	},
	injectGlobals = true,
})()

-- Per-spell cast clips (procedural, played as the weapon type spellCast): pure data on MeleePoseData.
local spellPoseData = luau.load(fs.readFile("src/shared/Eldoria/SpellPoseData.luau"), {
	debugName = "SpellPoseData",
	environment = {
		script = { Parent = { MeleePoseData = meleePoseSubject.poses } },
		require = function(module: any): any
			assert(module == meleePoseSubject.poses, "SpellPoseData may only require MeleePoseData")
			return module
		end,
	},
	injectGlobals = true,
})()

-- Procedural melee driver: MeleePoseDriver samples the real MeleePoseData, DirectionalPoseData and SpellPoseData (its
-- requires are served from the environment), plus MeleeAnimations rules and source guards. The require allow-list of the
-- driver is exact.
local poseDataMarker = {}
local poseSampleMarker = {}
local poseSample = loadPure("src/shared/Eldoria/PoseSample.luau", "PoseSample")
local orcSwordPoses = luau.load(fs.readFile("src/shared/Eldoria/OrcSwordPoses.luau"), {
	debugName = "OrcSwordPoses",
	environment = {
		script = { Parent = { PoseSample = poseSample } },
		require = function(module: any): any
			assert(module == poseSample, "OrcSwordPoses may only require PoseSample")
			return module
		end,
	},
	injectGlobals = true,
})()
local humanSwordPoses = luau.load(fs.readFile("src/shared/Eldoria/HumanSwordPoses.luau"), {
	debugName = "HumanSwordPoses",
	environment = {
		script = { Parent = { PoseSample = poseSample } },
		require = function(module: any): any
			assert(module == poseSample, "HumanSwordPoses may only require PoseSample")
			return module
		end,
	},
	injectGlobals = true,
})()
local raceSwordPoses = luau.load(fs.readFile("src/shared/Eldoria/RaceSwordPoses.luau"), {
	debugName = "RaceSwordPoses",
	environment = {
		script = { Parent = { OrcSwordPoses = orcSwordPoses, HumanSwordPoses = humanSwordPoses } },
		require = function(module: any): any
			assert(
				module == orcSwordPoses or module == humanSwordPoses,
				"RaceSwordPoses may only require OrcSwordPoses and HumanSwordPoses"
			)
			return module
		end,
	},
	injectGlobals = true,
})()
local function loadWeaponGrips(): any
	return luau.load(fs.readFile("src/shared/Eldoria/WeaponGrips.luau"), {
		debugName = "WeaponGrips",
		environment = {
			script = { Parent = { RaceSwordPoses = raceSwordPoses } },
			require = function(module: any): any
				assert(module == raceSwordPoses, "WeaponGrips may only require RaceSwordPoses")
				return module
			end,
		},
		injectGlobals = true,
	})()
end
-- The library sword cuts: the real converted clips retimed to the markers of the real MeleePoseData or to the wind-up.
local combatSources: any = {}
for _, name in ipairs({
	"CombatChop",
	"CombatSliceDiagonal",
	"CombatSliceHorizontal",
	"CombatSwordLeft",
	"CombatSwordOverhead",
	"CombatSwordRight",
}) do
	combatSources[name] = loadPure("src/shared/Eldoria/AnimationClips/" .. name .. ".luau", name)
end
local combatClips = luau.load(fs.readFile("src/shared/Eldoria/CombatClips.luau"), {
	debugName = "CombatClips",
	environment = {
		script = {
			Parent = {
				AnimationClips = combatSources,
				DirectionalMeleeRules = directionalMeleeRules,
				MeleePoseData = meleePoseSubject.poses,
				PoseSample = poseSample,
			},
		},
		require = function(module: any): any
			assert(
				module == meleePoseSubject.poses
					or module == poseSample
					or module == directionalMeleeRules
					or module == combatSources.CombatChop
					or module == combatSources.CombatSliceDiagonal
					or module == combatSources.CombatSliceHorizontal
					or module == combatSources.CombatSwordLeft
					or module == combatSources.CombatSwordOverhead
					or module == combatSources.CombatSwordRight,
				"CombatClips may only require DirectionalMeleeRules, MeleePoseData, PoseSample and the six combat clips"
			)
			return module
		end,
	},
	injectGlobals = true,
})()
local raceMotion = luau.load(fs.readFile("src/shared/Eldoria/RaceMotion.luau"), {
	debugName = "RaceMotion",
	injectGlobals = true,
})()
local meleePoseDriver = luau.load(fs.readFile("src/shared/Eldoria/MeleePoseDriver.luau"), {
	debugName = "MeleePoseDriver",
	environment = {
		script = {
			Parent = {
				CombatClips = combatClips,
				DirectionalPoseData = directionalPoseData,
				MeleePoseData = poseDataMarker,
				RaceMotion = raceMotion,
				RaceSwordPoses = raceSwordPoses,
				PoseSample = poseSampleMarker,
				SpellPoseData = spellPoseData,
			},
		},
		require = function(target: any): any
			if target == poseSampleMarker then
				return poseSample
			elseif
				target == combatClips
				or target == directionalPoseData
				or target == raceSwordPoses
				or target == raceMotion
				or target == spellPoseData
			then
				return target
			end
			assert(
				target == poseDataMarker,
				"MeleePoseDriver may only require CombatClips, MeleePoseData, DirectionalPoseData, RaceMotion, RaceSwordPoses, PoseSample and SpellPoseData"
			)
			return meleePoseSubject.poses
		end,
	},
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MeleeDriverCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			driver = meleePoseDriver,
			poses = meleePoseSubject.poses,
			animations = meleePoseSubject.animations,
			read = fs.readFile,
		},
	})
end
-- Prototype held-weapon grip data (pure, numbers only) and the FK blade-direction, edge-axis and offline R15
-- model checks against MeleePoseData. MeleePoseDriver must not require it (see the require guard above).
-- `read` pins the prototype tool geometry constants in the server source.
local weaponGrips = loadWeaponGrips()
-- Ranged pose data and state machine with the real shared modules (exact require lists: a missing name errors).
local function loadWith(
	path: string,
	name: string,
	modules: { [string]: any },
	datatypes: { [string]: any }?
): any
	local environment: { [string]: any } = if datatypes then table.clone(datatypes) else {}
	environment.script = { Parent = modules }
	environment.require = function(module: any): any
		assert(module ~= nil, name .. " requires a module outside its allow-list")
		return module
	end
	return luau.load(fs.readFile(path), { debugName = name, environment = environment, injectGlobals = true })()
end
local rangedPoseData = loadWith(
	"src/shared/Eldoria/RangedPoseData.luau",
	"RangedPoseData",
	{ MeleePoseData = meleePoseSubject.poses, PoseSample = poseSample }
)
local rangedPose = loadWith("src/shared/Eldoria/RangedPose.luau", "RangedPose", {
	MeleePoseData = meleePoseSubject.poses,
	PoseSample = poseSample,
	RangedPoseData = rangedPoseData,
})
local throwPoseData = loadWith(
	"src/shared/Eldoria/ThrowPoseData.luau",
	"ThrowPoseData",
	{ MeleePoseData = meleePoseSubject.poses, PoseSample = poseSample }
)
local rangedParts = loadPure("src/shared/Eldoria/RangedWeaponParts.luau", "RangedWeaponParts")
local bowIK = loadWith(
	"src/shared/Eldoria/BowIK.luau",
	"BowIK",
	{ PoseSample = poseSample },
	{ CFrame = roblox.CFrame, Vector3 = roblox.Vector3 }
)
for _, case in ipairs(require("./shared/RangedPoseCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			pose = rangedPose,
			data = rangedPoseData,
			sample = poseSample,
			driver = meleePoseDriver,
			melee = meleePoseSubject.poses,
			CFrame = roblox.CFrame,
			read = fs.readFile,
		},
	})
end
for _, case in ipairs(require("./shared/RangedWeaponPartsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			parts = rangedParts,
			grips = weaponGrips,
			ranged = loadPure("src/shared/Eldoria/RangedWeapon.luau", "RangedWeapon"),
			defs = weaponDefs,
			items = catalog.Items,
			read = fs.readFile,
			roblox = roblox,
			compile = function(source: string, environment: any): any
				return luau.load(
					source,
					{ debugName = "buildRangedParts", environment = environment, injectGlobals = true }
				)()
			end,
		},
	})
end
for _, case in ipairs(require("./shared/WeaponGripCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			grips = weaponGrips,
			poses = meleePoseSubject.poses,
			defs = weaponDefs,
			stats = weaponStats,
			ranged = rangedPose,
			parts = rangedParts,
			animations = meleePoseSubject.animations,
			read = fs.readFile,
		},
	})
end
-- Client joint writer (fake joints) and the melee differential test; client modules get a fake environment.
local jointWriterSubject = {
	CFrame = roblox.CFrame,
	load = function(path: string, environment: any): any
		return luau.load(
			fs.readFile(path),
			{ debugName = path, environment = environment, injectGlobals = true }
		)()
	end,
	driver = meleePoseDriver,
	animations = meleePoseSubject.animations,
	trail = meleePoseSubject.trail,
	combo = meleeCombo,
	pathReport = loadPure("src/shared/Eldoria/MeleePathReport.luau", "MeleePathReport"),
}
for _, case in ipairs(require("./shared/CharacterJointWriterCases")) do
	table.insert(suites, { case = case, subject = jointWriterSubject })
end

-- Swing path log: pure line/limiter, MeleeAnimator reports (fakes), combat source pins, pose data pin.
for _, case in ipairs(require("./shared/MeleePathReportCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			report = jointWriterSubject.pathReport,
			poses = meleePoseSubject.poses,
			animations = meleePoseSubject.animations,
			driver = meleePoseDriver,
			combo = meleeCombo,
			trail = meleePoseSubject.trail,
			load = jointWriterSubject.load,
			read = fs.readFile,
		},
	})
end

for _, case in ipairs(require("./shared/InventorySchemaCases")) do
	table.insert(suites, {
		case = case,
		subject = { schema = inventorySchema, getItem = catalog.Get, items = catalog.Items },
	})
end

-- Settlement (pure, unwired stash + first upgrade, #2); shape-compat test also needs InventorySchema.
local settlement = luau.load(fs.readFile("src/shared/Eldoria/Settlement.luau"), {
	debugName = "Settlement",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SettlementCases")) do
	table.insert(suites, {
		case = case,
		subject = { settlement = settlement, schema = inventorySchema, getItem = catalog.Get },
	})
end

-- Settlement session (session-only chest, #2): fake port around the real Settlement rules.
local settlementSession = luau.load(fs.readFile("src/shared/Eldoria/SettlementSession.luau"), {
	debugName = "SettlementSession",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SettlementSessionCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			sessionModule = settlementSession,
			settlement = settlement,
			getItem = catalog.Get,
			read = fs.readFile,
		},
	})
end

-- Hub hideout stages (slice A) and the grid mode of Settlement (pure).
local hideoutGridInventory = luau.load(fs.readFile("src/shared/Eldoria/GridInventory.luau"), {
	debugName = "GridInventory",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/HideoutCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			hideout = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout"),
			CD = luau.load(
				fs.readFile("src/server/CampDefs.luau"),
				{ debugName = "CampDefs", injectGlobals = true }
			)(),
			settlement = settlement,
			gridInventory = hideoutGridInventory,
			record = loadPure("src/server/TransitRecord.luau", "TransitRecord"),
			realmReturn = loadPure("src/server/RealmReturn.luau", "RealmReturn"),
			read = fs.readFile,
		},
	})
end
for _, case in ipairs(require("./shared/HideoutRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = { rules = loadPure("src/server/HideoutRules.luau", "HideoutRules"), read = fs.readFile },
	})
end
local hideoutBuild = loadPure("src/shared/Eldoria/HideoutBuild.luau", "HideoutBuild")
for _, case in ipairs(require("./shared/HideoutBuildCases")) do
	table.insert(suites, { case = case, subject = { build = hideoutBuild } })
end
local hideoutPlots = loadPure("src/shared/Eldoria/HideoutPlots.luau", "HideoutPlots")
for _, case in ipairs(require("./shared/HideoutSessionCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			sessionModule = settlementSession,
			settlement = settlement,
			hideout = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout"),
			plots = hideoutPlots,
			gridInventory = hideoutGridInventory,
			getItem = function(id: string): any
				return if id == "Wood" then { Name = "Wood", Type = "Material", maxStack = 10 } else nil
			end,
		},
	})
end

-- Studio-only test save of the hub (ADR 0028): fake store and clock around the real settlement session.
for _, case in ipairs(require("./shared/StudioTestSaveCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			testSave = loadPure("src/server/StudioTestSave.luau", "StudioTestSave"),
			sessionModule = settlementSession,
			settlement = settlement,
			hideout = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout"),
			getItem = catalog.Get,
			read = fs.readFile,
		},
	})
end

-- GridInventory (pure grid core) is owned by a parallel change; wired when the module exists.
if
	fs.isFile("src/shared/Eldoria/GridInventory.luau") and fs.isFile("tests/shared/GridInventoryCases.luau")
then
	local gridInventory = luau.load(fs.readFile("src/shared/Eldoria/GridInventory.luau"), {
		debugName = "GridInventory",
		injectGlobals = true,
	})()
	for _, case in ipairs(require("./shared/GridInventoryCases")) do
		table.insert(suites, { case = case, subject = gridInventory })
	end
end

-- SurvivorCore Layer 1 adapter (pure): ItemData mapping, v1 round trip, write-resume decision.
local rangedWeapon = loadPure("src/shared/Eldoria/RangedWeapon.luau", "RangedWeapon")
local survivorCoreAdapter = luau.load(fs.readFile("src/shared/Eldoria/SurvivorCoreAdapter.luau"), {
	debugName = "SurvivorCoreAdapter",
	environment = {
		script = { Parent = { RangedWeapon = rangedWeapon } },
		require = function(module: any): any
			return module
		end,
	},
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SurvivorCoreAdapterCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			getItem = catalog.Get,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 3c: strict achievement validation and the panel view model (pure).
local achievementDefs = luau.load(fs.readFile("src/shared/Eldoria/AchievementDefs.luau"), {
	debugName = "AchievementDefs",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/AchievementCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			defs = achievementDefs,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 4B: strict quest validation, the reward once-guard and payout, the quest view model (pure).
local questDefs = luau.load(fs.readFile("src/shared/Eldoria/QuestDefs.luau"), {
	debugName = "QuestDefs",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/QuestCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			quests = questDefs,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 5B: strict food/water validation, restore deltas and the no-effect refusal (pure).
local survivalDefs = luau.load(fs.readFile("src/shared/Eldoria/SurvivalDefs.luau"), {
	debugName = "SurvivalDefs",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SurvivalItemCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			survival = survivalDefs,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 6: movement stat/config validation and the race speed-factor clamp (pure), against RaceData.
local raceData = luau.load(fs.readFile("src/shared/Eldoria/RaceData.luau"), {
	debugName = "RaceData",
	environment = { Color3 = roblox.Color3 },
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MovementCases")) do
	table.insert(suites, { case = case, subject = { adapter = survivorCoreAdapter, races = raceData } })
end

-- Movement 2a (pure): sneak, hit-slow and limp rules (fake clock).
local movementModifiers = luau.load(fs.readFile("src/shared/Eldoria/MovementModifiers.luau"), {
	debugName = "MovementModifiers",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MovementModifiersCases")) do
	table.insert(suites, { case = case, subject = { modifiers = movementModifiers, read = fs.readFile } })
end
-- Movement 2b (pure): dodge cost, cooldown and i-frames (fake clock) plus the vendor DodgeProvider slot.
local dodgeRules = luau.load(fs.readFile("src/shared/Eldoria/DodgeRules.luau"), {
	debugName = "DodgeRules",
	injectGlobals = true,
})()
local dodgeProviderSource = fs.readFile("src/shared/SurvivorCore/systems/DodgeProvider.luau")
for _, case in ipairs(require("./shared/DodgeRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = dodgeRules,
			loadProvider = function()
				return luau.load(dodgeProviderSource, { debugName = "DodgeProvider", injectGlobals = true })()
			end,
			read = fs.readFile,
		},
	})
end
-- Movement 2b client slice (pure): dash direction and duration.
-- Combat 3 (pure): shield block rules, the vendor BlockProvider slot and the EldoriaBlock client.
local blockProviderSource = fs.readFile("src/shared/SurvivorCore/systems/BlockProvider.luau")
for _, case in ipairs(require("./shared/BlockRulesCases")) do
	local function load(path: string, environment: any?): any
		return luau.load(fs.readFile(path), {
			debugName = path,
			environment = environment or {},
			injectGlobals = true,
		})()
	end
	table.insert(suites, {
		case = case,
		subject = {
			rules = load("src/shared/Eldoria/BlockRules.luau"),
			loadProvider = function()
				return luau.load(blockProviderSource, { debugName = "BlockProvider", injectGlobals = true })()
			end,
			read = fs.readFile,
			fakes = require("./shared/RobloxFakes"),
			load = load,
		},
	})
end
local dodgeDash = luau.load(fs.readFile("src/shared/Eldoria/DodgeDash.luau"), {
	debugName = "DodgeDash",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/DodgeDashCases")) do
	table.insert(suites, { case = case, subject = { dash = dodgeDash, read = fs.readFile } })
end
-- Visible crouch and roll: pure pose maths (Lune CFrame), layer composition on the real writer and the client
-- script run against fakes.
local movementPose =
	jointWriterSubject.load("src/shared/Eldoria/MovementPose.luau", { CFrame = roblox.CFrame })
local movementPoseShieldDefs = luau.load(fs.readFile("src/shared/Eldoria/EquipmentVisualDefs.luau"), {
	debugName = "EquipmentVisualDefs",
	injectGlobals = true,
})()
local raceGuard = loadPure("src/shared/Eldoria/RaceGuard.luau", "RaceGuard")
for _, case in ipairs(require("./shared/MovementPoseCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			pose = movementPose,
			visualDefs = movementPoseShieldDefs,
			guard = raceGuard,
			shieldDefs = shieldDefs,
			dash = dodgeDash,
			driver = meleePoseDriver,
			directional = directionalPoseData,
			orc = orcSwordPoses,
			human = humanSwordPoses,
			raceSword = raceSwordPoses,
			rules = directionalMeleeRules,
			items = catalog,
			melee = meleePoseSubject.poses,
			animations = meleePoseSubject.animations,
			trail = meleePoseSubject.trail,
			combo = meleeCombo,
			pathReport = jointWriterSubject.pathReport,
			grips = weaponGrips,
			defs = weaponDefs,
			CFrame = roblox.CFrame,
			load = jointWriterSubject.load,
			read = fs.readFile,
		},
	})
end
-- Bow client (slice 3d): the pure input and aim rules, then the real client scripts against a fake client world.
local bowIntent = loadPure("src/shared/Eldoria/BowIntent.luau", "BowIntent")
local bowAim = loadPure("src/shared/Eldoria/BowAim.luau", "BowAim")
local shotPath = loadPure("src/shared/Eldoria/ShotPath.luau", "ShotPath")
-- Studio-only spell cast preview: the pure rules and contexts on the real catalogue.
local spellCatalog = loadPure("src/shared/Eldoria/SpellCatalog.luau", "SpellCatalog")
local function loadSpellCast(name: string): any
	return jointWriterSubject.load("src/shared/Eldoria/" .. name .. ".luau", {
		script = {
			Parent = {
				SpellCatalog = spellCatalog,
				SpellFxLogic = loadPure("src/shared/Eldoria/SpellFxLogic.luau", "SpellFxLogic"),
			},
		},
		require = function(module: any): any
			return module
		end,
		Vector3 = roblox.Vector3,
	})
end
local spellCastRules = loadSpellCast("SpellCastRules")
local spellCastContexts = loadSpellCast("SpellCastContexts")
-- Directional melee prototype, slice 1 (pure): config switch, rules with the real BlockRules, attack cycle.
local directionalSwing = jointWriterSubject.load("src/shared/Eldoria/DirectionalSwing.luau", {
	script = { Parent = { DirectionalMeleeRules = directionalMeleeRules } },
	require = function(module: any): any
		assert(module == directionalMeleeRules, "DirectionalSwing may only require DirectionalMeleeRules")
		return module
	end,
})
local comboRules = loadPure("src/shared/Eldoria/ComboRules.luau", "ComboRules")
for _, case in ipairs(require("./shared/DirectionalMeleeCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			config = loadPure("src/shared/Eldoria/DirectionalMeleeConfig.luau", "DirectionalMeleeConfig"),
			rules = directionalMeleeRules,
			block = blockRulesPure,
			read = fs.readFile,
		},
	})
end
for _, case in ipairs(require("./shared/BowIntentCases")) do
	table.insert(suites, {
		case = case,
		subject = { intent = bowIntent, aim = bowAim, pose = rangedPose, Vector3 = roblox.Vector3 },
	})
end
local clientWorldSubject = {
	roblox = roblox,
	load = jointWriterSubject.load,
	fakes = require("./shared/RobloxFakes"),
	read = fs.readFile,
	modules = {
		BowAim = bowAim,
		BowIK = bowIK,
		BowIntent = bowIntent,
		ComboRules = comboRules,
		DirectionalMeleeRules = directionalMeleeRules,
		DirectionalSwing = directionalSwing,
		GameMode = loadPure("src/shared/Eldoria/GameMode.luau", "GameMode"),
		HitFeedback = hitFeedback,
		InputMap = inputMap,
		InputRules = inputRules,
		ItemData = catalog,
		Loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
		MeleeAnimations = meleePoseSubject.animations,
		MeleeCombo = meleeCombo,
		MeleePathReport = jointWriterSubject.pathReport,
		MeleePoseData = meleePoseSubject.poses,
		MeleePoseDriver = meleePoseDriver,
		MouseAim = mouseAim,
		MovementPose = movementPose,
		PoseSample = poseSample,
		RangedPose = rangedPose,
		RangedPoseData = rangedPoseData,
		RangedWeapon = loadPure("src/shared/Eldoria/RangedWeapon.luau", "RangedWeapon"),
		RangedWeaponParts = rangedParts,
		ShieldDefs = shieldDefs,
		ShotPath = shotPath,
		SoundDefs = loadPure("src/shared/Eldoria/SoundDefs.luau", "SoundDefs"),
		SpearThrow = loadPure("src/shared/Eldoria/SpearThrow.luau", "SpearThrow"),
		SpellCastContexts = spellCastContexts,
		SpellEmberDefs = loadPure("src/shared/Eldoria/SpellEmberDefs.luau", "SpellEmberDefs"),
		SpellTextureDefs = loadPure("src/shared/Eldoria/SpellTextureDefs.luau", "SpellTextureDefs"),
		SpellCastRules = spellCastRules,
		SpellCatalog = spellCatalog,
		SpellPoseData = spellPoseData,
		UiLayout = loadPure("src/shared/Eldoria/UiLayout.luau", "UiLayout"),
		SwingObserver = { -- only the counter name and the distance rule are used
			SEQ_ATTRIBUTE = "EldoriaSwingSeq",
			inRange = function(distance: number): boolean
				return distance <= 150
			end,
		},
		ThrowPoseData = throwPoseData,
		TrailMarkers = meleePoseSubject.trail,
		WeaponDefs = weaponDefs,
		WeaponGrips = weaponGrips,
	},
}
for _, case in ipairs(require("./shared/BowClientCases")) do
	table.insert(suites, { case = case, subject = clientWorldSubject })
end
-- Directional melee prototype, client half, in the same fake client world.
for _, case in ipairs(require("./shared/DirectionalClientCases")) do
	table.insert(suites, { case = case, subject = clientWorldSubject })
end
-- Death ragdoll: pure rules on fake rigs, the server and client scripts against fakes, the applyRace death guard.
for _, case in ipairs(require("./shared/DeathRagdollCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			ragdoll = jointWriterSubject.load(
				"src/shared/Eldoria/DeathRagdoll.luau",
				{ Vector3 = roblox.Vector3 }
			),
			pose = movementPose,
			CFrame = roblox.CFrame,
			Vector3 = roblox.Vector3,
			load = jointWriterSubject.load,
			loadText = function(text: string, environment: any): any
				return luau.load(text, { environment = environment, injectGlobals = true })()
			end,
			read = fs.readFile,
		},
	})
end
-- The real EldoriaRaceSystem script against fake players that reproduce Roblox's avatar loading order.
-- The look catalogue and the per-player choice (#338), both real inside the race script too.
local lookData = loadPure("src/shared/Eldoria/LookData.luau", "LookData")
local playerLooks = loadPure("src/server/PlayerLooks.luau", "PlayerLooks")
local humanKitClothes = loadPure("src/shared/Eldoria/HumanKitClothes.luau", "HumanKitClothes")
local lookLoc = loadPure("src/shared/Eldoria/Loc.luau", "Loc")
for _, case in ipairs(require("./shared/LookCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			manifests = {
				loadPure("src/server/RosterManifest.luau", "RosterManifest"),
				loadPure("src/server/RobeliorRaceFigureManifest.luau", "RobeliorRaceFigureManifest"),
			},
			data = lookData,
			looks = playerLooks,
			gate = cooldownGate,
			loc = lookLoc,
			read = fs.readFile,
		},
	})
end
for _, case in ipairs(require("./shared/RaceRespawnCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			load = jointWriterSubject.load,
			roblox = roblox,
			lookData = lookData,
			clothes = humanKitClothes,
			playerLooks = playerLooks,
			gate = cooldownGate,
			visualDefs = movementPoseShieldDefs,
			resolver = loadPure("src/shared/Eldoria/EquipmentVisualResolver.luau", "EquipmentVisualResolver"),
		},
	})
end
-- Movement 2a vendor SpeedModifier slot (fail open), loaded fresh per case.
local speedModifierSource = fs.readFile("src/shared/SurvivorCore/systems/SpeedModifier.luau")
for _, case in ipairs(require("./shared/SpeedModifierCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			load = function()
				return luau.load(speedModifierSource, { debugName = "SpeedModifier", injectGlobals = true })()
			end,
			read = fs.readFile,
		},
	})
end
-- Movement 2a/2b BEHAVIOUR: the REAL vendor Movement.luau loaded against tests/shared/RobloxFakes (fake game,
-- Heartbeat, remotes, clock) with the real LoadGate/SpeedModifier/DodgeProvider/DodgeRules, fresh per case.
local robloxFakes = require("./shared/RobloxFakes")
for _, case in ipairs(require("./shared/MovementBehaviourCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			fakes = robloxFakes,
			load = function(path: string, environment: any?): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment or {},
					injectGlobals = true,
				})()
			end,
		},
	})
end
-- Port BEHAVIOUR slice 1: the REAL EldoriaSurvivorCorePort with its real Eldoria modules, the real vendor
-- Inventory/Crafting and the real EquipmentOwner against RobloxFakes (one shared Registries fake), fresh per case.
for _, case in ipairs(require("./shared/PortBehaviourCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			fakes = robloxFakes,
			Color3 = roblox.Color3,
			read = fs.readFile,
			load = function(path: string, environment: any?): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment or {},
					injectGlobals = true,
				})()
			end,
		},
	})
end
-- The real vendor Combat for the projectile guard case; filled in below, where newCombat exists.
local lateCombat = {} :: any
-- Port BEHAVIOUR slice 2: startMovement, the single IncomingDamage hook (i-frames + armor) and hit-slow Hooks
-- against the real Port start chain with start-only fakes for Mobs/Combat/Harvesting/Progression/Achievements/Quests.
for _, case in ipairs(require("./shared/PortMovementCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			fakes = robloxFakes,
			CFrame = roblox.CFrame,
			Vector3 = roblox.Vector3,
			Color3 = roblox.Color3,
			weaponDefs = weaponDefs,
			shieldDefs = shieldDefs,
			items = catalog,
			read = fs.readFile,
			lateCombat = lateCombat,
			load = function(path: string, environment: any?): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment or {},
					injectGlobals = true,
				})()
			end,
			compile = function(source: string, environment: any): any
				return luau.load(source, {
					debugName = "shield wiring",
					environment = environment,
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- AnimationRegistry (pure) and the client harvest script text guards.
local animationRegistry = luau.load(fs.readFile("src/shared/Eldoria/AnimationRegistry.luau"), {
	debugName = "AnimationRegistry",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/AnimationRegistryCases")) do
	table.insert(suites, { case = case, subject = { registry = animationRegistry, read = fs.readFile } })
end

-- Port HARVEST behaviour: Port.startHarvesting/adoptNode/harvest with the real vendor Harvesting and Inventory.
for _, case in ipairs(require("./shared/HarvestBehaviourCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			read = fs.readFile,
			fakes = robloxFakes,
			Color3 = roblox.Color3,
			load = function(path: string, environment: any?): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment or {},
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- Race motion data (pure, presentation tuning only): validate/getProfile against the real RaceData keys.
for _, case in ipairs(require("./shared/RaceMotionCases")) do
	table.insert(suites, { case = case, subject = { motion = raceMotion, races = raceData } })
end
-- Weapon-drawn guard stance per race: pose data on the offline model of WeaponGripCases and the real client scripts.
local raceSubject: any = {
	guard = raceGuard,
	motion = raceMotion,
	driver = meleePoseDriver,
	animations = meleePoseSubject.animations,
	poses = meleePoseSubject.poses,
	grips = weaponGrips,
	defs = weaponDefs,
	model = (require("./shared/WeaponGripCases") :: any).model,
	fakes = require("./shared/RobloxFakes"),
	load = jointWriterSubject.load,
	read = fs.readFile,
	roblox = roblox,
	modules = {
		DirectionalMeleeRules = directionalMeleeRules,
		DirectionalSwing = directionalSwing,
		ItemData = catalog,
		MeleeAnimations = meleePoseSubject.animations,
		MeleeCombo = meleeCombo,
		MeleePathReport = jointWriterSubject.pathReport,
		MeleePoseDriver = meleePoseDriver,
		MovementPose = movementPose,
		RaceGuard = raceGuard,
		RaceMotion = raceMotion,
		ShieldDefs = shieldDefs,
		SwingObserver = jointWriterSubject.load("src/shared/Eldoria/SwingObserver.luau", {
			script = {
				Parent = {
					MeleeAnimations = meleePoseSubject.animations,
					MeleeCombo = meleeCombo,
					RangedWeapon = loadPure("src/shared/Eldoria/RangedWeapon.luau", "RangedWeapon"),
				},
			},
			require = function(module: any): any
				return module
			end,
		}),
		TrailMarkers = meleePoseSubject.trail,
	},
}
for _, case in ipairs(require("./shared/RaceGuardCases")) do
	table.insert(suites, { case = case, subject = raceSubject })
end
-- The race character of the one-handed strikes (sweep of the weapon arm and lean) on the composed pose.
for _, case in ipairs(require("./shared/RaceStrikeCases")) do
	table.insert(suites, { case = case, subject = raceSubject })
end
-- The four clips of the directional melee prototype on the same model and stances.
local directionalPoseSubject = table.clone(raceSubject)
directionalPoseSubject.directional = directionalPoseData
directionalPoseSubject.rules = directionalMeleeRules
directionalPoseSubject.swing = directionalSwing
for _, case in ipairs(require("./shared/DirectionalPoseCases")) do
	table.insert(suites, { case = case, subject = directionalPoseSubject })
end
-- The per-spell cast clips (ember_lance) through the real driver, on the same offline model.
for _, case in ipairs(require("./shared/SpellPoseCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			spell = spellPoseData,
			driver = meleePoseDriver,
			poses = meleePoseSubject.poses,
			grips = weaponGrips,
			catalog = spellCatalog,
			read = fs.readFile,
		},
	})
end
-- The bow draw fitted to five measured bodies.
for _, case in ipairs(require("./shared/BowIKCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			ik = bowIK,
			ranged = rangedPose,
			data = rangedPoseData,
			sample = poseSample,
			guard = raceGuard,
			CFrame = roblox.CFrame,
			Vector3 = roblox.Vector3,
		},
	})
end
-- The spear throw pose from every race guard, on the same offline model.
local throwSubject = table.clone(raceSubject)
throwSubject.throw = throwPoseData
throwSubject.ranged = rangedPose
throwSubject.sample = poseSample
throwSubject.kit = (require("./shared/RaceGuardCases") :: any).kit
for _, case in ipairs(require("./shared/ThrowPoseCases")) do
	table.insert(suites, { case = case, subject = throwSubject })
end
-- Combat legs per race: the foot IK of MovementPose with the real movement, guard and swing scripts together.
local fighterSubject: any = {
	race = raceSubject,
	guard = raceGuard,
	pose = movementPose,
	visualDefs = movementPoseShieldDefs,
	shieldDefs = shieldDefs,
	dash = dodgeDash,
	driver = meleePoseDriver,
	directional = directionalPoseData,
	orc = orcSwordPoses,
	human = humanSwordPoses,
	raceSword = raceSwordPoses,
	rules = directionalMeleeRules,
	items = catalog,
	melee = meleePoseSubject.poses,
	animations = meleePoseSubject.animations,
	trail = meleePoseSubject.trail,
	combo = meleeCombo,
	pathReport = jointWriterSubject.pathReport,
	grips = weaponGrips,
	defs = weaponDefs,
	CFrame = roblox.CFrame,
	Vector3 = roblox.Vector3,
	load = jointWriterSubject.load,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/LegStanceCases")) do
	table.insert(suites, { case = case, subject = fighterSubject })
end
-- Combat poses with a shield: the disc on the race bodies, guard, block and swings through the same real scripts.
for _, case in ipairs(require("./shared/ShieldPoseCases")) do
	table.insert(suites, { case = case, subject = fighterSubject })
end
-- The overhead strike of a sword from behind a worn shield: both variant clips on the same bodies and scripts.
for _, case in ipairs(require("./shared/ShieldStrikeCases")) do
	table.insert(suites, { case = case, subject = fighterSubject })
end
-- The library sword cuts behind the switch EldoriaLibraryCombat: retiming, choice of the clip, the real scripts, the mirror.
local combatSubject = table.clone(fighterSubject)
combatSubject.combat = combatClips
combatSubject.sample = poseSample
for _, case in ipairs(require("./shared/CombatClipsCases")) do
	table.insert(suites, { case = case, subject = combatSubject })
end
-- The Orc's own sword and shield clips, his sword grip, and what both leave alone for the other races.
for _, case in ipairs(require("./shared/OrcSwordPoseCases")) do
	table.insert(suites, { case = case, subject = fighterSubject })
end
for _, case in ipairs(require("./shared/RaceSwordPoseCases")) do
	table.insert(suites, { case = case, subject = fighterSubject })
end
-- Ready stances with bow and crossbow: the real bow, guard, movement and swing scripts on one joint writer.
local bowSubject = table.clone(fighterSubject)
bowSubject.ranged = rangedPoseData
bowSubject.parts = rangedParts
bowSubject.roblox = roblox
bowSubject.bowModules = {
	BowAim = bowAim,
	BowIK = bowIK,
	BowIntent = bowIntent,
	MouseAim = mouseAim,
	PoseSample = poseSample,
	RangedPose = rangedPose,
	RangedPoseData = rangedPoseData,
	RangedWeapon = loadPure("src/shared/Eldoria/RangedWeapon.luau", "RangedWeapon"),
	RangedWeaponParts = rangedParts,
	ShotPath = shotPath,
}
for _, case in ipairs(require("./shared/BowStanceCases")) do
	table.insert(suites, { case = case, subject = bowSubject })
end
-- Hips toward the travel while strafing: the pure yaw, and the real strafe script next to all the scripts above.
local strafeSubject = table.clone(bowSubject)
strafeSubject.strafe =
	jointWriterSubject.load("src/shared/Eldoria/StrafeYaw.luau", { CFrame = roblox.CFrame })
combatSubject.strafe = strafeSubject.strafe -- CombatClipsCases runs its swings in the world of SwordGuardCases
strafeSubject.bowModules = table.clone(bowSubject.bowModules)
strafeSubject.bowModules.StrafeYaw = strafeSubject.strafe
for _, case in ipairs(require("./shared/StrafeYawCases")) do
	table.insert(suites, { case = case, subject = strafeSubject })
end
-- Library movement clips: the pure choice, the real client script on the real clips, and the server switch.
local movementSubject = table.clone(strafeSubject)
movementSubject.clips = loadPure("src/shared/Eldoria/MovementClips.luau", "MovementClips")
movementSubject.registry = table.clone(animationRegistry)
movementSubject.registry.clip = function(id: any): any
	return animationRegistry.clip(id, function(name: string): any
		return loadPure("src/shared/Eldoria/AnimationClips/" .. name .. ".luau", name)
	end)
end
movementSubject.races = raceData
movementSubject.adapter = survivorCoreAdapter
movementSubject.throw = loadPure("src/shared/Eldoria/SpearThrow.luau", "SpearThrow")
movementSubject.movementModules = {
	AnimationRegistry = movementSubject.registry,
	MovementClips = movementSubject.clips,
	PoseSample = poseSample,
	RaceData = raceData,
	RangedWeapon = strafeSubject.bowModules.RangedWeapon,
	SpearThrow = movementSubject.throw,
	SwingObserver = raceSubject.modules.SwingObserver,
}
for _, case in ipairs(require("./shared/MovementClipsCases")) do
	table.insert(suites, { case = case, subject = movementSubject })
end
-- The four sword guards of the directional melee prototype through all the scripts above.
for _, case in ipairs(require("./shared/SwordGuardCases")) do
	table.insert(suites, { case = case, subject = strafeSubject })
end
-- The Orc's shield block per direction through the same scripts.
for _, case in ipairs(require("./shared/OrcBlockPoseCases")) do
	table.insert(suites, { case = case, subject = strafeSubject })
end

-- Vendored SurvivorCore: provenance plus the mapping, single-authority and read-only-persistence guards.
local function listLuau(directory: string, out: { string }?): { string }
	local result = out or {}
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if path == "src/shared/SurvivorCore" then
			-- moved SurvivorCore tree is not Eldoria-owned scan scope until slice S3
			continue
		elseif fs.isDir(path) then
			listLuau(path, result)
		elseif string.match(name, "%.luau$") then
			table.insert(result, path)
		end
	end
	return result
end

-- The input layer: key map, rules, the real EldoriaInput and how panels close.
for _, case in ipairs(require("./shared/InputMapCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			map = inputMap,
			rules = inputRules,
			aim = mouseAim,
			fakes = clientWorldSubject.fakes,
			roblox = roblox,
			load = clientWorldSubject.load,
			read = fs.readFile,
			list = listLuau,
		},
	})
end
-- Touch HUD: layout, texts and source guards, and the real script in the fake client world.
local touchWorldSubject = table.clone(clientWorldSubject)
touchWorldSubject.modules = table.clone(clientWorldSubject.modules)
for _, name in ipairs({
	"BreathRules",
	"GameMode",
	"HealingUse",
	"HudIconAtlas",
	"HudRules",
	"ItemIconImages",
	"ItemIcons",
	"LoadReadiness",
	"Loc",
	"QuestDefs",
	"SlotKinds",
	"UiLayout",
	"UiTheme",
}) do
	touchWorldSubject.modules[name] = loadPure("src/shared/Eldoria/" .. name .. ".luau", name)
end
touchWorldSubject.modules.SurvivorCoreAdapter = survivorCoreAdapter
for _, case in ipairs(require("./shared/TouchHudCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			layout = loadPure("src/shared/Eldoria/UiLayout.luau", "UiLayout"),
			quests = loadPure("src/shared/Eldoria/QuestDefs.luau", "QuestDefs"),
			loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
			map = inputMap,
			world = touchWorldSubject,
			read = fs.readFile,
			list = listLuau,
		},
	})
end
-- Unfiltered walk for guards that must also cover src/shared/SurvivorCore (no skip).
local function listAll(directory: string, out: { string }?): { string }
	local result = out or {}
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			listAll(path, result)
		elseif string.match(name, "%.luau$") or string.match(name, "%.json$") then
			table.insert(result, path)
		end
	end
	return result
end
local function countFiles(directory: string): number
	local n = 0
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			n += countFiles(path)
		else
			n += 1
		end
	end
	return n
end
local guardIo = {
	read = fs.readFile,
	exists = fs.isFile,
	countFiles = countFiles,
	list = listLuau,
	listAll = listAll,
	decodeJson = function(text: string): any
		return serde.decode("json", text)
	end,
}
for _, case in ipairs(require("./shared/SurvivorCoreGuardCases")) do
	table.insert(suites, { case = case, subject = guardIo })
end
for _, case in ipairs(require("./shared/RaceBodyCases")) do
	table.insert(suites, { case = case, subject = guardIo })
end
for _, case in ipairs(require("./shared/EnemyPlacementCases")) do
	table.insert(suites, { case = case, subject = guardIo })
end
local arenaRules = luau.load(fs.readFile("src/shared/Eldoria/ArenaRules.luau"), {
	debugName = "ArenaRules",
	injectGlobals = true,
})()
local arenaSubject = table.clone(arenaRules)
arenaSubject.io = guardIo
for _, case in ipairs(require("./shared/ArenaCases")) do
	table.insert(suites, { case = case, subject = arenaSubject })
end
local creaturePose = luau.load(fs.readFile("src/shared/Eldoria/CreaturePose.luau"), {
	debugName = "CreaturePose",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/CreaturePoseCases")) do
	table.insert(suites, { case = case, subject = { pose = creaturePose, io = guardIo } })
end
for _, case in ipairs(require("./shared/CreatureQuadPoseCases")) do
	table.insert(suites, { case = case, subject = { pose = creaturePose, io = guardIo } })
end
local creatureCue = luau.load(fs.readFile("src/shared/Eldoria/CreatureCue.luau"), {
	debugName = "CreatureCue",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/CreatureCueCases")) do
	table.insert(suites, { case = case, subject = { cue = creatureCue, io = guardIo } })
end
local creatureMotion = luau.load(fs.readFile("src/shared/Eldoria/CreatureMotion.luau"), {
	debugName = "CreatureMotion",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/CreatureMotionCases")) do
	table.insert(suites, { case = case, subject = { motion = creatureMotion, io = guardIo } })
end
local enemyWolfClip = luau.load(fs.readFile("src/shared/Eldoria/EnemyWolfClip.luau"), {
	debugName = "EnemyWolfClip",
	injectGlobals = true,
})()
local enemyWolfClips = luau.load(fs.readFile("src/shared/Eldoria/WildlifeClips.luau"), {
	debugName = "WildlifeClips",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/EnemyWolfClipCases")) do
	table.insert(suites, {
		case = case,
		subject = { choice = enemyWolfClip, clips = enemyWolfClips, read = fs.readFile },
	})
end
local creatureMoves = luau.load(fs.readFile("src/shared/Eldoria/CreatureMoves.luau"), {
	debugName = "CreatureMoves",
	environment = {
		script = { Parent = { CreatureCue = creatureCue } },
		require = function(module: any): any
			assert(module == creatureCue, "CreatureMoves may only require CreatureCue")
			return module
		end,
	},
	injectGlobals = true,
})()
-- Enemy attack wind-up: per-type profiles, the pure land/whiff rule and source-text guards.
local enemyAttackProfiles = luau.load(fs.readFile("src/shared/Eldoria/EnemyAttackProfiles.luau"), {
	debugName = "EnemyAttackProfiles",
	injectGlobals = true,
})()
local attackWindup = luau.load(fs.readFile("src/shared/SurvivorCore/systems/AttackWindup.luau"), {
	debugName = "AttackWindup",
	injectGlobals = true,
})()
-- S3 incoming damage hook (armor): the pure module, loaded fresh per case, plus source-text guards.
local incomingDamageSource = fs.readFile("src/shared/SurvivorCore/systems/IncomingDamage.luau")
for _, case in ipairs(require("./shared/IncomingDamageCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			load = function()
				return luau.load(incomingDamageSource, {
					debugName = "IncomingDamage",
					injectGlobals = true,
				})()
			end,
			read = fs.readFile,
		},
	})
end
-- Vendor LoadGate (bow ammo spend) and its source-text guards.
local loadGateSource = fs.readFile("src/shared/SurvivorCore/systems/LoadGate.luau")
for _, case in ipairs(require("./shared/LoadGateCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			load = function()
				return luau.load(loadGateSource, { debugName = "LoadGate", injectGlobals = true })()
			end,
			read = fs.readFile,
		},
	})
end
for _, case in ipairs(require("./shared/EnemyAttackCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			profiles = enemyAttackProfiles,
			windup = attackWindup,
			adapter = survivorCoreAdapter,
			io = guardIo,
		},
	})
end

-- UI foundation: pure theme/icon/layout data plus source guards for UiKit and the gallery.
local uiTheme = luau.load(fs.readFile("src/shared/Eldoria/UiTheme.luau"), {
	debugName = "UiTheme",
	injectGlobals = true,
})()
local itemIcons = luau.load(fs.readFile("src/shared/Eldoria/ItemIcons.luau"), {
	debugName = "ItemIcons",
	injectGlobals = true,
})()
local itemIconImages = luau.load(fs.readFile("src/shared/Eldoria/ItemIconImages.luau"), {
	debugName = "ItemIconImages",
	injectGlobals = true,
})()
local uiLayout = luau.load(fs.readFile("src/shared/Eldoria/UiLayout.luau"), {
	debugName = "UiLayout",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/UiKitCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			icons = itemIcons,
			images = itemIconImages,
			theme = uiTheme,
			layout = uiLayout,
			items = catalog.Items,
			read = fs.readFile,
		},
	})
end

-- U3: character sheet and crafting helpers (UiLayout) plus source guards for the new module.
for _, case in ipairs(require("./shared/CharacterSheetCases")) do
	table.insert(suites, {
		case = case,
		subject = { layout = uiLayout, read = fs.readFile },
	})
end

-- Race selection screen: pure layout (RaceSelectLayout) and source guards.
local raceSelectLayout = luau.load(fs.readFile("src/shared/Eldoria/RaceSelectLayout.luau"), {
	debugName = "RaceSelectLayout",
	injectGlobals = true,
})()
local function raceSelectData(name: string): any
	return luau.load(fs.readFile(`src/server/{name}.luau`), { debugName = name, injectGlobals = true })()
end
local raceSelectSubject = {
	layout = raceSelectLayout,
	read = fs.readFile,
	figures = raceSelectData("RobeliorRaceFigureManifest"),
	human = raceSelectData("KitManifestRobeliorHumanM"),
}
for _, case in ipairs(require("./shared/RaceSelectLayoutCases")) do
	table.insert(suites, { case = case, subject = raceSelectSubject })
end

-- Avatar portrait: pure placement (UiLayout.portraitRect) and source guards.
-- The window size is DERIVED from the real equipment cells (EquipmentView + EquipmentCore), both cores.
local portraitEquipmentCore = luau.load(fs.readFile("src/shared/Eldoria/EquipmentCore.luau"), {
	debugName = "EquipmentCore",
	injectGlobals = true,
})()
local portraitEquipmentView = luau.load(fs.readFile("src/shared/Eldoria/EquipmentView.luau"), {
	debugName = "EquipmentView",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/AvatarPortraitCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			layout = uiLayout,
			view = portraitEquipmentView,
			core = portraitEquipmentCore,
			create = portraitEquipmentCore.create,
			read = fs.readFile,
			roblox = roblox,
			loadVisual = function(source: string)
				return luau.load(source, {
					environment = { Instance = roblox.Instance },
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- G2a: pure per-player layout owner on GridInventory, against the real ItemData footprints.
local gridInventoryForOwner = luau.load(fs.readFile("src/shared/Eldoria/GridInventory.luau"), {
	debugName = "GridInventory",
	injectGlobals = true,
})()
local gridOwner = luau.load(fs.readFile("src/shared/Eldoria/GridOwner.luau"), {
	debugName = "GridOwner",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GridOwnerCases")) do
	table.insert(suites, {
		case = case,
		subject = { owner = gridOwner, grid = gridInventoryForOwner, items = catalog.Items },
	})
end

-- Game mode rules (normal mode has no Hunger/Thirst; hardcore mode does) and its source gates.
local gameMode = luau.load(fs.readFile("src/shared/Eldoria/GameMode.luau"), {
	debugName = "GameMode",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GameModeCases")) do
	table.insert(suites, { case = case, subject = { mode = gameMode, read = fs.readFile } })
end

-- L7b-1: pure ground-bag core (ADR 0021) plus source guards.
local groundBagCore = luau.load(fs.readFile("src/shared/Eldoria/GroundBagCore.luau"), {
	debugName = "GroundBagCore",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GroundBagCoreCases")) do
	table.insert(suites, {
		case = case,
		subject = { core = groundBagCore, read = fs.readFile, list = listLuau },
	})
end

-- L7b-2: ground-bag service (injected fakes; the module requires nothing).
local groundBagService = luau.load(fs.readFile("src/server/GroundBagService.luau"), {
	debugName = "GroundBagService",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GroundBagServiceCases")) do
	table.insert(suites, {
		case = case,
		subject = { service = groundBagService, core = groundBagCore, read = fs.readFile, list = listLuau },
	})
end

-- G2b-1: pure capacity gate plus the vendor Inventory seam. The REAL vendor systems/Inventory.luau is
-- loaded in Lune with a fake Roblox environment (fake Player attributes and registries); each call
-- returns a fresh module copy so the module-level state (started, capacity gate) is isolated.
local inventoryTypesForVendor = luau.load(fs.readFile("src/shared/SurvivorCore/shared/InventoryTypes.luau"), {
	debugName = "InventoryTypes",
	injectGlobals = true,
})()
local function loadModule(path, name)
	return luau.load(fs.readFile(path), { debugName = name, injectGlobals = true })()
end
-- The real gate on a real item ledger (ADR 0027); the fixture only creates the records of the fake players.
local inventoryGate = require("./shared/LedgerGateFixture").wrap({
	gate = loadModule("src/shared/Eldoria/InventoryGate.luau", "InventoryGate"),
	ItemLedger = loadModule("src/shared/Eldoria/ItemLedger.luau", "ItemLedger"),
	LedgerStore = loadModule("src/server/LedgerStore.luau", "LedgerStore"),
	LedgerGridOps = loadModule("src/server/LedgerGridOps.luau", "LedgerGridOps"),
	EquipmentCore = loadModule("src/shared/Eldoria/EquipmentCore.luau", "EquipmentCore"),
	ItemRules = loadModule("src/server/ItemRules.luau", "ItemRules"),
})
local function newVendor(extraDefs)
	local function node(path)
		return setmetatable({ _path = path }, {
			__index = function(_, key)
				local nextPath = table.clone(path)
				if key == "Parent" then
					table.remove(nextPath)
				else
					table.insert(nextPath, key)
				end
				return node(nextPath)
			end,
		})
	end
	local defs = {}
	for id in pairs(catalog.Items) do
		defs[id] = { id = id, stack = 2147483647 }
	end
	for id, def in pairs(extraDefs or {}) do
		defs[id] = def
	end
	local noop = function() end
	local fakes = {
		registries = {
			Items = {
				get = function(id)
					return defs[id]
				end,
				getAll = function()
					return defs
				end,
			},
		},
		["systems/SurvivalStats"] = {},
		["shared/InventoryConfig"] = {
			get = function()
				return {
					BasePocketSlots = 64,
					BasePocketWeight = 1000,
					HotbarSize = 9,
					UseCooldownSeconds = 0,
				}
			end,
		},
		["shared/InventoryTypes"] = inventoryTypesForVendor,
		["shared/ItemData"] = { publish = noop },
		["shared/Remotes"] = {
			event = function()
				return { OnServerEvent = { Connect = noop } }
			end,
		},
		["foundation/Hooks"] = { run = noop },
		["foundation/EventBridge"] = { fire = noop },
	}
	local fakeGame = {
		GetService = function(_, name)
			if name == "Players" then
				return {
					GetPlayers = function()
						return {}
					end,
					PlayerAdded = { Connect = noop },
					PlayerRemoving = { Connect = noop },
				}
			end
			return {
				IsServer = function()
					return true
				end,
			}
		end,
	}
	local function fakeRequire(target)
		local fake = fakes[table.concat(target._path, "/")]
		assert(fake ~= nil, "vendor requires an unknown module: " .. table.concat(target._path, "/"))
		return fake
	end
	local inventory = luau.load(fs.readFile("src/shared/SurvivorCore/systems/Inventory.luau"), {
		debugName = "VendorInventory",
		injectGlobals = true,
		environment = { game = fakeGame, script = node({ "systems", "Inventory" }), require = fakeRequire },
	})()
	inventory.start()
	-- G2b-2b-1: the REAL vendor systems/Crafting.luau bound to this inventory copy (fake Recipes).
	local function loadCrafting(recipes)
		local cfakes = table.clone(fakes)
		cfakes["systems/Inventory"] = inventory
		cfakes.registries = {
			Items = fakes.registries.Items,
			Recipes = {
				get = function(id)
					return recipes[id]
				end,
				getAll = function()
					return recipes
				end,
			},
		}
		cfakes["shared/RecipeData"] = { publish = noop }
		cfakes["shared/CraftingConfig"] = {
			get = function()
				return {}
			end,
		}
		local function craftingRequire(target)
			local fake = cfakes[table.concat(target._path, "/")]
			assert(
				fake ~= nil,
				"vendor Crafting requires an unknown module: " .. table.concat(target._path, "/")
			)
			return fake
		end
		return luau.load(fs.readFile("src/shared/SurvivorCore/systems/Crafting.luau"), {
			debugName = "VendorCrafting",
			injectGlobals = true,
			environment = {
				game = fakeGame,
				script = node({ "systems", "Crafting" }),
				require = craftingRequire,
			},
		})()
	end
	local function newPlayer(maxSlots)
		local attrs = {}
		local player = {}
		function player.GetAttribute(_, key)
			return attrs[key]
		end
		function player.SetAttribute(_, key, value)
			attrs[key] = value
		end
		function player.GetAttributes()
			return table.clone(attrs)
		end
		attrs.MaxInvSlots = maxSlots
		attrs.MaxCarryWeight = 1000
		attrs.CarryWeight = 0
		return player
	end
	return inventory, newPlayer, loadCrafting
end
for _, case in ipairs(require("./shared/InventoryGateCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			items = catalog.Items,
			newVendor = newVendor,
			adapter = survivorCoreAdapter,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- SC-03 slice 1: the REAL vendor systems/Combat.luau in a fake server environment (same node/require
-- scheme as newVendor). Each call returns a fresh module copy plus recorders: Remotes.event creations,
-- OnServerEvent handlers and FireClient payloads, Inventory.remove calls, and a settable fake os.clock.
-- Workspace:Raycast always misses; Vector3 is Lune's roblox.Vector3 (typeof == "Vector3").
local function newSignal(): any
	local handlers = {}
	return {
		Connect = function(_, handler)
			local entry = { handler = handler }
			table.insert(handlers, entry)
			return {
				Disconnect = function()
					local at = table.find(handlers, entry)
					if at then
						table.remove(handlers, at)
					end
				end,
			}
		end,
		Fire = function(_, ...)
			for _, entry in ipairs(table.clone(handlers)) do
				entry.handler(...)
			end
		end,
		count = function()
			return #handlers
		end,
	}
end
-- A fake HumanoidRootPart. The CFrame gives only the turn (default: looks along -Z); tests move `Position` alone.
local function newRoot(position: any, size: any?, turn: any?): any
	return {
		Position = position,
		Size = size or roblox.Vector3.new(2, 2, 1),
		CFrame = turn or roblox.CFrame.new(),
	}
end
-- A living fake player for the bow tests. hold / respawn / die change the state and fire the engine
-- signals; with `silent` they change the state only (proves a check does not depend on the signals).
local function newArcher(): any
	local archer = {}
	local function attributes(target: any): any
		local attrs = {}
		function target.GetAttribute(_, key)
			return attrs[key]
		end
		function target.SetAttribute(_, key, value)
			attrs[key] = value
		end
		return target
	end
	local function newCharacter(): any
		local character = attributes({ humanoid = { Health = 100, Died = newSignal() }, tool = nil })
		local root = newRoot(roblox.Vector3.new(0, 3, 0))
		character.PrimaryPart = root
		function character.FindFirstChildOfClass(_, className)
			return if className == "Humanoid"
				then character.humanoid
				elseif className == "Tool" then character.tool
				else nil
		end
		function character.FindFirstChild(_, name)
			return if name == "HumanoidRootPart" then root else nil
		end
		return character
	end
	local player = { Name = "Tester", Character = newCharacter(), CharacterAdded = newSignal() }
	archer.player = player
	function archer.newTool(itemId: string): any
		local tool = attributes({ Name = itemId, Unequipped = newSignal(), AncestryChanged = newSignal() })
		tool:SetAttribute("_ItemId", itemId)
		return tool
	end
	-- Puts `tool` (or nothing) into the hand; the old Tool leaves the character.
	function archer.holdTool(tool: any, silent: boolean?)
		local character = player.Character
		local old = character.tool
		character.tool = tool
		if tool then
			tool.Parent = character
		end
		if old and old ~= tool then
			old.Parent = "Backpack"
			if not silent then
				old.Unequipped:Fire()
				old.AncestryChanged:Fire()
			end
		end
	end
	function archer.hold(itemId: string?, silent: boolean?): any
		local tool = if itemId then archer.newTool(itemId) else nil
		archer.holdTool(tool, silent)
		return tool
	end
	function archer.die(silent: boolean?)
		player.Character.humanoid.Health = 0
		if not silent then
			player.Character.humanoid.Died:Fire()
		end
	end
	function archer.respawn(silent: boolean?): any
		player.Character = newCharacter()
		if not silent then
			player.CharacterAdded:Fire(player.Character)
		end
		return player.Character
	end
	return archer
end
local combatSource = fs.readFile("src/shared/SurvivorCore/systems/Combat.luau")
-- The real arc simulation: vendor Combat gets this module, BallisticsCases test it directly.
local ballistics = luau.load(fs.readFile("src/shared/SurvivorCore/systems/Ballistics.luau"), {
	debugName = "Ballistics",
	environment = { Vector3 = roblox.Vector3 },
	injectGlobals = true,
})()
local shotBroadcast = loadPure("src/shared/SurvivorCore/systems/ShotBroadcast.luau", "ShotBroadcast")
local function newCombat(defs: { [string]: any })
	local function node(path)
		return setmetatable({ _path = path }, {
			__index = function(_, key)
				local nextPath = table.clone(path)
				if key == "Parent" then
					table.remove(nextPath)
				else
					table.insert(nextPath, key)
				end
				return node(nextPath)
			end,
		})
	end
	local noop = function() end
	local rec = {
		now = 100,
		created = {} :: { string },
		handlers = {} :: { [string]: { (...any) -> () } },
		fired = {} :: { { player: any, name: string, payload: any } },
		removed = {} :: { { player: any, itemId: string, qty: number } },
		removeResult = true,
		notOwned = {} :: { [string]: boolean }, -- item ids the fake ledger (Inventory.has) denies
		loaded = true, -- LoadGate answer
		onRemove = nil :: (() -> ())?, -- runs inside Inventory.remove (re-entrancy)
		timers = {} :: { { at: number, run: () -> () } }, -- pending task.delay calls
		playerRemoving = newSignal(),
		raycasts = 0,
		onRaycast = nil :: ((from: any, segment: any) -> any)?, -- answers a raycast (default: no hit)
		players = {} :: { any }, -- Players:GetPlayers (default: nobody, so no BowShot is sent)
		mobs = {} :: { any }, -- models Mobs.getActive returns
		damaged = {} :: { { model: any, damage: number, player: any } },
		hooks = {} :: { { name: string, ctx: any } }, -- Hooks.run calls
		interrupts = {} :: { { model: any, seconds: number, damagedBefore: number } }, -- Mobs.interrupt calls
		incoming = {} :: { any }, -- IncomingDamage.apply calls: { victim, damage, source, from, direction, attacker, tier }
		onIncoming = nil :: ((...any) -> (number, string?))?, -- answers IncomingDamage.apply instead of the fake
		outcome = nil :: string?, -- second answer of IncomingDamage.apply; anything but "hit" deals 0
		playerOf = {} :: { [any]: any }, -- character -> player, for Players:GetPlayerFromCharacter
		friendlyFire = false,
		raiseOn = nil :: string?, -- FireClient of the remote with this name raises
		-- The "Combat" Config section's Bow part; a test may change it (same values as the vendor defaults, checked
		-- by AimCompensationCases).
		bowConfig = {
			StepSize = 4,
			Cooldown = 0.35,
			MinDrawDamageMult = 0.3,
			Gravity = 80,
			MaxRange = 300,
			ProjectileSpeed = 180,
			AimCompensation = true,
			ShotBroadcastRadius = 250,
		} :: { [string]: any },
		onHook = nil :: any,
		module = nil :: any,
		newRoot = newRoot,
		start = nil :: any, -- module.start with the front arc rule the Port gives it (Combat requires one)
		advance = nil :: any,
	}
	local remotes: { [string]: any } = {}
	local fakes = {
		registries = {
			Items = {
				get = function(id)
					return defs[id]
				end,
			},
		},
		["systems/Mobs"] = {
			getActive = function()
				return rec.mobs
			end,
			isMob = function(model)
				return table.find(rec.mobs, model) ~= nil
			end,
			damage = function(model, damage, player)
				table.insert(rec.damaged, { model = model, damage = damage, player = player })
			end,
			interrupt = function(model, seconds)
				table.insert(
					rec.interrupts,
					{ model = model, seconds = seconds, damagedBefore = #rec.damaged }
				)
				return true
			end,
		},
		["systems/Ballistics"] = ballistics,
		["systems/ShotBroadcast"] = shotBroadcast,
		["systems/LoadGate"] = {
			allows = function()
				return rec.loaded
			end,
		},
		["systems/IncomingDamage"] = {
			apply = function(victim, damage, source, from, direction, attacker, tier)
				table.insert(rec.incoming, {
					victim = victim,
					damage = damage,
					source = source,
					from = from,
					direction = direction,
					attacker = attacker,
					tier = tier,
				})
				if rec.onIncoming then
					return rec.onIncoming(victim, damage, source, from, direction)
				end
				if rec.outcome then
					return if rec.outcome == "hit" then damage else 0, rec.outcome
				end
				return damage
			end,
		},
		["systems/Inventory"] = {
			has = function(_, itemId)
				return rec.notOwned[itemId] ~= true
			end,
			remove = function(player, itemId, qty)
				table.insert(rec.removed, { player = player, itemId = itemId, qty = qty })
				if rec.onRemove then
					rec.onRemove()
				end
				return rec.removeResult
			end,
		},
		["foundation/Hooks"] = {
			run = function(name, ctx)
				table.insert(rec.hooks, { name = name, ctx = ctx })
				if rec.onHook then
					rec.onHook(name, ctx)
				end
			end,
		},
		["foundation/EventBridge"] = { fire = noop },
		["shared/Remotes"] = {
			event = function(name: string)
				local existing = remotes[name]
				if existing then
					return existing
				end
				table.insert(rec.created, name)
				local remote = {
					OnServerEvent = {
						Connect = function(_, handler)
							rec.handlers[name] = rec.handlers[name] or {}
							table.insert(rec.handlers[name], handler)
							return { Disconnect = noop }
						end,
					},
					FireClient = function(_, player, payload)
						assert(rec.raiseOn ~= name, "test: a raising send")
						table.insert(rec.fired, { player = player, name = name, payload = payload })
					end,
				}
				remotes[name] = remote
				return remote
			end,
		},
		["shared/CombatConfig"] = {
			get = function()
				return {
					RequireLineOfSight = true,
					FriendlyFire = rec.friendlyFire,
					MeleeCooldown = 0.6,
					MeleeRange = 8,
					Bow = rec.bowConfig,
				}
			end,
		},
	}
	local fakeServices = {
		Players = {
			GetPlayers = function()
				return rec.players
			end,
			GetPlayerFromCharacter = function(_, character)
				return rec.playerOf[character]
			end,
			PlayerRemoving = rec.playerRemoving,
		},
		Workspace = {
			Raycast = function(_, from, segment)
				rec.raycasts += 1
				if rec.onRaycast then
					return rec.onRaycast(from, segment)
				end
				return nil
			end,
			-- Offset from os.clock, so a test can tell which clock stamped a value.
			GetServerTimeNow = function()
				return rec.now + 5000
			end,
		},
		RunService = {
			IsServer = function()
				return true
			end,
		},
	}
	local fakeTask = {
		delay = function(seconds: number, run: () -> ())
			local timer = { at = rec.now + seconds, run = run }
			table.insert(rec.timers, timer)
			return timer
		end,
		cancel = function(timer: any)
			local at = table.find(rec.timers, timer)
			assert(at ~= nil, "task.cancel on a finished or unknown timer")
			table.remove(rec.timers, at)
		end,
	}
	-- Moves the fake clock and runs the timers that became due.
	rec.advance = function(seconds: number)
		rec.now += seconds
		for _, timer in ipairs(table.clone(rec.timers)) do
			local at = table.find(rec.timers, timer)
			if at ~= nil and timer.at <= rec.now then
				table.remove(rec.timers, at)
				timer.run()
			end
		end
	end
	local fakeGame = {
		GetService = function(_, name)
			local service = fakeServices[name]
			assert(service ~= nil, "Combat requires an unknown service: " .. tostring(name))
			return service
		end,
	}
	local function fakeRequire(target)
		local fake = fakes[table.concat(target._path, "/")]
		assert(fake ~= nil, "vendor Combat requires an unknown module: " .. table.concat(target._path, "/"))
		return fake
	end
	local fakeOs = table.clone(os)
	fakeOs.clock = function()
		return rec.now
	end
	rec.module = luau.load(combatSource, {
		debugName = "VendorCombat",
		injectGlobals = true,
		environment = {
			game = fakeGame,
			script = node({ "systems", "Combat" }),
			require = fakeRequire,
			os = fakeOs,
			task = fakeTask,
			Vector3 = roblox.Vector3,
			RaycastParams = {
				new = function()
					return {}
				end,
			},
			Enum = { RaycastFilterType = { Exclude = "Exclude" } },
		},
	})()
	rec.start = function(options: any?)
		local given: any = table.clone(options or {})
		given.inFrontCone = given.inFrontCone or directionalMeleeRules.inFrontCone
		return rec.module.start(given)
	end
	return rec
end
lateCombat.newCombat, lateCombat.newArcher = newCombat, newArcher
for _, case in ipairs(require("./shared/CombatBowGateCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			newCombat = newCombat,
			newArcher = newArcher,
			Vector3 = roblox.Vector3,
			read = fs.readFile,
			listAll = listAll,
			adapter = survivorCoreAdapter,
			items = catalog.Items,
			ranged = rangedWeapon,
		},
	})
end
-- Directional melee prototype, slice 2: the swing of the same real Combat.luau with the real rules.
for _, case in ipairs(require("./shared/DirectionalSwingCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			newCombat = newCombat,
			newArcher = newArcher,
			rules = directionalMeleeRules,
			Vector3 = roblox.Vector3,
		},
	})
end
-- Combat feedback: the messages of the same real Combat.luau, and the client scripts in the fake client world.
for _, case in ipairs(require("./shared/CombatFeedbackCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			newCombat = newCombat,
			newArcher = newArcher,
			Vector3 = roblox.Vector3,
			path = shotPath,
			driver = meleePoseDriver,
			client = clientWorldSubject,
			cooldownGate = cooldownGate,
		},
	})
end
-- Slice 3a: Studio-only bow switch and the draw/release hardening of the same real Combat.luau.
local bowConfig = loadPure("src/shared/Eldoria/BowConfig.luau", "BowConfig")
for _, case in ipairs(require("./shared/BowConfigCases")) do
	table.insert(
		suites,
		{ case = case, subject = { config = bowConfig, read = fs.readFile, listAll = listAll } }
	)
end
for _, case in ipairs(require("./shared/BowDrawCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			newCombat = newCombat,
			newArcher = newArcher,
			config = bowConfig,
			Vector3 = roblox.Vector3,
		},
	})
end

-- B1: the pure arc simulation (vendor Ballistics), its use by the same real Combat.luau and the ammoDrag data.
for _, case in ipairs(require("./shared/BallisticsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			ballistics = ballistics,
			newCombat = newCombat,
			newArcher = newArcher,
			Vector3 = roblox.Vector3,
			adapter = survivorCoreAdapter,
			items = catalog.Items,
			ranged = rangedWeapon,
			read = fs.readFile,
		},
	})
end

-- B2: aim compensation, with the shipped defaults of the real vendor CombatConfig and the real client aim maths.
local combatDefaults = luau.load(fs.readFile("src/shared/SurvivorCore/shared/CombatConfig.luau"), {
	debugName = "CombatConfig",
	injectGlobals = true,
	environment = {
		script = { Parent = { Parent = { foundation = { Config = "Config" } } } },
		require = function()
			return { defineSection = function() end }
		end,
	},
})().DEFAULTS
for _, case in ipairs(require("./shared/AimCompensationCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			ballistics = ballistics,
			defaults = combatDefaults,
			aim = loadPure("src/shared/Eldoria/BowAim.luau", "BowAim"),
			newCombat = newCombat,
			newArcher = newArcher,
			Vector3 = roblox.Vector3,
			items = catalog.Items,
			read = fs.readFile,
		},
	})
end

-- B3: visible shots: the pure vendor ShotBroadcast, its use by the same real Combat.luau, and the pure client ShotPath.
for _, case in ipairs(require("./shared/BowShotCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			broadcast = shotBroadcast,
			path = shotPath,
			defaults = combatDefaults,
			newCombat = newCombat,
			newArcher = newArcher,
			Vector3 = roblox.Vector3,
			read = fs.readFile,
		},
	})
end

-- Swings of other players: the pure rules, the counter in the same real Combat.luau, MeleeAnimator:playRemote and the
-- real observer client script with fakes.
local swingObserver = jointWriterSubject.load("src/shared/Eldoria/SwingObserver.luau", {
	script = {
		Parent = {
			MeleeAnimations = meleePoseSubject.animations,
			MeleeCombo = meleeCombo,
			RangedWeapon = rangedWeapon,
		},
	},
	require = function(module: any): any
		return module
	end,
})
for _, case in ipairs(require("./shared/SwingObserverCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			observer = swingObserver,
			newCombat = newCombat,
			newArcher = newArcher,
			fakes = require("./shared/RobloxFakes"),
			load = jointWriterSubject.load,
			read = fs.readFile,
			roblox = roblox,
			modules = {
				DirectionalMeleeRules = directionalMeleeRules,
				DirectionalSwing = directionalSwing,
				ItemData = catalog,
				MeleeAnimations = meleePoseSubject.animations,
				MeleeCombo = meleeCombo,
				MeleePathReport = jointWriterSubject.pathReport,
				MeleePoseDriver = meleePoseDriver,
				MovementPose = movementPose,
				ShieldDefs = shieldDefs,
				SwingObserver = swingObserver,
				TrailMarkers = meleePoseSubject.trail,
			},
		},
	})
end

-- G2b-2b-1: pure grant logic of the Port (InventoryGrants) on the REAL vendor Inventory + Crafting.
local inventoryGrants = luau.load(fs.readFile("src/shared/Eldoria/InventoryGrants.luau"), {
	debugName = "InventoryGrants",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryGrantsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			grants = inventoryGrants,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			items = catalog.Items,
			newVendor = newVendor,
			read = fs.readFile,
		},
	})
end

-- G2b-2b-2: pure world grant rules (fake clock) plus source guards for the world grant call sites.
local worldGrantRules = luau.load(fs.readFile("src/shared/Eldoria/WorldGrantRules.luau"), {
	debugName = "WorldGrantRules",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/WorldGrantRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = { rules = worldGrantRules, read = fs.readFile, listAll = listAll },
	})
end

-- Hub gate departure confirmation (pure rule with a fake clock, plus the wiring guard).
for _, case in ipairs(require("./shared/HubGateConfirmCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = loadPure("src/server/TravelRules.luau", "TravelRules"),
			loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
			read = fs.readFile,
		},
	})
end

-- G2b-2b-3a: pure spill rules (fake RNG, fake spawn) plus source guards for the spill wiring.
local spillRules = luau.load(fs.readFile("src/shared/Eldoria/SpillRules.luau"), {
	debugName = "SpillRules",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SpillRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = { rules = spillRules, core = groundBagCore, read = fs.readFile, listAll = listAll },
	})
end

-- P0: grid-inventory command protocol (pure).
local inventoryProtocol = luau.load(fs.readFile("src/shared/Eldoria/InventoryProtocol.luau"), {
	debugName = "InventoryProtocol",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryProtocolCases")) do
	table.insert(suites, { case = case, subject = inventoryProtocol })
end

-- G3a (BEGIN, server worker): grid commands without a remote (gate revision/layout/view, pinned
-- removal, drop core). Integrator: merge with the G4 worker's registrations.
for _, case in ipairs(require("./shared/InventoryG3aCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			protocol = inventoryProtocol,
			items = catalog.Items,
			newVendor = newVendor,
			read = fs.readFile,
		},
	})
end
-- G3a (END)

-- G4a (client worker block): grid inventory layout maths, view model and source guards.
for _, case in ipairs(require("./shared/UiLayoutCases")) do
	table.insert(suites, {
		case = case,
		subject = { layout = uiLayout, theme = uiTheme, protocol = inventoryProtocol, read = fs.readFile },
	})
end

-- G3b-1 (BEGIN, server worker): InventoryCommands handler without a remote (real vendor, gate,
-- grants and ground-bag service with fakes; fake clock). Wiring into EldoriaServer is G3b-2.
local inventoryCommands = luau.load(fs.readFile("src/server/InventoryCommands.luau"), {
	debugName = "InventoryCommands",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryCommandsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			commands = inventoryCommands,
			service = groundBagService,
			core = groundBagCore,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			protocol = inventoryProtocol,
			items = catalog.Items,
			equip = loadPure("src/server/EquipmentOwner.luau", "EquipmentOwner"),
			equipCore = loadPure("src/shared/Eldoria/EquipmentCore.luau", "EquipmentCore"),
			newVendor = newVendor,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end
-- G3b-1 (END)

-- Pure monetization policy; no runtime shop is wired here.
local policyGate = luau.load(fs.readFile("src/server/PolicyGate.luau"), {
	debugName = "PolicyGate",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/PolicyGateCases")) do
	table.insert(suites, { case = case, subject = policyGate })
end

-- Unwired, modified ProfileStore (ADR-0019): lifecycle (require has no side effects, Start() does the work) under recording fakes.
local function loadProfileStore(isStudio: boolean): any
	local rec = {
		services = {} :: { [string]: boolean },
		getDataStore = {} :: { string },
		setAsync = {} :: { { store: string, key: string } },
		heartbeatConnects = 0,
		bindToClose = 0,
		messagingCalls = 0,
		module = nil :: any,
	}
	local fakeServices: { [string]: any } = {
		DataStoreService = {
			GetDataStore = function(_, name: string)
				table.insert(rec.getDataStore, name)
				return {
					SetAsync = function(_, key: string)
						table.insert(rec.setAsync, { store = name, key = key })
					end,
				}
			end,
		},
		MessagingService = {
			SubscribeAsync = function()
				rec.messagingCalls += 1
			end,
			PublishAsync = function()
				rec.messagingCalls += 1
			end,
		},
		HttpService = {},
		RunService = {
			IsStudio = function()
				return isStudio
			end,
			Heartbeat = {
				Connect = function()
					rec.heartbeatConnects += 1
					return { Disconnect = function() end }
				end,
			},
		},
	}
	local fakeGame = {
		PlaceId = 0,
		JobId = "test-job",
		GetService = function(_, name: string)
			rec.services[name] = true
			return fakeServices[name]
		end,
		BindToClose = function()
			rec.bindToClose += 1
		end,
	}
	local fakeTask = {
		spawn = function(fn: any, ...)
			fn(...)
		end,
		wait = function()
			return 0
		end,
	}
	rec.module = luau.load(fs.readFile("src/server/ProfileStore.luau"), {
		debugName = "ProfileStore",
		environment = {
			game = fakeGame,
			script = { Name = "ProfileStore" },
			task = fakeTask,
			Instance = {
				new = function()
					return { SetExperimentalFeatures = function() end }
				end,
			},
		},
		injectGlobals = true,
	})()
	return rec
end
for _, case in ipairs(require("./shared/ProfileStoreLoadCases")) do
	table.insert(suites, { case = case, subject = { load = loadProfileStore } })
end

-- Pure item rules (rarity, wear/repair, charged enchantments); server-only, used by WeaponInstances.
local itemRules = luau.load(fs.readFile("src/server/ItemRules.luau"), {
	debugName = "ItemRules",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/ItemRulesCases")) do
	table.insert(suites, { case = case, subject = itemRules })
end

-- Pure receipt decision; unwired, mocked store only (#16 first slice).
local receiptLedger = luau.load(fs.readFile("src/server/ReceiptLedger.luau"), {
	debugName = "ReceiptLedger",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/ReceiptLedgerCases")) do
	table.insert(suites, { case = case, subject = receiptLedger })
end

-- Pure product catalog rules; injected dependencies only, no shop is wired here.
local productCatalog = luau.load(fs.readFile("src/server/ProductCatalog.luau"), {
	debugName = "ProductCatalog",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/ProductCatalogCases")) do
	table.insert(suites, { case = case, subject = productCatalog })
end

-- Generic definition registry core (pure, unwired); the MotionProfile registry is a test fixture only.
local definitionRegistrySource = fs.readFile("src/shared/Eldoria/DefinitionRegistry.luau")
local definitionRegistry = luau.load(definitionRegistrySource, {
	debugName = "DefinitionRegistry",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/DefinitionRegistryCases")) do
	table.insert(
		suites,
		{ case = case, subject = { DR = definitionRegistry, source = definitionRegistrySource } }
	)
end

-- Weather/zone mood content and pure blend (BB-017 target; FR-002). Modules take the registry by injection.
local moodBlendSource = fs.readFile("src/shared/Eldoria/MoodBlend.luau")
local moodSubject = {
	DR = definitionRegistry,
	WD = loadPure("src/shared/Eldoria/WeatherDefs.luau", "WeatherDefs"),
	ZM = loadPure("src/shared/Eldoria/ZoneMoodDefs.luau", "ZoneMoodDefs"),
	MB = luau.load(moodBlendSource, { debugName = "MoodBlend", injectGlobals = true })(),
	MBSource = moodBlendSource,
}
for _, case in ipairs(require("./shared/WeatherDefsCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end
for _, case in ipairs(require("./shared/MoodBlendCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end
local weatherServiceSource = fs.readFile("src/server/WeatherService.luau")
moodSubject.WSSource = weatherServiceSource
moodSubject.WS = luau.load(weatherServiceSource, { debugName = "WeatherService", injectGlobals = true })()
for _, case in ipairs(require("./shared/WeatherServiceCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end
local weatherApplierSource = fs.readFile("src/client/WeatherApplier.luau")
moodSubject.WASource = weatherApplierSource
moodSubject.WA = luau.load(weatherApplierSource, { debugName = "WeatherApplier", injectGlobals = true })()
moodSubject.DayNightSource = fs.readFile("src/server/EldoriaDayNight.server.luau")
moodSubject.WeatherFXSource = fs.readFile("src/client/EldoriaWeatherFX.client.luau")
moodSubject.WeatherClientSources = {
	WeatherFX = moodSubject.WeatherFXSource,
	WeatherApplierRoot = fs.readFile("src/client/EldoriaWeatherApplier.client.luau"),
	DayNight = moodSubject.DayNightSource,
	WeatherService = weatherServiceSource,
}
for _, case in ipairs(require("./shared/WeatherApplierCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end
-- Rotating skies: SkyDefs, the WeatherService sky publication, the client SkyApplier, ownership and the catalogue.
local skyApplierSource = fs.readFile("src/client/SkyApplier.luau")
moodSubject.SK = loadPure("src/shared/Eldoria/SkyDefs.luau", "SkyDefs")
moodSubject.SASource = skyApplierSource
moodSubject.SA = luau.load(skyApplierSource, { debugName = "SkyApplier", injectGlobals = true })()
moodSubject.read = fs.readFile
moodSubject.listAll = listAll
for _, case in ipairs(require("./shared/SkyCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end

-- Region mood of the combined place "four": RealmRegions, region mood rows and grade, region skies, RegionGrade.
moodSubject.RR = loadPure("src/shared/Eldoria/RealmRegions.luau", "RealmRegions")
moodSubject.RG = loadPure("src/client/RegionGrade.luau", "RegionGrade")
moodSubject.NavRealmData = loadPure("src/shared/Eldoria/NavRealmData.luau", "NavRealmData")
for _, case in ipairs(require("./shared/RegionMoodCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end

-- Region atmosphere of the combined place "four": particle layers, leaves, wind and post effects (data, blend, controller).
moodSubject.AD = loadPure("src/shared/Eldoria/AtmosphereDefs.luau", "AtmosphereDefs")
moodSubject.RA = loadPure("src/client/RegionAtmosphere.luau", "RegionAtmosphere")
for _, case in ipairs(require("./shared/AtmosphereCases")) do
	table.insert(suites, { case = case, subject = moodSubject })
end

-- Client-only forest of the combined place "four": pure rules on the generated map data and the controller with a fake
-- world. The rules require their two pure siblings, served from the environment.
local forestScatterMap = loadPure("src/shared/Eldoria/ForestScatterMap.luau", "ForestScatterMap")
local forestScatterSubject = {
	map = forestScatterMap,
	rules = luau.load(fs.readFile("src/shared/Eldoria/ForestScatterRules.luau"), {
		debugName = "ForestScatterRules",
		environment = {
			script = { Parent = { ForestScatterMap = forestScatterMap, RealmRegions = moodSubject.RR } },
			require = function(target: any): any
				return target
			end,
		},
		injectGlobals = true,
	})(),
	landscape = function(name: string): any
		local source = fs.readFile("tools/studio/vr_landscape.luau")
		return luau.load("return " .. string.match(source, "\nlocal " .. name .. " = (%b{})") :: string)()
	end,
	start = loadPure("src/client/ForestScatter.luau", "ForestScatter").start,
	scatter = loadPure("src/client/ForestScatter.luau", "ForestScatter"),
	contains = moodSubject.RR.contains,
	pois = moodSubject.NavRealmData.realms.four.pois,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/ForestScatterCases")) do
	table.insert(suites, { case = case, subject = forestScatterSubject })
end

-- FX kit (fire, smoke, water, lava, underwater): pure data and rules, the UnderwaterState singleton (a fresh copy
-- per use) and source guards for the client modules.
local fxSubject = {
	defs = loadPure("src/shared/Eldoria/FxDefs.luau", "FxDefs"),
	logic = loadPure("src/shared/Eldoria/FxLogic.luau", "FxLogic"),
	loadState = function(): any
		return loadPure("src/client/UnderwaterState.luau", "UnderwaterState")
	end,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/FxCases")) do
	table.insert(suites, { case = case, subject = fxSubject })
end

-- Spell visuals of the mage staff: pure data and rules plus source guards for the client module.
local spellFxSubject = {
	defs = loadPure("src/shared/Eldoria/SpellFxDefs.luau", "SpellFxDefs"),
	logic = loadPure("src/shared/Eldoria/SpellFxLogic.luau", "SpellFxLogic"),
	fxDefs = fxSubject.defs,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/SpellFxCases")) do
	table.insert(suites, { case = case, subject = spellFxSubject })
end

-- The 13 spell visuals: pure catalogue, layout and budget rules, then the REAL client modules against a fake world.
local spellSetSubject = {
	catalog = loadPure("src/shared/Eldoria/SpellCatalog.luau", "SpellCatalog"),
	layout = loadPure("src/shared/Eldoria/SpellLayout.luau", "SpellLayout"),
	budget = loadPure("src/shared/Eldoria/SpellBudget.luau", "SpellBudget"),
	defs = spellFxSubject.defs,
	logic = spellFxSubject.logic,
	makeWorld = function()
		return require("./shared/SpellFxWorld").new({
			roblox = roblox,
			fakes = require("./shared/RobloxFakes"),
			load = jointWriterSubject.load,
		})
	end,
}
for _, case in ipairs(require("./shared/SpellSetCases")) do
	table.insert(suites, { case = case, subject = spellSetSubject })
end

-- The ember_lance visual: pure data and screen-effect rules, source guards and the REAL ScreenFx/SpellFxEmber in the fake world.
local emberSubject = {
	ember = loadPure("src/shared/Eldoria/SpellEmberDefs.luau", "SpellEmberDefs"),
	bolts = loadPure("src/shared/Eldoria/SpellBoltDefs.luau", "SpellBoltDefs"),
	ground = loadPure("src/shared/Eldoria/SpellGroundDefs.luau", "SpellGroundDefs"),
	wards = loadPure("src/shared/Eldoria/SpellWardDefs.luau", "SpellWardDefs"),
	heals = loadPure("src/shared/Eldoria/SpellHealDefs.luau", "SpellHealDefs"),
	staff = loadPure("src/shared/Eldoria/SpellStaffDefs.luau", "SpellStaffDefs"),
	textures = loadPure("src/shared/Eldoria/SpellTextureDefs.luau", "SpellTextureDefs"),
	logic = spellFxSubject.logic,
	contexts = spellCastContexts,
	roblox = roblox,

	screen = loadPure("src/shared/Eldoria/ScreenFxLogic.luau", "ScreenFxLogic"),
	hitFeedback = hitFeedback,
	catalog = spellSetSubject.catalog,
	defs = spellSetSubject.defs,
	makeWorld = spellSetSubject.makeWorld,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/SpellEmberCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end
for _, case in ipairs(require("./shared/SpellGroundCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end
for _, case in ipairs(require("./shared/SpellWardCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end
for _, case in ipairs(require("./shared/SpellHealCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end
for _, case in ipairs(require("./shared/SpellStaffCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end
for _, case in ipairs(require("./shared/SpellBoltCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end
for _, case in ipairs(require("./shared/SpellTextureCases")) do
	table.insert(suites, { case = case, subject = emberSubject })
end

-- Pure expedition run state machine; fake grantor only, nothing wired (#3 slice 1).
local expeditionRun = luau.load(fs.readFile("src/server/ExpeditionRun.luau"), {
	debugName = "ExpeditionRun",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/ExpeditionRunCases")) do
	table.insert(suites, { case = case, subject = expeditionRun })
end

-- Studio-only expedition prototype: pure controller on the real ExpeditionRun, plus a source guard.
local expeditionPrototypeSubject = {
	controller = loadPure("src/server/ExpeditionPrototypeController.luau", "ExpeditionPrototypeController"),
	run = expeditionRun,
	loot = loadPure("src/shared/Eldoria/ExpeditionLoot.luau", "ExpeditionLoot"),
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/ExpeditionPrototypeCases")) do
	table.insert(suites, { case = case, subject = expeditionPrototypeSubject })
end

-- Gated extraction-run test slice (EXPEDITION-DESIGN 5a, interim, non-durable): pure stash and
-- controller with injected ports; the real ExpeditionRun and the adapter's deathDrop are used.
local expeditionConfig = luau.load(fs.readFile("src/shared/Eldoria/ExpeditionConfig.luau"), {
	debugName = "ExpeditionConfig",
	injectGlobals = true,
})()
local expeditionStash = luau.load(fs.readFile("src/server/ExpeditionStash.luau"), {
	debugName = "ExpeditionStash",
	injectGlobals = true,
})()
local placeConfig = loadPure("src/shared/Eldoria/PlaceConfig.luau", "PlaceConfig")
for _, case in ipairs(require("./shared/PlaceConfigCases")) do
	table.insert(suites, { case = case, subject = placeConfig })
end
-- Fall damage: the pure rules, and the real registry and server script on a fake world.
for _, case in ipairs(require("./shared/FallDamageCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = loadPure("src/shared/Eldoria/FallDamageRules.luau", "FallDamageRules"),
			races = raceData,
			placeConfig = placeConfig,
			read = fs.readFile,
			load = function(path: string, environment: any): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment,
					injectGlobals = true,
				})()
			end,
		},
	})
end
-- Steep ground, ladders and falling water: the pure rules, and the client guard on a fake world.
for _, case in ipairs(require("./shared/ClimbCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = loadPure("src/shared/Eldoria/ClimbRules.luau", "ClimbRules"),
			breath = loadPure("src/shared/Eldoria/BreathRules.luau", "BreathRules"),
			load = function(path: string, environment: any): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment,
					injectGlobals = true,
				})()
			end,
		},
	})
end
-- Air and swimming: the pure rules, and the real server script on a fake world.
for _, case in ipairs(require("./shared/BreathCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = loadPure("src/shared/Eldoria/BreathRules.luau", "BreathRules"),
			placeConfig = placeConfig,
			load = function(path: string, environment: any): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment,
					injectGlobals = true,
				})()
			end,
		},
	})
end
local realmRules = loadPure("src/server/RealmRules.luau", "RealmRules")
for _, case in ipairs(require("./shared/RealmRulesCases")) do
	table.insert(suites, { case = case, subject = realmRules })
end
local realmPlan = loadPure("src/server/RealmPlan.luau", "RealmPlan")
for _, case in ipairs(require("./shared/RealmPlanCases")) do
	table.insert(suites, { case = case, subject = realmPlan })
end
local campSubject = {
	director = loadPure("src/server/CampDirector.luau", "CampDirector"),
	enemies = loadPure("src/server/RealmEnemies.luau", "RealmEnemies"),
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/CampDirectorCases")) do
	table.insert(suites, { case = case, subject = campSubject })
end
-- The enemy mind (ADR 0026): the real modules, requiring each other through a fake script.Parent.
local enemyMindFiles = {
	"BehaviorTree",
	"EnemyGeometry",
	"EnemyMoves",
	"EnemyPersonalities",
	"EnemySenses",
	"EnemySquad",
	"EnemyUtility",
	"EnemyNavigator",
	"EnemyTactics",
	"KnockbackRules",
	"EnemyBrain",
}
local enemyMindModules: { [string]: any } = {}
for _, name in ipairs(enemyMindFiles) do
	enemyMindModules[name] = luau.load(fs.readFile("src/server/" .. name .. ".luau"), {
		debugName = name,
		environment = {
			script = { Parent = enemyMindModules },
			require = function(target: any): any
				return target
			end,
		},
		injectGlobals = true,
	})()
end
local enemyWorld = require("./shared/EnemyWorld")
local enemyBlowRule = loadPure("src/shared/SurvivorCore/systems/AttackWindup.luau", "AttackWindup")
local enemyMindSubject = {
	windup = enemyBlowRule,
	tree = enemyMindModules.BehaviorTree,
	geometry = enemyMindModules.EnemyGeometry,
	moves = enemyMindModules.EnemyMoves,
	personalities = enemyMindModules.EnemyPersonalities,
	senses = enemyMindModules.EnemySenses,
	squad = enemyMindModules.EnemySquad,
	utility = enemyMindModules.EnemyUtility,
	navigator = enemyMindModules.EnemyNavigator,
	knockback = enemyMindModules.KnockbackRules,
	world = function(options: any): any
		return enemyWorld.new({ brain = enemyMindModules.EnemyBrain, windup = enemyBlowRule }, options)
	end,
	templates = survivorCoreAdapter.ENEMY_TEMPLATES,
	bosses = { ["Bandit Captain"] = true, ["Goblin Warlord"] = true, ["Grave Knight"] = true },
	pureFiles = enemyMindFiles,
	loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/EnemyMindCases")) do
	table.insert(suites, { case = case, subject = enemyMindSubject })
end
-- What the moves look like, which one Mobs publishes, and the combos of the mind.
local enemyComboSubject = {
	looks = creatureMoves,
	cue = creatureCue,
	pose = creaturePose,
	moves = enemyMindModules.EnemyMoves,
	personalities = enemyMindModules.EnemyPersonalities,
	world = enemyMindSubject.world,
	profiles = enemyAttackProfiles,
	roblox = roblox,
	read = fs.readFile,
	piece = function(source: string, environment: any): any
		return luau.load(source, { debugName = "piece", environment = environment, injectGlobals = true })()
	end,
}
for _, case in ipairs(require("./shared/EnemyComboCases")) do
	table.insert(suites, { case = case, subject = enemyComboSubject })
end
-- Enemies that shoot: flight, release, mind, remote and weapon.
local enemyShotRules = loadPure("src/shared/Eldoria/EnemyShotRules.luau", "EnemyShotRules")
for _, case in ipairs(require("./shared/EnemyShotCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = enemyShotRules,
			moves = enemyMindModules.EnemyMoves,
			personalities = enemyMindModules.EnemyPersonalities,
			world = enemyMindSubject.world,
			windup = enemyBlowRule,
			incoming = function(): any
				return loadPure("src/shared/SurvivorCore/systems/IncomingDamage.luau", "IncomingDamage")
			end,
			load = function(path: string, extra: any?): any
				local environment: any = {
					game = {
						GetService = function(): any
							return { Eldoria = { EnemyShotRules = enemyShotRules } }
						end,
					},
					require = function(target: any): any
						return target
					end,
				}
				for name, value in pairs(extra or {}) do
					environment[name] = value
				end
				return luau.load(
					fs.readFile(path),
					{ debugName = path, environment = environment, injectGlobals = true }
				)()
			end,
			roblox = roblox,
			read = fs.readFile,
			piece = enemyComboSubject.piece,
		},
	})
end
-- Directional mobs (Studio-only prototype): the mind, the real blows of vendor Mobs and the client arrow.
for _, case in ipairs(require("./shared/DirectionalMobCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			moves = enemyMindModules.EnemyMoves,
			world = enemyMindSubject.world,
			rules = directionalMeleeRules,
			windup = enemyBlowRule,
			incoming = function(): any
				return loadPure("src/shared/SurvivorCore/systems/IncomingDamage.luau", "IncomingDamage")
			end,
			roblox = roblox,
			read = fs.readFile,
			piece = enemyComboSubject.piece,
		},
	})
end
-- The three-hit combo (Studio-only prototype): rules, the real vendor Combat, the enemy mind and Mobs, the client scripts.
for _, case in ipairs(require("./shared/ComboCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			combo = comboRules,
			rules = directionalMeleeRules,
			moves = enemyMindModules.EnemyMoves,
			knockback = enemyMindModules.KnockbackRules,
			world = enemyMindSubject.world,
			newCombat = newCombat,
			newArcher = newArcher,
			client = clientWorldSubject,
			looks = creatureMoves,
			selector = loadPure("src/shared/Eldoria/EnemyClipSelector.luau", "EnemyClipSelector"),
			Vector3 = roblox.Vector3,
			read = fs.readFile,
			piece = enemyComboSubject.piece,
		},
	})
end
-- Hit reactions (Studio-only prototype): the pure rules.
for _, case in ipairs(require("./shared/HitReactionCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = loadPure("src/shared/Eldoria/HitReaction.luau", "HitReaction"),
			knockback = loadPure("src/server/KnockbackRules.luau", "KnockbackRules"),
			moves = enemyMindModules.EnemyMoves,
			read = fs.readFile,
		},
	})
end
-- Hit impulse: the visible flinch of an enemy, pure, with the Body motion that takes it.
for _, case in ipairs(require("./shared/HitImpulseCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			impulse = loadPure("src/shared/Eldoria/HitImpulse.luau", "HitImpulse"),
			motion = creatureMotion,
			read = fs.readFile,
		},
	})
end
-- Knockback: the pure rules, and the real pieces of the server script and of vendor Mobs between a hit and the brain.
local knockbackSubject = {
	load = function(): any
		return loadPure("src/server/KnockbackRules.luau", "KnockbackRules") -- fresh: a case switches it off
	end,
	items = catalog,
	read = fs.readFile,
	-- Runs a piece of source with these globals.
	piece = function(source: string, environment: any): any
		return luau.load(source, { debugName = "piece", environment = environment, injectGlobals = true })()
	end,
}
for _, case in ipairs(require("./shared/KnockbackRulesCases")) do
	table.insert(suites, { case = case, subject = knockbackSubject })
end
local campGuardsSubject = {
	load = function(): any
		return loadPure("src/server/CampGuards.luau", "CampGuards") -- fresh: it holds the registered function
	end,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/CampGuardsCases")) do
	table.insert(suites, { case = case, subject = campGuardsSubject })
end
-- RealmLayout: the real module over the real RealmPlan, a fake RealmWorld and flat dry ground.
local navRealmData = loadPure("src/shared/Eldoria/NavRealmData.luau", "NavRealmData")
local realmLayoutSubject = {
	read = fs.readFile,
	enemies = campSubject.enemies,
	-- The real RealmWorld with fake services; only what the point and prompt functions touch.
	loadWorld = function(terrain: any, placeId: number?): any
		local vector = {}
		local eldoria: any = { NavRealmData = navRealmData, PlaceConfig = placeConfig }
		function eldoria.WaitForChild(_self: any, name: string): any
			return eldoria[name]
		end
		local storage = {
			WaitForChild = function(_self: any, _name: string): any
				return eldoria
			end,
		}
		local function new(x: number, y: number, z: number): any
			return setmetatable({ X = x, Y = y, Z = z }, vector)
		end
		function vector.__add(a: any, b: any): any
			return new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
		end
		return luau.load(fs.readFile("src/server/RealmWorld.luau"), {
			debugName = "RealmWorld",
			environment = {
				game = {
					PlaceId = placeId or 0,
					GameId = if placeId then 10791440766 else 0,
					GetService = function(_self: any, name: string): any
						return if name == "ReplicatedStorage" then storage else {}
					end,
				},
				script = { Parent = { FallDamage = {}, GroundProbe = {}, RealmRules = {} } },
				require = function(target: any): any
					return target
				end,
				workspace = { Terrain = terrain },
				Instance = {
					new = function(class: string): any
						return { ClassName = class }
					end,
				},
				Vector3 = { new = new },
			},
			injectGlobals = true,
		})()
	end,
	load = function(world: any): (any, any)
		local log = { printed = {}, warned = {} }
		local modules = {
			GroundProbe = {
				terrainAt = function(_x: number, _z: number): number?
					return 10
				end,
				firstSolidIsTerrain = function(_x: number, _z: number): boolean
					return true
				end,
			},
			RealmPlan = realmPlan,
			RealmWorld = world,
		}
		local layout = luau.load(fs.readFile("src/server/RealmLayout.luau"), {
			debugName = "RealmLayout",
			environment = {
				script = { Parent = modules },
				require = function(target: any): any
					return target
				end,
				print = function(message: string)
					table.insert(log.printed, message)
				end,
				warn = function(message: string)
					table.insert(log.warned, message)
				end,
			},
			injectGlobals = true,
		})()
		return layout, log
	end,
}
for _, case in ipairs(require("./shared/RealmLayoutCases")) do
	table.insert(suites, { case = case, subject = realmLayoutSubject })
end
local realmEntry = loadPure("src/server/RealmEntry.luau", "RealmEntry")
for _, case in ipairs(require("./shared/RealmEntryCases")) do
	table.insert(suites, { case = case, subject = realmEntry })
end
local realmExit = loadPure("src/server/RealmExit.luau", "RealmExit")
for _, case in ipairs(require("./shared/RealmExitCases")) do
	table.insert(suites, { case = case, subject = realmExit })
end
-- Stash transit between places (ADR 0024): real record, protocol and stash owners over a fake store,
-- teleport and clock.
local transitRecord = loadPure("src/server/TransitRecord.luau", "TransitRecord")
local transit = luau.load(fs.readFile("src/server/Transit.luau"), {
	debugName = "Transit",
	environment = {
		script = { Parent = { TransitRecord = transitRecord } },
		require = function(target: any): any
			assert(target == transitRecord, "Transit may only require TransitRecord")
			return target
		end,
	},
	injectGlobals = true,
})()
local transitSubject = {
	Record = transitRecord,
	Transit = transit,
	RealmReturn = loadPure("src/server/RealmReturn.luau", "RealmReturn"),
	RealmLeave = loadPure("src/server/RealmLeave.luau", "RealmLeave"),
	TravelRules = loadPure("src/server/TravelRules.luau", "TravelRules"),
	Loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
	Session = settlementSession,
	Hideout = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout"),
	Plots = hideoutPlots,
	Settlement = settlement,
	PlaceConfig = placeConfig,
	LoadGate = loadPure("src/server/PlayerLoadGate.luau", "PlayerLoadGate"),
	starterTools = survivorCoreAdapter.STARTER_TOOLS,
	items = catalog,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/TransitCases")) do
	table.insert(suites, { case = case, subject = transitSubject })
end
local runController = luau.load(fs.readFile("src/server/RunController.luau"), {
	debugName = "RunController",
	injectGlobals = true,
})()
transitSubject.RunController = runController
transitSubject.ExpeditionRun = expeditionRun
transitSubject.ExpeditionStash = expeditionStash
transitSubject.ExpeditionConfig = expeditionConfig
transitSubject.deathDrop = function(projection)
	return survivorCoreAdapter.deathDrop(projection, survivorCoreAdapter.STARTER_TOOLS)
end
for _, case in ipairs(require("./shared/ExpeditionStashCases")) do
	table.insert(suites, { case = case, subject = expeditionStash })
end
for _, case in ipairs(require("./shared/ExpeditionWiringCases")) do
	table.insert(suites, { case = case, subject = { read = fs.readFile } })
end
for _, case in ipairs(require("./shared/RunControllerCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			RunController = runController,
			ExpeditionRun = expeditionRun,
			ExpeditionStash = expeditionStash,
			ExpeditionConfig = expeditionConfig,
			deathDrop = function(projection)
				return survivorCoreAdapter.deathDrop(projection, survivorCoreAdapter.STARTER_TOOLS)
			end,
		},
	})
end

-- Pure telemetry core (#19, ADR 0023); fake adapter and clock, not wired, no AnalyticsService.
local telemetryEvents = luau.load(fs.readFile("src/server/TelemetryEvents.luau"), {
	debugName = "TelemetryEvents",
	injectGlobals = true,
})()
local telemetry = luau.load(fs.readFile("src/server/Telemetry.luau"), {
	debugName = "Telemetry",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TelemetryCases")) do
	table.insert(suites, { case = case, subject = { Events = telemetryEvents, Telemetry = telemetry } })
end

-- Pure per-player profile load gate (#12 slice 1a), fake clock; plus a static scan of its wiring.
local playerLoadGate = luau.load(fs.readFile("src/server/PlayerLoadGate.luau"), {
	debugName = "PlayerLoadGate",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/PlayerLoadGateCases")) do
	table.insert(suites, { case = case, subject = { gate = playerLoadGate, io = guardIo } })
end

-- #12 slice 1b: pure load-readiness decisions of the load gate consumers (fake signal) plus source
-- guards for the Port mutators, the join default, the starter kit and SelectRace.
local loadReadiness = luau.load(fs.readFile("src/shared/Eldoria/LoadReadiness.luau"), {
	debugName = "LoadReadiness",
	injectGlobals = true,
})()
-- Slice 3b: Studio-only bow test kit on the real LoadReadiness.drive, vendor Inventory and grid gate.
local bowTestKit = luau.load(fs.readFile("src/shared/Eldoria/BowTestKit.luau"), {
	debugName = "BowTestKit",
	environment = {
		script = { Parent = { BowConfig = bowConfig } },
		require = function(module: any): any
			return module
		end,
	},
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/BowTestKitCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			places = placeConfig,
			travel = loadPure("src/server/TravelRules.luau", "TravelRules"),
			kit = bowTestKit,
			ranged = rangedWeapon,
			readiness = loadReadiness,
			items = catalog.Items,
			starters = survivorCoreAdapter.STARTER_TOOLS,
			grants = inventoryGrants,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			newVendor = newVendor,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end
for _, case in ipairs(require("./shared/TestPickerCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			picker = loadPure("src/shared/Eldoria/TestPicker.luau", "TestPicker"),
			items = catalog.Items,
			starters = survivorCoreAdapter.STARTER_TOOLS,
			loc = clientWorldSubject.modules.Loc,
			gate = cooldownGate,
			fakes = require("./shared/RobloxFakes"),
			load = jointWriterSubject.load,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end
for _, case in ipairs(require("./shared/SpellCastCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			config = loadPure("src/shared/Eldoria/SpellCastConfig.luau", "SpellCastConfig"),
			rules = spellCastRules,
			contexts = spellCastContexts,
			catalog = spellCatalog,
			healing = loadPure("src/shared/Eldoria/HealingUse.luau", "HealingUse"),
			items = catalog.Items,
			gate = cooldownGate,
			readiness = loadReadiness,
			broadcast = shotBroadcast,
			roblox = roblox,
			fakes = require("./shared/RobloxFakes"),
			makeWorld = spellSetSubject.makeWorld,
			load = jointWriterSubject.load,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end
for _, case in ipairs(require("./shared/LoadReadinessCases")) do
	table.insert(suites, { case = case, subject = { rules = loadReadiness, read = fs.readFile } })
end

-- #12 T03: pure transaction core (unwired) plus the test-only spec fixture for kinds (c)/(d); the
-- real ReceiptLedger and ExpeditionRun are exercised with injected stores/grantors only.
local transactionCore = luau.load(fs.readFile("src/shared/Eldoria/TransactionCore.luau"), {
	debugName = "TransactionCore",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TransactionCoreCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			core = transactionCore,
			makeFixtures = require("./shared/TransactionSpecFixtures"),
			ledger = receiptLedger,
			expedition = expeditionRun,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- #12 T05 preparation: TransactionCore hardening (H1-H3) and checkSection, plus the pure, unwired
-- reconciler planner executed against the core and the test-only spec fixture.
for _, case in ipairs(require("./shared/TransactionCoreHardeningCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			core = transactionCore,
			makeFixtures = require("./shared/TransactionSpecFixtures"),
			encodeJson = function(value: any): string
				return serde.encode("json", value)
			end,
		},
	})
end
local transactionReconciler = luau.load(fs.readFile("src/shared/Eldoria/TransactionReconciler.luau"), {
	debugName = "TransactionReconciler",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TransactionReconcilerCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			core = transactionCore,
			reconciler = transactionReconciler,
			makeFixtures = require("./shared/TransactionSpecFixtures"),
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- #12 T04 (first slice): the unwired transaction journal on a fake session store.
local transactionJournal = luau.load(fs.readFile("src/server/TransactionJournal.luau"), {
	debugName = "TransactionJournal",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TransactionJournalCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			journal = transactionJournal,
			core = transactionCore,
			reconciler = transactionReconciler,
			ledger = receiptLedger,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- #12 T06: fault injection and restart harness (test-only, fake store and fake commit point).
for _, case in ipairs(require("./shared/TransactionFaultCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			load = function(path: string): any
				return luau.load(fs.readFile(path), { debugName = path, injectGlobals = true })()
			end,
			makeFixtures = require("./shared/TransactionSpecFixtures"),
			serde = serde,
		},
	})
end

-- #130: pure, unwired camp definitions (stash tiers, upgrades, furniture, land plots) against real ItemData.
local campDefsSubject = {
	CD = luau.load(fs.readFile("src/server/CampDefs.luau"), { debugName = "CampDefs", injectGlobals = true })(),
	DR = definitionRegistry,
	getItem = catalog.Get,
	Settlement = settlement,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/CampDefsCases")) do
	table.insert(suites, { case = case, subject = campDefsSubject })
end

-- #131: pure, unwired camp record and the Settlement schema-1 migration.
local campRecordSubject = {
	Hideout = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout"),
	CR = luau.load(
		fs.readFile("src/server/CampRecord.luau"),
		{ debugName = "CampRecord", injectGlobals = true }
	)(),
	CD = campDefsSubject.CD,
	DR = definitionRegistry,
	getItem = catalog.Get,
	Settlement = settlement,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/CampRecordCases")) do
	table.insert(suites, { case = case, subject = campRecordSubject })
end

-- #12: pure, unwired player profile envelope on the real camp, settlement, transaction and load gate modules.
local profileEnvelopeSubject = {
	PE = luau.load(
		fs.readFile("src/server/ProfileEnvelope.luau"),
		{ debugName = "ProfileEnvelope", injectGlobals = true }
	)(),
	CR = campRecordSubject.CR,
	Hideout = campRecordSubject.Hideout,
	Settlement = settlement,
	IL = loadPure("src/shared/Eldoria/ItemLedger.luau", "ItemLedger"),
	items = catalog.Items,
	core = transactionCore,
	journal = transactionJournal,
	LS = loadPure("src/server/LedgerStore.luau", "LedgerStore"),
	validateLegacy = playerLoadGate.validateProfileShape,
	encode = function(value: any): string
		return serde.encode("json", value)
	end,
	decode = function(text: string): any
		return serde.decode("json", text)
	end,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/ProfileEnvelopeCases")) do
	table.insert(suites, { case = case, subject = profileEnvelopeSubject })
end

-- #132 (part): pure, unwired camp deposit and withdraw on the real Settlement rules.
local campOpsSubject = {
	CO = luau.load(fs.readFile("src/server/CampOps.luau"), { debugName = "CampOps", injectGlobals = true })(),
	CR = campRecordSubject.CR,
	Hideout = campRecordSubject.Hideout,
	Settlement = settlement,
	CooldownGate = cooldownGate,
	getItem = catalog.Get,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/CampOpsCases")) do
	table.insert(suites, { case = case, subject = campOpsSubject })
end

-- #12 (ADR 0027): the pure item ledger on the real grid, equipment, condition and transaction rules.
local itemLedgerSubject = {
	IL = profileEnvelopeSubject.IL,
	GridInventory = loadPure("src/shared/Eldoria/GridInventory.luau", "GridInventory"),
	EquipmentCore = loadPure("src/shared/Eldoria/EquipmentCore.luau", "EquipmentCore"),
	ItemRules = itemRules,
	getItem = catalog.Get,
	items = catalog.Items,
	core = transactionCore,
	LS = profileEnvelopeSubject.LS,
	envelope = profileEnvelopeSubject.PE,
	encode = profileEnvelopeSubject.encode,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/ItemLedgerCases")) do
	table.insert(suites, { case = case, subject = itemLedgerSubject })
end

-- #12 (ADR 0027 slice 3b part A): pure, unwired store of the live records and the translator from grid
-- changes to ledger batches, on the real grid owner, gate, grants, vendor Inventory and Crafting, and
-- equipment owner.
local ledgerStoreSubject = {
	IL = itemLedgerSubject.IL,
	LS = loadPure("src/server/LedgerStore.luau", "LedgerStore"),
	GO = loadPure("src/server/LedgerGridOps.luau", "LedgerGridOps"),
	Settlement = settlement,
	GridInventory = itemLedgerSubject.GridInventory,
	EquipmentCore = itemLedgerSubject.EquipmentCore,
	ItemRules = itemRules,
	EquipmentOwner = loadPure("src/server/EquipmentOwner.luau", "EquipmentOwner"),
	owner = gridOwner,
	gate = inventoryGate,
	grants = inventoryGrants,
	newVendor = newVendor,
	getItem = catalog.Get,
	items = catalog.Items,
	clock = os.clock,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/LedgerStoreCases")) do
	table.insert(suites, { case = case, subject = ledgerStoreSubject })
end
for _, case in ipairs(require("./shared/LedgerGridOpsCases")) do
	table.insert(suites, { case = case, subject = ledgerStoreSubject })
end

-- #12: optional items mode of the unwired journal on the real ledger and its real rules.
local transactionJournalItemsSubject = {
	journal = transactionJournal,
	core = transactionCore,
	reconciler = transactionReconciler,
	IL = ledgerStoreSubject.IL,
	GridInventory = ledgerStoreSubject.GridInventory,
	EquipmentCore = ledgerStoreSubject.EquipmentCore,
	ItemRules = itemRules,
	getItem = catalog.Get,
}
for _, case in ipairs(require("./shared/TransactionJournalItemsCases")) do
	table.insert(suites, { case = case, subject = transactionJournalItemsSubject })
end

-- #12 T04: the unwired journal port on the real vendored store module under a fake store and scheduler.
local journalProfilePortSubject = {
	loadStore = function(environment: any): any
		return luau.load(fs.readFile("src/server/ProfileStore.luau"), {
			debugName = "ProfileStore",
			environment = environment,
			injectGlobals = true,
		})()
	end,
	port = loadPure("src/server/JournalProfilePort.luau", "JournalProfilePort"),
	journal = transactionJournal,
	core = transactionCore,
	reconciler = transactionReconciler,
	IL = ledgerStoreSubject.IL,
	GridInventory = ledgerStoreSubject.GridInventory,
	EquipmentCore = ledgerStoreSubject.EquipmentCore,
	ItemRules = itemRules,
	getItem = catalog.Get,
	read = fs.readFile,
	listAll = listAll,
}
for _, case in ipairs(require("./shared/JournalProfilePortCases")) do
	table.insert(suites, { case = case, subject = journalProfilePortSubject })
end

-- #12: the mandatory pre-save guard of the store module (ADR 0019 patch 4), with the real envelope.
local profileStoreSaveGuardSubject = {
	loadStore = journalProfilePortSubject.loadStore,
	envelope = profileEnvelopeSubject,
}
for _, case in ipairs(require("./shared/ProfileStoreSaveGuardCases")) do
	table.insert(suites, { case = case, subject = profileStoreSaveGuardSubject })
end

-- Telemetry adapter (fake AnalyticsService and Enum) and lifecycle root (fake telemetry/players/scheduler).
local telemetryAdapter = luau.load(fs.readFile("src/server/TelemetryAdapter.luau"), {
	debugName = "TelemetryAdapter",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TelemetryAdapterCases")) do
	table.insert(suites, { case = case, subject = telemetryAdapter })
end
local telemetryRoot = luau.load(fs.readFile("src/server/TelemetryRoot.luau"), {
	debugName = "TelemetryRoot",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TelemetryRootCases")) do
	table.insert(suites, { case = case, subject = telemetryRoot })
end

-- Telemetry gameplay mapping and hub (#19 amendment 3): real pure modules end to end with a fake AnalyticsService.
local telemetryGameplay = luau.load(fs.readFile("src/server/TelemetryGameplay.luau"), {
	debugName = "TelemetryGameplay",
	injectGlobals = true,
})()
local telemetryStudioLog = luau.load(fs.readFile("src/server/TelemetryStudioLog.luau"), {
	debugName = "TelemetryStudioLog",
	injectGlobals = true,
})()
local telemetryHub = luau.load(fs.readFile("src/server/TelemetryHub.luau"), {
	debugName = "TelemetryHub",
	environment = {
		script = { Parent = { TelemetryGameplay = telemetryGameplay } },
		require = function(target: any): any
			assert(target == telemetryGameplay, "TelemetryHub may only require TelemetryGameplay")
			return target
		end,
	},
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TelemetryGameplayCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			Events = telemetryEvents,
			Telemetry = telemetry,
			Adapter = telemetryAdapter,
			Gameplay = telemetryGameplay,
			StudioLog = telemetryStudioLog,
			Hub = telemetryHub,
			read = fs.readFile,
		},
	})
end

-- Live tuning (epic #1, ADR 0023 amendment 4): pure schema and the ConfigService holder with a fake port.
local tuning = luau.load(fs.readFile("src/server/Tuning.luau"), {
	debugName = "Tuning",
	injectGlobals = true,
})()
local liveConfig = luau.load(fs.readFile("src/server/LiveConfig.luau"), {
	debugName = "LiveConfig",
	environment = {
		script = { Parent = { Tuning = tuning } },
		require = function(target: any): any
			assert(target == tuning, "LiveConfig may only require Tuning")
			return target
		end,
	},
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/LiveConfigCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			Tuning = tuning,
			LiveConfig = liveConfig,
			ExpeditionConfig = expeditionConfig,
			GroundBagCore = groundBagCore,
			Settlement = settlement,
			read = fs.readFile,
		},
	})
end

-- S1 equipment: pure rules plus Armor items in the real catalog; unwired. The Armor/Tool-consumer
-- checks use the real adapter and read the hotbar/Tool source as text.
local equipmentCore = luau.load(fs.readFile("src/shared/Eldoria/EquipmentCore.luau"), {
	debugName = "EquipmentCore",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/EquipmentCoreCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			core = equipmentCore,
			catalog = catalog,
			adapter = survivorCoreAdapter,
			schema = inventorySchema,
			read = fs.readFile,
		},
	})
end

-- S2b-2a equipment owner (pure server module, NOT wired) on the real vendor Inventory, gate and grants.
local equipmentOwner = luau.load(fs.readFile("src/server/EquipmentOwner.luau"), {
	debugName = "EquipmentOwner",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/EquipmentOwnerCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			equip = equipmentOwner,
			core = equipmentCore,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			items = catalog.Items,
			newVendor = newVendor,
			read = fs.readFile,
		},
	})
end

-- S4a equipment panel view model (pure, NOT wired): injected core, real ItemData defs, UiLayout model.
local equipmentView = luau.load(fs.readFile("src/shared/Eldoria/EquipmentView.luau"), {
	debugName = "EquipmentView",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryPilotCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			state = loadPure("src/shared/Eldoria/InventoryPilotState.luau", "InventoryPilotState"),
			view = equipmentView,
			core = equipmentCore,
			layout = uiLayout,
			protocol = inventoryProtocol,
			defs = catalog.Items,
		},
	})
end
for _, case in ipairs(require("./shared/EquipmentViewCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			view = equipmentView,
			core = equipmentCore,
			create = equipmentCore.create,
			defs = catalog.Items,
			layout = uiLayout,
			protocol = inventoryProtocol,
			read = fs.readFile,
		},
	})
end

-- S5a equipment visuals (pure data and resolver, NOT wired): both modules are require-free.
local equipmentVisualDefs = luau.load(fs.readFile("src/shared/Eldoria/EquipmentVisualDefs.luau"), {
	debugName = "EquipmentVisualDefs",
	injectGlobals = true,
})()
local equipmentVisualResolver = luau.load(fs.readFile("src/shared/Eldoria/EquipmentVisualResolver.luau"), {
	debugName = "EquipmentVisualResolver",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/EquipmentVisualCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			defs = equipmentVisualDefs,
			resolver = equipmentVisualResolver,
			items = catalog.Items,
			read = fs.readFile,
		},
	})
end

-- S5b server armor applier: apply() runs on Lune's Roblox Instances; start() is guarded by source text.
local equipmentVisuals = luau.load(fs.readFile("src/server/EquipmentVisuals.luau"), {
	debugName = "EquipmentVisuals",
	environment = {
		Instance = roblox.Instance,
		Vector3 = roblox.Vector3,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		Enum = roblox.Enum,
	},
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/EquipmentVisualsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			visuals = equipmentVisuals,
			defs = equipmentVisualDefs,
			resolver = equipmentVisualResolver,
			roblox = roblox,
			read = fs.readFile,
		},
	})
end

-- Code-mesh weapon visual (INTERIM): pure data + injected preload/get, fakes for spawn/delay/createMeshPart.
local codeWeaponMeshes = luau.load(fs.readFile("src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau"), {
	debugName = "CodeWeaponMeshes",
	injectGlobals = true,
})()
local codeWeaponVisual = luau.load(fs.readFile("src/server/CodeWeaponVisual.luau"), {
	debugName = "CodeWeaponVisual",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/CodeWeaponVisualCases")) do
	table.insert(suites, {
		case = case,
		subject = { visual = codeWeaponVisual, data = codeWeaponMeshes, read = fs.readFile },
	})
end

-- Studio-only test shop (src/server, src/client); the real gate, catalog and ledger are injected.
local devShopSession = loadPure("src/server/DevShopSession.luau", "DevShopSession")
for _, case in ipairs(require("./shared/DevShopSessionCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			shop = devShopSession,
			policyGate = policyGate,
			catalog = productCatalog,
			ledger = receiptLedger,
		},
	})
end

local devShopPolicyCache = loadPure("src/server/DevShopPolicy.luau", "DevShopPolicy")
local devShopCape = loadPure("src/server/DevShopCape.luau", "DevShopCape")
for _, case in ipairs(require("./shared/DevShopRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			shop = devShopSession,
			policyGate = policyGate,
			catalog = productCatalog,
			ledger = receiptLedger,
			policyCache = devShopPolicyCache,
			cape = devShopCape,
			readFile = fs.readFile,
		},
	})
end

local devShopPresentation = loadPure("src/client/DevShopPresentation.luau", "DevShopPresentation")
for _, case in ipairs(require("./shared/DevShopPresentationCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			presentation = devShopPresentation,
			shop = devShopSession,
			policyGate = policyGate,
			catalog = productCatalog,
			ledger = receiptLedger,
		},
	})
end

-- Weapon definition rows (hammer, spear, dagger, sword, axe): registry spec, ItemData merge, adapter mapping, mesh entries.
local weaponDefsSource = {
	defs = weaponDefs,
	stats = weaponStats,
	registry = definitionRegistry,
	items = catalog,
	adapter = survivorCoreAdapter,
	grips = weaponGrips,
	animations = meleePoseSubject.animations,
	poses = meleePoseSubject.poses,
	visual = codeWeaponVisual,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/WeaponDefsCases")) do
	table.insert(suites, { case = case, subject = weaponDefsSource })
end

-- Weapon drops: pure server-only selection over the real rows, fake random numbers.
local weaponLoot = loadPure("src/server/WeaponLoot.luau", "WeaponLoot")
local weaponLootSubject = {
	loot = weaponLoot,
	ranged = rangedWeapon,
	defs = weaponDefs,
	items = catalog,
	places = placeConfig,
	visual = codeWeaponVisual,
	meshes = codeWeaponMeshes,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/WeaponLootCases")) do
	table.insert(suites, { case = case, subject = weaponLootSubject })
end
for _, case in ipairs(require("./shared/WeaponLootRealmCases")) do
	table.insert(suites, { case = case, subject = weaponLootSubject })
end

-- Weapon items held by enemies: the pure mapping over the real rows and rosters, plus source pins for the attachment.
for _, case in ipairs(require("./shared/EnemyWeaponsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			weapons = loadPure("src/server/EnemyWeapons.luau", "EnemyWeapons"),
			enemies = campSubject.enemies,
			defs = weaponDefs,
			items = catalog,
			read = fs.readFile,
		},
	})
end

-- Weapon arm swing: the pure curve, and the real factory and attachment code on Lune's Roblox Instances.
local armSwingSubject = {
	cue = creatureCue,
	factory = luau.load(fs.readFile("src/shared/Eldoria/CreatureFactory.luau"), {
		debugName = "CreatureFactory",
		environment = {
			Instance = roblox.Instance,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			Color3 = roblox.Color3,
			Enum = roblox.Enum,
			NumberRange = roblox.NumberRange,
			NumberSequence = roblox.NumberSequence,
			NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
			ColorSequence = roblox.ColorSequence,
		},
		injectGlobals = true,
	})(),
	weapons = loadPure("src/server/EnemyWeapons.luau", "EnemyWeapons"),
	defs = weaponDefs,
	grips = loadWeaponGrips(),
	roblox = roblox,
	read = fs.readFile,
	load = function(source: string, environment: any): any
		return luau.load(source, {
			debugName = "attachEnemyWeapon",
			environment = environment,
			injectGlobals = true,
		})()
	end,
}
for _, case in ipairs(require("./shared/EnemyArmSwingCases")) do
	table.insert(suites, { case = case, subject = armSwingSubject })
end

-- Session-only weapon instances: pure rolls and store over the real rows, plus the damage hook in the real Combat.
local weaponInstances = loadPure("src/server/WeaponInstances.luau", "WeaponInstances")
for _, case in ipairs(require("./shared/WeaponInstancesCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			instances = weaponInstances,
			rules = itemRules,
			defs = weaponDefs,
			shields = shieldDefs,
			ledger = itemLedgerSubject,
			items = catalog,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			newCombat = newCombat,
			Vector3 = roblox.Vector3,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- Thrown spears: the pure rules, the real Combat.luau, and one world of real vendor Inventory, grid, grants,
-- equipment, weapon records, ground bags and InventoryCommands joined by code cut out of the Port and EldoriaServer.
local spearThrow = loadPure("src/shared/Eldoria/SpearThrow.luau", "SpearThrow")
for _, case in ipairs(require("./shared/SpearThrowCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			spear = spearThrow,
			path = shotPath,
			newCombat = newCombat,
			newArcher = newArcher,
			newVendor = newVendor,
			Vector3 = roblox.Vector3,
			adapter = survivorCoreAdapter,
			items = catalog,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			commands = inventoryCommands,
			service = groundBagService,
			core = groundBagCore,
			protocol = inventoryProtocol,
			instances = weaponInstances,
			rules = itemRules,
			defs = weaponDefs,
			roblox = roblox,
			equip = equipmentOwner,
			equipCore = equipmentCore,
			hands = loadPure("src/server/HandTools.luau", "HandTools"),
			read = fs.readFile,
			listAll = listAll,
			load = function(source: string, environment: any): any
				return luau.load(source, {
					debugName = "SpearThrowProvider",
					environment = environment,
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- Per-weapon reach, cooldown and damage: the rules, the item fields, the real Combat.luau and the client send gate.
local weaponStatsSubject = {
	stats = weaponStats,
	defs = weaponDefs,
	catalog = catalog,
	adapter = survivorCoreAdapter,
	animations = meleePoseSubject.animations,
	combo = meleeCombo,
	instances = weaponInstances,
	rules = itemRules,
	newCombat = newCombat,
	Vector3 = roblox.Vector3,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/WeaponStatsCases")) do
	table.insert(suites, { case = case, subject = weaponStatsSubject })
end

-- Weapon condition for the owning client: message, outbox, client state and wiring pins. The protocol may only
-- require UiTheme.
local uiThemeMarker = {}
local weaponConditionProtocol = luau.load(fs.readFile("src/shared/Eldoria/WeaponConditionProtocol.luau"), {
	debugName = "WeaponConditionProtocol",
	environment = {
		script = { Parent = { UiTheme = uiThemeMarker } },
		require = function(target: any): any
			assert(target == uiThemeMarker, "WeaponConditionProtocol may only require UiTheme")
			return uiTheme
		end,
	},
	injectGlobals = true,
})()
local weaponConditionSubject = {
	protocol = weaponConditionProtocol,
	outbox = loadPure("src/shared/Eldoria/WeaponConditionOutbox.luau", "WeaponConditionOutbox"),
	state = loadPure("src/shared/Eldoria/WeaponConditionState.luau", "WeaponConditionState"),
	instances = weaponInstances,
	rules = itemRules,
	defs = weaponDefs,
	items = catalog,
	read = fs.readFile,
	load = function(source: string, environment: any): any
		return luau.load(source, {
			debugName = "weapon condition wiring",
			environment = environment,
			injectGlobals = true,
		})()
	end,
}
for _, case in ipairs(require("./shared/WeaponConditionCases")) do
	table.insert(suites, { case = case, subject = weaponConditionSubject })
end

-- Display of the weapon condition on the grid and the hotbar. The view may only require UiTheme.
local weaponConditionViewSubject = {
	view = luau.load(fs.readFile("src/shared/Eldoria/WeaponConditionView.luau"), {
		debugName = "WeaponConditionView",
		environment = {
			script = { Parent = { UiTheme = uiThemeMarker } },
			require = function(target: any): any
				assert(target == uiThemeMarker, "WeaponConditionView may only require UiTheme")
				return uiTheme
			end,
		},
		injectGlobals = true,
	})(),
	state = weaponConditionSubject.state,
	protocol = weaponConditionProtocol,
	theme = uiTheme,
	layout = uiLayout,
	instances = weaponInstances,
	weaponDefs = weaponDefs,
	shieldDefs = shieldDefs,
	inventoryProtocol = inventoryProtocol,
	read = fs.readFile,
	load = weaponConditionSubject.load,
}
for _, case in ipairs(require("./shared/WeaponConditionViewCases")) do
	table.insert(suites, { case = case, subject = weaponConditionViewSubject })
end

-- Weapon records bound to inventory stacks: the real store on the real grid, vendor inventory and Port functions, then
-- the message, the client state and the view.
for _, case in ipairs(require("./shared/WeaponBindingCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			instances = weaponInstances,
			rules = itemRules,
			defs = weaponDefs,
			items = catalog,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			newVendor = newVendor,
			service = groundBagService,
			core = groundBagCore,
			protocol = weaponConditionProtocol,
			outbox = weaponConditionSubject.outbox,
			state = weaponConditionSubject.state,
			view = weaponConditionViewSubject.view,
			read = fs.readFile,
			load = weaponConditionSubject.load,
		},
	})
end
-- Icon atlas of the phone HUD: rectangles, id, race fallback.
for _, case in ipairs(require("./shared/HudIconAtlasCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			atlas = loadPure("src/shared/Eldoria/HudIconAtlas.luau", "HudIconAtlas"),
			frames = loadPure("src/shared/Eldoria/UiFrameImages.luau", "UiFrameImages"),
			races = { Human = true, Elf = true, Dwarf = true, Orc = true },
			read = fs.readFile,
			json = function(text: string): any
				return serde.decode("json", text)
			end,
		},
	})
end
-- Race UI art of the inventory, equipment, loot and hideout windows: ids, PNGs, slices and colours.
for _, case in ipairs(require("./shared/UiRaceFrameCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			race = loadPure("src/shared/Eldoria/UiRaceFrameImages.luau", "UiRaceFrameImages"),
			frames = loadPure("src/shared/Eldoria/UiFrameImages.luau", "UiFrameImages"),
			theme = uiTheme,
			read = fs.readFile,
			json = function(text: string): any
				return serde.decode("json", text)
			end,
		},
	})
end

-- The rarity look of rolled weapons on the character sheet, the loot window and the settlement chest panel.
local rarityPanelsSubject = {
	view = weaponConditionViewSubject.view,
	theme = uiTheme,
	layout = uiLayout,
	weaponDefs = weaponDefs,
	shieldDefs = shieldDefs,
	inventoryProtocol = inventoryProtocol,
	itemData = catalog,
	itemIcons = itemIcons,
	itemIconImages = itemIconImages,
	raceData = raceData,
	gameMode = gameMode,
	equipmentCore = equipmentCore,
	equipmentView = equipmentView,
	slotKinds = loadPure("src/shared/Eldoria/SlotKinds.luau", "SlotKinds"),
	characterStats = loadPure("src/shared/Eldoria/CharacterStats.luau", "CharacterStats"),
	adapter = survivorCoreAdapter,
	settlementSession = settlementSession,
	hideout = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout"),
	loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
	loadReadiness = loadReadiness,
	inputMap = inputMap,
	inputRules = inputRules,
	mouseAim = mouseAim,
	roblox = roblox,
	read = fs.readFile,
	load = weaponConditionSubject.load,
}
for _, case in ipairs(require("./shared/RarityPanelsCases")) do
	table.insert(suites, { case = case, subject = rarityPanelsSubject })
end

-- Shields in the weapon record store: rows, mint, wear, broken gate, worn pin, stash and transit.
for _, case in ipairs(require("./shared/ShieldConditionCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			instances = weaponInstances,
			rules = itemRules,
			weaponDefs = weaponDefs,
			shieldDefs = shieldDefs,
			items = catalog,
			protocol = weaponConditionProtocol,
			transit = loadPure("src/server/TransitRecord.luau", "TransitRecord"),
			settlement = settlement,
			read = fs.readFile,
			load = weaponConditionSubject.load,
			list = listLuau,
		},
	})
end

-- The gear cases of TransitCases use the real weapon store and run controller.
transitSubject.weapons = weaponInstances.new({ itemRules = itemRules, rows = weaponDefs.rows })
transitSubject.equipmentCore = equipmentCore

-- Armor drops: pure server-only selection over the real item defs.
for _, case in ipairs(require("./shared/ArmorLootCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			loot = loadPure("src/server/ArmorLoot.luau", "ArmorLoot"),
			items = catalog.Items,
			read = fs.readFile,
		},
	})
end

-- Supply (bandage) drops: pure server-only rules; a fresh module per case because a case breaks the table.
for _, case in ipairs(require("./shared/SupplyLootCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			loot = loadPure("src/server/SupplyLoot.luau", "SupplyLoot"),
			items = catalog.Items,
			read = fs.readFile,
		},
	})
end

-- Enemy stat rules (#224): pure server-only module against the real adapter's template list.
local enemyStats = loadPure("src/server/EnemyStats.luau", "EnemyStats")
for _, case in ipairs(require("./shared/EnemyStatsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			stats = enemyStats,
			adapter = survivorCoreAdapter,
			enemies = campSubject.enemies,
			core = equipmentCore,
			read = fs.readFile,
		},
	})
end

-- Modular character kit: pure rules over the generated manifest and the kit slots of LookData.
local kitManifest = loadPure("src/server/KitManifest.luau", "KitManifest")
local kitRules = loadPure("src/server/KitRules.luau", "KitRules")
-- The generated human kits, each with the spec of the presets it was exported from.
local humanKits = {}
for sex, name in { m = "KitManifestHumanM", f = "KitManifestHumanF" } do
	humanKits["human_" .. sex] = {
		manifest = loadPure(`src/server/{name}.luau`, name),
		spec = serde.decode("json", fs.readFile(`assets/specs/characters-hero-human-{sex}-v1.json`)),
	}
end
for _, case in ipairs(require("./shared/KitRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = kitRules,
			manifest = kitManifest,
			humans = humanKits,
			data = lookData,
			loc = lookLoc,
			headgear = loadPure("src/shared/Eldoria/KitHeadgear.luau", "KitHeadgear"),
			clothes = humanKitClothes,
			items = catalog.Items,
		},
	})
end

-- Robelior human kit: generated manifest fragments (base, fit-reference knight, leather armour).
local robeliorBase = loadPure("src/server/KitManifestRobeliorHumanM.luau", "KitManifestRobeliorHumanM")
local robeliorKnight =
	loadPure("src/server/KitManifestRobeliorHumanMKnight.luau", "KitManifestRobeliorHumanMKnight")
local robeliorLeather =
	loadPure("src/server/KitManifestRobeliorHumanMLeather.luau", "KitManifestRobeliorHumanMLeather")
for _, case in ipairs(require("./shared/KitManifestRobeliorCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = kitRules,
			base = robeliorBase,
			knight = robeliorKnight,
			leather = robeliorLeather,
		},
	})
end

-- Robelior orc kit: the ready-made orc figure in swappable parts.
local raceFigures = loadPure("src/server/RobeliorRaceFigureManifest.luau", "RobeliorRaceFigureManifest")
local orcKit = loadPure("src/server/KitManifestRobeliorOrc.luau", "KitManifestRobeliorOrc")
for _, case in ipairs(require("./shared/KitManifestRobeliorOrcCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = kitRules,
			manifest = orcKit,
			figure = raceFigures.races[1],
			source = fs.readFile("src/server/KitManifestRobeliorOrc.luau"),
		},
	})
end

-- Bandit kit: generated manifest, every slot of it.
local banditManifest = loadPure("src/server/KitManifestBandit.luau", "KitManifestBandit")
for _, case in ipairs(require("./shared/KitManifestBanditCases")) do
	table.insert(suites, { case = case, subject = { rules = kitRules, manifest = banditManifest } })
end

-- Low-poly human kit: generated manifest against the human kit it can replace.
for _, case in ipairs(require("./shared/KitManifestLowpolyCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = kitRules,
			manifest = loadPure("src/server/KitManifestLowpolyHumanM.luau", "KitManifestLowpolyHumanM"),
			human = humanKits.human_m.manifest,
			data = lookData,
		},
	})
end

-- Figure enemies: roster templates on Lune's Roblox Instances with a fake loader, and the data of the three types.
local rosterManifest = loadPure("src/server/RosterManifest.luau", "RosterManifest")
local banditFigures = loadPure("src/server/BanditFigureManifest.luau", "BanditFigureManifest")
-- An outfit fragment of the Robelior man with another asset id of its skinned cape.
local function withCape(source: any, assetId: number): any
	local function copy(value: any): any
		if type(value) ~= "table" then
			return value
		end
		local out: any = {}
		for key, item in value do
			out[key] = copy(item)
		end
		return out
	end
	local fragment = copy(source)
	fragment.slots.cape.options[fragment.slots.cape.default].cloth.assetId = assetId
	return fragment
end
local figureSubject = {
	-- races: another manifest in place of RobeliorRaceFigureManifest. orcKitId: asset id of the orc kit instead of the one in
	-- its manifest; without it the kit counts as not uploaded, so that no other test depends on the state of that upload.
	-- capeId: the same for the skinned cape of the Robelior knight; leatherId, leatherCapeId: for his leather armour and its cape.
	load = function(
		races: any?,
		orcKitId: number?,
		capeId: number?,
		leatherId: number?,
		leatherCapeId: number?
	): any
		local raceManifest = races or raceFigures
		local knight = withCape(robeliorKnight, capeId or 0)
		local leather = withCape(robeliorLeather, leatherCapeId or 0)
		local library = luau.load(fs.readFile("src/server/FigureLibrary.luau"), {
			debugName = "FigureLibrary",
			environment = {
				Instance = roblox.Instance,
				Vector3 = roblox.Vector3,
				CFrame = roblox.CFrame,
				Color3 = roblox.Color3,
				Enum = roblox.Enum,
				script = {
					Parent = {
						RosterManifest = rosterManifest,
						RobeliorRaceFigureManifest = raceManifest,
						BanditFigureManifest = banditFigures,
						KitManifestHumanM = humanKits.human_m.manifest,
						KitManifestHumanF = humanKits.human_f.manifest,
						KitManifestRobeliorHumanM = robeliorBase,
						KitManifestRobeliorHumanMKnight = knight,
						KitManifestRobeliorHumanMLeather = leather,
						KitManifestRobeliorOrc = orcKit,
						KitRules = kitRules,
					},
				},
				require = function(module: any): any
					assert(
						module == rosterManifest
							or module == raceManifest
							or module == banditFigures
							or module == humanKits.human_m.manifest
							or module == humanKits.human_f.manifest
							or module == robeliorBase
							or module == knight
							or module == leather
							or module == orcKit
							or module == kitRules,
						"FigureLibrary may only require its manifests and KitRules"
					)
					return module
				end,
			},
			injectGlobals = true,
		})()
		assert(library.KITS.robelior_orc.assetId == orcKit.assetId, "the orc kit names its asset itself")
		library.KITS.robelior_orc.assetId = orcKitId or 0
		assert(
			library.KITS.Human_m_robelior.leatherAssetId == library.ROBELIOR_LEATHER_ASSET_ID,
			"the leather armour of the kit"
		)
		library.KITS.Human_m_robelior.leatherAssetId = leatherId or 0
		return library
	end,
	orcKit = orcKit,
	manifest = rosterManifest,
	raceFigures = raceFigures,
	banditFigures = banditFigures,
	banditManifest = banditManifest,
	robeliorBase = robeliorBase,
	robeliorKnight = robeliorKnight,
	robeliorLeather = robeliorLeather,
	humans = humanKits,
	clothes = humanKitClothes,
	kitRules = kitRules,
	loadSource = armSwingSubject.load,
	lookData = lookData,
	roblox = roblox,
	wear = luau.load(fs.readFile("src/server/CharacterKitWear.luau"), {
		debugName = "CharacterKitWear",
		environment = { Instance = roblox.Instance, Vector3 = roblox.Vector3, CFrame = roblox.CFrame },
		injectGlobals = true,
	})(),
	factory = armSwingSubject.factory,
	stats = enemyStats,
	weapons = armSwingSubject.weapons,
	profiles = enemyAttackProfiles,
	poseJoints = creaturePose.Joints,
	voices = loadPure("src/shared/Eldoria/SoundDefs.luau", "SoundDefs").ENEMY_VOICES,
	items = catalog,
	read = fs.readFile,
}
-- Mouth movement: loudness and prepared tracks, the mouth packs on a worn figure, the client view.
local mouthSubject = {
	motion = loadPure("src/shared/Eldoria/MouthMotion.luau", "MouthMotion"),
	tracks = loadPure("src/shared/Eldoria/MouthTracks.luau", "MouthTracks"),
	manifest = loadPure("src/server/MouthManifest.luau", "MouthManifest"),
	view = loadPure("src/client/MouthView.luau", "MouthView"),
	newLibrary = function(): any
		return luau.load(fs.readFile("src/server/MouthLibrary.luau"), {
			debugName = "MouthLibrary",
			environment = { Vector3 = roblox.Vector3, CFrame = roblox.CFrame },
			injectGlobals = true,
		})()
	end,
	figures = figureSubject.load(),
	wear = figureSubject.wear,
	human = robeliorBase,
	orcKit = orcKit,
	raceFigures = raceFigures,
	roblox = roblox,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/MouthCases")) do
	table.insert(suites, { case = case, subject = mouthSubject })
end
for _, case in ipairs(require("./shared/FigureLibraryCases")) do
	table.insert(suites, { case = case, subject = figureSubject })
end

-- The swinging cloak: ClothSim, the cloak in FigureLibrary and CharacterKitWear, the client script.
local clothSim = loadPure("src/shared/Eldoria/ClothSim.luau", "ClothSim")
for _, case in ipairs(require("./shared/ClothCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			sim = clothSim,
			figures = figureSubject,
			roblox = roblox,
			runClient = function(services: any, world: any, camera: any)
				local eldoria = {
					WaitForChild = function(_self: any, name: string): any
						assert(name == "ClothSim", name)
						return clothSim
					end,
				}
				services.ReplicatedStorage = {
					WaitForChild = function(_self: any, name: string): any
						assert(name == "Eldoria", name)
						return eldoria
					end,
				}
				-- A Lune Instance has no CurrentCamera: reads of it go to `camera`.
				local source = string.gsub(
					fs.readFile("src/client/EldoriaCloth.client.luau"),
					"workspace%.CurrentCamera",
					"currentCamera"
				)
				luau.load(source, {
					debugName = "EldoriaCloth",
					environment = {
						game = {
							GetService = function(_self: any, name: string): any
								return services[name]
							end,
						},
						workspace = world,
						currentCamera = camera,
						CFrame = roblox.CFrame,
						Vector3 = roblox.Vector3,
						require = function(module: any): any
							return module
						end,
					},
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- Jointed enemy models: EnemyRigBuilder on Lune Instances with a fake loader, over the real EnemyRigData and AssetLibrary.
local enemyRigData = loadPure("src/server/EnemyRigData.luau", "EnemyRigData")
for _, case in ipairs(require("./shared/EnemyRigBuilderCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			data = enemyRigData,
			figures = figureSubject.load,
			roster = rosterManifest,
			roblox = roblox,
			read = fs.readFile,
			load = function(path: string, script: any): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = {
						Instance = roblox.Instance,
						Vector3 = roblox.Vector3,
						CFrame = roblox.CFrame,
						Color3 = roblox.Color3,
						Enum = roblox.Enum,
						script = script,
						require = function(module: any): any
							assert(
								module == enemyRigData,
								"EnemyRigBuilder may only require its data at import"
							)
							return module
						end,
					},
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- Hideout models (uploaded Blender assets): generated data vs specs, rotation conversion, rules, server library on Lune.
local hideoutModelRules = loadPure("src/shared/Eldoria/HideoutModelRules.luau", "HideoutModelRules")
local hideoutModelData = loadPure("src/shared/Eldoria/HideoutModels.luau", "HideoutModels")
for _, case in ipairs(require("./shared/HideoutModelsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			data = hideoutModelData,
			rules = hideoutModelRules,
			roblox = roblox,
			read = fs.readFile,
			json = function(path: string): any
				return serde.decode("json", fs.readFile(path))
			end,
			loadLibrary = function(): any
				return luau.load(fs.readFile("src/server/HideoutModelLibrary.luau"), {
					debugName = "HideoutModelLibrary",
					environment = {
						Instance = roblox.Instance,
						Vector3 = roblox.Vector3,
						CFrame = roblox.CFrame,
						Color3 = roblox.Color3,
						Enum = roblox.Enum,
					},
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- Race-selection figures: pure rules and source pins, then the server publisher over the real FigureLibrary.
local previewFigureRules = loadPure("src/shared/Eldoria/PreviewFigures.luau", "PreviewFigures")
for _, case in ipairs(require("./shared/PreviewFiguresCases")) do
	table.insert(suites, { case = case, subject = { rules = previewFigureRules, read = fs.readFile } })
end
for _, case in ipairs(require("./shared/PreviewFigurePublisherCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = previewFigureRules,
			roblox = roblox,
			figures = figureSubject,
			loadPublisher = function(): any
				return luau.load(fs.readFile("src/server/PreviewFigurePublisher.luau"), {
					debugName = "PreviewFigurePublisher",
					environment = {
						Instance = roblox.Instance,
					},
					injectGlobals = true,
				})()
			end,
		},
	})
end

-- Hideout models as scenery on the normal maps: pure site rules, the authored sandbox spawns, wiring of the scripts.
local worldCampRules = loadPure("src/shared/Eldoria/WorldCampRules.luau", "WorldCampRules")
local sandboxSpawns = loadPure("src/server/SandboxSpawns.luau", "SandboxSpawns")
for _, case in ipairs(require("./shared/WorldCampRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			rules = worldCampRules,
			spawns = sandboxSpawns,
			data = hideoutModelData,
			roblox = roblox,
			read = fs.readFile,
			loadRealm = realmLayoutSubject.load,
		},
	})
end

-- Loot by rank (#224 slice 4): pure server-only module against the real rank list and the unchanged drop gates.
for _, case in ipairs(require("./shared/EnemyRankLootCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			-- A fresh module per case: some cases break the table on purpose.
			load = function()
				return loadPure("src/server/EnemyRankLoot.luau", "EnemyRankLoot")
			end,
			stats = enemyStats,
			weapon = loadPure("src/server/WeaponLoot.luau", "WeaponLoot"),
			armor = loadPure("src/server/ArmorLoot.luau", "ArmorLoot"),
			rows = weaponDefs.rows,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- Enemy nameplate and boss bar rules (#224 slice 3), against the server trait ids and the real HUD layout.
local nameplateRules = loadPure("src/shared/Eldoria/EnemyNameplateRules.luau", "EnemyNameplateRules")
for _, case in ipairs(require("./shared/EnemyNameplateCases")) do
	table.insert(suites, {
		case = case,
		subject = { rules = nameplateRules, stats = enemyStats, layout = uiLayout, read = fs.readFile },
	})
end

-- Character values of the stats view: the real equipment core, adapter and item defs.
local characterStats = loadPure("src/shared/Eldoria/CharacterStats.luau", "CharacterStats")
for _, case in ipairs(require("./shared/CharacterStatsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			stats = characterStats,
			core = equipmentCore,
			adapter = survivorCoreAdapter,
			items = catalog.Items,
		},
	})
end

-- Loot chest placement (pure, fake probes): no chest floats on a canopy, roof or slope.
local chestPlacement = loadPure("src/shared/Eldoria/ChestPlacement.luau", "ChestPlacement")
for _, case in ipairs(require("./shared/ChestPlacementCases")) do
	table.insert(suites, { case = case, subject = chestPlacement })
end

-- Containers and furnishings in the wooden houses: pure layout over the real house data of the Studio tool.
local housePieces = loadPure("src/shared/Eldoria/HousePieces.luau", "HousePieces")
local houseLayoutSubject = {
	pieces = housePieces,
	layout = luau.load(fs.readFile("src/shared/Eldoria/HouseLayout.luau"), {
		debugName = "HouseLayout",
		environment = {
			script = { Parent = { HousePieces = housePieces } },
			require = function(module: any): any
				return module
			end,
		},
		injectGlobals = true,
	})(),
	houses = loadPure("tools/studio/vr_woodhouse_data.luau", "WoodHouseData").houses,
}
for _, case in ipairs(require("./shared/HouseLayoutCases")) do
	table.insert(suites, { case = case, subject = houseLayoutSubject })
end

-- The Crown watchtower: generated data (tools/studio/crown_tower_data.luau) against the same pure layout. Own subject key, not part of s.houses.
local crownTowerData = loadPure("tools/studio/crown_tower_data.luau", "CrownTowerData")
local crownTowerSubject = {
	layout = houseLayoutSubject.layout,
	tower = crownTowerData.houses.watchtower,
	doorway = crownTowerData.doorway,
}
for _, case in ipairs(require("./shared/CrownTowerCases")) do
	table.insert(suites, { case = case, subject = crownTowerSubject })
end

-- The Crown castle wall kit: generated modules and example compositions (tools/studio/crown_wall_data.luau). Own subject key.
local crownWallSubject = {
	layout = houseLayoutSubject.layout,
	wallKit = loadPure("tools/studio/crown_wall_data.luau", "CrownWallData"),
}
for _, case in ipairs(require("./shared/CrownWallCases")) do
	table.insert(suites, { case = case, subject = crownWallSubject })
end

-- The Crown fence kit: generated modules and example compositions (tools/studio/crown_fence_data.luau). Own subject key.
local crownFenceSubject = {
	fenceKit = loadPure("tools/studio/crown_fence_data.luau", "CrownFenceData"),
}
for _, case in ipairs(require("./shared/CrownFenceCases")) do
	table.insert(suites, { case = case, subject = crownFenceSubject })
end

-- The Crown house kit: generated modules, four houses and the L-house (tools/studio/crown_house_data.luau) against the pure layout. Own subject key.
local crownHouseSubject = {
	layout = houseLayoutSubject.layout,
	houseKit = loadPure("tools/studio/crown_house_data.luau", "CrownHouseData"),
}
for _, case in ipairs(require("./shared/CrownHouseCases")) do
	table.insert(suites, { case = case, subject = crownHouseSubject })
end

-- UiConfig needs the SurvivorCore Config module, so its Keybinds table is read from the source text.
local uiKeybinds = {}
do
	local source = fs.readFile("src/shared/SurvivorCore/shared/UiConfig.luau")
	local block = string.match(source, "Keybinds = {(.-)\n\t},")
	assert(block, "UiConfig Keybinds block")
	for action, name in string.gmatch(block, '(%w+) = "(%w+)"') do
		uiKeybinds[action] = name
	end
	assert(next(uiKeybinds), "UiConfig keybinds found")
end
-- Container Search key must not collide with another bound key (client sources are scanned by whole KeyCode name).
local keyFiles = {}
for _, dir in ipairs({ "src/client", "src/shared/SurvivorCore/client" }) do
	for _, path in ipairs(listAll(dir)) do
		if string.match(path, "%.luau$") then
			keyFiles[path] = fs.readFile(path)
		end
	end
end
for _, case in ipairs(require("./shared/HouseContainerKeyCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			pieces = housePieces,
			healing = loadPure("src/shared/Eldoria/HealingUse.luau", "HealingUse"),
			spell = spellCastRules,
			uiConfig = { DEFAULTS = { Keybinds = uiKeybinds } },
			files = keyFiles,
		},
	})
end

-- The loot container service with fake services; every load is a fresh server.
local lootContainerSubject = {
	loot = loadPure("src/server/HouseLootRules.luau", "HouseLootRules"),
	rules = worldGrantRules,
	items = catalog.Items,
	loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
	read = fs.readFile,
	load = function(bridge: any): any
		local out: any = { notices = {}, warned = {}, delays = {} }
		out.guards = loadPure("src/server/CampGuards.luau", "CampGuards")
		out.access = {
			refusal = function(player: any, container: any): string?
				return if out.refuse then out.refuse(player, container) else nil
			end,
		}
		local services: any = {
			ReplicatedStorage = {
				Eldoria = {
					ItemData = {
						Get = function(itemId: string): any
							return { Name = "Name of " .. itemId }
						end,
					},
					WorldGrantRules = worldGrantRules,
					Remotes = {
						Notify = {
							FireClient = function(_self: any, player: any, text: any, color: string)
								table.insert(out.notices, { player = player, text = text, color = color })
							end,
						},
					},
				},
			},
			ServerStorage = {
				WaitForChild = function(_self: any, name: string): any
					return if name == "EldoriaGrantItem" then bridge else nil
				end,
			},
		}
		out.service = luau.load(fs.readFile("src/server/LootContainerService.luau"), {
			debugName = "LootContainerService",
			environment = {
				game = {
					GetService = function(_self: any, name: string): any
						return services[name]
					end,
				},
				script = { Parent = { CampGuards = out.guards, ContainerAccess = out.access } },
				require = function(module: any): any
					return module
				end,
				task = {
					spawn = function(run: any)
						run()
					end,
					delay = function(seconds: number, run: any)
						table.insert(out.delays, { seconds = seconds, run = run })
					end,
				},
				warn = function(message: string)
					table.insert(out.warned, message)
				end,
			},
			injectGlobals = true,
		})()
		return out
	end,
}
for _, case in ipairs(require("./shared/LootContainerCases")) do
	table.insert(suites, { case = case, subject = lootContainerSubject })
end

-- Real instances and CFrames; the raycast is injected. Every load is a fresh registry.
local containerAccessSubject = {
	roblox = roblox,
	read = fs.readFile,
	load = function(world: any?): any
		return luau.load(fs.readFile("src/server/ContainerAccess.luau"), {
			debugName = "ContainerAccess",
			environment = {
				Vector3 = roblox.Vector3,
				Enum = { RaycastFilterType = { Exclude = "Exclude" } },
				RaycastParams = {
					new = function(): any
						return {}
					end,
				},
				workspace = world,
			},
			injectGlobals = true,
		})()
	end,
}
for _, case in ipairs(require("./shared/ContainerAccessCases")) do
	table.insert(suites, { case = case, subject = containerAccessSubject })
end

-- Hand-placed containers: the real server modules together on fake instances.
local placedPieces = loadPure("src/shared/Eldoria/HousePieces.luau", "HousePieces")
local placedContainerSubject = {
	roblox = roblox,
	read = fs.readFile,
	pieces = placedPieces,
	openable = loadPure("src/shared/Eldoria/OpenableRules.luau", "OpenableRules"),
	rules = loadPure("src/shared/Eldoria/WorldGrantRules.luau", "WorldGrantRules"),
	loot = loadPure("src/server/HouseLootRules.luau", "HouseLootRules"),
	load = function(path: string, environment: any): any
		return luau.load(fs.readFile(path), {
			debugName = path,
			environment = environment,
			injectGlobals = true,
		})()
	end,
} :: any
placedContainerSubject.layout = placedContainerSubject.load("src/shared/Eldoria/HouseLayout.luau", {
	script = { Parent = { HousePieces = placedPieces } },
	require = function(module: any): any
		return module
	end,
})
for _, case in ipairs(require("./shared/PlacedContainerCases")) do
	table.insert(suites, { case = case, subject = placedContainerSubject })
end

for _, case in ipairs(require("./shared/StarterKitCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			kit = loadPure("src/shared/Eldoria/StarterKit.luau", "StarterKit"),
			adapter = survivorCoreAdapter,
			read = fs.readFile,
		},
	})
end

local loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc")
for _, case in ipairs(require("./shared/LocCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			loc = loc,
			read = fs.readFile,
			travel = loadPure("src/server/TravelRules.luau", "TravelRules"),
		},
	})
end

-- UI frame art (issue #2): ids, catalog rows, PNG sizes, slice rects and scales, Loc keys of the settlement and quest windows.
local uiFrameImages = loadPure("src/shared/Eldoria/UiFrameImages.luau", "UiFrameImages")
for _, case in ipairs(require("./shared/UiFramesCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			frames = uiFrameImages,
			loc = loc,
			items = catalog,
			questDefs = questDefs,
			hideoutCosts = loadPure("src/shared/Eldoria/Hideout.luau", "Hideout").COSTS,
			settlementCosts = settlement.UPGRADE_COSTS,
			read = fs.readFile,
			json = function(text: string): any
				return serde.decode("json", text)
			end,
		},
	})
end

local expeditionNav = loadPure("src/shared/Eldoria/ExpeditionNav.luau", "ExpeditionNav")
for _, case in ipairs(require("./shared/ExpeditionNavCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			nav = expeditionNav,
			decode = function(text: string): any
				return serde.decode("json", text)
			end,
			read = fs.readFile,
		},
	})
end

-- Navigation: map/compass math, mode rules, realm data (pure) plus source guards.
local navigationSubject = {
	rules = loadPure("src/shared/Eldoria/NavigationRules.luau", "NavigationRules"),
	math = loadPure("src/shared/Eldoria/NavigationMath.luau", "NavigationMath"),
	realm = loadPure("src/shared/Eldoria/NavigationRealm.luau", "NavigationRealm"),
	party = loadPure("src/shared/Eldoria/NavigationParty.luau", "NavigationParty"),
	data = navRealmData,
	markProbe = loadPure("src/server/EnemyMarkProbe.luau", "EnemyMarkProbe"),
	sight = loadPure("src/shared/Eldoria/SightRay.luau", "SightRay"),
	v3 = roblox.Vector3,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/NavigationCases")) do
	table.insert(suites, { case = case, subject = navigationSubject })
end
for _, case in ipairs(require("./shared/EnemyMarkCases")) do
	table.insert(suites, { case = case, subject = navigationSubject })
end

-- Party configuration (pure data + validation) plus a source guard.
local partyConfigSubject = {
	config = loadPure("src/shared/Eldoria/PartyConfig.luau", "PartyConfig"),
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/PartyConfigCases")) do
	table.insert(suites, { case = case, subject = partyConfigSubject })
end

-- HUD rules (pure) and layout health block plus source guards.
local hudSubject = {
	rules = loadPure("src/shared/Eldoria/HudRules.luau", "HudRules"),
	layout = uiLayout,
	icons = loadPure("src/shared/Eldoria/NavigationIcons.luau", "NavigationIcons"),
	outbox = loadPure("src/shared/Eldoria/PingOutbox.luau", "PingOutbox"),
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/HudRulesCases")) do
	table.insert(suites, { case = case, subject = hudSubject })
end

-- Healing items (#198 S1): rules, service, realm ration, regeneration per place role, wiring guards.
local healingSubject = {
	Rules = loadPure("src/shared/Eldoria/HealingUse.luau", "HealingUse"),
	Service = loadPure("src/server/HealingService.luau", "HealingService"),
	Ration = loadPure("src/server/RealmRation.luau", "RealmRation"),
	RunController = runController,
	ExpeditionRun = expeditionRun,
	ExpeditionStash = expeditionStash,
	Adapter = survivorCoreAdapter,
	PlaceConfig = placeConfig,
	items = catalog.Items,
	recipes = catalog.Recipes,
	layout = uiLayout,
	fakes = robloxFakes,
	loadSource = function(source: string, environment: any): any
		return luau.load(
			source,
			{ debugName = "source slice", environment = environment, injectGlobals = true }
		)()
	end,
	load = function(path: string, environment: any): any
		return luau.load(fs.readFile(path), {
			debugName = path,
			environment = environment,
			injectGlobals = true,
		})()
	end,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/HealingCases")) do
	table.insert(suites, { case = case, subject = healingSubject })
end

-- Weapon condition on the owned entries (ADR 0027 slice 4b-2, steps 5a to 5c-2, unwired) through the real gate.
for _, list in
	ipairs({
		require("./shared/WeaponLedgerCases"),
		require("./shared/WeaponLedgerPoolsCases"),
		require("./shared/WeaponLedgerStashCases"),
		require("./shared/WeaponLedgerPlayCases"),
	} :: { any })
do
	for _, case in ipairs(list) do
		table.insert(suites, {
			case = case,
			subject = {
				module = loadPure("src/server/WeaponLedger.luau", "WeaponLedger"),
				instances = weaponInstances,
				rules = itemRules,
				weaponDefs = weaponDefs,
				shieldDefs = shieldDefs,
				catalog = catalog,
				gate = inventoryGate,
				owner = gridOwner,
				grid = gridInventoryForOwner,
				equipment = itemLedgerSubject.EquipmentCore,
				transit = transitRecord,
				settlement = settlement,
				session = settlementSession,
				read = fs.readFile,
				list = listLuau,
			},
		})
	end
end

-- Repair kits: the store rule, the service and the server wiring.
for _, case in ipairs(require("./shared/RepairCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			service = loadPure("src/server/RepairService.luau", "RepairService"),
			instances = weaponInstances,
			rules = itemRules,
			weaponDefs = weaponDefs,
			shieldDefs = shieldDefs,
			catalog = catalog,
			healing = healingSubject.Rules,
			read = fs.readFile,
			load = weaponConditionSubject.load,
			list = listLuau,
		},
	})
end

-- Hotbar slot intents: the real server script and HandTools against fake remotes, bridges, Port and Tools.
local hotbarEquipSubject = {
	modules = {
		HandTools = loadPure("src/server/HandTools.luau", "HandTools"),
		QuickSelect = quickSelect,
		CooldownGate = cooldownGate,
	},
	fakes = robloxFakes,
	load = healingSubject.load,
}
for _, case in ipairs(require("./shared/HotbarEquipCases")) do
	table.insert(suites, { case = case, subject = hotbarEquipSubject })
end

-- Hotbar slots 4 (healing) and 5 (mana), slot kinds, panel highlight and the equipment server minors.
local hotbarSlotsSubject = {
	Kinds = loadPure("src/shared/Eldoria/SlotKinds.luau", "SlotKinds"),
	Healing = healingSubject.Rules,
	View = equipmentView,
	Core = equipmentCore,
	defs = catalog.Items,
	HandTools = hotbarEquipSubject.modules.HandTools,
	loadHudIcons = function(env: any)
		return luau.load(
			fs.readFile("src/client/HudIcons.luau"),
			{ debugName = "HudIcons", environment = env, injectGlobals = true }
		)()
	end,
	loadQuickHeal = function()
		return loadPure("src/client/QuickHeal.luau", "QuickHeal")
	end,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/HotbarSlotsCases")) do
	table.insert(suites, { case = case, subject = hotbarSlotsSubject })
end

-- Audio: cue content, scene decisions and the client player with a fake backend.
local soundSubject = {
	DR = loadPure("src/shared/Eldoria/DefinitionRegistry.luau", "DefinitionRegistry"),
	SD = loadPure("src/shared/Eldoria/SoundDefs.luau", "SoundDefs"),
	Director = loadPure("src/shared/Eldoria/SoundDirector.luau", "SoundDirector"),
	Feedback = hitFeedback,
	Player = loadPure("src/client/SoundPlayer.luau", "SoundPlayer"),
	newHub = function()
		return loadPure("src/client/SoundHub.luau", "SoundHub")
	end,
	loadBackend = function(env: any)
		return luau.load(
			fs.readFile("src/client/SoundBackend.luau"),
			{ debugName = "SoundBackend", environment = env, injectGlobals = true }
		)()
	end,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/SoundCases")) do
	table.insert(suites, { case = case, subject = soundSubject })
end

-- Runtime character kit (NOT wired): pure picks and plans on the baked data, and the wearer on Lune's Roblox
-- Instances with a fake ApplyMesh (Studio UNVERIFIED).
local characterKitData = loadPure("src/shared/Eldoria/CharacterKitData.luau", "CharacterKitData")
local function loadCharacterKit(data: any): any
	return luau.load(fs.readFile("src/shared/Eldoria/CharacterKit.luau"), {
		debugName = "CharacterKit",
		environment = {
			script = { Parent = { CharacterKitData = data } },
			require = function(module: any): any
				return module
			end,
		},
		injectGlobals = true,
	})()
end
local characterKit = loadCharacterKit(characterKitData)
for _, case in ipairs(require("./shared/CharacterKitCases")) do
	table.insert(suites, {
		case = case,
		subject = { kit = characterKit, data = characterKitData, load = loadCharacterKit, read = fs.readFile },
	})
end
local characterKitWear = luau.load(fs.readFile("src/server/CharacterKitWear.luau"), {
	debugName = "CharacterKitWear",
	environment = { Instance = roblox.Instance, Vector3 = roblox.Vector3, CFrame = roblox.CFrame },
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/CharacterKitWearCases")) do
	table.insert(suites, {
		case = case,
		subject = { wear = characterKitWear, kit = characterKit, roblox = roblox },
	})
end

-- Eldoria tools (Studio plugin core, tools/studio/eldoria-tools): every tests/studio-tools/*.test.luau is its own Lune
-- script (support.luau holds the shared fakes); a non-zero exit code is a failure. Files from other modules are picked up
-- automatically.
local studioTests = {}
for _, file in ipairs(fs.readDir("tests/studio-tools")) do
	if string.match(file, "%.test%.luau$") then
		table.insert(studioTests, file)
	end
end
table.sort(studioTests)
for _, file in ipairs(studioTests) do
	table.insert(suites, {
		case = {
			name = "studio-tools/" .. file,
			run = function()
				local result = process.exec("lune", { "run", "tests/studio-tools/" .. file })
				assert(result.ok, result.stdout .. result.stderr)
			end,
		},
	})
end

-- Ambient wildlife and the quadruped library, over the generated WildlifeManifest.
local wildlifeEnv = {
	Instance = roblox.Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Color3 = roblox.Color3,
	Enum = roblox.Enum,
}
local wildlifeSubject = {
	clips = loadPure("src/shared/Eldoria/WildlifeClips.luau", "WildlifeClips"),
	brain = loadPure("src/server/WildlifeBrain.luau", "WildlifeBrain"),
	rules = loadPure("src/server/WildlifeRules.luau", "WildlifeRules"),
	tame = loadPure("src/server/WildlifeTame.luau", "WildlifeTame"),
	movement = loadPure("src/shared/Eldoria/MovementClips.luau", "MovementClips"),
	races = raceData,
	navData = navRealmData,
	loadFloor = function(workspace: any): any
		return luau.load(fs.readFile("src/server/FloorProbe.luau"), {
			debugName = "FloorProbe",
			environment = {
				workspace = workspace,
				Vector3 = roblox.Vector3,
				Enum = roblox.Enum,
				RaycastParams = {
					new = function(): any
						return {}
					end,
				},
			},
			injectGlobals = true,
		})()
	end,
	manifest = luau.load(fs.readFile("src/shared/Eldoria/WildlifeManifest.luau"), {
		debugName = "WildlifeManifest",
		environment = wildlifeEnv,
		injectGlobals = true,
	})(),
	loadLibrary = function(): any
		return luau.load(fs.readFile("src/server/WildlifeLibrary.luau"), {
			debugName = "WildlifeLibrary",
			environment = wildlifeEnv,
			injectGlobals = true,
		})()
	end,
	loadFigures = figureSubject.load,
	roblox = roblox,
	pose = creaturePose,
	read = fs.readFile,
}
for _, case in ipairs(require("./shared/WildlifeCases")) do
	table.insert(suites, { case = case, subject = wildlifeSubject })
end

-- Grass-free terrain region under houses and tents (pure math + source pins of the server wiring).
local houseGrassRegion = loadPure("src/shared/Eldoria/HouseGrassRegion.luau", "HouseGrassRegion")
for _, case in ipairs(require("./shared/HouseGrassRegionCases")) do
	table.insert(suites, { case = case, subject = { region = houseGrassRegion, read = fs.readFile } })
end

-- #12 T03: TEST-ONLY model of the proposed ADR 0025 transaction state machine (Lune only, unwired,
-- not an implementation and not a contract; lives under tests/, not src/).
local transactionModel = luau.load(fs.readFile("tests/shared/TransactionModel.luau"), {
	debugName = "TransactionModel",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/TransactionModelCases")) do
	table.insert(suites, { case = case, subject = { model = transactionModel, read = fs.readFile } })
end

-- Starter mission "Erster Erfolg" (#443): pure rules, config, placement with fake probes, source pins.
local firstSuccessSubject = {
	rules = loadPure("src/shared/Eldoria/FirstSuccessRules.luau", "FirstSuccessRules"),
	watch = loadPure("src/server/FirstSuccessGuardWatch.luau", "FirstSuccessGuardWatch"),
	point = loadPure("src/server/MissionPoint.luau", "MissionPoint"),
	config = loadPure("src/shared/Eldoria/FirstSuccessConfig.luau", "FirstSuccessConfig"),
	mood = loadPure("src/client/SampleMood.luau", "SampleMood"),
	items = catalog,
	loc = loadPure("src/shared/Eldoria/Loc.luau", "Loc"),
	layout = loadPure("src/shared/Eldoria/UiLayout.luau", "UiLayout"),
	read = fs.readFile,
	loadPlacement = function(): any
		local chestPlacementModule = loadPure("src/shared/Eldoria/ChestPlacement.luau", "ChestPlacement")
		return luau.load(fs.readFile("src/server/FirstSuccessPlacement.luau"), {
			debugName = "FirstSuccessPlacement",
			environment = {
				game = {
					GetService = function(_self: any, _name: string): any
						return { Eldoria = { ChestPlacement = chestPlacementModule } }
					end,
				},
				require = function(module: any): any
					return module
				end,
			},
			injectGlobals = true,
		})()
	end,
}
for _, case in ipairs(require("./shared/FirstSuccessCases")) do
	table.insert(suites, { case = case, subject = firstSuccessSubject })
end

-- Clip choice of the RigStyle "Clips" enemies.
local enemyClipSelector = loadPure("src/shared/Eldoria/EnemyClipSelector.luau", "EnemyClipSelector")
for _, case in ipairs(require("./shared/EnemyClipSelectorCases")) do
	table.insert(suites, { case = case, subject = enemyClipSelector })
end

-- Mini tutorial of that mission (#443): pure rules, the server switch and the real client scripts on fake Instances.
for _, case in ipairs(require("./shared/TutorialCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			roblox = roblox,
			fakes = robloxFakes,
			loadPure = loadPure,
			read = fs.readFile,
			load = function(path: string, environment: any): any
				return luau.load(fs.readFile(path), {
					debugName = path,
					environment = environment,
					injectGlobals = true,
				})()
			end,
		},
	})
end

local passed, failed = 0, 0
for _, entry in ipairs(suites) do
	local case = entry.case
	local ok, err = pcall(case.run, entry.subject)
	if ok then
		passed += 1
		print("PASS " .. case.name)
	else
		failed += 1
		warn("FAIL " .. case.name .. ": " .. tostring(err))
	end
end
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 or passed == 0 then
	process.exit(1)
end
