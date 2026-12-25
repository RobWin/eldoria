--!strict
--[[
	Eldoria - rules of a modular character kit (ModuleScript, pure): no services, no Instances. FigureLibrary builds
	the meshes; this decides which of them a choice wears and in which colour (KitManifest shape).

	  KitRules.problems(manifest)     -> { string }, empty when the manifest is usable
	  KitRules.plan(manifest, choice) -> { hipHeight, hideBody, parts, layers = { {part,key,offset,size,rgb,slot?} } }

	choice = { skinTone, face, beard, headgear, outfit, hair = rgb, hairSide = rgb }, the shape of a manifest preset.
	plan() expects a manifest without problems and a choice of its ids (LookData.kitChoice).
]]

local KitRules = {}

KitRules.TINTS = { skin = true, skinShade = true, hair = true, hairSide = true }
-- Slots whose chosen option brings meshes; "hair" of the manifest is part of headgear.
local CHOSEN = { "face", "beard", "headgear", "outfit" }

-- The fixed colourway of a beard or headgear under this outfit, else the one of its default outfit.
local function colourway(option: any, outfit: string): { string }
	local byOutfit = option.byOutfit
	if not byOutfit then
		return {}
	end
	return byOutfit[outfit] or (option.defaultOutfit and byOutfit[option.defaultOutfit]) or {}
end

function KitRules.problems(manifest: any): { string }
	if
		type(manifest) ~= "table"
		or type(manifest.body) ~= "table"
		or type(manifest.meshes) ~= "table"
		or type(manifest.slots) ~= "table"
		or type(manifest.skinTones) ~= "table"
	then
		return { "manifest has no body, meshes, slots or skin tones" }
	end
	local problems: { string } = {}
	local slots = manifest.slots
	for _, name in { "body", "face", "beard", "headgear", "outfit" } do
		if type(slots[name]) ~= "table" then
			return { `slot {name} is missing` }
		end
	end
	local function listed(keys: any, where: string)
		for _, key in keys or {} do
			if manifest.meshes[key] == nil then
				table.insert(problems, `{where}: mesh {key} is missing`)
			end
		end
	end
	listed(slots.body.meshes, "body")
	local outfits = slots.outfit.options
	for _, name in CHOSEN do
		for id, option in slots[name].options do
			listed(option.meshes, id)
			for _, keys in option.byOutfit or {} do
				listed(keys, id)
			end
			local fallback = option.defaultOutfit
			if
				fallback ~= nil and not (outfits[fallback] and option.byOutfit and option.byOutfit[fallback])
			then
				table.insert(problems, `{id}: defaultOutfit {fallback} does not resolve`)
			end
		end
	end
	for id, outfit in outfits do
		listed(outfit.replacesBody, id)
		if type(outfit.hipHeight) ~= "number" or not (outfit.hipHeight > 0 and outfit.hipHeight < 20) then
			table.insert(problems, `{id}: bad hipHeight`)
		end
	end
	for key, mesh in manifest.meshes do
		if manifest.body[mesh.part] == nil then
			table.insert(problems, `{key}: part {mesh.part} is not in the body`)
		end
		if mesh.tint ~= nil and not KitRules.TINTS[mesh.tint] then
			table.insert(problems, `{key}: unknown tint {mesh.tint}`)
		end
	end
	return problems
end

function KitRules.plan(manifest: any, choice: any): any
	local slots = manifest.slots
	local outfit = slots.outfit.options[choice.outfit]
	local tone = manifest.skinTones[choice.skinTone]
	local colours: { [string]: { number } } = {
		skin = tone.skin,
		skinShade = tone.skinShade,
		hair = choice.hair,
		hairSide = choice.hairSide,
	}
	local plan: any = { hipHeight = outfit.hipHeight, hideBody = true, parts = {}, layers = {} }
	for name, body in manifest.body do
		plan.parts[name] = { size = body.size, attachments = body.attachments }
	end
	local function add(keys: { string }, slot: string?)
		for _, key in keys do
			local mesh = manifest.meshes[key]
			table.insert(plan.layers, {
				part = mesh.part,
				key = key,
				offset = mesh.offset,
				size = mesh.size,
				rgb = if mesh.tint then colours[mesh.tint] else { 255, 255, 255 },
				slot = slot,
			})
		end
	end
	for _, key in slots.body.meshes do
		if not table.find(outfit.replacesBody or {}, key) then
			add({ key })
		end
	end
	add(slots.face.options[choice.face].meshes)
	for _, name in { "beard", "headgear" } do
		local option = slots[name].options[choice[name]]
		add(option.meshes, name)
		add(colourway(option, choice.outfit), name)
	end
	add(outfit.meshes)
	return plan
end

return KitRules
