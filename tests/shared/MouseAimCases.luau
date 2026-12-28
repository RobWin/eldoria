--!strict
-- Tests for src/shared/Eldoria/MouseAim.luau (pure cursor-lock decision and flat facing).
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "mouseaim locks the cursor with no panels, no alt and mouse input",
		run = function(m)
			assert(m.shouldLockCursor(true, false, m.anyVisible({})) == true, "no panels -> locked")
		end,
	},
	{
		name = "mouseaim releases the cursor while one panel is visible",
		run = function(m)
			assert(m.anyVisible({ false, true, false }) == true, "one visible")
			assert(m.shouldLockCursor(true, false, true) == false, "panel open -> free")
		end,
	},
	{
		name = "mouseaim locks again when all panels are hidden",
		run = function(m)
			assert(m.anyVisible({ false, false }) == false, "all hidden")
			assert(m.shouldLockCursor(true, false, false) == true, "hidden -> locked")
		end,
	},
	{
		name = "mouseaim releases for alt or non-mouse input",
		run = function(m)
			assert(m.shouldLockCursor(true, true, false) == false, "alt held")
			assert(m.shouldLockCursor(false, false, false) == false, "touch or gamepad")
		end,
	},
	{
		name = "mouseaim look sensitivity is lowered only while the cursor is locked",
		run = function(m)
			assert(m.lookSensitivity(true) == 0.5, "locked -> 0.5")
			assert(m.lookSensitivity(true) < 1, "locked is slower than default")
			assert(m.lookSensitivity(false) == 1, "released -> untouched default")
		end,
	},
	{
		name = "mouseaim flat facing passes horizontal components through",
		run = function(m)
			local x, z = m.flatFacing(0.6, -0.8)
			assert(x == 0.6 and z == -0.8, "unchanged")
			local ux, uz = m.flatFacing(0, 0.0011)
			assert(ux == 0 and uz == 0.0011, "just above the threshold")
		end,
	},
	{
		name = "mouseaim flat facing rejects zero and near-vertical look vectors",
		run = function(m)
			local x, z = m.flatFacing(0, 0)
			assert(x == nil and z == nil, "zero")
			local vx, vz = m.flatFacing(0.0005, 0.0005)
			assert(vx == nil and vz == nil, "looking straight up or down")
		end,
	},
	{
		name = "mouseaim flat facing rejects NaN and infinite input",
		run = function(m)
			local nan = 0 / 0
			local inf = math.huge
			local a = m.flatFacing(nan, 1)
			assert(a == nil, "NaN x")
			local b = m.flatFacing(1, nan)
			assert(b == nil, "NaN z")
			local c = m.flatFacing(inf, 0)
			assert(c == nil, "inf x")
			local d = m.flatFacing(0, -inf)
			assert(d == nil, "-inf z")
		end,
	},
	{
		name = "mouseaim mode: PreferredInput names, and a device without a mouse is touch",
		run = function(m)
			assert(m.mode("KeyboardAndMouse", true) == "mouse", "mouse")
			assert(m.mode("KeyboardAndMouse", false) == "touch", "keyboard without a mouse")
			assert(m.mode("Touch", true) == "touch", "touch")
			assert(m.mode("Gamepad", true) == "gamepad", "gamepad")
			assert(m.mode("MicroGamepad", false) == "gamepad", "small gamepad")
		end,
	},
	{
		name = "mouseaim aim: a mouse needs the locked cursor, gamepad and touch only no open panel",
		run = function(m)
			assert(m.aimReady("mouse", false, false), "locked")
			assert(not m.aimReady("mouse", true, false), "Alt")
			assert(not m.aimReady("mouse", false, true), "panel")
			for _, mode in { "gamepad", "touch" } do
				assert(m.aimReady(mode, false, false), mode)
				assert(m.aimReady(mode, true, false), mode .. ": Alt means nothing")
				assert(not m.aimReady(mode, false, true), mode .. ": panel")
			end
		end,
	},
}

return cases
