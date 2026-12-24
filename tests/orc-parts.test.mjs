import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {MATERIAL_SLOTS, PART_ORDER, meshFor, orcPreset} from '../tools/kit-parts.mjs';
import {buildOrcParts, load, renderOrcParts, unbuiltStyles} from '../tools/orc-parts.mjs';
import {validateSidecar} from '../tools/model-catalog.mjs';

const data = load();
const {spec, manifest} = data;
const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const file = JSON.parse(text(manifest.partsFile));
const parts = Object.fromEntries(file.parts.map(p => [p.id, p]));
const PART_FIELDS = ['id', 'race', 'sex', 'bodyFamily', 'slot', 'cultures', 'tags', 'requires', 'excludes', 'status', 'tiers', 'meshes'];
const MESH_FIELDS = ['mesh', 'r15Part', 'bodyType', 'bodyStyle', 'triangles'];

test('parts file is current and referenced by the sidecar', () => {
  assert.equal(text(manifest.partsFile), renderOrcParts(data), 'run node tools/orc-parts.mjs');
  const sidecar = JSON.parse(text('assets/catalog/models/characters-orc-variants-v1.json'));
  assert.equal(sidecar.parts, manifest.partsFile);
  assert.deepEqual(validateSidecar(sidecar, 'characters-orc-variants-v1.json'), []);
  assert.equal(file.maxTriangles, 30000);
  assert.equal(file.race, 'orc');
});

test('every part has the shared fields; ids and meshes are unique', () => {
  const ids = file.parts.map(p => p.id);
  assert.equal(new Set(ids).size, ids.length);
  const meshes = file.parts.flatMap(p => p.meshes.map(m => m.mesh));
  assert.equal(new Set(meshes).size, meshes.length);
  assert.equal(meshes.length, spec.modules.length);
  for (const p of file.parts) {
    for (const f of PART_FIELDS) assert.ok(p[f] !== undefined, `${p.id}: ${f}`);
    assert.ok(['male', 'female', 'any'].includes(p.sex), p.id);
    assert.ok(p.bodyFamily.length && p.bodyFamily.every(f => Object.hasOwn(spec.bodyTypes, f)), p.id);
    assert.ok(p.cultures.every(c => ['common', 'orc-warband'].includes(c)), p.id);
    assert.equal(p.status, 'built');
    for (const m of p.meshes) {
      for (const f of MESH_FIELDS) assert.ok(m[f] !== undefined, `${m.mesh}: ${f}`);
      assert.ok(Number.isFinite(m.triangles) && m.triangles > 0, m.mesh);
    }
  }
});

test('requires, excludes, material slots, tiers and item links resolve', () => {
  const vocabulary = new Set(file.parts.map(p => p.slot));
  const items = text('src/shared/Eldoria/ItemData.luau');
  for (const p of file.parts) {
    for (const id of p.requires) assert.ok(parts[id], `${p.id} requires unknown ${id}`);
    for (const e of p.excludes) {
      assert.match(e, /^slot:\w+$/, p.id);
      assert.ok(vocabulary.has(e.slice(5)), `${p.id}: ${e}`);
      assert.notEqual(e.slice(5), p.slot, p.id);
    }
    const slots = uniqueSlots(p);
    assert.ok(slots.every(s => MATERIAL_SLOTS.includes(s)), p.id);
    assert.deepEqual(p.materialSlots ?? [], slots, p.id);
    assert.deepEqual(p.tiers, slots.length ? Object.keys(manifest.rarities) : [], p.id);
    if (p.itemId) assert.match(items, new RegExp(`^\\t${p.itemId} = \\{`, 'm'), p.itemId);
  }
  assert.deepEqual(file.parts.filter(p => p.itemId).map(p => p.id).sort(), Object.keys(manifest.itemIds).sort());
  // Tusks, hair, beards, face marks and body parts are not tiered.
  for (const p of file.parts.filter(p => manifest.noTierSlots.includes(p.slot))) assert.deepEqual(p.tiers, [], p.id);
  assert.ok(file.parts.some(p => p.slot === 'headgear' && p.tiers.length));
  assert.throws(() => buildOrcParts({...data, manifest: {...manifest, materialSlots: {}}}), /unmapped material/);
  assert.throws(() => buildOrcParts({...data, manifest: {...manifest, slotOf: {}}}), /unmapped spec slot/);
});

