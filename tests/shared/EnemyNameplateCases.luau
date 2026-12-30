--!strict
-- Tests for src/shared/Eldoria/EnemyNameplateRules.luau (#224 slice 3) and source pins of its wiring.
-- Subject: { rules, stats, layout, read }. No Studio execution.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function overlaps(a: any, b: any): boolean
	return a.left < b.right and b.left < a.right and a.bottom < b.top and b.bottom < a.top
end

local cases: { Case } = {
	{
		name = "nameplate shows by rank",
		run = function(s)
			local r = s.rules
			check(r.plate("Normal", "Bandit", "", 5) == nil, "normal shows nothing")
			check(r.plate("Champion", "Bandit", "", 5) == nil, "unknown rank shows nothing")
			check(r.plate(nil, "Bandit", "", 5) == nil, "no rank shows nothing")
			check(r.plate("Veteran", nil, "", 5) == nil, "no name shows nothing")
			local veteran = r.plate("Veteran", "Bandit", "", 5)
			check(veteran.name == "Bandit" and veteran.style == "veteran", "veteran")
			check(veteran.traitLine == nil, "veteran has no trait line")
			local elite = r.plate("Elite", "Wolf", "swift", 5)
			check(elite.style == "elite" and elite.traitLine == "Swift", "elite")
			local boss = r.plate("Boss", "Grave Knight", "tough,armored", 5)
			check(boss.style == "boss" and boss.traitLine == "Tough, Armored", "boss")
			check(r.traitLine("bogus") == nil and r.traitLine(nil) == nil, "unknown traits are left out")
		end,
	},
	{
		name = "nameplate range is 25 studs",
		run = function(s)
			local r = s.rules
			check(r.RANGE == 25, "range")
			check(r.plate("Veteran", "Bandit", "", 25) ~= nil, "at 25")
			check(r.plate("Veteran", "Bandit", "", 25.1) == nil, "beyond 25")
			check(r.plate("Veteran", "Bandit", "", 0 / 0) == nil, "NaN distance")
		end,
	},
	{
		name = "nameplate trait labels match the enemy trait ids",
		run = function(s)
			for id in pairs(s.stats.Traits) do
				check(s.rules.TRAIT_LABELS[id], "missing label " .. id)
			end
			for id in pairs(s.rules.TRAIT_LABELS) do
				check(s.stats.Traits[id], "label without trait " .. id)
			end
		end,
	},
	{
		name = "boss is engaged when damaged or recently hit and near",
		run = function(s)
			local r = s.rules
			local far = r.BOSS_RANGE + 1
			check(r.bossEngaged("Boss", 90, 100, 10, nil), "damaged")
			check(r.bossEngaged("Boss", 100, 100, 10, 1), "recently hit")
			check(not r.bossEngaged("Boss", 100, 100, 10, nil), "untouched")
			check(not r.bossEngaged("Boss", 100, 100, 10, r.RECENT_HIT_SECONDS + 1), "old hit")
			check(not r.bossEngaged("Boss", 90, 100, far, 0), "out of range")
			check(not r.bossEngaged("Boss", 0, 100, 10, 0), "dead")
			check(not r.bossEngaged("Elite", 90, 100, 10, 0), "not a boss")
		end,
	},
	{
		name = "boss bar is bottom centre and clear of the HUD",
		run = function(s)
			local r = s.rules
			check(
				s.layout.BOSS_HEIGHT == r.BOSS_NAME_HEIGHT + r.BOSS_TRAIT_HEIGHT + r.BOSS_BAR_HEIGHT,
				"block height"
			)
			for _, view in { { 1280, 720 }, { 1920, 1080 } } do
				local width, height = view[1], view[2]
				for _, survival in { false, true } do
					for _, mana in { false, true } do
						local hud = s.layout.hud(width, 9, false, survival, height, mana)
						local rect = hud.transients.boss
						check(rect.right - rect.left <= 600, "at most 600 wide")
						check(math.abs((rect.left + rect.right) / 2 - width / 2) < 1e-9, "centred")
						check(rect.top < height / 2, "stays in the lower half")
						check(not overlaps(rect, hud.transients.healing), "healing bar " .. width)
						check(not overlaps(rect, hud.transients.spell), "spell label " .. width)
						for name, block in hud.blocks do
							check(not overlaps(rect, block), `{name} at {width}`)
						end
					end
				end
			end
			local small = s.layout.hud(400, 1, false, false, 720).transients.boss
			check(small.left >= 0 and small.right <= 400, "fits a small view")
		end,
	},
	{
		name = "server leaves enemy names to the client nameplate",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local first = string.find(server, 'bar.Name = "HealthBar"', 1, true)
			local last = string.find(server, "humanoid.Died:Connect", first, true)
			check(first and last, "health bar block found")
			local block = string.sub(server, first :: number, last :: number)
			check(not string.find(block, "TextLabel", 1, true), "no name label on the health bar")
			check(
				string.find(
					server,
					"humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None",
					1,
					true
				),
				"default name tag off"
			)
			local client = s.read("src/client/EldoriaEnemyNameplate.client.luau")
			check(not string.find(client, "Remote", 1, true), "no remotes")
			check(not string.find(client, "RenderStepped", 1, true), "no per-frame work")
			check(not string.find(client, "Heartbeat", 1, true), "no per-frame work")
		end,
	},
}

return cases
