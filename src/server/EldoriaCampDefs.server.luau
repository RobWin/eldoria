--[[
	Eldoria – Camp definitions start-up check (issue #130, BB-075)
	Validates the shipped camp definitions once at server start. Nothing consumes the result yet: the set is
	neither stored nor handed on, and no gameplay changes. Problems are only warned about.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local CampDefs = require(script.Parent:WaitForChild("CampDefs"))

local set, problems = CampDefs.build(DefinitionRegistry, ItemData.Get)
for _, line in ipairs(CampDefs.describeProblems(problems)) do
	warn(line)
end
if set == nil or #problems > 0 then
	warn("[Eldoria] camp definitions: invalid, see the problems above")
else
	print(
		string.format(
			"[Eldoria] camp definitions: ok (%d stash tiers, %d upgrades, %d furniture, %d land plots)",
			#set.stashTiers,
			#set.upgrades,
			#set.furniture,
			#set.landPlots
		)
	)
end
