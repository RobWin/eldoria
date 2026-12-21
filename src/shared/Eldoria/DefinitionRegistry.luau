--!strict
-- Generic validated definition registry core (BB-042 target slice, ADR-0006, QR-023). Pure and standalone:
-- no requires, no Instances, no Roblox services, no persistence. Domains (items, motion profiles, creature
-- archetypes) declare a field spec and receive a registry by injection; nothing is wired in this slice.
--
-- Contract (see docs/DEFINITION-REGISTRY.md):
--   DefinitionRegistry.new(spec)          -> (Registry?, { Problem })   never throws
--   registry:load({ schemaVersion, definitions }) -> (boolean, { Problem })   atomic, at most once
--   registry:get(id) / has(id) / all()     read-only access to deep-frozen copies
--   DefinitionRegistry.validateAll(list)  -> { ok, problems }             cross-registry references
-- Bad content never throws: it is reported as problems with stable string codes.
export type Problem = {
	registry: string,
	id: string?,
	field: string?,
	code: string,
	message: string,
}

export type Validation = { ok: boolean, problems: { Problem } }

export type FieldSpec = { [string]: any }

export type Spec = {
	name: string,
	schemaVersion: number,
	idPattern: string?,
	fields: { [string]: FieldSpec }?,
}

export type Registry = {
	name: string,
	schemaVersion: number,
	load: (self: any, envelope: any) -> (boolean, { Problem }),
	get: (self: any, id: any) -> any,
	has: (self: any, id: any) -> boolean,
	all: (self: any) -> { any },
}

type Field = {
	type: string,
	required: boolean,
	min: number?,
	max: number?,
	values: { [string]: boolean }?,
	minItems: number?,
	maxItems: number?,
	element: Field?,
	fields: { [string]: Field }?,
	order: { string }?,
	idRef: string?,
}

type State = {
	name: string,
	schemaVersion: number,
	idPattern: string,
	fields: { [string]: Field },
	order: { string },
	idRef: string?,
	loaded: boolean,
	byId: { [string]: any },
	ids: { string },
}

local DefinitionRegistry = {}

DefinitionRegistry.MAX_ID_LENGTH = 64
DefinitionRegistry.MAX_DEPTH = 4
DefinitionRegistry.DEFAULT_ID_PATTERN = "^[A-Za-z][A-Za-z0-9_]*$"
-- Size cap for idPattern only. It is NOT a time bound: idPattern is trusted code authored by content owners,
-- never player input, and a backtracking-heavy pattern can still be slow.
DefinitionRegistry.MAX_ID_PATTERN_LENGTH = 64

-- Short fixed probes run through a custom idPattern in `new` to catch malformed patterns early. They are kept
-- short (<= 8 chars) so a legitimate pattern cannot stall `new`. The probes are a best-effort early check only;
-- the guarantee that `load` never throws is the pcall at the id match site.
local ID_PATTERN_PROBES: { string } =
	table.freeze({ "", "a", "A", "Ab", "A1_", "_", "0", "Z9_z", "ab_CD_12" })

local TYPES: { [string]: boolean } = {
	string = true,
	number = true,
	integer = true,
	boolean = true,
	enum = true,
	table = true,
	list = true,
	ref = true,
}
local SPEC_KEYS: { [string]: boolean } = {
	type = true,
	required = true,
	min = true,
	max = true,
	values = true,
	minItems = true,
	maxItems = true,
	element = true,
	fields = true,
	idRef = true,
	doc = true,
	phase = true,
}
local TOP_KEYS: { [string]: boolean } = { name = true, schemaVersion = true, idPattern = true, fields = true }
local ID_SPEC_KEYS: { [string]: boolean } = { type = true, idRef = true, doc = true, phase = true }

-- Private state per registry object; weak keys so dropped registries are collected.
local states: { [any]: State } = setmetatable({}, { __mode = "k" }) :: any

-- A table without any metatable. A truthiness test on getmetatable is bypassed by `__metatable = false`, and
-- strings have a metatable, so both the type and `== nil` are checked. Callers check this BEFORE the first field
-- access or `#`, so caller-supplied __index/__len/__iter metamethods never run.
local function isPlainTable(value: any): boolean
	return type(value) == "table" and getmetatable(value) == nil
end

-- Message text for a caller-controlled key or value without invoking __tostring (which may error).
local function keyText(key: any): string
	if type(key) == "string" then
		return key
	elseif type(key) == "number" then
		return tostring(key)
	end
	return "<" .. type(key) .. ">"
