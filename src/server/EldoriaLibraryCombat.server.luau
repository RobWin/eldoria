--[[
	Eldoria - switch of the library sword cuts (presentation only, docs/ANIMATION-PIPELINE.md). ServerStorage does not
	replicate, so its attribute EldoriaLibraryCombat (default off) is mirrored to a Workspace attribute of the same name for
	the clients. Only true counts; off removes the attribute.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local CombatClips = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("CombatClips"))
local SWITCH = CombatClips.SWITCH_ATTRIBUTE

local function mirror()
	Workspace:SetAttribute(SWITCH, if ServerStorage:GetAttribute(SWITCH) == true then true else nil)
end

ServerStorage:GetAttributeChangedSignal(SWITCH):Connect(mirror)
mirror()
