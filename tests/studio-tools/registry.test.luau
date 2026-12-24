-- Run: lune run tests/studio-tools/registry.test.luau
local Support = require("./support")
local R = Support.load("core/Registry.luau")
local check, finish = Support.runner("registry")

local function module(overrides: any?): any
	local m = {
		id = "test-modul",
		title = "Test",
		inputs = "point",
		params = {
			{ key = "h", label = "Höhe", type = "number", default = 10, min = 0, max = 100 },
			{ key = "on", label = "An", type = "boolean", default = true },
			{ key = "kind", label = "Art", type = "choice", default = "a", options = { "a", "b" } },
		},
		plan = function() end,
		apply = function() end,
		remove = function() end,
	}
	for k, v in overrides or {} do
		m[k] = v
	end
	return m
end

check("a valid module has no problems", #R.validate(module()) == 0)
check("non-table is rejected", #R.validate(5) == 1)
check("bad id is rejected", #R.validate(module({ id = "Bad Id" })) > 0)
check("missing title is rejected", #R.validate(module({ title = "" })) > 0)
check("unknown input kind is rejected", #R.validate(module({ inputs = "line" })) > 0)
for _, kind in { "point", "path", "area", "none" } do
	check("input kind " .. kind .. " is accepted", #R.validate(module({ inputs = kind })) == 0)
end
check("missing plan function is rejected", #R.validate(module({ plan = false })) > 0)
check("missing remove function is rejected", #R.validate(module({ remove = false })) > 0)
check("number default outside min/max is rejected", #R.validate(module({
	params = { { key = "h", label = "H", type = "number", default = 500, min = 0, max = 100 } },
})) > 0)
check(
	"min above max is rejected",
	#R.validate(
			module({ params = { { key = "h", label = "H", type = "number", default = 5, min = 9, max = 1 } } })
		) > 0
)
check("choice default must be an option", #R.validate(module({
	params = { { key = "k", label = "K", type = "choice", default = "z", options = { "a" } } },
})) > 0)
check(
	"boolean default must be a boolean",
	#R.validate(module({ params = { { key = "b", label = "B", type = "boolean", default = 1 } } })) > 0
)
check("duplicate param keys are rejected", #R.validate(module({
	params = {
		{ key = "h", label = "A", type = "number", default = 1 },
		{ key = "h", label = "B", type = "number", default = 1 },
	},
})) > 0)
check(
	"unknown param type is rejected",
	#R.validate(module({ params = { { key = "x", label = "X", type = "color", default = 1 } } })) > 0
)

local d = R.defaults(module())
check("defaults are collected", d.h == 10 and d.on == true and d.kind == "a")

local def = module()
local c = R.coerce(def, { h = "55", on = "false", kind = "b" }, d)
check("text becomes number, boolean and choice", c.h == 55 and c.on == false and c.kind == "b")
check(
	"numbers are clamped to min and max",
	R.coerce(def, { h = 1e9 }, d).h == 100 and R.coerce(def, { h = -4 }, d).h == 0
)
check("invalid text keeps the previous value", R.coerce(def, { h = "abc" }, { h = 42 }).h == 42)
check(
	"NaN and infinity keep the previous value",
	R.coerce(def, { h = 0 / 0 }, { h = 7 }).h == 7 and R.coerce(def, { h = math.huge }, { h = 7 }).h == 7
)
check("unknown choice keeps the previous value", R.coerce(def, { kind = "zzz" }, { kind = "b" }).kind == "b")
check("missing raw values fall back to the default", R.coerce(def, {}, nil).h == 10)

local modules, problems = R.load({
	{ Name = "z", def = module({ id = "zeta", title = "Zeta" }) },
	{ Name = "a", def = module({ id = "alpha", title = "Alpha" }) },
	{ Name = "broken", def = false },
	{ Name = "dup", def = module({ id = "alpha", title = "Dup" }) },
	{ Name = "boom", fail = true },
}, function(child: any): any
	if child.fail then
		error("kaputt")
	end
	return child.def
end)
check(
	"valid modules load, sorted by title",
	#modules == 2 and modules[1].id == "alpha" and modules[2].id == "zeta"
)
check("broken, duplicate and failing modules are reported, not fatal", #problems == 3, #problems)

finish()