end

local METATABLE_MESSAGE = "metatable not allowed"

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isInteger(value: any): boolean
	return isFinite(value) and math.floor(value) == value
end

local function isNonEmptyString(value: any): boolean
	return type(value) == "string" and #(value :: string) > 0
end

-- True for a table whose keys are exactly 1..n (an empty table counts as an empty array).
local function isArray(value: any): boolean
	if not isPlainTable(value) then
		return false
	end
	local count = 0
	for key in pairs(value) do
		if type(key) ~= "number" or not isInteger(key) or key < 1 then
			return false
		end
		count += 1
	end
	return count == #value
end

local function sortedKeys(map: { [string]: any }): { string }
	local keys = {}
	for key in pairs(map) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function join(path: string, key: string): string
	if path == "" then
		return key
	end
	return path .. "." .. key
end

local function problem(registry: string, id: string?, field: string?, code: string, message: string): Problem
	return { registry = registry, id = id, field = field, code = code, message = message }
end

-- Validates a pattern without throwing; anchors are required so a pattern never matches a substring. The final
-- `$` is an anchor only when it is preceded by an even number of `%` ("^a%%$" anchors, "^a%$" is a literal $).
local function checkPattern(pattern: any): string?
	if type(pattern) ~= "string" then
		return "idPattern must be a string"
	end
	if #pattern > DefinitionRegistry.MAX_ID_PATTERN_LENGTH then
		return "idPattern is longer than " .. DefinitionRegistry.MAX_ID_PATTERN_LENGTH .. " characters"
	end
	if string.sub(pattern, 1, 1) ~= "^" or string.sub(pattern, -1) ~= "$" or #pattern < 2 then
		return "idPattern must be anchored with ^ and $"
	end
	local percents = 0
	local index = #pattern - 1
	while index >= 2 and string.sub(pattern, index, index) == "%" do
		percents += 1
		index -= 1
	end
	if percents % 2 == 1 then
		return "idPattern must be anchored with ^ and $ (the final $ is escaped)"
	end
	for _, probe in ipairs(ID_PATTERN_PROBES) do
		local ok, err = pcall(string.match, probe, pattern)
		if not ok then
			return "idPattern is not a valid Luau pattern: "
				.. (if type(err) == "string" then err else "error")
		end
	end
	return nil
end

