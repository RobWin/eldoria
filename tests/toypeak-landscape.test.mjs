import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// id: [min proxies, expected size in studs (x, y, z), fixed size?]
const kit = {
  'env-toypeak-castle-wall-a': [2, [16, 15.99, 32]],
  'env-toypeak-castle-tower-a': [2, [16, 16, 48]],
  'env-toypeak-gate-slot-a': [4, [64, 16, 48]],
  'env-toypeak-hall-bay-a': [8, [32, 32, 25]],
  'env-toypeak-massif-a': [3, [48, 48, 48]],
  'env-toypeak-massif-b': [3, [48, 48, 48]],
  'env-toypeak-peak-a': [3, [48, 48, 48]],
  'env-toypeak-flank-a': [3, [48, 48, 48]],
  'env-toypeak-flank-b': [3, [48, 48, 48]],
  'env-toypeak-brow-a': [3, [48, 32, 32]],
};
const rock = Object.keys(kit).filter(id => /-(massif|peak|flank|brow)-/.test(id));
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));

test('toy peak kit: spec, sidecar and source exist; each mesh within 3000 triangles; size matches the grid brief', () => {
  for (const [id, [, size]] of Object.entries(kit)) {
    const spec = read(`assets/specs/${id}.json`), side = read(`assets/catalog/models/${id}.json`);
    assert.equal(spec.id, id);
    assert.ok(spec.modules.length >= 1 && spec.modules.every(m => m.triangles > 0 && m.triangles <= 3000), id);
    assert.deepEqual(side.ids, [], `${id} must not claim a Roblox id`);
    assert.ok(/not uploaded, not imported/i.test(side.notes) && /owner review pending/.test(side.notes), id);
    assert.ok(!/pivot|front -Y|authored in studs/i.test(side.notes), `${id}: no spec facts in sidecar notes`);
    assert.ok(fs.existsSync(path.join(root, `assets/source/${id}.blend`)), id);
    spec.dimensions.forEach((d, i) => assert.ok(Math.abs(d - size[i]) <= 0.5, `${id} dim ${i}: ${d} vs ${size[i]}`));
    assert.equal(spec.fit.grid, '16-stud grid');
  }
});

test('gate slot and hall bay carry multi-box collision proxies that leave the walking route free', () => {
  for (const [id, [n]] of Object.entries(kit)) {
    const p = read(`assets/specs/${id}.json`).collision.proxies;
    assert.ok(p.length >= n, `${id}: ${p.length} proxies`);
  }
  const gate = read('assets/specs/env-toypeak-gate-slot-a.json');
  assert.deepEqual([gate.fit.slot.width, gate.fit.slot.height], [32, 32]);
  for (const b of gate.collision.proxies) {            // no box may intrude into the slot x +-16, z 0..32
    const [sx, , sz] = b.sizeStuds, [cx, , cz] = b.centerStuds;
    const intrudes = cx - sx / 2 < 16 - 1e-6 && cx + sx / 2 > -16 + 1e-6 && cz - sz / 2 < 32 - 1e-6;
    assert.ok(!intrudes, `${b.name} intrudes into the slot`);
  }
  const hall = read('assets/specs/env-toypeak-hall-bay-a.json');
  for (const b of hall.collision.proxies.filter(q => /wall (front|back)|header/.test(q.name) && /^COL (left|right)/.test(q.name))) {
    const [, sy, sz] = b.sizeStuds, [, cy, cz] = b.centerStuds;
    const blocksDoor = cy - sy / 2 < 4 - 1e-6 && cy + sy / 2 > -4 + 1e-6 && cz - sz / 2 < 12 - 1e-6;
    assert.ok(!blocksDoor, `${b.name} blocks the 8 x 12 doorway`);
  }
});

test('tracked toy peak scripts hold no personal absolute paths', () => {
  for (const f of ['tools/gen/toy_peak_landscape.py', 'tools/gen/toy_peak_sample.py', 'docs/maps/DWARF-PEAK-CASTLE.md']) {
    const t = fs.readFileSync(path.join(root, f), 'utf8');
    assert.ok(!new RegExp(['[A-Za-z]:[\\\\/]+Us', 'ers|/ho', 'me/'].join('')).test(t), `${f} contains an absolute path`);
  }
});

test('exported GLBs, when present, carry COLOR_0 and the spec triangle count', () => {
  for (const id of Object.keys(kit)) {
    const f = path.join(root, 'assets', 'export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;     // exports are git-ignored: run `assets prepare <id>` first
    const b = fs.readFileSync(f), n = b.readUInt32LE(12), g = JSON.parse(b.toString('utf8', 20, 20 + n));
    let tris = 0;
    for (const m of g.meshes) for (const p of m.primitives) { assert.ok('COLOR_0' in p.attributes, `${id} lacks COLOR_0`); tris += g.accessors[p.indices].count / 3; }
    assert.equal(tris, read(`assets/specs/${id}.json`).modules.reduce((s, m) => s + m.triangles, 0), id);
  }
});

test('mountain rock modules: flat base, each mesh below 64 studs and 3000 triangles, multi-box proxies, snow inside the mesh', () => {
  for (const id of rock) {
    const spec = read(`assets/specs/${id}.json`), side = read(`assets/catalog/models/${id}.json`);
    assert.equal(side.category, 'rock', id);
    assert.equal(spec.fit.baseFlat, true, id);
    assert.ok(spec.fit.embedMinStuds >= 2, id);
    assert.equal(spec.boundsStuds.min[2], 0, `${id}: flat base at z = 0`);
    assert.ok(spec.dimensions.every(d => d < 64 && d % 16 === 0), `${id}: ${spec.dimensions}`);
    assert.equal(spec.modules.length, 1, `${id}: one mesh, snow is part of it`);
    assert.ok(spec.modules[0].triangles >= 60, id);
    assert.ok(spec.collision.proxies.length >= 3, `${id}: ${spec.collision.proxies.length} proxies`);
    assert.ok(spec.collision.proxies.every(b => Math.abs(b.centerStuds[0]) < 25 && b.sizeStuds.every(s => s > 0)), id);
  }
  const tri = id => read(`assets/specs/${id}.json`).modules[0].triangles;
  assert.notEqual(tri('env-toypeak-flank-a'), tri('env-toypeak-flank-b'), 'flank-b is its own mesh, not a mirror of flank-a');
});

test('sample script asserts support, keep-out and has negative controls', () => {
  const t = fs.readFileSync(path.join(root, 'tools/gen/toy_peak_sample.py'), 'utf8');
  for (const s of ['def support_failures', 'def keepout_hits', 'SUPPORT control', 'KEEPOUT control', 'EMBED = 2.0', 'hall levels', 'castle tier 2', 'gate passage', 'facade front', 'route'])
    assert.ok(t.includes(s), s);
});
