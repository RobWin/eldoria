--!strict
-- Tests for src/shared/Eldoria/CharacterKit.luau with the baked CharacterKitData and with damaged copies of it.
-- Subject: { kit, data, load(data) -> kit, weapons, read }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function expectNil(value: any, reason: string?, needle: string)
	expect(value == nil, "expected nil for: " .. needle)
	expect(
		reason ~= nil and string.find(reason, needle, 1, true) ~= nil,
		"reason '" .. tostring(reason) .. "' lacks '" .. needle .. "'"
	)
end

-- A kit whose human-hero data was changed by `edit(heroPreset, humanKit)`.
local function damaged(subject: any, edit: (any, any) -> ()): any
	local data = deepCopy(subject.data)
	edit(data.races.human.presets[1], data.races.human)
	return subject.load(data)
end

local cases: { Case } = {
	{
		name = "CharacterKit: recipe is deterministic and reaches every preset of a race",
		run = function(subject)
			for race, raceData in subject.data.races do
				local seen, count = {}, 0
				for seed = 1, 400 do
					local a, b = subject.kit.recipe(race, seed), subject.kit.recipe(race, seed)
					expect(a.id == b.id and a.race == race, "same seed, same preset")
					if not seen[a.id] then
						seen[a.id] = true
						count += 1
					end
				end
				expect(count == #raceData.presets, race .. ": only " .. count .. " presets reached")
			end
			for _, seed in { 0, -7, 1.5, 2 ^ 40 } do
				expect(subject.kit.recipe("human", seed) ~= nil, "seed " .. seed)
			end
		end,
	},
	{
		name = "CharacterKit: recipe filters by role and explains what is missing",
		run = function(subject)
			for seed = 1, 60 do
				expect(subject.kit.recipe("orc", seed, "raider").role == "raider", "role kept")
			end
			local kit = subject.kit
			local r1, e1 = kit.recipe("elf", 1)
			expectNil(r1, e1, "unknown race elf")
			local r2, e2 = kit.recipe("human", 1, "knight")
			expectNil(r2, e2, "role knight")
			local r3, e3 = kit.recipe("human", 0 / 0)
			expectNil(r3, e3, "finite")
			local r4, e4 = kit.preset("nobody")
			expectNil(r4, e4, "unknown preset")
			local r5, e5 = kit.plan(nil)
			expectNil(r5, e5, "no recipe")
		end,
	},
	{
		name = "CharacterKit: enemy filters by role, weapon class and faction and reaches every match",
		run = function(subject)
			local filters: { any } = {
				{ faction = "knight" },
				{ faction = "bandit", weaponClass = "axe" },
				{ role = "knight-guard", weaponClass = "spear", faction = "knight" },
				{ role = "bandit-captain" },
			}
			for _, filter in filters do
				local wanted, seen, count = 0, {}, 0
				for _, entry in subject.data.races.human.presets do
					local fits = entry.id ~= "human-hero-knight"
					for name, value in filter do
						fits = fits and entry[name] == value
					end
					wanted += if fits then 1 else 0
				end
				for seed = 1, 400 do
					local recipe = subject.kit.enemy("human", seed, filter)
					for name, value in filter do
						expect(recipe[name] == value, recipe.id .. ": " .. name)
					end
					if not seen[recipe.id] then
						seen[recipe.id] = true
						count += 1
					end
				end
				expect(wanted > 1 and count == wanted, count .. " of " .. wanted .. " presets reached")
			end
			local none, reason = subject.kit.enemy("human", 1, { faction = "knight", weaponClass = "dagger" })
			expectNil(none, reason, "no human enemy preset with weaponClass dagger, faction knight")
			local elf, noElf = subject.kit.enemy("elf", 1)
			expectNil(elf, noElf, "unknown race elf")
		end,
	},
	{
		name = "CharacterKit: enemy never picks the hero, by the pointer and not by the faction",
		run = function(subject)
			for race, raceData in subject.data.races do
				for seed = 1, 400 do
					expect(subject.kit.enemy(race, seed).id ~= raceData.hero, race .. " hero as enemy")
				end
			end
			expect(subject.kit.hero("human").id == "human-hero-knight", "human hero")
			-- The orc hero is the only orc berserker.
			local berserker, reason = subject.kit.enemy("orc", 1, { role = "berserker" })
			expectNil(berserker, reason, "no orc enemy preset with role berserker")
			expect(subject.kit.recipe("orc", 1, "berserker").id == "orc-hero", "recipe still finds him")

			local data = deepCopy(subject.data)
			data.races.orc.hero = "orc-runt"
			local kit = subject.load(data)
			expect(kit.enemy("orc", 1, { faction = "hero" }).id == "orc-hero", "faction does not matter")
			for seed = 1, 100 do
				expect(kit.enemy("orc", seed, { role = "raider" }).id ~= "orc-runt", "pointer decides")
			end
		end,
	},
	{
		name = "CharacterKit: plans carry the look of a layer and refuse one without a palette",
		run = function(subject)
			local function helmet(kit: any): (any, string?)
				local plan, reason = kit.plan(kit.preset("human-knight-dame"))
				local found = nil
				for _, layer in if plan then plan.layers else {} do
					if layer.slot == "headgear" then
						found = layer
					end
					-- Every steel piece carries the look of the preset, and nothing else does.
					local steel = string.find(layer.key, "People_Armour_", 1, true) == 1
					expect(layer.look == if steel then "steel_new" else nil, layer.key .. ": look")
				end
				return found, reason
			end
			expect(helmet(subject.kit).look == "steel_new", "default look")
			local none, reason = helmet(damaged(subject, function(_hero, human)
				human.looks.steel_new = nil
			end))
			expectNil(none, reason, "unknown look steel_new")
		end,
	},
	{
		name = "CharacterKit: every preset has a full plan and known weapons",
		run = function(subject)
			for race, raceData in subject.data.races do
				for _, entry in raceData.presets do
					local plan, reason = subject.kit.plan(subject.kit.preset(entry.id))
					expect(plan ~= nil, tostring(reason))
					expect(plan.race == race and #plan.layers == #entry.layers, entry.id .. ": layers")
					for _, part in subject.kit.PARTS do
						expect(plan.parts[part] ~= nil, entry.id .. ": " .. part)
					end
					expect(plan.parts.LowerTorso.attachments.RootRigAttachment ~= nil, "root joint")
					expect(plan.hipHeight > 1.5 and plan.hipHeight < 3, entry.id .. ": hip height")
				end
			end
		end,
	},
	{
		name = "CharacterKit: heroes have a player-safe plan with allowed slots only",
		run = function(subject)
			local allowed = {
				human = { body = true, hair = true, beard = true },
				orc = { hair = true, beard = true, tusks = true, facemark = true, underclothes = true },
			}
			for race, slots in allowed :: any do
				local recipe = subject.kit.hero(race)
				local full = subject.kit.plan(recipe)
				local plan, reason = subject.kit.plan(recipe, { playerSafe = true })
				expect(plan ~= nil, tostring(reason))
				expect(#plan.layers > 0 and #plan.layers < #full.layers, race .. ": clothes dropped")
				for _, layer in plan.layers do
					expect(slots[layer.slot], race .. " hero wears " .. layer.slot)
				end
			end
		end,
	},
	{
		name = "CharacterKit: hook, peg and orcs without underclothes are never player-safe",
		run = function(subject)
			local kit = subject.kit
			for _, id in { "human-thug-hook", "human-commoner-peg", "orc-hook-raider", "orc-peg-raider" } do
				local recipe = kit.preset(id)
				expect(kit.plan(recipe) ~= nil, id .. " works for NPCs")
				local plan, reason = kit.plan(recipe, { playerSafe = true })
				expectNil(plan, reason, "not player-safe")
			end
			local chief, reason = kit.plan(kit.preset("orc-chieftain"), { playerSafe = true })
			expectNil(chief, reason, "no underclothes on LowerTorso")
		end,
	},
	{
		name = "CharacterKit: orc underclothes must cover LowerTorso and a female UpperTorso",
		run = function(subject)
			-- The orc hero with `edit` applied to its torso base and its underclothes layers.
			local function safePlan(edit: (any, { any }) -> ()): (any, string?)
				local data = deepCopy(subject.data)
				local orc = data.races.orc
				for _, entry in orc.presets do
					if entry.id == orc.hero then
						local under, torso = {}, nil
						for _, index in entry.layers do
							if orc.layers[index].slot == "underclothes" then
								table.insert(under, orc.layers[index])
							end
						end
						for _, index in entry.parts do
							if orc.bases[index].part == "UpperTorso" then
								torso = orc.bases[index]
							end
						end
						expect(torso ~= nil and #under >= 2, "orc hero wears rag shorts")
						edit(torso, under)
					end
				end
				local kit = subject.load(data)
				return kit.plan(kit.hero("orc"), { playerSafe = true })
			end
			expect(safePlan(function() end) ~= nil, "hero as baked")
			local legsOnly, why = safePlan(function(_torso, under)
				for _, layer in under do
					if layer.part == "LowerTorso" then
						layer.part = "LeftUpperLeg"
					end
				end
			end)
			expectNil(legsOnly, why, "no underclothes on LowerTorso")
			local female, reason = safePlan(function(torso)
				torso.female = true
			end)
			expectNil(female, reason, "no underclothes on UpperTorso")
			local covered = safePlan(function(torso, under)
				torso.female = true
				for _, layer in under do
					if layer.part == "LeftUpperLeg" then
						layer.part = "UpperTorso"
					end
				end
			end)
			expect(covered ~= nil, "covered female torso")
		end,
	},
	{
		name = "CharacterKit: unknown slots are dropped for players and kept for NPCs",
		run = function(subject)
			local kit = damaged(subject, function(hero, human)
				human.layers[hero.layers[1]].slot = "jetpack"
			end)
			local recipe = kit.preset("human-hero")
			local full, safe = kit.plan(recipe), kit.plan(recipe, { playerSafe = true })
			expect(full.layers[1].slot == "jetpack", "NPC keeps it")
			for _, layer in safe.layers do
				expect(layer.slot ~= "jetpack", "player drops it")
			end
		end,
	},
	{
		name = "CharacterKit: damaged data gives nil and a reason",
		run = function(subject)
			local edits: { { any } } = {
				{
					"unknown part Tail",
					function(hero, human)
						human.bases[hero.parts[3]].part = "Tail"
					end,
				},
				{
					"no base mesh on RightFoot",
					function(hero)
						table.remove(hero.parts)
					end,
				},
				{
					"two base meshes",
					function(hero)
						hero.parts[2] = hero.parts[1]
					end,
				},
				{
					"missing base mesh",
					function(hero)
						hero.parts[1] = 9999
					end,
				},
				{
					"bad size",
					function(hero, human)
						human.bases[hero.parts[1]].size[2] = 0 / 0
					end,
				},
				{
					"bad size",
					function(hero, human)
						human.bases[hero.parts[1]].size[2] = 0
					end,
				},
				{
					"bad NeckRigAttachment",
					function(hero, human)
						human.bases[hero.parts[1]].attachments.NeckRigAttachment[1] = math.huge
					end,
				},
				{
					"missing layer",
					function(hero)
						hero.layers[1] = 9999
					end,
				},
				{
					"unknown part Tail",
					function(hero, human)
						human.layers[hero.layers[1]].part = "Tail"
					end,
				},
				{
					"bad size or offset",
					function(hero, human)
						human.layers[hero.layers[1]].offset[3] = nil
					end,
				},
				{
					"bad hip height",
					function(hero)
						hero.hipHeight = 0 / 0
					end,
				},
			}
			for _, edit in edits do
				local kit = damaged(subject, edit[2])
				local plan, reason = kit.plan(kit.preset("human-hero"))
				expectNil(plan, reason, edit[1])
			end
		end,
	},
	{
		name = "CharacterKit: data fits a Studio script and nothing requires the kit yet (only its wearer is used)",
		run = function(subject)
			expect(#subject.read("src/shared/Eldoria/CharacterKitData.luau") < 190000, "data file too long")
			for _, file in
				{ "EldoriaRaceSystem.server.luau", "EquipmentVisuals.luau", "EldoriaServer.server.luau" }
			do
				-- CharacterKitWear is wired for the player figures; the kit and its data are not.
				-- EquipmentVisuals names the layer folder of CharacterKitWear for worn dwarf helmets.
				local text = string.gsub(subject.read("src/server/" .. file), "CharacterKitWear", "")
				text = string.gsub(text, "CharacterKitLayers", "")
				expect(string.find(text, "CharacterKit", 1, true) == nil, file .. " uses the kit")
			end
		end,
	},
}

return cases