-- Compiles one field spec into an internal Field; reports bad-spec problems and returns nil on failure.
local function compileField(raw: any, path: string, depth: number, report: (string, string) -> ()): Field?
	if depth > DefinitionRegistry.MAX_DEPTH then
		report(path, "nesting deeper than " .. DefinitionRegistry.MAX_DEPTH)
		return nil
	end
	if type(raw) ~= "table" then
		report(path, "field spec must be a table")
		return nil
	end
	if not isPlainTable(raw) then
		report(path, "field spec: " .. METATABLE_MESSAGE)
		return nil
	end
	local ok = true
	for key in pairs(raw) do
		if type(key) ~= "string" or not SPEC_KEYS[key] then
			report(path, "unknown spec key " .. keyText(key))
			ok = false
		end
	end
	local kind = raw.type
	if type(kind) ~= "string" or not TYPES[kind] then
		report(path, "unknown type " .. keyText(kind))
		return nil
	end
	if raw.required ~= nil and type(raw.required) ~= "boolean" then
		report(path, "required must be a boolean")
		ok = false
	end
	local numeric = kind == "number" or kind == "integer"
	for _, key in ipairs({ "min", "max" }) do
		if raw[key] ~= nil and (not numeric or not isFinite(raw[key])) then
			report(path, key .. " is only allowed as a finite number on number/integer fields")
			ok = false
		end
	end
	if ok and raw.min ~= nil and raw.max ~= nil and raw.min > raw.max then
		report(path, "min is greater than max")
		ok = false
	end
	for _, key in ipairs({ "minItems", "maxItems" }) do
		local value = raw[key]
		if value ~= nil and (kind ~= "list" or not isInteger(value) or value < 0) then
			report(path, key .. " is only allowed as a non-negative integer on list fields")
			ok = false
		end
	end
	if ok and raw.minItems ~= nil and raw.maxItems ~= nil and raw.minItems > raw.maxItems then
		report(path, "minItems is greater than maxItems")
		ok = false
	end

	local field: Field = {
		type = kind,
		required = raw.required == true,
		min = raw.min,
		max = raw.max,
		minItems = raw.minItems,
		maxItems = raw.maxItems,
	}

	if kind == "enum" then
		local values = raw.values
		if type(values) == "table" and not isPlainTable(values) then
			report(path, "values: " .. METATABLE_MESSAGE)
			ok = false
		elseif not isArray(values) or #values == 0 then
			report(path, "enum requires a non-empty values array")
			ok = false
		else
			local set: { [string]: boolean } = {}
			for _, value in ipairs(values) do
				if not isNonEmptyString(value) or set[value] then
					report(path, "enum values must be unique non-empty strings")
					ok = false
				else
					set[value] = true
				end
			end
			field.values = set
		end
	elseif raw.values ~= nil then
		report(path, "values is only allowed on enum fields")
		ok = false
	end

	if kind == "ref" then
		if not isNonEmptyString(raw.idRef) then
			report(path, "ref requires idRef = <registry name>")
			ok = false
		end
		field.idRef = raw.idRef
	elseif raw.idRef ~= nil then
		report(path, "idRef is only allowed on ref fields")
		ok = false
	end

	if kind == "list" then
		if raw.element == nil then
			report(path, "list requires element")
			ok = false
		else
			local element = compileField(raw.element, path .. "[]", depth + 1, report)
			if element == nil then
				ok = false
			end
			field.element = element
		end
	elseif raw.element ~= nil then
		report(path, "element is only allowed on list fields")
		ok = false
	end

	if kind == "table" then
		if type(raw.fields) ~= "table" then
			report(path, "table requires fields")
			ok = false
		elseif not isPlainTable(raw.fields) then
			report(path, "fields: " .. METATABLE_MESSAGE)
			ok = false
		else
			local nested: { [string]: Field } = {}
			for name, child in pairs(raw.fields) do
				if not isNonEmptyString(name) then
					report(path, "field names must be non-empty strings")
					ok = false
				else
					local compiled = compileField(child, join(path, name), depth + 1, report)
					if compiled == nil then
						ok = false
					else
						nested[name] = compiled
					end
				end
			end
			field.fields = nested
			field.order = sortedKeys(nested)
		end
	elseif raw.fields ~= nil then
		report(path, "fields is only allowed on table fields")
		ok = false
	end

	if not ok then
		return nil
	end
	return field
end

-- Validates one value against its field and returns a deep-frozen copy built from the spec (never from the
-- raw input), so undeclared keys cannot leak. Returns nil when a problem was reported.
local function checkValue(
	field: Field,
	value: any,
	path: string,
	report: (string, string, string) -> ()
): (boolean, any)
	local kind = field.type
	if kind == "string" then
		if type(value) ~= "string" then
			report(path, "wrong-type", "expected string")
			return false, nil
		end
		return true, value
	elseif kind == "boolean" then
		if type(value) ~= "boolean" then
			report(path, "wrong-type", "expected boolean")
			return false, nil
		end
		return true, value
	elseif kind == "number" or kind == "integer" then
		if type(value) ~= "number" then
			report(path, "wrong-type", "expected " .. kind)
			return false, nil
		end
		if not isFinite(value) then
			report(path, "non-finite", "NaN or infinite number")
			return false, nil
		end
		if kind == "integer" and math.floor(value) ~= value then
			report(path, "wrong-type", "expected integer")
			return false, nil
		end
		if (field.min ~= nil and value < field.min) or (field.max ~= nil and value > field.max) then
			report(
				path,
				"out-of-range",
				string.format(
					"%s outside [%s, %s]",
					keyText(value),
					if field.min ~= nil then keyText(field.min) else "-inf",
					if field.max ~= nil then keyText(field.max) else "inf"
				)
			)
			return false, nil
		end
		return true, value
	elseif kind == "enum" then
		if type(value) ~= "string" then
			report(path, "wrong-type", "expected enum string")
			return false, nil
		end
		if not (field.values :: { [string]: boolean })[value] then
			report(path, "unknown-enum-value", "value " .. value .. " is not allowed")
			return false, nil
		end
		return true, value
	elseif kind == "ref" then
		if type(value) ~= "string" then
			report(path, "wrong-type", "expected reference id string")
			return false, nil
		end
		if #value == 0 or #value > DefinitionRegistry.MAX_ID_LENGTH then
			report(
				path,
				"bad-id",
				"reference id must be 1.." .. DefinitionRegistry.MAX_ID_LENGTH .. " characters"
			)
			return false, nil
		end
		return true, value
	elseif kind == "list" then
		if type(value) == "table" and not isPlainTable(value) then
			report(path, "wrong-type", METATABLE_MESSAGE)
			return false, nil
		end
		if not isArray(value) then
			report(path, "wrong-type", "expected list")
			return false, nil
		end
		local count = #value
		if field.minItems ~= nil and count < field.minItems then
			report(path, "list-too-short", keyText(count) .. " items, minimum " .. keyText(field.minItems))
			return false, nil
		end
		if field.maxItems ~= nil and count > field.maxItems then
			report(path, "list-too-long", keyText(count) .. " items, maximum " .. keyText(field.maxItems))
			return false, nil
		end
		local copy = {}
		local ok = true
		for index = 1, count do
			local itemOk, item =
				checkValue(field.element :: Field, value[index], string.format("%s[%d]", path, index), report)
			ok = ok and itemOk
			copy[index] = item
		end
		if not ok then
			return false, nil
		end
		return true, table.freeze(copy)
	else -- table
		if type(value) ~= "table" then
			report(path, "wrong-type", "expected table")
			return false, nil
		end
		if not isPlainTable(value) then
			report(path, "wrong-type", METATABLE_MESSAGE)
			return false, nil
		end
		local fields = field.fields :: { [string]: Field }
		local ok = true
		for key in pairs(value) do
			if type(key) ~= "string" or fields[key] == nil then
				report(join(path, keyText(key)), "unknown-field", "field is not declared")
				ok = false
			end
		end
		local copy = {}
		for _, name in ipairs(field.order :: { string }) do
			local child = fields[name]
			local childValue = value[name]
			if childValue == nil then
				if child.required then
					report(join(path, name), "missing-required", "required field is missing")
					ok = false
				end
			else
				local childOk, childCopy = checkValue(child, childValue, join(path, name), report)
				ok = ok and childOk
				copy[name] = childCopy
			end
		end
		if not ok then
			return false, nil
		end
		return true, table.freeze(copy)
	end
