// Recomputes the collision shapes of the hideout models from assets/specs/hideout-*.json (unrotated size, centre,
// rotation Rz*Ry*Rx in degrees, Blender axes) and checks the effective shapes against the passable volumes.
// It does not trust `blockedBy`. Walkability is not tested in Studio.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const specs = path.resolve(import.meta.dirname, '..', 'assets/specs');
const load = (n) => JSON.parse(fs.readFileSync(path.join(specs, `hideout-${n}.json`), 'utf8'));
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const len = (a) => Math.hypot(...a);

function rotMatrix([x, y, z]) {                       // Rz * Ry * Rx, degrees
  const [a, b, c] = [x, y, z].map((d) => (d * Math.PI) / 180);
  const [sa, ca, sb, cb, sc, cc] = [Math.sin(a), Math.cos(a), Math.sin(b), Math.cos(b), Math.sin(c), Math.cos(c)];
  return [
    [cc * cb, cc * sb * sa - sc * ca, cc * sb * ca + sc * sa],
    [sc * cb, sc * sb * sa + cc * ca, sc * sb * ca - cc * sa],
    [-sb, cb * sa, cb * ca],
  ];
}
const mul = (m, v) => m.map((r) => dot(r, v));

/** Rotated proxy -> oriented box {c, axes, h}. */
function obb(p) {
  const m = rotMatrix(p.rotationDeg ?? [0, 0, 0]);
  const axes = [0, 1, 2].map((i) => [m[0][i], m[1][i], m[2][i]]);
  return { c: p.centerStuds, axes, h: p.sizeStuds.map((s) => s / 2) };
}
const corners = (o) => {
  const out = [];
  for (const sx of [-1, 1]) for (const sy of [-1, 1]) for (const sz of [-1, 1]) {
    out.push([0, 1, 2].map((k) => o.c[k] + sx * o.h[0] * o.axes[0][k] + sy * o.h[1] * o.axes[1][k] + sz * o.h[2] * o.axes[2][k]));
  }
  return out;
};
/** Effective shape: Box = world AABB, Hull = the rotated (convex) shape itself. */
function effective(p) {
  const o = obb(p);
  if (p.fidelity === 'Hull') return o;
  const cs = corners(o);
  const lo = [0, 1, 2].map((k) => Math.min(...cs.map((q) => q[k])));
  const hi = [0, 1, 2].map((k) => Math.max(...cs.map((q) => q[k])));
  return { c: lo.map((v, k) => (v + hi[k]) / 2), axes: [[1, 0, 0], [0, 1, 0], [0, 0, 1]], h: lo.map((v, k) => (hi[k] - v) / 2) };
}
const volume = (v) => ({ c: v.minStuds.map((q, k) => (q + v.maxStuds[k]) / 2), axes: [[1, 0, 0], [0, 1, 0], [0, 0, 1]], h: v.minStuds.map((q, k) => (v.maxStuds[k] - q) / 2) });

/** SAT between two oriented boxes; true when they overlap or one contains the other. */
function overlap(a, b) {
  const axes = [...a.axes, ...b.axes];
  for (const u of a.axes) for (const w of b.axes) { const c = cross(u, w); if (len(c) > 1e-9) axes.push(c.map((x) => x / len(c))); }
  for (const ax of axes) {
    const ra = a.h.reduce((s, h, i) => s + h * Math.abs(dot(a.axes[i], ax)), 0);
    const rb = b.h.reduce((s, h, i) => s + h * Math.abs(dot(b.axes[i], ax)), 0);
    const d = Math.abs(dot(a.c.map((x, k) => x - b.c[k]), ax));
    if (d >= ra + rb - 1e-6) return false;
  }
  return true;
}
const blockers = (spec, vol, skip = () => false) =>
  spec.collisionSpec.proxies.filter((p) => !skip(p) && overlap(effective(p), volume(vol))).map((p) => p.name);

const rotated = (p) => (p.rotationDeg ?? [0, 0, 0]).some((r) => Math.abs(r) > 1e-9);
const ids = ['campfire', 'tent', 'house'];

