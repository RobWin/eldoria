--[[
	Eldoria - switch of the library movement animations (presentation only, docs/ANIMATION-PIPELINE.md). ServerStorage does not
	replicate, so its attribute EldoriaLibraryMovement (default off) is mirrored to a Workspace attribute of the same name for
	the clients. Only true counts; off removes the attribute.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local MovementClips = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("MovementClips"))
local SWITCH = MovementClips.SWITCH_ATTRIBUTE

local function mirror()
	Workspace:SetAttribute(SWITCH, if ServerStorage:GetAttribute(SWITCH) == true then true else nil)
end

ServerStorage:GetAttributeChangedSignal(SWITCH):Connect(mirror)
mirror()