end

-- Walks a stored (validated) value and calls visit(path, registryName, id) for every ref at any depth.
local function walkRefs(field: Field, value: any, path: string, visit: (string, string, string) -> ())
	if value == nil then
		return
	end
	if field.type == "ref" then
		visit(path, field.idRef :: string, value)
	elseif field.type == "list" then
		for index, item in ipairs(value) do
			walkRefs(field.element :: Field, item, string.format("%s[%d]", path, index), visit)
		end
	elseif field.type == "table" then
		local fields = field.fields :: { [string]: Field }
		for _, name in ipairs(field.order :: { string }) do
			walkRefs(fields[name], value[name], join(path, name), visit)
		end
	end
end

local function load(self: any, envelope: any): (boolean, { Problem })
	local state = states[self]
	if state == nil then
		return false, { problem("?", nil, nil, "unknown-registry", "load called on a non-registry object") }
	end
	local name = state.name
	local problems: { Problem } = {}
	if state.loaded then
		table.insert(problems, problem(name, nil, nil, "already-loaded", "registry was already loaded"))
		return false, problems
	end
	if type(envelope) ~= "table" then
		table.insert(
			problems,
			problem(name, nil, "definitions", "wrong-type", "load envelope must be a table")
		)
		return false, problems
	end
	if not isPlainTable(envelope) then
		table.insert(
			problems,
			problem(name, nil, "definitions", "wrong-type", "load envelope: " .. METATABLE_MESSAGE)
		)
		return false, problems
	end
	local version = envelope.schemaVersion
	if not isInteger(version) then
		table.insert(
			problems,
			problem(name, nil, "schemaVersion", "wrong-type", "schemaVersion must be an integer")
		)
	elseif version ~= state.schemaVersion then
		table.insert(
			problems,
			problem(
				name,
				nil,
				"schemaVersion",
				"schema-version-mismatch",
				"content version "
					.. keyText(version)
					.. ", registry declares "
					.. keyText(state.schemaVersion)
			)
		)
	end
	local definitions = envelope.definitions
	if type(definitions) == "table" and not isPlainTable(definitions) then
		table.insert(
			problems,
			problem(name, nil, "definitions", "wrong-type", "definitions: " .. METATABLE_MESSAGE)
		)
		return false, problems
	end
	if not isArray(definitions) then
		table.insert(
			problems,
			problem(name, nil, "definitions", "wrong-type", "definitions must be an array")
		)
		return false, problems
	end

	local byId: { [string]: any } = {}
	local ids: { string } = {}
	for index, raw in ipairs(definitions) do
		if type(raw) ~= "table" then
			table.insert(
				problems,
				problem(
					name,
					nil,
					"definitions",
					"wrong-type",
					string.format("entry %d is not a table", index)
				)
			)
			continue
		end
		if not isPlainTable(raw) then
			table.insert(
				problems,
				problem(
					name,
					nil,
					"definitions",
					"wrong-type",
					string.format("entry %d: %s", index, METATABLE_MESSAGE)
				)
			)
			continue
		end
		local id = raw.id
		local idText: string? = if type(id) == "string" then id else nil
		local function report(path: string, code: string, message: string)
			table.insert(problems, problem(name, idText, path, code, message))
		end
		local entryOk = true
		if id == nil then
			report("id", "missing-required", string.format("entry %d has no id", index))
			entryOk = false
		elseif type(id) ~= "string" then
			report("id", "bad-id", string.format("entry %d id is not a string", index))
			entryOk = false
		elseif #id == 0 or #id > DefinitionRegistry.MAX_ID_LENGTH then
			report("id", "bad-id", "id must be 1.." .. DefinitionRegistry.MAX_ID_LENGTH .. " characters")
			entryOk = false
		else
			-- Authoritative guard: a malformed pattern that slipped past the probes in `new` is reported, not thrown.
			local matched, result = pcall(string.match, id, state.idPattern)
			if not matched then
				report(
					"id",
					"bad-id",
					"idPattern "
						.. state.idPattern
						.. " failed: "
						.. (if type(result) == "string" then result else "error")
				)
				entryOk = false
			elseif result == nil then
				report("id", "bad-id", "id does not match " .. state.idPattern)
				entryOk = false
			elseif byId[id] ~= nil then
				report("id", "duplicate-id", "id is defined more than once")
				entryOk = false
			end
		end
		for key in pairs(raw) do
			if key ~= "id" and (type(key) ~= "string" or state.fields[key] == nil) then
				report(keyText(key), "unknown-field", "field is not declared")
				entryOk = false
			end
		end
		local copy: { [string]: any } = { id = id }
		for _, fieldName in ipairs(state.order) do
			local field = state.fields[fieldName]
			local value = raw[fieldName]
			if value == nil then
				if field.required then
					report(fieldName, "missing-required", "required field is missing")
					entryOk = false
				end
			else
				local valueOk, valueCopy = checkValue(field, value, fieldName, report)
				entryOk = entryOk and valueOk
				copy[fieldName] = valueCopy
			end
		end
		if entryOk then
			byId[id] = table.freeze(copy)
			table.insert(ids, id)
		elseif idText ~= nil and byId[idText] == nil then
			-- Reserve the id so a later duplicate is still reported even when the first entry failed.
			byId[idText] = false
		end
	end

	if #problems > 0 then
		return false, problems
	end
	table.sort(ids)
	state.byId = byId
	state.ids = ids
	state.loaded = true
	return true, problems
