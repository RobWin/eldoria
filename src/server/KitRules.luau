--!strict
--[[
	Eldoria - rules of a modular character kit (ModuleScript, pure): no services, no Instances. FigureLibrary builds
	the meshes; this decides which of them a choice wears and in which colour (KitManifest shape).

	  KitRules.problems(manifest)     -> { string }, empty when the manifest is usable
	  KitRules.plan(manifest, choice) -> { hipHeight, hideBody, parts, layers = { {part,key,offset,size,rgb,slot?} } }

	choice = { skinTone, face, beard, headgear, outfit, hair = rgb, hairSide = rgb }, the shape of a manifest preset.
	plan() expects a manifest without problems and a choice of its ids (LookData.kitChoice).

	Optional, so that a human kit fits the same format (a dwarf manifest without them plans as before):
	  - option.colourway: canonical colourway of any option, used when it has no byOutfit.
	  - manifest.bodyVariants { base, shirt, trousers, shirt_trousers }: body mesh lists replacing slots.body, picked by
	    whether choice.outfit and choice.legs are not "none" (nil counts as "none"); replacesBody filters them too.
	  - slots beard, legs, shins, footwear, shoulders, belt, bracers, hairstyle: nil choice key or "none" wears nothing. hairstyle is dropped while
	    choice.headgear is not "none"; slots.hair (headgear extra) and choice.hair (rgb) are unrelated to it.
	  - footwear option.hipHeight overrides the outfit's.
	  - option.cloth: a skinned mesh of its own asset in place of the option's rigid ones (shape: clothProblem of
	    FigureLibrary, which swaps it in when it is loaded; assetId 0 = not uploaded). Ignored here, never in `meshes`.
	Human choices add hairstyle, legs, shins and footwear; with bodyVariants the outfit slot needs a "none" option.
]]

local KitRules = {}

KitRules.TINTS = { skin = true, skinShade = true, hair = true, hairSide = true }
-- Slots whose chosen option brings meshes; "hair" of the manifest is part of headgear.
local GARMENTS = { "legs", "shins", "footwear", "shoulders", "belt", "bracers" } -- worn beside the outfit, all optional
local CHOSEN = { "face", "beard", "headgear", "outfit", "hairstyle", table.unpack(GARMENTS) }
local OPTIONAL = { beard = true, hairstyle = true }
local VARIANTS = { "base", "shirt", "trousers", "shirt_trousers" }

-- The fixed colourway of an option under this outfit, else the one of its default outfit; options without byOutfit
-- carry one canonical colourway.
local function colourway(option: any, outfit: string): { string }
	local byOutfit = option.byOutfit
	if not byOutfit then
		return option.colourway or {}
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
	local variants = manifest.bodyVariants
	for _, name in { "body", "face", "beard", "headgear", "outfit" } do
		local optional = OPTIONAL[name] or (name == "body" and variants ~= nil)
		if type(slots[name]) ~= "table" and not optional then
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
	if type(slots.body) == "table" then
		listed(slots.body.meshes, "body")
	end
	if variants ~= nil then
		if type(variants) ~= "table" then
			table.insert(problems, "bodyVariants is not a table")
		else
			for _, key in VARIANTS do
				if type(variants[key]) ~= "table" then
					table.insert(problems, `bodyVariants: variant {key} is missing`)
				else
					listed(variants[key], `bodyVariants.{key}`)
				end
			end
		end
	end
	local outfits = slots.outfit.options
	for _, name in CHOSEN do
		local slot = slots[name]
		if slot ~= nil and type(slot.options) ~= "table" then
			table.insert(problems, `slot {name} has no options`)
			slot = nil
		end
		for id, option in if slot then slot.options else {} do
			listed(option.meshes, id)
			listed(option.colourway, id)
			for _, keys in option.byOutfit or {} do
				listed(keys, id)
			end
			if name == "footwear" and option.hipHeight ~= nil then
				if
					type(option.hipHeight) ~= "number" or not (option.hipHeight > 0 and option.hipHeight < 20)
				then
					table.insert(problems, `{id}: bad hipHeight`)
				end
			end
			local fallback = option.defaultOutfit
			if
				fallback ~= nil and not (outfits[fallback] and option.byOutfit and option.byOutfit[fallback])
			then
				table.insert(problems, `{id}: defaultOutfit {fallback} does not resolve`)
			end
		end
	end
	if manifest.bodyVariants and not outfits.none then
		table.insert(problems, "bodyVariants needs an outfit option none")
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
	local outfit = slots.outfit.options[choice.outfit or "none"] -- nil is "none"
	local tone = manifest.skinTones[choice.skinTone]
	local colours: { [string]: { number } } = {
		skin = tone.skin,
		skinShade = tone.skinShade,
		hair = choice.hair,
		hairSide = choice.hairSide,
	}
	local footwear = if slots.footwear and choice.footwear
		then slots.footwear.options[choice.footwear]
		else nil
	local hipHeight = if footwear and footwear.hipHeight then footwear.hipHeight else outfit.hipHeight
	local plan: any = { hipHeight = hipHeight, hideBody = true, parts = {}, layers = {} }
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
	local bodyKeys = slots.body and slots.body.meshes
	if manifest.bodyVariants then
		local shirt = choice.outfit ~= nil and choice.outfit ~= "none"
		local trousers = choice.legs ~= nil and choice.legs ~= "none"
		local variant = if shirt
			then (if trousers then "shirt_trousers" else "shirt")
			elseif trousers then "trousers"
			else "base"
		bodyKeys = manifest.bodyVariants[variant]
	end
	for _, key in bodyKeys do
		if not table.find(outfit.replacesBody or {}, key) then
			add({ key })
		end
	end
	-- The option of an optional slot; nil key or "none" wears nothing.
	local function chosen(name: string): any
		local slot, id = slots[name], choice[name]
		if slot == nil or id == nil or id == "none" then
			return nil
		end
		return slot.options[id]
	end
	add(slots.face.options[choice.face].meshes)
	local covered = choice.headgear ~= nil and choice.headgear ~= "none"
	for _, name in { "hairstyle", "beard", "headgear" } do
		local option = chosen(name)
		if option and not (name == "hairstyle" and covered) then
			add(option.meshes, name)
			add(colourway(option, choice.outfit), name)
		end
	end
	add(outfit.meshes, "outfit")
	for _, name in GARMENTS do
		local option = chosen(name)
		if option then
			add(option.meshes, name)
			add(colourway(option, choice.outfit), name)
		end
	end
	return plan
end

return KitRules
