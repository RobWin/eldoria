--!strict
--[[
	Race hold of the one-handed swords of a player (WeaponGrips.raceOverride). Server side, look only: no rule reads it.

	A Tool keeps the grip it was built with in BASE_ATTRIBUTE, so every race change starts from it. TURN_ATTRIBUTE holds the
	extra pitch in degrees, only while the grip differs from the base one: the clients turn the wrist of the poses that were
	made for the base grip back by it. RaceId arrives after the Tools were made, and can change later.

	remember(tool, raceId)            keeps the current grip as the base one and applies the race
	apply(tool, raceId)               no-op for a Tool that was not remembered
	watch(character, tools)           applies the race now and on every change; ends with the character. tools() -> { Tool }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponGrips = require(ReplicatedStorage.Eldoria.WeaponGrips)

local RaceToolGrip = {}

RaceToolGrip.BASE_ATTRIBUTE = "EldoriaBaseGrip"
RaceToolGrip.TURN_ATTRIBUTE = "EldoriaGripTurn"
local RACE_ATTRIBUTE = "RaceId"

function RaceToolGrip.apply(tool: any, raceId: any)
	local base = tool:GetAttribute(RaceToolGrip.BASE_ATTRIBUTE)
	if base == nil then
		return
	end
	local look = WeaponGrips.raceOverride(raceId, tool:GetAttribute("_ItemId"))
	if look then
		local at = base.Position
		-- gripPosZ belongs to the authored mesh; a prototype sword is gripped where its own parts are.
		local posZ = if tool:GetAttribute("EldoriaVisualStatus") == "Prototype" then nil else look.gripPosZ
		tool.Grip = CFrame.new(at.X, at.Y, posZ or at.Z)
			* base.Rotation
			* CFrame.Angles(math.rad(look.turnDeg), 0, 0)
	else
		tool.Grip = base
	end
	tool:SetAttribute(RaceToolGrip.TURN_ATTRIBUTE, if look and look.turnDeg ~= 0 then look.turnDeg else nil)
end

function RaceToolGrip.remember(tool: any, raceId: any)
	tool:SetAttribute(RaceToolGrip.BASE_ATTRIBUTE, tool.Grip)
	RaceToolGrip.apply(tool, raceId)
end

function RaceToolGrip.watch(character: any, tools: () -> { any })
	local function applyAll()
		for _, tool in ipairs(tools()) do
			RaceToolGrip.apply(tool, character:GetAttribute(RACE_ATTRIBUTE))
		end
	end
	character:GetAttributeChangedSignal(RACE_ATTRIBUTE):Connect(applyAll)
	applyAll()
end

return RaceToolGrip
