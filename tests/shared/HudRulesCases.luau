--!strict
-- Tests for Eldoria.HudRules (pure) and the HUD layout health block. Subject: { rules, layout, read }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "hud rules: defaults, overrides and invalid values",
		run = function(s)
			local c, p = s.rules.resolve(nil)
			assert(c.staminaAutoHideSeconds == 2 and c.lowPercent == 25 and #p == 0, "defaults")
			c, p = s.rules.resolve({ staminaAutoHideSeconds = 5, lowPercent = 0 / 0, bogus = 1 })
			assert(c.staminaAutoHideSeconds == 5 and c.lowPercent == 25, "valid applied, bad falls back")
			assert(#p == 2, "two problems")
			assert(s.rules.resolve("x") ~= nil, "non-table is safe")
			c.lowPercent = 99
			assert(s.rules.DEFAULTS.lowPercent == 25, "defaults are not mutated")
		end,
	},
	{
		name = "hud rules: fraction and percent are clamped and reject bad input",
		run = function(s)
			local r = s.rules
			assert(
				r.fraction(50, 100) == 0.5 and r.fraction(150, 100) == 1 and r.fraction(-5, 100) == 0,
				"clamp"
			)
			assert(r.fraction(1, 0) == nil and r.fraction(1, -3) == nil, "max <= 0")
			assert(r.fraction(0 / 0, 100) == nil and r.fraction(1, math.huge) == nil, "non finite")
			assert(r.fraction("5", 100) == nil and r.fraction(nil, 100) == nil, "wrong types")
			assert(r.percent(0.255) == 26 and r.percent(2) == 100 and r.percent(-1) == 0, "percent")
			local cfg = r.resolve(nil)
			assert(r.isLow(25, cfg) and not r.isLow(26, cfg), "low threshold is inclusive")
		end,
	},
	{
		name = "hud rules: stamina is hidden when full after the delay, with a fake clock",
		run = function(s)
			local r = s.rules
			local cfg = r.resolve(nil)
			assert(r.staminaVisible(0.5, nil, 100, cfg), "not full: visible")
			assert(not r.staminaVisible(1, nil, 100, cfg), "full and never changed: hidden")
			assert(r.staminaVisible(1, 100, 101.5, cfg), "just refilled: still visible")
			assert(not r.staminaVisible(1, 100, 102, cfg), "hidden after 2 s")
			assert(not r.staminaVisible(1, 100, 99, cfg), "clock going backwards stays hidden")
			assert(r.staminaVisible(nil, nil, 0, cfg), "missing value stays visible")
			assert(r.staminaVisible(0.994, 0, 1000, cfg), "just below full is visible")
		end,
	},
	{
		name = "hud layout: health block sits directly above stamina, clear of every other block",
		run = function(s)
			local l = s.layout
			for _, survival in ipairs({ true, false }) do
				local hud = l.hud(1280, 6, false, survival)
				assert(
					hud.healthBottom == hud.staminaBottom + l.STAMINA_BAR_HEIGHT + l.HEALTH_GAP,
					"health offset"
				)
				assert(hud.airBottom >= hud.blocks.health.top, "the air bar does not cover the health bar")
				local h, st = hud.blocks.health, hud.blocks.stamina
				assert(h.bottom >= st.top, "health above stamina")
				assert(
					h.left == l.HUD_LEFT and h.right == l.HUD_LEFT + l.ICON_COL + l.NEEDS_BAR_WIDTH,
					"icon column included"
				)
				assert(st.right == h.right, "rows share one right edge")
			end
		end,
	},
	{
		name = "hud guards: health script disables the engine bar, rebinds on respawn; icons are drawn, not uploaded",
		run = function(s)
			local health = s.read("src/client/EldoriaHealth.client.luau")
			assert(
				string.find(health, "SetCoreGuiEnabled", 1, true)
					and string.find(health, "Enum.CoreGuiType.Health", 1, true),
				"engine health off"
			)
			assert(string.find(health, "CharacterAdded", 1, true), "respawn rebind")
			assert(string.find(health, "MaxHealth", 1, true), "max health tracked")
			assert(not string.find(health, "rbxassetid", 1, true), "no uploaded assets")
			local icons = s.read("src/client/HudIcons.luau")
			assert(not string.find(icons, "rbxassetid", 1, true), "icons are frame drawn")
		end,
	},
	{
		name = "ping outbox: latest wins across ping and clear, released after the interval (fake clock)",
		run = function(s)
			local o = s.outbox
			local box = o.new(2)
			assert(o.submit(box, { x = 1 }, 10).x == 1, "first message goes out at once")
			assert(o.submit(box, { x = 2 }, 10.5) == nil, "inside the interval: queued")
			assert(o.submit(box, { clear = true }, 11) == nil, "clear replaces the pending ping")
			assert(o.due(box, 11.5) == nil, "not due yet")
			assert(math.abs((o.delay(box, 11) :: number) - 1) < 1e-9, "delay until the interval ends")
			local m = o.due(box, 12)
			assert(m ~= nil and m.clear == true, "the clear is released, not the stale ping")
			assert(o.due(box, 13) == nil and o.delay(box, 13) == nil, "nothing left")
			assert(o.submit(box, { x = 3 }, 12.5) == nil, "released message restarts the interval")
			o.reset(box)
			assert(o.due(box, 100) == nil, "reset empties the queue")
			assert(o.submit(box, { x = 4 }, 0.5) ~= nil, "after reset the next message goes out")
			assert(o.submit(box, { x = 5 }, 0) ~= nil, "clock going backwards cannot block the queue")
		end,
	},
	{
		name = "navigation icons: unknown race or missing id falls back, valid ids pass, files exist",
		run = function(s)
			local i = s.icons
			assert(
				i.assetFor("Human") ~= nil and i.assetFor("Troll") == nil,
				"uploaded ids valid, unknown race falls back"
			)
			assert(i.assetFor(nil) == nil and i.assetFor(5) == nil, "bad race values fall back")
			local fake =
				{ Human = "rbxassetid://123", Elf = "http://evil/1", Orc = "", Dwarf = "rbxassetid://12x" }
			assert(i.assetFor("Human", fake) == "rbxassetid://123", "valid id")
			assert(
				i.assetFor("Elf", fake) == nil and i.assetFor("Orc", fake) == nil,
				"malformed or empty ids rejected"
			)
			assert(
				i.assetFor("Dwarf", fake) == nil and i.assetFor("Troll", fake) == nil,
				"bad id or unknown race"
			)
			for _, race in ipairs({ "human", "elf", "orc", "dwarf" }) do
				assert(#s.read("assets/ui/nav-icons/nav-" .. race .. ".png") > 1000, "icon file " .. race)
			end
		end,
	},
}

return cases
