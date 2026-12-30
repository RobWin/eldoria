--!strict
-- Tests for the mouth movement: MouthMotion, MouthTracks, MouthManifest, MouthLibrary and MouthView, on Lune's Roblox Instances with a
-- fake asset loader. No Studio execution: InsertService, AudioAnalyzer, TimePosition and the look are not covered.
-- Subject: { motion, tracks, manifest, view, newLibrary, figures = FigureLibrary, wear = CharacterKitWear, human = KitManifestRobeliorHumanM,
-- orcKit = KitManifestRobeliorOrc, raceFigures, roblox, read }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "mouth " .. name, run = run })
end

local SHAPES = { closed = true, small = true, mid = true, wide = true, round = true, rest = true }
local HUMAN = "kit_human_m_robelior"
local ORC_KIT = "kit_robelior_orc"

add("loudness: silence, noise and bad numbers keep it shut; the cue volume is divided out", function(s)
	local M = s.motion
	assert(M.target(0, 1) == 0 and M.target(0.009, 1) == 0, "silence")
	assert(M.target(0 / 0, 1) == 0 and M.target(0.5, 0) == 0, "no number")
	assert(M.target(1, 1) == 1, "never above 1")
	assert(math.abs(M.target(0.1, 0.5) - M.target(0.2, 1)) < 1e-9, "quiet cue")
	local function run(fps: number): number
		local mouth, open = M.new(), 0
		for _ = 1, fps / 10 do
			open = mouth.step(0.3, 1, 1 / fps)
		end
		return open
	end
	assert(math.abs(run(30) - run(240)) < 0.01, "same at every frame rate")
	local mouth = M.new()
	local _, stage = mouth.step(1, 1, 1)
	assert(stage == 3, "loud: wide")
	for _ = 1, 10 do
		_, stage = mouth.step(0, 1, 0.1)
	end
	assert(stage == 0, "closes")
end)

add(
	"loudness: a laugh opens the mouth wide and closes it between the syllables, however quiet the clip is",
	function(s)
		for _, peak in { -25, -22, -16, -8 } do
			local mouth, widest, closed = s.motion.new(), 0, 0
			for frame = 0, 59 do -- one second: 0.12 s of voice, 0.13 s of near silence
				local db = if frame / 60 % 0.25 < 0.12 then peak else peak - 22
				local _, stage = mouth.step(10 ^ (db / 20) * 0.6, 0.6, 1 / 60)
				widest = math.max(widest, stage)
				closed += if stage == 0 and frame > 10 then 1 else 0
			end
			assert(widest == 3, `{peak} dB: wide`)
			assert(closed >= 3, `{peak} dB: closes in between`)
		end
	end
)

add("tracks: every line starts in time order, uses known shapes and ends at rest", function(s)
	local T = s.tracks
	local count = 0
	for name, track in T.LINES do
		count += 1
		local last, shape: string?, moves = -1, nil, 0
		for _, step: any in track do
			assert(step[1] > last and step[1] < 10, name .. ": times rise")
			assert(SHAPES[step[2]] and step[2] ~= shape, name .. ": shape " .. tostring(step[2]))
			last, shape = step[1], step[2]
			moves += 1
		end
		assert(shape == "rest" and moves >= 4, name .. ": ends at rest")
		assert(s.motion.shapeAt(track, -1) == "rest" and s.motion.shapeAt(track, 99) == "rest", name)
		assert(
			s.motion.shapeAt(track, track[2][1]) == track[2][2],
			name .. ": an entry holds from its time on"
		)
	end
	for _, people in { "elf", "mensch", "ork", "zwerg" } do
		for _, language in { "de", "en" } do
			for line = 1, 4 do
				assert(T.LINES[`{people}_{language}_{line}`], "line missing")
			end
		end
	end
	assert(count == 32, "lines")
	for id, line in T.CLIPS do
		assert(string.match(id, "^rbxassetid://%d+$") and T.LINES[line] and T.of(id) == T.LINES[line], id)
	end
	assert(T.of("rbxassetid://1") == nil, "unknown clip")
end)

