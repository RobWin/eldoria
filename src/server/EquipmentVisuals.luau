--!strict
--[[
	Equipment visuals S5b (docs/INVENTORY-DESIGN.md "S5b"): server applier that SHOWS worn armor on the
	R15 character. DISPLAY ONLY, never authoritative: it reads the equipment owner's view and writes
	nothing back; no durable value depends on it. Placeholder primitives from EquipmentVisualDefs.

	EquipmentVisuals.start(deps) -> controller { markDirty(p), refresh(), forget(p), destroy() }
	  deps.view(p) -> { { slot, instanceId, itemId } }  (required; EquipmentOwner view)
	  deps.warn(text)                                    (optional diagnostics sink)
	  deps.defs / deps.resolver                          (optional; default ReplicatedStorage.Eldoria)
	  deps.mesh(itemId) -> (part clone, { size }) or nil  (optional; instead of the primitives, defs with a mesh fit)
	  deps.kitFor(player) -> kit?                        (optional; the Port injects it. kit = { headgear = (itemId) ->
	                                                  (layers, libraryFolder)?, buildLayer, lookTexture }: the kit
	                                                  headgear of a worn head item, see "Kit head" below)
	markDirty only sets a per-player dirty flag and schedules ONE coalesced task.defer per player, so
	it never yields inside the owner call chain (EquipmentOwner onChanged). Players are tracked only
	from PlayerAdded to PlayerRemoving; markDirty/forget for an untracked player are ignored.

	refresh marks every tracked player dirty (a mesh became ready).

	EquipmentVisuals.apply(character, list, defs, resolver, kit?, meshOf?) rebuilds synchronously:
	  1. restores every piece this applier hid (EldoriaHiddenBy / EldoriaPrevTransparency),
	  2. destroys the old Folder EldoriaArmor (ALWAYS: ApplyRaceAppearance recolours every BasePart and
	     destroys Accessories, so a rebuild never skips as "unchanged"),
	  3. resolves build/hide lists (EquipmentVisualResolver) against the hideable race pieces,
	  4. builds one Model Armor_<slot> per worn slot off-tree (parts welded with Weld to the R15 limbs,
	     C0 = offset x the limb's CURRENT Size; missing limbs are skipped) and parents the folder once,
	  5. hides matching race pieces, and every hideable piece that is not a race feature
	     (EldoriaHiddenBy = "base": the character wears only what is equipped; underclothes are never hidden), ONLY by
	     Transparency = 1 (never destroyed). Hideable: direct
	     children named in REMOVABLE_PARTS (copy of EldoriaRaceSystem) and Accessories with the
	     attribute EldoriaOutfit (all their BaseParts).
	Rebuild triggers: markDirty (owner state write), CharacterAdded (respawn with existing equipment)
	and the character attribute EldoriaAppearanceRev (bumped last in EldoriaRaceSystem applyRace).
	A character that wears a figure (attribute EldoriaFigure) shows only the offhand slot: the armor primitives do not fit
	the figure, the shield stays because ShieldWatch reads Armor_offhand.
	Head on a figure: two figures also show the head slot. The Robelior man (EldoriaFigure == "kit_human_m_robelior") wears
	the armor primitives of the item, sized from his real Head and with rounded balls (a Ball part is only as wide as its
	smallest axis and would vanish in the skull); while it is worn his hairstyle layers are hidden like the topknot below.
	Kit head: the other one is the head slot of a dwarf in the uploaded kit (EldoriaFigure == "kit_dwarf"; no player wears
	it now, Dwarf players have a figure, on which worn head items stay hidden) with a
	kit passed in: kit.headgear(itemId) gives the kit headgear layers of that item (IronHelm = dwarf_helm, LeatherCap =
	miner_cap; KitHeadgear), built by CharacterKitWear.buildLayer and welded to the kit's Head inside Model Armor_head
	(Slot, ItemId, EldoriaArmorVisual like every armor visual, so the inventory portrait picks it up). An unmapped head
	item stays hidden. While it is worn the cosmetic topknot (kit layers with attribute Slot = "headgear" in the folder
	CharacterKitLayers; HEAD_LAYERS) is hidden by Transparency = 1 with the same EldoriaHiddenBy / EldoriaPrevTransparency attributes
	and restored on the next rebuild; a kit re-wear creates new layers and the next rebuild hides them again.
	A character without a Parent stays dirty and retries ONCE through a single AncestryChanged handler.
All connections are disconnected on CharacterRemoving / Destroying, PlayerRemoving and destroy().
]]

local EquipmentVisuals = {}

-- Same names as EldoriaRaceSystem REMOVABLE_PARTS (a test keeps both lists equal).
local REMOVABLE_PARTS: { [string]: boolean } = {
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

local SHAPES: { [string]: boolean } = { Block = true, Ball = true, Cylinder = true }

local FOLDER_NAME = "EldoriaArmor"
local KIT_FIGURE = "kit_dwarf" -- EldoriaFigure of a dwarf in the uploaded kit (not worn by players now)
local ROBELIOR_FIGURE = "kit_human_m_robelior" -- EldoriaFigure of the Robelior male human
local KIT_LAYERS = "CharacterKitLayers" -- Folder of CharacterKitWear
-- [EldoriaFigure] = attribute Slot of the kit layers that a worn head item hides.
local HEAD_LAYERS: { [string]: { [string]: boolean } } = {
	[KIT_FIGURE] = { headgear = true },
	[ROBELIOR_FIGURE] = { headgear = true, hairstyle = true },
}
-- Every slot of HEAD_LAYERS: a restore does not depend on the figure worn now.
local ALL_HEAD_LAYERS: { [string]: boolean } = { headgear = true, hairstyle = true }
local MIN_SIZE = 0.05
-- The default R15 forearm: a figure's thinner arm must not shrink the shield.
local SHIELD_REFERENCE = { x = 1.001, y = 1.118, z = 1.002 }

local function finite(x: any): boolean
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end

-- Hideable race pieces: { { name, token, parts = { BasePart } } }.
local function hideablePieces(character: any, defs: any): { any }
	local pieces = {}
	for _, child in character:GetChildren() do
		local parts = {}
		if child:IsA("BasePart") and REMOVABLE_PARTS[child.Name] then
			table.insert(parts, child)
		elseif child:IsA("Accessory") and child:GetAttribute("EldoriaOutfit") ~= nil then
			for _, d in child:GetDescendants() do
				if d:IsA("BasePart") then
					table.insert(parts, d)
				end
			end
		end
		if #parts > 0 then
			local token = defs.outfitToken(child.Name)
			table.insert(pieces, { name = child.Name, token = token, parts = parts })
		end
	end
	return pieces
end

-- Parts of the worn kit whose attribute Slot is one of `slots`: the cosmetic headgear (topknot) and the hairstyle.
local function kitHeadParts(character: any, slots: { [string]: boolean }): { any }
	local parts = {}
	local folder = character:FindFirstChild(KIT_LAYERS)
	if folder ~= nil then
		for _, child in folder:GetChildren() do
			if child:IsA("BasePart") and slots[child:GetAttribute("Slot") or ""] then
				table.insert(parts, child)
			end
		end
	end
	return parts
end

local function restorePart(part: any)
	if part:GetAttribute("EldoriaHiddenBy") ~= nil then
		local prev = part:GetAttribute("EldoriaPrevTransparency")
		part.Transparency = if finite(prev) then prev else 0
		part:SetAttribute("EldoriaHiddenBy", nil)
		part:SetAttribute("EldoriaPrevTransparency", nil)
	end
end

local function hidePart(part: any, bySlot: string)
	if part:GetAttribute("EldoriaHiddenBy") == nil then
		part:SetAttribute("EldoriaPrevTransparency", part.Transparency)
	end
	part:SetAttribute("EldoriaHiddenBy", bySlot)
	part.Transparency = 1
end

-- Undo every hide of this applier (any hideable piece or kit head layer carrying EldoriaHiddenBy).
local function restoreHidden(character: any, defs: any)
	for _, piece in hideablePieces(character, defs) do
		for _, part in piece.parts do
			restorePart(part)
		end
	end
	for _, part in kitHeadParts(character, ALL_HEAD_LAYERS) do
		restorePart(part)
	end
end

-- The uploaded mesh of the item on its limb, in studs. False = not loaded or no such limb: the primitives are built.
local function buildMesh(character: any, item: any, defs: any, meshOf: any, model: any): boolean
	local fit = item.spec.mesh
	local limb = fit and meshOf and character:FindFirstChild(fit.attachTo)
	if not limb or not limb:IsA("BasePart") then
		return false
	end
	local part, entry = meshOf(item.itemId)
	if not part or not entry then
		return false
	end
	part.Name = "ArmorPart1"
	part.Size = Vector3.new(entry.size.x, entry.size.y, entry.size.z)
	part.Anchored = false
	part.Massless = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	local c0 = CFrame.Angles(0, 0, math.rad(defs.shieldRoll(character:GetAttribute("RaceId"))))
		* CFrame.new(fit.offset.x, fit.offset.y, fit.offset.z)
	part.CFrame = limb.CFrame * c0
	local weld = Instance.new("Weld")
	weld.Name = "ArmorWeld"
	weld.Part0 = limb
	weld.Part1 = part
	weld.C0 = c0
	weld.Parent = part
	part.Parent = model
	return true
end

-- sizeFrom: limb size for the part sizes instead of the real limb's; offsets always follow the real limb.
-- ellipsoids: a Ball fills its whole size, through a sphere mesh; else it is a sphere of its smallest axis.
local function buildSlot(
	character: any,
	item: any,
	defs: any,
	sizeFrom: any?,
	meshOf: any,
	ellipsoids: boolean?
): any
	local model = Instance.new("Model")
	model.Name = "Armor_" .. item.slot
	model:SetAttribute("Slot", item.slot)
	model:SetAttribute("ItemId", item.itemId)
	model:SetAttribute("EldoriaArmorVisual", true)
	if buildMesh(character, item, defs, meshOf, model) then
		return model
	end
	local spec = item.spec
	local c = defs.color(spec.colorKey) or { r = 128, g = 128, b = 128 }
	local color = Color3.fromRGB(c.r, c.g, c.b)
	for i, p in spec.parts do
		if i > defs.MAX_PARTS then
			break
		end
		local limb = character:FindFirstChild(p.attachTo)
		if limb ~= nil and limb:IsA("BasePart") and SHAPES[p.shape] then
			local ls = limb.Size
			local from = sizeFrom or ls
			local sx, sy, sz = p.size.x * from.X, p.size.y * from.Y, p.size.z * from.Z
			local ox, oy, oz = p.offset.x * ls.X, p.offset.y * ls.Y, p.offset.z * ls.Z
			local rot = p.rotation
			local rx, ry, rz = 0, 0, 0
			if rot ~= nil then
				rx, ry, rz = math.rad(rot.x), math.rad(rot.y), math.rad(rot.z)
			end
			if
				finite(sx)
				and finite(sy)
				and finite(sz)
				and finite(ox)
				and finite(oy)
				and finite(oz)
				and finite(rx)
				and finite(ry)
				and finite(rz)
			then
				local part = Instance.new("Part")
				part.Name = "ArmorPart" .. i
				if ellipsoids and p.shape == "Ball" then
					part.Shape = Enum.PartType.Block
					local sphere = Instance.new("SpecialMesh")
					sphere.MeshType = Enum.MeshType.Sphere
					sphere.Parent = part
				else
					part.Shape = (Enum.PartType :: any)[p.shape]
				end
				part.Size =
					Vector3.new(math.max(sx, MIN_SIZE), math.max(sy, MIN_SIZE), math.max(sz, MIN_SIZE))
				part.Color = color
				part.Material = Enum.Material.SmoothPlastic
				part.Anchored = false
				part.Massless = true
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				local c0 = CFrame.new(ox, oy, oz)
				if rot ~= nil then
					c0 = c0 * CFrame.Angles(rx, ry, rz)
				end
				part.CFrame = limb.CFrame * c0
				local weld = Instance.new("Weld")
				weld.Name = "ArmorWeld"
				weld.Part0 = limb
				weld.Part1 = part
				weld.C0 = c0
				weld.Parent = part
				part.Parent = model
			end
		end
	end
	return model
end

-- Model Armor_head of a kit figure from the kit headgear layers of the item; nil without any (the item stays hidden).
local function buildKitHead(character: any, item: any, defs: any, kit: any): any?
	local okLayers, layers, library = pcall(kit.headgear, item.itemId)
	if not okLayers or type(layers) ~= "table" or library == nil then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Armor_" .. item.slot
	model:SetAttribute("Slot", item.slot)
	model:SetAttribute("ItemId", item.itemId)
	model:SetAttribute("EldoriaArmorVisual", true)
	local textures: { [string]: string } = {}
	for i, layer in layers do
		if i > defs.MAX_PARTS then
			break
		end
		local host = character:FindFirstChild(layer.part)
		local source = library:FindFirstChild(layer.key)
		if host ~= nil and host:IsA("BasePart") and source ~= nil then
			if layer.look ~= nil and textures[layer.look] == nil then
				textures[layer.look] = kit.lookTexture(library, layer.look) or ""
			end
			local okBuild, part = pcall(kit.buildLayer, host, source, layer, textures)
			if okBuild and part ~= nil then
				part.Parent = model
			end
		end
	end
	if #model:GetChildren() == 0 then
		return nil
	end
	return model
end

-- Synchronous rebuild (see the header). Returns the new folder. kit: optional, see deps.kitFor.
function EquipmentVisuals.apply(
	character: any,
	list: any,
	defs: any,
	resolver: any,
	kit: any?,
	meshOf: any?,
	stampPreview: boolean?
): any
	restoreHidden(character, defs)
	local old = character:FindFirstChild(FOLDER_NAME)
	while old ~= nil do
		old:Destroy()
		old = character:FindFirstChild(FOLDER_NAME)
	end
	local pieces = hideablePieces(character, defs)
	local tokens = {}
	for _, piece in pieces do
		if piece.token ~= nil then
			table.insert(tokens, { name = piece.name, token = piece.token })
		end
	end
	local result = resolver.resolve(list, character:GetAttribute("RaceId"), tokens, defs)

	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	local figureId = character:GetAttribute("EldoriaFigure")
	local figure = figureId ~= nil
	local headWorn = false
	local shieldSize = Vector3.new(SHIELD_REFERENCE.x, SHIELD_REFERENCE.y, SHIELD_REFERENCE.z)
	for i, item in result.build do
		if i > defs.MAX_SLOTS then
			break
		end
		if figure and item.slot ~= "offhand" then
			-- Only the head item of a kit dwarf (kit headgear) and of the Robelior man (primitives) shows; every other
			-- slot stays hidden on a figure.
			local model = nil
			if item.slot == "head" and figureId == KIT_FIGURE and kit ~= nil then
				model = buildKitHead(character, item, defs, kit)
			elseif item.slot == "head" and figureId == ROBELIOR_FIGURE then
				model = buildSlot(character, item, defs, nil, meshOf, true)
			end
			if model ~= nil and #model:GetChildren() > 0 then
				model.Parent = folder
				headWorn = true
			end
			continue
		end
		buildSlot(character, item, defs, if figure then shieldSize else nil, meshOf).Parent = folder
	end

	local hideBy: { [string]: string } = {}
	for _, h in result.hide do
		hideBy[h.token] = h.bySlot
	end
	for _, piece in pieces do
		if defs.isUnderclothes(piece.name) then
			continue -- neither an item token nor the base rule hides underclothes
		end
		local bySlot = piece.token and hideBy[piece.token]
		-- Underclothes: kit clothing and armor never show by themselves, only race features do.
		if bySlot == nil and not defs.isRaceFeature(piece.name) then
			bySlot = "base"
		end
		if bySlot ~= nil then
			for _, part in piece.parts do
				hidePart(part, bySlot)
			end
		end
	end
	if headWorn then
		for _, part in kitHeadParts(character, HEAD_LAYERS[figureId]) do
			hidePart(part, "head")
		end
	end
	if stampPreview then
		folder:SetAttribute(resolver.KEY_ATTRIBUTE, resolver.viewKey(list))
	end
	folder.Parent = character -- built off-tree, parented once
	return folder
end

export type Controller = {
	markDirty: (player: any) -> (),
	refresh: () -> (),
	forget: (player: any) -> (),
	destroy: () -> (),
}

function EquipmentVisuals.start(deps: any): Controller
	assert(type(deps) == "table", "deps required")
	assert(type(deps.view) == "function", "deps.view required")
	assert(deps.warn == nil or type(deps.warn) == "function", "deps.warn must be a function or nil")
	assert(deps.kitFor == nil or type(deps.kitFor) == "function", "deps.kitFor must be a function or nil")
	local view = deps.view
	local warnSink = deps.warn or warn
	-- Test seams: deps.players / deps.task replace the engine services (production passes neither).
	local task = deps.task or task
	local Players = deps.players or game:GetService("Players")
	local defs = deps.defs
	local resolver = deps.resolver
	if defs == nil or resolver == nil then
		local Eldoria = game:GetService("ReplicatedStorage"):WaitForChild("Eldoria")
		defs = defs or require(Eldoria:WaitForChild("EquipmentVisualDefs")) :: any
		resolver = resolver or require(Eldoria:WaitForChild("EquipmentVisualResolver")) :: any
	end

	local function report(text: string)
		pcall(warnSink, "[Eldoria] equipment visuals: " .. text)
	end

	-- [player] = { dirty, scheduled, thread, character, charConns, playerConns }
	local tracked: { [any]: any } = {}

	local function disconnectAll(list: { any })
		for _, conn in list do
			conn:Disconnect()
		end
		table.clear(list)
	end

	local markDirty: (player: any) -> ()

	local function flush(player: any, rec: any)
		rec.scheduled = false
		rec.thread = nil
		if tracked[player] ~= rec or not rec.dirty then
			return
		end
		local character = rec.character
		if character == nil then
			rec.dirty = false
			return
		end
		if character.Parent == nil then
			-- Not parented yet: stay dirty and retry ONCE when the character enters the tree.
			if rec.parentConn == nil then
				local conn: any
				conn = character.AncestryChanged:Connect(function()
					-- AncestryChanged also fires on Destroying: only a parented, still-current character retries.
					if character.Parent == nil or rec.character ~= character then
						return
					end
					conn:Disconnect()
					rec.parentConn = nil
					local at = table.find(rec.charConns, conn)
					if at ~= nil then
						table.remove(rec.charConns, at)
					end
					markDirty(player)
				end)
				rec.parentConn = conn
				table.insert(rec.charConns, conn)
			end
			return
		end
		rec.dirty = false
		local okView, list = pcall(view, player)
		if not okView or type(list) ~= "table" then
			report("view failed: " .. tostring(list))
			list = {}
		end
		local kit = nil
		if deps.kitFor ~= nil then
			local okKit, found = pcall(deps.kitFor, player)
			if okKit and type(found) == "table" then
				kit = found
			end
		end
		local ok, err =
			pcall(EquipmentVisuals.apply, character, list, defs, resolver, kit, deps.mesh, deps.stampPreview)
		if not ok then
			report("rebuild failed: " .. tostring(err))
		end
	end

	function markDirty(player: any)
		local rec = tracked[player]
		if rec == nil then
			return
		end
		rec.dirty = true
		if rec.scheduled then
			return
		end
		rec.scheduled = true
		rec.thread = task.defer(flush, player, rec)
	end

	-- Cancels the pending coalesced flush (if any) and drops the dirty flag.
	local function cancelPending(rec: any)
		if rec.thread ~= nil then
			pcall(task.cancel, rec.thread)
			rec.thread = nil
		end
		rec.scheduled = false
		rec.dirty = false
	end

	local function unbindCharacter(rec: any)
		disconnectAll(rec.charConns)
		rec.parentConn = nil
		rec.character = nil
		cancelPending(rec)
	end

	local function bindCharacter(player: any, rec: any, character: any)
		unbindCharacter(rec)
		rec.character = character
		table.insert(
			rec.charConns,
			character:GetAttributeChangedSignal("EldoriaAppearanceRev"):Connect(function()
				markDirty(player)
			end)
		)
		table.insert(
			rec.charConns,
			character.Destroying:Connect(function()
				if rec.character == character then
					unbindCharacter(rec)
				end
			end)
		)
		markDirty(player)
	end

	local function forget(player: any)
		local rec = tracked[player]
		if rec == nil then
			return
		end
		tracked[player] = nil
		unbindCharacter(rec)
		disconnectAll(rec.playerConns)
		cancelPending(rec)
	end

	local function track(player: any)
		if tracked[player] ~= nil then
			return
		end
		local rec = {
			dirty = false,
			scheduled = false,
			thread = nil,
			parentConn = nil,
			character = nil,
			charConns = {},
			playerConns = {},
		}
		tracked[player] = rec
		table.insert(
			rec.playerConns,
			player.CharacterAdded:Connect(function(character)
				bindCharacter(player, rec, character)
			end)
		)
		table.insert(
			rec.playerConns,
			player.CharacterRemoving:Connect(function(character)
				if rec.character == character then
					unbindCharacter(rec)
				end
			end)
		)
		if player.Character ~= nil then
			bindCharacter(player, rec, player.Character)
		end
	end

	local rootConns = {
		Players.PlayerAdded:Connect(track),
		Players.PlayerRemoving:Connect(forget),
	}
	for _, player in Players:GetPlayers() do
		track(player)
	end

	local controller = {} :: Controller
	controller.markDirty = markDirty
	function controller.refresh()
		for player in tracked do
			markDirty(player)
		end
	end
	controller.forget = forget
	function controller.destroy()
		disconnectAll(rootConns)
		local players = {}
		for player in tracked do
			table.insert(players, player)
		end
		for _, player in players do
			forget(player)
		end
	end
	return controller
end

return EquipmentVisuals
