--!strict
-- Studio-only switch of the spell cast preview (docs/CASTING-ANIMATION.md, "Cast preview"). Pure, no services.
-- Separate from the bow switch on purpose: the bow and the preview can be switched off independently.
--
-- Read by the SERVER only (EldoriaSpellCast.server.luau): without the switch the remote folder does not exist and the
-- client script stays inert. isEnabled is false whenever RunService:IsStudio() is not true, so TEST_ENABLED cannot open
-- the preview in a published place. There is no production switch on purpose: real spells need the ability model
-- (ADR-0009, FR-022, BB-034).
local SpellCastConfig = {
	TEST_ENABLED = true,
}

-- isStudio = RunService:IsStudio(). Strict boolean: anything but `true` keeps the preview closed.
function SpellCastConfig.isEnabled(isStudio: any): boolean
	return isStudio == true and SpellCastConfig.TEST_ENABLED == true
end

return table.freeze(SpellCastConfig)
