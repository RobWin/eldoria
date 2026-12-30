--!strict
-- The generated src/server/KitManifestRobeliorHumanM.luau (base), KitManifestRobeliorHumanMKnight.luau (fit references) and
-- KitManifestRobeliorHumanMLeather.luau (leather armour). Subject: { rules, base, knight, leather }. The GLBs are checked by
-- their exporters (tools/gen/characters/export_robelior_kit.py, export_robelior_leather.py) and
-- tests/robelior-human-kit.test.mjs.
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
local KINDS = { skin = true, hair = true, fixed = true }
local MAX_TRIANGLES, MAX_NAME = 20000, 63

local function count(t: any): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local cases: { Case } = {
	{
		name = "the base fragment is a usable kit manifest",
		run = function(s)
			local problems = s.rules.problems(s.base)
			assert(#problems == 0, table.concat(problems, "; "))
			assert(
				s.base.race == "robelior_human_m" and s.base.glb == "kit_robelior_human_m_base.glb",
				"race or glb"
			)
			for _, part in PARTS do
				assert(s.base.body[part], `no body part {part}`)
			end
			assert(
				s.base.slots.outfit.options.none.hipHeight > 1
					and s.base.slots.outfit.options.none.hipHeight < 3,
				"hip height"
			)
		end,
	},
	{
		name = "mesh names, kinds and triangle caps hold in all fragments, no key is in two",
		run = function(s)
			for _, manifest in { s.base, s.knight, s.leather } do
				for key, mesh in manifest.meshes do
					assert(#key <= MAX_NAME, `{key}: name too long`)
					local slot, option, part, kind = string.match(key, "^(%a+)__([%w_]+)__(%a+)__(%a+)$")
					assert(slot and option and part and kind, `{key}: not slot__option__Part__kind`)
					assert(
						part == mesh.part and kind == mesh.kind and KINDS[kind],
						`{key}: part or kind differs from the name`
					)
					assert(table.find(PARTS, part), `{key}: unknown part`)
					assert(
						mesh.triangles > 0 and mesh.triangles < MAX_TRIANGLES,
						`{key}: {mesh.triangles} triangles`
					)
					assert((kind == "fixed") == (mesh.tint == nil), `{key}: tint and kind disagree`)
				end
			end
			for key in s.knight.meshes do
				assert(s.base.meshes[key] == nil, `{key} is in both fragments`)
			end
			for key in s.leather.meshes do
				assert(s.base.meshes[key] == nil and s.knight.meshes[key] == nil, `{key} is in two fragments`)
			end
			assert(count(s.base.meshes) > 20 and count(s.knight.meshes) > 20, "mesh counts")
		end,
	},
	{
		name = "buildKit needs these meshes: arms, a foot and the default face skin",
		run = function(s)
			for _, key in
				{
					"body__base__LeftUpperArm__skin",
					"body__base__RightUpperArm__skin",
					"body__base__LeftFoot__skin",
					`face__{s.base.slots.face.default}__Head__skin`,
				}
			do
				assert(s.base.meshes[key], `{key} is missing`)
			end
			for variant, keys in s.base.bodyVariants do
				for _, key in keys do
					assert(s.base.meshes[key], `{variant}: {key}`)
				end
			end
		end,
	},
	{
		name = "every preset plans with all parts covered and each mesh once",
		run = function(s)
			assert(#s.base.presets >= 4, "presets")
			for _, preset in s.base.presets do
				local plan = s.rules.plan(s.base, preset)
				assert(plan.hipHeight > 0, "hip height")
				local covered, seen = {}, {}
				for _, layer in plan.layers do
					assert(not seen[layer.key], `{preset.id}: {layer.key} twice`)
					seen[layer.key], covered[layer.part] = true, true
					assert(#layer.rgb == 3, "colour")
				end
				for _, part in PARTS do
					assert(covered[part], `{preset.id}: nothing on {part}`)
				end
			end
		end,
	},
	{
		name = "knight slots list only meshes of the knight fragment, bare and boot hip heights agree",
		run = function(s)
			for slot, data in s.knight.slots do
				for id, option in data.options do
					for _, list in { option.meshes or {}, option.colourway or {} } do
						for _, key in list do
							assert(s.knight.meshes[key], `{slot}.{id}: {key} is not in the knight fragment`)
						end
					end
				end
			end
			local boots = s.knight.slots.footwear.options.boots_leather.hipHeight
			assert(
				math.abs(boots - s.base.slots.outfit.options.none.hipHeight) < 0.01,
				"boots and bare feet need the same hip height"
			)
			assert(s.knight.slots.cape and s.knight.slots.shoulders and s.knight.slots.belt, "slots")
		end,
	},
	{
		name = "the leather armour has one option per slot, every mesh in one of them, and no shoulder pieces",
		run = function(s)
			local leather = s.leather
			assert(
				leather.race == "robelior_human_m_leather"
					and leather.glb == "kit_robelior_human_m_leather.glb",
				"race or glb"
			)
			assert(count(leather.slots) == 6 and leather.slots.shoulders == nil, "slots")
			local listed: { [string]: boolean } = {}
			for slot, data in leather.slots do
				assert(count(data.options) == 1 and data.options[data.default], `{slot}: one option`)
				local option = data.options[data.default]
				for _, list in { option.meshes or {}, option.colourway or {} } do
					for _, key in list do
						assert(leather.meshes[key] and not listed[key], `{slot}: {key}`)
						listed[key] = true
					end
				end
			end
			assert(count(listed) == count(leather.meshes), "a mesh in no slot")
			assert(leather.slots.outfit.default == "leather", "the outfit id FigureLibrary merges")
			assert(
				math.abs(
					leather.slots.outfit.options.leather.hipHeight
						- s.base.slots.outfit.options.none.hipHeight
				) < 0.01,
				"hip height"
			)
		end,
	},
}

return cases
