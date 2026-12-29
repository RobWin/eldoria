--!strict
-- Pure data, no requires: the shared own spell textures of every spell except ember_lance (whose own set stays in
-- SpellEmberDefs.ownTextures). Procedural, tintable white sprites of tools/gen/fx_spell_textures.py
-- (assets/textures/fx/spell_*.png), uploaded 2026-12-26 with the owner's approval; ids and SHA-256 in
-- assets/catalog/roblox-asset-ids.md. Keys are the file stems. A SEPARATE map: SpellEmberDefs.textures (built-in sprites)
-- and SpellEmberDefs.ownTextures (ember set) must not share a key with it (SpellEmberDefs.sharedProblems checks that).
-- A texture that fails to load is invisible, so key effects keep an engine-sprite layer underneath. Tint through the
-- emitter colour; an own texture needs brightness and rotation set explicitly (SpellEmberDefs.emitterProblems).
local SpellTextureDefs = {}

SpellTextureDefs.textures = table.freeze({
	spell_glow = "rbxassetid://104261109070072", -- soft round glow
	spell_arc_flipbook = "rbxassetid://117663143517098", -- arcing lightning flipbook, 4x4
	spell_frost_flipbook = "rbxassetid://98250511985517", -- frost crystals flipbook, 4x4
	spell_wisp_flipbook = "rbxassetid://130439470089137", -- drifting wisp flipbook, 4x4
	spell_splash_flipbook = "rbxassetid://70382506966022", -- water splash flipbook, 4x4
	spell_shard = "rbxassetid://92551373401512", -- shard
	spell_leaf = "rbxassetid://72023924449861", -- leaf
	spell_petal = "rbxassetid://107704404242979", -- petal
	spell_droplet = "rbxassetid://139341518724764", -- water droplet
	spell_crescent = "rbxassetid://88475850071797", -- moon crescent
	spell_star = "rbxassetid://89663575461649", -- star glint
	spell_spark = "rbxassetid://88619817988073", -- thin spark streak, vertical, head up
	spell_ring = "rbxassetid://119412576234431", -- shockwave ring
	spell_vine = "rbxassetid://101498965267773", -- vine strand
	spell_bark = "rbxassetid://74984069640230", -- bark chip
	spell_rune_frost = "rbxassetid://135935489300307", -- frost rune circle
	spell_rune_nature = "rbxassetid://97279089847276", -- nature rune circle
	spell_rune_moon = "rbxassetid://102087744933743", -- moon rune circle
	spell_rune_arcane = "rbxassetid://133528178697349", -- arcane rune circle
} :: { [string]: string })

-- The sheets: Grid4x4 flipbooks (1024x1024, 256 px frames); every other texture is a single image.
SpellTextureDefs.FLIPBOOK_KEYS = table.freeze({
	spell_arc_flipbook = true,
	spell_frost_flipbook = true,
	spell_wisp_flipbook = true,
	spell_splash_flipbook = true,
} :: { [string]: boolean })

-- The rune circles (flat Beam discs, not particles).
SpellTextureDefs.RUNE_KEYS = table.freeze({
	spell_rune_frost = true,
	spell_rune_nature = true,
	spell_rune_moon = true,
	spell_rune_arcane = true,
} :: { [string]: boolean })

-- Every asset id of the map, sorted (for ContentProvider preloading).
function SpellTextureDefs.ids(): { string }
	local list: { string } = {}
	for _, id in pairs(SpellTextureDefs.textures) do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end

return SpellTextureDefs
