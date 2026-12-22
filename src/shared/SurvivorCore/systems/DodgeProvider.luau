--!strict
--[[
	DodgeProvider — one slot that hands the dodge rules (Movement 2b) to vendor Movement without a
	vendor -> Eldoria require. Require-free (no Instances, no `game`, no `script`), so vendor Movement
	requires it and the Lune tests load it directly. The Port installs Eldoria DodgeRules plus its
	validated config BEFORE Movement.start().

	set(rules, cfg)   rules must be a table with the functions in REQUIRED; cfg must be a table.
	                  set(nil) clears. Anything else raises.
	get() -> (rules?, cfg?)
	                  nil when nothing is installed: vendor Movement then REFUSES every dodge (fails
	                  closed: no Energy spent, no i-frames).
]]

local DodgeProvider = {}

local REQUIRED = { "newState", "canDodge", "start", "isInvulnerable", "busySeconds", "isBusy", "mayRegen" }

local currentRules: any = nil
local currentCfg: any = nil

function DodgeProvider.set(rules: any, cfg: any)
	if rules == nil then
		currentRules = nil
		currentCfg = nil
		return
	end
	if type(rules) ~= "table" or type(cfg) ~= "table" then
		error("DodgeProvider.set expects (rules table, cfg table) or nil", 2)
	end
	for _, name in ipairs(REQUIRED) do
		if type(rules[name]) ~= "function" then
			error("DodgeProvider.set: rules." .. name .. " must be a function", 2)
		end
	end
	currentRules = rules
	currentCfg = cfg
end

function DodgeProvider.get(): (any, any)
	return currentRules, currentCfg
end

return DodgeProvider
