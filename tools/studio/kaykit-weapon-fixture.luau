-- Used by the generated Studio server payload. All instances are ephemeral.
assert(game.PlaceId == 0 and game.GameId == 0)

assert(game:GetService("RunService"):IsStudio() and game:GetService("RunService"):IsRunning())

local storage = game:GetService("ServerStorage")
local floor = assert(workspace:FindFirstChild("Boden"), "The test place needs its Boden floor")
local floorY = floor.Position.Y + floor.Size.Y / 2
local existing = storage:FindFirstChild("SwordAReviewAssets")
local cachedNames = {
	[125711025222852] = "RobeliorHumanBase",
	[101360452151432] = "RobeliorLionKnight",
	[114153927399013] = "RobeliorLionCloak",
	[129003685619999] = "ReviewElf",
	[72825286555710] = "ReviewDwarf",
	[88132176182433] = "ReviewOrc",
	[132502298747002] = "ReviewElfCloak",
}
local pilot = weapon.itemId == "IronSword"
local capture = pilot or weapon.stageForCapture
if capture then
	assert(
		existing and existing:FindFirstChild("RobeliorLionKnight") and existing:FindFirstChild("IronSword"),
		"Missing the staged local Sword A assets"
	)
else
	assert(game.Name == "gegner-test.rbxl")
end
local sourceAssets = {}
local permittedRaces = { robelior_elf_m = true, robelior_dwarf = true, robelior_orc = true }
local races = {}
for _, row in ipairs(FigureLibrary.RACES) do
	if permittedRaces[row.race] then
		assert(cachedNames[row.assetId], "A registered race asset has changed")
		table.insert(races, row)
	end
