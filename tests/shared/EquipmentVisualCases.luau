--!strict
-- Tests for slice S5a: EquipmentVisualDefs and EquipmentVisualResolver (pure data and logic).
-- Subject: { defs, resolver, items, read }. `items` is the real ItemData.Items.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function worn(slot: string, id: string, itemId: string): any
	return { slot = slot, instanceId = id, itemId = itemId }
end

local ALL_PIECES: { any } = {
	{ name = "Hat", token = "hat" },
	{ name = "Hair", token = "hair" },
	{ name = "Shirt", token = "shirt" },
	{ name = "Pants", token = "pants" },
	{ name = "Shoes", token = "shoes" },
	{ name = "Gloves", token = "gloves" },
	{ name = "ElfEar", token = "ears" },
}

local function hideTokens(r: any): { string }
	local out = {}
	for _, h in r.hide do
		table.insert(out, h.token)
	end
	table.sort(out)
	return out
end

local function joined(list: { string }): string
	return table.concat(list, ",")
end

local cases: { Case } = {
	{
		name = "every Armor item has a def with matching slot, <= 6 parts and a known colour",
		run = function(s)
			local count = 0
			for id, def in s.items do
				if def.Type == "Armor" then
					count += 1
					local spec = s.defs.get(id)
					expect(spec ~= nil, "def for " .. id)
					expect(spec.slot == def.equipSlot, "slot matches " .. id)
					expect(#spec.parts >= 1 and #spec.parts <= s.defs.MAX_PARTS, "part count " .. id)
					expect(s.defs.color(spec.colorKey) ~= nil, "colour " .. id)
					expect(spec.template == nil, "no template yet " .. id)
				end
			end
			expect(count == 13, "thirteen armor items")
			local n = 0
			for id in s.defs.all() do
				n += 1
				expect(s.items[id] ~= nil and s.items[id].Type == "Armor", "def is an armor item " .. id)
			end
			expect(n == count, "no extra defs")
			expect(s.defs.MAX_PARTS == 6 and s.defs.MAX_SLOTS == 8, "caps")
		end,
	},
	{
		name = "sizes, offsets and colours are finite; shapes are known",
		run = function(s)
			local function finite(x: any): boolean
				return type(x) == "number" and x == x and x > -math.huge and x < math.huge
			end
			for id, spec in s.defs.all() do
				for _, p in spec.parts do
					expect(type(p.attachTo) == "string" and p.attachTo ~= "", "attach " .. id)
					expect(p.shape == "Block" or p.shape == "Ball" or p.shape == "Cylinder", "shape " .. id)
					for _, k in { "x", "y", "z" } do
						expect(finite(p.size[k]) and p.size[k] > 0, "size " .. id)
						expect(finite(p.offset[k]), "offset " .. id)
					end
				end
			end
			for key, c in s.defs.COLORS do
				for _, k in { "r", "g", "b" } do
					expect(finite(c[k]) and c[k] >= 0 and c[k] <= 255, "colour " .. key)
				end
			end
		end,
	},
	{
		name = "hide tokens per slot",
		run = function(s)
			local h = s.defs.HIDE_TOKENS
			expect(joined(h.head) == "hat,hair", "head")
			expect(joined(h.chest) == "shirt", "chest")
			expect(joined(h.legs) == "pants", "legs")
			expect(joined(h.feet) == "shoes", "feet")
			expect(joined(h.hands) == "gloves", "hands")
			expect(#h.offhand == 0 and #h.ring == 0 and #h.neck == 0, "none")
		end,
	},
	{
		name = "replace: worn armor hides matching pieces, never race features",
		run = function(s)
			local r = s.resolver.resolve(
				{ worn("head", "a", "IronHelm"), worn("chest", "b", "LeatherJerkin") },
				"Elf",
				ALL_PIECES,
				s.defs
			)
			expect(#r.build == 2, "two builds")
			expect(joined(hideTokens(r)) == "hair,hat,shirt", "hides")
			for _, h in r.hide do
				expect(h.token ~= "ears", "ears stay")
			end
		end,
	},
	{
		name = "fallback: removing an item drops its hides; only present tokens are hidden",
		run = function(s)
			local pieces = { { name = "Hair", token = "hair" }, { name = "Shirt", token = "shirt" } }
			local r1 = s.resolver.resolve(
				{ worn("head", "a", "LeatherCap"), worn("legs", "b", "PaddedTrousers") },
				"Human",
				pieces,
				s.defs
			)
			expect(joined(hideTokens(r1)) == "hair", "hat and pants absent")
			expect(#r1.build == 2, "still built")
			local r2 = s.resolver.resolve({ worn("legs", "b", "PaddedTrousers") }, "Human", pieces, s.defs)
			expect(#r2.hide == 0, "helm removed, hair back")
			local r3 = s.resolver.resolve({}, "Human", pieces, s.defs)
			expect(#r3.build == 0 and #r3.hide == 0, "empty")
		end,
	},
	{
		name = "rings use the ring category and hide nothing; order is by slot",
		run = function(s)
			local r = s.resolver.resolve({
				worn("ring2", "c", "CopperRing"),
				worn("neck", "b", "WardAmulet"),
				worn("feet", "a", "TravelBoots"),
				worn("ring1", "d", "CopperRing"),
			}, "Orc", ALL_PIECES, s.defs)
			local order = {}
			for _, b in r.build do
				table.insert(order, b.slot)
			end
			expect(joined(order) == "feet,neck,ring1,ring2", "sorted: " .. joined(order))
			expect(joined(hideTokens(r)) == "shoes", "only boots hide")
		end,
	},
	{
		name = "slot/category mismatch, unknown items and duplicate slots are skipped",
		run = function(s)
			local r = s.resolver.resolve({
				worn("head", "a", "TravelBoots"),
				worn("chest", "b", "NoSuchItem"),
				worn("legs", "c", "PaddedTrousers"),
				worn("legs", "d", "LeatherCap"),
			}, "Human", ALL_PIECES, s.defs)
			expect(#r.build == 1 and r.build[1].itemId == "PaddedTrousers", "only valid")
		end,
	},
	{
		name = "idempotent and deterministic",
		run = function(s)
			local view = { worn("chest", "b", "LeatherJerkin"), worn("head", "a", "IronHelm") }
			local a = s.resolver.resolve(view, "Dwarf", ALL_PIECES, s.defs)
			local b = s.resolver.resolve(view, "Dwarf", ALL_PIECES, s.defs)
			expect(#a.build == #b.build and #a.hide == #b.hide, "same sizes")
			for i, h in a.hide do
				expect(h.token == b.hide[i].token and h.bySlot == b.hide[i].bySlot, "same hides")
			end
			expect(a.build[1].slot == "chest" and a.build[2].slot == "head", "slot order")
			expect(#view == 2 and view[1].slot == "chest", "input untouched")
		end,
	},
	{
		name = "bad input never raises",
		run = function(s)
			local bad: { any } =
				{ false, 0, "x", { 1, 2 }, { {} }, { { slot = 1, itemId = {} } }, { { slot = "head" } } }
			for _, v in bad do
				local r = s.resolver.resolve(v, v, v, s.defs)
				expect(#r.build == 0 and #r.hide == 0, "empty result")
			end
			local r = s.resolver.resolve({ worn("head", "a", "IronHelm") }, nil, nil, s.defs)
			expect(#r.build == 1 and #r.hide == 0, "pieces nil is fine")
			local r2 = s.resolver.resolve({ worn("head", "a", "IronHelm") }, "Elf", ALL_PIECES, nil)
			expect(#r2.build == 0, "no defs")
			expect(s.defs.get(nil) == nil and s.defs.get(5) == nil and s.defs.color({}) == nil, "get bad")
		end,
	},
	{
		name = "caps at MAX_SLOTS",
		run = function(s)
			local view = {}
			local slots = { "head", "chest", "legs", "feet", "hands", "offhand", "ring1", "ring2", "neck" }
			local item = {
				head = "IronHelm",
				chest = "LeatherJerkin",
				legs = "PaddedTrousers",
				feet = "TravelBoots",
				hands = "LeatherGloves",
				offhand = "WoodenShield",
				ring1 = "CopperRing",
				ring2 = "CopperRing",
				neck = "WardAmulet",
			}
			for _, sl in slots do
				table.insert(view, worn(sl, sl, item[sl]))
			end
			for i = 1, 20 do
				table.insert(view, worn("extra" .. i, "x" .. i, "IronHelm"))
			end
			local r = s.resolver.resolve(view, "Human", ALL_PIECES, s.defs)
			expect(#r.build == s.defs.MAX_SLOTS, "capped: " .. #r.build)
		end,
	},
	{
		name = "S5b outfitToken: every kit piece name of the v2 specs maps as documented; race features nil",
		run = function(s)
			local expected: { [string]: string | false } = {
				-- Dwarf
				Dwarf_Helmet = "hat",
				Dwarf_Beard = false,
				Dwarf_BeardBraid_L = false,
				Dwarf_BeardBraid_R = false,
				Dwarf_Pauldron_L = false,
				Dwarf_Pauldron_R = false,
				Dwarf_Chestplate = "shirt",
				Dwarf_Apron = "shirt",
				Dwarf_Belt = false,
				Dwarf_Bracer_L = "gloves",
				Dwarf_Bracer_R = "gloves",
				Dwarf_Boot_L = "shoes",
				Dwarf_Boot_R = "shoes",
				Dwarf_Goggles = false,
				-- Elf
				Elf_Hair_Long = "hair",
				Elf_Ears = false,
				Elf_Circlet = "hat",
				Elf_Cloak = false,
				Elf_Mantle = false,
				Elf_Tunic = "shirt",
				Elf_Pauldron_L = false,
				Elf_Pauldron_R = false,
				Elf_Bracer_L = "gloves",
				Elf_Bracer_R = "gloves",
				Elf_Belt = false,
				Elf_Quiver = false,
				Elf_Boot_L = "shoes",
				Elf_Boot_R = "shoes",
				-- Human
				Hair_Swept = "hair",
				Hair_Short = "hair",
				Hair_Braid = "hair",
				Brows_Stern = false,
				ShoulderPlate_L = false,
				ShoulderPlate_R = false,
				ChestPlate = "shirt",
				Tabard = "shirt",
				Cape = false,
				Scarf = false,
				Belt = false,
				Bracer_L = "gloves",
				Bracer_R = "gloves",
				Boot_L = "shoes",
				Boot_R = "shoes",
				BracerLeather_L = "gloves",
				BracerLeather_R = "gloves",
				BootLeather_L = "shoes",
				BootLeather_R = "shoes",
				Hood_Ranger = "hat",
				Mantle_Ranger = false,
				Jerkin_Leather = "shirt",
				Quiver = false,
				Robe_Mage = "shirt",
				Hat_Mage = "hat",
				BeltPouch_Mage = false,
				Apron_Smith = "shirt",
				Goggles_Smith = false,
				ToolBelt_Builder = false,
				Cap_Builder = "hat",
				Tassets = "pants",
				-- Orc
				Orc_Topknot = "hair",
				Orc_Braid = "hair",
				Orc_Tusks = false,
				Orc_BrowRidge = false,
				Orc_FurCollar = false,
				Orc_FurPauldron_L = false,
				Orc_FurPauldron_R = false,
				Orc_IronPauldron = false,
				Orc_WarHarness = "shirt",
				Orc_WarKilt = "pants",
				Orc_Belt = false,
				Orc_Bracer_L = "gloves",
				Orc_Bracer_R = "gloves",
				Orc_Boot_L = "shoes",
				Orc_Boot_R = "shoes",
			}
			local found = 0
			for _, race in { "dwarf", "elf", "human", "orc" } do
				local text = s.read("assets/specs/characters-" .. race .. "-v2.json")
				for name in string.gmatch(text, '"name"%s*:%s*"([^"]+)"') do
					found += 1
					local want = expected[name]
					expect(want ~= nil, "kit piece without a documented mapping: " .. name)
					local got = s.defs.outfitToken(name)
					expect(got == (if want == false then nil else want), name .. " -> " .. tostring(got))
				end
			end
			expect(found >= 70, "read the kit names: " .. found)
			-- Procedural REMOVABLE_PARTS names (EldoriaRaceSystem).
			local procedural: { [string]: string | false } = {
				Hair = "hair",
				LongHair = "hair",
				Braid = "hair",
				Circlet = "hat",
				ElfEar = false,
				Beard = false,
				BeardBraid = false,
				Brow = false,
				Tusk = false,
				Cloak = false,
				Pauldron = false,
				Belt = false,
				ShoulderGuard = false,
				FurPauldron = false,
				IronPauldron = false,
			}
			local race = s.read("src/server/EldoriaRaceSystem.server.luau")
			local block = string.match(race, "local REMOVABLE_PARTS = (%b{})")
			expect(block ~= nil, "REMOVABLE_PARTS block")
			local n = 0
			for name in string.gmatch(block :: string, "(%w+) = true") do
				n += 1
				local want = procedural[name]
				expect(want ~= nil, "procedural part without a mapping: " .. name)
				local got = s.defs.outfitToken(name)
				expect(got == (if want == false then nil else want), name .. " -> " .. tostring(got))
			end
			expect(n == 15, "fifteen procedural names, got " .. n)
			expect(s.defs.outfitToken(nil) == nil, "nil -> nil")
			local bads: { any } = { 5, "", "_", string.rep("Hair", 20), {}, "Ears", "Dwarf_" }
			for _, bad in bads do
				expect(s.defs.outfitToken(bad) == nil, "bad -> nil: " .. tostring(bad))
			end
		end,
	},
	{
		name = "source guards: require-free, no engine access, no asset ids",
		run = function(s)
			for _, path in
				{
					"src/shared/Eldoria/EquipmentVisualDefs.luau",
					"src/shared/Eldoria/EquipmentVisualResolver.luau",
				}
			do
				local src = s.read(path)
				expect(string.find(src, "require(", 1, true) == nil, "no require " .. path)
				expect(string.find(src, "game", 1, true) == nil, "no game " .. path)
				expect(string.find(src, "Instance.new", 1, true) == nil, "no Instance.new " .. path)
				expect(string.find(src, "rbxassetid", 1, true) == nil, "no rbxassetid " .. path)
				expect(string.find(src, "%d%d%d%d%d%d") == nil, "no numeric asset id " .. path)
				expect(string.find(src, "SetAsync", 1, true) == nil, "no datastore " .. path)
				expect(string.find(src, "\r", 1, true) == nil, "LF only " .. path)
				expect(string.find(src, "--!strict", 1, true) == 1, "strict " .. path)
			end
		end,
	},
}

return cases
