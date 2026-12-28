--!strict
-- Tests for src/shared/Eldoria/WeaponDefs.luau (hammer, spear, dagger, sword, axe rows) and their ItemData merge.
-- subject = { defs, registry (DefinitionRegistry), items (ItemData), adapter (SurvivorCoreAdapter), grips
-- (WeaponGrips), stats (WeaponStats), animations (MeleeAnimations), poses (MeleePoseData), visual (CodeWeaponVisual) }.
-- All weapon stats are placeholders; these tests pin the data shape and the wiring, not balance.
type Case = { name: string, run: (any) -> () }

local TWO_HANDED: { [string]: boolean } = {
	HammerDwarfGreathammer = true,
	HammerOrcMaul = true,
	HammerUndeadGravemaul = true,
	SpearHalberd = true,
	SwordOrcSlab = true,
	AxeOrcWar = true,
	AxeDwarfBearded = true,
}
local QUALITY: { [string]: number } =
	{ human = 1.0, elf = 0.95, dwarf = 1.10, orc = 1.10, goblin = 0.85, bandit = 0.90, undead = 1.00 }
-- Design 7.3 target DPS ratio vs the sword baseline 16 / 0.6.
local CLASS_DPS: { [string]: number } =
	{ dagger = 1.10, spear = 0.90, hammer = 1.00, sword = 1.00, axe = 1.00 }