end

local function get(self: any, id: any): any
	local state = states[self]
	if state == nil or not state.loaded or type(id) ~= "string" then
		return nil
	end
	return state.byId[id]
end

local function has(self: any, id: any): boolean
	return get(self, id) ~= nil
end

local function all(self: any): { any }
	local state = states[self]
	local result = {}
	if state ~= nil and state.loaded then
		for _, id in ipairs(state.ids) do
			table.insert(result, state.byId[id])
		end
	end
	return result
end

function DefinitionRegistry.new(spec: any): (Registry?, { Problem })
	local problems: { Problem } = {}
	if type(spec) ~= "table" then
		table.insert(problems, problem("?", nil, nil, "bad-spec", "spec must be a table"))
		return nil, problems
	end
	if not isPlainTable(spec) then
		table.insert(problems, problem("?", nil, nil, "bad-spec", "spec: " .. METATABLE_MESSAGE))
		return nil, problems
	end
	local name: string = if isNonEmptyString(spec.name) then spec.name else "?"
	local function report(path: string, message: string)
		table.insert(problems, problem(name, nil, path, "bad-spec", message))
	end
	for key in pairs(spec) do
		if type(key) ~= "string" or not TOP_KEYS[key] then
			report(keyText(key), "unknown spec key")
		end
	end
	if name == "?" then
		report("name", "name must be a non-empty string")
	end
	if not isInteger(spec.schemaVersion) or spec.schemaVersion < 0 then
		report("schemaVersion", "schemaVersion must be a non-negative integer")
	end
	local idPattern = DefinitionRegistry.DEFAULT_ID_PATTERN
	if spec.idPattern ~= nil then
		local reason = checkPattern(spec.idPattern)
		if reason ~= nil then
			table.insert(problems, problem(name, nil, "idPattern", "bad-id-pattern", reason))
		else
			idPattern = spec.idPattern
		end
	end

	local fields: { [string]: Field } = {}
	local idRef: string? = nil
	local rawFields = spec.fields
	if rawFields ~= nil and type(rawFields) ~= "table" then
		report("fields", "fields must be a table")
	elseif rawFields ~= nil and not isPlainTable(rawFields) then
		report("fields", "fields: " .. METATABLE_MESSAGE)
	elseif rawFields ~= nil then
		for fieldName, raw in pairs(rawFields) do
			if not isNonEmptyString(fieldName) then
				report("fields", "field names must be non-empty strings")
			elseif fieldName == "id" then
				-- The id may only be re-declared as a reference into another registry.
				local valid = isPlainTable(raw) and raw.type == "ref" and isNonEmptyString(raw.idRef)
				if valid then
					for key in pairs(raw) do
						if type(key) ~= "string" or not ID_SPEC_KEYS[key] then
							valid = false
						end
					end
				end
				if valid then
					idRef = raw.idRef
				else
					report("id", 'fields.id may only be { type = "ref", idRef = <registry> }')
				end
			else
				local compiled = compileField(raw, fieldName, 1, report)
				if compiled ~= nil then
					fields[fieldName] = compiled
				end
			end
		end
	end

	if #problems > 0 then
		return nil, problems
	end
	local registry = table.freeze({
		name = name,
		schemaVersion = spec.schemaVersion,
		load = load,
		get = get,
		has = has,
		all = all,
	})
	states[registry] = {
		name = name,
		schemaVersion = spec.schemaVersion,
		idPattern = idPattern,
		fields = fields,
		order = sortedKeys(fields),
		idRef = idRef,
		loaded = false,
		byId = {},
		ids = {},
	}
	return registry :: any, problems
