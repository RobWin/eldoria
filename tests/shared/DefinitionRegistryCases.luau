--!strict
-- Tests for src/shared/Eldoria/DefinitionRegistry.luau (pure generic definition registry core, BB-042 slice).
-- Subject: { DR = module, source = module source text }. The MotionProfile registry below is a TEST FIXTURE
-- only; no RaceMotion module or content file is created by this slice.
type Case = { name: string, run: (any) -> () }

local function racesSpec(): any
	return {
		name = "races",
		schemaVersion = 1,
		fields = { displayName = { type = "string", required = true } },
	}
end

local function gait(): any
	return {
		type = "table",
		required = true,
		fields = {
			cadenceMult = { type = "number", required = true, min = 0.5, max = 1.5 },
			bobAmp = { type = "number", required = true, min = 0, max = 2 },
			armSwingMult = { type = "number", required = true, min = 0, max = 3 },
			spineLeanDeg = { type = "number", required = true, min = -30, max = 30 },
		},
	}
end

-- MotionProfile fixture (consumer requirement R6/T2): the id itself references the races registry.
local function motionSpec(): any
	return {
		name = "motionProfiles",
		schemaVersion = 2,
		fields = {
			id = { type = "ref", idRef = "races", doc = "one profile per race" },
			rig = { type = "enum", required = true, values = { "r15" }, phase = "now; biped/quad later" },
			idle = {
				type = "table",
				required = true,
				fields = {
					breathAmp = { type = "number", required = true, min = 0, max = 1 },
					breathHz = { type = "number", required = true, min = 0, max = 2 },
				},
			},
			walk = gait(),
			run = gait(),
			land = {
				type = "table",
				fields = {
					squashAmp = { type = "number", required = true, min = 0, max = 1 },
					recoverTime = { type = "number", required = true, min = 0, max = 1 },
				},
			},
			combat = {
				type = "table",
				fields = { swingAmplitudeMult = { type = "number", required = true, min = 0, max = 2 } },
			},
			tags = {
				type = "list",
				maxItems = 3,
				minItems = 0,
				element = { type = "enum", values = { "heavy", "light", "agile" } },
			},
			stepCount = { type = "integer", min = 1, max = 8 },
		},
	}
end

local function gaitValues(): any
	return { cadenceMult = 1, bobAmp = 0.5, armSwingMult = 1, spineLeanDeg = 5 }
end

local function profile(id: string): any
	return {
		id = id,
		rig = "r15",
		idle = { breathAmp = 0.2, breathHz = 0.3 },
		walk = gaitValues(),
		run = gaitValues(),
		land = { squashAmp = 0.1, recoverTime = 0.4 },
		combat = { swingAmplitudeMult = 1 },
		tags = { "heavy" },
		stepCount = 2,
	}
end

local RACE_IDS = { "Human", "Elf", "Dwarf", "Orc" }

local function raceDefs(extra: string?): any
	local list = {}
	for _, id in ipairs(RACE_IDS) do
		table.insert(list, { id = id, displayName = id })
	end
	if extra then
		table.insert(list, { id = extra, displayName = extra })
	end
	return list
end

local function profileDefs(extra: string?): any
	local list = {}
	for _, id in ipairs(RACE_IDS) do
		table.insert(list, profile(id))
	end
	if extra then
		table.insert(list, profile(extra))
	end
	return list
end

local function newOk(DR: any, spec: any): any
	local registry, problems = DR.new(spec)
	assert(registry ~= nil, "spec rejected: " .. (problems[1] and problems[1].message or "?"))
	return registry
end

local function codes(problems: { any }): string
	local out = {}
	for _, p in ipairs(problems) do
		table.insert(out, p.code .. "@" .. tostring(p.field))
	end
	return table.concat(out, ",")
end

-- Loads one envelope into a fresh motion registry; returns (ok, problems, registry).
local function loadMotion(DR: any, definitions: any, version: number?): (boolean, { any }, any)
	local registry = newOk(DR, motionSpec())
	local ok, problems = registry:load({ schemaVersion = version or 2, definitions = definitions })
	return ok, problems, registry
