--!strict
-- Tests for slice S5b: src/server/EquipmentVisuals.luau (server armor applier, display only) on Lune's
-- Roblox Instances (apply) and on fake Players/player/character signals with a pumpable fake
-- task.defer/task.cancel scheduler (start; Studio UNVERIFIED), plus the applyRace appearance-revision
-- order and the Port wiring guards.
-- Subject: { visuals, defs, resolver, roblox, read }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local function count(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local i = string.find(text, needle, at, true)
		if i == nil then
			return n
		end
		n += 1
		at = i + #needle
	end
end

local function close(a: number, b: number): boolean
	return math.abs(a - b) < 1e-4
end

local function worn(slot: string, itemId: string): any
	return { slot = slot, instanceId = slot .. "-id", itemId = itemId }
end

-- A fake R15 character: Head, UpperTorso, LeftFoot (RightFoot missing on purpose), procedural Hair
-- and Beard, outfit accessories Dwarf_Helmet and Elf_Ears, and a non-outfit accessory Hair_Short.
local function character(rb: any): any
	local Instance, Vector3 = rb.Instance, rb.Vector3
	local char = Instance.new("Model")
	char.Name = "Hero"
	char:SetAttribute("RaceId", "Dwarf")
	local function limb(name: string, size: any)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Parent = char
		return p
	end
	limb("Head", Vector3.new(2, 1, 1))
	limb("UpperTorso", Vector3.new(2, 1.6, 1))
	limb("LeftFoot", Vector3.new(1, 0.4, 1))
	local hair = limb("Hair", Vector3.new(1, 1, 1))
	hair.Transparency = 0.2
	limb("Beard", Vector3.new(1, 1, 1))
	local function accessory(name: string, outfit: boolean)
		local acc = Instance.new("Accessory")
		acc.Name = name
		if outfit then
			acc:SetAttribute("EldoriaOutfit", "Eisenwaechter")
		end
		local handle = Instance.new("Part")
		handle.Name = "Handle"
		handle.Parent = acc
		acc.Parent = char
		return acc
	end
	accessory("Dwarf_Helmet", true)
	accessory("Elf_Ears", true)
	accessory("Hair_Short", false)
	return char
end

-- Fake signal: Connect returns an object with Disconnect; Fire runs the connected handlers.
local function signal(): any
	local sig: any = { conns = {} }
	function sig.Connect(self: any, fn: any): any
		local conn: any = { connected = true }
		function conn.Disconnect(me: any)
			me.connected = false
		end
		conn.fn = fn
		table.insert(self.conns, conn)
		return conn
	end
	function sig.Fire(self: any, ...: any)
		for _, conn: any in table.clone(self.conns) do
			if conn.connected then
				conn.fn(...)
			end
		end
	end
	function sig.active(self: any): number
		local n = 0
		for _, conn in self.conns do
			if conn.connected then
				n += 1
			end
		end
		return n
	end
	return sig
end

local function fakeCharacter(parented: boolean): any
	local char: any = { AncestryChanged = signal(), Destroying = signal(), attrs = {} }
	if parented then
		char.Parent = "Workspace"
	end
	function char.GetAttributeChangedSignal(self: any, name: string): any
		if self.attrs[name] == nil then
			self.attrs[name] = signal()
		end
		return self.attrs[name]
	end
	return char
end

local function fakePlayer(existing: any): any
	return { CharacterAdded = signal(), CharacterRemoving = signal(), Character = existing }
end

-- Deterministic stand-in for task.defer / task.cancel: nothing runs until pump().
local function fakeScheduler(): any
	local sched: any = { queue = {}, defers = 0, cancelled = 0 }
	function sched.defer(fn: any, ...: any): any
		local handle: any = { fn = fn, args = table.pack(...), live = true }
		table.insert(sched.queue, handle)
		sched.defers += 1
		return handle
	end
	function sched.cancel(handle: any)
		handle.live = false
		sched.cancelled += 1
	end
	function sched.pump()
		local q = sched.queue
		sched.queue = {}
		for _, handle in q do
			if handle.live then
				handle.live = false
				handle.fn(table.unpack(handle.args, 1, handle.args.n))
			end
		end
	end
	return sched
end

-- Runs body(h) with visuals.apply swapped for a recorder; the original apply is ALWAYS restored.
local function withStart(s: any, existing: { any }, body: (any) -> (), kitFor: any?)
	local original = s.visuals.apply
	local h: any = {
		calls = {},
		warns = {},
		sched = fakeScheduler(),
		players = { PlayerAdded = signal(), PlayerRemoving = signal(), list = existing },
	}
	function h.players.GetPlayers(self: any): { any }
		return self.list
	end
	s.visuals.apply = function(char: any, list: any, _defs: any, _resolver: any, kit: any)
		table.insert(h.calls, { character = char, list = list, kit = kit })
		return nil
	end
	local ok, err = pcall(function()
		h.ctrl = s.visuals.start({
			view = function(_p: any)
				return { worn("head", "IronHelm") }
			end,
			warn = function(text: string)
				table.insert(h.warns, text)
			end,
			defs = s.defs,
			resolver = s.resolver,
			players = h.players,
			task = h.sched,
			kitFor = kitFor,
		})
		body(h)
	end)
	s.visuals.apply = original
	if not ok then
		error(err, 0)
	end
end

-- A kit layer folder like CharacterKitWear makes: topknot (Slot headgear, Transparency 0.25) and beard on the Head.
local function kitLayers(s: any, char: any): any
	local Instance = s.roblox.Instance
	local folder = Instance.new("Folder")
	folder.Name = "CharacterKitLayers"
	for name, slot in { topknot = "headgear", beard = "beard" } do
		local part = Instance.new("Part")
		part.Name = name
		part:SetAttribute("Slot", slot)
		part.Transparency = if name == "topknot" then 0.25 else 0
		part.Parent = folder
	end
	folder.Parent = char
	return folder
end

-- A kit dwarf and a kit that mimics the Port's: the item gives the layers, buildLayer welds a part to the host.
local function kitDwarf(s: any): (any, any)
	local Instance = s.roblox.Instance
	local char = Instance.new("Model")
	char:SetAttribute("EldoriaFigure", "kit_dwarf")
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Parent = char
	kitLayers(s, char)
	local library = Instance.new("Folder")
	for _, key in { "dwarf_helm_a", "dwarf_helm_b", "miner_cap_a" } do
		local source = Instance.new("Part")
		source.Name = key
		source.Parent = library
	end
	local kit: any = {}
	function kit.headgear(itemId: string): (any, any)
		local keys: { string }? = if itemId == "IronHelm"
			then { "dwarf_helm_a", "dwarf_helm_b" }
			elseif itemId == "LeatherCap" then { "miner_cap_a" }
			else nil
		if keys == nil then
			return nil
		end
		local layers = {}
		for _, key in keys do
			table.insert(layers, { part = "Head", key = key, slot = "headgear" })
		end
		return layers, library
	end
	function kit.lookTexture(): string?
		return nil
	end
	function kit.buildLayer(host: any, source: any, layer: any): any
		local part = source:Clone()
		part:SetAttribute("Slot", layer.slot)
		local weld = Instance.new("Weld")
		weld.Part0 = host
		weld.Part1 = part
		weld.Parent = part
		return part
	end
	return char, kit
end

local cases: { Case } = {
	{
		name = "inventory pilot visual stamp identifies confirmed slots and exact weapon instance",
		run = function(s)
			local previewRig = s.roblox.Instance.new("Model")
			local first = { slot = "weapon1", instanceId = "first", itemId = "IronSword" }
			local second = { slot = "weapon1", instanceId = "second", itemId = "IronSword" }
			local armor = { slot = "head", instanceId = "cap", itemId = "LeatherCap" }
			local attribute = s.resolver.KEY_ATTRIBUTE
			local current = s.visuals.apply(previewRig, { first, armor }, s.defs, s.resolver)
			assert(current:GetAttribute(attribute) == nil, "legacy apply does not stamp")
			current = s.visuals.apply(previewRig, { first, armor }, s.defs, s.resolver, nil, nil, true)
			local before = current:GetAttribute(attribute)
			assert(before == s.resolver.viewKey({ armor, first }), "order independent view identity")
			assert(
				s.resolver.matchesHand({ first }, "weapon1", "first", "IronSword"),
				"correct held instance"
			)
			assert(
				not s.resolver.matchesHand({ second }, "weapon1", "first", "IronSword"),
				"old held instance while resolving"
			)
			current = s.visuals.apply(previewRig, { second, armor }, s.defs, s.resolver, nil, nil, true)
			assert(
				current:GetAttribute(attribute) == s.resolver.viewKey({ armor, second }),
				"accept new view"
			)
			assert(current:GetAttribute(attribute) ~= before, "same catalog item still changed instance")
			previewRig:Destroy()
		end,
	},
	{
		name = "S5b apply: slot models, welded massless parts sized by the limb, missing limb skipped",
		run = function(s)
			local char = character(s.roblox)
			local folder = s.visuals.apply(
				char,
				{ worn("head", "IronHelm"), worn("feet", "TravelBoots") },
				s.defs,
				s.resolver
			)
			expect(folder.Parent == char and folder.Name == "EldoriaArmor", "folder parented")
			local head = folder:FindFirstChild("Armor_head")
			expect(head ~= nil and head:IsA("Model"), "Armor_head")
			expect(head:GetAttribute("Slot") == "head" and head:GetAttribute("ItemId") == "IronHelm", "attrs")
			expect(head:GetAttribute("EldoriaArmorVisual") == true, "visual marker")
			local parts = head:GetChildren()
			expect(#parts == 2, "two helm parts, got " .. #parts)
			local headLimb = char:FindFirstChild("Head")
			for _, part in parts do
				expect(part:IsA("Part"), "part")
				expect(part.Anchored == false and part.Massless == true, "unanchored, massless")
				expect(
					part.CanCollide == false and part.CanTouch == false and part.CanQuery == false,
					"no collision/touch/query"
				)
				local weld = part:FindFirstChildOfClass("Weld")
				expect(weld ~= nil and weld.Part0 == headLimb and weld.Part1 == part, "welded to the Head")
			end
			-- IronHelm part 1: size (1.15, 0.9, 1.15) x Head (2, 1, 1); offset (0, 0.3, 0) x Head.
			local first = head:FindFirstChild("ArmorPart1")
			expect(
				close(first.Size.X, 2.3) and close(first.Size.Y, 0.9) and close(first.Size.Z, 1.15),
				"size"
			)
			local c0 = first:FindFirstChildOfClass("Weld").C0.Position
			expect(close(c0.X, 0) and close(c0.Y, 0.3) and close(c0.Z, 0), "C0 offset x limb size")
			local feet = folder:FindFirstChild("Armor_feet")
			expect(feet ~= nil and #feet:GetChildren() == 1, "RightFoot missing -> one boot part")
		end,
	},
	{
		name = "S5b apply: on a figure only the offhand is built, sized like the default forearm on the real limb",
		run = function(s)
			local char = character(s.roblox)
			local arm = s.roblox.Instance.new("Part")
			arm.Name = "LeftLowerArm"
			arm.Size = s.roblox.Vector3.new(0.6, 0.9, 0.5)
			arm.Parent = char
			local list = { worn("offhand", "WoodenShield"), worn("head", "IronHelm") }
			local function disc(folder: any): any
				return folder:FindFirstChild("Armor_offhand"):FindFirstChild("ArmorPart1")
			end
			local plain = disc(s.visuals.apply(char, list, s.defs, s.resolver))
			expect(close(plain.Size.Y, 1.8 * 0.9) and close(plain.Size.Z, 1.8 * 0.5), "without a figure")
			char:SetAttribute("EldoriaFigure", "orc_scout_v1")
			local folder = s.visuals.apply(char, list, s.defs, s.resolver)
			expect(#folder:GetChildren() == 1, "offhand only")
			local part = disc(folder)
			expect(
				close(part.Size.X, 0.15 * 1.001)
					and close(part.Size.Y, 1.8 * 1.118)
					and close(part.Size.Z, 1.8 * 1.002),
				"reference size"
			)
			local c0 = part:FindFirstChildOfClass("Weld").C0.Position
			expect(close(c0.Z, -0.7 * 0.5), "offset from the real limb")
			char:SetAttribute("EldoriaFigure", nil)
			folder = s.visuals.apply(char, list, s.defs, s.resolver)
			expect(#folder:GetChildren() == 2, "all slots again")
		end,
	},
	{
		name = "S5b apply: a part with a rotation (the shield disc) turns C0 and the part, parts without one stay unturned",
		run = function(s)
			local char = character(s.roblox)
			local arm = s.roblox.Instance.new("Part")
			arm.Name = "LeftLowerArm"
			arm.Size = s.roblox.Vector3.new(1, 1.2, 1)
			arm.Parent = char
			local folder = s.visuals.apply(
				char,
				{ worn("offhand", "WoodenShield"), worn("head", "IronHelm") },
				s.defs,
				s.resolver
			)
			local disc = folder:FindFirstChild("Armor_offhand"):FindFirstChild("ArmorPart1")
			expect(disc ~= nil, "shield disc built")
			local weld = disc:FindFirstChildOfClass("Weld")
			-- Cylinder axis (part X) must end on the limb's Z axis (forward at rest) after the 90 degree turn about Y.
			local axis = weld.C0:VectorToWorldSpace(s.roblox.Vector3.new(1, 0, 0))
			expect(
				close(axis.X, 0) and close(axis.Y, 0) and close(math.abs(axis.Z), 1),
				"disc axis along limb Z"
			)
			local pos = weld.C0.Position
			expect(close(pos.X, 0) and close(pos.Y, 0) and close(pos.Z, -0.7), "offset unchanged by the turn")
			local part = disc.CFrame:VectorToWorldSpace(s.roblox.Vector3.new(1, 0, 0))
			local expected = (arm.CFrame * weld.C0):VectorToWorldSpace(s.roblox.Vector3.new(1, 0, 0))
			expect(
				close(part.X, expected.X) and close(part.Y, expected.Y) and close(part.Z, expected.Z),
				"part.CFrame"
			)
			for _, name in { "ArmorPart1", "ArmorPart2" } do
				local helm = folder:FindFirstChild("Armor_head"):FindFirstChild(name)
				local c0 = helm:FindFirstChildOfClass("Weld").C0
				local x = c0:VectorToWorldSpace(s.roblox.Vector3.new(1, 0, 0))
				local y = c0:VectorToWorldSpace(s.roblox.Vector3.new(0, 1, 0))
				expect(close(x.X, 1) and close(x.Y, 0) and close(x.Z, 0), "helm unrotated X, " .. name)
				expect(close(y.X, 0) and close(y.Y, 1) and close(y.Z, 0), "helm unrotated Y, " .. name)
			end
		end,
	},
	{
		name = "S5b apply: a loaded shield mesh replaces the primitives, in studs; without mesh or fit they stay",
		run = function(s)
			local char = character(s.roblox)
			char:SetAttribute("RaceId", "Human")
			local arm = s.roblox.Instance.new("Part")
			arm.Name = "LeftLowerArm"
			arm.Size = s.roblox.Vector3.new(0.6, 0.9, 0.5)
			arm.Parent = char
			local asked: { string } = {}
			local loaded = true
			local function meshOf(itemId: string): (any, any)
				table.insert(asked, itemId)
				if not loaded then
					return nil, nil
				end
				local part = s.roblox.Instance.new("Part")
				part:SetAttribute("Mesh", itemId)
				return part, { size = { x = 1.51, y = 1.683, z = 1.429 } }
			end
			local list = { worn("offhand", "ShieldHumanHeater"), worn("head", "IronHelm") }
			local function offhand(): any
				local folder = s.visuals.apply(char, list, s.defs, s.resolver, nil, meshOf)
				return folder:FindFirstChild("Armor_offhand")
			end
			for _, figure in ipairs({ false, true }) do
				char:SetAttribute("EldoriaFigure", if figure then "orc_scout_v1" else nil)
				local model = offhand()
				expect(#model:GetChildren() == 1, "the mesh only")
				local part = model:FindFirstChild("ArmorPart1")
				expect(part:GetAttribute("Mesh") == "ShieldHumanHeater", "the clone")
				expect(close(part.Size.X, 1.51) and close(part.Size.Z, 1.429), "studs, not limb multiples")
				expect(part.Massless and not (part.Anchored or part.CanCollide or part.CanQuery), "inert")
				local weld = part:FindFirstChildOfClass("Weld")
				local CF = s.roblox.CFrame
				local wanted = CF.Angles(0, 0, math.rad(-148.7)) * CF.new(0, -0.1565, -0.1276)
				expect(weld.Part0 == arm and weld.Part1 == part, "on the forearm")
				expect((weld.C0.Position - wanted.Position).Magnitude < 1e-4, "C0 position")
				expect((weld.C0.RightVector - wanted.RightVector).Magnitude < 1e-4, "C0 roll")
			end
			-- The roll is the wearer's, the offset stays the shield's.
			local offsets: { [string]: { number } } = {
				ShieldHumanHeater = { 0, -0.1565, -0.1276 },
				ShieldElfLeaf = { 0, 0, -0.1965 },
				ShieldDwarfIronbound = { 0, 0, -0.2125 },
				ShieldOrcScrapwood = { -0.005, -0.0175, -0.225 },
			}
			local rolls: { [string]: number } =
				{ Human = -148.7, Elf = -121.5, Dwarf = -62.3, Orc = -127.7, None = -148.7 }
			for itemId, at in offsets do
				for race, roll in rolls do
					char:SetAttribute("RaceId", if race == "None" then nil else race)
					local folder =
						s.visuals.apply(char, { worn("offhand", itemId) }, s.defs, s.resolver, nil, meshOf)
					local weld = folder
						:FindFirstChild("Armor_offhand")
						:FindFirstChild("ArmorPart1")
						:FindFirstChildOfClass("Weld")
					local CF = s.roblox.CFrame
					local wanted = CF.Angles(0, 0, math.rad(roll)) * CF.new(at[1], at[2], at[3])
					expect(
						(weld.C0.Position - wanted.Position).Magnitude < 1e-4,
						itemId .. " " .. race .. " position"
					)
					expect(
						(weld.C0.RightVector - wanted.RightVector).Magnitude < 1e-4,
						itemId .. " " .. race .. " roll"
					)
				end
			end
			char:SetAttribute("RaceId", nil)
			table.clear(asked)
			offhand()
			offhand()
			expect(
				table.concat(asked, " ") == "ShieldHumanHeater ShieldHumanHeater",
				"asked for fitted items only"
			)
			char:SetAttribute("EldoriaFigure", nil)
			loaded = false
			expect(#offhand():GetChildren() == 2, "primitives while it is not loaded")
		end,
	},
	{
		name = "S5b start: refresh rebuilds every tracked player",
		run = function(s)
			local a, b = fakePlayer(fakeCharacter(true)), fakePlayer(fakeCharacter(true))
			withStart(s, { a, b }, function(h)
				h.sched.pump()
				expect(#h.calls == 2, "first build")
				h.ctrl.refresh()
				h.ctrl.refresh()
				h.sched.pump()
				expect(#h.calls == 4, "one more each")
			end)
		end,
	},
	{
		name = "S5b apply: hides only hideable race pieces via Transparency, restores them on unequip",
		run = function(s)
			local char = character(s.roblox)
			local hair = char:FindFirstChild("Hair")
			local helmet = char:FindFirstChild("Dwarf_Helmet").Handle
			local ears = char:FindFirstChild("Elf_Ears").Handle
			local ownHair = char:FindFirstChild("Hair_Short").Handle
			local beard = char:FindFirstChild("Beard")
			s.visuals.apply(char, { worn("head", "LeatherCap") }, s.defs, s.resolver)
			expect(hair.Transparency == 1 and hair:GetAttribute("EldoriaHiddenBy") == "head", "hair hidden")
			expect(close(hair:GetAttribute("EldoriaPrevTransparency"), 0.2), "previous transparency kept")
			expect(
				helmet.Transparency == 1 and helmet:GetAttribute("EldoriaHiddenBy") == "head",
				"helmet hidden"
			)
			expect(ears.Transparency == 0 and ears:GetAttribute("EldoriaHiddenBy") == nil, "ears stay")
			expect(beard.Transparency == 0 and beard:GetAttribute("EldoriaHiddenBy") == nil, "beard stays")
			expect(ownHair.Transparency == 0, "non-outfit accessory untouched")
			-- Rebuild ALWAYS replaces (one folder) and never loses the original transparency.
			s.visuals.apply(char, { worn("head", "LeatherCap") }, s.defs, s.resolver)
			local folders = 0
			for _, child in char:GetChildren() do
				if child.Name == "EldoriaArmor" then
					folders += 1
				end
			end
			expect(folders == 1, "one armor folder after a rebuild")
			expect(close(hair:GetAttribute("EldoriaPrevTransparency"), 0.2), "prev survives a rebuild")
			-- Unequip: restored and attributes cleared; nothing was destroyed.
			local folder = s.visuals.apply(char, {}, s.defs, s.resolver)
			expect(#folder:GetChildren() == 0, "no armor models")
			expect(close(hair.Transparency, 0.2) and hair:GetAttribute("EldoriaHiddenBy") == nil, "hair back")
			expect(hair:GetAttribute("EldoriaPrevTransparency") == nil, "prev cleared")
			expect(
				helmet.Transparency == 1 and helmet:GetAttribute("EldoriaHiddenBy") == "base",
				"helmet stays hidden: nothing is worn"
			)
			expect(helmet.Parent ~= nil, "helmet never destroyed")
		end,
	},
	{
		name = "underclothes: all four race kits show only race features with nothing worn, idempotent",
		run = function(s)
			local features: { [string]: string } = {
				human = "Brows_Stern,Hair_Braid,Hair_Short,Hair_Swept",
				elf = "Elf_Ears,Elf_Hair_Long",
				dwarf = "Dwarf_Beard,Dwarf_BeardBraid_L,Dwarf_BeardBraid_R",
				orc = "Orc_Braid,Orc_BrowRidge,Orc_Topknot,Orc_Tusks,Orc_WarKilt",
			}
			for race, expected in features do
				local char = s.roblox.Instance.new("Model")
				local spec = s.read("assets/specs/characters-" .. race .. "-v2.json")
				local names = {}
				for name in string.gmatch(spec, '"name":%s*"([%w_]+)",%s*"attachment"') do
					table.insert(names, name)
					local acc = s.roblox.Instance.new("Accessory")
					acc.Name = name
					acc:SetAttribute("EldoriaOutfit", "Kit")
					local handle = s.roblox.Instance.new("Part")
					handle.Name = "Handle"
					handle.Parent = acc
					acc.Parent = char
				end
				for _, name in { "Cloak", "ShoulderGuard", "Pauldron" } do
					local p = s.roblox.Instance.new("Part")
					p.Name = name
					p.Parent = char
				end
				for _ = 1, 2 do
					s.visuals.apply(char, {}, s.defs, s.resolver)
					local visible = {}
					for _, name in names do
						if char:FindFirstChild(name).Handle.Transparency == 0 then
							table.insert(visible, name)
						end
					end
					table.sort(visible)
					expect(table.concat(visible, ",") == expected, race .. ": " .. table.concat(visible, ","))
					for _, name in { "Cloak", "ShoulderGuard", "Pauldron" } do
						local p = char:FindFirstChild(name)
						expect(p.Transparency == 1 and p:GetAttribute("EldoriaPrevTransparency") == 0, name)
					end
				end
			end
		end,
	},
	{
		name = "underclothes: the orc kilt stays with trousers on and off",
		run = function(s)
			local char = character(s.roblox)
			local acc = s.roblox.Instance.new("Accessory")
			acc.Name = "Orc_WarKilt"
			acc:SetAttribute("EldoriaOutfit", "Kit")
			local kilt = s.roblox.Instance.new("Part")
			kilt.Name = "Handle"
			kilt.Parent = acc
			acc.Parent = char
			for _, list in { {}, { worn("legs", "PaddedTrousers") }, {} } do
				s.visuals.apply(char, list, s.defs, s.resolver)
				expect(kilt.Transparency == 0 and kilt:GetAttribute("EldoriaHiddenBy") == nil, "kilt stays")
			end
			expect(s.defs.isUnderclothes("Orc_WarKilt"), "kilt")
			expect(not s.defs.isRaceFeature("Orc_WarKilt"), "not a race feature")
			expect(not s.defs.isUnderclothes("Dwarf_Helmet") and not s.defs.isUnderclothes(nil), "others")
		end,
	},
	{
		name = "underclothes wiring: a helmet never removes hair; skin lower legs; preview uses the filter",
		run = function(s)
			local race = s.read("src/server/EldoriaRaceSystem.server.luau")
			expect(
				find(
					race,
					"EquipmentVisualDefs.isRaceFeature(piece.Name) or not EquipmentVisualDefs.isRaceFeature(name)"
				),
				"applyOutfit keeps features"
			)
			local factory = s.read("src/shared/Eldoria/CreatureFactory.luau")
			expect(find(factory, '(legName:find("LowerLeg") or legName:find("Foot")) and look.Skin'), "skin")
			local ui = s.read("src/client/EldoriaRaceUI.client.luau")
			expect(find(ui, "EquipmentVisualDefs.isRaceFeature(template.Name)"), "preview")
			expect(find(ui, "EquipmentVisualDefs.isUnderclothes(template.Name)"), "preview underclothes")
			expect(s.defs.isRaceFeature("Dwarf_BeardBraid_L") and s.defs.isRaceFeature("ElfEar"), "features")
			expect(not s.defs.isRaceFeature("Dwarf_Helmet") and not s.defs.isRaceFeature(nil), "clothing")
		end,
	},
	{
		name = "S5b apply: bad entries and unknown items build nothing and never raise",
		run = function(s)
			local char = character(s.roblox)
			local folder = s.visuals.apply(
				char,
				{ worn("head", "NoSuchItem"), worn("chest", "IronHelm"), { slot = 5 }, false },
				s.defs,
				s.resolver
			)
			expect(#folder:GetChildren() == 0, "nothing built")
			expect(char:FindFirstChild("Hair").Transparency ~= 1, "nothing hidden")
		end,
	},
	{
		name = "S5b applier source guards: names, weld/massless/no-collision, one defer, disconnects, no frame loops",
		run = function(s)
			local src = s.read("src/server/EquipmentVisuals.luau")
			expect(string.sub(src, 1, 9) == "--!strict", "--!strict")
			for _, needle in
				{
					'"EldoriaArmor"',
					'"EldoriaHiddenBy"',
					'"EldoriaPrevTransparency"',
					'"EldoriaAppearanceRev"',
					'"EldoriaOutfit"',
					'"EldoriaArmorVisual"',
					'Instance.new("Weld")',
					"part.Massless = true",
					"part.Anchored = false",
					"part.CanCollide = false",
					"part.CanTouch = false",
					"part.CanQuery = false",
					"part.Transparency = 1",
					":Disconnect()",
					"PlayerAdded",
					"PlayerRemoving",
					"CharacterAdded",
					"CharacterRemoving",
					"Destroying",
					"task.cancel",
					"AncestryChanged",
					"parentConn",
					"defs.MAX_PARTS",
					"defs.MAX_SLOTS",
					"defs.outfitToken(",
					"resolver.resolve(",
				}
			do
				expect(find(src, needle) ~= nil, "applier lacks " .. needle)
			end
			expect(count(src, "task.defer(") == 1, "exactly one task.defer")
			for _, banned in
				{
					"RunService",
					"Heartbeat",
					"RenderStepped",
					"Stepped",
					"rbxassetid",
					"SetAsync",
					"UpdateAsync",
					"RemoveAsync",
					"task.wait",
					"wait(",
					"RemoteEvent",
					"FireClient",
					"EquipmentOwner.new(",
					"\r",
				}
			do
				expect(find(src, banned) == nil, "applier contains " .. banned)
			end
			expect(string.find(src, "%d%d%d%d%d%d") == nil, "no numeric asset id")
			-- Only the armor folder is ever destroyed (race pieces are hidden, never destroyed).
			expect(
				count(src, ":Destroy()") == 1 and find(src, "old:Destroy()") ~= nil,
				"one Destroy (old folder)"
			)
			-- REMOVABLE_PARTS copy equals the EldoriaRaceSystem list.
			local race = s.read("src/server/EldoriaRaceSystem.server.luau")
			local function names(text: string): string
				local block = string.match(text, "local REMOVABLE_PARTS[^=]*= (%b{})")
				expect(block ~= nil, "REMOVABLE_PARTS block")
				local list = {}
				for name in string.gmatch(block :: string, "(%w+) = true") do
					table.insert(list, name)
				end
				table.sort(list)
				return table.concat(list, ",")
			end
			expect(names(src) == names(race), "REMOVABLE_PARTS lists differ")
		end,
	},
	{
		name = "S5b applyRace bumps EldoriaAppearanceRev as its LAST statement, after the outfit",
		run = function(s)
			local race = s.read("src/server/EldoriaRaceSystem.server.luau")
			local fnAt = find(race, "local function applyRace(", 1)
			expect(fnAt ~= nil, "applyRace")
			local outfitAt = find(race, "applyOutfit(character, raceId)\n", fnAt)
			local revAt = find(race, "bumpAppearance(character)", fnAt)
			local nextFn = find(race, "local function onCharacterAdded", fnAt)
			expect(outfitAt and revAt and nextFn and outfitAt < revAt and revAt < (nextFn :: number), "order")
			local tail = string.sub(race, revAt :: number, (nextFn :: number) - 1)
			local lineEnd = find(tail, "\n", 1) :: number
			expect(string.sub(tail, lineEnd) == "\nend\n\n", "rev bump is the last statement of applyRace")
			expect(count(race, "EldoriaAppearanceRev") == 2, "read and write only in bumpAppearance")
		end,
	},
	{
		name = "S5b Port wiring: onChanged marks dirty; visuals start in a separate pcall with view; counts unchanged",
		run = function(s)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(count(port, "require(script.Parent.EquipmentOwner)") == 1, "owner required once")
			expect(count(port, "require(script.Parent.EquipmentVisuals)") == 1, "visuals required once")
			expect(find(port, "equipmentVisuals.markDirty(p)") ~= nil, "onChanged -> markDirty")
			expect(find(port, "view = owned.view,") ~= nil, "view = equipment.view")
			local ownerPcall =
				find(port, "local ok, err = pcall(function()", find(port, "function Port.startEquipment"))
			local visPcall = find(port, "local okVis, visErr = pcall(function()", ownerPcall)
			local visReq = find(port, "require(script.Parent.EquipmentVisuals)", 1)
			expect(ownerPcall and visPcall and visReq and visPcall < (visReq :: number), "separate pcall")
			expect(find(port, "equipmentVisuals = nil\n", visPcall) ~= nil, "failure clears the controller")
			for _, needle in { "EquipmentOwner", "EquipmentVisuals", "InventoryGate", "InventoryGrants" } do
				expect(not find(server, needle), "EldoriaServer names " .. needle)
			end
		end,
	},
	{
		name = "S5b start: many markDirty coalesce into one deferred rebuild per flush",
		run = function(s)
			local char = fakeCharacter(true)
			local player = fakePlayer(char)
			withStart(s, { player }, function(h)
				h.sched.pump() -- initial bind rebuild
				expect(#h.calls == 1 and h.calls[1].character == char, "bind builds once")
				expect(h.calls[1].list[1].slot == "head", "view list passed to apply")
				local defers = h.sched.defers
				for _ = 1, 20 do
					h.ctrl.markDirty(player)
				end
				expect(h.sched.defers == defers + 1, "one deferred task for 20 markDirty")
				h.sched.pump()
				expect(#h.calls == 2, "one rebuild, got " .. #h.calls)
				h.sched.pump()
				expect(#h.calls == 2, "nothing left to run")
				h.ctrl.markDirty(player)
				h.sched.pump()
				expect(#h.calls == 3, "next markDirty schedules again")
			end)
		end,
	},
	{
		name = "S5b start: markDirty/forget for an untracked player are ignored; PlayerAdded tracks",
		run = function(s)
			local stranger = fakePlayer(fakeCharacter(true))
			withStart(s, {}, function(h)
				h.ctrl.markDirty(stranger)
				h.ctrl.forget(stranger)
				expect(h.sched.defers == 0 and #h.sched.queue == 0, "no schedule for an untracked player")
				h.sched.pump()
				expect(#h.calls == 0, "no rebuild")
				expect(stranger.CharacterAdded:active() == 0, "no connection made")
				h.players.PlayerAdded:Fire(stranger)
				expect(stranger.CharacterAdded:active() == 1, "PlayerAdded tracks")
				h.sched.pump()
				expect(#h.calls == 1, "tracked player with a character builds")
			end)
		end,
	},
	{
		name = "S5b start: a rebuild never runs for a replaced or removed character",
		run = function(s)
			local first, second = fakeCharacter(true), fakeCharacter(true)
			local player = fakePlayer(first)
			withStart(s, { player }, function(h)
				player.CharacterAdded:Fire(second) -- replaced before the deferred flush
				h.sched.pump()
				expect(#h.calls == 1 and h.calls[1].character == second, "only the new character")
				h.ctrl.markDirty(player)
				player.CharacterRemoving:Fire(second)
				h.sched.pump()
				expect(#h.calls == 1, "removed character is not rebuilt")
				h.ctrl.markDirty(player)
				h.sched.pump()
				expect(#h.calls == 1, "no character -> no rebuild")
			end)
		end,
	},
	{
		name = "S5b start: task.cancel on forget, CharacterRemoving and destroy",
		run = function(s)
			local c1, c2, c3 = fakeCharacter(true), fakeCharacter(true), fakeCharacter(true)
			local p1, p2, p3 = fakePlayer(c1), fakePlayer(c2), fakePlayer(c3)
			withStart(s, { p1, p2, p3 }, function(h)
				expect(h.sched.defers == 3 and h.sched.cancelled == 0, "three pending flushes")
				h.ctrl.forget(p1)
				expect(h.sched.cancelled == 1, "forget cancels the pending flush")
				p2.CharacterRemoving:Fire(c2)
				expect(h.sched.cancelled == 2, "CharacterRemoving cancels the pending flush")
				h.ctrl.destroy()
				expect(h.sched.cancelled == 3, "destroy cancels the rest")
				h.sched.pump()
				expect(#h.calls == 0, "cancelled flushes never rebuild")
			end)
		end,
	},
	{
		name = "S5b start: connections are disconnected on CharacterRemoving, PlayerRemoving and destroy",
		run = function(s)
			local c1, c2 = fakeCharacter(true), fakeCharacter(true)
			local p1, p2 = fakePlayer(c1), fakePlayer(c2)
			withStart(s, { p1, p2 }, function(h)
				expect(h.players.PlayerAdded:active() == 1 and h.players.PlayerRemoving:active() == 1, "root")
				expect(p1.CharacterAdded:active() == 1 and p1.CharacterRemoving:active() == 1, "player conns")
				local rev1 = c1:GetAttributeChangedSignal("EldoriaAppearanceRev")
				expect(rev1:active() == 1 and c1.Destroying:active() == 1, "character conns")
				p1.CharacterRemoving:Fire(c1)
				expect(rev1:active() == 0 and c1.Destroying:active() == 0, "CharacterRemoving unbinds")
				expect(p1.CharacterAdded:active() == 1, "player still tracked")
				h.players.PlayerRemoving:Fire(p1)
				expect(
					p1.CharacterAdded:active() == 0 and p1.CharacterRemoving:active() == 0,
					"PlayerRemoving"
				)
				local rev2 = c2:GetAttributeChangedSignal("EldoriaAppearanceRev")
				h.ctrl.destroy()
				expect(
					h.players.PlayerAdded:active() == 0 and h.players.PlayerRemoving:active() == 0,
					"root off"
				)
				expect(
					p2.CharacterAdded:active() == 0 and p2.CharacterRemoving:active() == 0,
					"destroy: player"
				)
				expect(rev2:active() == 0 and c2.Destroying:active() == 0, "destroy: character conns")
			end)
		end,
	},
	{
		name = "S5b start: CharacterAdded with existing equipment builds; Destroying unbinds",
		run = function(s)
			local player = fakePlayer(nil)
			local char = fakeCharacter(true)
			withStart(s, { player }, function(h)
				h.sched.pump()
				expect(#h.calls == 0, "no character yet")
				player.CharacterAdded:Fire(char)
				h.sched.pump()
				expect(#h.calls == 1 and h.calls[1].character == char, "respawn builds")
				expect(h.calls[1].list[1].itemId == "IronHelm", "existing equipment from the view")
				char.Destroying:Fire()
				h.ctrl.markDirty(player)
				h.sched.pump()
				expect(#h.calls == 1, "destroyed character is not rebuilt")
			end)
		end,
	},
	{
		name = "S5b start: EldoriaAppearanceRev attribute change triggers a rebuild",
		run = function(s)
			local char = fakeCharacter(true)
			local player = fakePlayer(char)
			withStart(s, { player }, function(h)
				h.sched.pump()
				expect(#h.calls == 1, "initial")
				char:GetAttributeChangedSignal("EldoriaAppearanceRev"):Fire()
				char:GetAttributeChangedSignal("EldoriaAppearanceRev"):Fire()
				h.sched.pump()
				expect(#h.calls == 2, "attribute change rebuilds once, got " .. #h.calls)
			end)
		end,
	},
	{
		name = "S5b start: unparented character retries once, no handler pile-up",
		run = function(s)
			local char = fakeCharacter(false)
			local player = fakePlayer(char)
			withStart(s, { player }, function(h)
				h.sched.pump()
				expect(#h.calls == 0, "not parented: no rebuild")
				expect(char.AncestryChanged:active() == 1, "one AncestryChanged handler")
				for _ = 1, 5 do
					h.ctrl.markDirty(player)
					h.sched.pump()
				end
				expect(#char.AncestryChanged.conns == 1, "exactly one connection ever made")
				expect(#h.calls == 0, "still no rebuild")
				char.AncestryChanged:Fire() -- still without a parent
				h.sched.pump()
				expect(#h.calls == 0 and char.AncestryChanged:active() == 1, "no retry without a parent")
				char.Parent = "Workspace"
				char.AncestryChanged:Fire()
				expect(char.AncestryChanged:active() == 0, "handler disconnects itself")
				h.sched.pump()
				expect(#h.calls == 1 and h.calls[1].character == char, "retry builds after parenting")
				h.sched.pump()
				expect(#h.calls == 1, "retry ran once")
			end)
		end,
	},
	{
		name = "S5b start: a destroyed unparented character is never retried",
		run = function(s)
			local char = fakeCharacter(false)
			local player = fakePlayer(char)
			withStart(s, { player }, function(h)
				h.sched.pump()
				expect(char.AncestryChanged:active() == 1, "waiting for a parent")
				char.Destroying:Fire() -- unbinds and disconnects the waiting handler
				expect(char.AncestryChanged:active() == 0, "handler removed on destroy")
				char.Parent = "Workspace"
				char.AncestryChanged:Fire()
				h.ctrl.markDirty(player)
				h.sched.pump()
				expect(#h.calls == 0, "no rebuild for a destroyed character")
			end)
		end,
	},
	{
		name = "kit head: a kit dwarf wears the headgear of its helmet in Armor_head and hides the topknot, undone on unequip",
		run = function(s)
			local char, kit = kitDwarf(s)
			local topknot = char:FindFirstChild("CharacterKitLayers"):FindFirstChild("topknot")
			local beard = char:FindFirstChild("CharacterKitLayers"):FindFirstChild("beard")
			local folder = s.visuals.apply(char, { worn("head", "IronHelm") }, s.defs, s.resolver, kit)
			local head = folder:FindFirstChild("Armor_head")
			expect(head ~= nil and head:IsA("Model"), "Armor_head")
			expect(head:GetAttribute("Slot") == "head" and head:GetAttribute("ItemId") == "IronHelm", "attrs")
			expect(head:GetAttribute("EldoriaArmorVisual") == true, "visual marker")
			expect(#folder:GetChildren() == 1 and #head:GetChildren() == 2, "two helm layers, nothing else")
			local layer = head:FindFirstChild("dwarf_helm_a")
			local weld = layer and layer:FindFirstChildOfClass("Weld")
			expect(
				weld ~= nil and weld.Part0 == char:FindFirstChild("Head") and weld.Part1 == layer,
				"welded to Head"
			)
			expect(
				topknot.Transparency == 1 and topknot:GetAttribute("EldoriaHiddenBy") == "head",
				"topknot hidden"
			)
			expect(close(topknot:GetAttribute("EldoriaPrevTransparency") :: number, 0.25), "previous kept")
			expect(
				beard.Transparency == 0 and beard:GetAttribute("EldoriaHiddenBy") == nil,
				"beard untouched"
			)
			-- A cap shows another headgear id.
			folder = s.visuals.apply(char, { worn("head", "LeatherCap") }, s.defs, s.resolver, kit)
			expect(folder:FindFirstChild("Armor_head"):FindFirstChild("miner_cap_a") ~= nil, "cap layer")
			expect(topknot.Transparency == 1, "still hidden")
			-- Unequipped: gone, the topknot is back with its own transparency.
			folder = s.visuals.apply(char, {}, s.defs, s.resolver, kit)
			expect(#folder:GetChildren() == 0, "no armor")
			expect(close(topknot.Transparency, 0.25), "topknot restored")
			expect(
				topknot:GetAttribute("EldoriaHiddenBy") == nil
					and topknot:GetAttribute("EldoriaPrevTransparency") == nil,
				"attrs cleared"
			)
		end,
	},
	{
		name = "kit clothes: a human kit keeps its clothes and headgear visible, no item model covers them",
		run = function(s)
			local char, kit = kitDwarf(s)
			for _, figure in { "kit_human_m", "kit_human_f" } do
				char:SetAttribute("EldoriaFigure", figure)
				char:SetAttribute("RaceId", "Human")
				local list =
					{ worn("head", "IronHelm"), worn("chest", "LeatherJerkin"), worn("feet", "TravelBoots") }
				local folder = s.visuals.apply(char, list, s.defs, s.resolver, kit)
				expect(#folder:GetChildren() == 0, "no placeholder")
				for _, part in char:FindFirstChild("CharacterKitLayers"):GetChildren() do
					expect(part.Transparency < 1 and part:GetAttribute("EldoriaHiddenBy") == nil, part.Name)
				end
			end
		end,
	},
	{
		name = "kit clothes wiring: only the owner's change hook announces, deferred and apart from the visuals",
		run = function(s)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local hook = string.match(port, "onChanged = function%(p%)(.-)\n\t\t\tend,")
			expect(
				hook ~= nil and find(hook, "end\n\t\t\t\tannounceWorn(p)") ~= nil,
				"after the visuals block"
			)
			expect(count(port, "announceWorn(") == 2, "one caller")
			local announce = string.match(port, "local function announceWorn%b()(.-)\nend\n")
			expect(announce ~= nil and find(announce :: string, "task.defer(") ~= nil, "deferred")
			expect(
				find(announce :: string, 'FindFirstChild("EldoriaWornChanged")') ~= nil,
				"missing bridge is fine"
			)
			local handler = find(port, "getWorn.OnInvoke = ")
			local parented = find(port, "getWorn.Parent = ServerStorage")
			expect(handler and parented and handler < (parented :: number), "handler before parent")
			local visuals = s.read("src/server/EquipmentVisuals.luau")
			expect(find(visuals, "EldoriaWornChanged") == nil, "never from the visuals")
			local race = s.read("src/server/EldoriaRaceSystem.server.luau")
			expect(find(race, 'WaitForChild("EldoriaGetWorn"') == nil, "the read never waits")
		end,
	},
	{
		name = "kit head: a re-worn kit has new visible topknot layers, the next rebuild hides them again",
		run = function(s)
			local char, kit = kitDwarf(s)
			local list = { worn("head", "IronHelm") }
			s.visuals.apply(char, list, s.defs, s.resolver, kit)
			-- CharacterKitWear.wear destroys the old layer folder and makes a new one.
			char:FindFirstChild("CharacterKitLayers"):Destroy()
			local fresh = kitLayers(s, char)
			local newTopknot = fresh:FindFirstChild("topknot")
			expect(newTopknot.Transparency == 0.25, "fresh layer is visible")
			s.visuals.apply(char, list, s.defs, s.resolver, kit)
			expect(
				newTopknot.Transparency == 1 and newTopknot:GetAttribute("EldoriaHiddenBy") == "head",
				"hidden again"
			)
		end,
	},
	{
		name = "kit head: unmapped head items, other figures, a missing kit and failing kits build nothing and hide nothing",
		run = function(s)
			local char, kit = kitDwarf(s)
			local topknot = char:FindFirstChild("CharacterKitLayers"):FindFirstChild("topknot")
			local function shown(folder: any)
				expect(folder:FindFirstChild("Armor_head") == nil, "no Armor_head")
				expect(topknot.Transparency == 0.25, "topknot stays")
			end
			-- An item without kit headgear (the kit answers nil) stays hidden.
			shown(s.visuals.apply(char, { worn("head", "LeatherCap") }, s.defs, s.resolver, {
				headgear = function()
					return nil
				end,
				buildLayer = kit.buildLayer,
				lookTexture = kit.lookTexture,
			}))
			shown(s.visuals.apply(char, { worn("head", "IronHelm") }, s.defs, s.resolver)) -- the old 4 args
			shown(s.visuals.apply(char, { worn("head", "IronHelm") }, s.defs, s.resolver, {
				headgear = function()
					error("boom")
				end,
				buildLayer = kit.buildLayer,
				lookTexture = kit.lookTexture,
			}))
			char:SetAttribute("EldoriaFigure", "orc_scout_v1")
			shown(s.visuals.apply(char, { worn("head", "IronHelm") }, s.defs, s.resolver, kit))
			-- The shield still shows on the kit dwarf, like on every figure.
			char:SetAttribute("EldoriaFigure", "kit_dwarf")
			local arm = s.roblox.Instance.new("Part")
			arm.Name = "LeftLowerArm"
			arm.Parent = char
			local folder = s.visuals.apply(
				char,
				{ worn("offhand", "WoodenShield"), worn("head", "IronHelm"), worn("chest", "LeatherJerkin") },
				s.defs,
				s.resolver,
				kit
			)
			expect(
				folder:FindFirstChild("Armor_offhand") ~= nil and folder:FindFirstChild("Armor_head") ~= nil,
				"shield and helm"
			)
			expect(folder:FindFirstChild("Armor_chest") == nil, "other slots stay hidden")
			expect(#folder:GetChildren() == 2, "two slots")
		end,
	},
	{
		name = "robelior head: a worn cap encloses the skull and hides the hair, taking it off restores the hair",
		run = function(s)
			local Instance = s.roblox.Instance
			local char = Instance.new("Model")
			char:SetAttribute("RaceId", "Human")
			char:SetAttribute("EldoriaFigure", "kit_human_m_robelior")
			local head = Instance.new("Part")
			head.Name = "Head"
			head.Size = s.roblox.Vector3.new(1.3039, 1.234, 1.2539) -- KitManifestRobeliorHumanM
			head.Parent = char
			local layers = kitLayers(s, char)
			local topknot, beard = layers:FindFirstChild("topknot"), layers:FindFirstChild("beard")
			local hair = Instance.new("Part")
			hair.Name = "hair"
			hair:SetAttribute("Slot", "hairstyle")
			hair.Transparency = 0.1
			hair.Parent = layers
			local beardBefore = beard.Transparency
			local function near(a: number, b: number): boolean
				return math.abs(a - b) < 1e-4
			end
			for _, itemId in { "LeatherCap", "IronHelm" } do
				-- Twice: a rebuild keeps the remembered transparency.
				for _ = 1, 2 do
					s.visuals.apply(
						char,
						{ worn("head", itemId), worn("chest", "LeatherJerkin") },
						s.defs,
						s.resolver
					)
				end
				local folder = char:FindFirstChild("EldoriaArmor")
				expect(#folder:GetChildren() == 1, itemId .. ": the head slot only")
				local cap = folder:FindFirstChild("Armor_head"):FindFirstChild("ArmorPart1")
				local spec = s.defs.get(itemId).parts[1]
				expect(
					cap.Size.X > head.Size.X and cap.Size.Z > head.Size.Z,
					itemId .. ": wider than the skull"
				)
				expect(near(cap.Size.X, spec.size.x * head.Size.X), itemId .. ": sized from the real head")
				local weld = cap:FindFirstChild("ArmorWeld")
				expect(weld.Part0 == head, itemId .. ": on the head")
				expect(weld.C0.Position.Y + cap.Size.Y / 2 > head.Size.Y / 2, itemId .. ": over the crown")
				-- A Ball part would only be as wide as its smallest axis, so inside the skull.
				local sphere = cap:FindFirstChildOfClass("SpecialMesh")
				expect(sphere and sphere.MeshType == s.roblox.Enum.MeshType.Sphere, itemId .. ": ellipsoid")
				expect(hair.Transparency == 1 and topknot.Transparency == 1, itemId .. ": hair hidden")
				expect(beard.Transparency == beardBefore, itemId .. ": beard stays")
				s.visuals.apply(char, {}, s.defs, s.resolver)
				expect(
					near(hair.Transparency, 0.1) and near(topknot.Transparency, 0.25),
					itemId .. ": restored"
				)
				expect(hair:GetAttribute("EldoriaHiddenBy") == nil, itemId .. ": no mark left")
			end
			-- Without a Head nothing is built, so the hair stays.
			head:Destroy()
			s.visuals.apply(char, { worn("head", "LeatherCap") }, s.defs, s.resolver)
			expect(near(hair.Transparency, 0.1), "no cap, no hidden hair")
		end,
	},
	{
		name = "kit head: start asks deps.kitFor(player) at every rebuild and passes the kit to apply; a failing kitFor passes none",
		run = function(s)
			local char = fakeCharacter(true)
			local player = fakePlayer(char)
			local asked, mode = {}, "ok"
			local kit = { marker = true }
			withStart(s, { player }, function(h)
				h.sched.pump()
				expect(#h.calls == 1 and h.calls[1].kit == kit and asked[1] == player, "kit passed")
				mode = "fail"
				h.ctrl.markDirty(player)
				h.sched.pump()
				expect(
					#h.calls == 2 and h.calls[2].kit == nil and #h.warns == 0,
					"failing kitFor: plain rebuild"
				)
			end, function(p: any)
				table.insert(asked, p)
				if mode == "fail" then
					error("no kit")
				end
				return kit
			end)
		end,
	},
	{
		name = "kit head: the Port injects a kit that maps the item, overrides the headgear and keeps headgear layers only",
		run = function(s)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			for _, needle in
				{
					"kitFor = function(player)",
					"KitHeadgear.forItem(itemId)",
					"choice.headgear = headgear",
					'FigureLibrary.kitPlan("Dwarf", choice)',
					'layer.slot == "headgear"',
					"buildLayer = CharacterKitWear.buildLayer",
					"LookData.ATTRIBUTES",
				}
			do
				expect(find(port, needle) ~= nil, "Port lacks " .. needle)
			end
			local wear = s.read("src/server/CharacterKitWear.luau")
			expect(find(wear, "CharacterKitWear.buildLayer = buildLayer") ~= nil, "buildLayer exported")
			expect(count(wear, "local function buildLayer(") == 1, "one layer builder")
			local visuals = s.read("src/server/EquipmentVisuals.luau")
			expect(
				find(visuals, "kit.buildLayer") ~= nil and find(visuals, "SurfaceAppearance") == nil,
				"reused, not copied"
			)
		end,
	},
}

return cases
