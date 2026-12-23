-- Validates that the expected source files exist and the project remains code-only Rojo.
local fs = require("@lune/fs")
local process = require("@lune/process")
local stdio = require("@lune/stdio")
local serde = require("@lune/serde")

local expected = {
	"src/server/EldoriaServer.server.luau",
	"src/server/EldoriaRaceSystem.server.luau",
	"src/server/EldoriaLootChests.server.luau",
	"src/server/EldoriaPersistence.server.luau",
	"src/server/EldoriaDayNight.server.luau",
	"src/server/EldoriaPickups.server.luau",
	"src/server/EldoriaHotbar.server.luau",
	"src/server_storage/EldoriaArtDirection.luau",
	"src/server_storage/EldoriaAssets/AssetLibrary.luau",
	"src/server_storage/EldoriaAssets/ImportGuide.luau",
	"src/client/EldoriaClient.client.luau",
	"src/client/EldoriaRaceUI.client.luau",
	"src/client/EldoriaWeatherFX.client.luau",
	"src/client/EldoriaHotbar.client.luau",
	"src/client/EldoriaCombat.client.luau",
	"src/client/EldoriaHitFeedback.client.luau",
	"src/client/EldoriaAudio.client.luau",
	"src/client/SoundBackend.luau",
	"src/client/SoundHub.luau",
	"src/client/SoundPlayer.luau",
	"src/shared/Eldoria/SoundDefs.luau",
	"src/shared/Eldoria/SoundDirector.luau",
	"src/client/EldoriaHarvest.client.luau",
	"src/client/EldoriaAchievements.client.luau",
	"src/shared/Eldoria/AchievementDefs.luau",
	"src/client/EldoriaQuests.client.luau",
	"src/shared/Eldoria/QuestDefs.luau",
	"src/shared/Eldoria/HitFeedback.luau",
	"src/shared/Eldoria/MouseAim.luau",
	"src/client/EldoriaMovement.client.luau",
	"src/shared/Eldoria/MeleeCombo.luau",
	"src/shared/Eldoria/MeleeAnimations.luau",
	"src/shared/Eldoria/MeleePoseData.luau",
	"src/shared/Eldoria/WeaponGrips.luau",
	"src/shared/Eldoria/TrailMarkers.luau",
	"src/shared/Eldoria/MeleePoseDriver.luau",
	"src/shared/Eldoria/PoseSample.luau",
	"src/client/MeleeAnimator.luau",
	"src/client/CharacterJointWriter.luau",
	"src/shared/Eldoria/ItemData.luau",
	"src/shared/Eldoria/WeaponDefs.luau",
	"src/shared/Eldoria/WeaponStats.luau",
	"tests/shared/WeaponStatsCases.luau",
	"src/shared/Eldoria/RaceData.luau",
	"src/shared/Eldoria/RaceMotion.luau",
	"src/shared/Eldoria/CreatureFactory.luau",
	"src/shared/Eldoria/QuickSelect.luau",
	"src/shared/Eldoria/CooldownGate.luau",
	"src/shared/Eldoria/InventorySchema.luau",
	"src/shared/Eldoria/GridInventory.luau",
	"src/shared/Eldoria/GridOwner.luau",
	"src/shared/Eldoria/InventoryGate.luau",
	"src/shared/Eldoria/InventoryGrants.luau",
	"src/shared/Eldoria/GroundBagCore.luau",
	"src/shared/Eldoria/EquipmentCore.luau",
	"src/shared/Eldoria/EquipmentView.luau",
	"src/shared/Eldoria/EquipmentVisualDefs.luau",
	"src/shared/Eldoria/EquipmentVisualResolver.luau",
	"src/shared/Eldoria/InventoryProtocol.luau",
	"src/shared/Eldoria/WorldGrantRules.luau",
	"src/shared/Eldoria/SpillRules.luau",
	"src/shared/Eldoria/LoadReadiness.luau",
	"src/shared/Eldoria/Settlement.luau",
	"src/shared/Eldoria/SettlementSession.luau",
	"src/server/EldoriaSettlement.server.luau",
	"src/client/EldoriaSettlement.client.luau",
	"tests/shared/SettlementSessionCases.luau",
	"src/shared/Eldoria/SurvivorCoreAdapter.luau",
	"src/server/EldoriaSurvivorCorePort.luau",
	"src/server/GroundBagService.luau",
	"src/server/ResourceNodeService.luau",
	"src/server/CodeWeaponVisual.luau",
	"src/server/WeaponLoot.luau",
	"src/server/ArmorLoot.luau",
	"tests/shared/ArmorLootCases.luau",
	"src/shared/Eldoria/CharacterStats.luau",
	"tests/shared/CharacterStatsCases.luau",
	"tests/shared/WeaponLootCases.luau",
	"tests/shared/WeaponLootRealmCases.luau",
	"src/server/EnemyWeapons.luau",
	"tests/shared/EnemyWeaponsCases.luau",
	"tests/shared/EnemyArmSwingCases.luau",
	"src/server/WeaponInstances.luau",
	"tests/shared/WeaponInstancesCases.luau",
	"src/shared/Eldoria/WeaponConditionProtocol.luau",
	"src/shared/Eldoria/WeaponConditionOutbox.luau",
	"src/shared/Eldoria/WeaponConditionState.luau",
	"src/shared/Eldoria/WeaponConditionView.luau",
	"src/client/WeaponConditionClient.luau",
	"tests/shared/WeaponConditionCases.luau",
	"tests/shared/WeaponConditionViewCases.luau",
	"tests/shared/WeaponBindingCases.luau",
	"tests/shared/RarityPanelsCases.luau",
	"src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau",
	"src/server/InventoryCommands.luau",
	"src/server/EquipmentOwner.luau",
	"src/server/EquipmentVisuals.luau",
	"src/server/EldoriaRegen.server.luau",
	"src/client/EldoriaSurvival.client.luau",
	"src/shared/Eldoria/SurvivalDefs.luau",
	"src/client/EldoriaSprint.client.luau",
	"src/client/UiKit.luau",
	"src/client/EldoriaCharacterSheet.luau",
	"src/shared/Eldoria/UiTheme.luau",
	"src/shared/Eldoria/ItemIcons.luau",
	"src/shared/Eldoria/UiLayout.luau",
	"src/shared/Eldoria/GameMode.luau",
	"src/shared/Eldoria/NavigationRules.luau",
	"src/shared/Eldoria/NavigationMath.luau",
	"src/shared/Eldoria/NavigationRealm.luau",
	"src/shared/Eldoria/NavRealmData.luau",
	"src/server/NavigationServer.server.luau",
	"src/server/NavigationPartyServer.server.luau",
	"src/server/NavigationSurveyServer.server.luau",
	"src/shared/Eldoria/NavigationParty.luau",
	"src/shared/Eldoria/PartyConfig.luau",
	"src/shared/Eldoria/HudRules.luau",
	"src/shared/Eldoria/PingOutbox.luau",
	"src/client/HudIcons.luau",
	"src/client/EldoriaHealth.client.luau",
	"src/client/NavigationShapes.luau",
	"src/client/EldoriaNavigation.client.luau",
	"src/client/NavigationCompass.luau",
	"src/client/NavigationMapView.luau",
	-- G4a (client worker block)
	"src/client/EldoriaInventoryGrid.luau",
	"src/client/EldoriaLootPanel.luau",
	"src/client/EldoriaEquipmentPanel.luau",
	"src/client/EldoriaAvatarPortrait.luau",
	"src/server/ProfileStore.luau",
	"src/shared/Eldoria/CreaturePose.luau",
	"src/client/EldoriaCreatureAnim.client.luau",
	"src/shared/Eldoria/EnemyAttackProfiles.luau",
	"src/shared/SurvivorCore/systems/AttackWindup.luau",
	"src/shared/SurvivorCore/systems/IncomingDamage.luau",
	"src/shared/SurvivorCore/systems/LoadGate.luau",
	"src/shared/SurvivorCore/systems/SpeedModifier.luau",
	"src/shared/Eldoria/MovementModifiers.luau",
	"src/shared/Eldoria/DodgeRules.luau",
	"src/shared/SurvivorCore/systems/DodgeProvider.luau",
	"tests/shared/DodgeRulesCases.luau",
	"src/shared/Eldoria/BlockRules.luau",
	"src/shared/SurvivorCore/systems/BlockProvider.luau",
	"src/client/EldoriaBlock.client.luau",
	"tests/shared/BlockRulesCases.luau",
	"src/client/EldoriaStance.client.luau",
	"src/shared/Eldoria/DodgeDash.luau",
	"tests/shared/DodgeDashCases.luau",
	"src/client/EldoriaDodge.client.luau",
	"src/shared/Eldoria/MovementPose.luau",
	"src/client/EldoriaMovementPose.client.luau",
	"tests/shared/MovementPoseCases.luau",
	"src/shared/Eldoria/DeathRagdoll.luau",
	"src/server/EldoriaDeathRagdoll.server.luau",
	"src/client/EldoriaDeathRagdoll.client.luau",
	"tests/shared/DeathRagdollCases.luau",
	"src/shared/Eldoria/CreatureCue.luau",
	"src/shared/Eldoria/CreatureMotion.luau",
	"src/server/ItemRules.luau",
	"src/server/ProductCatalog.luau",
	"src/shared/Eldoria/DefinitionRegistry.luau",
	"src/shared/Eldoria/WeatherDefs.luau",
	"src/shared/Eldoria/ZoneMoodDefs.luau",
	"src/shared/Eldoria/MoodBlend.luau",
	"src/server/WeatherService.luau",
	"src/client/WeatherApplier.luau",
	"src/client/EldoriaWeatherApplier.client.luau",
	"src/client/UnderwaterState.luau",
	"src/shared/Eldoria/FxDefs.luau",
	"src/shared/Eldoria/FxLogic.luau",
	"src/client/EldoriaFx.client.luau",
	"src/client/Fx/FxCommon.luau",
	"src/client/Fx/FireSmoke.luau",
	"src/client/Fx/FlowSheet.luau",
	"src/client/Fx/Underwater.luau",
	"tests/shared/FxCases.luau",
	"tools/studio/fx-anchor-place.luau",
	"tools/studio/fx-demo-scene.luau",
	"tools/studio/fx-measure.luau",
	"src/server/ExpeditionRun.luau",
	"src/server/ExpeditionPrototypeController.luau",
	"src/server/EldoriaExpeditionPrototype.server.luau",
	"src/client/EldoriaExpeditionHud.client.luau",
	"src/shared/Eldoria/ExpeditionLoot.luau",
	"tests/shared/ExpeditionPrototypeCases.luau",
	"src/shared/Eldoria/ExpeditionConfig.luau",
	"src/shared/Eldoria/BowConfig.luau",
	"tests/shared/BowConfigCases.luau",
	"tests/shared/BowDrawCases.luau",
	"src/shared/Eldoria/RangedWeapon.luau",
	"src/shared/Eldoria/RangedWeaponParts.luau",
	"src/shared/Eldoria/RangedPoseData.luau",
	"src/shared/Eldoria/RangedPose.luau",
	"tests/shared/RangedPoseCases.luau",
	"src/shared/Eldoria/BowAim.luau",
	"src/shared/Eldoria/BowIntent.luau",
	"src/client/EldoriaBow.client.luau",
	"tests/shared/BowIntentCases.luau",
	"tests/shared/BowClientCases.luau",
	"tests/shared/RangedWeaponPartsCases.luau",
	"src/shared/Eldoria/BowTestKit.luau",
	"src/server/EldoriaBowTestKit.server.luau",
	"tests/shared/BowTestKitCases.luau",
	"src/server/ExpeditionStash.luau",
	"src/server/RunController.luau",
	"src/server/ExpeditionWorld.luau",
	"src/client/EldoriaExpedition.client.luau",
	"tests/shared/ExpeditionStashCases.luau",
	"tests/shared/RunControllerCases.luau",
	"tests/shared/ExpeditionWiringCases.luau",
	"src/shared/Eldoria/PlaceConfig.luau",
	"src/server/RealmRules.luau",
	"src/server/RealmEntry.luau",
	"src/server/RealmWorld.luau",
	"src/server/GroundProbe.luau",
	"tests/shared/PlaceConfigCases.luau",
	"tests/shared/RealmRulesCases.luau",
	"tests/shared/RealmEntryCases.luau",
	"src/server/TransitRecord.luau",
	"src/server/Transit.luau",
	"src/server/TransitWorld.luau",
	"src/server/TravelRules.luau",
	"src/server/HubGates.luau",
	"src/server/RealmReturn.luau",
	"src/server/RealmRation.luau",
	"src/server/HealingService.luau",
	"src/shared/Eldoria/HealingUse.luau",
	"src/client/EldoriaHealing.client.luau",
	"tests/shared/HealingCases.luau",
	"src/server/RealmExit.luau",
	"src/client/EldoriaRealmExit.client.luau",
	"tests/shared/RealmExitCases.luau",
	"tests/shared/TransitCases.luau",
	"src/server/TelemetryEvents.luau",
	"src/server/Telemetry.luau",
	"src/server/PlayerLoadGate.luau",
	"tests/shared/PlayerLoadGateCases.luau",
	"tests/shared/CodeWeaponVisualCases.luau",
	"src/shared/Eldoria/TransactionCore.luau",
	"tests/shared/TransactionCoreCases.luau",
	"tests/shared/TransactionSpecFixtures.luau",
	"src/shared/Eldoria/TransactionReconciler.luau",
	"tests/shared/TransactionReconcilerCases.luau",
	"tests/shared/TransactionCoreHardeningCases.luau",
	"src/server/TransactionJournal.luau",
	"tests/shared/TransactionJournalCases.luau",
	"src/server/TelemetryAdapter.luau",
	"src/server/TelemetryRoot.luau",
	"src/server/EldoriaTelemetry.server.luau",
	"tests/shared/RobloxFakes.luau",
	"tests/shared/MovementBehaviourCases.luau",
	"tests/shared/PortBehaviourCases.luau",
	"tests/shared/PortMovementCases.luau",
	"tests/shared/HarvestBehaviourCases.luau",
	"src/server/TelemetryGameplay.luau",
	"src/server/TelemetryHub.luau",
	"src/server/TelemetryStudioLog.luau",
	"tests/shared/TelemetryGameplayCases.luau",
	"tests/engine/TelemetryEnumTests.luau",
	"src/shared/Eldoria/ChestPlacement.luau",
	"tests/shared/ChestPlacementCases.luau",
	"src/server/RealmPlan.luau",
	"src/server/RealmLayout.luau",
	"src/server/RealmEnemies.luau",
	"src/server/CampDirector.luau",
	"src/shared/Eldoria/ExpeditionNav.luau",
	"tests/shared/RealmPlanCases.luau",
	"tests/shared/RealmLayoutCases.luau",
	"tests/shared/CampDirectorCases.luau",
	"tests/shared/ExpeditionNavCases.luau",
}

