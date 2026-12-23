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
