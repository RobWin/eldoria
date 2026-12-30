--!strict
-- Tests for the publisher of the race-selection figures and FigureLibrary.previewModel: the real FigureLibrary with its
-- real manifests on Lune's Roblox Instances, and fake uploaded assets. No Studio run: InsertService, replication to
-- clients and the look are NOT covered.
-- Subject: { rules, roblox, loadPublisher() -> module, figures = subject of FigureLibraryCases }.
type Case = { name: string, run: (any) -> () }

local ORC_KIT = 4711 -- stands for the asset id of the orc kit, which else counts as not uploaded
local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

-- An uploaded asset: every mesh of the manifests that belong to this id, half as big, and a script. nil: other asset.
local function fakeAsset(ctx: any, library: any, assetId: number): any
	local roblox, figures = ctx.roblox, ctx.figures
	local asset = roblox.Instance.new("Model")
	roblox.Instance.new("Script").Parent = asset
	local function addMesh(name: string, size: { number })
		-- Only these four decide which way the import faces.
		local at = if string.find(name, "LeftUpperArm")
			then { -1, 3 }
			elseif string.find(name, "RightUpperArm") then { 1, 3 }
			elseif string.find(name, "Head") then { 0, 5 }
			elseif string.find(name, "LeftFoot") then { -0.5, 0 }
			else { 0, 2 }
		local mesh = roblox.Instance.new("MeshPart")
		mesh.Name = name
		mesh.Size = roblox.Vector3.new(size[1], size[2], size[3]) * 0.5
		mesh.CFrame = roblox.CFrame.new(at[1], at[2], 0)
		mesh.Color = roblox.Color3.new(0.5, 0.5, 0.5)
		roblox.Instance.new("Decal").Parent = mesh
		mesh.Parent = asset
	end
	local kits = {
		[library.KITS.Human_m.assetId] = figures.humans.human_m.manifest,
		[library.ROBELIOR_BASE_ASSET_ID] = figures.robeliorBase,
		[library.ROBELIOR_KNIGHT_ASSET_ID] = figures.robeliorKnight,
	}
	kits[ORC_KIT] = figures.orcKit
	if kits[assetId] then
		for name, spec in kits[assetId].meshes do
			addMesh(name, spec.size)
		end
		return asset
	end
	for _, race in figures.raceFigures.races do
		local cloth = race.presets[1].cloth
		if cloth and cloth.assetId == assetId then
			addMesh(cloth.mesh, { cloth.size[1] * 2, cloth.size[2] * 2, cloth.size[3] * 2 }) -- a cloak has its true size
			roblox.Instance.new("Bone").Parent = asset:FindFirstChild(cloth.mesh)
			return asset
		end
	end
	for _, entry in library.RACES do
		if entry.assetId == assetId then
			for _, data in { figures.raceFigures, figures.manifest } do
				for _, race in data.races do
					for _, preset in if race.id == entry.race then race.presets else {} do
						for key, spec in preset.mesh do
							addMesh(if #race.presets == 1 then key else `{preset.id}__{key}`, spec[2])
						end
					end
				end
			end
			return asset
		end
	end
	return nil
end

-- A stage with a scheduler: threads run until they wait; step() resumes them all once. blocked[id]: that asset hangs
-- ("hang") or fails ("fail").
local function stage(ctx: any, orcKitId: number?): any
	local library = ctx.figures.load(nil, orcKitId)
	local self: any =
		{ library = library, blocked = {}, warnings = {}, parent = ctx.roblox.Instance.new("Folder") }
	local threads: { thread } = {}
	local function resume(thread: thread)
		local ok, err = coroutine.resume(thread)
		assert(ok, err)
		if coroutine.status(thread) ~= "dead" then
			table.insert(threads, thread)
		end
	end
	local deps: any = {
		spawn = function(fn: () -> ())
			resume(coroutine.create(fn))
		end,
		wait = function(_seconds: number)
			coroutine.yield()
		end,
		warn = function(message: string)
			table.insert(self.warnings, message)
		end,
	}
	function self.step()
		local now = threads
		threads = {}
		for _, thread in now do
			resume(thread)
		end
	end
	function self.idle(): boolean
		return #threads == 0
	end
	function self.load()
		library.start({
			assets = ctx.roblox.Instance.new("Folder"),
			spawn = deps.spawn,
			wait = deps.wait,
			warn = function() end,
			loadAsset = function(id: number): any
				while self.blocked[id] == "hang" do
					coroutine.yield()
				end
				return if self.blocked[id] == "fail" then nil else fakeAsset(ctx, library, id)
			end,
		})
	end
	function self.publish(): any
		return ctx.loadPublisher().start({
			rules = ctx.rules,
			library = library,
			lookData = ctx.figures.lookData,
			parent = self.parent,
			spawn = deps.spawn,
			wait = deps.wait,
			warn = deps.warn,
		})
	end
	return self
end

-- Bounds of the visible meshes: low, high and width, from the rotated extents of each part.
local function extents(model: any): (number, number, number)
	local low, high, left, right = math.huge, -math.huge, math.huge, -math.huge
	for _, part in model:GetChildren() do
		if part.Name ~= "Head" then
			local cf, size = part.CFrame, part.Size
			local function half(axis: string): number
				return (
					math.abs((cf.RightVector :: any)[axis]) * size.X
					+ math.abs((cf.UpVector :: any)[axis]) * size.Y
					+ math.abs((cf.LookVector :: any)[axis]) * size.Z
				) / 2
			end
			low, high = math.min(low, cf.Position.Y - half("Y")), math.max(high, cf.Position.Y + half("Y"))
			left, right =
				math.min(left, cf.Position.X - half("X")), math.max(right, cf.Position.X + half("X"))
		end
	end
	return low, high, right - left
end

add("every race gets one flat, anchored, inert model that passes the client check", function(ctx)
	local s = stage(ctx)
	s.load()
	local folder = s.publish()
	assert(folder.Name == "EldoriaPreviewFigures" and folder.Parent == s.parent, "folder")
	assert(#s.warnings == 0, table.concat(s.warnings, "\n"))
	assert(#folder:GetChildren() == 4, "four models, got " .. #folder:GetChildren())
	for _, raceId in ctx.rules.RACES do
		local model = folder:FindFirstChild(raceId)
		assert(model and model:IsA("Model") and model:GetAttribute("Race") == raceId, raceId .. ": model")
		local children = model:GetChildren()
		assert(#model:GetDescendants() == #children, raceId .. ": no joints, scripts, decals or attachments")
		local entries = {}
		for _, part in children do
			table.insert(entries, { name = part.Name, isMeshPart = part:IsA("MeshPart") })
			assert(
				part.Anchored and not part.CanCollide and not part.CanTouch and not part.CanQuery,
				`{raceId}: {part.Name} flags`
			)
			assert(part.Transparency == (if part.Name == "Head" then 1 else 0), `{raceId}: {part.Name} shown`)
		end
		local ok, problem = ctx.rules.check(entries, model:GetAttribute("PartCount"))
		assert(ok, `{raceId}: {problem}`)
	end
end)

add("the models stand on y = 0 facing -Z, at the size of the figure", function(ctx)
	local s = stage(ctx)
	s.load()
	local folder = s.publish()
	-- Heights of the exported figure files; human: the kit in its default look.
	local heights: { [string]: { number } } =
		{ Orc = { 7.3, 7.5 }, Dwarf = { 5.2, 5.4 }, Elf = { 5.9, 6.1 }, Human = { 6, 7 } }
	for raceId, range in heights do
		local model = folder:FindFirstChild(raceId)
		local low, high, width = extents(model)
		assert(math.abs(low) < 0.02, `{raceId}: feet at {low}`)
		assert(high > range[1] and high < range[2], `{raceId}: {high} studs high`)
		assert(width > 0.4 * high and width < high, `{raceId}: {width} studs wide`)
		local head = model:FindFirstChild("Head")
		assert(head.CFrame.LookVector.Z < -0.999, raceId .. ": faces -Z")
		assert(
			head.CFrame.Position.Y + head.Size.Y / 2 < high,
			raceId .. ": the hidden head does not add height"
		)
		assert(model.WorldPivot.Position.Magnitude < 1e-6, raceId .. ": pivot between the feet")
	end
end)

add(
	"the preview is what a player with that race wears by default: same meshes, places and colours",
	function(ctx)
		local s = stage(ctx)
		s.load()
		local folder = s.publish()
		local library, lookData = s.library, ctx.figures.lookData
		for _, raceId in ctx.rules.RACES do
			local choice = lookData.kitChoice(raceId)
			assert((choice ~= nil) == (raceId == "Human"), raceId .. ": only humans wear a kit")
			local plan, source
			if choice then
				assert(library.kitId(raceId, choice.body) == "Human_m_robelior", "the Robelior kit")
				plan, source = library.kitPlan(raceId, choice)
			else
				plan, source = library.wearPlan(library.playerPreset(raceId))
			end
			local model = folder:FindFirstChild(raceId)
			assert(#model:GetChildren() == #plan.layers + 1, raceId .. ": every layer and the head")
			local tinted = 0
			for _, layer in plan.layers do
				local key = string.gsub(layer.key, "^Skin_", "")
				local mesh = model:FindFirstChild("Skin_" .. key)
				assert(mesh, `{raceId}: {layer.key} is missing`)
				local original = source:FindFirstChild(layer.key)
				assert((mesh.Size - original.Size).Magnitude < 1e-4, `{raceId}: {key} size`)
				local wanted = layer.color or original.Color
				assert(mesh.Color == wanted, `{raceId}: {key} colour`)
				tinted += if wanted ~= ctx.roblox.Color3.new(1, 1, 1) then 1 else 0
				if layer.part == "Head" then
					local at = model:FindFirstChild("Head").CFrame * layer.frame
					assert((mesh.CFrame.Position - at.Position).Magnitude < 1e-4, `{raceId}: {key} place`)
					assert(mesh.CFrame.LookVector:Dot(at.LookVector) > 0.999, `{raceId}: {key} turn`)
				end
			end
			assert((tinted > 0) == (raceId == "Human"), raceId .. ": skin and hair tints of the kit")
			assert(
				source.Parent == nil or source.Parent.Name == "Creatures",
				raceId .. ": the library is untouched"
			)
			assert(source:FindFirstChild("Head"), raceId .. ": the library keeps its parts")
		end
		assert(
			string.match(library.playerPreset("Elf"), "^robelior_elf_m") ~= nil,
			"the elf is the Robelior man, got " .. tostring(library.playerPreset("Elf"))
		)
	end
)

add("start returns at once; each race follows when its own figure is built", function(ctx)
	local s = stage(ctx)
	local folder = s.publish() -- before FigureLibrary.start
	assert(folder and #folder:GetChildren() == 0, "empty folder at once")
	local orc: any = nil
	for _, entry in s.library.RACES do
		if entry.race == "robelior_orc" then
			orc = entry.assetId
		end
	end
	s.blocked[orc] = "hang"
	s.blocked[s.library.ROBELIOR_KNIGHT_ASSET_ID] = "hang"
	s.load()
	s.step()
	assert(folder:FindFirstChild("Elf") and folder:FindFirstChild("Dwarf"), "loaded races are there")
	assert(not folder:FindFirstChild("Orc"), "orc still loads")
	assert(not folder:FindFirstChild("Human"), "no fallback kit while the Robelior kit loads")
	s.blocked = {}
	for _ = 1, 4 do
		s.step()
	end
	assert(folder:FindFirstChild("Orc") and folder:FindFirstChild("Human"), "the others follow")
	assert(#s.warnings == 0 and s.idle(), "no thread is left")
end)

add("the orc waits for his kit and shows it; if it fails he shows the ready-made figure", function(ctx)
	for _, mode in { "hang", "fail" } do
		local s = stage(ctx, ORC_KIT)
		s.blocked[ORC_KIT] = mode
		s.load()
		local folder = s.publish()
		if mode == "hang" then
			s.step()
			assert(not folder:FindFirstChild("Orc"), "not the figure while the kit loads")
			s.blocked = {}
		end
		for _ = 1, 5 do
			s.step()
		end
		local orc = folder:FindFirstChild("Orc")
		assert(orc and #s.warnings == 0 and s.idle(), mode .. ": published")
		local kit = orc:FindFirstChild("Skin_belt__orc_buckle__LowerTorso__fixed") ~= nil
		assert(kit == (mode == "hang"), mode .. ": kit or figure")
		local low, high = extents(orc)
		assert(math.abs(low) < 0.02 and high > 7.3 and high < 7.5, `{mode}: stands from {low} to {high}`)
	end
end)

add("a failed race warns once and leaves the others; a human falls back like in the game", function(ctx)
	local s = stage(ctx)
	for _, entry in s.library.RACES do
		if entry.race == "robelior_dwarf" then
			s.blocked[entry.assetId] = "fail"
		end
	end
	s.blocked[s.library.ROBELIOR_BASE_ASSET_ID] = "fail"
	s.load()
	local folder = s.publish()
	for _ = 1, 5 do
		s.step()
	end
	assert(folder:FindFirstChild("Dwarf") == nil, "no dwarf")
	assert(#s.warnings == 1 and string.find(s.warnings[1], "Dwarf", 1, true), table.concat(s.warnings, "\n"))
	assert(folder:FindFirstChild("Elf") and folder:FindFirstChild("Orc"), "others published")
	assert(s.library.kitId("Human", "m") == "Human_m", "fallback kit")
	assert(folder:FindFirstChild("Human"), "human in the fallback kit")
	assert(s.idle(), "no thread is left")
end)

add("the wait is bounded when nothing ever settles", function(ctx)
	local s = stage(ctx)
	local folder = s.publish() -- FigureLibrary never starts
	for _ = 1, math.ceil(s.library.SETTLE_TIMEOUT / 0.25) + 1 do
		s.step()
	end
	assert(s.idle(), "all threads ended")
	assert(#s.warnings == 4 and #folder:GetChildren() == 0, "four warnings, nothing published")
end)

add("a second start reuses the folder and replaces the old models", function(ctx)
	local s = stage(ctx)
	s.load()
	local first = s.publish()
	local old = first:FindFirstChild("Orc")
	assert(s.publish() == first, "same folder")
	assert(#first:GetChildren() == 4 and first:FindFirstChild("Orc") ~= old, "replaced")
end)

return cases
