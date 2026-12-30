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

-- The guide on the ground: three flat ">" chevrons (two bars each) ahead of the character, pointing at the target. All
-- numbers are our own starting values, not verified in Studio (docs/FIRST-SUCCESS-MISSION.md).
TutorialRules.CHEVRON_CENTRES = table.freeze({ 6, 9, 12 }) -- studs ahead of the root towards the target
TutorialRules.CHEVRON_LENGTH = 3 -- studs from the back ends of the bars to the tip, along the way
TutorialRules.CHEVRON_WIDTH = 2.2 -- studs across, between the two back ends
TutorialRules.BAR_THICKNESS = 0.4
TutorialRules.UNDERLAY_GROW = 0.3 -- the dark underlay is this much longer and thicker than its bar
TutorialRules.TIP_MARGIN = 1 -- a chevron whose tip plus this margin would pass the target is hidden
TutorialRules.EMPHASIS_SCALE = 1.25 -- chevrons are larger while the player seems stuck
TutorialRules.PULSE_SECONDS = 1.2
TutorialRules.STEADY_LEVEL = 0.6 -- brightness level without motion (reduced motion)
TutorialRules.GROUND_BELOW = 8 -- studs below the feet a ground hit may be
TutorialRules.GROUND_ABOVE = 3.5 -- studs above the feet a hit of the first ray may be (roofs and canopies are higher)
TutorialRules.GROUND_ABOVE_RETRY = 9 -- the same for the second ray from a higher origin (uphill slopes)

-- Studs of ground distance within which the pointer gives way to the attack / open hint; the same constants decide()
-- uses, so "follow" is shown exactly while the chevrons are (distance > range). nil for a target kind without a pointer.
function TutorialRules.hideRange(kind: any): number?
	if kind == "guard" then
		return TutorialRules.ATTACK_RANGE
	elseif kind == "chest" then
		return TutorialRules.CHEST_RANGE
	end
	return nil
end

-- Is chevron `index` shown for a target at ground distance `distance`? Not within `hideRange`, and not when its tip plus
-- TIP_MARGIN would pass the target. `scale` is 1, or EMPHASIS_SCALE. A zero, infinite or NaN distance shows nothing.
function TutorialRules.chevronShown(
	index: number,
	distance: number,
	hideRange: number,
	scale: number
): boolean
	local centre = TutorialRules.CHEVRON_CENTRES[index]
	if
		centre == nil
		or distance ~= distance
		or distance == math.huge
		or distance < 1e-6
		or distance <= hideRange
	then
		return false
	end
	return centre + TutorialRules.CHEVRON_LENGTH * scale / 2 + TutorialRules.TIP_MARGIN <= distance
end

-- Centre of chevron `index` as ground offset from the root part, on the line to the target at offset (dx, dz).
function TutorialRules.chevronCentre(dx: number, dz: number, index: number): (number, number)
	local length = math.sqrt(dx * dx + dz * dz)
	local centre = TutorialRules.CHEVRON_CENTRES[index]
	if centre == nil or length ~= length or length == math.huge or length < 1e-6 then
		return 0, 0
	end
	return dx / length * centre, dz / length * centre
end

-- Length of one bar of a chevron (the two bars meet at the tip).
function TutorialRules.barLength(scale: number): number
	local half = TutorialRules.CHEVRON_WIDTH * scale / 2
	return math.sqrt((TutorialRules.CHEVRON_LENGTH * scale) ^ 2 + half * half)
end

-- One bar of a chevron for the target at ground offset (dx, dz). `side` is 1 or -1 (the two bars). Returns the ground
-- offset of the bar's centre from the chevron centre and the horizontal unit vector (ax, az) along the bar that points
-- from its back end to the tip, i.e. towards the target. Tip and back end are +-barLength / 2 along that vector.
function TutorialRules.chevronBar(
	dx: number,
	dz: number,
	side: number,
	scale: number
): (number, number, number, number)
	local length = math.sqrt(dx * dx + dz * dz)
	if length ~= length or length == math.huge or length < 1e-6 then
		return 0, 0, 0, 0
	end
	local fx, fz = dx / length, dz / length -- forward, along the way
	local lx, lz = -fz, fx -- lateral, across the way
	local long, half = TutorialRules.CHEVRON_LENGTH * scale, TutorialRules.CHEVRON_WIDTH * scale / 2
	-- Tip at (long / 2, 0), back end at (-long / 2, side * half), both in (forward, lateral): centre and direction.
	local across = side * half / 2
	local axisForward, axisLateral = long, -side * half
	local size = math.sqrt(axisForward * axisForward + axisLateral * axisLateral)
	axisForward, axisLateral = axisForward / size, axisLateral / size
	return lx * across, lz * across, fx * axisForward + lx * axisLateral, fz * axisForward + lz * axisLateral
end

-- Brightness 0..1 of chevron `index` at `clock` seconds: a bright wave that runs outward (nearest chevron first).
function TutorialRules.pulse(clock: number, index: number): number
	local phase = (clock / TutorialRules.PULSE_SECONDS - (index - 1) / #TutorialRules.CHEVRON_CENTRES) % 1
	return (1 - phase) ^ 2
end

-- A ground hit counts only within a height window around the feet, so a roof or a canopy above is never taken.
function TutorialRules.groundAccepted(hitY: number, feetY: number, above: number): boolean
	return hitY == hitY and hitY >= feetY - TutorialRules.GROUND_BELOW and hitY <= feetY + above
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
