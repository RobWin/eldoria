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

local currentRules: any = nil
local currentCfg: any = nil
local currentHasShield: ((any) -> any)? = nil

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

return BlockProvider
