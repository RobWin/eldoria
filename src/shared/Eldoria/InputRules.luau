--!strict
-- Pure decisions of the client input layer (EldoriaInput): when an input context is on, which open panel Back closes
-- and which button of a panel is selected first. Plain values only; no Instances, no services.

local InputRules = {}

export type State = {
	typing: boolean, -- a text box has the focus
	robloxMenu: boolean, -- the Roblox menu is open
	cursorPanel: boolean, -- a panel tagged EldoriaCursorPanel is visible
	registeredPanel: boolean, -- a panel that Back can close is open
	itemsPanel: boolean, -- an inventory, equipment or loot window is open
	selection: boolean, -- gamepad selection is on a button (GuiService.SelectedObject)
}

-- Whether actions of `context` (names of InputMap) may start now.
function InputRules.allowed(inputMap: any, context: string, state: State): boolean
	if state.typing or state.robloxMenu then
		return false
	elseif context == inputMap.GAMEPLAY then
		return not (state.cursorPanel or state.registeredPanel or state.selection)
	elseif context == inputMap.BACK then
		return state.registeredPanel
	elseif context == inputMap.ITEMS then
		return state.itemsPanel
	end
	return true
end

-- The D-pad moves the gamepad selection while there is one, so it is not a menu shortcut then.
function InputRules.isDPad(key: string?): boolean
	return key ~= nil and string.sub(key, 1, 4) == "DPad"
end

-- Open panels, oldest first.
function InputRules.open(stack: { any }, panel: any)
	InputRules.close(stack, panel)
	table.insert(stack, panel)
end

function InputRules.close(stack: { any }, panel: any)
	local at = table.find(stack, panel)
	if at then
		table.remove(stack, at)
	end
end

function InputRules.top(stack: { any }): any
	return stack[#stack]
end

-- The place `step` (1 or -1) after `current` in a ring of `count`; without a current one the first or the last.
function InputRules.cycle(count: number, current: number?, step: number): number?
	if count < 1 then
		return nil
	elseif not current then
		return if step > 0 then 1 else count
	end
	return (current - 1 + step) % count + 1
end

-- Index of the first position in reading order (top to bottom, then left to right), nil for an empty list.
function InputRules.first(positions: { { x: number, y: number } }): number?
	local best: number? = nil
	for index, position in positions do
		local current = best and positions[best]
		if not current or position.y < current.y or (position.y == current.y and position.x < current.x) then
			best = index
		end
	end
	return best
end

return InputRules