end

local function expectOnly(problems: { any }, code: string, field: string?)
	assert(#problems == 1, "expected exactly one problem " .. code .. ", got " .. codes(problems))
	assert(problems[1].code == code, "expected " .. code .. ", got " .. codes(problems))
	if field ~= nil then
		assert(problems[1].field == field, "expected field " .. field .. ", got " .. codes(problems))
	end
end

-- Each fixture mutates a valid profile list and must fail with exactly one distinct code.
local FAILING: { { code: string, field: string?, version: number?, mutate: (any) -> () } } = {
	{
		code = "duplicate-id",
		field = "id",
		mutate = function(defs)
			table.insert(defs, profile("Human"))
		end,
	},
	{
		code = "bad-id",
		field = "id",
		mutate = function(defs)
			defs[1].id = "1human"
		end,
	},
	{
		code = "missing-required",
		field = "walk.bobAmp",
		mutate = function(defs)
			defs[1].walk.bobAmp = nil
		end,
	},
	{
		code = "unknown-field",
		field = "run.speed",
		mutate = function(defs)
			defs[1].run.speed = 3
		end,
	},
	{
		code = "wrong-type",
		field = "idle.breathHz",
		mutate = function(defs)
			defs[1].idle.breathHz = "fast"
		end,
	},
	{
		code = "out-of-range",
		field = "walk.cadenceMult",
		mutate = function(defs)
			defs[1].walk.cadenceMult = 1.6
		end,
	},
	{
		code = "non-finite",
		field = "walk.spineLeanDeg",
		mutate = function(defs)
			defs[1].walk.spineLeanDeg = 0 / 0
		end,
	},
	{
		code = "unknown-enum-value",
		field = "rig",
		mutate = function(defs)
			defs[1].rig = "quad"
		end,
	},
	{
		code = "list-too-long",
		field = "tags",
		mutate = function(defs)
			defs[1].tags = { "heavy", "light", "agile", "heavy" }
		end,
	},
	{
		code = "schema-version-mismatch",
		field = "schemaVersion",
		version = 3,
		mutate = function(_defs) end,
	},
}

local cases: { Case } = {
	{
		name = "definitionregistry: MotionProfile fixture loads, validates and reads back sorted",
		run = function(subject)
			local DR = subject.DR
			local races = newOk(DR, racesSpec())
			assert(races:load({ schemaVersion = 1, definitions = raceDefs() }), "races load")
			local motion = newOk(DR, motionSpec())
			local ok, problems = motion:load({ schemaVersion = 2, definitions = profileDefs() })
			assert(ok and #problems == 0, "motion load: " .. codes(problems))
			local result = DR.validateAll({ races, motion })
			assert(result.ok and #result.problems == 0, "validateAll: " .. codes(result.problems))
			assert(
				motion.name == "motionProfiles" and motion.schemaVersion == 2,
				"name/schemaVersion readable"
			)
			assert(motion:has("Orc") and not motion:has("Goblin") and not motion:has(42), "has")
			local orc = motion:get("Orc")
			assert(orc.walk.cadenceMult == 1 and orc.rig == "r15" and orc.tags[1] == "heavy", "get values")
			local ids = {}
			for _, def in ipairs(motion:all()) do
				table.insert(ids, def.id)
			end
			assert(
				table.concat(ids, ",") == "Dwarf,Elf,Human,Orc",
				"all() sorted by id: " .. table.concat(ids, ",")
			)
		end,
	},
	{
		name = "definitionregistry: each bad fixture fails with its own distinct code and activates nothing",
		run = function(subject)
			local seen: { [string]: boolean } = {}
			for _, fixture in ipairs(FAILING) do
				local defs = profileDefs()
				fixture.mutate(defs)
				local ok, problems, registry = loadMotion(subject.DR, defs, fixture.version)
				assert(not ok, fixture.code .. " fixture must fail")
				expectOnly(problems, fixture.code, fixture.field)
				assert(not seen[fixture.code], "code reused: " .. fixture.code)
				seen[fixture.code] = true
				assert(
					not registry:has("Elf") and #registry:all() == 0,
					fixture.code .. ": nothing activated"
				)
				-- A rejected load does not consume the registry: corrected content loads afterwards.
				local retryOk, retryProblems =
					registry:load({ schemaVersion = 2, definitions = profileDefs() })
				assert(retryOk, fixture.code .. " retry: " .. codes(retryProblems))
			end
		end,
	},
	{
		name = "definitionregistry: non-finite, ids, required and list bounds cover every variant",
		run = function(subject)
			local DR = subject.DR
			for _, bad in ipairs({ math.huge, -math.huge, 0 / 0 }) do
				local defs = profileDefs()
				defs[2].combat.swingAmplitudeMult = bad
				local _, problems = loadMotion(DR, defs)
				expectOnly(problems, "non-finite", "combat.swingAmplitudeMult")
			end
			local defs = profileDefs()
			defs[1].stepCount = 2.5
			expectOnly(select(2, loadMotion(DR, defs)), "wrong-type", "stepCount")
			defs = profileDefs()
			defs[1].stepCount = 0 / 0
			expectOnly(select(2, loadMotion(DR, defs)), "non-finite", "stepCount")
			defs = profileDefs()
			defs[1].id = nil
			expectOnly(select(2, loadMotion(DR, defs)), "missing-required", "id")
			defs = profileDefs()
			defs[1].id = 7
			expectOnly(select(2, loadMotion(DR, defs)), "bad-id", "id")
			defs = profileDefs()
			defs[1].id = "A" .. string.rep("b", 64)
			expectOnly(select(2, loadMotion(DR, defs)), "bad-id", "id")
			defs = profileDefs()
			defs[1].walk = nil
			expectOnly(select(2, loadMotion(DR, defs)), "missing-required", "walk")
			defs = profileDefs()
			defs[1].tags = { "heavy", "slow" }
			expectOnly(select(2, loadMotion(DR, defs)), "unknown-enum-value", "tags[2]")
			defs = profileDefs()
			defs[1].tags = { a = "heavy" }
			expectOnly(select(2, loadMotion(DR, defs)), "wrong-type", "tags")
			defs = profileDefs()
			defs[1].colour = "red"
			expectOnly(select(2, loadMotion(DR, defs)), "unknown-field", "colour")

			local short = newOk(DR, {
				name = "loadouts",
				schemaVersion = 1,
				fields = {
					slots = { type = "list", required = true, minItems = 2, element = { type = "string" } },
				},
			})
			local ok, problems =
				short:load({ schemaVersion = 1, definitions = { { id = "basic", slots = { "a" } } } })
			assert(not ok, "short list must fail")
			expectOnly(problems, "list-too-short", "slots")
		end,
	},
	{
		name = "definitionregistry: malformed load envelopes are wrong-type, never throw",
		run = function(subject)
			local DR = subject.DR
			local function attempt(envelope: any, field: string)
				local registry = newOk(DR, racesSpec())
				local called, ok, problems = pcall(registry.load, registry, envelope)
				assert(called, "load threw: " .. tostring(ok))
				assert(not ok and #problems >= 1, "must fail for " .. field)
				assert(problems[1].code == "wrong-type" and problems[1].field == field, codes(problems))
			end
			attempt(nil, "definitions")
			attempt("x", "definitions")
			attempt({ schemaVersion = 1, definitions = { Human = { displayName = "H" } } }, "definitions")
			attempt({ schemaVersion = 1, definitions = { "Human" } }, "definitions")
			attempt({ definitions = {} }, "schemaVersion")
			attempt({ schemaVersion = 1.5, definitions = {} }, "schemaVersion")
			attempt({ schemaVersion = 0 / 0, definitions = {} }, "schemaVersion")
		end,
	},
	{
		name = "definitionregistry: second load is already-loaded and keeps the first content",
		run = function(subject)
			local registry = newOk(subject.DR, racesSpec())
			assert(registry:load({ schemaVersion = 1, definitions = raceDefs() }), "first load")
			local ok, problems =
				registry:load({ schemaVersion = 1, definitions = { { id = "Gnome", displayName = "G" } } })
			assert(not ok, "second load rejected")
			expectOnly(problems, "already-loaded", nil)
			assert(registry:has("Human") and not registry:has("Gnome"), "first content kept")
		end,
	},
	{
		name = "definitionregistry: frozen caller input loads, stays untouched; returned copies are deep frozen",
		run = function(subject)
			local DR = subject.DR
			local input = profile("Elf")
			for _, key in ipairs({ "idle", "walk", "run", "land", "combat", "tags" }) do
				table.freeze(input[key])
			end
			table.freeze(input)
			local definitions = table.freeze({ input })
			local motion = newOk(DR, motionSpec())
			local ok, problems = motion:load(table.freeze({ schemaVersion = 2, definitions = definitions }))
			assert(ok, "frozen input must load (no re-freeze of caller tables): " .. codes(problems))
			local def = motion:get("Elf")
			assert(
				not rawequal(def, input) and not rawequal(def.walk, input.walk),
				"stored copies, not caller tables"
			)
			assert(
				table.isfrozen(def) and table.isfrozen(def.walk) and table.isfrozen(def.tags),
				"deep frozen"
			)
			-- Mutation of a returned definition throws "attempt to modify a readonly table".
			local wrote = pcall(function()
				def.rig = "quad"
			end)
			assert(not wrote and def.rig == "r15", "top-level write must throw")
			wrote = pcall(function()
				def.walk.cadenceMult = 9
			end)
			assert(not wrote and def.walk.cadenceMult == 1, "nested write must throw")
			assert(input.walk.cadenceMult == 1 and input.rig == "r15", "caller input untouched")

			-- Unfrozen caller input stays unfrozen; later caller edits do not reach the registry.
			local races = newOk(DR, racesSpec())
			local raw = { id = "Human", displayName = "Human" }
			assert(races:load({ schemaVersion = 1, definitions = { raw } }), "races load")
			assert(not table.isfrozen(raw), "caller table must not be frozen")
			raw.displayName = "Changed"
			assert(races:get("Human").displayName == "Human", "registry holds its own copy")
			-- all() returns a fresh array of the frozen definitions.
			local list = races:all()
			assert(not table.isfrozen(list) and not rawequal(list, races:all()), "fresh array per call")
			list[1] = nil
			assert(#races:all() == 1, "mutating the returned array does not affect the registry")
			local renamed = pcall(function()
				(races :: any).name = "other"
			end)
			assert(not renamed and races.name == "races", "registry object is read-only")
		end,
	},
	{
		name = "definitionregistry: validateAll reports missing references at any depth with a path",
		run = function(subject)
			local DR = subject.DR
			local races = newOk(DR, racesSpec())
			assert(races:load({ schemaVersion = 1, definitions = raceDefs() }), "races")
			local loot = newOk(DR, {
				name = "lootTables",
				schemaVersion = 1,
				fields = {
					drops = { type = "list", element = { type = "ref", idRef = "races" } },
					source = { type = "table", fields = { race = { type = "ref", idRef = "races" } } },
				},
			})
			local ok = loot:load({
				schemaVersion = 1,
				definitions = {
					{ id = "camp", drops = { "Human", "Gnome" }, source = { race = "Troll" } } :: any,
					{ id = "cave", drops = {} } :: any,
				},
			})
			assert(ok, "dangling refs still load: loaded is not reference-valid")
			local result = DR.validateAll({ races, loot })
			assert(not result.ok, "validateAll must fail")
			assert(
				codes(result.problems) == "missing-reference@drops[2],missing-reference@source.race",
				codes(result.problems)
			)
			assert(
				result.problems[1].registry == "lootTables" and result.problems[1].id == "camp",
				"problem identifies row"
			)

			-- MotionProfile whose id has no race row.
			local motion = newOk(DR, motionSpec())
			assert(
				motion:load({ schemaVersion = 2, definitions = profileDefs("Goblin") }),
				"motion with Goblin"
			)
			local missing = DR.validateAll({ races, motion })
			assert(codes(missing.problems) == "missing-reference@id", codes(missing.problems))
		end,
	},
	{
		name = "definitionregistry: validateAll set problems (duplicate, not loaded, unknown registry)",
		run = function(subject)
			local DR = subject.DR
			local races = newOk(DR, racesSpec())
			local motion = newOk(DR, motionSpec())
			assert(motion:load({ schemaVersion = 2, definitions = profileDefs() }), "motion")
			local result = DR.validateAll({ races, motion })
			assert(codes(result.problems) == "registry-not-loaded@nil", codes(result.problems))
			assert(races:load({ schemaVersion = 1, definitions = raceDefs() }), "races")
			local twin = newOk(DR, racesSpec())
			assert(twin:load({ schemaVersion = 1, definitions = raceDefs() }), "twin")
			result = DR.validateAll({ races, twin, motion })
			assert(codes(result.problems) == "duplicate-registry@nil", codes(result.problems))
			-- motion references races, which is absent from the set: one unknown-registry per ref.
			result = DR.validateAll({ motion })
			assert(
				#result.problems == 4 and result.problems[1].code == "unknown-registry",
				codes(result.problems)
			)
			result = DR.validateAll({ races, { name = "fake" } })
			assert(codes(result.problems) == "unknown-registry@nil", codes(result.problems))
			assert(DR.validateAll({}).ok, "empty set is ok")
			assert(not DR.validateAll(nil).ok, "non-array input fails without throwing")
		end,
	},
	{
		name = "definitionregistry: a new id is a data-only addition (no code change)",
		run = function(subject)
			local DR = subject.DR
			local races = newOk(DR, racesSpec())
			local motion = newOk(DR, motionSpec())
			assert(races:load({ schemaVersion = 1, definitions = raceDefs("Goblin") }), "races + Goblin")
			assert(motion:load({ schemaVersion = 2, definitions = profileDefs("Goblin") }), "motion + Goblin")
			local result = DR.validateAll({ races, motion })
			assert(result.ok, codes(result.problems))
			assert(motion:get("Goblin").rig == "r15" and #motion:all() == 5, "Goblin available")
		end,
	},
	{
		name = "definitionregistry: idPattern is per registry (PascalCase, snake_case, custom)",
		run = function(subject)
			local DR = subject.DR
			local default = newOk(DR, { name = "mixed", schemaVersion = 1 })
			assert(
				default:load({
					schemaVersion = 1,
					definitions = { { id = "Human" }, { id = "goblin_raider" } },
				}),
				"default pattern accepts PascalCase and snake_case"
			)
			local snake = newOk(DR, { name = "snake", schemaVersion = 1, idPattern = "^[a-z][a-z0-9_]*$" })
			local ok, problems = snake:load({ schemaVersion = 1, definitions = { { id = "Human" } } })
			assert(not ok, "custom pattern rejects PascalCase")
			expectOnly(problems, "bad-id", "id")
			for _, id in ipairs({ "", "_x", "a-b", "a b" }) do
				local reg = newOk(DR, { name = "r", schemaVersion = 1 })
				local okId, idProblems = reg:load({ schemaVersion = 1, definitions = { { id = id } } })
				assert(not okId and idProblems[1].code == "bad-id", "bad id accepted: '" .. id .. "'")
			end
		end,
	},
	{
		name = "definitionregistry: new() rejects malformed specs with bad-spec / bad-id-pattern, never throws",
		run = function(subject)
			local DR = subject.DR
			local function field(spec: any): any
				return { name = "x", schemaVersion = 1, fields = { f = spec } }
			end
			local function depth(n: number): any
				local spec: any = { type = "string" }
				for _ = 1, n - 1 do
					spec = { type = "table", fields = { inner = spec } }
				end
				return spec
			end
			local bad: { { any } } = {
				{ nil, "bad-spec" },
				{ 5, "bad-spec" },
				{ { schemaVersion = 1 }, "bad-spec" },
				{ { name = "x" }, "bad-spec" },
				{ { name = "x", schemaVersion = 1.5 }, "bad-spec" },
				{ { name = "x", schemaVersion = 1, extra = true }, "bad-spec" },
				{ { name = "x", schemaVersion = 1, idPattern = "^[a$" }, "bad-id-pattern" },
				{ { name = "x", schemaVersion = 1, idPattern = 5 }, "bad-id-pattern" },
				{ { name = "x", schemaVersion = 1, idPattern = "[a-z]+" }, "bad-id-pattern" },
				{ field({ type = "string", ref = "races" }), "bad-spec" },
				{ field({ type = "string", default = "a" }), "bad-spec" },
				{ field({ type = "opaque" }), "bad-spec" },
				{ field({ type = "table" }), "bad-spec" },
				{ field({ type = "list" }), "bad-spec" },
				{ field({ type = "ref" }), "bad-spec" },
				{ field({ type = "enum", values = {} }), "bad-spec" },
				{ field({ type = "enum" }), "bad-spec" },
				{ field({ type = "string", min = 1 }), "bad-spec" },
				{ field({ type = "number", min = 0 / 0 }), "bad-spec" },
				{ field({ type = "number", min = 2, max = 1 }), "bad-spec" },
				{ field({ type = "number", minItems = 1 }), "bad-spec" },
				{ field({ type = "list", element = { type = "string" }, maxItems = -1 }), "bad-spec" },
				{ field({ type = "string", values = { "a" } }), "bad-spec" },
				{ field({ type = "string", idRef = "races" }), "bad-spec" },
				{ field({ type = "string", required = "yes" }), "bad-spec" },
				{ field(depth(5)), "bad-spec" },
				{ { name = "x", schemaVersion = 1, fields = { id = { type = "string" } } }, "bad-spec" },
				{
					{
						name = "x",
						schemaVersion = 1,
						fields = { id = { type = "ref", idRef = "r", required = true } },
					},
					"bad-spec",
				},
			}
			for index, entry in ipairs(bad) do
				local called, registry, problems = pcall(DR.new, entry[1])
				assert(called, "new threw for spec " .. index .. ": " .. tostring(registry))
				assert(registry == nil and #problems >= 1, "spec " .. index .. " accepted")
				assert(problems[1].code == entry[2], "spec " .. index .. ": " .. codes(problems))
			end
			assert(DR.new(field(depth(4))) ~= nil, "depth 4 is allowed")
			assert(
				DR.new(field({ type = "number", doc = "tuning", phase = "later", min = 0 })) ~= nil,
				"doc and phase are doc-only markers"
			)
		end,
	},
	{
		name = "definitionregistry: idPattern errors after a partial match are bad-id in load, never thrown",
		run = function(subject)
			local DR = subject.DR
			-- These pass every short probe in new() (no probe starts with Q) and throw only when matching "Qx".
			for _, pattern in ipairs({ "^Q%b$", "^Q[$", "^Q%f$", "^Q%1$" }) do
				local registry, specProblems = DR.new({ name = "q", schemaVersion = 1, idPattern = pattern })
				assert(registry ~= nil, pattern .. " must pass new(): " .. codes(specProblems))
				local called, ok, problems =
					pcall(registry.load, registry, { schemaVersion = 1, definitions = { { id = "Qx" } } })
				assert(called, pattern .. ": load threw " .. tostring(ok))
				assert(not ok, pattern .. ": load must fail")
				expectOnly(problems, "bad-id", "id")
				assert(#registry:all() == 0 and not registry:has("Qx"), pattern .. ": nothing activated")
			end
			-- The same defects reached by a probe ("A", "Ab", "A1_") are rejected early by new().
			for _, pattern in ipairs({ "^A%b$", "^A[$", "^A%f$", "^A%1$" }) do
				local called, registry, problems =
					pcall(DR.new, { name = "a", schemaVersion = 1, idPattern = pattern })
				assert(called, pattern .. ": new threw")
				assert(registry == nil, pattern .. " must be rejected by new()")
				expectOnly(problems, "bad-id-pattern", "idPattern")
			end
		end,
	},
	{
		name = "definitionregistry: empty id, escaped percent anchors and pattern length cap",
		run = function(subject)
			local DR = subject.DR
			-- An empty id is bad-id even when the custom pattern would accept it.
			local star = newOk(DR, { name = "star", schemaVersion = 1, idPattern = "^[a-z]*$" })
			local ok, problems = star:load({ schemaVersion = 1, definitions = { { id = "" } } })
			assert(not ok, "empty id must fail")
			expectOnly(problems, "bad-id", "id")
			-- An even run of % before the final $ keeps $ an anchor; an odd run escapes it.
			local percent = newOk(DR, { name = "pct", schemaVersion = 1, idPattern = "^a%%$" })
			assert(percent:load({ schemaVersion = 1, definitions = { { id = "a%" } } }), "^a%%$ loads a%")
			assert(DR.new({ name = "pct4", schemaVersion = 1, idPattern = "^a%%%%$" }) ~= nil, "^a%%%%$")
			for _, pattern in ipairs({ "^a%$", "^a%%%$", "^$x", "^" }) do
				local registry, specProblems = DR.new({ name = "p", schemaVersion = 1, idPattern = pattern })
				assert(registry == nil, pattern .. " must be rejected")
				expectOnly(specProblems, "bad-id-pattern", "idPattern")
			end
			-- Size cap (not a time bound): a simple pattern over MAX_ID_PATTERN_LENGTH is rejected.
			local long = "^" .. string.rep("[a-z]", 13) .. "$"
			assert(#long > DR.MAX_ID_PATTERN_LENGTH, "fixture longer than cap")
			local registry, longProblems = DR.new({ name = "long", schemaVersion = 1, idPattern = long })
			assert(registry == nil, "over-long pattern rejected")
			expectOnly(longProblems, "bad-id-pattern", "idPattern")
		end,
	},
	{
		name = "definitionregistry: tables with metatables are rejected before access, never throw",
		run = function(subject)
			local DR = subject.DR
			local function boom(): any
				error("metamethod must not run")
			end
			local function proxy(): any
				return setmetatable({}, { __index = boom, __len = boom, __newindex = boom, __iter = boom })
			end
			local function hidden(): any
				return setmetatable({}, { __metatable = false, __index = boom, __len = boom })
			end
			local function loadExpect(envelope: any, field: string)
				local registry = newOk(DR, motionSpec())
				local called, ok, problems = pcall(registry.load, registry, envelope)
				assert(called, "load threw: " .. tostring(ok))
				assert(not ok, "must fail for " .. field)
				expectOnly(problems, "wrong-type", field)
				assert(
					string.find(problems[1].message, "metatable not allowed", 1, true),
					problems[1].message
				)
			end
			for _, make in ipairs({ proxy, hidden }) do
				loadExpect(make(), "definitions")
				loadExpect({ schemaVersion = 2, definitions = make() }, "definitions")
				loadExpect({ schemaVersion = 2, definitions = { make() } }, "definitions")
				local defs = profileDefs()
				defs[1].walk = make()
				loadExpect({ schemaVersion = 2, definitions = defs }, "walk")
				defs = profileDefs()
				defs[1].tags = make()
				loadExpect({ schemaVersion = 2, definitions = defs }, "tags")

				local called, result = pcall(DR.validateAll, make())
				assert(called and not result.ok, "validateAll proxy must fail without throwing")
				expectOnly(result.problems, "wrong-type", nil)

				local function newExpect(spec: any, label: string)
					local newCalled, registry, problems = pcall(DR.new, spec)
					assert(newCalled, label .. ": new threw " .. tostring(registry))
					assert(registry == nil and #problems >= 1, label .. " accepted")
					assert(problems[1].code == "bad-spec", label .. ": " .. codes(problems))
				end
				newExpect(make(), "spec")
				newExpect({ name = "x", schemaVersion = 1, fields = make() }, "spec.fields")
				newExpect({ name = "x", schemaVersion = 1, fields = { id = make() } }, "fields.id")
				newExpect({ name = "x", schemaVersion = 1, fields = { f = make() } }, "field spec")
				newExpect(
					{ name = "x", schemaVersion = 1, fields = { f = { type = "enum", values = make() } } },
					"values"
				)
				newExpect(
					{ name = "x", schemaVersion = 1, fields = { f = { type = "table", fields = make() } } },
					"nested fields"
				)
				newExpect(
					{ name = "x", schemaVersion = 1, fields = { f = { type = "list", element = make() } } },
					"element"
				)
			end
		end,
	},
	{
		name = "definitionregistry: messages never call __tostring on caller keys or values",
		run = function(subject)
			local DR = subject.DR
			local function evilKey(): any
				return setmetatable({}, {
					__tostring = function(): string
						error("__tostring must not run")
					end,
				})
			end
			local defs = profileDefs()
			defs[1][evilKey()] = 1
			local called, ok, problems = pcall(function()
				return newOk(DR, motionSpec()):load({ schemaVersion = 2, definitions = defs })
			end)
			assert(called, "load threw: " .. tostring(ok))
			assert(not ok, "table key must fail")
			expectOnly(problems, "unknown-field", "<table>")

			defs = profileDefs()
			defs[1].walk[evilKey()] = 1
			called, ok, problems = pcall(function()
				return newOk(DR, motionSpec()):load({ schemaVersion = 2, definitions = defs })
			end)
			assert(called and not ok, "nested table key must fail without throwing")
			expectOnly(problems, "unknown-field", "walk.<table>")

			local evilSpecs: { any } = {
				{ name = "x", schemaVersion = 1, [evilKey()] = true } :: any,
				{ name = "x", schemaVersion = 1, fields = { f = { type = evilKey() } } } :: any,
				{ name = "x", schemaVersion = 1, fields = { f = { type = "string", [evilKey()] = true } } } :: any,
			}
			for _, spec in ipairs(evilSpecs) do
				local newCalled, registry, specProblems = pcall(DR.new, spec)
				assert(newCalled, "new threw: " .. tostring(registry))
				assert(registry == nil and specProblems[1].code == "bad-spec", codes(specProblems))
				assert(
					string.find(specProblems[1].message .. (specProblems[1].field or ""), "<table>", 1, true)
				)
			end
		end,
	},
	{
		name = "definitionregistry: huge integers in messages never break the no-throw guarantee",
		run = function(subject)
			local DR = subject.DR
			local registry = newOk(DR, racesSpec())
			local called, ok, problems =
				pcall(registry.load, registry, { schemaVersion = 1e300, definitions = raceDefs() })
			assert(called, "load threw: " .. tostring(ok))
			assert(not ok, "huge version must mismatch")
			expectOnly(problems, "schema-version-mismatch", "schemaVersion")
			local slots = newOk(DR, {
				name = "slots",
				schemaVersion = 1,
				fields = {
					s = { type = "list", required = true, minItems = 1e300, element = { type = "string" } },
				},
			})
			called, ok, problems =
				pcall(slots.load, slots, { schemaVersion = 1, definitions = { { id = "a", s = { "x" } } } })
			assert(called, "load threw: " .. tostring(ok))
			assert(not ok, "short list must fail")
			expectOnly(problems, "list-too-short", "s")
		end,
	},
	{
		name = "definitionregistry: module is pure (no requires, Instances, services or vendored registry)",
		run = function(subject)
			local source: string = subject.source
			for _, needle in ipairs({
				"require(",
				"Instance.",
				"game:",
				"DataStore",
				"SurvivorCore",
				"task.",
				"wait(",
			}) do
				assert(
					not string.find(source, needle, 1, true),
					"DefinitionRegistry must not contain " .. needle
				)
			end
			assert(subject.DR.register == nil and subject.DR.freeze == nil, "no register/freeze API")
		end,
	},
}

return cases
