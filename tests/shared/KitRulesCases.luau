--!strict
-- src/server/KitRules.luau over the generated KitManifest, and the kit slots of LookData against it.
-- Subject: { rules, manifest, data, loc }.
type Case = { name: string, run: (any) -> () }

local WHITE = { 255, 255, 255 }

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
			local total = 0
			for _, skin in ids("kitSkin") do
				for _, colour in ids("kitHairColor") do
					for _, face in ids("kitFace") do
						for _, headgear in ids("kitHeadgear") do
							for _, beard in ids("kitBeard") do
								for _, outfit in ids("kitOutfit") do
									local choice = data.kitChoice("Dwarf", {
										kitSkin = skin,
										kitHairColor = colour,
										kitFace = face,
										kitHeadgear = headgear,
										kitBeard = beard,
										kitOutfit = outfit,
									})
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
				for _, layer in s.rules.plan(s.manifest, data.kitChoice("Dwarf", chosen)).layers do
					table.insert(out, layer.key)
				end
				return table.concat(out, " ")
			end
			local function has(text: string, needle: string): boolean
				return string.find(text, needle, 1, true) ~= nil
			end
			local helm = keys({ kitHeadgear = "dwarf_helm", kitOutfit = "forgemaster" })
			assert(has(helm, "headgear__dwarf_helm.hearthguard__"), "default colourway")
			assert(not has(helm, "topknot"), "no topknot under the helm")
			local iron = keys({ kitHeadgear = "dwarf_helm", kitOutfit = "ironwatch" })
			assert(has(iron, "dwarf_helm.ironwatch") and not has(iron, "dwarf_helm.hearthguard"), "own")
			local cap = keys({ kitHeadgear = "miner_cap", kitOutfit = "elder" })
			assert(has(cap, "headgear__miner_cap__Head__fixed") and not has(cap, "topknot"), "cap")
			assert(not has(keys(nil), "headgear__"), "bare head by default")
			local beard = keys({ kitBeard = "dwarf_beard", kitOutfit = "forgemaster" })
			assert(has(beard, "dwarf_beard.hearthguard"), "beard default colourway")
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
			check("kitHeadgear", manifest.slots.headgear.options, "none")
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
}

return cases