for (const id of ids) {
  const spec = load(id);
  test(`${id}: every rotated proxy is a Hull, every axis-aligned one a Box`, () => {
    for (const p of spec.collisionSpec.proxies) {
      assert.ok(Array.isArray(p.rotationDeg) && p.rotationDeg.length === 3, `${p.name} has no rotationDeg`);
      assert.equal(p.fidelity, rotated(p) ? 'Hull' : 'Box', p.name);
    }
  });
  test(`${id}: effective shapes leave every passable volume clear (recomputed, not blockedBy)`, () => {
    assert.ok(spec.collisionSpec.passable.length >= (id === 'campfire' ? 0 : 1));
    for (const vol of spec.collisionSpec.passable) assert.deepEqual(blockers(spec, vol), [], vol.name);
  });
}

test('house: door corridor and door opening are declared and clear, roofs and gables are covered', () => {
  const spec = load('house');
  const names = spec.collisionSpec.passable.map((v) => v.name).join('|');
  assert.match(names, /door corridor/);
  assert.match(names, /door opening/);
  const proxies = spec.collisionSpec.proxies;
  for (const roof of ['COL roof front', 'COL roof back']) {
    const p = proxies.find((q) => q.name === roof);
    assert.ok(p, `${roof} missing`);
    assert.equal(p.fidelity, 'Hull');
    assert.ok(Math.abs(p.rotationDeg[0]) > 30);
  }
  assert.ok(proxies.some((p) => p.module.startsWith('gable-')));
});

test('campfire: seats and firewood are rotated Hulls with their unrotated sizes', () => {
  const proxies = load('campfire').collisionSpec.proxies;
  for (const n of ['COL seat 1', 'COL seat 2', 'COL firewood']) {
    const p = proxies.find((q) => q.name === n);
    assert.ok(p, n);
    assert.equal(p.fidelity, 'Hull');
    assert.ok(Math.abs(p.rotationDeg[2]) > 0);
  }
  assert.deepEqual(proxies.find((q) => q.name === 'COL seat 1').sizeStuds, [4, 1.4, 1.5]);
});

test('tent: canvas is a rotated Hull, the entrance is a stepped volume and stays clear', () => {
  const spec = load('tent');
  const canvas = spec.collisionSpec.proxies.filter((p) => p.module === 'canvas' && p.name.startsWith('COL canvas'));
  assert.equal(canvas.length, 2);
  for (const p of canvas) { assert.equal(p.fidelity, 'Hull'); assert.ok(Math.abs(p.rotationDeg[1]) > 30); }
  const body = spec.collisionSpec.passable.find((v) => /body/.test(v.name));
  const head = spec.collisionSpec.passable.find((v) => /head/.test(v.name));
  assert.ok(body && head);
  assert.ok(head.minStuds[2] >= body.maxStuds[2] - 1e-9 && head.maxStuds[2] - body.minStuds[2] >= 4.5, 'about 5 studs of headroom');
  assert.ok(head.maxStuds[0] < body.maxStuds[0], 'head is narrower than body');
});

test('negative: the old tent canvas stored as world AABB Box blocks the entrance and is detected', () => {
  const spec = load('tent');
  const canvas = spec.collisionSpec.proxies.filter((p) => p.name.startsWith('COL canvas'));
  const asBox = canvas.map((p) => ({ ...p, fidelity: 'Box' }));
  const entrance = spec.collisionSpec.passable;
  assert.ok(entrance.some((v) => asBox.some((p) => overlap(effective(p), volume(v)))), 'AABB form must hit the entrance');
  assert.ok(entrance.every((v) => canvas.every((p) => !overlap(effective(p), volume(v)))), 'Hull form must not');
});

test('negative: a proxy that wholly contains a passable volume is detected', () => {
  const vol = { minStuds: [-1, -1, 0], maxStuds: [1, 1, 2] };
  const big = { name: 'big', fidelity: 'Box', centerStuds: [0, 0, 1], sizeStuds: [10, 10, 10], rotationDeg: [0, 0, 0] };
  assert.deepEqual(blockers({ collisionSpec: { proxies: [big] } }, vol), ['big']);
  const far = { ...big, centerStuds: [20, 0, 1] };
  assert.deepEqual(blockers({ collisionSpec: { proxies: [far] } }, vol), []);
  const rot = { ...big, fidelity: 'Hull', sizeStuds: [1, 1, 1], centerStuds: [1.4, 0, 1], rotationDeg: [0, 0, 45] };
  assert.deepEqual(blockers({ collisionSpec: { proxies: [rot] } }, vol), ['big']);
});
