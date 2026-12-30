--!strict
--[[
	BlockProvider — one slot that hands the shield block rules (Combat 3) and the "wears a shield"
	question to vendor Movement without a vendor -> Eldoria require (same pattern as DodgeProvider).
	Require-free (no Instances, no `game`, no `script`). The Port installs it BEFORE Movement.start().

	set(rules, cfg, hasShield)  rules: table with the functions in REQUIRED; cfg: table;
	                            hasShield(player) -> boolean, MUST NOT yield. set(nil) clears.
	                            Anything else raises.
	get() -> (rules?, cfg?)     nil when nothing is installed: Movement then refuses every block.
	hasShield(player) -> boolean  true only when the installed function answers exactly true;
	                            nothing installed or an error = false (fails closed).

	Directional melee prototype (docs/DIRECTIONAL-MELEE.md), a second, optional slot:
	setDirectional(rules, guard, attack?)  rules: DirectionalMeleeRules; guard(player) -> ("shield" | "sword", identity)
	                            or nil: what the player can block with now; attack(player) -> direction or nil: where the
	                            blow comes from that is on its way to him, for the POSE of the guard only. Neither may
	                            yield. setDirectional(nil) clears.
	directionalRules() -> rules?  nil = prototype off.
	guard(player) -> (kind?, key?)  what the player can block with; key names the exact worn piece. Prototype off:
	                            only hasShield counts, and every shield has the same key. An error or a malformed
	                            answer = nil (fails closed).
	attackDirection(player) -> direction?  what `attack` answered; nil without it, after an error or for a non-string.
]]

local BlockProvider = {}

local REQUIRED = {
	"newState",
	"isBroken",
	"takeAttempt",
	"raise",
	"lower",
	"isRaised",
	"protects",
	"inArc",
	"absorb",
}
local REQUIRED_DIRECTIONAL = { "newState", "raise", "lower", "protects", "mirror", "guardThrough" }

local currentRules: any = nil
local currentCfg: any = nil
local currentHasShield: ((any) -> any)? = nil
local currentDirectional: any = nil
local currentGuard: ((any) -> (any, any))? = nil
local currentAttack: ((any) -> any)? = nil

function BlockProvider.set(rules: any, cfg: any, hasShield: any)
	if rules == nil then
		currentRules, currentCfg, currentHasShield = nil, nil, nil
		return
	end
	if type(rules) ~= "table" or type(cfg) ~= "table" or type(hasShield) ~= "function" then
		error("BlockProvider.set expects (rules table, cfg table, hasShield function) or nil", 2)
	end
	for _, name in ipairs(REQUIRED) do
		if type(rules[name]) ~= "function" then
			error("BlockProvider.set: rules." .. name .. " must be a function", 2)
		end
	end
	currentRules, currentCfg, currentHasShield = rules, cfg, hasShield
end

function BlockProvider.get(): (any, any)
	return currentRules, currentCfg
end

function BlockProvider.hasShield(player: any): boolean
	if currentHasShield == nil then
		return false
	end
	local ok, answer = pcall(currentHasShield, player)
	return ok and answer == true
end

function BlockProvider.setDirectional(rules: any, guard: any, attack: any)
	if rules == nil then
		currentDirectional, currentGuard, currentAttack = nil, nil, nil
		return
	end
	if
		type(rules) ~= "table"
		or type(guard) ~= "function"
		or (attack ~= nil and type(attack) ~= "function")
	then
		error("BlockProvider.setDirectional expects (rules table, guard function, attack function?) or nil", 2)
	end
	for _, name in ipairs(REQUIRED_DIRECTIONAL) do
		if type(rules[name]) ~= "function" then
			error("BlockProvider.setDirectional: rules." .. name .. " must be a function", 2)
		end
	end
	currentDirectional, currentGuard, currentAttack = rules, guard, attack
end

function BlockProvider.directionalRules(): any
	return currentDirectional
end

function BlockProvider.attackDirection(player: any): string?
	if currentAttack == nil then
		return nil
	end
	local ok, direction = pcall(currentAttack, player)
	return if ok and type(direction) == "string" then direction else nil
end

function BlockProvider.guard(player: any): (string?, string?)
	if currentGuard == nil then
		if BlockProvider.hasShield(player) then
			return "shield", "shield"
		end
		return nil, nil
	end
	local ok, kind, identity = pcall(currentGuard, player)
	if ok and (kind == "shield" or kind == "sword") and type(identity) == "string" then
		return kind, kind .. ":" .. identity
	end
	return nil, nil
end

return BlockProvider