local missing = {}
for _, path in ipairs(expected) do
	if not fs.isFile(path) then
		table.insert(missing, path)
	end
end

if #missing > 0 then
	for _, path in ipairs(missing) do
		stdio.ewrite("Missing expected source file: " .. path .. "\n")
	end
	process.exit(1)
end

-- Adopted SurvivorCore: MIT notice kept (init.luau header + LICENSES/), mapped only as described below.
for _, path in ipairs({ "LICENSES/SurvivorCore-MIT.txt", "THIRD-PARTY-NOTICES.md" }) do
	if not fs.isFile(path) then
		stdio.ewrite("Missing licence file: " .. path .. "\n")
		process.exit(1)
	end
end
local initHeader = string.sub(fs.readFile("src/shared/SurvivorCore/init.luau"), 1, 3000)
for _, needle in ipairs({
	"MIT License",
	"Copyright (c) 2026 Samuel Lison",
	"Permission is hereby granted, free of charge",
}) do
	if not string.find(initHeader, needle, 1, true) then
		stdio.ewrite("SurvivorCore init.luau header lacks the MIT notice: " .. needle .. "\n")
		process.exit(1)
	end
end
-- Layer 1 (flag off by default): only src/shared/SurvivorCore is mapped, as
-- ReplicatedStorage.SurvivorCore; client modules and ToolEquip are glob-ignored, no Templates.
local projectText = fs.readFile("default.project.json")
local project = serde.decode("json", projectText)
local mapped = project.tree.ReplicatedStorage.SurvivorCore
local ignores = project.globIgnorePaths or {}
local _, coreRefs = string.gsub(projectText, "src/shared/SurvivorCore", "")
local ignored = {}
for _, pattern in ipairs(ignores) do
	ignored[pattern] = string.sub(pattern, 1, 23) == "src/shared/SurvivorCore"
end
local mappingOk = mapped ~= nil
	and mapped["$path"] == "src/shared/SurvivorCore"
	and coreRefs == 1 + #ignores
	and ignored["src/shared/SurvivorCore/client/**"] == true
	and ignored["src/shared/SurvivorCore/systems/ToolEquip.luau"] == true
	and not string.find(projectText, "Templates", 1, true)
for _, isVendorSrc in pairs(ignored) do
	mappingOk = mappingOk and isVendorSrc
end
if not mappingOk then
	stdio.ewrite(
		"default.project.json may map only src/shared/SurvivorCore (client and ToolEquip ignored, no Templates)\n"
	)
	process.exit(1)
end

print(string.format("Source inventory OK (%d Luau files).", #expected))
