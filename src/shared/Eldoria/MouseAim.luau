--!strict
-- Pure mouse-aim rules (plain values only; no Instances, no Vector3, no services).
-- Presentation only: the client decides cursor lock and character facing; the server stays authoritative.
-- Runtime UNVERIFIED in Studio.

local MouseAim = {}

local MIN_FLAT_LENGTH = 1e-3

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

-- The cursor stays locked to the screen centre unless a tagged panel is visible, Alt is held, or the
-- active input device is not a mouse (touch/gamepad keep the default controls).
function MouseAim.shouldLockCursor(
	mouseAimInput: boolean,
	altHeld: boolean,
	anyPanelVisible: boolean
): boolean
	return mouseAimInput and not altHeld and not anyPanelVisible
end

-- How the player controls the game, from the name of UserInputService.PreferredInput. A device without a mouse that
-- reports a keyboard counts as touch: there is no mouse to aim with.
function MouseAim.mode(preferredInput: string, mouseEnabled: boolean): string
	if string.find(preferredInput, "Gamepad", 1, true) then
		return "gamepad"
	elseif preferredInput == "KeyboardAndMouse" and mouseEnabled then
		return "mouse"
	end
	return "touch"
end

-- Whether a cast, throw or shot may aim at the screen centre: with a mouse only while the cursor is locked, with
-- gamepad and touch (no cursor) while no panel is open.
function MouseAim.aimReady(mode: string, altHeld: boolean, anyPanelVisible: boolean): boolean
	if mode == "mouse" then
		return MouseAim.shouldLockCursor(true, altHeld, anyPanelVisible)
	end
	return not anyPanelVisible
end

-- Look speed while the cursor is locked for mouse aim (issue #200). Roblox's own menu setting is a
-- separate layer and is never written; this only scales the mouse delta while we hold the lock.
MouseAim.LOCKED_LOOK_SENSITIVITY = 0.5

-- Mouse delta scale to use: the lowered value while locked, the untouched default (1) otherwise.
function MouseAim.lookSensitivity(locked: boolean): number
	if locked then
		return MouseAim.LOCKED_LOOK_SENSITIVITY
	end
	return 1
end

-- True if any entry of the list of panel visibility flags is true (an empty list means no panel is open).
function MouseAim.anyVisible(flags: { boolean }): boolean
	for _, flag in flags do
		if flag then
			return true
		end
	end
	return false
end

-- Flat (horizontal) facing direction from a camera look vector; returns nil when the look vector is
-- (almost) vertical, zero or not finite, in which case the character keeps its current facing.
function MouseAim.flatFacing(lookX: number, lookZ: number): (number?, number?)
	if not finite(lookX) or not finite(lookZ) then
		return nil, nil
	end
	if math.sqrt(lookX * lookX + lookZ * lookZ) < MIN_FLAT_LENGTH then
		return nil, nil
	end
	return lookX, lookZ
end

return MouseAim
