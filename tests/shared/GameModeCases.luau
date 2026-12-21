--!strict
-- Tests for Eldoria.GameMode (pure rules) and the normal/hardcore survival gates in source.
-- Subject: { mode = GameMode module, read = fs.readFile }.
type Case = { name: string, run: (any) -> () }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local cases: { Case } = {
	{
		name = "gamemode: normal has no survival, hardcore has survival, CURRENT is normal",
		run = function(s)
			local m = s.mode
			assert(m.CURRENT == "normal", "default mode is normal")
			assert(m.rules("normal").survival == false, "normal: survival off")
			assert(m.rules("hardcore").survival == true, "hardcore: survival on")
			assert(m.rules(m.CURRENT).survival == false, "current rules are normal")
		end,
	},
	{
		name = "gamemode: unknown, nil and wrongly typed ids fall back to normal; rules are copies",
		run = function(s)
			local m = s.mode
			for _, bad in ipairs({ "Hardcore", "", "easy", 5, true } :: { any }) do
				assert(m.rules(bad).survival == false, "fallback to normal for " .. tostring(bad))
			end
			assert(m.rules(nil).survival == false, "nil falls back to normal")
			local r = m.rules("hardcore")
			r.survival = false
			assert(m.rules("hardcore").survival == true, "mutating a result must not change the mode")
		end,
	},
	{
		name = "gamemode guards: server registers Hunger/Thirst and survival items only from GameMode rules",
		run = function(s)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			assert(has(port, "GameMode.rules(GameMode.CURRENT).survival"), "port reads the rules")
			local enabledAt =
				string.find(port, "local enabled = GameMode.rules(GameMode.CURRENT).survival", 1, true)
			local emptyAt = string.find(port, "defs = {}", 1, true)
			local registerAt = string.find(port, "Registries.Stats.register(def)", 1, true)
			assert(enabledAt and emptyAt and registerAt, "gate and registration present")
			assert(enabledAt < emptyAt and emptyAt < registerAt, "defs are emptied before registration")
			assert(
				has(port, 'assert(enabled or not survival, "Hunger/Thirst registered outside hardcore mode")'),
				"normal mode asserts no Hunger/Thirst is registered"
			)
			-- Energy registration is never skipped: startSurvival has no early return on the mode.
			assert(has(port, "Adapter.toMovementStatDefs(Adapter.MOVEMENT_STATS)"), "Energy still registered")
			assert(has(port, "local survivalEnabled = false"), "survivalEnabled flag")
			local itemAt = string.find(port, "function Port.survivalItem(itemId)", 1, true)
			local restoreAt = string.find(port, "function Port.restoreSurvival(", 1, true)
			assert(itemAt and restoreAt, "seam functions present")
			local itemBody = string.sub(port, itemAt, itemAt + 160)
			assert(has(itemBody, "not survivalEnabled"), "survivalItem gated by survivalEnabled")
			local restoreBody = string.sub(port, restoreAt, restoreAt + 320)
			assert(
				has(restoreBody, "if not survivalEnabled then"),
				"restoreSurvival gated by survivalEnabled"
			)
		end,
	},
	{
		name = "gamemode guards: chest gives food only with survival; EldoriaSurvival returns early in normal mode",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local gateAt = string.find(server, "if GameMode.rules(GameMode.CURRENT).survival then", 1, true)
			local breadAt = string.find(server, 'addItem(player, "Bread", 2)', 1, true)
			local berriesAt = string.find(server, 'addItem(player, "Wildberries", 3)', 1, true)
			assert(gateAt and breadAt and berriesAt, "chest gate and food present")
			assert(gateAt < breadAt and breadAt < berriesAt, "food is inside the survival gate")
			local hud = s.read("src/client/EldoriaSurvival.client.luau")
			local gate = string.find(
				hud,
				"if not GameMode.rules(GameMode.CURRENT).survival then\n\treturn\nend",
				1,
				true
			)
			local gui = string.find(hud, 'Instance.new("ScreenGui")', 1, true)
			assert(gate and gui and gate < gui, "no ScreenGui is created in normal mode")
			local sheet = s.read("src/client/EldoriaCharacterSheet.luau")
			assert(
				has(sheet, "if SURVIVAL then"),
				"character sheet skips Hunger/Thirst watchers in normal mode"
			)
		end,
	},
}

return cases
