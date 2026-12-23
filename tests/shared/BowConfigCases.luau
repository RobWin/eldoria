--!strict
-- BowConfig: the bow is a Studio-only test path (docs/RANGED-ANIMATION.md section 9). Lune only.
-- Subject: { config = BowConfig, read = readFile, listAll = src file lister }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {
	{
		name = "BowConfig: false outside Studio, true in Studio, result is a strict boolean",
		run = function(s)
			expect(s.config.isEnabled(false) == false, "a live server never enables the bow")
			expect(s.config.isEnabled(true) == true, "Studio enables the test bow")
		end,
	},
	{
		name = "BowConfig: non-boolean input stays false",
		run = function(s)
			expect(s.config.isEnabled(nil) == false, "nil")
			for _, value in ipairs({ "true", 1, 0, {}, "" } :: { any }) do
				expect(s.config.isEnabled(value) == false, "value of type " .. type(value))
			end
		end,
	},
	{
		name = "BowConfig: frozen, and only the port and the test kit rules read it",
		run = function(s)
			expect(table.isfrozen(s.config), "the switch cannot be changed at runtime")
			local readers = {}
			for _, path in ipairs(s.listAll("src")) do
				local normal = string.gsub(path, "\\", "/")
				if
					string.find(normal, "%.luau$")
					and not string.find(normal, "Eldoria/BowConfig.luau", 1, true)
					and string.find(s.read(path), "BowConfig", 1, true)
				then
					table.insert(readers, normal)
				end
			end
			table.sort(readers)
			local list = table.concat(readers, ", ")
			expect(#readers == 2, "two readers, got " .. list)
			expect(
				string.find(list, "src/server/EldoriaSurvivorCorePort.luau", 1, true) ~= nil,
				"server port"
			)
			expect(string.find(list, "src/shared/Eldoria/BowTestKit.luau", 1, true) ~= nil, "test kit rules")
		end,
	},
}

return cases
