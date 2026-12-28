--!strict
-- The key map of the game (docs/CONTROLS.md): one entry per action with its input context, keyboard key and gamepad
-- button (Enum.KeyCode names). Pure data; EldoriaInput (client) creates the Input Action System instances from it.
-- Not here: mouse buttons, movement, the camera and the keys of prompts and windows that own their input.

-- touch = true: the action exists only for an on-screen button (EldoriaInput.bindButton) and has no key.
export type Action = { name: string, context: string, keyboard: string?, gamepad: string?, touch: boolean? }

local InputMap = {}

InputMap.GAMEPLAY = "EldoriaGameplay"
InputMap.MENUS = "EldoriaMenus"
InputMap.BACK = "EldoriaBack"
InputMap.ITEMS = "EldoriaItems" -- only while an inventory, equipment or loot window is open
-- Owned by EldoriaNavigation (rebindable key, also Tab). Listed so that no other action takes the key and so that
-- EldoriaInput.trigger("map") works; EldoriaInput creates no instance for it.
InputMap.MAP = "EldoriaNavigationContext"

-- Pairs of contexts that are never enabled at the same time: a registered panel turns Back on and Gameplay off, and an
-- items panel is a registered panel.
InputMap.EXCLUSIVE = { { InputMap.GAMEPLAY, InputMap.BACK }, { InputMap.GAMEPLAY, InputMap.ITEMS } }

-- ButtonA jumps, ButtonX is the special attack and nothing else in Gameplay, ButtonY belongs to prompts (EldoriaInput puts them on it),
-- ButtonStart and ButtonSelect to Roblox.
InputMap.NEVER_BOUND = { "ButtonA", "ButtonX", "ButtonY", "ButtonStart", "ButtonSelect" }
-- The exception: EldoriaInput switches the prompts off while an items panel is open with a gamepad.
InputMap.ITEMS_MAY_BIND = { "ButtonX", "ButtonY" }
-- The other one: this Gameplay action shares ButtonY with the prompts; EldoriaInput gives each press to one of them.
InputMap.USE_ACTION = "useOrInventory"
-- And this Gameplay action, the special attack, is the only one there on ButtonX. EldoriaItems keeps its own ButtonX: the
-- two contexts are never on together.
InputMap.COMBO_ACTION = "combo"

