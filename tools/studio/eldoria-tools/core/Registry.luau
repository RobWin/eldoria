--!strict
-- Module registry for the Eldoria tools shell: validates module definitions, builds parameter values, loads modules.
-- Pure Luau (no Roblox API), runs in Lune tests and in the Studio plugin.
--
-- A module is a table (one ModuleScript in modules/):
--   id: string (a-z, 0-9, "-" "_"), title: string (German), inputs: "point" | "path" | "area" | "none",
--   params: { { key, label, type = "number" | "boolean" | "choice", default, min?, max?, options? } },
--   plan(params, input, sampleHeight) -> plan        (pure, deterministic per seed; input = {point=} | {path=} | {area=})
--   apply(plan, services) -> record                  (writes into the place; record must be enough to undo)
--   remove(record, services)                         (undoes apply without destroying what existed before)

local Registry = {}

export type Param = {
	key: string,
	label: string,
	type: string,
	default: any,
	min: number?,
	max: number?,
	options: { string }?,
}

export type Module = {
	id: string,
	title: string,
	inputs: string,
	params: { Param },
	plan: (params: { [string]: any }, input: any, sampleHeight: (number, number) -> number) -> any,
	apply: (plan: any, services: any) -> any,
	remove: (record: any, services: any) -> any,
}

local INPUTS = { point = true, path = true, area = true, none = true }
local TYPES = { number = true, boolean = true, choice = true }

-- Returns a list of problems (empty = valid).
function Registry.validate(def: any): { string }
	local errors = {}
	local function bad(msg: string)
		table.insert(errors, msg)
	end
	if type(def) ~= "table" then
		return { "module is not a table" }
	end
	if type(def.id) ~= "string" or not string.match(def.id, "^[a-z0-9][a-z0-9_%-]*$") then
		bad("id must be a lowercase string (a-z, 0-9, - _)")
	end
	if type(def.title) ~= "string" or def.title == "" then
		bad("title must be a non-empty string")
	end
	if not INPUTS[def.inputs] then
		bad("inputs must be point, path, area or none")
	end
	if type(def.params) ~= "table" then
		bad("params must be a list")
	else
		local seen: { [string]: boolean } = {}
		for i, p in ipairs(def.params) do
			local where = "param " .. i
			if type(p) ~= "table" or type(p.key) ~= "string" or p.key == "" then
				bad(where .. ": key missing")
			else
				where = "param " .. p.key
				if seen[p.key] then
					bad(where .. ": duplicate key")
				end
				seen[p.key] = true
				if type(p.label) ~= "string" then
					bad(where .. ": label missing")
				end
				if not TYPES[p.type] then
					bad(where .. ": type must be number, boolean or choice")
				elseif p.type == "number" then
					if type(p.default) ~= "number" then
						bad(where .. ": default must be a number")
					else
						if p.min ~= nil and type(p.min) ~= "number" then
							bad(where .. ": min must be a number")
						end
						if p.max ~= nil and type(p.max) ~= "number" then
							bad(where .. ": max must be a number")
						end
						if type(p.min) == "number" and type(p.max) == "number" and p.min > p.max then
							bad(where .. ": min is above max")
						end
						if
							(type(p.min) == "number" and p.default < p.min)
							or (type(p.max) == "number" and p.default > p.max)
						then
							bad(where .. ": default outside min/max")
						end
					end
				elseif p.type == "boolean" then
					if type(p.default) ~= "boolean" then
						bad(where .. ": default must be a boolean")
					end
				else
					if type(p.options) ~= "table" or #p.options == 0 then
						bad(where .. ": choice needs options")
					elseif not table.find(p.options, p.default) then
						bad(where .. ": default is not one of the options")
					end
				end
			end
		end
	end
	for _, fn in { "plan", "apply", "remove" } do
		if type(def[fn]) ~= "function" then
			bad(fn .. " must be a function")
		end
	end
	return errors
end

function Registry.defaults(def: Module): { [string]: any }
	local out = {}
	for _, p in def.params do
		out[p.key] = p.default
	end
	return out
end

-- Turns raw values (e.g. text from a box) into valid parameters: numbers clamped, booleans parsed, choices checked;
-- anything invalid falls back to the previous value (or the default).
function Registry.coerce(def: Module, raw: { [string]: any }, previous: { [string]: any }?): { [string]: any }
	local out = {}
	for _, p in def.params do
		local value = raw[p.key]
		local fallback = if previous and previous[p.key] ~= nil then previous[p.key] else p.default
		if p.type == "number" then
			local n = if type(value) == "number" then value else tonumber(value)
			if n == nil or n ~= n or n == math.huge or n == -math.huge then
				n = fallback
			end
			if p.min ~= nil then
				n = math.max(n, p.min)
			end
			if p.max ~= nil then
				n = math.min(n, p.max)
			end
			out[p.key] = n
		elseif p.type == "boolean" then
			if type(value) == "boolean" then
				out[p.key] = value
			elseif value == "true" or value == 1 then
				out[p.key] = true
			elseif value == "false" or value == 0 then
				out[p.key] = false
			else
				out[p.key] = fallback
			end
		else
			out[p.key] = if p.options and table.find(p.options, value) then value else fallback
		end
	end
	return out
end

-- Loads modules. children = list of {Name, ...}; loader(child) returns the module table (pcall'ed: a broken module never
-- stops the others). Returns (modules sorted by title, problems).
function Registry.load(children: { any }, loader: (any) -> any): ({ Module }, { string })
	local modules: { Module } = {}
	local problems: { string } = {}
	local ids: { [string]: boolean } = {}
	for _, child in children do
		local name = tostring(child.Name)
		local ok, def = pcall(loader, child)
		if not ok then
			table.insert(problems, name .. ": " .. tostring(def))
		else
			local errors = Registry.validate(def)
			if #errors > 0 then
				table.insert(problems, name .. ": " .. table.concat(errors, "; "))
			elseif ids[def.id] then
				table.insert(problems, name .. ": id '" .. def.id .. "' is already used")
			else
				ids[def.id] = true
				table.insert(modules, def)
			end
		end
	end
	table.sort(modules, function(a, b)
		return a.title < b.title
	end)
	return modules, problems
end

return Registry
