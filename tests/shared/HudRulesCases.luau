--!strict
-- Tests for Eldoria.HudRules (pure) and the HUD layout health block. Subject: { rules, layout, read }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "hud rules: defaults, overrides and invalid values",
		run = function(s)
			local c, p = s.rules.resolve(nil)
			assert(c.lowPercent == 25 and #p == 0, "defaults")
			c, p = s.rules.resolve({ lowPercent = 0 / 0, bogus = 1 })
			assert(c.lowPercent == 25, "bad falls back")
			assert(#p == 2, "two problems")
			assert(s.rules.resolve({ lowPercent = 40 }).lowPercent == 40, "valid applied")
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
		name = "hud layout: health sits directly above stamina in one centred vitals block",
		run = function(s)
			local l = s.layout
			for _, survival in ipairs({ true, false }) do
				for _, touch in ipairs({ false, true }) do
					local b = l.bottomStack(1280, 720, touch, survival).blocks
					assert(b.health.bottom >= b.stamina.top, "health above stamina")
					for _, height in ipairs({ 720, 400, 320 }) do
						local stack = l.bottomStack(1280, height, touch, survival)
						local air, healing = stack.transients.air, stack.transients.healing
						assert(
							air.bottom >= stack.blocks.health.top,
							"the air bar does not cover the health bar"
						)
						local spell = stack.transients.spell
						if spell.bottom == air.bottom then
							assert(air.right <= healing.left, "air left of the healing bar")
							assert(healing.right <= spell.left, "spell right of the healing bar")
						else
							assert(healing.right <= air.left, "air right of the healing bar")
						end
						assert(math.abs((healing.left + healing.right) / 2 - 640) < 1e-9, "healing centred")
					end
					assert(
						b.health.left == b.stamina.left and b.health.right == b.stamina.right,
						"one column"
					)
					assert(math.abs((b.vitals.left + b.vitals.right) / 2 - 640) < 1e-9, "centred")
					assert((b.hunger ~= nil) == survival and (b.thirst ~= nil) == survival, "hardcore rows")
				end
			end
		end,
	},
	{
		name = "hud layout: mana under stamina, rows per view and mode, none without a staff",
		run = function(s)
			local l = s.layout
			for _, touch in ipairs({ false, true }) do
				for _, survival in ipairs({ false, true }) do
					for _, height in ipairs({ 720, 320 }) do
						local at = `touch={touch} survival={survival} h={height}: `
						local off = l.bottomStack(1280, height, touch, survival)
						assert(off.blocks.mana == nil, at .. "no mana block without a staff")
						local b = l.bottomStack(1280, height, touch, survival, nil, true).blocks
						local short = height < 450
						if short and survival then
							assert(
								b.mana.bottom == b.hunger.bottom and b.mana.bottom == b.thirst.bottom,
								at .. "needs row"
							)
							assert(
								b.hunger.right < b.thirst.left and b.thirst.right < b.mana.left,
								at .. "order"
							)
							assert(
								b.health.bottom == b.stamina.bottom and b.health.bottom >= b.mana.top,
								at .. "above"
							)
						elseif short then
							assert(
								b.mana.bottom == b.stamina.bottom and b.stamina.right < b.mana.left,
								at .. "one row"
							)
							assert(b.health.bottom >= b.mana.top, at .. "health above")
						else
							assert(
								b.stamina.bottom >= b.mana.top and b.health.bottom >= b.stamina.top,
								at .. "order"
							)
							assert(
								b.mana.left == b.stamina.left and b.mana.right == b.stamina.right,
								at .. "column"
							)
							if survival then
								assert(
									b.hunger.bottom == b.thirst.bottom and b.mana.bottom >= b.hunger.top,
									at .. "needs"
								)
							end
						end
						for name, block in pairs(b) do
							if
								name ~= "vitals"
								and name ~= "hint"
								and name ~= "heal"
								and name ~= "weapon"
							then
								assert(
									block.bottom >= b.vitals.bottom and block.top <= b.vitals.top,
									at .. name
								)
							end
						end
						-- Only the tall Normal stack grows; every other one is as high as before or lower.
						local grown = b.vitals.top - off.blocks.vitals.top
						if short then
							assert(grown == 0, at .. "no extra row")
						elseif survival then
							assert(grown <= 0, at .. "hardcore never higher")
						else
							assert(grown > 0, at .. "one more row")
						end
					end
				end
			end
		end,
	},
	{
		name = "hud guards: every script of the bottom stack follows the one mana signal",
		run = function(s)
			for _, name in ipairs({
				"Health",
				"Sprint",
				"Survival",
				"Healing",
				"Breath",
				"SpellCast",
				"TouchHud",
				"Hotbar",
				"Mana",
			}) do
				local text = s.read("src/client/Eldoria" .. name .. ".client.luau")
				assert(string.find(text, "ManaHud.onChanged(", 1, true), name .. " re-places")
				assert(string.find(text, "ManaHud.visible()", 1, true), name .. " asks")
			end
			for _, name in ipairs({ "HitFeedback", "EnemyNameplate" }) do
				local text = s.read("src/client/Eldoria" .. name .. ".client.luau")
				assert(string.find(text, "ManaHud.visible()", 1, true), name .. " asks")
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
