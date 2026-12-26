--!strict
-- RaceSwordPoses: the table of races with own directional sword poses. Only the Orc has an entry; variant choice and
-- grips of every other race are unchanged. Subject: the one of OrcSwordPoseCases ({ raceSword, orc, driver, grips? }).
type Case = { name: string, run: (any) -> () }

local TYPE = "swordDirectional"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "race sword poses: " .. name, run = run })
end

case("only the Orc has an entry and it reads the Orc data", function(s)
	local names = {}
	for raceId in pairs(s.raceSword.byRace) do
		table.insert(names, raceId)
	end
	expect(#names == 1 and names[1] == "Orc", "entries: " .. table.concat(names, ","))
	local entry = s.raceSword.get("Orc")
	expect(entry.variant == "orcShield" and s.raceSword.byVariant("orcShield") == entry, "variant")
	expect(entry.poseRev == s.orc.POSE_REV, "poseRev")
	expect(entry.shieldClips == s.orc.clips and entry.shieldBlocks == s.orc.blocks, "clips and blocks")
	expect(entry.swordClips == nil and entry.swordBlocks == nil, "no unshielded data yet")
	expect(entry.grip.gripPitchDeg == -50 and entry.grip.gripPosZByItem.SwordUndeadGrave == 1.75, "grip")
	for _, other in ipairs({ "Human", "Elf", "Dwarf", "", "orc" }) do
		expect(s.raceSword.get(other) == nil, other .. " has no entry")
	end
	expect(s.raceSword.get(nil) == nil and s.raceSword.get(5) == nil, "non-string")
	expect(s.raceSword.byVariant("shield") == nil and s.raceSword.byVariant(nil) == nil, "other variants")
end)

case("variant selection is unchanged for every race", function(s)
	local driver = s.driver
	for step = 1, 4 do
		expect(driver.variant(TYPE, step, true, "Orc") == "orcShield", "Orc " .. step)
		expect(driver.variant(TYPE, step, false, "Orc") == nil, "Orc without shield " .. step)
		for _, race in ipairs({ "Human", "Elf", "Dwarf", "none" }) do
			expect(
				driver.variant(TYPE, step, true, race) == driver.variant(TYPE, step, true),
				race .. " " .. step
			)
		end
	end
end)

return cases
