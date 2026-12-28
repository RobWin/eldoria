--!strict
-- src/server/KitRules.luau over the generated KitManifest, and the kit slots of LookData against it.
-- Subject: { rules, manifest, humans = { [race] = { manifest, spec } }, data, loc, headgear }.
type Case = { name: string, run: (any) -> () }

local WHITE = { 255, 255, 255 }
local GOLDEN = require("./KitRulesGolden")

-- Same digest as the generator of KitRulesGolden used on the dwarf plans before the human-kit extension.
local function planLines(plan: any): { string }
	local out = { `hip {plan.hipHeight} hide {tostring(plan.hideBody)}` }
	for _, l in plan.layers do
		-- Outfit layers carried no slot when the golden lines were made; that they do now has its own case.
		local slot = if l.slot == nil or l.slot == "outfit" then "-" else l.slot
		table.insert(
			out,
			`{slot}|{l.key}|{table.concat(l.rgb, ",")}|{table.concat(l.offset, ",")}|{table.concat(
				l.size,
				","
			)}`
		)
	end
	return out
end

local function sortedKeys(t: any): { string }
	local out = {}
	for k in t do
		table.insert(out, k)
	end
	table.sort(out)
	return out
end

-- A hand-written human-shaped manifest: bodyVariants, canonical colourways, optional slots, hairstyle, footwear.
local function humanManifest(): any
	local function mesh(part: string, tint: string?): any
		return { part = part, tint = tint, offset = { 0, 0.5, 0 }, size = { 1, 1, 1 } }
	end
	return {
		race = "human",
		body = {
			Head = { size = { 1, 1, 1 }, attachments = {} },
			UpperTorso = { size = { 1, 1, 1 }, attachments = {} },
			LowerTorso = { size = { 1, 1, 1 }, attachments = {} },
			LeftFoot = { size = { 1, 1, 1 }, attachments = {} },
		},
		skinTones = { fair = { skin = { 240, 200, 180 }, skinShade = { 200, 160, 140 } } },
		meshes = {
			underwear_torso = mesh("UpperTorso", "skin"),
			underwear_hips = mesh("LowerTorso", "skin"),
			skin_torso = mesh("UpperTorso", "skin"),
			skin_hips = mesh("LowerTorso", "skin"),
			skin_foot = mesh("LeftFoot", "skin"),
			skin_torso_bare = mesh("UpperTorso", "skin"),
			face_a = mesh("Head", "skin"),
			hair_short = mesh("Head", "hair"),
			hair_long = mesh("Head", "hair"),
			beard_stubble = mesh("Head", "hair"),
			helm_pot = mesh("Head"),
			shirt_linen = mesh("UpperTorso"),
			shirt_cuff = mesh("UpperTorso"),
			trousers_wool = mesh("LowerTorso"),
			trousers_patch = mesh("LowerTorso"),
			greaves_steel = mesh("LeftFoot"),
			boots_leather = mesh("LeftFoot"),
			boots_leather_sole = mesh("LeftFoot"),
			boots_riding = mesh("LeftFoot"),
		},
		bodyVariants = {
			base = { "underwear_torso", "underwear_hips", "skin_foot" },
			shirt = { "skin_torso", "underwear_hips", "skin_foot" },
			trousers = { "underwear_torso", "skin_hips", "skin_foot" },
			shirt_trousers = { "skin_torso", "skin_hips", "skin_foot" },
		},
		slots = {
			face = { options = { a = { meshes = { "face_a" } } } },
			headgear = { options = { none = { meshes = {} }, pot = { meshes = { "helm_pot" } } } },
			hairstyle = {
				options = {
					none = { meshes = {} },
					short = { meshes = { "hair_short" } },
					long = { meshes = { "hair_long" } },
				},
			},
			beard = { options = { none = { meshes = {} }, stubble = { meshes = { "beard_stubble" } } } },
			outfit = {
				options = {
					none = { meshes = {}, hipHeight = 2.0 },
					linen = {
						meshes = { "shirt_linen", "shirt_cuff" },
						replacesBody = { "skin_torso" },
						hipHeight = 2.1,
					},
				},
			},
			legs = {
				options = {
					none = { meshes = {} },
					wool = { meshes = { "trousers_wool" }, colourway = { "trousers_patch" } },
				},
			},
			shins = { options = { none = { meshes = {} }, steel = { meshes = { "greaves_steel" } } } },
			footwear = {
				options = {
					none = { meshes = {} },
					boots = {
						meshes = { "boots_leather" },
						colourway = { "boots_leather_sole" },
						hipHeight = 2.3,
					},
					riding = { meshes = { "boots_riding" } },
				},
			},
		},
	}
end

local function humanChoice(extra: any): any
	local choice: any = { skinTone = "fair", face = "a", hair = { 90, 60, 30 }, hairSide = { 80, 50, 20 } }
	for k, v in extra or {} do
		choice[k] = v
	end
	return choice
end

