import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import {decodePng, encodePng, loadLooks, paletteFlaw, pixels, tableFlaws} from '../tools/armour-looks.mjs';

const table = loadLooks();
const spec = JSON.parse(fs.readFileSync('assets/specs/characters-human-people-v1.json', 'utf8'));
const png = id => fs.readFileSync(table.looks[id].file);
const STEEL_LOOKS = ['steel_new', 'steel_used', 'steel_battered', 'black_iron', 'bronze'];
const LOOKS = [...STEEL_LOOKS, 'leather_new', 'leather_worn', 'leather_dark'];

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
  assert.deepEqual([table.image, table.grid], [[1024, 512], [8, 4]]);
  assert.equal(table.inset, 8);
  assert.deepEqual(tableFlaws(table), []);
  const broken = change => { const t = structuredClone(table); change(t); return tableFlaws(t).join(' '); };
  assert.match(broken(t => { t.cells.Armour_Dark = 0; }), /share a cell/);
  assert.match(broken(t => { t.cells.Armour_Dark = 32; }), /outside the grid/);
  assert.match(broken(t => { t.inset = 7; }), /bleed/);
  assert.match(broken(t => { t.inset = 64; }), /bleed/);
  assert.match(broken(t => { t.looks.bronze.rust = 0.2; }), /rust in worn looks only/);
  assert.match(broken(t => { t.looks.steel_used.rust = 0; }), /rust in worn looks only/);
  assert.match(broken(t => { delete t.looks.bronze.colours.Armour_Bone; }), /do not match/);
  assert.match(broken(t => { t.looks.steel_new.colours.Armour_Patch = [108, 64, 38]; }), /worn looks only/);
  assert.match(broken(t => { t.looks.leather_worn.scuff = 1.5; }), /bad scuff/);
  assert.match(broken(t => { delete t.looks.leather_worn.scuffColour; }), /bad scuff/);
  assert.match(broken(t => { t.looks.leather_new.scuffColour = [1, 2, 3]; }), /bad scuff/);
  assert.match(broken(t => { t.looks.leather_worn.scuff = 0; delete t.looks.leather_worn.scuffColour; }), /worn means rust or scuffs/);
  assert.match(broken(t => { Object.assign(t.looks.leather_new, {scuff: 0.2, scuffColour: [1, 2, 3]}); }), /worn means rust or scuffs/);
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

// The pixels of one cell, as [x, y] => 'r,g,b'.
function cellOf(id, k) {
  const [width, height] = table.image, [cols, rows] = table.grid, rgb = pixels(table, id);
  const left = k % cols * (width / cols), top = Math.floor(k / cols) * (height / rows);
  return (x, y) => [...rgb.subarray(((top + y) * width + left + x) * 3, ((top + y) * width + left + x) * 3 + 3)].join();
}
const SIZE = 128, ALL = Array.from({length: SIZE}, (_, i) => i), INNER = ALL.slice(table.inset, SIZE - table.inset);

test('looks: a cell is one flat colour up to its border, only rusty steel and scuffed leather are not', () => {
  for (const id of LOOKS) {
    for (const [material, k] of Object.entries(table.cells)) {
      const at = cellOf(id, k), found = new Set(ALL.flatMap(y => ALL.map(x => at(x, y))));
      const {rust, scuff} = table.looks[id];
      if ((material === 'Armour_Metal' && rust > 0) || (material === 'Armour_Leather' && scuff > 0)) assert.ok(found.size > 100, `${id}: ${found.size} colours`);
      else assert.deepEqual([...found], [table.looks[id].colours[material].join()], `${id} ${material}`);
    }
  }
});

test('looks: rust runs round the head without a seam, also in the inset, and gathers at the bottom', () => {
  const coverage = {};
  for (const id of ['steel_used', 'steel_battered']) {
    const at = cellOf(id, table.cells.Armour_Metal), period = SIZE - 2 * table.inset;
    for (const y of ALL) for (let x = 0; x < 2 * table.inset; x++) assert.equal(at(x, y), at(x + period, y), `${id} ${x},${y}`);
    // Not vacuous: half a turn on, the pattern is another one.
    assert.ok(ALL.some(y => at(table.inset, y) !== at(table.inset + period / 2, y)), id);
    const steel = table.looks[id].colours.Armour_Metal.join();
    const rusty = rows => rows.flatMap(y => INNER.filter(x => at(x, y) !== steel)).length / (rows.length * INNER.length);
    const third = Math.floor(INNER.length / 3), [top, bottom] = [rusty(INNER.slice(0, third)), rusty(INNER.slice(-third))];
    assert.ok(bottom > 1.5 * top && top > 0 && bottom < 1, `${id}: rust ${top} at the top, ${bottom} at the bottom`);
    coverage[id] = rusty(INNER);
  }
  assert.ok(coverage.steel_battered > coverage.steel_used && coverage.steel_battered < 0.75, JSON.stringify(coverage));
});

