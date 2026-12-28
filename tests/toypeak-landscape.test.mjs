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
};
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