local function keysOf(plan: any): string
	local out = {}
	for _, layer in plan.layers do
		table.insert(out, layer.key)
	end
	return table.concat(out, " ")
end

local function hasProblem(rules: any, manifest: any, needle: string)
	local text = table.concat(rules.problems(manifest), "\n")
	assert(string.find(text, needle, 1, true), `{needle} not in: {text}`)
end

local function same(a: { number }, b: { number }): boolean
	return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]
end

local function layersByKey(plan: any): ({ [string]: any }, number)
	local found, count = {}, 0
	for _, layer in plan.layers do
		assert(found[layer.key] == nil, "twice: " .. layer.key)
		found[layer.key] = layer
		count += 1
	end
	return found, count
end

-- Beard and headgear meshes of each preset besides the hair-tinted ".side" and base ones.
local PRESET_EXTRAS: { [string]: { string } } = {
	dwarf_forgemaster_v1 = {
		"beard__moustache_braids__Head__hair",
		"beard__moustache_braids.forgemaster__Head__fixed",
	},
	dwarf_journeyman_v1 = {
		"beard__beard_full__Head__hair",
		"beard__beard_full.side__Head__hair",
		"beard__beard_full.journeyman__Head__fixed",
		"headgear__dwarf_topknot__Head__hair",
		"headgear__dwarf_topknot.journeyman__Head__fixed",
	},
	dwarf_prospector_v1 = {
		"beard__moustache_braids__Head__hair",
		"beard__moustache_braids.forgemaster__Head__fixed",
		"headgear__miner_cap__Head__fixed",
	},
	dwarf_snowranger_v1 = {
		"beard__beard_full__Head__hair",
		"beard__beard_full.side__Head__hair",
		"beard__beard_full.journeyman__Head__fixed",
		"headgear__dwarf_topknot__Head__hair",
		"headgear__dwarf_topknot.journeyman__Head__fixed",
	},
	dwarf_hearthguard_v1 = {
		"beard__dwarf_beard__Head__hair",
		"beard__dwarf_beard.side__Head__hair",
		"beard__dwarf_beard.hearthguard__Head__fixed",
		"headgear__dwarf_helm.hearthguard__Head__fixed",
	},
	dwarf_deepwarden_v1 = {
		"beard__beard_full__Head__hair",
		"beard__beard_full.side__Head__hair",
		"beard__beard_full.deepwarden__Head__fixed",
	},
	dwarf_elder_v1 = {
		"beard__dwarf_beard__Head__hair",
		"beard__dwarf_beard.side__Head__hair",
		"beard__dwarf_beard.elder__Head__fixed",
		"headgear__dwarf_topknot__Head__hair",
		"headgear__dwarf_topknot.elder__Head__fixed",
	},
	dwarf_ironwatch_v1 = {
		"beard__moustache_braids__Head__hair",
		"beard__moustache_braids.ironwatch__Head__fixed",
		"headgear__dwarf_helm.ironwatch__Head__fixed",
	},
}

local FACE = {
	"face__dwarf_broadnose__Head__skin",
	"face__dwarf_broadnose.shade__Head__skin",
	"face__dwarf_broadnose__Head__fixed",
	"face__dwarf_broadnose.side__Head__hair",
}

