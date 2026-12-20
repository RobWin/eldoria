-- Compile source without running gameplay scripts or touching the DataModel.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local count = 0

local function visit(directory)
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			visit(path)
		elseif string.match(name, "%.luau$") then
			luau.compile(fs.readFile(path))
			count += 1
		end
	end
end

visit("src")
visit("tests")
-- Vendored upstream code is only compiled (parse check), never run or mapped.
local sourceCount = count
visit("vendor/SurvivorCore/src")
print(string.format("Compiled %d vendored SurvivorCore Luau files", count - sourceCount))
assert(count > 0, "No Luau sources compiled")
print(string.format("Compiled %d Luau files", count))