end
assert(#races == 3)
FigureLibrary.RACES = races
local human = table.clone(FigureLibrary.KITS.Human_m_robelior)
assert(cachedNames[human.assetId] and cachedNames[human.knightAssetId], "The Human kit has changed")
human.leatherAssetId = 0
FigureLibrary.KITS = { Human_m_robelior = human }
FigureLibrary.ENEMY_KITS = {
	ReviewKnight = {
		kit = "Human_m_robelior",
		label = "Lion Knight",
		outfit = "knight_lion",
		outfitTint = { 255, 255, 255 },
	},
}
local configurations = {
	{ label = "Human", race = "human" },
	{ label = "Elf", race = "elf", preset = "robelior_elf_m_v1" },
	{ label = "Dwarf", race = "dwarf", preset = "robelior_dwarf_v1" },
	{ label = "Orc", race = "orc", preset = "robelior_orc_v1" },
}
local stage = Instance.new("Folder")
stage.Name = "KayKitWeaponReview"
local scratch = Instance.new("Folder")
scratch.Name = "KayKitWeaponReviewLibrary"
assert(
	not workspace:FindFirstChild(stage.Name) and not storage:FindFirstChild(scratch.Name),
	"Review already running"
)
stage.Parent = workspace
scratch.Parent = storage

local warnings = {}
local function note(message)
	table.insert(warnings, message)
end

local ok, result = pcall(function()
	local row = if pilot
		then { id = "IronSword", weaponType = "sword", hands = 1 }
		else assert(WeaponDefs.byId[weapon.itemId])
	local entry = assert(CodeWeaponMeshes[row.id] or WeaponDefs.codeMeshEntry(row))
	local expected = WeaponGrips.getForItem(row.weaponType, row.id)
	local size = Vector3.new(entry.size.x, entry.size.y, entry.size.z)
	local position = Vector3.new(0, entry.gripPosY or 0, entry.gripPosZ)
	assert(
		row.hands == weapon.hands
			and entry.meshId == weapon.meshId
			and expected.gripPitchDeg == weapon.pitch
			and (size - weapon.size).Magnitude < 0.00001
			and (position - weapon.position).Magnitude < 0.00001,
		"The registered weapon has changed since export"
	)

	FigureLibrary.start({
		assets = scratch,
		spawn = task.spawn,
		wait = task.wait,
		warn = note,
		loadAsset = function(id)
			assert(cachedNames[id], "Unexpected asset " .. tostring(id))
			local asset = existing and existing:FindFirstChild(cachedNames[id])
			if asset then
				return asset:Clone()
			end
			local inserted = game:GetService("InsertService"):LoadAsset(id)
			sourceAssets[#sourceAssets + 1] = inserted
			return inserted
		end,
	})
	local deadline = os.clock() + 18
	repeat
		task.wait()
	until os.clock() > deadline
		or (
			FigureLibrary.settled("ElfRogue")
			and FigureLibrary.settled("DwarfOutlaw")
			and FigureLibrary.settled("OrcRaider")
			and FigureLibrary.settled("kit_Human_m_robelior")
		)

	local visuals = CodeWeaponVisual.new({
		data = { [row.id] = entry },
		spawn = task.spawn,
		delay = task.delay,
		timeoutSeconds = 12,
		warn = note,
		createMeshPart = function(meshId)
			local sword = pilot and existing and existing:FindFirstChild("IronSword")
			local mesh = sword and sword:FindFirstChildWhichIsA("MeshPart", true)
			local part = if mesh
				then mesh:Clone()
				else game:GetService("AssetService"):CreateMeshPartAsync(Content.fromUri(meshId))
			if not mesh then
				part.Color = Color3.new(1, 1, 1)
			end
			sourceAssets[#sourceAssets + 1] = part
			return part
		end,
	})
	visuals.preload()
	repeat
		task.wait()
	until visuals.status(row.id) ~= "pending"

	local entries, order = {}, {}
	for index, config in ipairs(configurations) do
		local rig
		if config.preset then
			rig = FigureLibrary.spawnModel(config.race, config.preset)
		else
			rig = FigureLibrary.enemyModel("ReviewKnight", function()
				return 0
			end)
		end
		assert(
			rig,
			"Original Robelior rig could not load: " .. config.label .. " " .. table.concat(warnings, "; ")
		)
		rig.Name = config.label
		if capture then
			rig.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		end
		local humanoid = rig:FindFirstChildOfClass("Humanoid")
		local root = rig:FindFirstChild("HumanoidRootPart")
		assert(humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 and root)
		local motors = 0
		for _, node in ipairs(rig:GetDescendants()) do
			if node:IsA("Motor6D") then
				motors += 1
			end
		end
		assert(motors == 15, "Expected the original 15-Motor6D rig")
		root.Anchored = true
		rig:PivotTo(
			CFrame.new(
				floor.Position.X + (index - 2.5) * 9,
				floorY + humanoid.HipHeight + root.Size.Y / 2,
				floor.Position.Z - 15
			)
		)
		rig.Parent = stage

		local codeMesh, codeEntry = visuals.get(row.id)
		assert(
			codeMesh and codeMesh.MeshId == entry.meshId,
			"Registered weapon did not load: " .. table.concat(warnings, "; ")
		)
		local itemId = row.id
		local tool = Instance.new("Tool")
		tool.Name = itemId
		tool.CanBeDropped = false
		-- PRODUCTION_MESH_EQUIP
		humanoid:EquipTool(tool)
		reseatGrip(rig)
		local deadline = os.clock() + 2
		local grip
		repeat
			task.wait()
			grip = rig.RightHand:FindFirstChild("RightGrip")
		until grip or os.clock() > deadline
		assert(grip and grip.Part1 == codeMesh, "Native equip weld did not appear")
		reseatGrip(rig)
		table.insert(entries, {
			rig = rig,
			clip = raceClips[config.label],
			handle = codeMesh,
			tool = tool,
			floorY = floorY,
			offhandTarget = if weapon.offhandSpacing
				then tool.Grip.Position + Vector3.new(0, 0, -weapon.offhandSpacing)
				else nil,
		})
		table.insert(order, config.label)
	end
	if capture then
		local run = Instance.new("BindableFunction")
		run.Name = "PlaySwordVfx"
		run.OnInvoke = function(useIronSwordSpan)
			if pilot then
				for _, entry in ipairs(entries) do
					for _, name in ipairs({ "EldoriaMeleeTrail", "EldoriaTrailTip", "EldoriaTrailBase" }) do
						local prior = entry.handle:FindFirstChild(name)
						if prior then
							prior:Destroy()
						end
					end
					local trail = assert(TrailMarkers.attach(entry.tool, useIronSwordSpan, {
						Instance = Instance,
						Vector3 = Vector3,
						Color3 = Color3,
						ColorSequence = ColorSequence,
						NumberSequence = NumberSequence,
					}))
					entry.trail = trail
					entry.trailState = TrailMarkers.next
				end
			end
			local reports = Review.measureTogether(Builder, PoseData, clip, entries)
			return { weapon = weapon.itemId, clip = clip.id, order = order, reports = reports }
		end
		run.Parent = stage
		return { staged = true, weapon = weapon.itemId, clip = clip.id, order = order }
	end
	return {
		weapon = weapon.itemId,
		clip = clip.id,
		order = order,
		reports = Review.measureTogether(Builder, PoseData, clip, entries),
	}
end)

if not (ok and capture) then
	stage:Destroy()
	scratch:Destroy()
end
for _, asset in ipairs(sourceAssets) do
	asset:Destroy()
end
assert(ok, result)
return result