-- Uploaded meshes: id and the raw loaded MeshPart.Size read in Studio. The redrawn toy-style meshes (ids in
-- assets/catalog/roblox-weapon-toy-ids.md) take it from the owner's local, uncommitted
-- Documents/EldoriaBackup/waffen-katalog/uploads.json, field meshSizeStuds (that field is the raw 28x size).
local UPLOADED: { [string]: { mesh: string, raw: { number } } } = {
	DaggerGoblin = { mesh = "96535246178157", raw = { 2.148, 4.74, 39 } },
	HammerGoblinClubhammer = { mesh = "84173325393176", raw = { 19.073, 12.6, 70 } },
	DaggerBandit = { mesh = "87320044679011", raw = { 4.06, 9, 61.6 } },
	SpearBandit = { mesh = "75115300339500", raw = { 8.98, 14.4, 134.4 } },
	SwordUndeadGrave = { mesh = "93301131512579", raw = { 8.4, 30, 112 } },
	HammerBanditMace = { mesh = "103332170271677", raw = { 15.449, 16.8, 84 } },
	SpearGoblin = { mesh = "87515535951946", raw = { 8.344, 8.4, 134.4 } },
	HammerUndeadGravemaul = { mesh = "117655431926824", raw = { 12.095, 23.644, 92.4 } },
	AxeDwarfBearded = { mesh = "89177451852020", raw = { 6.3, 26.01, 103.6 } },
	AxeHumanHatchet = { mesh = "82283571916480", raw = { 4.93, 15.6, 78.4 } },
	AxeOrcCleaver = { mesh = "125281566682909", raw = { 15.279, 33.919, 125.2 } },
	AxeOrcWar = { mesh = "121498115759447", raw = { 4.3, 37.35, 109.2 } },
	DaggerBanditBoot = { mesh = "130868081452247", raw = { 4.2, 8.8, 42 } },
	DaggerBanditShort = { mesh = "117488722548547", raw = { 5.6, 7.9, 47.6 } },
	DaggerBanditStiletto = { mesh = "83309734517784", raw = { 7.6, 10.4, 47.6 } },
	DaggerDwarf = { mesh = "80198156726567", raw = { 4.521, 8, 54 } },
	DaggerDwarfChisel = { mesh = "140685607858176", raw = { 4.521, 5.2, 44.8 } },
	DaggerDwarfMining = { mesh = "102948741323038", raw = { 4.709, 6.4, 47.56 } },
	DaggerElf = { mesh = "132325437854479", raw = { 1.764, 4.638, 58 } },
	DaggerElfStiletto = { mesh = "120562878987267", raw = { 3.727, 3.727, 47.6 } },
	DaggerElfThorn = { mesh = "109138116127092", raw = { 1.744, 8.2, 44.8 } },
	DaggerGoblinHook = { mesh = "79085659622661", raw = { 1.955, 6.9, 42 } },
	DaggerGoblinShiv = { mesh = "106016591228223", raw = { 1.992, 3.762, 39.2 } },
	DaggerHuman = { mesh = "84728987873542", raw = { 4.9, 9.6, 61.6 } },
	DaggerHumanHunting = { mesh = "89061487158987", raw = { 2.59, 10, 53.2 } },
	DaggerHumanRondel = { mesh = "140047086278974", raw = { 7.062, 7.062, 53.2 } },
	DaggerHumanShort = { mesh = "88528816806222", raw = { 4.9, 9.6, 50.4 } },
	DaggerHumanThrowing = { mesh = "131400755611123", raw = { 1.831, 3.44, 39.2 } },
	DaggerOrc = { mesh = "82639017366129", raw = { 2.768, 5.2, 56 } },
	DaggerOrcBone = { mesh = "113205441115199", raw = { 2.906, 4.8, 47.6 } },
	DaggerTusk = { mesh = "75805623230292", raw = { 2.896, 12.481, 50 } },
	DaggerUndead = { mesh = "90155897362308", raw = { 2.275, 7.1, 50.5 } },
	HammerDwarfGreathammer = { mesh = "134182322329606", raw = { 10.661, 23.5, 92.4 } },
	HammerElfOakmace = { mesh = "139268803817264", raw = { 11.311, 11.374, 86.8 } },
	HammerHumanFlangedmace = { mesh = "110247298172859", raw = { 15.368, 15.764, 89.6 } },
	HammerHumanWarhammer = { mesh = "120626317635649", raw = { 9.32, 26.52, 86.8 } },
	HammerOrcMaul = { mesh = "110026710425634", raw = { 13.747, 24.75, 92.4 } },
	SpearDwarf = { mesh = "85551577056076", raw = { 19.221, 18.739, 134.4 } },
	SpearElf = { mesh = "113604223448285", raw = { 13.154, 17.729, 134.4 } },
	SpearHalberd = { mesh = "135799784894921", raw = { 6.135, 23.6, 134.4 } },
	SpearHuman = { mesh = "134042512999666", raw = { 18.938, 19.244, 134.4 } },
	SpearOrc = { mesh = "103472668227896", raw = { 12.891, 17.554, 134.4 } },
	SpearWraith = { mesh = "126305319718890", raw = { 8.132, 19.2, 134.4 } },
	SwordDwarfBroad = { mesh = "130047241190209", raw = { 9.568, 33, 92.4 } },
	SwordDwarfShort = { mesh = "82653095443093", raw = { 8.28, 28, 81.2 } },
	SwordElfLeafBlade = { mesh = "102548132259423", raw = { 2.345, 18.361, 120.4 } },
	SwordElfShort = { mesh = "98271213582761", raw = { 7.6, 36, 86.8 } },
	SwordGoblinRusty = { mesh = "115373134828941", raw = { 7.2, 17.6, 67.2 } },
	SwordGoblinScrap = { mesh = "87487633275180", raw = { 8, 16.8, 72.8 } },
	SwordHumanArming = { mesh = "90265833407184", raw = { 11.2, 38.8, 103.6 } },
	SwordHumanBastard = { mesh = "80167699514992", raw = { 9.7, 37.2, 120.36 } },
	SwordOrcSlab = { mesh = "100519249490668", raw = { 12.8, 41.4, 112 } },
}
local function uploadedMeshId(id: string): string?
	local upload = UPLOADED[id]
	return if upload then "rbxassetid://" .. upload.mesh else nil
end

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isInteger(value: any): boolean
	return isFinite(value) and math.floor(value) == value
end