add("tracks: every recorded taunt moves the mouth with its own line", function(s)
	local source = s.read("src/shared/Eldoria/SoundDefs.luau")
	local count = 0
	local peoples: { [string]: string } = { Human = "mensch", Elf = "elf", Dwarf = "zwerg", Orc = "ork" }
	local languages: { [string]: string } = { German = "de", English = "en" }
	for race, people in peoples do
		for language, short in languages do
			local block = string.match(source, `"heroTaunt{race}{language}"[^\{]*\{(.-)\}`)
			assert(block, race .. language)
			local line = 0
			for id in string.gmatch(block, "rbxassetid://%d+") do
				line += 1
				count += 1
				assert(s.tracks.CLIPS[id] == `{people}_{short}_{line}`, race .. language .. " " .. line)
			end
			assert(line == 4, race .. language .. ": four recordings")
		end
	end
	assert(count == 32, "recordings")
end)

-- The driver with a clip whose time and loudness the test sets.
local function stage(s: any, tracks: any): any
	local out: any = { shown = {}, clip = { time = 0, rms = 0, asked = 0 } }
	out.driver = s.motion.driver(function(id: string): any
		return tracks[id]
	end, function(shape: string)
		table.insert(out.shown, shape)
	end)
	function out.start(cueId: string, assetId: string): any
		return out.driver.listen({ cueId = cueId, assetId = assetId }, {
			time = function(): number
				return out.clip.time
			end,
			level = function(): (number, number)
				out.clip.asked += 1
				return out.clip.rms, 1
			end,
		})
	end
	function out.at(time: number): string
		out.clip.time = time
		out.driver.step(1 / 60)
		return out.shown[#out.shown]
	end
	return out
end

add("driver: a prepared line follows its track, waits for the clip and ends at rest", function(s)
	local track: { { any } } = { { 0, "closed" }, { 0.2, "wide" }, { 0.5, "rest" } }
	local t = stage(s, { a = track })
	t.at(0.1)
	assert(#t.shown == 0, "nothing without a voice")
	local stop = t.start("heroTauntGerman", "a")
	t.at(0)
	assert(#t.shown == 0, "still loading")
	assert(t.at(0.05) == "closed" and t.at(0.1) == "closed" and #t.shown == 1, "only changes")
	assert(t.at(0.3) == "wide", "second entry")
	assert(t.clip.asked == 0, "no analyzer for a prepared line")
	assert(t.start("heroJump", "grunt") == nil and t.at(0.31) == "wide", "a grunt does not interrupt")
	stop()
	assert(t.shown[#t.shown] == "rest", "cut off: back to rest")
	local count = #t.shown
	t.at(0.4)
	assert(#t.shown == count, "over")
end)

add("driver: other voices of the own character follow the loudness, all other sounds are ignored", function(s)
	local t = stage(s, {})
	assert(t.start("banditDeath", "x") == nil and t.start("swing", "x") == nil, "not the own voice")
	local first = t.start("heroTaunt", "laugh")
	t.at(0.1)
	assert(#t.shown == 0, "silent start keeps the resting mouth")
	t.clip.rms = 1
	for _ = 1, 30 do
		t.at(0.2)
	end
	assert(t.shown[#t.shown] == "wide", "loud")
	t.clip.rms = 0
	for _ = 1, 60 do
		t.at(0.3)
	end
	assert(t.shown[#t.shown] == "closed", "pause between two laughs")
	local second = t.start("heroJump", "grunt")
	first()
	assert(t.shown[#t.shown] == "closed", "the newer voice has the mouth")
	second()
	assert(t.shown[#t.shown] == "rest", "done")
end)

add("manifest: every face and figure that players wear has a complete pack of the right size", function(s)
	local function near(a: { number }, b: { number }, slack: number): boolean
		for axis = 1, 3 do
			if math.abs(a[axis] - b[axis]) > slack then
				return false
			end
		end
		return true
	end
	local function complete(id: string)
		local spec = assert(s.manifest[id], id)
		for shape in SHAPES do
			assert(shape == "rest" or spec.shapes[shape], `{id}: {shape}`)
		end
	end
	for id in s.newLibrary().ASSETS do
		complete(id)
	end
	for id, assetId in s.figures.KIT_MOUTHS do
		complete(id)
		assert(type(assetId) == "number", id)
	end
	assert(s.figures.KIT_MOUTHS[ORC_KIT] == s.orcKit.mouthAssetId, "the orc kit names its mouths")
	for id, kit in { [HUMAN] = s.human, [ORC_KIT] = s.orcKit } do
		local faces = s.manifest[id].faces
		for _, option in kit.slots.face.order do
			local key = `face__{option}__Head__fixed`
			assert(faces[key] and near(faces[key].size, kit.meshes[key].size, 1e-6), key)
		end
	end
	for _, race in s.raceFigures.races do
		for _, preset in race.presets do
			for key, face in s.manifest[preset.id].faces do
				local mesh = assert(preset.mesh[string.gsub(key, "^Skin_", "")], key)
				assert(near(face.size, mesh[2], 2e-4), preset.id .. ": size of " .. key)
			end
		end
	end
end)

local WORN = "face__human_m_smirk__Head__fixed"

-- A figure as CharacterKitWear leaves it, reduced to the head: the face and one mesh that has nothing to do with it.
local function dressed(s: any, id: string, key: string, size: { number }): (any, any)
	local Instance, CFrame = s.roblox.Instance, s.roblox.CFrame
	local character = Instance.new("Model")
	character:SetAttribute("EldoriaFigure", id)
	local head = Instance.new("MeshPart")
	head.Name = "Head"
	head.CFrame = CFrame.new(3, 5, 7)
	head.Parent = character
	local layers = Instance.new("Folder")
	layers.Name = "CharacterKitLayers"
	layers.Parent = character
	for _, name in { key, "hair" } do
		local source = Instance.new("MeshPart")
		source.Name = name
		s.wear.buildLayer(head, source, {
			key = name,
			slot = "face",
			size = size,
			frame = CFrame.new(0, 0, -0.5) * CFrame.Angles(0, math.pi, 0),
		}, {}).Parent =
			layers
	end
	return character, layers
end

-- A pack as InsertService returns it, at the scale of the importer.
local function fakePack(s: any, id: string, without: string?): any
	local asset = s.roblox.Instance.new("Model")
	local function mesh(piece: any)
		if piece.key ~= without then
			local part = s.roblox.Instance.new("MeshPart")
			part.Name = piece.key
			part.Size = s.roblox.Vector3.new(piece.size[1], piece.size[2], piece.size[3]) * 0.28
			part.Parent = asset
		end
	end
	for _, face in s.manifest[id].faces do
		mesh(face.features)
		mesh(face.rest)
	end
	for _, piece in s.manifest[id].shapes do
		mesh(piece)
	end
	return asset
end

local function library(s: any, id: string, asset: any, characters: { any }?): (any, { string })
	local module, warnings = s.newLibrary(), {}
	module.start({
		manifest = s.manifest,
		wear = s.wear,
		assets = { [id] = 5, other = 0 },
		fetch = function(assetId: number): any
			assert(assetId == 5, "an id of 0 loads nothing")
			return asset
		end,
		meshesOf = s.figures.meshesOf,
		prepareMesh = s.figures.prepareMesh,
		characters = function(): { any }
			return characters or {}
		end,
		spawn = function(run: () -> ())
			run()
		end,
		warn = function(text: string)
			table.insert(warnings, text)
		end,
	})
	return module, warnings
end

add(
	"library and view: the face gets exchangeable mouths, exactly one shows, a second wear starts again",
	function(s)
		local spec = s.manifest[HUMAN]
		local character, layers = dressed(s, HUMAN, WORN, spec.faces[WORN].size)
		local module, warnings = library(s, HUMAN, fakePack(s, HUMAN))
		assert(#warnings == 0, warnings[1])
		assert(module.dress(character), "dressed")
		assert(
			layers:FindFirstChild(WORN) == nil and layers:FindFirstChild("hair"),
			"only the face mesh is replaced"
		)
		local mouths = 0
		for _, part in layers:GetChildren() do
			local mouth = part:GetAttribute("Mouth")
			if mouth ~= nil then
				mouths += 1
				assert(part.Transparency == (if mouth == "rest" then 0 else 1), mouth)
				assert(not part.CanCollide and part.Massless and part.KitWeld.Part0 == character.Head, mouth)
				assert(part:GetAttribute("Slot") == "face", "still the face")
			end
		end
		assert(mouths == 6, "rest and five shapes")
		local wide = layers:FindFirstChild(spec.shapes.wide.key)
		local at = wide.KitWeld.C0
		assert(
			(at.Position - s.roblox.Vector3.new(table.unpack(spec.shapes.wide.offset))).Magnitude < 1e-4,
			"place"
		)
		assert(at.LookVector.Z > 0.99, "turned like the mesh it replaces")
		assert(not module.dress(character), "nothing left to replace")

		local rest = layers:FindFirstChild(spec.faces[WORN].rest.key)
		s.view.show(character, "wide")
		assert(wide.Transparency == 0 and rest.Transparency == 1, "open")
		s.view.show(character, "unknown")
		assert(wide.Transparency == 1 and rest.Transparency == 0, "unknown shape: rest")
		s.view.show(character, "rest")
		assert(rest.Transparency == 0, "rest")
		s.view.show(nil, "wide")
		s.view.show(s.roblox.Instance.new("Model"), "wide")
	end
)

add("library: each face of the orc kit gets its own mouth at rest", function(s)
	for _, option in s.orcKit.slots.face.order do
		local key = `face__{option}__Head__fixed`
		local character, layers = dressed(s, ORC_KIT, key, s.orcKit.meshes[key].size)
		local module, warnings = library(s, ORC_KIT, fakePack(s, ORC_KIT))
		assert(#warnings == 0 and module.dress(character), option)
		assert(layers:FindFirstChild(`mouth__{option}__Head__fixed`), option .. ": mouth")
		assert(layers:FindFirstChild(key) == nil, option .. ": face replaced")
	end
end)

add("library: a character dressed before the pack arrived gets its mouths too", function(s)
	local id = "robelior_orc_v1"
	local character, layers = dressed(s, id, "Skin_Head", s.manifest[id].faces.Skin_Head.size)
	library(s, id, fakePack(s, id), { character })
	assert(
		layers:FindFirstChild("figure__mouth") and layers:FindFirstChild("Skin_Head") == nil,
		"dressed later"
	)
end)

add(
	"library: another figure, an old mesh size, a broken or missing pack leave the figure as it is",
	function(s)
		local id = "robelior_dwarf_v1"
		local size = s.manifest[id].faces.Skin_Head__2.size
		local old = dressed(s, id, "Skin_Head__2", { size[1] - 0.0012, size[2], size[3] })
		local module = library(s, id, fakePack(s, id))
		assert(
			not module.dress(old) and #old.CharacterKitLayers:GetChildren() == 2,
			"old figure without the new beard"
		)
		local elf = dressed(s, "robelior_elf_m_v1", "Skin_Head", { 1, 1, 1 })
		assert(not module.dress(elf) and #elf.CharacterKitLayers:GetChildren() == 2, "no pack for it")
		assert(not module.dress(s.roblox.Instance.new("Model")) and not module.dress(nil), "no figure")

		local current = dressed(s, id, "Skin_Head__2", size)
		local broken, warnings = library(s, id, fakePack(s, id, "figure__mouth"))
		assert(#warnings == 1 and not broken.dress(current), "incomplete pack")
		assert(not library(s, id, nil).dress(current), "not loaded")
		assert(#current.CharacterKitLayers:GetChildren() == 2, "unchanged")
	end
)

add(
	"wiring: the race script dresses after wearing, the server root starts the library, the audio root moves the mouth",
	function(s)
		local race = s.read("src/server/EldoriaRaceSystem.server.luau")
		local worn = string.find(race, "CharacterKitWear.wear(character, plan, template)", 1, true) :: number
		local figure = string.find(race, 'SetAttribute("EldoriaFigure", id)', 1, true) :: number
		local dress = string.find(race, "MouthLibrary.dress(character)", 1, true) :: number
		assert(worn < figure and figure < dress, "after the wear, when the figure is known")
		assert(
			string.find(s.read("src/server/EldoriaServer.server.luau"), "MouthLibrary).start()", 1, true),
			"start"
		)
		local audio = s.read("src/client/EldoriaAudio.client.luau")
		assert(string.find(audio, "SoundBackend.start(cues, mouth.listen)", 1, true), "listens")
		assert(
			string.find(audio, "connect(RunService.PreRender, mouth.step)", 1, true),
			"steps and disconnects"
		)
	end
)

return cases
