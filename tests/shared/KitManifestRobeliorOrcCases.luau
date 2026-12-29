--!strict
-- The generated src/server/KitManifestRobeliorOrc.luau: a usable kit whose first preset is the ready-made orc figure. Colours are compared
-- by the exporter (export_robelior_race_kit.py --figure), not here: the manifest holds only the tints.
-- Subject: { rules, manifest, figure = race robelior_orc of RobeliorRaceFigureManifest, source }.
type Case = { name: string, run: (any) -> () }

local GARMENTS = { "outfit", "legs", "footwear", "shoulders", "belt", "bracers" }
local FIGURE_TRIANGLES = 135392 -- assets/characters/race-figures/robelior_figure_orc-v1-20261228.json
local MAX_TRIANGLES, MAX_HAIR, MAX_NAME, MAX_SOURCE = 20000, 12000, 63, 200000

-- Grows the box of a part ({ low, high } per axis) by one mesh.
local function grow(boxes: any, part: string, offset: { number }, size: { number })
	local box = boxes[part]
		or { { math.huge, -math.huge }, { math.huge, -math.huge }, { math.huge, -math.huge } }
	boxes[part] = box
	for axis = 1, 3 do
		box[axis][1] = math.min(box[axis][1], offset[axis] - size[axis] / 2)
		box[axis][2] = math.max(box[axis][2], offset[axis] + size[axis] / 2)
	end
end

local function wears(plan: any, slot: string): boolean
	for _, layer in plan.layers do
		if layer.slot == slot then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "orc kit: usable manifest; names, tints and triangle limits hold; every mesh belongs to an option",
		run = function(s)
			local kit = s.manifest
			local problems = s.rules.problems(kit)
			assert(#problems == 0, table.concat(problems, "; "))
			assert(kit.race == "robelior_orc", "race")
			assert(#s.source < MAX_SOURCE, "Script.Source limit")
			assert(type(kit.assetId) == "number" and type(kit.mouthAssetId) == "number", "asset ids")
			local used: { [string]: boolean } = {}
			for _, variant in { "base", "shirt", "trousers", "shirt_trousers" } do
				for _, key in kit.bodyVariants[variant] do
					used[key] = true
				end
				assert(
					#kit.bodyVariants[variant] == #kit.bodyVariants.base,
					"the whole body under every garment"
				)
			end
			for name, slot in kit.slots do
				assert(slot.default == kit.presets[1][name], name .. ": default of the first preset")
				for _, id in slot.order do
					for _, key in slot.options[id].meshes do
						used[key] = true
					end
				end
			end
			for key, mesh in kit.meshes do
				local slot, option, part, kind = string.match(key, "^(%a+)__([%w_]+)__(%a+)__(%a+)$")
				assert(slot and option and #key <= MAX_NAME, key .. ": name")
				assert(part == mesh.part and kind == mesh.kind, key .. ": part or kind")
				assert((kind == "fixed") == (mesh.tint == nil), key .. ": tint")
				local limit = if slot == "hairstyle" or slot == "beard" then MAX_HAIR else MAX_TRIANGLES
				assert(mesh.triangles > 0 and mesh.triangles < limit, `{key}: {mesh.triangles} triangles`)
				assert(used[key], key .. ": never worn")
			end
		end,
	},
	{
		name = "orc kit: the first preset is the ready-made figure: body, hip height, triangles and bounds per part",
		run = function(s)
			local kit, figure = s.manifest, s.figure.presets[1]
			local plan = s.rules.plan(kit, kit.presets[1])
			assert(plan.hipHeight == figure.hipHeight, "hip height in boots")
			for part, body in s.figure.body do
				for axis = 1, 3 do
					assert(plan.parts[part].size[axis] == body.size[axis], part .. ": size")
				end
				for name, position in body.attachments do
					local own = plan.parts[part].attachments[name]
					assert(own, `{part}: {name}`)
					for axis = 1, 3 do
						assert(math.abs(own[axis] - position[axis]) < 1e-6, `{part}: {name}`)
					end
				end
			end
			local boxes: any, wanted: any, triangles = {}, {}, 0
			for _, layer in plan.layers do
				grow(boxes, layer.part, layer.offset, layer.size)
				triangles += kit.meshes[layer.key].triangles
			end
			for key, spec in figure.mesh do
				grow(wanted, string.gsub(key, "__%d$", ""), spec[1], spec[2]) -- Head__2 is a second piece of Head
			end
			assert(triangles == FIGURE_TRIANGLES, `{triangles} triangles`)
			for part, box in wanted do
				for axis = 1, 3 do
					for side = 1, 2 do
						local gap = math.abs(boxes[part][axis][side] - box[axis][side])
						assert(gap < 1e-3, `{part}: bounds differ by {gap}`)
					end
				end
			end
		end,
	},
	{
		name = "orc kit: every option plans; each garment can be taken off alone; bare feet stand on the floor",
		run = function(s)
			local kit = s.manifest
			local first = kit.presets[1]
			for name, slot in kit.slots do
				for _, id in slot.order do
					local choice = table.clone(first)
					choice[name] = id
					local plan = s.rules.plan(kit, choice)
					if name ~= "face" then
						assert(wears(plan, name) == (id ~= "none"), `{name}: {id}`)
					end
				end
			end
			local bare = table.clone(first)
			for _, name in GARMENTS do
				assert(first[name] ~= "none", name .. ": worn by default")
				bare[name] = "none"
			end
			local plan = s.rules.plan(kit, bare)
			local root = kit.body.LowerTorso.attachments.RootRigAttachment[2]
			-- the foot centre under the root joint, down the joints of the left leg
			local y = plan.hipHeight - root
			for _, joint in
				{
					{ "LeftHip", "LowerTorso", "LeftUpperLeg" },
					{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg" },
					{ "LeftAnkle", "LeftLowerLeg", "LeftFoot" },
				}
			do
				local name = joint[1] .. "RigAttachment"
				y += kit.body[joint[2]].attachments[name][2] - kit.body[joint[3]].attachments[name][2]
			end
			local foot = kit.meshes.body__base__LeftFoot__skin
			local sole = y + foot.offset[2] - foot.size[2] / 2
			assert(math.abs(sole) < 1e-3, `bare sole at {sole}`)
		end,
	},
}

return cases
