--!strict
-- The generated src/server/KitManifestLowpolyHumanM.luau: usable in place of KitManifestHumanM.
-- Subject: { rules, manifest, human = KitManifestHumanM, data = LookData }. The GLB is checked by its exporter
-- (tools/gen/characters/export_lowpoly_kit.py) and tests/lowpoly-kit.test.mjs.
type Case = { name: string, run: (any) -> () }

local PARTS = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}
local CLOTHES = { "headgear", "outfit", "legs", "shins", "footwear" }
local MAX_TRIANGLES, MAX_NAME = 20000, 63

local function keys(t: any): string
	local out = {}
	for key in t do
		table.insert(out, key)
	end
	table.sort(out)
	return table.concat(out, " ")
end

local function choiceOf(s: any, extra: any?): any
	local choice = s.data.kitChoice("Human", { kitBody = "m" })
	for key, value in extra or {} do
		choice[key] = value
	end
	return choice
end

-- Plans the choice; every part must be covered, no mesh worn twice, every layer coloured.
local function planned(s: any, choice: any, what: string): any
	local plan = s.rules.plan(s.manifest, choice)
	assert(plan.hipHeight > 0, what)
	local covered: { [string]: boolean }, seen: { [string]: boolean } = {}, {}
	for _, layer in plan.layers do
		assert(not seen[layer.key], `{what}: {layer.key} twice`)
		seen[layer.key], covered[layer.part] = true, true
		assert(type(layer.rgb) == "table" and #layer.rgb == 3, `{what}: {layer.key} has no colour`)
	end
	for _, part in PARTS do
		assert(covered[part], `{what}: nothing on {part}`)
		assert(plan.parts[part], `{what}: no part {part}`)
	end
	return plan
end

local cases: { Case } = {
	{
		name = "low-poly kit: usable for KitRules, with the slots, options, defaults and skin tones of the human kit",
		run = function(s)
			local found = s.rules.problems(s.manifest)
			assert(#found == 0, table.concat(found, "\n"))
			assert(keys(s.manifest.slots) == keys(s.human.slots), "slots")
			for name, slot in s.human.slots do
				local own = s.manifest.slots[name]
				assert(keys(own.options) == keys(slot.options), name)
				assert(table.concat(own.order, " ") == table.concat(slot.order, " "), name .. ": order")
				assert(own.default == slot.default, name .. ": default")
			end
			assert(keys(s.manifest.skinTones) == keys(s.human.skinTones), "skin tones")
			assert(keys(s.manifest.bodyVariants) == keys(s.human.bodyVariants), "body variants")
		end,
	},
	{
		name = "low-poly kit: mesh names, tints, sizes and triangles",
		run = function(s)
			local most = 0
			for key, mesh in s.manifest.meshes do
				local fields = string.split(key, "__")
				assert(#fields == 4 and #key <= MAX_NAME, key)
				assert(fields[3] == mesh.part and table.find(PARTS, mesh.part), key .. ": part")
				assert(fields[4] == mesh.kind, key .. ": kind")
				local tint: string? = nil
				if mesh.kind == "skin" then
					tint = if string.sub(fields[2], -6) == ".shade" then "skinShade" else "skin"
				elseif mesh.kind == "hair" then
					tint = if string.sub(fields[2], -5) == ".side" then "hairSide" else "hair"
				end
				assert(mesh.tint == tint, key .. ": tint")
				for axis = 1, 3 do
					assert(mesh.size[axis] > 0 and mesh.size[axis] < 5, key .. ": size")
					assert(math.abs(mesh.offset[axis]) < 1.5, key .. ": offset")
				end
				assert(mesh.triangles > 0 and mesh.triangles <= MAX_TRIANGLES, key .. ": triangles")
				most = math.max(most, mesh.triangles)
			end
			assert(s.manifest.triangleMax.triangles == most, `triangleMax is not {most}`)
		end,
	},
	{
		name = "low-poly kit: the meshes FigureLibrary.buildKit asks for, left on -X and the feet below",
		run = function(s)
			local meshes = s.manifest.meshes
			for _, part in { "LeftUpperArm", "RightUpperArm", "LeftFoot" } do
				assert(meshes[`body__base__{part}__skin`], part)
			end
			assert(meshes[`face__{s.manifest.slots.face.default}__Head__skin`], "face")
			-- the joints as buildRig puts them, from the attachments alone
			local body = s.manifest.body
			assert(body.UpperTorso.attachments.LeftShoulderRigAttachment[1] < 0, "left shoulder")
			assert(body.LeftHand.attachments.LeftGripAttachment[1] > 0, "the grip lies on the palm side")
			assert(body.RightHand.attachments.RightGripAttachment[1] < 0, "the grip lies on the palm side")
			for part in s.human.body do
				assert(keys(body[part].attachments) == keys(s.human.body[part].attachments), part)
			end
		end,
	},
	{
		name = "low-poly kit: hip height is the leg length minus the sole of what is worn",
		run = function(s)
			local body, meshes = s.manifest.body, s.manifest.meshes
			local function joint(part: string, name: string): number
				return body[part].attachments[name .. "RigAttachment"][2]
			end
			-- height of the foot part centre below the root joint
			local foot = joint("LowerTorso", "LeftHip")
				- joint("LeftUpperLeg", "LeftHip")
				+ joint("LeftUpperLeg", "LeftKnee")
				- joint("LeftLowerLeg", "LeftKnee")
				+ joint("LeftLowerLeg", "LeftAnkle")
				- joint("LeftFoot", "LeftAnkle")
				- joint("LowerTorso", "Root")
			local function sole(key: string): number
				return meshes[key].offset[2] - meshes[key].size[2] / 2
			end
			for id, option in s.manifest.slots.footwear.options do
				local key = if id == "none"
					then "body__base__LeftFoot__skin"
					else `footwear__{id}__LeftFoot__fixed`
				assert(math.abs(option.hipHeight + foot + sole(key)) < 0.002, `{id}: {option.hipHeight}`)
			end
			for id, option in s.manifest.slots.outfit.options do
				assert(option.hipHeight == s.manifest.slots.footwear.options.none.hipHeight, id)
			end
		end,
	},
	{
		name = "low-poly kit: every look option of the human man can be planned and covers all parts",
		run = function(s)
			local tried = 0
			for _, slot in { "kitSkin", "kitFace", "kitHair", "kitHairColor", "kitBeard" } do
				for _, option in s.data.optionsFor("Human", slot, "m") do
					planned(s, s.data.kitChoice("Human", { kitBody = "m", [slot] = option.id }), option.id)
					tried += 1
				end
			end
			assert(tried >= 20, `only {tried} options`)
		end,
	},
	{
		name = "low-poly kit: every clothing option brings meshes, in every body variant without gaps or doubles",
		run = function(s)
			local slots = s.manifest.slots
			for outfit in slots.outfit.options do
				for legs in slots.legs.options do
					planned(s, choiceOf(s, { outfit = outfit, legs = legs }), `{outfit} + {legs}`)
				end
			end
			local bare = #planned(s, choiceOf(s), "underwear").layers
			for _, slot in CLOTHES do
				for id in slots[slot].options do
					local plan = planned(s, choiceOf(s, { hairstyle = "none", [slot] = id }), `{slot}.{id}`)
					local worn = 0
					for _, layer in plan.layers do
						worn += if string.sub(layer.key, 1, #slot + #id + 2) == `{slot}__{id}` then 1 else 0
					end
					assert((worn > 0) == (id ~= "none"), `{slot}.{id}: {worn} meshes`)
				end
			end
			-- the equipment set of the game
			for _, helmet in { "human_m_cap", "human_m_kettle" } do
				local worn = { headgear = helmet, outfit = "trapper", legs = "trousers", footwear = "boots" }
				local plan = planned(s, choiceOf(s, worn), helmet)
				assert(#plan.layers >= bare, helmet)
				local hair = false
				for _, layer in plan.layers do
					hair = hair or layer.key == `headgear__{helmet}__Head__hair`
				end
				assert(hair, helmet .. ": no hair below the brim")
			end
			for _, preset in s.manifest.presets do
				planned(s, preset, preset.id)
			end
			for _, preset in s.human.presets do
				planned(s, preset, preset.id)
			end
		end,
	},
}

return cases
