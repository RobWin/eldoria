--!strict
--[[
	KnockbackRules - how far a player's hit pushes an enemy (docs/ENEMY-AI.md, Knockback). Pure data and one function, on
	the server only. ALL NUMBERS ARE PLACEHOLDERS until playtests. Players are never pushed. EnemyBrain.push decides
	whether an enemy may be pushed now and where to; the character of an enemy (EnemyPersonalities.knock) scales the way.
]]

local KnockbackRules = {}

KnockbackRules.ENABLED = true -- false: no hit pushes anybody

-- Studs by the weaponType of ItemData, for a melee hit. What is not listed does not push.
KnockbackRules.MELEE = {
	dagger = 1.5,
	sword = 2,
	spear = 2,
	axe = 2.5,
	hammer = 4,
} :: { [string]: number }
KnockbackRules.THROWN = { spear = 3 } :: { [string]: number }

KnockbackRules.MAX_STUDS = 4
KnockbackRules.MIN_STUDS = 1 -- a shorter push is left out: nobody would see it, but the enemy would lose time
KnockbackRules.SPEED = 20 -- studs per second
KnockbackRules.SHOVE_SECONDS = 0.3 -- the enemy does nothing else for this long, however short the push
KnockbackRules.IMMUNE_SECONDS = 1 -- from an accepted push to the next one; the quickest weapons hit every 0.45 s
KnockbackRules.MARGIN = 2 -- studs behind the target that must be free too: half a body, and no stop at a ledge

-- source: "melee", "throw" or "bow", as in the hook combat:hit. 0 = this hit does not push.
function KnockbackRules.studs(weaponType: any, source: any): number
	if not KnockbackRules.ENABLED or type(weaponType) ~= "string" then
		return 0
	end
	local studs = if source == "melee"
		then KnockbackRules.MELEE[weaponType]
		elseif source == "throw" then KnockbackRules.THROWN[weaponType]
		else nil
	return math.min(studs or 0, KnockbackRules.MAX_STUDS)
end

return KnockbackRules