end

-- Cross-registry check over a set of loaded registries: every ref (including an id declared as ref) must name
-- a registry in the set and an id that registry holds. Work is linear in the loaded content.
function DefinitionRegistry.validateAll(registries: any): Validation
	local problems: { Problem } = {}
	if type(registries) == "table" and not isPlainTable(registries) then
		table.insert(
			problems,
			problem("?", nil, nil, "wrong-type", "validateAll input: " .. METATABLE_MESSAGE)
		)
		return { ok = false, problems = problems }
	end
	if not isArray(registries) then
		table.insert(
			problems,
			problem("?", nil, nil, "wrong-type", "validateAll expects an array of registries")
		)
		return { ok = false, problems = problems }
	end
	local byName: { [string]: State } = {}
	local checked: { State } = {}
	for index, registry in ipairs(registries) do
		local state = states[registry]
		if state == nil then
			table.insert(
				problems,
				problem("?", nil, nil, "unknown-registry", string.format("entry %d is not a registry", index))
			)
		elseif byName[state.name] ~= nil then
			table.insert(
				problems,
				problem(state.name, nil, nil, "duplicate-registry", "registry name given twice")
			)
		else
			byName[state.name] = state
			if not state.loaded then
				table.insert(
					problems,
					problem(state.name, nil, nil, "registry-not-loaded", "registry was not loaded")
				)
			else
				table.insert(checked, state)
			end
		end
	end
	for _, state in ipairs(checked) do
		for _, id in ipairs(state.ids) do
			local definition = state.byId[id]
			local function visit(path: string, target: string, refId: string)
				local targetState = byName[target]
				if targetState == nil then
					table.insert(
						problems,
						problem(
							state.name,
							id,
							path,
							"unknown-registry",
							"references registry " .. target .. " not in the set"
						)
					)
				elseif targetState.loaded and not targetState.byId[refId] then
					table.insert(
						problems,
						problem(state.name, id, path, "missing-reference", target .. " has no id " .. refId)
					)
				end
			end
			if state.idRef ~= nil then
				visit("id", state.idRef :: string, id)
			end
			for _, fieldName in ipairs(state.order) do
				walkRefs(state.fields[fieldName], definition[fieldName], fieldName, visit)
			end
		end
	end
	return { ok = #problems == 0, problems = problems }
end

return table.freeze(DefinitionRegistry)
