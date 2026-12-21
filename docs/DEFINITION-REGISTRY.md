# Definition registry core

Status: first slice of the BB-042 target (validated content and asset definition registry). The core module and its
tests exist; **nothing is wired**. No domain registry (items, motion profiles, creature archetypes) uses it yet.

- Module: `src/shared/Eldoria/DefinitionRegistry.luau` (pure Luau, no requires, no Instances, no Roblox services, no
  persistence, no scheduling).
- Tests: `tests/shared/DefinitionRegistryCases.luau`, registered in `tests/run.luau` (Lune, `lune run tests/run.luau`).

## Mapping

| Item | Link |
| --- | --- |
| Building block | BB-042 validated content and asset definition registry (target; parent BB-004) |
| Decision | ADR-0006 / DR-004 separate data-driven content from runtime identity; ADR-0004 (no import side effects, injection) |
| Quality | QR-023 extend content without duplicating gameplay rules; QR-008 safely change balancing configuration |
| Requirements | FR-005, FR-015, FR-020, FR-038 (drivers of BB-042; served only once domain registries use the core) |
| Reuse | ADR-0017 (adopted SurvivorCore), docs/REUSE-STRATEGY.md |

## Reuse decision (OPEN OWNER DECISION, confirm before merge)

Standalone core, **not** a wrapper around the adopted `src/shared/SurvivorCore/foundation/Registry.luau`:

- `tests/shared/SurvivorCoreGuardCases.luau` forbids any src file other than the SurvivorCore port from reaching the
  vendored module tree; a shared Eldoria module cannot require it.
- The vendored Registry asserts (throws) on bad content instead of collecting problems, mutates registered definitions
  in place (`applyOverrides`), loads from Instances, and has no field specs, schema version, freezing or cross-registry
  reference check.

The vendored Registry stays the runtime index used by the adopted systems. A later slice may feed it one-way from
validated definitions through the port. This core therefore does not become a second runtime owner of items or mobs;
it is the validation and immutable-definition layer in front of them. Whether this split is accepted, or whether the
vendored Registry should be rewritten instead (ADR-0017 allows that), is an owner decision recorded as open here; see
also the draft `docs/CONTENT-AND-MOTION-FRAMEWORK.md` (content-framework branch, section 3 open question).

## API

Return shapes differ by design: `new` and `load` return tuples `(value, problems)`; `validateAll` returns a table
`{ ok, problems }` like `ProductCatalog.validate`. Nothing throws for bad specs or bad content: input tables are checked
for metatables before their first field access or `#`, and messages never call `tostring` on caller keys or values
(non-string, non-number keys appear as `<table>`, `<boolean>` and so on), so caller metamethods (`__index`, `__len`,
`__iter`, `__tostring`) never run.

### idPattern is trusted code

`idPattern` is authored by content owners in code, never taken from player input. It must be a string of at most
`MAX_ID_PATTERN_LENGTH` (64) characters, start with `^` and end with an unescaped `$`: the final `$` counts as an anchor
only when the run of `%` directly before it is even (`"^a%%$"` is accepted and matches the id `a%`; `"^a%$"` and
`"^a%%%$"` are rejected). `new` then runs the pattern in `pcall` against a short fixed probe list (at most 8 characters
each) and rejects it with `bad-id-pattern` if any probe raises a pattern error. The probes are an early check only: a
pattern can be malformed in a branch no probe reaches (for example `"^Q%b$"`, which errors only on an id starting with
`Q`). The guarantee is the `pcall` around every id match in `load`: such an error becomes `bad-id` for that entry, and
nothing is activated.

The length cap is **not** a time bound. `pcall` does not limit time either; a backtracking-heavy pattern (many `-` or
`*` items) can be slow on a long id. Ids are checked for 1..64 characters before the match, and reviewers of content
code must keep `idPattern` simple, as they would any other trusted code.

```luau
local registry, problems = DefinitionRegistry.new({
	name = "motionProfiles",          -- registry name, used by idRef in other registries
	schemaVersion = 2,                -- declared version, readable as registry.schemaVersion
	idPattern = "^[A-Za-z][A-Za-z0-9_]*$", -- optional default; trusted code, anchored with ^ and $, <= 64 chars
	fields = { ... },                 -- field specs, see below
})
local ok, problems = registry:load({ schemaVersion = 2, definitions = { { id = "Human", ... }, ... } })
registry:get(id)   -- frozen definition or nil
registry:has(id)   -- boolean
registry:all()     -- FRESH array (new per call) of the frozen definitions, sorted by id
registry.name, registry.schemaVersion
local result = DefinitionRegistry.validateAll({ racesRegistry, registry }) -- { ok, problems }
```

