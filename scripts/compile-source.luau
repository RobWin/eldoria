-- Compile source without running gameplay scripts or touching the DataModel.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local count = 0
local survivorCoreCount = 0

local function visit(directory)
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			visit(path)
		elseif string.match(name, "%.luau$") then
			luau.compile(fs.readFile(path))
			count += 1
			if string.sub(path, 1, 23) == "src/shared/SurvivorCore" then
				survivorCoreCount += 1
			end
		end
	end
end

-- src/shared/SurvivorCore lives under src, so it is compiled exactly once here.
visit("src")
visit("tests")
visit("tools/studio/smoke")
print(string.format("Compiled %d SurvivorCore Luau files (included in total)", survivorCoreCount))
assert(count > 0, "No Luau sources compiled")
print(string.format("Compiled %d Luau files", count))
