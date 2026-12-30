--!strict
--[[
	Eldoria - mouths of the speaking Robelior figures (ModuleScript, server only, display only). Loads the uploaded mouth
	packs and gives a dressed player figure exchangeable mouths: the worn head mesh that holds the mouth is replaced by the same
	mesh without it, plus the mouth at rest and one hidden mesh per mouth shape. Which one shows is decided on the client
	(src/client/MouthView.luau) by the attribute Mouth of these parts. Any problem leaves the figure as it was, with a mouth
	that does not move. See docs/MOUTH-MOVEMENT.md. Studio behaviour is UNVERIFIED.

	  MouthLibrary.start(deps?)       once, from the owner of the player figures; returns at once
	  MouthLibrary.dress(character)   after every CharacterKitWear.wear -> true when the mouths are on
]]

local MouthLibrary = {}

-- EldoriaFigure id -> uploaded mouth pack (assets/catalog/roblox-asset-ids.md); 0 = none, nothing is loaded. The packs of
-- the modular race kits are named by their manifests (FigureLibrary.KIT_MOUTHS).
MouthLibrary.ASSETS = {
	kit_human_m_robelior = 109627192944807,
	robelior_elf_m_v1 = 78595629256002,
	robelior_dwarf_v1 = 117780680219008,
	robelior_orc_v1 = 99368682887136,
} :: { [string]: number }

local FOLDER = "CharacterKitLayers" -- of CharacterKitWear; its restore and the next wear remove the mouths with it
local SIZE_TOLERANCE = 0.0005 -- studs; a head mesh of another version has another size

local packs: { [string]: any } = {} -- [figure id] = { spec = entry of MouthManifest, meshes = { [key] = MeshPart } }
local started = false
local wear: any = nil

local function vec(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function defaultDeps(): any
	local parent = (script :: any).Parent
	local FigureLibrary = require(parent.FigureLibrary) :: any
	local loadDeps = {
		loadAsset = function(assetId: number): any
			return game:GetService("InsertService"):LoadAsset(assetId)
		end,
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
	local assets = table.clone(MouthLibrary.ASSETS)
	for figure, assetId in FigureLibrary.KIT_MOUTHS do
		assets[figure] = assetId
	end
	return {
		manifest = require(parent.MouthManifest),
		wear = require(parent.CharacterKitWear),
		assets = assets,
		fetch = function(assetId: number): any
			return FigureLibrary.loadAsset(assetId, loadDeps) -- bounded wait, one retry
		end,
		meshesOf = FigureLibrary.meshesOf,
		prepareMesh = FigureLibrary.prepareMesh,
		characters = function(): { any }
			local list = {}
			for _, player in game:GetService("Players"):GetPlayers() do
				table.insert(list, player.Character)
			end
			return list
		end,
		spawn = task.spawn,
		warn = warn,
	}
end

-- Every mesh of the pack in its manifest size, or an error: a pack is used completely or not at all.
local function build(
	spec: any,
	found: { [string]: any },
	prepareMesh: (any, Vector3) -> any
): { [string]: any }
	local meshes: { [string]: any } = {}
	local function add(piece: any)
		assert(found[piece.key], `{piece.key}: mesh not found (or twice) in the asset`)
		local mesh = prepareMesh(found[piece.key], vec(piece.size))
		mesh.Name = piece.key
		meshes[piece.key] = mesh
	end
	for _, face in spec.faces do
		add(face.features)
		add(face.rest)
	end
	for _, piece in spec.shapes do
		add(piece)
	end
	return meshes
end

local function exchange(character: any, layers: any, worn: any, face: any, pack: any): boolean
	local weld = worn:FindFirstChild("KitWeld")
	local head = character:FindFirstChild("Head")
	if weld == nil or head == nil or (worn.Size - vec(face.size)).Magnitude > SIZE_TOLERANCE then
		return false
	end
	local turn = weld.C0.Rotation -- how the importer turned this figure's meshes; the packs come from the same exporter
	local parts = {}
	local function add(piece: any, mouth: string?)
		local part = wear.buildLayer(head, pack.meshes[piece.key], {
			key = piece.key,
			slot = worn:GetAttribute("Slot"),
			size = piece.size,
			frame = CFrame.new(vec(piece.offset)) * turn,
			color = worn.Color,
		}, {})
		part.Transparency = if mouth == nil or mouth == "rest" then worn.Transparency else 1
		part:SetAttribute("Mouth", mouth)
		table.insert(parts, part)
	end
	add(face.features, nil)
	add(face.rest, "rest")
	for shape, piece in pack.spec.shapes do
		add(piece, shape)
	end
	for _, part in parts do -- complete before anything changes
		part.Parent = layers
	end
	worn:Destroy()
	return true
end

function MouthLibrary.dress(character: any): boolean
	local pack = character and packs[character:GetAttribute("EldoriaFigure") or ""]
	local layers = pack and character:FindFirstChild(FOLDER)
	if not layers then
		return false
	end
	for _, worn in layers:GetChildren() do
		local face = pack.spec.faces[worn.Name]
		if face then
			local ok, done = pcall(exchange, character, layers, worn, face, pack)
			return ok and done == true
		end
	end
	return false
end

function MouthLibrary.start(overrides: any?)
	if started then
		return
	end
	started = true
	local deps: any = overrides or defaultDeps()
	wear = deps.wear
	for figure, assetId in deps.assets do
		if assetId == 0 then
			continue
		end
		deps.spawn(function()
			local asset = deps.fetch(assetId)
			if not asset then
				return
			end
			local spec = deps.manifest[figure]
			local ok, result = pcall(function(): any
				return build(spec, deps.meshesOf(asset), deps.prepareMesh)
			end)
			asset:Destroy()
			if not ok then
				deps.warn(`[Eldoria] mouths of {figure} not built: {result}`)
				return
			end
			packs[figure] = { spec = spec, meshes = result }
			for _, character in deps.characters() do -- dressed before the pack was there
				if character:GetAttribute("EldoriaFigure") == figure then
					MouthLibrary.dress(character)
				end
			end
		end)
	end
end

return MouthLibrary
