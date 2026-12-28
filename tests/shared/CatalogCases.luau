--!strict
-- Same executable assertions run in Lune and a disposable Roblox place.
type Item = {
	Name: string,
	Type: string,
	Color: any,
	Damage: number?,
	HealAmount: number?,
	healFraction: number?,
	healSeconds: number?,
	weaponType: string?,
}
type Catalog = {
	Items: { [string]: Item },
	Recipes: { [string]: { Ingredients: { [string]: number } } },
	Get: (string) -> Item?,
}
type Case = { name: string, run: (Catalog) -> () }

local WEAPON_TYPES: { [string]: boolean } = {
	sword = true,
	axe = true,
	bow = true,
	crossbow = true,
	hammer = true,
	spear = true,
	dagger = true,
	staff = true,
}

local cases: { Case } = {
	{
		name = "catalog IDs resolve to valid definitions",
		run = function(catalog)
			assert(next(catalog.Items) ~= nil, "Catalog is empty")
			for id, item in pairs(catalog.Items) do
				assert(#id > 0 and #item.Name > 0, "Invalid item name")
				assert(catalog.Get(id) == item, "Lookup mismatch: " .. id)
				assert(typeof(item.Color) == "Color3", "Invalid color: " .. id)
			end
			assert(catalog.Get("__unknown_test_item__") == nil, "Unknown item must not resolve")
		end,
	},
	{
		name = "tools and consumables have valid gameplay values",
		run = function(catalog)
			for id, item in pairs(catalog.Items) do
				if item.Type == "Tool" then
					local damage = item.Damage
					assert(damage ~= nil and damage > 0 and damage < math.huge, "Invalid damage: " .. id)
				elseif item.Type == "Consumable" then
					local heal = item.HealAmount
					local fraction, seconds = item.healFraction, item.healSeconds
					if id == "RepairKit" then
						assert(heal == nil and fraction == nil and seconds == nil, "a repair kit never heals")
					elseif fraction ~= nil then
						assert(heal == nil, "one kind of healing only: " .. id)
						assert(fraction > 0 and fraction <= 1, "Invalid healFraction: " .. id)
						assert(seconds ~= nil and seconds > 0 and seconds < 60, "Invalid healSeconds: " .. id)
					else
						assert(heal ~= nil and heal > 0 and heal < math.huge, "Invalid healing: " .. id)
					end
				elseif item.Type == "Ammo" then
					local ammo: any = item
					assert(ammo.ammoDamage > 0 and ammo.ammoDamage < math.huge, "Invalid ammoDamage: " .. id)
					assert(ammo.ammoDrop > 0 and ammo.ammoDrop < math.huge, "Invalid ammoDrop: " .. id)
					assert(item.Damage == nil, "ammo is not a weapon: " .. id)
				else
					assert(item.Type == "Material" or item.Type == "Armor", "Unknown item type: " .. id)
				end
			end
		end,
	},
	{
		name = "recipes reference existing items and positive integer quantities",
		run = function(catalog)
			assert(next(catalog.Recipes) ~= nil, "Recipe catalog is empty")
			for id, recipe in pairs(catalog.Recipes) do
				assert(catalog.Get(id) ~= nil, "Unknown recipe output: " .. id)
				assert(next(recipe.Ingredients) ~= nil, "Empty recipe: " .. id)
				for ingredient, count in pairs(recipe.Ingredients) do
					assert(catalog.Get(ingredient) ~= nil, "Unknown recipe ingredient: " .. ingredient)
					assert(count > 0 and count < math.huge and count % 1 == 0, "Invalid ingredient quantity")
					assert(ingredient ~= id, "Recipe cannot require itself")
				end
			end
		end,
	},
	{
		name = "weaponType is only sword, axe, bow, crossbow, hammer, spear, dagger or staff, on tools only, and absent on pickaxe",
		run = function(catalog)
			for id, item in pairs(catalog.Items) do
				if item.weaponType ~= nil then
					assert(item.Type == "Tool", "weaponType on non-tool: " .. id)
					assert(WEAPON_TYPES[item.weaponType] == true, "Invalid weaponType: " .. id)
				end
			end
			assert(catalog.Items.OldSword.weaponType == "sword", "OldSword is a sword")
			assert(catalog.Items.IronSword.weaponType == "sword", "IronSword is a sword")
			assert(catalog.Items.StoneAxe.weaponType == "axe", "StoneAxe is an axe")
			assert(catalog.Items.Shortbow.weaponType == "bow", "Shortbow is a bow")
			assert(catalog.Items.HuntingCrossbow.weaponType == "crossbow", "HuntingCrossbow is a crossbow")
			assert(catalog.Items.StonePickaxe.weaponType == nil, "pickaxe keeps toolslash")
			assert(catalog.Items.ElderStaff.weaponType == "staff", "elder staff uses the staff cast pose")
		end,
	},
	{
		name = "bow and arrow are plain data: one ammo id, no toolType, category or onConsume, no recipe",
		run = function(catalog)
			local bow: any = catalog.Items.Shortbow
			local arrow: any = catalog.Items.Arrow
			assert(bow.weaponAmmo == "Arrow" and arrow.Type == "Ammo", "the bow names its one ammo item")
			assert(bow.weaponMaxRange <= 300, "bow range bound")
			local crossbow: any = catalog.Items.HuntingCrossbow
			assert(crossbow.weaponAmmo == "CrossbowBolt", "the crossbow names its one ammo item")
			assert(crossbow.weaponMaxRange <= 300, "crossbow range bound")
			assert(crossbow.weaponDrawTime > bow.weaponDrawTime, "the crossbow is slower")
			assert(crossbow.Damage > bow.Damage, "the crossbow hits harder")
			for _, id in ipairs({
				"Shortbow",
				"HuntingCrossbow",
				"Arrow",
				"WarArrow",
				"FireArrow",
				"CrossbowBolt",
			}) do
				local def: any = catalog.Items[id]
				assert(def.Type == (if def.weaponAmmo then "Tool" else "Ammo"), "type of " .. id)
				assert(def.toolType == nil and def.category == nil and def.onConsume == nil, id)
				assert(def.ammoMods == nil and def.weaponKind == nil, "no vendor or effect field on " .. id)
				-- WarArrow and FireArrow stay unfireable until ammo selection exists.
				if def.weaponAmmo then
					assert(def.weaponAmmo == "Arrow" or def.weaponAmmo == "CrossbowBolt", "ammo of " .. id)
				end
				assert(catalog.Recipes[id] == nil, "no recipe yet for " .. id)
				for product, recipe in pairs(catalog.Recipes) do
					assert(recipe.Ingredients[id] == nil, id .. " is an ingredient of " .. product)
				end
			end
		end,
	},
	{
		name = "twoHanded is a boolean on tools only and set on the staff and the placeholder bows",
		run = function(catalog)
			for id, item in pairs(catalog.Items) do
				local flag = (item :: any).twoHanded
				if flag ~= nil then
					assert(type(flag) == "boolean", "twoHanded must be boolean: " .. id)
					assert(item.Type == "Tool", "twoHanded on non-tool: " .. id)
				end
			end
			assert((catalog.Items.ElderStaff :: any).twoHanded == true, "staff is two-handed")
			assert((catalog.Items.Shortbow :: any).twoHanded == true, "bow is two-handed (placeholder)")
			assert((catalog.Items.HuntingCrossbow :: any).twoHanded == true, "crossbow is two-handed")
			assert((catalog.Items.OldSword :: any).twoHanded == nil, "sword is one-handed")
		end,
	},
	{
		name = "catalog footprints and stacks follow the owner table for all items",
		run = function(catalog)
			local items: any = catalog.Items
			local count = 0
			for id, def in pairs(items) do
				count += 1
				assert(def.width >= 1 and def.width % 1 == 0, "width " .. id)
				assert(def.height >= 1 and def.height % 1 == 0, "height " .. id)
				assert(def.maxStack >= 1 and def.maxStack % 1 == 0, "maxStack " .. id)
				assert(def.Type ~= "Tool" or def.maxStack == 1, "tool never stacks " .. id)
			end
			assert(count == 107, "107 item ids, got " .. count)
			local expected: { [string]: { number } } = {
				OldSword = { 2, 4, 1 },
				WoodenSword = { 2, 4, 1 },
				IronSword = { 2, 4, 1 },
				StoneAxe = { 2, 3, 1 },
				StonePickaxe = { 2, 3, 1 },
				ElderStaff = { 1, 4, 1 },
				Bandage = { 1, 1, 5 },
				HealingSalve = { 1, 1, 5 },
				MoonSalve = { 1, 1, 5 },
				RepairKit = { 1, 1, 5 }, -- placeholder stack
				WaterFlask = { 1, 2, 1 },
				Bread = { 1, 1, 10 },
				Wildberries = { 1, 1, 10 },
				Wood = { 1, 2, 10 },
				Elderwood = { 1, 2, 10 },
				WolfPelt = { 2, 2, 5 },
				BoarHide = { 2, 2, 5 },
				WyvernScale = { 2, 2, 5 },
				BanditCoin = { 1, 1, 99 },
				Shortbow = { 2, 4, 1 }, -- placeholder size
				Arrow = { 1, 1, 99 },
				HuntingCrossbow = { 3, 2, 1 }, -- placeholder size
				BowElfYew = { 2, 4, 1 }, -- placeholder sizes
				BowOrcHorn = { 2, 4, 1 },
				CrossbowDwarfHeavy = { 3, 2, 1 },
				StaffElfMoonwood = { 1, 4, 1 },
				StaffHumanArchmage = { 1, 4, 1 },
				ShieldHumanHeater = { 2, 4, 1 },
				ShieldElfLeaf = { 2, 4, 1 },
				ShieldDwarfIronbound = { 2, 4, 1 },
				ShieldOrcScrapwood = { 2, 4, 1 },
				WarArrow = { 1, 1, 99 },
				FireArrow = { 1, 1, 99 },
				CrossbowBolt = { 1, 1, 99 },
				Stone = { 1, 1, 20 },
				IronOre = { 1, 1, 20 },
				Herb = { 1, 1, 20 },
				GoblinTrinket = { 1, 1, 20 },
				Moonpetal = { 1, 1, 20 },
				Glowcap = { 1, 1, 20 },
				BoneShard = { 1, 1, 20 },
				SpiderSilk = { 1, 1, 20 },
				RatTail = { 1, 1, 20 },
				SlimeGel = { 1, 1, 20 },
				StoneShard = { 1, 1, 20 },
				ImpAsh = { 1, 1, 20 },
			}
			for id, want in pairs(expected) do
				local def = items[id]
				assert(def ~= nil, "missing item " .. id)
				assert(def.width == want[1] and def.height == want[2], "footprint " .. id)
				assert(def.maxStack == want[3], "maxStack " .. id)
			end
			for _, id in { "OldSword", "WoodenSword", "IronSword" } do
				assert(items[id].canRotate == true, "swords rotate " .. id)
			end
		end,
	},
	{
		name = "catalog FootprintDefaults hold equipment footprints and no item ids",
		run = function(catalog)
			local data: any = catalog
			local defaults = data.FootprintDefaults
			assert(type(defaults) == "table", "FootprintDefaults exists")
			local want: { [string]: { number } } = {
				shield = { 2, 4 },
				helmet = { 2, 2 },
				chest = { 2, 3 },
				legs = { 2, 3 },
				boots = { 2, 2 },
				gloves = { 2, 2 },
				ring = { 1, 1 },
				amulet = { 1, 1 },
			}
			local n = 0
			for key, fp in pairs(defaults) do
				n += 1
				assert(want[key] ~= nil, "unexpected category " .. tostring(key))
				assert(fp.width == want[key][1] and fp.height == want[key][2], "footprint " .. key)
				assert(catalog.Items[key] == nil, "category must not be an item id: " .. key)
			end
			assert(n == 8, "eight categories")
			for id in pairs(catalog.Items) do
				assert(defaults[id] == nil, "item id in FootprintDefaults: " .. id)
			end
		end,
	},
}

return cases