local cases: { Case } = {
	{
		name = "kit rules: the manifest is usable; broken ones are reported",
		run = function(s)
			local rules, manifest = s.rules, s.manifest
			assert(#rules.problems(manifest) == 0, table.concat(rules.problems(manifest), "\n"))
			assert(#rules.problems(nil) == 1, "nothing")
			local broken = table.clone(manifest)
			broken.meshes = table.clone(manifest.meshes)
			broken.meshes["body__dwarf__LeftHand__skin"] = nil
			broken.meshes["headgear__miner_cap__Head__fixed"] =
				{ part = "Tail", tint = "green", offset = { 0, 0, 0 }, size = { 1, 1, 1 } }
			broken.slots = table.clone(manifest.slots)
			broken.slots.outfit = {
				options = {
					forgemaster = { meshes = { "nope" }, hipHeight = 0 },
				},
			}
			local text = table.concat(rules.problems(broken), "\n")
			for _, needle in
				{
					"mesh body__dwarf__LeftHand__skin is missing",
					"part Tail is not in the body",
					"unknown tint green",
					"mesh nope is missing",
					"bad hipHeight",
					"defaultOutfit hearthguard does not resolve",
				}
			do
				assert(string.find(text, needle, 1, true), needle)
			end
		end,
	},
	{
		name = "kit rules: the dwarf plans are identical to the golden ones captured before the human-kit extension",
		run = function(s)
			local manifest, rules = s.manifest, s.rules
			for _, preset in manifest.presets do
				local want = GOLDEN.presets[preset.id]
				local got = planLines(rules.plan(manifest, preset))
				assert(#got == #want, `{preset.id}: {#got} lines, {#want} golden`)
				for i, line in got do
					assert(line == want[i], `{preset.id} line {i}: {line} ~= {want[i]}`)
				end
			end
			local first, count, h = manifest.presets[1], 0, 5381
			for _, tone in sortedKeys(manifest.skinTones) do
				for _, face in sortedKeys(manifest.slots.face.options) do
					for _, beard in sortedKeys(manifest.slots.beard.options) do
						for _, head in sortedKeys(manifest.slots.headgear.options) do
							for _, outfit in sortedKeys(manifest.slots.outfit.options) do
								local plan = rules.plan(manifest, {
									skinTone = tone,
									face = face,
									beard = beard,
									headgear = head,
									outfit = outfit,
									hair = first.hair,
									hairSide = first.hairSide,
								})
								local all = { `{tone}/{face}/{beard}/{head}/{outfit}` }
								table.move(planLines(plan), 1, #plan.layers + 1, 2, all)
								for _, line in all do
									for i = 1, #line do
										h = (h * 33 + string.byte(line, i)) % 4294967296
									end
									h = (h * 33 + 10) % 4294967296
								end
								count += 1
							end
						end
					end
				end
			end
			assert(count == GOLDEN.combos.count, "combination count " .. count)
			assert(h == GOLDEN.combos.digest, "digest of all dwarf plans changed: " .. h)
		end,
	},
	{
		name = "kit rules: a human manifest is usable; each new problem is reported",
		run = function(s)
			local rules = s.rules
			assert(#rules.problems(humanManifest()) == 0, table.concat(rules.problems(humanManifest()), "\n"))
			local noBeard = humanManifest()
			noBeard.slots.beard, noBeard.slots.legs, noBeard.slots.shins, noBeard.slots.footwear =
				nil, nil, nil, nil
			noBeard.slots.hairstyle = nil
			assert(#rules.problems(noBeard) == 0, "optional slots may be absent")
			local noBody = humanManifest()
			noBody.bodyVariants = nil
			hasProblem(rules, noBody, "slot body is missing")
			local m = humanManifest()
			m.bodyVariants.trousers = nil
			hasProblem(rules, m, "bodyVariants: variant trousers is missing")
			m = humanManifest()
			m.bodyVariants.shirt = { "ghost_a" }
			hasProblem(rules, m, "mesh ghost_a is missing")
			m = humanManifest()
			m.slots.hairstyle.options.short.meshes = { "ghost_hair" }
			hasProblem(rules, m, "mesh ghost_hair is missing")
			m = humanManifest()
			m.slots.legs.options.wool.colourway = { "ghost_col" }
			hasProblem(rules, m, "mesh ghost_col is missing")
			m = humanManifest()
			m.slots.shins.options.steel.meshes = { "ghost_shin" }
			hasProblem(rules, m, "mesh ghost_shin is missing")
			m = humanManifest()
			m.slots.beard.options.stubble.meshes = { "ghost_beard" }
			hasProblem(rules, m, "mesh ghost_beard is missing")
			m = humanManifest()
			m.slots.footwear.options.boots.meshes = { "ghost_boot" }
			hasProblem(rules, m, "mesh ghost_boot is missing")
			for _, bad: any in { 0, 25, "tall" } :: { any } do
				m = humanManifest()
				m.slots.footwear.options.boots.hipHeight = bad
				hasProblem(rules, m, "boots: bad hipHeight")
			end
			m = humanManifest()
			m.slots.outfit.options.none = nil
			hasProblem(rules, m, "bodyVariants needs an outfit option none")
			m = humanManifest()
			m.slots.legs = {}
			hasProblem(rules, m, "slot legs has no options")
		end,
	},
	{
		name = "kit rules: the body variant follows outfit and legs; replacesBody filters it",
		run = function(s)
			local manifest, rules = humanManifest(), s.rules
			local function plan(extra: any): string
				return keysOf(rules.plan(manifest, humanChoice(extra)))
			end
			assert(plan({ outfit = "none" }):find("^underwear_torso underwear_hips skin_foot face_a"), "base")
			assert(plan({}):find("^underwear_torso underwear_hips skin_foot"), "nil outfit and legs are none")
			assert(
				plan({ outfit = "none", legs = "none" }):find("^underwear_torso underwear_hips"),
				"none legs"
			)
			assert(
				plan({ outfit = "none", legs = "wool" }):find("^underwear_torso skin_hips skin_foot"),
				"trousers"
			)
			-- shirt: replacesBody removes skin_torso that the shirt variant lists
			local shirt = plan({ outfit = "linen" })
			assert(shirt:find("^underwear_hips skin_foot face_a"), "shirt variant minus replaced: " .. shirt)
			assert(not shirt:find("skin_torso", 1, true), "replaced")
			local both = plan({ outfit = "linen", legs = "wool" })
			assert(both:find("^skin_hips skin_foot face_a shirt_linen"), "shirt_trousers: " .. both)
			assert(both:find("shirt_cuff trousers_wool", 1, true), "outfit then legs")
		end,
	},
	{
		name = "kit rules: optional slots wear nothing for nil or none; layers keep slot and canonical colourway",
		run = function(s)
			local manifest, rules = humanManifest(), s.rules
			local bare = rules.plan(manifest, humanChoice({ outfit = "none" }))
			for _, layer in bare.layers do
				assert(layer.slot == nil or layer.slot == "hairstyle", "no slot layers: " .. layer.key)
			end
			local plan = rules.plan(
				manifest,
				humanChoice({
					outfit = "none",
					beard = "stubble",
					legs = "wool",
					shins = "steel",
					footwear = "boots",
					hairstyle = "short",
				})
			)
			local slotOf = {}
			for _, layer in plan.layers do
				slotOf[layer.key] = layer.slot
			end
			assert(slotOf.beard_stubble == "beard" and slotOf.trousers_wool == "legs", "slot beard and legs")
			assert(
				slotOf.greaves_steel == "shins" and slotOf.boots_leather == "footwear",
				"slot shins and footwear"
			)
			assert(slotOf.hair_short == "hairstyle", "slot hairstyle")
			assert(slotOf.trousers_patch == "legs" and slotOf.boots_leather_sole == "footwear", "colourway")
			-- order: face, hairstyle, beard, headgear, outfit, legs, shins, footwear
			local text = keysOf(plan)
			assert(
				text:find(
					"face_a hair_short beard_stubble trousers_wool trousers_patch greaves_steel boots_leather",
					1,
					true
				),
				text
			)
			for _, layer in plan.layers do
				if layer.key == "hair_short" then
					assert(same(layer.rgb, { 90, 60, 30 }), "hairstyle takes the hair colour")
				end
			end
			assert(
				not keysOf(rules.plan(manifest, humanChoice({ footwear = "none", legs = "none" }))):find(
					"boots"
				),
				"none"
			)
		end,
	},
	{
		name = "kit rules: a hairstyle is dropped while headgear is worn; slots.hair and choice.hair stay separate",
		run = function(s)
			local manifest, rules = humanManifest(), s.rules
			local open = keysOf(rules.plan(manifest, humanChoice({ hairstyle = "long", headgear = "none" })))
			assert(open:find("hair_long", 1, true), "bare head shows it")
			assert(
				keysOf(rules.plan(manifest, humanChoice({ hairstyle = "long" }))):find("hair_long", 1, true),
				"nil headgear"
			)
			local capped = keysOf(rules.plan(manifest, humanChoice({ hairstyle = "long", headgear = "pot" })))
			assert(
				capped:find("helm_pot", 1, true) and not capped:find("hair_long", 1, true),
				"dropped under the pot"
			)
			local plan = rules.plan(manifest, humanChoice({ hairstyle = "short", headgear = "pot" }))
			for _, layer in plan.layers do
				assert(layer.slot ~= "hair", "no slot called hair")
			end
		end,
	},
	{
		name = "kit rules: footwear hipHeight overrides the outfit's, else the outfit's applies",
		run = function(s)
			local manifest, rules = humanManifest(), s.rules
			assert(rules.plan(manifest, humanChoice({ outfit = "linen" })).hipHeight == 2.1, "outfit")
			assert(
				rules.plan(manifest, humanChoice({ outfit = "linen", footwear = "none" })).hipHeight == 2.1,
				"none"
			)
			assert(
				rules.plan(manifest, humanChoice({ outfit = "linen", footwear = "riding" })).hipHeight == 2.1,
				"no own"
			)
			assert(
				rules.plan(manifest, humanChoice({ outfit = "linen", footwear = "boots" })).hipHeight == 2.3,
				"boots"
			)
		end,
	},
	{
		name = "kit rules: the eight presets give their meshes and colours",
		run = function(s)
			local manifest = s.manifest
			assert(#manifest.presets == 8, "presets")
			for _, preset in manifest.presets do
				local plan = s.rules.plan(manifest, preset)
				local found, count = layersByKey(plan)
				local outfit = manifest.slots.outfit.options[preset.outfit]
				local expected = table.clone(FACE)
				table.move(
					manifest.slots.body.meshes,
					1,
					#manifest.slots.body.meshes,
					#expected + 1,
					expected
				)
				table.move(outfit.meshes, 1, #outfit.meshes, #expected + 1, expected)
				local extras = PRESET_EXTRAS[preset.id]
				table.move(extras, 1, #extras, #expected + 1, expected)
				for _, key in expected do
					assert(found[key], preset.id .. ": " .. key)
				end
				assert(count == #expected, `{preset.id}: {count} layers, {#expected} expected`)
				assert(plan.hideBody and plan.hipHeight == outfit.hipHeight, preset.id)
				local tone = manifest.skinTones[preset.skinTone]
				for key, layer in found do
					local tint = manifest.meshes[key].tint
					local want = if tint == "skin"
						then tone.skin
						elseif tint == "skinShade" then tone.skinShade
						elseif tint == "hair" then preset.hair
						elseif tint == "hairSide" then preset.hairSide
						else WHITE
					assert(same(layer.rgb, want), preset.id .. ": colour of " .. key)
				end
			end
		end,
	},
	{
		name = "kit rules: every combination covers all 15 parts without double meshes or missing colours",
		run = function(s)
			local manifest, data = s.manifest, s.data
			local function ids(slot: string): { string }
				local out = {}
				for _, option in data.RACES.Dwarf[slot].options do
					table.insert(out, option.id)
				end
				return out
			end
			-- Cosmetic headgear plus the helmets that appear through items.
			local allHeadgear = ids("kitHeadgear")
			for _, id in s.headgear.ids() do
				table.insert(allHeadgear, id)
			end
			local total = 0
			for _, skin in ids("kitSkin") do
				for _, colour in ids("kitHairColor") do
					for _, face in ids("kitFace") do
						for _, headgear in allHeadgear do
							for _, beard in ids("kitBeard") do
								for _, outfit in ids("kitOutfit") do
									local choice = data.kitChoice("Dwarf", {
										kitSkin = skin,
										kitHairColor = colour,
										kitFace = face,
										kitBeard = beard,
										kitOutfit = outfit,
									})
									choice.headgear = headgear
									local plan = s.rules.plan(manifest, choice)
									local found = layersByKey(plan)
									local covered, parts = {}, 0
									for _, layer in found do
										assert(layer.rgb and #layer.rgb == 3, layer.key)
										if not covered[layer.part] then
											covered[layer.part] = true
											parts += 1
										end
									end
									assert(parts == 15, `{face} {headgear} {beard} {outfit}: {parts} parts`)
									total += 1
								end
							end
						end
					end
				end
			end
			assert(total == 4 * 5 * 4 * 4 * 3 * 8, "combinations " .. total)
		end,
	},
	{
		name = "kit rules: colourway of the outfit, else of the default one; the helm replaces the topknot",
		run = function(s)
			local data = s.data
			local function keys(chosen: any): string
				local out = {}
				local choice = data.kitChoice("Dwarf", chosen)
				if chosen and chosen.headgear then
					choice.headgear = chosen.headgear -- as a worn item sets it
				end
				for _, layer in s.rules.plan(s.manifest, choice).layers do
					table.insert(out, layer.key)
				end
				return table.concat(out, " ")
			end
			local function has(text: string, needle: string): boolean
				return string.find(text, needle, 1, true) ~= nil
			end
			local helm = keys({ headgear = "dwarf_helm", kitOutfit = "forgemaster" })
			assert(has(helm, "headgear__dwarf_helm.hearthguard__"), "default colourway")
			assert(not has(helm, "topknot"), "no topknot under the helm")
			local iron = keys({ headgear = "dwarf_helm", kitOutfit = "ironwatch" })
			assert(has(iron, "dwarf_helm.ironwatch") and not has(iron, "dwarf_helm.hearthguard"), "own")
			local cap = keys({ headgear = "miner_cap", kitOutfit = "elder" })
			assert(has(cap, "headgear__miner_cap__Head__fixed") and not has(cap, "topknot"), "cap")
			assert(not has(keys(nil), "headgear__"), "bare head by default")
			local beard = keys({ kitBeard = "dwarf_beard", kitOutfit = "forgemaster" })
			assert(has(beard, "dwarf_beard.hearthguard"), "beard default colourway")
		end,
	},
	{
		name = "kit headgear: items map to manifest ids, an old stored cosmetic helmet degrades to the default",
		run = function(s)
			local head, data = s.headgear, s.data
			assert(
				head.forItem("IronHelm") == "dwarf_helm" and head.forItem("LeatherCap") == "miner_cap",
				"map"
			)
			assert(
				head.forItem("TravelBoots") == nil and head.forItem(nil) == nil and head.forItem(5) == nil,
				"unmapped"
			)
			assert(table.isfrozen(head) and table.isfrozen(head.BY_ITEM), "frozen")
			for item, id in head.BY_ITEM do
				assert(s.manifest.slots.headgear.options[id] ~= nil, item .. " -> unknown " .. id)
			end
			for _, old in { "dwarf_helm", "miner_cap", "bogus" } do
				assert(data.option("Dwarf", "kitHeadgear", old) == nil, old .. " is no cosmetic option")
				assert(data.kitChoice("Dwarf", { kitHeadgear = old }).headgear == "none", old .. " degrades")
			end
			assert(
				data.kitChoice("Dwarf", { kitHeadgear = "dwarf_topknot" }).headgear == "dwarf_topknot",
				"topknot"
			)
		end,
	},
	{
		name = "kit rules: layers carry their slot, so the headgear layers can be told apart",
		run = function(s)
			local choice = s.data.kitChoice("Dwarf", { kitOutfit = "ironwatch" })
			choice.headgear = "dwarf_helm"
			local heads, other = 0, 0
			for _, layer in s.rules.plan(s.manifest, choice).layers do
				if layer.slot == "headgear" then
					heads += 1
					assert(string.find(layer.key, "headgear__", 1, true) == 1, layer.key)
				elseif string.find(layer.key, "headgear__", 1, true) then
					other += 1
				end
			end
			assert(heads >= 1 and other == 0, `headgear layers {heads}, unmarked {other}`)
			-- The outfit layers are exactly the meshes of the outfit option.
			for _, id in sortedKeys(s.manifest.slots.outfit.options) do
				local wanted = s.manifest.slots.outfit.options[id].meshes
				choice.outfit = id
				local outfit = {}
				for _, layer in s.rules.plan(s.manifest, choice).layers do
					if layer.slot == "outfit" then
						table.insert(outfit, layer.key)
					end
				end
				assert(table.concat(outfit, " ") == table.concat(wanted, " "), id .. ": outfit layers")
			end
		end,
	},
	{
		name = "kit looks: the option ids are the manifest ids, the default is the forgemaster, colours are presets'",
		run = function(s)
			local manifest, data = s.manifest, s.data
			local slots = data.RACES.Dwarf
			assert(slots.figure == nil, "no dwarf figures")
			local function check(slot: string, wanted: { [string]: any }, extra: string?)
				local count = 0
				for _ in wanted do
					count += 1
				end
				if extra then
					assert(wanted[extra] ~= nil, extra)
				end
				assert(#slots[slot].options == count, slot .. " count")
				for _, option in slots[slot].options do
					assert(wanted[option.id] ~= nil, slot .. " unknown " .. option.id)
					assert(option.kit == "Dwarf" and #option.pieces == 0 and data.ON_FIGURE[slot], option.id)
					local text = s.loc.CATALOG[option.locKey]
					assert(text and text.en ~= "" and text.de ~= "", "missing text " .. option.locKey)
					-- Estimate as in LookCases: at most 7 px per character in a 140 px button.
					for _, name in { text.en, text.de } do
						assert((utf8.len(name) :: number) * 7 <= 136, "too long: " .. name)
					end
				end
			end
			check("kitSkin", manifest.skinTones)
			check("kitFace", manifest.slots.face.options)
			check("kitBeard", manifest.slots.beard.options)
			-- Cosmetic headgear is none and the topknot; helmets come only through items (KitHeadgear).
			local cosmetic = {}
			for id in manifest.slots.headgear.options do
				if table.find(s.headgear.ids(), id) == nil then
					cosmetic[id] = true
				end
			end
			check("kitHeadgear", cosmetic, "none")
			assert(cosmetic.dwarf_topknot and #slots.kitHeadgear.options == 2, "none and topknot only")
			local together = 0
			for _, id in s.headgear.ids() do
				assert(manifest.slots.headgear.options[id] ~= nil and cosmetic[id] == nil, "equipment " .. id)
				together += 1
			end
			for _ in cosmetic do
				together += 1
			end
			local manifestCount = 0
			for _ in manifest.slots.headgear.options do
				manifestCount += 1
			end
			assert(together == manifestCount, "cosmetic plus equipment ids equal the manifest options")
			check("kitOutfit", manifest.slots.outfit.options)
			for i, name in manifest.slots.outfit.order do
				assert(slots.kitOutfit.options[i].id == name, "outfit order " .. name)
			end
			for _, option in slots.kitHairColor.options do
				local found = false
				for _, preset in manifest.presets do
					found = found
						or (same(preset.hair, option.hair) and same(preset.hairSide, option.hairSide))
				end
				assert(found, "hair pair of " .. option.id)
			end
			local default, forge = data.kitChoice("Dwarf", nil), manifest.presets[1]
			for _, key in { "outfit", "face", "beard", "headgear", "skinTone" } do
				assert(default[key] == forge[key], key)
			end
			assert(same(default.hair, forge.hair) and same(default.hairSide, forge.hairSide), "hair")
			assert(data.kitChoice("Orc", nil) == nil, "no orc kit")
		end,
	},
	{
		name = "human clothes: every worn item is an armor item of its slot and plans on both bodies; the rest is underwear",
		run = function(s)
			local data, clothes = s.data, s.clothes
			local none = { headgear = "none", outfit = "none", legs = "none", footwear = "none" }
			assert(clothes.choice("Dwarf", nil, { head = "IronHelm" }) == nil, "dwarf")
			assert(clothes.choice("Orc", nil, {}) == nil, "orc")
			for body, manifest in { m = s.humans.human_m.manifest, f = s.humans.human_f.manifest } :: any do
				-- The layers of a plan for these worn items; raises when KitRules rejects an id.
				local function plan(worn: any): (any, any)
					local choice = data.kitChoice("Human", { kitBody = body })
					local wear = clothes.choice("Human", body, worn)
					for slot, option in wear do
						assert(manifest.slots[slot].options[option], `{body} {slot}: no option {option}`)
						choice[slot] = option
					end
					local keys = {}
					for _, layer in s.rules.plan(manifest, choice).layers do
						assert(#layer.rgb == 3, layer.key)
						keys[layer.key] = true
					end
					return wear, keys
				end
				assert(clothes.same(plan({}), none), "nothing worn")
				local other = { hands = "LeatherGloves", offhand = "WoodenShield", chest = "Nope", head = 5 }
				assert(clothes.same(plan(other), none), "items without clothes")
				local full = {}
				for slot, items in clothes.BY_SLOT do
					local kitSlot = clothes.KIT_SLOTS[slot]
					for itemId in items do
						assert(s.items[itemId].equipSlot == slot, itemId .. ": slot")
						local wear, keys = plan({ [slot] = itemId })
						assert(wear[kitSlot] ~= "none", itemId .. ": shows")
						for _, key in manifest.slots[kitSlot].options[wear[kitSlot]].meshes do
							assert(keys[key], `{body} {itemId}: mesh {key}`)
						end
						full[slot] = itemId
					end
				end
				plan(full)
			end
			-- Every head, chest, legs and feet armor of the game shows on the figure.
			for itemId, item in s.items do
				local items = item.Type == "Armor" and clothes.BY_SLOT[item.equipSlot]
				assert(not items or items[itemId], itemId .. " has no clothes")
			end
			assert(
				clothes.BY_SLOT.head.LeatherCap == "cap" and clothes.BY_SLOT.head.IronHelm == "kettle",
				"head"
			)
		end,
	},
	{
		name = "human looks: every option is an id of its body's manifest, translated, and plans without clothes",
		run = function(s)
			local data, slots = s.data, s.data.RACES.Human
			local bodies: any = { m = s.humans.human_m.manifest, f = s.humans.human_f.manifest }
			local wantedOf: any = { kitFace = "face", kitHair = "hairstyle", kitBeard = "beard" }
			local keyOf: any =
				{ kitSkin = "skinTone", kitFace = "face", kitHair = "hairstyle", kitBeard = "beard" }
			for slot, entry in slots do
				if not data.ON_FIGURE[slot] then
					continue
				end
				for _, option in entry.options do
					assert(option.kit == "Human" and #option.pieces == 0, option.id)
					assert(option.body == nil or bodies[option.body], option.id .. ": body")
					local text = s.loc.CATALOG[option.locKey]
					for _, name in { text.en, text.de } do
						assert(name ~= "" and (utf8.len(name) :: number) * 7 <= 136, "text: " .. name)
					end
				end
			end
			for body, manifest in bodies do
				for slot, name in wantedOf do
					local options, wanted = data.optionsFor("Human", slot, body), manifest.slots[name]
					local count = 0
					for _ in if wanted then wanted.options else {} do
						count += 1
					end
					assert(#options == count, `{body} {slot}: {#options} of {count}`)
					for _, option in options do
						assert(wanted.options[option.id], `{body} {slot}: unknown {option.id}`)
					end
					assert(wanted == nil or options[1].id == wanted.default, `{body} {slot}: default first`)
				end
				local tones = 0
				for _ in manifest.skinTones do
					tones += 1
				end
				assert(#slots.kitSkin.options == tones, body .. ": tones")
				for slot in slots do
					if not data.ON_FIGURE[slot] or slot == "kitBody" then
						continue
					end
					for _, option in data.optionsFor("Human", slot, body) do
						local choice = data.kitChoice("Human", { kitBody = body, [slot] = option.id })
						assert(choice.body == body, "body")
						assert(keyOf[slot] == nil or choice[keyOf[slot]] == option.id, option.id .. " chosen")
						assert(manifest.skinTones[choice.skinTone], choice.skinTone)
						for _, name in { "headgear", "outfit", "legs", "shins", "footwear" } do
							assert(choice[name] == "none" and manifest.slots[name].options.none, name)
						end
						local worn = {}
						for _, layer in s.rules.plan(manifest, choice).layers do
							worn[layer.key] = true
							assert(#layer.rgb == 3, layer.key)
						end
						for _, key in manifest.bodyVariants.base do
							assert(worn[key], "underwear base: " .. key)
						end
						for _, key in manifest.slots.hairstyle.options[choice.hairstyle].meshes do
							assert(worn[key], "hair: " .. key)
						end
					end
				end
			end
			for _, option in slots.kitHairColor.options do
				local found = false
				for _, manifest in bodies do
					for _, preset in manifest.presets do
						found = found
							or (same(preset.hair, option.hair) and same(preset.hairSide, option.hairSide))
					end
				end
				assert(found, "hair colour of " .. option.id)
			end
		end,
	},
	{
		name = "human looks: ids of the other body fall back to the default of the worn one; unknown ones too",
		run = function(s)
			local data = s.data
			local man: any =
				{ kitFace = "human_m_veteran", kitHair = "human_m_swept", kitBeard = "human_m_beard_long" }
			local woman: any = { kitBody = "f", kitFace = "human_f_browcut", kitHair = "human_f_bun" }
			local own: any = data.kitChoice("Human", man)
			assert(
				own.body == "m" and own.face == "human_m_veteran" and own.beard == "human_m_beard_long",
				"man"
			)
			man.kitBody = "f"
			local choice: any = data.kitChoice("Human", man)
			assert(
				choice.face == "human_f_plain" and choice.hairstyle == "human_f_braids",
				"woman's defaults"
			)
			assert(choice.beard == nil and data.current("Human", "kitBeard", man) == nil, "no beard")
			assert(#data.optionsFor("Human", "kitBeard", "f") == 0, "no beard slot")
			s.rules.plan(s.humans.human_f.manifest, choice)
			assert(data.kitChoice("Human", woman).face == "human_f_browcut", "woman")
			woman.kitBody = "m"
			local back: any = data.kitChoice("Human", woman)
			assert(back.face == "human_m_plain" and back.beard == "human_m_beard_boxed", "man's defaults")
			s.rules.plan(s.humans.human_m.manifest, back)
			local odd: any =
				data.kitChoice("Human", { kitBody = "x", kitSkin = "dwarf_tan", kitHairColor = "nope" })
			assert(odd.body == "m" and odd.skinTone == "human_fair" and odd.hair[1] == 78, "unknown")
			assert(data.body("Dwarf", { kitBody = "f" }) == nil, "dwarfs have one body")
			assert(data.kitChoice("Dwarf", { kitBody = "f" }).body == nil, "dwarf choice")
		end,
	},
	{
		name = "kit rules: the generated human manifests are usable",
		run = function(s)
			for race, human in s.humans do
				local manifest = human.manifest
				assert(manifest.race == race, "race of " .. race)
				local problems = s.rules.problems(manifest)
				assert(#problems == 0, `{race}: {table.concat(problems, "; ")}`)
				assert(
					(manifest.slots.beard ~= nil) == (race == "human_m"),
					race .. ": only men have a beard slot"
				)
				-- plan() reads only meshes of face and outfit: a colourway there would never be worn
				for _, slot in { "face", "outfit" } do
					for id, option in manifest.slots[slot].options do
						assert(option.colourway == nil, `{race}: {slot} {id} has a colourway`)
					end
				end
				for name, slot in manifest.slots do
					assert(slot.options[slot.default] ~= nil, `{race}: default of {name}`)
					for _, id in slot.order do
						assert(slot.options[id] ~= nil, `{race}: {name} lists {id}`)
					end
				end
			end
		end,
	},
	{
		name = "kit rules: every human preset plans to the figure of its spec recipe",
		run = function(s)
			for race, human in s.humans do
				local manifest = human.manifest
				local recipes = {}
				for _, recipe in human.spec.recipes do
					recipes[recipe.id] = recipe
				end
				assert(#manifest.presets == #human.spec.recipes, race .. ": all presets")
				local used: { [string]: boolean } = {}
				for _, preset in manifest.presets do
					for name in manifest.slots do
						assert(
							manifest.slots[name].options[preset[name]],
							`{preset.id}: {name} {preset[name]}`
						)
					end
					local plan = s.rules.plan(manifest, preset)
					local tone = manifest.skinTones[preset.skinTone]
					local tints = {
						skin = tone.skin,
						skinShade = tone.skinShade,
						hair = preset.hair,
						hairSide = preset.hairSide,
					}
					local triangles: { [string]: number } = {}
					local seen: { [string]: boolean } = {}
					for _, layer in plan.layers do
						assert(not seen[layer.key], `{preset.id}: {layer.key} twice`)
						seen[layer.key], used[layer.key] = true, true
						local mesh = manifest.meshes[layer.key]
						triangles[layer.part] = (triangles[layer.part] or 0) + mesh.triangles
						local want = if mesh.tint then tints[mesh.tint] else WHITE
						assert(table.concat(layer.rgb, ",") == table.concat(want, ","), `{layer.key}: colour`)
					end
					-- the exporter compared the same parts with the baked preset, triangle by triangle
					for part, count in recipes[preset.id].trianglesByPart do
						assert(triangles[part] == count, `{preset.id} {part}: {triangles[part]} of {count}`)
					end
					assert(
						plan.hipHeight == manifest.slots.footwear.options[preset.footwear].hipHeight,
						preset.id .. ": hip height"
					)
				end
				-- what no preset shows still has to be reachable: shirt or trousers alone, hair under no hat
				local bare = table.clone(manifest.presets[1])
				for _, pair in { { "wayfarer", "none" }, { "none", "trousers" } } do
					bare.outfit, bare.legs = pair[1], pair[2]
					for _, layer in s.rules.plan(manifest, bare).layers do
						used[layer.key] = true
					end
				end
				for id in manifest.slots.hairstyle.options do
					bare.hairstyle, bare.headgear = id, "none"
					for _, layer in s.rules.plan(manifest, bare).layers do
						used[layer.key] = true
					end
				end
				for key in manifest.meshes do
					assert(used[key], `{race}: {key} is never worn`)
				end
			end
		end,
	},
}

return cases