A problem is `{ registry, id?, field?, code, message }`. `field` is a path such as `walk.cadenceMult` or `tags[2]`.

### load

- Atomic and at most once: everything is validated first; on any problem nothing is activated and the registry stays
  empty (a corrected retry is allowed). After a successful load a second `load` returns `already-loaded`.
- `definitions` is an array of tables, each with `id`. `schemaVersion` exists only in the envelope (never as a
  definition field) and must equal the declared version.
- Stored definitions are deep-frozen copies built by walking the spec, not the input: caller tables are never frozen
  or retained, so an already frozen input loads fine. Writing to a returned definition (at any depth) throws
  `attempt to modify a readonly table`. The registry object itself is frozen too.
- **Loaded does not mean reference-valid.** `load` accepts dangling references; only a passing `validateAll` over the
  full set of registries proves that every reference resolves.

### Field spec language

Allowed keys: `type`, `required`, `min`, `max`, `values`, `minItems`, `maxItems`, `element`, `fields`, `idRef`, and the
documentation-only markers `doc` and `phase` (ignored by validation). Any other key (including `ref`, `default`) fails
`new` with `bad-spec`.

| type | rules |
| --- | --- |
| `string`, `boolean` | type check only |
| `number`, `integer` | finite (NaN/inf rejected), integer has no fraction, optional `min`/`max` |
| `enum` | requires non-empty `values` (unique strings); values are per registry |
| `table` | requires `fields` (nested specs); undeclared keys are `unknown-field` |
| `list` | requires `element` (a nested spec); optional `minItems`/`maxItems` |
| `ref` | requires `idRef = "<registry name>"`; value is an id string (1..64 chars) checked by `validateAll` |

Spec rules: `min`/`max` only on number/integer, `minItems`/`maxItems` only on list, `values` only on enum, `idRef` only
on ref, maximum nesting depth 4. Ids are at most 64 characters and must match `idPattern`. `fields.id` is optional and
may only be `{ type = "ref", idRef = "<registry>" }` (plus `doc`/`phase`): the id is then checked against `idPattern`
and must also exist in the referenced registry (for example one motion profile per race id).

### Problem codes

| code | raised by |
| --- | --- |
| `bad-spec`, `bad-id-pattern` | `new` |
| `duplicate-id`, `bad-id`, `missing-required`, `unknown-field`, `wrong-type`, `out-of-range`, `non-finite`, `unknown-enum-value`, `list-too-long`, `list-too-short`, `schema-version-mismatch`, `already-loaded` | `load` |
| `missing-reference`, `duplicate-registry`, `registry-not-loaded`, `unknown-registry` | `validateAll` |

Malformed load input: missing id is `missing-required`; a non-string id, an empty id (even if a custom pattern would
accept it), an id over 64 characters, an id not matching `idPattern`, or a pattern error raised while matching is
`bad-id`; envelope not a table, `definitions` not an array or an entry not a table is `wrong-type` on field
`definitions`; a missing or non-integer `schemaVersion` is `wrong-type` on field `schemaVersion`. Any table that has a
metatable (envelope, `definitions`, an entry, a nested table or list value, the `validateAll` argument) is `wrong-type`
with message `metatable not allowed`; in `new` the same applies to the spec, `fields`, a field spec, `values` and
nested `fields` as `bad-spec`. `getmetatable(t) == nil` is the test, so `__metatable = false` is rejected too. `validateAll` reports `unknown-registry` both for an entry that is not a
registry and for an `idRef` naming a registry outside the given set; a non-array argument is `wrong-type`.

## How a domain adds a registry

1. Write a field spec and a stable registry name (for example `motionProfiles`). Keep gameplay algorithms out of it.
2. At the composition root, create the registry with `DefinitionRegistry.new`, `load` the content envelope, then run
   `validateAll` over all registries it references. Treat any problem as "do not activate this content".
3. Inject the registry into consumers; do not require it from gameplay modules as a global.
4. Add fixtures in the domain's tests: one valid set, the failing cases that matter for the domain, and a data-only
   addition of a new id.

A new id is a data-only change: the test "a new id is a data-only addition" adds `Goblin` to both fixture registries
with no code change.

## Not done in this slice

- No ItemRegistry, no RaceMotion/MotionProfile registry (the MotionProfile spec exists only as a test fixture), no
  creature archetypes, no content files.
- Not wired into any server or client script, the SurvivorCore port or the vendored Registry; ItemData,
  InventorySchema and RaceData are unchanged.
- No server-only vs replicated split of definitions, no version migration or rollback (ADR-0006 asks for both later).
- Verified only by Lune unit tests and static checks; no Studio run (the module is not used at runtime).