local G, M, I = InputMap.GAMEPLAY, InputMap.MENUS, InputMap.ITEMS
InputMap.ACTIONS = {
	-- Mouse and gamepad attack through Tool.Activated of the engine.
	{ name = "attack", context = G, touch = true },
	{ name = "block", context = G, gamepad = "ButtonL2" }, -- the right mouse button stays in EldoriaBlock
	{ name = "sprint", context = G, keyboard = "LeftShift", gamepad = "ButtonL3" },
	{ name = "stance", context = G, keyboard = "LeftControl", gamepad = "ButtonR3" },
	{ name = "dodge", context = G, keyboard = "V", gamepad = "ButtonB" },
	{ name = "throwSpear", context = G, keyboard = "X" },
	{ name = "castSpell", context = G, keyboard = "Q" },
	{ name = "special", context = G, gamepad = "DPadUp" }, -- cast with a staff, throw with a spear
	-- Sword combo of the directional melee prototype; does nothing while the server has no ComboIntent remote.
	{ name = InputMap.COMBO_ACTION, context = G, keyboard = "Z", gamepad = "ButtonX" },
	{ name = "nextSpell", context = G, keyboard = "T", gamepad = "DPadRight" },
	{ name = "bowDraw", context = G, gamepad = "ButtonR2" }, -- the left mouse button stays in EldoriaBow
	{ name = "hotbar1", context = G, keyboard = "One" },
	{ name = "hotbar2", context = G, keyboard = "Two" },
	{ name = "hotbar3", context = G, keyboard = "Three" },
	{ name = "hotbar4", context = G, keyboard = "Four" },
	{ name = "hotbar5", context = G, keyboard = "Five" },
	{ name = "hotbar6", context = G, keyboard = "Six" },
	{ name = "hotbar7", context = G, keyboard = "Seven" },
	{ name = "hotbar8", context = G, keyboard = "Eight" },
	{ name = "hotbar9", context = G, keyboard = "Nine" },
	{ name = "hotbarPrevious", context = G, keyboard = "R", gamepad = "ButtonL1" },
	{ name = "hotbarNext", context = G, keyboard = "F", gamepad = "ButtonR1" },
	{ name = "inventory", context = M, keyboard = "B", gamepad = "DPadDown" },
	{ name = "crafting", context = M, keyboard = "C" },
	{ name = "quickHeal", context = M, keyboard = "G", gamepad = "DPadLeft" },
	{ name = "quests", context = M, keyboard = "L" },
	{ name = "character", context = M, keyboard = "K" },
	{ name = "achievements", context = M, keyboard = "J" },
	{ name = "realmExit", context = M, keyboard = "H" },
	-- Mission tutorial switch (EldoriaFirstSuccess). No gamepad key is free: there the card button does it (Select).
	{ name = "tutorial", context = M, keyboard = "Y" },
	-- Triangle without a shown prompt: the inventory.
	{ name = InputMap.USE_ACTION, context = G, gamepad = "ButtonY" },
	{ name = "back", context = InputMap.BACK, gamepad = "ButtonB" },
	{ name = "itemsUse", context = I, gamepad = "ButtonX" }, -- use or equip; in the loot window take one
	{ name = "itemsRotate", context = I, gamepad = "ButtonY" }, -- in the loot window take all
	{ name = "itemsPrevious", context = I, gamepad = "ButtonL1" },
	{ name = "itemsNext", context = I, gamepad = "ButtonR1" },
	{ name = "map", context = InputMap.MAP, keyboard = "M" },
} :: { Action }

function InputMap.get(name: string): Action?
	for _, action in InputMap.ACTIONS do
		if action.name == name then
			return action
		end
	end
	return nil
end

local function together(a: string, b: string): boolean
	for _, pair in InputMap.EXCLUSIVE do
		if (pair[1] == a and pair[2] == b) or (pair[1] == b and pair[2] == a) then
			return false
		end
	end
	return true
end

-- Everything wrong with a key map, as readable lines; empty = fine.
function InputMap.problems(actions: { Action }): { string }
	local problems = {}
	for index, action in actions do
		local hasKey = action.keyboard ~= nil or action.gamepad ~= nil
		if not hasKey and not action.touch then
			table.insert(problems, action.name .. " has no key")
		elseif hasKey and action.touch then
			table.insert(problems, action.name .. " is touch-only and has a key")
		end
		for _, key in { action.keyboard or "", action.gamepad or "" } do
			local excepted = (action.context == InputMap.ITEMS and table.find(InputMap.ITEMS_MAY_BIND, key))
				or (action.name == InputMap.USE_ACTION and action.context == InputMap.GAMEPLAY and key == "ButtonY")
				or (
					action.name == InputMap.COMBO_ACTION
					and action.context == InputMap.GAMEPLAY
					and key == "ButtonX"
				)
			if table.find(InputMap.NEVER_BOUND, key) and not excepted then
				table.insert(problems, action.name .. " uses " .. key)
			end
		end
		for other = 1, index - 1 do
			local earlier = actions[other]
			if earlier.name == action.name then
				table.insert(problems, action.name .. " is listed twice")
			end
			if together(earlier.context, action.context) then
				for _, device in { "keyboard", "gamepad" } do
					local key = (action :: any)[device]
					if key ~= nil and key == (earlier :: any)[device] then
						table.insert(problems, earlier.name .. " and " .. action.name .. " share " .. key)
					end
				end
			end
		end
	end
	return problems
end

return InputMap
