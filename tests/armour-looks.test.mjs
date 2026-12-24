import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import {decodePng, encodePng, loadLooks, paletteFlaw, pixels, tableFlaws} from '../tools/armour-looks.mjs';

const table = loadLooks();
const spec = JSON.parse(fs.readFileSync('assets/specs/characters-human-people-v1.json', 'utf8'));
const png = id => fs.readFileSync(table.looks[id].file);
const LOOKS = ['steel_new', 'steel_used', 'steel_battered', 'black_iron', 'bronze'];

// The spec's look section against the table and its own mesh list.
function specFlaws({meshes, meshLooks, defaultUvLayout}) {
  const flaws = [], byName = Object.fromEntries(meshes.map(m => [m.name, m]));
  if (defaultUvLayout === table.uvLayout) flaws.push('default layout has looks');
  for (const [name, {uvLayout, looks}] of Object.entries(meshLooks)) {
    if (uvLayout !== table.uvLayout) flaws.push(`${name}: layout ${uvLayout}`);
    for (const [id, file] of Object.entries(looks)) if (table.looks[id]?.file !== file) flaws.push(`${name}: look ${id}`);
    if (!Object.keys(looks).length) flaws.push(`${name}: no look`);
    if (!byName[name]) flaws.push(`${name}: no such mesh`);
    for (const m of byName[name]?.materials ?? []) if (!Object.hasOwn(table.cells, m)) flaws.push(`${name}: ${m} has no cell`);
  }
  return flaws;
}

test('looks: the table is usable, and a broken one is caught', () => {
  assert.deepEqual(Object.keys(table.looks), LOOKS);
  assert.deepEqual([table.image, table.grid], [[256, 128], [8, 4]]);
  assert.deepEqual(tableFlaws(table), []);
  const broken = change => { const t = structuredClone(table); change(t); return tableFlaws(t).join(' '); };
  assert.match(broken(t => { t.cells.Armour_Dark = 0; }), /share a cell/);
  assert.match(broken(t => { t.cells.Armour_Dark = 32; }), /outside the grid/);
  assert.match(broken(t => { delete t.looks.bronze.colours.Armour_Bone; }), /do not match/);
  assert.match(broken(t => { t.looks.steel_new.colours.Armour_Patch = [108, 64, 38]; }), /worn looks only/);
});

test('looks: the committed palettes hold the colours of the table', () => {
  for (const id of LOOKS) assert.equal(paletteFlaw(table, id, png(id)), null);
  // Red counter-cases: one pixel off, another look's palette, a damaged file.
  const {width, height, rgb} = decodePng(png('bronze'));
  rgb[5] ^= 1;
  assert.match(paletteFlaw(table, 'bronze', encodePng(width, height, rgb)), /differ/);
  assert.match(paletteFlaw(table, 'bronze', png('steel_new')), /differ/);
  const damaged = Buffer.from(png('bronze'));
  damaged[50] ^= 1;
  assert.match(paletteFlaw(table, 'bronze', damaged), /checksum/);
});

test('looks: each material reads its own cell at the UV the generator writes', () => {
  const [width, height] = table.image, [cols, rows] = table.grid;
  for (const id of LOOKS) {
    const rgb = pixels(table, id);
    for (const [material, k] of Object.entries(table.cells)) {
      const x = Math.floor((k % cols + 0.5) / cols * width), y = Math.floor((Math.floor(k / cols) + 0.5) / rows * height);
      assert.deepEqual([...rgb.subarray((y * width + x) * 3, (y * width + x) * 3 + 3)], table.looks[id].colours[material], `${id} ${material}`);
    }
  }
});

test('looks: the spec names layout and looks of exactly the new helmets, apart from the geometry', () => {
  assert.deepEqual(specFlaws(spec), []);
  const expected = ['Winged', 'Hoplite'].flatMap(s => ['man', 'woman', 'heavy-man', 'heavy-woman'].map(k => `People_Armour_Helm_${s}_head-${k}`));
  assert.deepEqual(Object.keys(spec.meshLooks).sort(), expected.sort());
  for (const {looks} of Object.values(spec.meshLooks)) assert.deepEqual(Object.keys(looks), LOOKS);
  assert.ok(spec.meshes.every(m => !('looks' in m) && !('uvLayout' in m)));
  // Red counter-cases: an unknown look, a foreign material, a layout nobody wrote.
  const broken = change => { const s = structuredClone(spec); change(s); return specFlaws(s).join(' '); };
  assert.match(broken(s => { s.meshLooks[expected[0]].looks.gold = 'gold.png'; }), /look gold/);
  assert.match(broken(s => { s.meshes.find(m => m.name === expected[0]).materials.push('Steel'); }), /Steel has no cell/);
  assert.match(broken(s => { s.meshLooks[expected[0]].uvLayout = 'material-slots'; }), /layout material-slots/);
});
