import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

// Placements of the gate cliff modules ENV-710..715 (assets/placements/robelior-gate-cliffs.json), checked on bounding boxes.
// The finer checks (rays from the game camera to the castle wall on the real meshes, underside support) run in Blender:
//   mise exec -- blender --background --factory-startup --disable-autoexec --python tools/gen/robelior_cliff_scene.py -- test
const pl = JSON.parse(fs.readFileSync(new URL('../assets/placements/robelior-gate-cliffs.json', import.meta.url), 'utf8'));
const EPS = 1e-3;
const boxOf = p => {
  const [w, d, h] = pl.modules[p.module].size;
  const [x, y, z] = p.position;
  return {lo: [x - w / 2, y, z - d / 2], hi: [x + w / 2, y + h, z + d / 2], name: `${p.module} at ${p.position}`};
};
const boxes = pl.placements.map(boxOf);
const overlap = (a, b, tol = EPS) => [0, 1, 2].every(i => a.lo[i] < b.hi[i] - tol && a.hi[i] > b.lo[i] + tol);
const volume = (a, b) => [0, 1, 2].reduce((v, i) => v * Math.max(0, Math.min(a.hi[i], b.hi[i]) - Math.max(a.lo[i], b.lo[i])), 1);

test('module ids are ENV-710..715, each size is below 64 per axis', () => {
  const ids = Object.values(pl.modules).map(m => m.id).sort();
  assert.deepEqual(ids, ['ENV-710', 'ENV-711', 'ENV-712', 'ENV-713', 'ENV-714', 'ENV-715']);
  for (const [k, m] of Object.entries(pl.modules)) assert.ok(m.size.every(v => v > 0 && v < 64), k);
  for (const p of pl.placements) assert.ok(pl.modules[p.module], p.module);
  assert.equal(pl.placements.filter(p => p.module === 'gate_backfill').length, 2);
});

test('no module box meets a keep-free box (tunnel clearance, road, river, front of z -62, castle wall)', () => {
  for (const kf of pl.keepFree) for (const b of boxes) assert.ok(!overlap(b, kf), `${b.name} intrudes into ${kf.name}`);
});

test('every module rests on the ground or on the gate or on a module below it (no floating piece)', () => {
  const gate = pl.scene.gate;
  const gateBox = {lo: gate.lo, hi: gate.hi};
  const ground = pl.scene.groundTop;
  const supported = new Set();
  const order = pl.placements.map((p, i) => [p, boxes[i], i]).sort((a, b) => a[1].lo[1] - b[1].lo[1]);
  for (const [p, b, i] of order) {
    const onGround = b.lo[1] <= ground + EPS && b.lo[1] >= -ground - EPS;
    const rests = (o, oi) => oi !== i && o.lo[1] < b.lo[1] - EPS && o.hi[1] > b.lo[1] + 0.5 && volume(b, o) > 20;
    const onGate = rests(gateBox, -1);
    const onModule = boxes.some((o, oi) => supported.has(oi) && rests(o, oi));
    assert.ok(onGround || onGate || onModule, `${b.name} floats`);
    supported.add(i);
  }
});

test('the crown rests at the gate top and the summit stands on the crown inside its footprint', () => {
  const crown = boxes[pl.placements.findIndex(p => p.module === 'gate_crown')];
  const summit = boxes[pl.placements.findIndex(p => p.module === 'gate_summit')];
  assert.ok(crown.lo[1] <= pl.scene.gate.hi[1] && crown.lo[1] >= pl.scene.gate.hi[1] - 2);
  assert.ok(summit.lo[1] <= crown.hi[1] && summit.lo[1] >= crown.hi[1] - 2);
  for (const i of [0, 2]) assert.ok(summit.lo[i] >= crown.lo[i] && summit.hi[i] <= crown.hi[i], 'summit overhangs the crown');
});

test('the gate cliffs have sidecars with their v3 ids, no placement or walk-test claim', () => {
  for (const m of Object.values(pl.modules)) {
    const f = new URL(`../assets/catalog/models/${m.id}.json`, import.meta.url);
    assert.ok(fs.existsSync(f), m.id);
    const sc = JSON.parse(fs.readFileSync(f, 'utf8'));
    assert.deepEqual(sc.ids.map(i => i.state).sort(), ['current', 'current', 'superseded', 'superseded'], m.id);
    assert.match(sc.notes, /uploaded 2026-12-29 as v3/i);
    assert.match(sc.notes, /collision not placed/i);
    assert.match(sc.notes, /not walk-tested/i);
    assert.doesNotMatch(sc.notes, /not uploaded/i);
  }
});

test('the handed-over placement list is exactly these seven placements', () => {
  const list = pl.placements.map(p => `${pl.modules[p.module].id} ${p.position.join(',')} ${p.yaw}`).sort();
  assert.deepEqual(list, [
    'ENV-710 -33.5,0,-76 0', 'ENV-711 54,0,-75 0', 'ENV-712 5,50,-76 0', 'ENV-713 15,79,-79 0',
    'ENV-714 -21,0,-94 0', 'ENV-714 33,0,-94 180', 'ENV-715 6,16,-90 0',
  ].sort().concat([]).slice(0, 7));
  assert.equal(pl.placements.length, 7);
});

test('the middle is wide and low: rock above y 51 is at least 1.5 times as wide as high, the summit sits 8 studs off the gate centre', () => {
  const above = boxes.filter(b => b.hi[1] > 51 && b.lo[1] >= 50 - EPS);
  const w = Math.max(...above.map(b => b.hi[0])) - Math.min(...above.map(b => b.lo[0]));
  const h = Math.max(...above.map(b => b.hi[1])) - 51;
  assert.ok(w / h >= 1.5, `width ${w} height ${h}`);
  const i = pl.placements.findIndex(p => p.module === 'gate_summit');
  assert.ok(Math.abs(pl.placements[i].position[0] - 6) >= 8);
  assert.equal(pl.placements[pl.placements.findIndex(p => p.module === 'gate_lintel')].position[2], -90);
});
