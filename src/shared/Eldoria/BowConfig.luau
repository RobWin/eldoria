--!strict
-- Studio-only switch of the bow path (docs/RANGED-ANIMATION.md sections 6 and 9, slice 3a) and of thrown spears
-- (section 13): one release gate for both. Pure, no services.
--
-- Read by the SERVER only (Port.startCombat and the Studio-only test kit). The module is replicated like
-- every shared module, but a
-- client must not treat it as authority: whether the bow works is decided by the server alone, and no
-- attribute or ReplicatedStorage value can turn it on.
--
-- TEST_ENABLED is a Studio test switch. It cannot open the bow in a published place: isEnabled is false
-- whenever RunService:IsStudio() is not true, and live servers never run in Studio. There is no
-- production switch on purpose.
local BowConfig = {
	TEST_ENABLED = true,
}

-- isStudio = RunService:IsStudio(). Strict boolean: anything but `true` keeps the bow closed.
function BowConfig.isEnabled(isStudio: boolean): boolean
	return isStudio == true and BowConfig.TEST_ENABLED == true
end

return table.freeze(BowConfig)