function uniqueSlots(p) {
  return [...new Set(p.meshes.flatMap(m => m.materialSlots ?? []))];
}

test('styles without modules are not listed', () => {
  assert.deepEqual(unbuiltStyles(spec).sort(), ['hair_crop', 'hair_wild', 'scar_claw']);
  const styles = new Set(file.parts.map(p => p.id.split('.').slice(1).join('.')));
  for (const style of unbuiltStyles(spec)) assert.ok(!styles.has(style), style);
});

test('each of the 18 recipes resolves to modules that are all in the parts file', () => {
  assert.equal(spec.recipes.length, 18);
  const byMesh = new Map(file.parts.flatMap(p => p.meshes.map(m => [m.mesh, {part: p, ...m}])));
  for (const recipe of spec.recipes) {
    const found = recipe.moduleIds.map(id => byMesh.get(id));
    assert.ok(found.every(Boolean), `${recipe.id}: module missing from the parts file`);
    assert.equal(found.reduce((sum, m) => sum + m.triangles, 0), recipe.triangles, recipe.id);
    assert.ok(recipe.triangles <= file.maxTriangles, recipe.id);
    assert.ok(file.skinTones.includes(recipe.skinTone), recipe.id);
    // The preset's picks (category ids) line up with the recipe's modules, in order; the exact ids are recipe.moduleIds.
    const preset = orcPreset(spec, recipe);
    for (const [i, pick] of preset.picks.entries()) {
      const m = found[i];
      assert.equal(m.r15Part, pick.r15Part, recipe.id);
      assert.ok(m.bodyType === '*' || m.bodyType === recipe.bodyType, `${recipe.id}: ${m.mesh} fits ${m.bodyType}`);
      assert.ok(m.part.bodyFamily.includes(recipe.bodyType), `${recipe.id}: ${m.part.id} bodyFamily`);
    }
  }
});

const byMesh = new Map(file.parts.flatMap(p => p.meshes.map(m => [m.mesh, {part: p, ...m}])));
const recipeModules = recipe => recipe.moduleIds.map(id => byMesh.get(id));

test('one option per slot per r15Part in every recipe', () => {
  for (const recipe of spec.recipes) {
    const options = new Map();
    for (const m of recipeModules(recipe)) {
      const key = `${m.part.slot}/${m.r15Part}`;
      assert.ok(!options.has(key) || options.get(key) === m.part.id, `${recipe.id}: ${key} holds ${options.get(key)} and ${m.part.id}`);
      options.set(key, m.part.id);
    }
  }
});

// Body-kind modules per r15Part of a module list.
const bodyCounts = ids => {
  const counts = Object.fromEntries(PART_ORDER.map(p => [p, 0]));
  for (const id of ids) if (byMesh.get(id).part.slot === 'body') counts[byMesh.get(id).r15Part]++;
  return counts;
};

test('exactly one body mesh per r15Part, all 15 covered', () => {
  assert.equal(PART_ORDER.length, 15);
  for (const recipe of spec.recipes) assert.deepEqual(Object.values(bodyCounts(recipe.moduleIds)), Array(15).fill(1), recipe.id);
  // Negative: a hook hand next to the base hand is two body meshes on one r15Part.
  const hook = spec.modules.find(m => m.kind === 'body' && m.style === 'hook' && m.r15Part === 'LeftHand');
  const withHook = spec.recipes.find(r => r.bodyStyles.LeftHand === 'base');
  assert.equal(bodyCounts([...withHook.moduleIds, hook.id]).LeftHand, 2);
});