local function newRegistry(s: any): any
	local registry, problems = s.registry.new(s.defs.REGISTRY_SPEC)
	check(registry ~= nil, "spec rejected: " .. #problems)
	return registry
end

local cases: { Case } = {
	{
		name = "weapondefs registry loads all 52 rows with zero problems",
		run = function(s)
			local registry = newRegistry(s)
			local ok, problems = registry:load({ schemaVersion = 1, definitions = s.defs.rows })
			local text = {}
			for _, p in ipairs(problems) do
				table.insert(text, tostring(p.id) .. "." .. tostring(p.field) .. ": " .. p.message)
			end
			check(ok and #problems == 0, "problems: " .. table.concat(text, "; "))
			check(#registry:all() == 52, "52 definitions")
		end,
	},
	{
		name = "weapondefs counts, ids, names and assetKeys are unique and valid",
		run = function(s)
			local rows = s.defs.rows
			check(#rows == 52, "52 rows")
			local perType: { [string]: number } = {}
			local ids: { [string]: boolean } = {}
			local names: { [string]: boolean } = {}
			local keys: { [string]: boolean } = {}
			for _, row in ipairs(rows) do
				perType[row.weaponType] = (perType[row.weaponType] or 0) + 1
				check(s.adapter.isValidId(row.id), "invalid id " .. row.id)
				check(#row.id <= 40, "id too long " .. row.id)
				check(not ids[row.id], "duplicate id " .. row.id)
				check(not names[row.name], "duplicate name " .. row.name)
				check(not keys[row.assetKey], "duplicate assetKey " .. row.assetKey)
				check(string.match(row.name, " v%d+$") == nil, "name keeps version suffix " .. row.name)
				ids[row.id] = true
				names[row.name] = true
				keys[row.assetKey] = true
				check(s.defs.byId[row.id] == row, "byId " .. row.id)
				check(row.weaponType ~= "bow" and row.weaponType ~= "crossbow", "no bows in this table")
			end
			check(perType.hammer == 8 and perType.spear == 8 and perType.dagger == 22, "8/8/22")
			check(perType.sword == 10 and perType.axe == 4, "10 swords, 4 axes")
			for i = 2, #rows do
				check(rows[i - 1].id < rows[i].id, "rows sorted by id at " .. rows[i].id)
			end
		end,
	},
	{
		name = "weapondefs hands, numbers and design ranges are sane",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				check(row.hands == (if TWO_HANDED[row.id] then 2 else 1), "hands " .. row.id)
				for _, key in ipairs({
					"damage",
					"damageMin",
					"damageMax",
					"bonusArmor",
					"baseDurability",
					"baseValue",
				}) do
					check(isInteger(row[key]), key .. " must be an integer: " .. row.id)
				end
				for _, key in ipairs({
					"cooldown",
					"reach",
					"minRange",
					"guard",
					"lengthStuds",
					"gripOffsetStuds",
				}) do
					check(isFinite(row[key]), key .. " must be finite: " .. row.id)
				end
				check(row.gripPosY == nil or isFinite(row.gripPosY), "gripPosY " .. row.id)
				check(row.damageMin <= row.damageMax, "damageMin <= damageMax " .. row.id)
				check(row.damage > 0 and row.damageMin > 0, "positive damage " .. row.id)
				check(row.statsStatus == "placeholder-playtest-pending", "statsStatus " .. row.id)
				check(row.meshId == uploadedMeshId(row.id), "meshId " .. row.id)
				check(QUALITY[row.people] ~= nil, "people " .. row.id)
				local m = row.meshSizeStuds
				check(isFinite(m.x) and isFinite(m.y) and isFinite(m.z), "meshSizeStuds " .. row.id)
				check(
					m.x == row.thicknessStuds and m.z == row.lengthStuds,
					"size matches thickness/length " .. row.id
				)
			end
		end,
	},
	{
		name = "weapondefs per-hit range over cooldown follows the class DPS target within 12 percent",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				local quality = QUALITY[row.people] * (if row.id == "SpearHalberd" then 1.10 else 1.0)
				local swordDps = 16 * quality / 0.6
				local dps = (row.damageMin + row.damageMax) / 2 / row.cooldown
				local ratio = dps / swordDps / CLASS_DPS[row.weaponType]
				check(math.abs(ratio - 1) <= 0.12, string.format("%s DPS off target: %.3f", row.id, ratio))
			end
		end,
	},
	{
		name = "weapondefs ItemData has every row with the class-scaled damage and a footprint that fits the 10x6 grid",
		run = function(s)
			local seenNames: { [string]: string } = {}
			for id, def in pairs(s.items.Items) do
				check(seenNames[def.Name] == nil, "duplicate item Name " .. def.Name .. " (" .. id .. ")")
				seenNames[def.Name] = id
			end
			local descriptions: { [string]: boolean } = {}
			for _, row in ipairs(s.defs.rows) do
				local def = s.items.Items[row.id]
				check(def ~= nil, "ItemData missing " .. row.id)
				check(def.Damage == s.stats.meleeDamage(row), "Damage " .. row.id)
				check(def.Type == "Tool", "Type " .. row.id)
				check(def.weaponType == row.weaponType, "weaponType " .. row.id)
				check(def.Name == row.name, "Name " .. row.id)
				check(def.twoHanded == (if row.hands == 2 then true else nil), "twoHanded " .. row.id)
				check(def.Color ~= nil, "Color " .. row.id)
				check(def.maxStack == 1, "tools never stack " .. row.id)
				check(
					def.width >= 1 and def.width <= 10 and def.height >= 1 and def.height <= 6,
					"grid " .. row.id
				)
				check(not descriptions[def.Description], "duplicate description " .. row.id)
				descriptions[def.Description] = true
				local place = s.defs.placementFor(row)
				check(def.width == place.width and def.height == place.height, "placement " .. row.id)
			end
			local halberd = s.defs.placementFor(s.defs.byId.SpearHalberd)
			check(halberd.width == 2 and halberd.height == 4, "halberd 2x4")
			local maul = s.defs.placementFor(s.defs.byId.HammerOrcMaul)
			check(maul.width == 2 and maul.height == 4, "two-handed hammer 2x4")
			local mace = s.defs.placementFor(s.defs.byId.HammerBanditMace)
			check(mace.width == 2 and mace.height == 3, "one-handed hammer 2x3")
			for _, id in ipairs({ "AxeOrcWar", "AxeDwarfBearded", "SwordOrcSlab" }) do
				local place = s.defs.placementFor(s.defs.byId[id])
				check(place.width == 2 and place.height == 4, "two-handed axe and O01 2x4 " .. id)
			end
			local hatchet = s.defs.placementFor(s.defs.byId.AxeHumanHatchet)
			check(hatchet.width == 2 and hatchet.height == 3, "one-handed axe 2x3")
			local dagger = s.defs.placementFor(s.defs.byId.DaggerHuman)
			check(dagger.width == 1 and dagger.height == 2, "dagger 1x2")
			local spear = s.defs.placementFor(s.defs.byId.SpearHuman)
			check(spear.width == 1 and spear.height == 4, "spear 1x4")
			for _, row in ipairs(s.defs.rows) do -- owner numbers, even for the short ones
				local like = if row.weaponType == "sword"
					then s.items.Items.IronSword
					elseif row.weaponType == "axe" and row.hands == 1 then s.items.Items.StoneAxe
					else nil
				if like then
					local place = s.defs.placementFor(row)
					check(place.width == like.width and place.height == like.height, "as existing " .. row.id)
				end
			end
		end,
	},
	{
		name = "weapondefs adapter maps every row to melee with its own damage, reach and cooldown",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				local fields, reason = s.adapter.weaponFields(s.items.Items[row.id], s.items.Items)
				check(fields ~= nil, "weaponFields " .. row.id .. " " .. tostring(reason))
				check(fields.weaponKind == "melee", "melee " .. row.id)
				check(fields.weaponDamage == s.stats.meleeDamage(row), "weaponDamage " .. row.id)
				check(fields.weaponRange == row.reach, "range " .. row.id)
				check(fields.weaponCooldown == row.cooldown, "cooldown " .. row.id)
			end
		end,
	},
	{
		name = "weapondefs every weaponType has grips, melee animations and pose data",
		run = function(s)
			for _, weaponType in ipairs(s.defs.TYPES) do
				check(s.grips.byType[weaponType] ~= nil, "WeaponGrips.byType." .. weaponType)
				check(s.animations.weapons[weaponType] ~= nil, "MeleeAnimations.weapons." .. weaponType)
				check(s.poses.animations[weaponType] ~= nil, "MeleePoseData.animations." .. weaponType)
			end
			for _, row in ipairs(s.defs.rows) do
				check(s.grips.byType[row.weaponType] ~= nil, "grip for " .. row.id)
			end
		end,
	},
	{
		name = "weapondefs uploaded rows accept the raw mesh size measured in Studio",
		run = function(s)
			local count = 0
			for id, upload in pairs(UPLOADED) do
				local entry = s.defs.codeMeshEntry(s.defs.byId[id])
				check(entry ~= nil, "entry " .. id)
				check(s.visual.validateEntry(entry) == nil, "validateEntry " .. id)
				local raw = { X = upload.raw[1], Y = upload.raw[2], Z = upload.raw[3] }
				check(s.visual.meshSizeMatches(raw, entry), "measured raw size " .. id)
				count += 1
			end
			check(count == 52, "52 uploaded rows")
		end,
	},
	{
		name = "weapondefs codeMeshEntry is nil without a mesh and valid with one, accepting stud or raw size",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				local entry = s.defs.codeMeshEntry(row)
				check(entry ~= nil and entry.meshId == uploadedMeshId(row.id), "entry for " .. row.id)
			end
			local synthetic: any = table.clone(s.defs.byId.SpearHalberd)
			synthetic.meshId = nil
			check(s.defs.codeMeshEntry(synthetic) == nil, "no entry while meshId is nil")
			synthetic.meshId = "rbxassetid://123"
			local entry = s.defs.codeMeshEntry(synthetic)
			check(entry ~= nil, "entry")
			check(
				s.visual.validateEntry(entry) == nil,
				"validateEntry: " .. tostring(s.visual.validateEntry(entry))
			)
			check(entry.expectedMeshSize.z == synthetic.meshSizeStuds.z * 28, "raw size is 28x")
			check(entry.expectedMeshSizeAlt.z == synthetic.meshSizeStuds.z, "alt size is the stud size")
			check(
				entry.gripPosZ == synthetic.gripOffsetStuds and entry.weaponType == "spear",
				"grip and type"
			)
			local m = synthetic.meshSizeStuds
			check(s.defs.sizeMatches(m.x, m.y, m.z, entry), "stud size matches")
			check(s.defs.sizeMatches(m.x * 28, m.y * 28, m.z * 28, entry), "raw size matches")
			check(not s.defs.sizeMatches(m.x * 2, m.y, m.z, entry), "wrong size rejected")
			check(not s.defs.sizeMatches(m.x * 28.8, m.y * 28, m.z * 28, entry), "outside tolerance rejected")
		end,
	},
	{
		name = "weapondefs v3 rows: grip offsets from the model specs, off-axis gripPosY only on the axes and two daggers",
		run = function(s)
			local specs: { [string]: { number } } = { -- gripOffsetPredictedRenderedStuds z, y
				SwordHumanArming = { 1.571, 0 },
				SwordHumanBastard = { 1.383, 0 },
				SwordElfLeafBlade = { 1.418, 0 },
				SwordElfShort = { 1.139, 0 },
				SwordDwarfBroad = { 1.293, 0 },
				SwordDwarfShort = { 1.218, 0 },
				DaggerHumanHunting = { 0.6, 0 },
				DaggerHumanRondel = { 0.668, 0 },
				AxeHumanHatchet = { 1.0, 0.171 },
				AxeOrcCleaver = { 1.479, -0.173 },
				AxeOrcWar = { 1.55, 0.113 },
				AxeDwarfBearded = { 1.45, 0.236 },
				SwordOrcSlab = { 1.196, 0 },
				SwordGoblinScrap = { 1.05, 0 },
				SwordGoblinRusty = { 0.893, 0 },
				SwordUndeadGrave = { 1.436, 0 },
			}
			for id, want in pairs(specs) do
				local row: any = table.clone(s.defs.byId[id])
				check(row.gripOffsetStuds == want[1], "grip z " .. id)
				check((row.gripPosY or 0) == want[2], "grip y " .. id)
				row.meshId = "rbxassetid://123"
				local entry = s.defs.codeMeshEntry(row)
				check(s.visual.validateEntry(entry) == nil, "entry valid " .. id)
				check(entry.gripPosY == row.gripPosY and entry.gripPosZ == want[1], "entry grip " .. id)
			end
			local offAxisDaggers: { [string]: number } = { DaggerBandit = 0.039, DaggerBanditShort = 0.005 }
			for id, want in pairs(offAxisDaggers) do
				check(s.defs.byId[id].gripPosY == want, "grip y " .. id)
			end
			for _, row in ipairs(s.defs.rows) do
				check(
					row.gripPosY == nil or row.weaponType == "axe" or offAxisDaggers[row.id] ~= nil,
					"unexpected gripPosY " .. row.id
				)
			end
			local bad: any = table.clone(s.defs.byId.AxeHumanHatchet)
			bad.meshId = "rbxassetid://123"
			for _, value in ipairs({ 0 / 0, math.huge, "1" } :: { any }) do
				bad.gripPosY = value
				check(s.visual.validateEntry(s.defs.codeMeshEntry(bad)) ~= nil, "bad gripPosY accepted")
			end
			check(
				string.find(
					s.read("src/server/EldoriaServer.server.luau"),
					"tool.Grip = CFrame.new(0, codeEntry.gripPosY or 0, codeEntry.gripPosZ)",
					1,
					true
				),
				"the server applies gripPosY"
			)
		end,
	},
	{
		name = "weapondefs prototypeParts: handle first, head at -Z, connected, bounded, butt >= 0.2 behind the fist",
		run = function(s)
			local NAMES: { [string]: string } =
				{ spear = "Handle,Blade", hammer = "Handle,Blade", dagger = "Handle,Guard,Blade" }
			for _, row in ipairs(s.defs.rows) do
				local parts = s.defs.prototypeParts(row)
				if row.weaponType == "sword" or row.weaponType == "axe" then
					check(parts == nil, "sword and axe use the inline prototypes: " .. row.id)
					continue
				end
				local names = {}
				local front = 0
				for i, part in ipairs(parts) do
					table.insert(names, part.name)
					for _, axis in ipairs({ "x", "y", "z" }) do
						local size = part.size[axis]
						check(isFinite(size) and size >= 0.05, row.id .. " " .. part.name .. " " .. axis)
						check(axis == "z" or size <= 1, row.id .. " " .. part.name .. " too wide " .. axis)
					end
					local partFront, partBack = part.z - part.size.z / 2, part.z + part.size.z / 2
					if i == 1 then
						check(part.z == 0, row.id .. " handle at the origin")
					else
						check(part.z < 0, row.id .. " " .. part.name .. " towards -Z")
						check(partBack <= 0 and partBack >= front - 1e-9, row.id .. " gap at " .. part.name)
					end
					front = math.min(front, partFront)
				end
				check(table.concat(names, ",") == NAMES[row.weaponType], "parts " .. row.id)
				local handle, last = parts[1], parts[#parts]
				check(math.abs(last.z - last.size.z / 2 - front) < 1e-9, row.id .. " head is the front end")
				local back = handle.size.z / 2
				local butt = back - s.grips.get(row.weaponType).gripPosZ
				check(butt >= 0.2 and butt <= 0.41, string.format("%s butt %.3f", row.id, butt))
				if row.weaponType == "hammer" then
					check(handle.size.z == 1.7, "haft " .. row.id)
					check(last.size.z <= 1.1, "head length " .. row.id)
				else
					check(math.abs(back - front - row.lengthStuds) < 1e-9, "total length " .. row.id)
				end
				if row.weaponType == "spear" then
					check(
						handle.size.z == row.lengthStuds and row.lengthStuds == 4.8,
						"full shaft " .. row.id
					)
				end
			end
			check(s.defs.prototypeParts({ weaponType = "sword", lengthStuds = 5 }) == nil, "other types nil")
		end,
	},
	{
		name = "weapondefs swordPrototype: default numbers, row-length scaling, connected, bounded, monotone, clamped",
		run = function(s)
			local function near(a: number, b: number, msg: string)
				check(math.abs(a - b) < 1e-9, string.format("%s (%.6f vs %.6f)", msg, a, b))
			end
			local d = s.defs.swordPrototype(nil)
			check(
				d.handle.size.x == 0.4 and d.handle.size.y == 0.4 and d.handle.size.z == 1.4,
				"default handle"
			)
			check(d.handle.z == 0, "default handle at origin")
			check(d.guard.size.x == 0.25 and d.guard.size.y == 1.6 and d.guard.size.z == 0.3, "default guard")
			check(d.guard.z == -0.85, "default guard z")
			check(d.blade.size.x == 0.12 and d.blade.size.y == 0.3 and d.blade.size.z == 3.4, "default blade")
			check(d.blade.z == -2.7, "default blade z")
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, -math.huge, "2.4" :: any, true :: any }) do
				local g = s.defs.swordPrototype(bad :: any)
				check(
					g.handle.size.z == 1.4
						and g.guard.size.y == 1.6
						and g.guard.size.z == 0.3
						and g.guard.z == -0.85
						and g.blade.size.z == 3.4
						and g.blade.z == -2.7,
					"garbage input gives the default: " .. tostring(bad)
				)
			end
			check(s.defs.swordPrototype(5.1).blade.z == -2.7, "5.1 is the default build")
			check(s.defs.swordPrototype(9).blade.size.z == 3.4, "clamped to 5.1 above")

			local function extent(g: any)
				local butt = g.handle.size.z / 2
				local tip = g.blade.z - g.blade.size.z / 2
				return butt, tip
			end
			local butt, tip = extent(s.defs.swordPrototype(2.4))
			near(butt - tip, 2.4, "total length along z")
			check(
				math.abs(butt - 0.329) < 0.001 and math.abs(-tip - 2.071) < 0.001,
				"hand check 0.33 behind, 2.07 ahead"
			)
			local lastTotal, lastBlade = 0, 0
			for i = 0, 51 do
				local length = 1.0 + (5.1 - 1.0) * i / 51
				local g = s.defs.swordPrototype(length)
				local b, t = extent(g)
				near(b - t, length, "total length")
				-- connected: handle front = guard back, guard front = blade back
				near(
					g.guard.z + g.guard.size.z / 2,
					-g.handle.size.z / 2,
					"guard back meets the handle front"
				)
				near(
					g.blade.z + g.blade.size.z / 2,
					g.guard.z - g.guard.size.z / 2,
					"blade back meets the guard front"
				)
				check(
					g.handle.size.z <= 1.4
						and g.guard.size.y <= 1.6
						and g.guard.size.z <= 0.3
						and g.blade.size.z <= 3.4
						and g.guard.size.y >= 0.5
						and g.handle.size.x == 0.4
						and g.blade.size.x == 0.12
						and g.blade.size.y == 0.3,
					"bounded by the default"
				)
				check(b - t >= lastTotal and g.blade.size.z >= lastBlade, "monotone in length")
				lastTotal, lastBlade = b - t, g.blade.size.z
			end
			near(
				select(1, extent(s.defs.swordPrototype(0.2))) - select(2, extent(s.defs.swordPrototype(0.2))),
				1.0,
				"clamps at 1.0"
			)
			near(
				select(1, extent(s.defs.swordPrototype(7))) - select(2, extent(s.defs.swordPrototype(7))),
				5.1,
				"clamps at 5.1"
			)
		end,
	},
	{
		name = "weapondefs has no requires and no Roblox globals in the module source",
		run = function(s)
			local text = s.read("src/shared/Eldoria/WeaponDefs.luau")
			check(string.find(text, "require(", 1, true) == nil, "no require call")
			for _, needle in ipairs({ "game:", "Instance.new", "Color3", "Vector3", "script." }) do
				check(string.find(text, needle, 1, true) == nil, "forbidden: " .. needle)
			end
		end,
	},
}

return cases
