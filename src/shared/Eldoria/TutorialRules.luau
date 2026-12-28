--!strict
--[[
	Pure rules of the mini tutorial in the starter mission (issue #443): which hint is shown, what is pointed at, where the
	edge arrow sits, how a key is named. No services, no Instances, no clock; the client passes everything in and only
	presents the answer. The hint keys are Loc keys; device variants end in _mouse, _touch or _gamepad.
]]

local TutorialRules = {}

TutorialRules.ATTACK_RANGE = 16 -- studs to the guard from which the attack hint shows
TutorialRules.CHEST_RANGE = 10 -- the chest prompt answers within 8
TutorialRules.EXIT_RANGE = 12 -- the extraction prompt answers within 10
TutorialRules.HEAL_BELOW = 0.5 -- fraction of the health
TutorialRules.STUCK_SECONDS = 20 -- in one mission step, then the hint is emphasised
TutorialRules.INVENTORY_SECONDS = 30 -- the inventory hint gives way after that, opened or not
TutorialRules.CHEST_MATCH_RADIUS = 6 -- studs between a chest model and the target of the server

export type Input = {
	enabled: any, -- the player attribute; only true counts
	step: any, -- EldoriaMissionStep
	moved: boolean, -- the character has walked since the mission began
	distance: number?, -- studs to the target (guard, chest) or the extraction point; nil = unknown
	healthFraction: number?,
	canHeal: boolean, -- a healing item is held, off cooldown and not in use
	inventoryOpened: boolean, -- since the cap was found
	extracting: boolean, -- the extraction countdown runs
	seconds: number, -- in this mission step
}
export type Advice = { hint: string?, target: string?, emphasised: boolean }

local NOTHING: Advice = table.freeze({ hint = nil, target = nil, emphasised = false })

local function near(distance: number?, range: number): boolean
	return distance ~= nil and distance <= range
end

function TutorialRules.decide(input: Input): Advice
	if input.enabled ~= true then
		return NOTHING
	end
	local step = input.step
	local hint: string? = nil
	local target: string? = nil
	if step == "guard" or step == "chest" then
		target = step
		local health = input.healthFraction
		if input.canHeal and health ~= nil and health > 0 and health < TutorialRules.HEAL_BELOW then
			hint = "heal"
		elseif step == "guard" and near(input.distance, TutorialRules.ATTACK_RANGE) then
			hint = "attack"
		elseif step == "chest" and near(input.distance, TutorialRules.CHEST_RANGE) then
			hint = "open"
		else
			hint = if input.moved then "follow" else "move"
		end
	elseif step == "exit" or step == "exit_far" then
		if input.extracting then
			hint = "stay"
		elseif near(input.distance, TutorialRules.EXIT_RANGE) then
			hint = "extract"
		elseif not input.inventoryOpened and input.seconds < TutorialRules.INVENTORY_SECONDS then
			hint = "inventory"
		else
			hint = if step == "exit" then "bridge" else "exit_far"
		end
	else
		return NOTHING
	end
	return { hint = hint, target = target, emphasised = input.seconds >= TutorialRules.STUCK_SECONDS }
end

TutorialRules.ARROW_AHEAD = 3.5 -- studs from the character to the small ground arrow

-- Studs of ground distance within which the pointer gives way to the attack / open hint; the same constants decide()
-- uses, so "follow" is shown exactly while the arrow is (distance > range). nil for a target kind without a pointer.
function TutorialRules.hideRange(kind: any): number?
	if kind == "guard" then
		return TutorialRules.ATTACK_RANGE
	elseif kind == "chest" then
		return TutorialRules.CHEST_RANGE
	end
	return nil
end

-- The small ground arrow for a target at the ground offset (dx, dz): shown only beyond `hideRange`, and then placed
-- ARROW_AHEAD studs from the character towards the target. A zero, infinite or NaN offset shows nothing. No table.
function TutorialRules.arrowOffset(dx: number, dz: number, hideRange: number): (boolean, number, number)
	local length = math.sqrt(dx * dx + dz * dz)
	if length ~= length or length == math.huge or length < 1e-6 or length <= hideRange then
		return false, 0, 0
	end
	local scale = TutorialRules.ARROW_AHEAD / length
	return true, dx * scale, dz * scale
end

-- Hints that name a control differ per device; the others are one text.
local PER_DEVICE = table.freeze({
	move = true,
	attack = true,
	heal = true,
	open = true,
	inventory = true,
	extract = true,
})
local DEVICES = table.freeze({ mouse = true, touch = true, gamepad = true })
TutorialRules.HINTS = table.freeze({
	"move",
	"follow",
	"attack",
	"heal",
	"open",
	"inventory",
	"bridge",
	"exit_far",
	"extract",
	"stay",
})

-- The Loc key of a hint; an unknown device counts as mouse and keyboard.
function TutorialRules.locKey(hint: string, device: any): string
	local key = "mission.tutorial." .. hint
	if (PER_DEVICE :: any)[hint] then
		return key .. "_" .. (if (DEVICES :: any)[device] then device else "mouse")
	end
	return key
end

local GAMEPAD_NAMES = table.freeze({
	DPadUp = "D-Pad ↑",
	DPadDown = "D-Pad ↓",
	DPadLeft = "D-Pad ←",
	DPadRight = "D-Pad →",
	ButtonSelect = "View/Select",
})

-- What a player calls the key. `shown` is UserInputService:GetStringForKeyCode (the letter of the own keyboard layout, or
-- "ButtonX" / "ButtonSquare" for the connected pad), `name` the KeyCode name for when it is empty.
function TutorialRules.keyLabel(shown: any, name: string): string
	local text = if type(shown) == "string" and string.find(shown, "%S") then shown else name
	local known = (GAMEPAD_NAMES :: any)[text]
	if known then
		return known
	end
	return (string.gsub(text, "^Button", ""))
end

export type Candidate = { x: number, y: number, z: number, sample: boolean, visible: boolean }

-- The index of the chest to highlight, or nil: only visible candidates within CHEST_MATCH_RADIUS of the server's target;
-- the static sample chest before the built one (on the sample path both stand there and the built one is invisible).
function TutorialRules.pickChest(candidates: { Candidate }, x: number, y: number, z: number): number?
	local best: number? = nil
	local bestDistance, bestSample = math.huge, false
	for index, candidate in ipairs(candidates) do
		local dx, dy, dz = candidate.x - x, candidate.y - y, candidate.z - z
		local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
		if candidate.visible and distance <= TutorialRules.CHEST_MATCH_RADIUS then
			local better = if candidate.sample ~= bestSample
				then candidate.sample
				else distance < bestDistance
			if best == nil or better then
				best, bestDistance, bestSample = index, distance, candidate.sample
			end
		end
	end
	return best
end

-- Where the edge arrow sits for a target at the ground offset (dx, dz) from the character and a camera looking along
-- (lookX, lookZ): ahead = top, right = right edge, behind = bottom, like the glyph of ExpeditionNav.arrow. The box is
-- centred between `top` and `bottom` margins and `side` margins; a tiny view shrinks it to its centre. Two numbers, no table.
function TutorialRules.edgePoint(
	dx: number,
	dz: number,
	lookX: number,
	lookZ: number,
	width: number,
	height: number,
	side: number,
	top: number,
	bottom: number
): (number, number)
	local halfW = math.max(0, width / 2 - side)
	local halfH = math.max(0, (height - top - bottom) / 2)
	local centreX = width / 2
	local centreY = if halfH > 0 then top + halfH else height / 2
	local ahead = dx * lookX + dz * lookZ
	local right = dz * lookX - dx * lookZ
	local length = math.sqrt(ahead * ahead + right * right)
	if length < 1e-6 or length ~= length then
		return centreX, centreY - halfH
	end
	local ux, uy = right / length, -ahead / length
	-- The scale at which the direction leaves the box.
	local scale = math.min(
		if math.abs(ux) > 1e-6 then halfW / math.abs(ux) else math.huge,
		if math.abs(uy) > 1e-6 then halfH / math.abs(uy) else math.huge
	)
	return centreX + ux * scale, centreY + uy * scale
end

return TutorialRules