test('looks: scuffs run round without a seam, also in the inset', () => {
  const at = cellOf('leather_worn', table.cells.Armour_Leather), period = SIZE - 2 * table.inset;
  for (const y of ALL) for (let x = 0; x < 2 * table.inset; x++) assert.equal(at(x, y), at(x + period, y), `${x},${y}`);
  // Not vacuous: half a turn on, the pattern is another one.
  assert.ok(ALL.some(y => at(table.inset, y) !== at(table.inset + period / 2, y)));
});

test('looks: the spec names layout and looks of every armour mesh, apart from the geometry', () => {
  assert.deepEqual(specFlaws(spec), []);
  const {armourStyles} = JSON.parse(fs.readFileSync('assets/characters/human-people.manifest.json', 'utf8'));
  const catalog = JSON.parse(fs.readFileSync('assets/characters/human-people.parts.json', 'utf8')).parts;
  const styleOf = Object.fromEntries(catalog.filter(p => p.style).flatMap(p => p.meshes.map(m => [m.mesh, p.style])));
  const armour = spec.meshes.map(m => m.name).filter(n => n.startsWith('People_Armour_'));
  assert.deepEqual(armour.filter(n => !styleOf[n]), [], 'every armour mesh belongs to a style');
  const expected = armour.filter(n => styleOf[n] === 'steel');
  // 44 helmets (steel and ten looks on four head kinds), breast plate and fauld on five families, four limb pieces left
  // and right on four families each, gauntlet and sabaton left and right once for everybody.
  assert.equal(expected.length, 90);
  const helmets = ['Winged', 'Hoplite', 'Great', 'Kettle', 'Officer', 'Sallet', 'Bascinet', 'Barbute', 'Dread', 'Warlord'].flatMap(s => ['man', 'woman', 'heavy-man', 'heavy-woman'].map(k => `People_Armour_Helm_${s}_head-${k}`));
  for (const name of [...helmets, 'People_Armour_Helm_head-man', 'People_Armour_Sabaton_Left']) assert.ok(expected.includes(name), name);
  // Each mesh has its own style's looks; a style without looks gets none.
  assert.deepEqual(armourStyles.steel.looks, STEEL_LOOKS);
  assert.deepEqual(armourStyles.leather.looks, ['leather_new', 'leather_worn', 'leather_dark']);
  // Cuirass and skirt on the three families the leather armour is fitted to.
  const leather = armour.filter(n => styleOf[n] === 'leather');
  assert.equal(leather.length, 6);
  for (const name of leather) assert.deepEqual(Object.keys(spec.meshLooks[name]?.looks ?? {}), armourStyles.leather.looks, name);
  assert.equal(Object.keys(spec.meshLooks).length, 96);
  assert.deepEqual(Object.keys(spec.meshLooks).sort(), armour.filter(n => armourStyles[styleOf[n]].looks?.length).sort());
  for (const [name, {looks}] of Object.entries(spec.meshLooks)) assert.deepEqual(Object.keys(looks), armourStyles[styleOf[name]].looks, name);
  assert.ok(spec.meshes.every(m => !('looks' in m) && !('uvLayout' in m)));
  // Red counter-cases: an unknown look, a foreign material, a layout nobody wrote.
  const broken = change => { const s = structuredClone(spec); change(s); return specFlaws(s).join(' '); };
  assert.match(broken(s => { s.meshLooks[expected[0]].looks.gold = 'gold.png'; }), /look gold/);
  assert.match(broken(s => { s.meshes.find(m => m.name === expected[0]).materials.push('Steel'); }), /Steel has no cell/);
  assert.match(broken(s => { s.meshLooks[expected[0]].uvLayout = 'material-slots'; }), /layout material-slots/);
});