test('recipes obey excludes', () => {
  for (const recipe of spec.recipes) {
    const modules = recipeModules(recipe);
    const occupied = new Set(modules.map(m => m.part.slot));
    for (const m of modules) for (const e of m.part.excludes) assert.ok(!occupied.has(e.slice(5)), `${recipe.id}: ${m.part.id} excludes ${e}`);
  }
});

test('ambiguous meshes: 16 keys hold two meshes and the shared lookup picks the wrong one 18 times in 8 recipes', () => {
  const keys = new Map();
  for (const p of file.parts) for (const m of p.meshes) {
    const key = [p.id, m.r15Part, m.bodyType, m.bodyStyle].join('|');
    keys.set(key, (keys.get(key) ?? 0) + 1);
  }
  assert.ok([...keys.values()].every(n => n <= 2));
  assert.equal([...keys.values()].filter(n => n === 2).length, 16);
  let wrong = 0, total = 0;
  const recipes = new Set();
  for (const recipe of spec.recipes) {
    for (const m of recipeModules(recipe)) {
      total++;
      if (meshFor(m.part, m.r15Part, recipe.bodyType, recipe.bodyStyles[m.r15Part])?.mesh !== m.mesh) { wrong++; recipes.add(recipe.id); }
    }
  }
  assert.deepEqual([total, wrong, recipes.size], [555, 18, 8]);
});

test('hook and peg: a banned style has no mesh for the hook or peg body style', () => {
  const py = text('tools/gen/characters/orc_variants.py');
  const banned = name => new Set([...py.match(new RegExp(`^${name} = \\{([^}]*)\\}`, 'm'))[1].matchAll(/"(\w+)"/g)].map(x => x[1]));
  const pegBad = banned('PEG_BAD'), hookBad = banned('HOOK_BAD');
  assert.ok(pegBad.has('boots') && hookBad.has('gauntlets'));
  for (const [style, bad] of [['peg', pegBad], ['hook', hookBad]]) {
    const bodyParts = new Set(spec.modules.filter(m => m.kind === 'body' && m.style === style).map(m => m.r15Part));
    assert.ok(bodyParts.size > 0);
    const hasMesh = p => p.meshes.some(m => m.bodyStyle === style && bodyParts.has(m.r15Part));
    const styleOf = p => p.id.split('.').slice(1).join('.');
    for (const p of file.parts.filter(p => bad.has(styleOf(p)))) assert.ok(!hasMesh(p), `${p.id} has a ${style} mesh`);
    // Not vacuous: the banned styles do exist for the base body style on those r15Parts.
    for (const p of file.parts.filter(p => bad.has(styleOf(p)) && p.meshes.some(m => bodyParts.has(m.r15Part)))) assert.ok(p.meshes.some(m => m.bodyStyle === 'base' && bodyParts.has(m.r15Part)), p.id);
    assert.ok(file.parts.some(p => bad.has(styleOf(p)) && p.meshes.some(m => bodyParts.has(m.r15Part))), style);
  }
});

test('sex: any for non-body parts, female only for female body parts', () => {
  for (const p of file.parts) {
    if (p.slot !== 'body') { assert.equal(p.sex, 'any', p.id); continue; }
    const styles = p.meshes.map(m => m.bodyStyle);
    assert.equal(p.sex, styles.every(s => manifest.sexOfBodyStyle[s] === 'female') ? 'female' : 'any', p.id);
  }
  assert.deepEqual(file.parts.filter(p => p.sex === 'female').map(p => p.id).sort(), ['body.female', 'body.female_a', 'body.female_b']);
});

test('pack_back is not a trophy; hairColours and recolour are absent', () => {
  assert.ok(!parts['back.pack_back'].tags.includes('trophy'));
  assert.equal(file.hairColours, undefined);
  assert.ok(file.parts.every(p => p.recolour === undefined));
});
