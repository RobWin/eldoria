import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {validateSidecar} from '../tools/model-catalog.mjs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const spec = JSON.parse(text('assets/specs/robelior-rock-successors.json'));
const kit = JSON.parse(text('assets/specs/robelior-rock-kit.json'));
const asset = id => spec.assets.find(a => a.id === id);
const IDS = Array.from({length: 17}, (_, i) => `ENV-${770 + i}`);
const CLIFF = IDS.slice(3);
const GRASS = CLIFF.slice(0, 7);
const SNOW = CLIFF.slice(7);
const LONG = ['ENV-773', 'ENV-778', 'ENV-780', 'ENV-785'];
const sibling = id => SNOW.includes(id) ? GRASS[SNOW.indexOf(id)] : id;

test('the successors have their seventeen own ids, outside of the rock kit', () => {
  assert.deepEqual(spec.assets.map(a => a.id), IDS);
  assert.equal(new Set(spec.assets.map(a => a.name)).size, IDS.length);
  for (const a of kit.assets) assert.ok(!IDS.includes(a.id), a.id);
  assert.ok(fs.existsSync(new URL(`../${spec.source}`, import.meta.url)));
});

test('sidecars are valid, name the people and claim no upload', () => {
  for (const id of IDS) {
    const s = JSON.parse(text(`assets/catalog/models/${id}.json`));
    assert.deepEqual(validateSidecar(s, `${id}.json`), []);
    assert.deepEqual(s.realms, [asset(id).realm]);
    assert.equal(s.realms[0], ['ENV-770', 'ENV-772'].includes(id) ? 'orc' : 'dwarf');
    assert.deepEqual(s.ids, []);
    assert.match(s.notes, /not uploaded, not imported into Studio/);
    assert.ok(s.summary && s.placement.ground && s.tags.length);
  }
});

test('sizes and triangles stay in their limits', () => {
  for (const a of spec.assets) assert.ok(a.triangles >= 100 && a.triangles <= 3000, `${a.id}: ${a.triangles}`);
  for (const [id, want] of [['ENV-770', [28, 30, 22]], ['ENV-771', [8, 6, 9]], ['ENV-772', [8, 6, 9]]])
    asset(id).dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - want[i]) <= 2, `${id}: ${v} instead of about ${want[i]}`));
  for (const id of CLIFF) assert.deepEqual(asset(id).dimensionsStuds, [LONG.includes(id) ? 32 : 16, 16, 16]);
});

test('the cliff set joins like the old cliff and keeps its walkable top and collision boxes', () => {
  const seams = {'ENV-773': ['x-', 'x+'], 'ENV-774': ['x+'], 'ENV-775': ['x-'], 'ENV-776': ['x-', 'y-'], 'ENV-777': ['x-', 'y+'], 'ENV-778': ['x-', 'x+'], 'ENV-779': ['x-', 'x+']};
  const boxes = {
    'ENV-773': [[-16, -6.6, 0, 16, 8, 16]],
    'ENV-774': [[-7, -6.6, 0, 8, 8, 16]],
    'ENV-775': [[-8, -6.6, 0, 7, 8, 16]],
    'ENV-776': [[-8, -6.6, 0, 8, 8, 16], [-6.6, -8, 0, 8, -6.6, 16]],
    'ENV-777': [[-8, -6.6, 0, 6.6, 8, 16]],
    'ENV-778': [[-16, -6.6, 0, 16, 8, 16]],
    'ENV-779': [[-8, -6.6, 0, 8, 8, 16]],
  };
  for (const id of CLIFF) {
    const a = asset(id);
    assert.deepEqual(a.fit.seamFaces, seams[sibling(id)], id);
    assert.deepEqual(a.collision.proxies.map(p => [...p.minStuds, ...p.maxStuds]), boxes[sibling(id)], id);
    assert.equal(a.fit.walkableTopStuds, 16);
    assert.ok(a.fit.visibleTopLowestStuds >= 15.3, `${id}: visible top ${a.fit.visibleTopLowestStuds}`);
    // only the shared joint group touches the joint plane, from the ground to the top
    assert.ok(a.fit.ownRockToJointStuds >= 0.09, `${id}: own rock ${a.fit.ownRockToJointStuds} studs from the joint`);
  }
});

test('cliff modules fill their cell exactly and have a lumpy grass or snow top, no flat slab', () => {
  for (const id of CLIFF) {
    const {boundsStuds: b, capLumpsPerCell: lumps, largestFlatTopShare: flat, cellStuds} = asset(id).fit;
    const half = cellStuds[0] / 2;
    assert.deepEqual(b, {min: [-half, -8, 0], max: [half, 8, 16]}, id);
    assert.equal(b.max[2], 16, `${id}: top height`);
    assert.equal(lumps.length, cellStuds[0] / 16, id);
    // counted on the mesh; a lump shared with the neighbour module counts half
    for (const n of lumps) assert.ok(n >= 3 && n <= 5, `${id}: ${n} cap lumps in a cell`);
    assert.ok(flat > 0 && flat <= 0.2, `${id}: one flat face covers ${flat} of the top`);
  }
});

test('snow modules are the grass siblings in another colour', () => {
  assert.equal(SNOW.length, GRASS.length);
  for (const id of GRASS) assert.equal(asset(id).fit.capMaterial, 'grass', id);
  for (const id of SNOW) {
    const a = asset(id), b = asset(sibling(id));
    assert.equal(a.fit.capMaterial, 'snow', id);
    assert.equal(a.fit.grassSibling, b.id);
    assert.equal(a.name, `${b.name} snow`);
    assert.ok(a.fit.snowTriangles > 100, `${id}: ${a.fit.snowTriangles} snow triangles`);
    assert.equal(a.triangles, b.triangles, id);
    for (const k of ['boundsStuds', 'capLumpsPerCell', 'largestFlatTopShare', 'seamFaces']) assert.deepEqual(a.fit[k], b.fit[k], `${id}: ${k}`);
  }
});

test('the replacement list uses form names and maps the built forms', () => {
  const doc = text('docs/maps/ROCK-REPLACEMENTS.md');
  const built = doc.slice(doc.indexOf('### Gebaute Teile'), doc.indexOf('## Farbvarianten'));
  for (const id of IDS) assert.ok(built.includes(id), id);
  assert.match(built, /schliesst nicht an die alten Module `env-toydwarf-cliff-\*`.*nur ganze Klippenzuege ersetzen/);
  assert.doesNotMatch(doc.replace(built, ''), /ENV-7(7\d|8[0-6])/);
});
