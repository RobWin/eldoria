--[[
	Eldoria – Race Selection System
	Applies race stats and appearance when a player selects a race.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local RaceData = require(ReplicatedStorage.Eldoria.RaceData)
local LoadReadiness = require(ReplicatedStorage.Eldoria.LoadReadiness)
local PlaceConfig = require(ReplicatedStorage.Eldoria.PlaceConfig)
local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)
local EquipmentVisualDefs = require(ReplicatedStorage.Eldoria.EquipmentVisualDefs)
local LookData = require(ReplicatedStorage.Eldoria.LookData)
local HumanKitClothes = require(ReplicatedStorage.Eldoria.HumanKitClothes)
local CooldownGate = require(ReplicatedStorage.Eldoria.CooldownGate)
local Remotes = ReplicatedStorage.Eldoria.Remotes
local VisualAssets = require(ServerStorage.EldoriaAssets.AssetLibrary)
local PlayerLooks = require(script.Parent.PlayerLooks)
local FigureLibrary = require(script.Parent.FigureLibrary)
local MouthLibrary = require(script.Parent.MouthLibrary)
local CharacterKitWear = require(script.Parent.CharacterKitWear)

local selectedRaces = {} -- [player] = raceId
local looks = PlayerLooks.new({ data = LookData, gate = CooldownGate, clock = os.clock })
local role = PlaceConfig.role(game.PlaceId, game.GameId)
local isRealm = role == "realm"
local RACE_ATTRIBUTE = LoadReadiness.RACE_ATTRIBUTE
-- Only the hub lets a chosen race change, and there it must not change while the player travels.
local transit = if role == "hub" then require(script.Parent.TransitWorld).get() else nil
local applying = {} -- [player] = running applyRace calls
local connections = {} -- [player] = its character connections; nil before join and after leave
local lives = {} -- [player] = record of the current character, see lifeOf
-- Both are cleared by endLife (strong keys: a weak Instance key may vanish while the character lives).
local originalBodies = {} -- [character] = what applyBodyMeshes replaced
local originalDescriptions = {} -- [character] = before a race body

-- Outfit set per race id (RaceData ids).
local OUTFIT_BY_RACE = {
	Human = "Krieger",
	Elf = "Silberwacht",
	Dwarf = "Eisenwaechter",
	Orc = "Aschenkrieger",
}

-- Procedural parts CreatureFactory welds directly under the character. Only these
-- may be removed by an outfit piece; body parts are never removable.
local REMOVABLE_PARTS = {
	Hair = true,
	LongHair = true,
	ElfEar = true,
	Cloak = true,
	Circlet = true,
	Beard = true,
	BeardBraid = true,
	Pauldron = true,
	Belt = true,
	ShoulderGuard = true,
	Brow = true,
	Tusk = true,
	Braid = true,
	FurPauldron = true,
	IronPauldron = true,
}

-- Per-race token -> procedural names (tokens absent here pass through unchanged).
-- Tokens that name a part the race does not have (Elf ShoulderGuard/Belt) are
-- legitimate no-ops: they are in the allowlist, so they neither warn nor remove.
local TOKEN_ALIASES = {
	Dwarf = { ShoulderGuard = { "Pauldron" } },
	Elf = { Hair = { "Hair", "LongHair" } },
}

-- The single resolver: procedural part names to remove for one outfit piece.
-- Uses the "Replaces" attribute (comma list) when present, else a name heuristic
-- (Hair folder -> Hair, Cape -> Cloak, ShoulderPlate* -> ShoulderGuard, Belt,
-- plus pieces already named like a procedural part). Both go through the race
-- alias table and the allowlist. Returns (names, unknownTokens).
-- _L/_R pieces sharing a token remove all same-named procedural parts.
local function resolveRemovals(raceId, pieceName, folderName, replaces)
	local tokens = {}
	if type(replaces) == "string" then
		for token in string.gmatch(replaces, "[^,]+") do
			token = string.match(token, "^%s*(.-)%s*$")
			if token ~= "" then
				table.insert(tokens, token)
			end
		end
	end
	if #tokens == 0 then
		if folderName == "Hair" then
			table.insert(tokens, "Hair")
		end
		if pieceName == "Cape" then
			table.insert(tokens, "Cloak")
		elseif string.sub(pieceName, 1, 13) == "ShoulderPlate" then
			table.insert(tokens, "ShoulderGuard")
		elseif
			pieceName == "Hair"
			or pieceName == "Cloak"
			or pieceName == "Belt"
			or pieceName == "ShoulderGuard"
		then
			table.insert(tokens, pieceName)
		end
	end
	local aliases = TOKEN_ALIASES[raceId]
	local names, seen, unknown = {}, {}, {}
	for _, token in tokens do
		local mapped = aliases and aliases[token] or { token }
		for _, name in mapped do
			if not REMOVABLE_PARTS[name] then
				table.insert(unknown, token)
			elseif not seen[name] then
				seen[name] = true
				table.insert(names, name)
			end
		end
	end
	table.sort(names)
	return names, unknown
end

-- The figures the players wear, as finished models for the race-selection screen. The folder exists at once, each race
-- follows in the background when FigureLibrary has built it; never stops this script.
do
	local ok, err = pcall(function()
		require(script.Parent.PreviewFigurePublisher).start()
	end)
	if not ok then
		warn("[Eldoria] preview figures not started: " .. tostring(err))
	end
end

-- Replicate the outfit templates of all races so the race-selection preview can
-- show them. Each set has its own pcall; never stops the script (persistence
-- bridges are created further down).
do
	local previewRoot = ReplicatedStorage:FindFirstChild("EldoriaPreview")
	if not previewRoot then
		previewRoot = Instance.new("Folder")
		previewRoot.Name = "EldoriaPreview"
		previewRoot.Parent = ReplicatedStorage
	end
	for raceId, setName in OUTFIT_BY_RACE do
		local ok, err = pcall(function()
			local old = previewRoot:FindFirstChild(setName)
			if old then
				old:Destroy()
			end
			local folder = Instance.new("Folder")
			folder.Name = setName
			folder:SetAttribute("Race", raceId)
			local warned = {}
			for _, template in VisualAssets.GetOutfitTemplates(setName) do
				local clone = template:Clone()
				local names, unknown = resolveRemovals(
					raceId,
					template.Name,
					template.Parent and template.Parent.Name or "",
					template:GetAttribute("Replaces")
				)
				for _, token in unknown do
					if not warned[token] then
						warned[token] = true
						warn(
							`[Eldoria] Outfit {setName}: unknown Replaces token "{token}" on {template.Name}`
						)
					end
				end
				clone:SetAttribute("RemoveParts", table.concat(names, ","))
				clone.Parent = folder
			end
			folder.Parent = previewRoot -- populated before parenting
		end)
		if not ok then
			warn("[Eldoria] Could not build outfit preview " .. setName .. ": " .. tostring(err))
		end
	end
end

local function applyOutfit(character, raceId)
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	-- The appearance step yields; the character or race may have changed meanwhile.
	if player.Character ~= character or selectedRaces[player] ~= raceId then
		return
	end
	local setName = OUTFIT_BY_RACE[raceId]
	if not setName then
		pcall(VisualAssets.ClearOutfit, character)
		return
	end
	local ok, result = pcall(VisualAssets.ApplyOutfit, character, setName)
	if not ok then
		warn("[Eldoria] Could not apply outfit: " .. tostring(result))
		return
	end
	-- Remove procedural BaseParts only where an outfit piece replaced them.
	-- Accessories are never touched (the kit has an Accessory named Belt).
	local replaced = {}
	for _, piece in result.applied do
		local names = resolveRemovals(raceId, piece.Name, piece.Folder, piece.Replaces)
		for _, name in names do
			-- A helmet must not remove the hair: the helmet is hidden until armor is equipped.
			if
				EquipmentVisualDefs.isRaceFeature(piece.Name) or not EquipmentVisualDefs.isRaceFeature(name)
			then
				replaced[name] = true
			end
		end
	end
	for _, child in character:GetChildren() do
		if child:IsA("BasePart") and replaced[child.Name] then
			child:Destroy()
		end
	end
end

-- Body parts that show skin on the standard body (the others are cloth); a custom body is all skin.
local SKIN_PARTS = {
	"Head",
	"LeftUpperArm",
	"RightUpperArm",
	"LeftLowerArm",
	"RightLowerArm",
	"LeftHand",
	"RightHand",
	"LeftLowerLeg",
	"RightLowerLeg",
	"LeftFoot",
	"RightFoot",
}
local CLOTHED_PARTS = { "UpperTorso", "LowerTorso", "LeftUpperLeg", "RightUpperLeg" }
-- Outfit pieces that are skin themselves; their colour multiplies the vertex colours.
local SKIN_PIECES = { Elf_Ears = true, Orc_BrowRidge = true }
local BASE_COLOR_ATTRIBUTE = "EldoriaLookBaseColor"

local function hasTemplates(option)
	if option.figure then
		return FigureLibrary.isBuilt(option.id)
	end
	if option.kit then
		-- A body option needs the kit of the body it selects.
		return FigureLibrary.kitReady(option.kit, option.selectsBody or option.body)
	end
	for _, piece in option.pieces do
		if not VisualAssets.GetPiece(piece.folder, piece.name) then
			return false
		end
	end
	return true
end

local function applySkin(character, raceId, setName, option)
	local default = LookData.RACES[raceId].skin.options[1].color
	local color = option.color
	local tint = Color3.new(color[1] / default[1], color[2] / default[2], color[3] / default[3])
	local skin = Color3.fromRGB(color[1], color[2], color[3])
	local custom = character:GetAttribute("EldoriaCustomBody") == true
	local function paint(names)
		for _, name in names do
			local part = character:FindFirstChild(name)
			if part then
				-- A custom body carries its skin in vertex colours, so it is tinted, not painted.
				part.Color = if custom then tint else skin
			end
		end
	end
	paint(SKIN_PARTS)
	if custom then
		paint(CLOTHED_PARTS)
	end
	for _, child in character:GetChildren() do
		if child.Name == "ElfEar" and child:IsA("BasePart") then
			child.Color = skin -- the procedural ears of an elf without the kit
		elseif SKIN_PIECES[child.Name] and child:GetAttribute("EldoriaOutfit") == setName then
			local handle = child:FindFirstChild("Handle")
			if handle then
				-- Always multiplied from the stored colour, so a second change does not darken further.
				local base = handle:GetAttribute(BASE_COLOR_ATTRIBUTE)
				if not base then
					base = handle.Color
					handle:SetAttribute(BASE_COLOR_ATTRIBUTE, base)
				end
				handle.Color = Color3.new(base.R * tint.R, base.G * tint.G, base.B * tint.B)
			end
		end
	end
end

-- Draws the stored choice of the player on an already dressed character. Only chosen slots are touched, and
-- nothing but the look: no yields, no health, speed, tools or equipment.
local function refreshLook(character, raceId)
	local player = Players:GetPlayerFromCharacter(character)
	local chosen = player and looks.get(player, raceId)
	local setName = OUTFIT_BY_RACE[raceId]
	if not chosen or not setName then
		return
	end
	local slots = LookData.RACES[raceId]
	local options = {}
	for slot, optionId in chosen do
		if LookData.ON_FIGURE[slot] then
			continue -- drawn by applyRace (wearFigure)
		end
		options[slot] = LookData.option(raceId, slot, optionId)
		if not hasTemplates(options[slot]) then
			warn("[Eldoria] Look pieces missing for " .. raceId .. " " .. slot .. " " .. optionId)
			return
		end
	end

	-- New pieces go on first: if one cannot be attached, the old look stays.
	local old, added = {}, {}
	for slot in options do
		if slot == "skin" then
			continue
		end
		local catalogued, owned = {}, {}
		for _, candidate in slots[slot].options do
			for _, piece in candidate.pieces do
				catalogued[piece.name] = true
			end
		end
		for _, name in slots[slot].owns do
			owned[name] = true
		end
		for _, child in character:GetChildren() do
			if
				(catalogued[child.Name] and child:GetAttribute("EldoriaOutfit") == setName)
				or (owned[child.Name] and child:IsA("BasePart"))
			then
				old[child] = true
			end
		end
	end
	for slot, option in options do
		for _, piece in option.pieces do
			local accessory, reason = VisualAssets.AttachPiece(character, piece.folder, piece.name, setName)
			if not accessory then
				for _, undo in added do
					undo:Destroy()
				end
				warn("[Eldoria] Could not attach " .. piece.name .. " (" .. slot .. "): " .. tostring(reason))
				return
			end
			table.insert(added, accessory)
		end
	end
	for child in old do
		child:Destroy()
	end
	local hair = options.hair
	if hair and hair.procedural then
		local c = hair.procedural
		CreatureFactory.AttachHair(character, Color3.fromRGB(c[1], c[2], c[3]))
	end
	if options.skin then
		applySkin(character, raceId, setName, options.skin)
	end
end

local function bumpAppearance(character)
	local rev = character:GetAttribute("EldoriaAppearanceRev")
	character:SetAttribute("EldoriaAppearanceRev", (if type(rev) == "number" then rev else 0) + 1)
end

-- The accepted choice for the selected race, so the client marks what the server holds.
local function publishLook(player)
	local raceId = selectedRaces[player]
	local chosen = raceId and looks.get(player, raceId)
	for slot, attribute in LookData.ATTRIBUTES do
		player:SetAttribute(attribute, chosen and chosen[slot])
	end
end

-- Custom full-body meshes per race (Studio folder ServerStorage.EldoriaAssets.BodyMeshes.<Folder>,
-- not Bodies, which holds the per-race HumanoidDescriptions;
-- one MeshPart per R15 part name, bounding boxes equal to the R15 sizes). Trial: Orc only.
local BODY_FOLDER_BY_RACE = {
	Orc = "Orc",
}

-- Humanoid scale values per race for custom bodies (Default = the standard R15 proportions).
local BODY_SCALES = {
	Default = {
		BodyHeightScale = 1,
		BodyWidthScale = 1,
		BodyDepthScale = 1,
		HeadScale = 1,
		BodyTypeScale = 0,
		BodyProportionScale = 0,
	},
	Orc = {
		BodyHeightScale = 1.1,
		BodyWidthScale = 1.25,
		BodyDepthScale = 1.15,
		HeadScale = 0.92,
		BodyTypeScale = 0,
		BodyProportionScale = 0,
	},
}

-- Remembers what the meshes and scales of a race replace, so a change of race can put it back.
local function saveBody(character, humanoid, folder)
	if originalBodies[character] then
		return
	end
	local saved = { parts = {}, scales = {}, face = nil }
	for _, source in folder:GetChildren() do
		local target = character:FindFirstChild(source.Name)
		if target and target:IsA("MeshPart") then
			saved.parts[source.Name] = target:Clone()
		end
	end
	for scaleName in BODY_SCALES.Default do
		local value = humanoid and humanoid:FindFirstChild(scaleName)
		if value and value:IsA("NumberValue") then
			saved.scales[scaleName] = value.Value
		end
	end
	local head = character:FindFirstChild("Head")
	local face = head and head:FindFirstChildOfClass("Decal")
	saved.face = face and face:Clone()
	originalBodies[character] = saved
end

local function restoreBody(character)
	local saved = originalBodies[character]
	if not saved then
		return
	end
	originalBodies[character] = nil
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	for scaleName, scaleValue in saved.scales do
		local value = humanoid and humanoid:FindFirstChild(scaleName)
		if value and value:IsA("NumberValue") then
			value.Value = scaleValue
		end
	end
	for name, original in saved.parts do
		local target = character:FindFirstChild(name)
		if target and target:IsA("MeshPart") then
			local ok, err = pcall(target.ApplyMesh, target, original)
			if not ok then
				warn("[Eldoria] Could not restore body mesh " .. name .. ": " .. tostring(err))
			end
		end
	end
	local head = character:FindFirstChild("Head")
	if saved.face and head and not head:FindFirstChildOfClass("Decal") then
		saved.face.Parent = head
	end
end

-- What the avatar brings along and a figure does not show.
local AVATAR_WEAR = { "Accessory", "Shirt", "Pants", "ShirtGraphic", "CharacterMesh" }

-- The kit clothes for what the player wears now, nil for a race whose kit takes none (HumanKitClothes). The bridge
-- EldoriaGetWorn exists only with its handler, which never yields (Port.startEquipment); without it nothing is worn.
local function wornClothes(player, raceId, body)
	local bridge = raceId == "Human" and ServerStorage:FindFirstChild("EldoriaGetWorn")
	local worn = nil
	if bridge then
		local ok, found = pcall(bridge.Invoke, bridge, player)
		if ok then
			worn = found
		else
			warn("[Eldoria] Could not read the worn items: " .. tostring(found))
		end
	end
	return HumanKitClothes.choice(raceId, body, if type(worn) == "table" then worn else {})
end

-- Wears the player's figure (Elf, Dwarf, Orc) or modular kit (Human, and Orc once its kit is built) from FigureLibrary
-- on the own R15 character.
-- false: none, or it could not be worn (CharacterKitWear has then put the character back).
local function wearFigure(character, player, raceId)
	local life = lives[player]
	life.clothes = nil
	local ok, worn, reason = pcall(function()
		local chosen = looks.get(player, raceId)
		local id, plan, template
		local choice = LookData.kitChoice(raceId, chosen) -- nil for the Orc: kitPlan then takes the kit's first preset
		local body = choice and choice.body
		local kitId = FigureLibrary.kitId(raceId, body)
		if kitId then
			id = "kit_" .. string.lower(kitId)
			-- Read on every wear, so a respawn and a new look keep the clothes.
			local clothes = wornClothes(player, raceId, body)
			for slot, option in clothes or {} do
				choice[slot] = option
			end
			plan, template = FigureLibrary.kitPlan(raceId, choice)
			if not plan then
				return false, nil
			end
			life.clothes = clothes
		else
			id = FigureLibrary.playerPreset(raceId, chosen and chosen.figure)
			if not id then
				return false, nil
			end
			plan, template = FigureLibrary.wearPlan(id)
		end
		local done, problem = CharacterKitWear.wear(character, plan, template)
		if not done then
			return false, problem
		end
		for _, child in character:GetChildren() do
			for _, class in AVATAR_WEAR do
				if child:IsA(class) then
					child:Destroy()
					break
				end
			end
		end
		character:SetAttribute("EldoriaFigure", id)
		MouthLibrary.dress(character)
		character:SetAttribute("EldoriaCustomBody", false)
		character:SetAttribute("EldoriaVisualStatus", "Approved")
		return true, nil
	end)
	if not ok then
		reason = worn
		worn = false
	end
	if reason then
		warn("[Eldoria] Could not wear the " .. raceId .. " figure: " .. tostring(reason))
	end
	return worn
end

-- The engine's grip weld keeps the C0 of the hand it was made on; a figure has another grip position.
local function reseatGrip(character)
	local hand = character:FindFirstChild("RightHand")
	local weld = hand and hand:FindFirstChild("RightGrip")
	local attachment = hand and hand:FindFirstChild("RightGripAttachment")
	if weld and attachment and weld:IsA("Weld") then
		weld.C0 = attachment.CFrame
	end
end

-- The procedural parts and custom body of an earlier race; CreatureFactory and the outfit add only.
local function stripPreviousRace(character)
	-- Also without the attribute: a wear whose rollback failed leaves its snapshot behind.
	local restored, reason = CharacterKitWear.restore(character)
	if restored or reason == "no kit worn" then
		character:SetAttribute("EldoriaFigure", nil)
	else
		warn("[Eldoria] Could not take off the figure: " .. tostring(reason))
	end
	for _, child in character:GetChildren() do
		if child:IsA("BasePart") and REMOVABLE_PARTS[child.Name] then
			child:Destroy()
		end
	end
	restoreBody(character)
	-- A race with an approved body replaced the avatar description; the next one may not have one.
	local original = originalDescriptions[character]
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if original and humanoid then
		originalDescriptions[character] = nil
		local ok, err = pcall(humanoid.ApplyDescriptionResetAsync, humanoid, original)
		if not ok then
			warn("[Eldoria] Could not restore the avatar: " .. tostring(err))
		end
	end
end

-- Replaces the R15 part meshes in place (MeshPart:ApplyMesh keeps joints, size and hitbox).
-- Returns true when every R15 part found got its mesh; false leaves the standard body.
local function applyBodyMeshes(character, raceId)
	local folderName = BODY_FOLDER_BY_RACE[raceId]
	if not folderName then
		return false
	end
	local bodies = ServerStorage.EldoriaAssets:FindFirstChild("BodyMeshes")
	local folder = bodies and bodies:FindFirstChild(folderName)
	if not folder or folder:GetAttribute("ReviewStatus") ~= "Approved" then
		return false
	end
	-- ApplyMesh keeps the part Size, so the avatar scales are set to the race's fixed values
	-- (never the player's own avatar scales, which would stretch the meshes). Humanoid scaling
	-- resizes parts and rig attachments together, so a broader body keeps its joints.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	saveBody(character, humanoid, folder)
	if humanoid then
		local scales = BODY_SCALES[raceId] or BODY_SCALES.Default
		for scaleName, scaleValue in scales do
			local value = humanoid:FindFirstChild(scaleName)
			if value and value:IsA("NumberValue") then
				value.Value = scaleValue
			end
		end
	end
	local applied = 0
	local expected = 0
	for _, source in folder:GetChildren() do
		if source:IsA("MeshPart") then
			expected += 1
		end
		local target = character:FindFirstChild(source.Name)
		if source:IsA("MeshPart") and target and target:IsA("MeshPart") then
			local ok, err = pcall(target.ApplyMesh, target, source)
			if ok then
				target.Color = Color3.new(1, 1, 1) -- vertex colours carry the skin
				applied += 1
			else
				warn(
					"[Eldoria] Could not apply "
						.. raceId
						.. " body mesh "
						.. source.Name
						.. ": "
						.. tostring(err)
				)
			end
		end
	end
	local head = character:FindFirstChild("Head")
	local face = head and head:FindFirstChildOfClass("Decal")
	if face and applied > 0 then
		face:Destroy() -- the mesh carries its own face
	end
	return expected > 0 and applied == expected
end

-- Roblox adds the avatar's clothes after CharacterAdded, then fires CharacterAppearanceLoaded, resets the
-- body colors and parents the character. A look applied before that is overwritten, so it waits for both the
-- event and the parent, but never longer than this.
local APPEARANCE_TIMEOUT = 5

local runQueue -- defined below applyRace

-- Ends a running wait. goOn = false: the waiting applyRace call must not apply its look any more.
local function endWait(life, goOn)
	local thread = life.waiting
	if thread then
		life.waiting = nil
		task.spawn(thread, goOn)
	end
end

local function checkReady(life)
	if life.ready or not life.loaded or not life.character:IsDescendantOf(workspace) then
		return
	end
	life.ready = true
	life.ancestry:Disconnect()
	if life.waiting then
		endWait(life, true)
	elseif life.timedOut then
		life.redo = true -- the avatar arrived after the look: once more, appearance only
		runQueue(life)
	end
end

local function endLife(life)
	lives[life.player] = nil
	originalBodies[life.character] = nil
	originalDescriptions[life.character] = nil
	life.ancestry:Disconnect()
	endWait(life, false)
	CharacterKitWear.release(life.character)
end

-- The record of the player's current character. It ends on respawn and leave.
local function lifeOf(player, character)
	local life = lives[player]
	if life and life.character == character then
		return life
	end
	if life then
		endLife(life)
	end
	life = {
		player = player,
		character = character,
		loaded = false, -- CharacterAppearanceLoaded seen
		ready = false, -- loaded and in the workspace
		timedOut = false, -- a look was applied without waiting any longer
		wanted = false, -- a full applyRace is due
		redo = false, -- an appearance-only applyRace is due
		again = false, -- an appearance-only applyRace for the figure (late assets or a new choice)
		figureWait = false, -- the one thread that waits for the figure assets
		clothes = nil, -- kit clothes of the latest wear (HumanKitClothes), nil without such a kit
	}
	lives[player] = life
	life.ancestry = character.AncestryChanged:Connect(function()
		checkReady(life)
	end)
	return life
end

-- Yields until the avatar is complete or the timeout is over (true), or until the character died, was
-- replaced or another race was chosen (false).
local function waitForAppearance(life, humanoid)
	if life.ready then
		return true
	end
	life.deadline = life.deadline or os.clock() + APPEARANCE_TIMEOUT -- one budget per character
	local remaining = life.deadline - os.clock()
	if remaining <= 0 then
		life.timedOut = true
		return true
	end
	local timer
	timer = task.delay(remaining, function()
		timer = nil
		life.timedOut = true
		endWait(life, true)
	end)
	local died = humanoid and humanoid.Died:Connect(function()
		endWait(life, false)
	end)
	life.waiting = coroutine.running()
	local goOn = coroutine.yield()
	if timer then
		task.cancel(timer)
	end
	if died then
		died:Disconnect()
	end
	return goOn
end

-- The figures load in the background: apply the look once more when they are there. One waiter per character.
local function awaitFigures(life)
	if life.figureWait or FigureLibrary.librarySettled() then
		return
	end
	life.figureWait = true
	task.spawn(function()
		FigureLibrary.awaitLibrarySettled()
		if lives[life.player] == life then
			life.again = true
			runQueue(life)
		end
	end)
end

-- lookOnly: the look again after a late avatar or for the figure, without touching health or speed.
local function applyRace(character, raceId, lookOnly)
	local race = RaceData.Get(raceId)
	if not race then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		return -- never refill or rebuild a dead body (ragdoll); the next spawn applies the race
	end
	if humanoid and not lookOnly then
		humanoid.MaxHealth = race.MaxHealth
		humanoid.Health = race.MaxHealth
		humanoid.WalkSpeed = 16 * race.WalkSpeedMult
	end

	-- Checked after every yield: the player may have died, respawned, left or got another race meanwhile.
	local function isCurrent()
		local player = Players:GetPlayerFromCharacter(character)
		local life = player and lives[player]
		return life ~= nil
			and life.character == character
			and selectedRaces[player] == raceId
			and not (humanoid and humanoid.Health <= 0)
	end

	stripPreviousRace(character) -- yields when it restores the avatar
	if not isCurrent() then
		return
	end

	-- Store bonuses for combat/harvest systems to read
	character:SetAttribute("RaceId", raceId)
	character:SetAttribute("DamageMult", race.DamageMult)
	character:SetAttribute("HarvestBonus", race.HarvestBonus)

	-- Only the look waits for the avatar; what it replaces is remembered after the wait.
	local life = lives[Players:GetPlayerFromCharacter(character)]
	if not waitForAppearance(life, humanoid) or not isCurrent() then
		return
	end

	-- A figure of the player's race replaces the whole look below.
	if not wearFigure(character, life.player, raceId) then
		if FigureLibrary.PLAYER_RACES[raceId] or FigureLibrary.RACE_KITS[raceId] then
			awaitFigures(life)
		end
		-- Appearance: stylized modular race outfit from the CreatureFactory
		-- (matches the Art Direction doc; visuals stay separate from stats)
		local description = VisualAssets.GetBody(raceId)
		local approved = false
		if description and humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then
			originalDescriptions[character] = humanoid:GetAppliedDescription()
			local ok, err = pcall(humanoid.ApplyDescriptionResetAsync, humanoid, description)
			approved = ok
			if not ok then
				warn("[Eldoria] Could not apply " .. raceId .. " body: " .. tostring(err))
			end
			if not isCurrent() then
				return
			end
		end
		if not approved then
			-- pcall: a failure here must not skip the final appearance revision bump below.
			local okAppearance, appearanceErr = pcall(CreatureFactory.ApplyRaceAppearance, character, raceId)
			if not okAppearance then
				warn("[Eldoria] Could not apply " .. raceId .. " appearance: " .. tostring(appearanceErr))
			end
			if not isCurrent() then
				return
			end
		end
		character:SetAttribute("EldoriaVisualStatus", approved and "Approved" or "Prototype")
		if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then
			character:SetAttribute("EldoriaCustomBody", applyBodyMeshes(character, raceId))
		end
		applyOutfit(character, raceId)
		-- pcall: a failure here must not skip the final appearance revision bump below.
		local okLook, lookErr = pcall(refreshLook, character, raceId)
		if not okLook then
			warn("[Eldoria] Could not apply the chosen look: " .. tostring(lookErr))
		end
	end

	-- Floating race title above the head
	local head = character:FindFirstChild("Head")
	if head then
		local old = head:FindFirstChild("RaceTitle")
		if old then
			old:Destroy()
		end
		local billboard = Instance.new("BillboardGui")
		billboard.Name = "RaceTitle"
		billboard.Size = UDim2.fromOffset(140, 24)
		billboard.StudsOffset = Vector3.new(0, 2.6, 0)
		billboard.AlwaysOnTop = true
		billboard.Parent = head
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = race.Name
		label.TextColor3 = Color3.fromRGB(230, 220, 190)
		label.Font = Enum.Font.GothamBold
		label.TextSize = 14
		label.TextStrokeTransparency = 0.4
		label.Parent = billboard
	end

	reseatGrip(character)

	-- S5b: appearance revision, bumped LAST (after the outfit and every yield above) so the
	-- equipment visuals applier rebuilds the worn armor on the final body and outfit.
	bumpAppearance(character)
end

local function onCharacterAdded(player, character)
	if not connections[player] or player.Character ~= character then
		return -- not joined yet (onPlayerAdded calls again), already left, or replaced before this ran
	end
	local life = lifeOf(player, character)
	local raceId = selectedRaces[player]
	if not raceId or (life.applyingRace == raceId and not life.wanted) then
		return -- nothing to apply, or this very race is being applied
	end
	life.wanted = true
	endWait(life, false) -- an earlier race that still waits gives way
	runQueue(life)
end

-- One applyRace at a time per character; a request during a run is applied after it, the latest race wins.
function runQueue(life)
	if life.running then
		return
	end
	life.running = true
	local player, character = life.player, life.character
	-- applyRace yields; the count keeps a change of race out until it is done.
	applying[player] = (applying[player] or 0) + 1
	while lives[player] == life and (life.wanted or life.redo or life.again) do
		local raceId = selectedRaces[player]
		local lookOnly = not life.wanted
		if life.redo then
			-- Taken from the body before the avatar arrived: worthless now.
			originalBodies[character] = nil
			originalDescriptions[character] = nil
		end
		life.wanted, life.redo, life.again = false, false, false
		if raceId then
			life.applyingRace = raceId
			local ok, err = pcall(applyRace, character, raceId, lookOnly)
			life.applyingRace = nil
			if not ok then
				warn("[Eldoria] Could not apply " .. raceId .. ": " .. tostring(err))
			end
		end
	end
	applying[player] = if applying[player] and applying[player] > 1 then applying[player] - 1 else nil
	life.running = false
end

Remotes.SelectRace.OnServerEvent:Connect(function(player, raceId)
	if not RaceData.Get(raceId) then
		return
	end
	-- The race is chosen in the hub, before a gate; in a realm it only arrives through EldoriaSetRace.
	if isRealm then
		Remotes.Notify:FireClient(player, "You can only choose your path in the hub.", "yellow")
		return
	end
	-- #12 slice 1b: no race change (and no EldoriaRaceChanged) until the profile load state is exactly
	-- "Ready"; nil, "Loading" and "Failed" refuse. The EldoriaSetRace bridge below stays ungated (it is
	-- the persistence apply path and fires while "Loading").
	if not LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState")) then
		Remotes.Notify:FireClient(
			player,
			"Your profile is not loaded yet; you cannot choose a path now.",
			"yellow"
		)
		return
	end
	local choice = LoadReadiness.raceChoice(
		role,
		selectedRaces[player],
		raceId,
		transit ~= nil and transit.isTravelling(player),
		applying[player] ~= nil
	)
	if choice == "chosen" then
		Remotes.Notify:FireClient(player, "You have already chosen your path this session.", "yellow")
		return
	elseif choice == "travelling" then
		Remotes.Notify:FireClient(player, "You are already travelling.", "yellow")
		return
	elseif choice == "busy" then
		Remotes.Notify:FireClient(player, "Please wait a moment.", "yellow")
		return
	elseif choice == "same" then
		return
	end
	selectedRaces[player] = raceId
	player:SetAttribute(RACE_ATTRIBUTE, raceId)
	publishLook(player)
	local raceChanged = ServerStorage:FindFirstChild("EldoriaRaceChanged")
	if raceChanged then
		raceChanged:Fire(player, raceId)
	end
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
	Remotes.Notify:FireClient(
		player,
		{ key = "look.race_chosen", args = { name = { key = "race." .. raceId .. ".name" } } },
		"green"
	)
end)

-- Look changes are allowed everywhere, also in realms. Created at runtime (the Remotes folder is Studio-authored).
local lookFolder = ReplicatedStorage.Eldoria:FindFirstChild("LookRemotes")
if not lookFolder then
	lookFolder = Instance.new("Folder")
	lookFolder.Name = "LookRemotes"
	lookFolder.Parent = ReplicatedStorage.Eldoria
end
local lookRemote = lookFolder:FindFirstChild("SelectLook")
if not lookRemote then
	lookRemote = Instance.new("RemoteEvent")
	lookRemote.Name = "SelectLook"
	lookRemote.Parent = lookFolder
end

lookRemote.OnServerEvent:Connect(function(player, raceId, slot, optionId)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local accepted = looks.select(player, raceId, slot, optionId, {
		ready = LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState")),
		race = selectedRaces[player],
		alive = humanoid ~= nil and humanoid.Health > 0,
		hasTemplates = hasTemplates,
	})
	if not accepted then
		return
	end
	publishLook(player)
	local life = lives[player]
	if LookData.ON_FIGURE[slot] then
		if life and life.character == character then
			life.again = true
			runQueue(life)
		end
		return
	end
	-- A running applyRace reads the latest choice itself; a character without the race yet gets it there.
	-- On a figure the choice is only stored.
	if
		life
		and life.character == character
		and not life.running
		and character:GetAttribute("RaceId") == raceId
		and character:GetAttribute("EldoriaFigure") == nil
	then
		local ok, err = pcall(refreshLook, character, raceId)
		if not ok then
			warn("[Eldoria] Could not apply the chosen look: " .. tostring(err))
		end
		bumpAppearance(character)
	end
end)

local function onPlayerAdded(player)
	if connections[player] then
		return
	end
	connections[player] = {
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end),
		player.CharacterAppearanceLoaded:Connect(function(character)
			if player.Character == character then
				local life = lifeOf(player, character)
				life.loaded = true
				checkReady(life)
			end
		end),
		player.CharacterRemoving:Connect(function(character)
			local life = lives[player]
			if life and life.character == character then
				endLife(life)
			end
		end),
	}
	local character = player.Character
	if character then
		-- The event may have fired before this connection.
		local life = lifeOf(player, character)
		life.loaded = life.loaded or player:HasAppearanceLoaded()
		checkReady(life)
		onCharacterAdded(player, character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
	selectedRaces[player] = nil
	looks.forget(player)
	applying[player] = nil
	for _, connection in connections[player] or {} do
		connection:Disconnect()
	end
	connections[player] = nil
	if lives[player] then
		endLife(lives[player])
	end
end)

-- ========================= PERSISTENCE BRIDGES =========================
-- Used by EldoriaPersistence to load and save the chosen race.

local getRaceFunc = Instance.new("BindableFunction")
getRaceFunc.Name = "EldoriaGetRace"
getRaceFunc.Parent = ServerStorage

-- The look bridges of the transit (ADR 0024). Created before EldoriaSetRace, which persistence waits for.
local getLookFunc = Instance.new("BindableFunction")
getLookFunc.Name = "EldoriaGetLook"
getLookFunc.Parent = ServerStorage

local setLookEvent = Instance.new("BindableEvent")
setLookEvent.Name = "EldoriaSetLook"
setLookEvent.Parent = ServerStorage

getLookFunc.OnInvoke = function(player)
	local raceId = selectedRaces[player]
	return raceId and looks.get(player, raceId)
end

setLookEvent.Event:Connect(function(player, raceId, look)
	-- No connections: the player has left (or is no player of this script).
	if not connections[player] or not looks.seed(player, raceId, look) then
		return
	end
	publishLook(player)
	local life = lives[player]
	if selectedRaces[player] == raceId and life and life.character == player.Character then
		life.again = true
		runQueue(life)
	end
end)

-- Fired by the equipment owner's change hook (Port.startEquipment). Dresses the kit again only when its clothes differ;
-- a character without a kit wear yet reads the worn items itself.
local wornChangedEvent = Instance.new("BindableEvent")
wornChangedEvent.Name = "EldoriaWornChanged"
wornChangedEvent.Parent = ServerStorage

wornChangedEvent.Event:Connect(function(player)
	local life = lives[player]
	local raceId = selectedRaces[player]
	if not (life and life.clothes and raceId and life.character == player.Character) then
		return
	end
	local clothes = wornClothes(player, raceId, LookData.body(raceId, looks.get(player, raceId)))
	if clothes and not HumanKitClothes.same(clothes, life.clothes) then
		life.again = true
		runQueue(life)
	end
end)

local setRaceEvent = Instance.new("BindableEvent")
setRaceEvent.Name = "EldoriaSetRace"
setRaceEvent.Parent = ServerStorage

local raceChangedEvent = Instance.new("BindableEvent")
raceChangedEvent.Name = "EldoriaRaceChanged"
raceChangedEvent.Parent = ServerStorage

getRaceFunc.OnInvoke = function(player)
	return selectedRaces[player]
end

setRaceEvent.Event:Connect(function(player, raceId)
	if typeof(player) == "Instance" and player:IsA("Player") and RaceData.Get(raceId) then
		selectedRaces[player] = raceId
		player:SetAttribute(RACE_ATTRIBUTE, raceId)
		publishLook(player)
		raceChangedEvent:Fire(player, raceId)
		if player.Character then
			onCharacterAdded(player, player.Character)
		end
	end
end)
