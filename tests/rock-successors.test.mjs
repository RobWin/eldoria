import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {validateSidecar} from '../tools/model-catalog.mjs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const spec = JSON.parse(text('assets/specs/robelior-rock-successors.json'));
const kit = JSON.parse(text('assets/specs/robelior-rock-kit.json'));
const asset = id => spec.assets.find(a => a.id === id);
const IDS = Array.from({length: 8}, (_, i) => `ENV-${770 + i}`);
const CLIFF = IDS.slice(3);

test('the pilot has its eight own ids, outside of the rock kit', () => {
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
  for (const id of CLIFF) assert.deepEqual(asset(id).dimensionsStuds, [id === 'ENV-773' ? 32 : 16, 16, 16]);
});

test('the cliff set joins like the old cliff and keeps its walkable top and collision boxes', () => {
  const seams = {'ENV-773': ['x-', 'x+'], 'ENV-774': ['x+'], 'ENV-775': ['x-'], 'ENV-776': ['x-', 'y-'], 'ENV-777': ['x-', 'y+']};
  const boxes = {
    'ENV-773': [[-16, -6.6, 0, 16, 8, 16]],
    'ENV-774': [[-7, -6.6, 0, 8, 8, 16]],
    'ENV-775': [[-8, -6.6, 0, 7, 8, 16]],
    'ENV-776': [[-8, -6.6, 0, 8, 8, 16], [-6.6, -8, 0, 8, -6.6, 16]],
    'ENV-777': [[-8, -6.6, 0, 6.6, 8, 16]],
  };
  for (const id of CLIFF) {
    const a = asset(id);
    assert.deepEqual(a.fit.seamFaces, seams[id], id);
    assert.deepEqual(a.collision.proxies.map(p => [...p.minStuds, ...p.maxStuds]), boxes[id], id);
    assert.equal(a.fit.walkableTopStuds, 16);
    assert.ok(a.fit.visibleTopLowestStuds >= 15.3, `${id}: visible top ${a.fit.visibleTopLowestStuds}`);
  }
});

test('cliff modules fill their cell exactly and have a lumpy grass top, no flat slab', () => {
  for (const id of CLIFF) {
    const {boundsStuds: b, capLumpsPerCell: lumps, largestFlatTopShare: flat, cellStuds} = asset(id).fit;
    const half = cellStuds[0] / 2;
    assert.deepEqual(b, {min: [-half, -8, 0], max: [half, 8, 16]}, id);
    assert.equal(b.max[2], 16, `${id}: top height`);
    assert.equal(lumps.length, cellStuds[0] / 16, id);
    // counted on the mesh; a lump shared with the neighbour module counts half
    for (const n of lumps) assert.ok(n >= 3 && n <= 5, `${id}: ${n} grass lumps in a cell`);
    assert.ok(flat > 0 && flat <= 0.2, `${id}: one flat face covers ${flat} of the top`);
  }
});

test('the replacement list uses form names and maps the built forms', () => {
  const doc = text('docs/maps/ROCK-REPLACEMENTS.md');
  const built = doc.slice(doc.indexOf('### Gebaute Teile'), doc.indexOf('## Farbvarianten'));
  for (const id of IDS) assert.ok(built.includes(id), id);
  assert.match(built, /schliesst nicht an die alten Module `env-toydwarf-cliff-\*`.*nur ganze Klippenzuege ersetzen/);
  assert.doesNotMatch(doc.replace(built, ''), /ENV-7(7\d|80)/);
});
