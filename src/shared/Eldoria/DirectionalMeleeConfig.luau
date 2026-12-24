--!strict
-- DirectionalMeleeConfig: the single switch of the Studio-only directional melee PROTOTYPE (4-direction one-handed
-- sword). Pure: no requires, no services. Default OFF; the legacy melee stays untouched while it is off.
-- The server reads a ServerStorage attribute and passes it as `override`; this module never reads one itself.

local DirectionalMeleeConfig = {}

-- True only inside Studio AND with an explicit override == true. Anything else (nil, 1, "true", false) is off.
function DirectionalMeleeConfig.isEnabled(isStudio: any, override: any): boolean
	return isStudio == true and override == true
end

return DirectionalMeleeConfig
