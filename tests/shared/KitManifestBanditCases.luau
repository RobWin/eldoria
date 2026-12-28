--!strict
-- The generated src/server/KitManifestBandit.luau: every slot, also those KitRules.problems does not look at.
-- Subject: { rules, manifest }. Which meshes the GLB holds is checked by tools/gen/characters/export_bandit_kit.py.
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
local CHOSEN = { "face", "beard", "hairstyle", "headgear", "outfit", "legs", "shins", "footwear" }
local MAX_TRIANGLES = 20000

local function count(t: any): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function problems(manifest: any): { string }
	local found: { string } = {}
	local used: { [string]: boolean } = {}
	local function listed(keys: any, slot: string, where: string)
		if type(keys) ~= "table" then
			table.insert(found, `{where}: no mesh list`)
			return
		end
		local seen: { [string]: boolean } = {}
		for _, key in keys do
			if manifest.meshes[key] == nil then
				table.insert(found, `{where}: mesh {key} is missing`)
			end
			if string.split(key, "__")[1] ~= slot then
				table.insert(found, `{where}: mesh {key} is of another slot`)
			end
			if seen[key] then
				table.insert(found, `{where}: mesh {key} twice`)
			end
			seen[key], used[key] = true, true
		end
	end
	listed(manifest.slots.body.meshes, "body", "body")
	for _, name in CHOSEN do
		local slot = manifest.slots[name]
		if type(slot) ~= "table" then
			table.insert(found, `slot {name} is missing`)
			continue
		end
		for id, option in slot.options do
			listed(option.meshes, name, `{name}.{id}`)
			if (#option.meshes == 0) ~= (id == "none") then
				table.insert(found, `{name}.{id}: only "none" wears nothing`)
			end
		end
		for _, id in slot.order do
			if slot.options[id] == nil then
				table.insert(found, `{name}: order names {id}`)
			end
		end
		if not table.find(slot.order, slot.default) then
			table.insert(found, `{name}: default {slot.default} is not in order`)
		end
	end
	for key in manifest.meshes do
		if not used[key] then
			table.insert(found, `{key}: no option wears it`)
		end
	end
	return found
end

local function conflicting(manifest: any, choice: any): boolean
	for _, pair in manifest.conflicts do
		local all = true
		for slot, id in pair do
			all = all and choice[slot] == id
		end
		if all then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "bandit kit: usable for KitRules, and every slot lists existing meshes that all are worn",
		run = function(s)
			local ruled = s.rules.problems(s.manifest)
			assert(#ruled == 0, table.concat(ruled, "\n"))
			local found = problems(s.manifest)
			assert(#found == 0, table.concat(found, "\n"))
		end,
	},
	{
		name = "bandit kit: a missing mesh is noticed in every slot",
		run = function(s)
			for _, name in CHOSEN do
				local slot = s.manifest.slots[name]
				for id, option in slot.options do
					local key = option.meshes[1]
					if key == nil then
						continue
					end
					local broken = table.clone(s.manifest)
					broken.meshes = table.clone(s.manifest.meshes)
					broken.meshes[key] = nil
					local text = table.concat(problems(broken), "\n")
					assert(string.find(text, `{name}.{id}: mesh {key} is missing`, 1, true), `{name}.{id}`)
				end
			end
		end,
	},
	{
		name = "bandit kit: mesh names, kinds, tints, sizes and triangles",
		run = function(s)
			local most, worst = 0, ""
			for key, mesh in s.manifest.meshes do
				local fields = string.split(key, "__")
				assert(#fields == 4, key)
				assert(fields[3] == mesh.part and table.find(PARTS, mesh.part), key .. ": part")
				assert(fields[4] == mesh.kind, key .. ": kind")
				if mesh.kind == "skin" then
					local shade = string.sub(fields[2], -6) == ".shade"
					assert(mesh.tint == if shade then "skinShade" else "skin", key .. ": tint")
				elseif mesh.kind == "hair" then
					assert(mesh.tint == "hair", key .. ": tint")
				else
					assert(mesh.kind == "fixed" and mesh.tint == nil, key .. ": tint")
				end
				for axis = 1, 3 do
					assert(mesh.size[axis] > 0 and mesh.size[axis] < 5, key .. ": size")
					assert(math.abs(mesh.offset[axis]) < 3, key .. ": offset")
				end
				assert(mesh.triangles > 0 and mesh.triangles <= MAX_TRIANGLES, key .. ": triangles")
				if mesh.triangles > most then
					most, worst = mesh.triangles, key
				end
			end
			assert(s.manifest.triangleMax.triangles == most, `triangleMax is not {most}`)
			assert(s.manifest.meshes[s.manifest.triangleMax.mesh].triangles == most, worst)
		end,
	},
	{
		name = "bandit kit: the body has all parts and joints, and the names FigureLibrary.buildKit asks for",
		run = function(s)
			local manifest = s.manifest
			assert(count(manifest.body) == #PARTS, "parts")
			local joints: { [string]: number } = {}
			for _, part in PARTS do
				assert(#manifest.body[part].size == 3, part)
				for name in manifest.body[part].attachments do
					if string.find(name, "RigAttachment", 1, true) then
						joints[name] = (joints[name] or 0) + 1
					end
				end
				if part ~= "Head" then
					local key = `body__{manifest.race}__{part}__skin`
					assert(manifest.meshes[key] and table.find(manifest.slots.body.meshes, key), key)
				end
			end
			assert(count(joints) == 15, "rig attachments")
			for name, n in joints do
				assert(n == if name == "RootRigAttachment" then 1 else 2, name)
			end
			assert(manifest.meshes[`face__{manifest.slots.face.default}__Head__skin`], "default face")
		end,
	},
	{
		name = "bandit kit: soles raise the hip, bare feet stand as the outfits say",
		run = function(s)
			local slots = s.manifest.slots
			local bare = slots.footwear.options.none.hipHeight
			for id, outfit in slots.outfit.options do
				assert(outfit.hipHeight == bare, id)
			end
			for id, option in slots.footwear.options do
				assert(option.hipHeight >= bare and option.hipHeight < bare + 0.2, id)
				assert((option.hipHeight > bare) == (id ~= "none"), id)
			end
		end,
	},
	{
		name = "bandit kit: conflicts name real options and leave every option wearable",
		run = function(s)
			local slots = s.manifest.slots
			for _, pair in s.manifest.conflicts do
				assert(count(pair) == 2, "a conflict is a pair")
				for slot, id in pair do
					assert(slots[slot].options[id] and id ~= "none", `{slot}.{id}`)
				end
				assert(conflicting(s.manifest, pair), "conflicting")
			end
			for _, slot in { "beard", "shins", "footwear" } do
				assert(table.find(slots[slot].order, "none"), slot .. ": none avoids any conflict")
			end
			assert(not table.find(slots.outfit.order, "none"), "a random bandit wears an outfit")
			assert(not table.find(slots.legs.order, "none"), "a random bandit wears trousers")
		end,
	},
	{
		name = "bandit kit: presets are allowed mixes and can be planned",
		run = function(s)
			local manifest = s.manifest
			assert(#manifest.presets == 8, "presets")
			local ids: { [string]: boolean } = {}
			for _, preset in manifest.presets do
				assert(not ids[preset.id], preset.id)
				ids[preset.id] = true
				for _, name in CHOSEN do
					assert(table.find(manifest.slots[name].order, preset[name]), `{preset.id}: {name}`)
				end
				assert(not conflicting(manifest, preset), preset.id)
				assert(manifest.skinTones[preset.skinTone], preset.id .. ": skin tone")
				assert(#preset.hair == 3 and #preset.hairSide == 3, preset.id .. ": hair")
				local plan = s.rules.plan(manifest, preset)
				assert(count(plan.parts) == #PARTS and #plan.layers > 17, preset.id)
				for _, layer in plan.layers do
					assert(#layer.rgb == 3, `{preset.id}: {layer.key} has no colour`)
				end
			end
		end,
	},
}

return cases
