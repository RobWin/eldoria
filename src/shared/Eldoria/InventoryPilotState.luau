--!strict
local State = {}

function State.selected(model: any, id: string?): any
	for _, stack in ipairs(model.stacks) do
		if stack.instanceId == id then
			return stack
		end
	end
	return nil
end

-- Protocol snapshots already contain effective width and height, including rotated stacks.
function State.stackRect(stack: any, footprintRect: any, cell: number, gap: number): any
	return footprintRect(stack.x, stack.y, stack.w, stack.h, cell, gap)
end

function State.characterLayout(width: number, height: number, wide: boolean, pad: number, gap: number)
	local columns = math.max(0, width - 2 * pad)
	if wide then
		local compare = 176
		local figure = math.max(246, math.floor(columns * 0.37))
		return columns - compare - figure - gap * 2, figure, compare, height, false
	elseif columns >= 310 then
		local figure = math.max(174, math.floor(columns * 0.58))
		return columns, figure, columns - figure - gap, height, false
	end
	local figureHeight = math.min(200, math.floor(height * 0.55))
	return columns, columns, columns, figureHeight, true
end

function State.target(model: any, allowed: { string }): (string?, any)
	for _, slot in ipairs(allowed) do
		for _, worn in ipairs(model.equipment) do
			if worn.slot == slot then
				return slot, worn
			end
		end
	end
	return allowed[1], nil
end

function State.ownership(reserved: boolean, role: string): string
	if reserved then
		return "reserved" -- The protocol flag restricts the stack. It is not an extraction receipt.
	elseif role == "realm" then
		return "carried"
	elseif role == "hub" then
		return "hub"
	end
	return "backpack"
end

-- Revalidate the displayed stable ID and explicit comparison slot against the current view.
function State.planEquip(
	model: any,
	id: string?,
	slot: string?,
	open: boolean,
	waiting: boolean,
	requiredRevision: number,
	view: any,
	defs: any,
	categories: any
): any
	if not open or waiting or model.rev < requiredRevision then
		return nil
	end
	local stack = State.selected(model, id)
	if not view.isEquippable(stack, defs) then
		return nil
	end
	local allowed = categories[defs[stack.itemId].equipSlot]
	if slot == nil or allowed == nil or slot ~= State.target(model, allowed) then
		return nil
	end
	return view.equipCmd(model, stack, slot)
end

return State
