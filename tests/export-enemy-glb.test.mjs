import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const exporter = read('tools/gen/characters/export_enemy_glb.py');
const table = exporter.match(/^FAMILIES = \{([^}]*)\}/m);
assert.ok(table, 'FAMILIES table');
const families = Object.fromEntries([...table[1].matchAll(/"([^"]+)": "([^"]+)"/g)].map(m => [m[1], m[2]]));
const presetFiles = fs.readdirSync(path.join(root, 'assets/characters')).filter(n => /^robelior-.*\.presets\.json$/.test(n)
  && JSON.parse(read(`assets/characters/${n}`)).kit === 'robelior-enemies').map(n => `assets/characters/${n}`);
const presetsOf = script => presetFiles.filter(f => script.includes(`"${f}"`));

test('every enemy presets file belongs to exactly one exporter family', () => {
  const used = Object.entries(families).map(([family, module]) => {
    const own = presetsOf(read(`tools/gen/characters/${module}.py`));
    assert.equal(own.length, 1, `${family}: ${own}`);
    return own[0];
  });
  assert.deepEqual(used.sort(), [...presetFiles].sort());
});

test('default preset of every family exists and preset ids are unique (they name the GLB files)', () => {
  const ids = presetFiles.flatMap(f => JSON.parse(read(f)).presets.map(p => p.id));
  assert.equal(new Set(ids).size, ids.length);
  for (const [family, module] of Object.entries(families)) {
    const script = read(`tools/gen/characters/${module}.py`);
    const own = JSON.parse(read(presetsOf(script)[0])).presets.map(p => p.id);
    assert.ok(own.includes(script.match(/^DEFAULT_PRESET = "([^"]+)"/m)?.[1]), family);
  }
});

test('colour samples: every family has some, every preset has meshes for them, palette keys exist', () => {
  const block = exporter.match(/^SAMPLES = \{\r?\n([\s\S]*?)^\}/m);
  assert.ok(block, 'SAMPLES table');
  const rows = Object.fromEntries([...block[1].matchAll(/^ {4}"([^"]+)": \[(.*)\],?\r?$/gm)].map(m => [m[1], [...m[2].matchAll(/\("([^"]+)", "([^"]+)", "([^"]+)"\)/g)].map(x => x.slice(1))]));
  assert.deepEqual(Object.keys(rows).sort(), Object.keys(families).sort());
  for (const [family, samples] of Object.entries(rows)) {
    assert.ok(samples.length >= 4, family);
    const script = read(`tools/gen/characters/${families[family]}.py`);
    const file = presetsOf(script)[0];
    const presets = JSON.parse(read(file)).presets;
    const parts = new Map(JSON.parse(read(file.replace('.presets.', '.parts.'))).parts.map(p => [p.id, p]));
    const meshesOf = p => Object.values(p.picks).flat().flatMap(id => parts.get(id).meshes);
    for (const [slot, kind, key] of samples) {
      if (family !== 'orc') assert.equal(kind, 'fixed', `${family}/${slot}`);
      for (const p of presets) if (slot !== 'eyes') assert.ok(meshesOf(p).some(n => n.startsWith(`${slot}__`) && n.endsWith(`__${kind}`)), `${p.id}/${slot}`);
      assert.match(script, new RegExp(`\\b${key}(=|": ?)"#[0-9A-Fa-f]{6}"`), `${family}/${key}`);
    }
  }
});
