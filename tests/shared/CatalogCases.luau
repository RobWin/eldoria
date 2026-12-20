--!strict
-- Same executable assertions run in Lune and a disposable Roblox place.
type Item = {
	Name: string,
	Type: string,
	Color: any,
	Damage: number?,
	HealAmount: number?,
	weaponType: string?,
}
type Catalog = {
	Items: { [string]: Item },
	Recipes: { [string]: { Ingredients: { [string]: number } } },
	Get: (string) -> Item?,
}
type Case = { name: string, run: (Catalog) -> () }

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
					assert(heal ~= nil and heal > 0 and heal < math.huge, "Invalid healing: " .. id)
				else
					assert(item.Type == "Material", "Unknown legacy item type: " .. id)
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
		name = "weaponType is only sword or axe, on tools only, and absent on pickaxe and staff",
		run = function(catalog)
			for id, item in pairs(catalog.Items) do
				if item.weaponType ~= nil then
					assert(item.Type == "Tool", "weaponType on non-tool: " .. id)
					assert(
						item.weaponType == "sword" or item.weaponType == "axe",
						"Invalid weaponType: " .. id
					)
				end
			end
			assert(catalog.Items.OldSword.weaponType == "sword", "OldSword is a sword")
			assert(catalog.Items.IronSword.weaponType == "sword", "IronSword is a sword")
			assert(catalog.Items.StoneAxe.weaponType == "axe", "StoneAxe is an axe")
			assert(catalog.Items.StonePickaxe.weaponType == nil, "pickaxe keeps toolslash")
			assert(catalog.Items.ElderStaff.weaponType == nil, "staff keeps toolslash")
		end,
	},
}

return cases
