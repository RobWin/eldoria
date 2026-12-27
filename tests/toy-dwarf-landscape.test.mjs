import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

// Reads committed specs, sidecars and .blend files only. Missing data fails, nothing is skipped (GLB exports are git-ignored).
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const P = 'env-toydwarf-';
const categories = {
  'cliff-wall-a': 'terrain', 'cliff-corner-out': 'terrain', 'cliff-cap-snow': 'terrain', 'cliff-hall-gate': 'structure', 'viaduct-span': 'structure', 'viaduct-pier': 'structure',
  'stairs-carved': 'structure', 'rail-straight': 'structure', 'ore-cart': 'prop', 'ore-crystal-blue': 'rock', 'tile-paving': 'terrain', 'snow-mound': 'terrain',
};
const names = Object.keys(categories);
const glowing = ['cliff-wall-a', 'cliff-corner-out', 'cliff-hall-gate', 'viaduct-span', 'viaduct-pier', 'stairs-carved', 'ore-cart', 'ore-crystal-blue'];
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const specs = Object.fromEntries(names.map(n => [n, read(`assets/specs/${P}${n}.json`)]));
const near = (a, b, eps, msg) => assert.ok(Math.abs(a - b) <= eps, `${msg}: ${a}, expected ${b}`);

// The shared profiles, written out a second time on purpose: a change of the kit standard has to be made in both places.
const SEAM = [[-6.4, 0], [-6.4, 2.2], [-5.9, 2.6], [-5.5, 6.5], [-5.7, 11.6], [-6.4, 12.1], [-6.4, 14.2], [-6, 14.6], [-6, 16]];
const DECK_END = [[-7.2, 0], [-7.2, 13.6], [-8, 14.4], [-8, 18.5], [-6.8, 18.5], [-6.8, 15.86], [6.8, 15.86], [6.8, 18.5], [8, 18.5], [8, 14.4], [7.2, 13.6], [7.2, 0]];
const seamFace = levels => [...Array.from({length: levels}, (_, l) => SEAM.map(([y, z]) => [y, z + 16 * l])).flat(), [8, 0], [8, 16 * levels]];

const key = pts => [...new Set(pts.map(p => p.map(v => (Math.round(v * 1000) / 1000 + 0).toFixed(3)).join(',')))].sort();
// asset vertices -> world: turn by deg about z, then move
const place = (pts, deg, [tx, ty, tz]) => {
  const c = Math.round(Math.cos(deg * Math.PI / 180)), s = Math.round(Math.sin(deg * Math.PI / 180));
  return pts.map(([x, y, z]) => [x * c - y * s + tx, x * s + y * c + ty, z + tz]);
};
const face = (name, id) => {
  const f = specs[name].fit.joiningFaceVertices?.[id];
  assert.ok(Array.isArray(f) && f.length, `${name}: no recorded vertices for face ${id}`);
  return f;
};

test('all twelve ids are complete: spec, sidecar and source', () => {
  const have = fs.readdirSync(path.join(root, 'assets', 'specs')).filter(f => f.startsWith(P)).map(f => f.slice(P.length, -5)).sort();
  assert.deepEqual(have, [...names].sort());
  for (const n of names) {
    const s = specs[n], side = read(`assets/catalog/models/${P}${n}.json`);
    assert.equal(s.id, P + n);
    assert.equal(side.id, P + n);
    assert.equal(side.category, categories[n], n);
    assert.deepEqual(side.realms, ['dwarf'], n);
    assert.deepEqual(side.ids, [], `${n} must not claim a Roblox id`);
    assert.ok(side.placement?.ground && side.placement.goesWith.length, n);
    for (const other of side.placement.goesWith) assert.ok(fs.existsSync(path.join(root, `assets/catalog/models/${other}.json`)), `${n} goesWith ${other}`);
    assert.match(side.notes, /Not uploaded, not imported/, n);
    assert.ok(fs.existsSync(path.join(root, s.source)), s.source);
  }
});

test('at most 3000 triangles per mesh, below 64 studs per axis, glowing parts in a separate _Neon mesh', () => {
  for (const n of names) {
    const s = specs[n];
    assert.ok(s.modules.length >= 1 && s.maxTrianglesPerMesh === 3000, n);
    for (const m of s.modules) assert.ok(m.triangles > 0 && m.triangles <= 3000, `${m.name}: ${m.triangles}`);
    assert.equal(s.modules[0].name, P + n);
    assert.equal(s.modules.some(m => m.name === `${P}${n}_Neon` && m.role === 'neon'), glowing.includes(n), `${n} neon mesh`);
    s.dimensions.forEach(d => assert.ok(d > 0 && d < 64, `${n}: ${d}`));
    assert.ok(s.collision.proxies.length, `${n}: no collision proxies`);
    if (n !== 'cliff-cap-snow') near(s.boundsStuds.min[2], 0, 1e-3, `${n} stands on z = 0`);
  }
});

test('fit numbers: grid sizes of the measured meshes', () => {
  const exact = {
    'cliff-wall-a': [[-16, -8, 0], [16, 8, 16]], 'cliff-corner-out': [[-8, -8, 0], [8, 8, 16]], 'cliff-hall-gate': [[-16, -8, 0], [16, 8, 32]], 'tile-paving': [[-4, -4, 0], [4, 4, 0.5]],
  };
  for (const [n, [lo, hi]] of Object.entries(exact)) for (let i = 0; i < 3; i++) {
    near(specs[n].boundsStuds.min[i], lo[i], 0.011, `${n} min ${i}`);
    near(specs[n].boundsStuds.max[i], hi[i], 0.011, `${n} max ${i}`);
  }
  for (const [n, half] of [['viaduct-span', 16], ['viaduct-pier', 8]]) {
    near(specs[n].boundsStuds.min[0], -half, 1e-3, n);
    near(specs[n].boundsStuds.max[0], half, 1e-3, n);
    assert.deepEqual([specs[n].fit.deckTopZ, specs[n].fit.deckWidth, specs[n].fit.parapetHeight], [16, 16, 3], n);
  }
  const cap = specs['cliff-cap-snow'].boundsStuds;
  assert.ok(cap.min[0] === -8 && cap.max[0] === 8 && cap.max[1] === 8 && cap.min[1] < -6.4 && cap.min[1] >= -8, 'cap covers the cell and overhangs the seam');
  assert.ok(cap.max[2] > 1.5 && cap.max[2] < 3.2 && cap.min[2] < 0, 'cap is about two studs thick with a hanging lip');
  const rail = specs['rail-straight'], cart = specs['ore-cart'];
  assert.ok(rail.boundsStuds.min[1] === -8 && rail.boundsStuds.max[1] === 8, 'rail fills the 16 stud cell');
  assert.equal(rail.fit.gauge, 4);
  assert.equal(cart.fit.gauge, rail.fit.gauge);
  assert.equal(cart.fit.standsOnRailZ, rail.fit.railTopZ);
  near(rail.boundsStuds.max[2], rail.fit.railTopZ, 1e-3, 'rail top');
});

test('one seam profile on every cliff piece', () => {
  const pieces = [['cliff-wall-a', 'x-', 1], ['cliff-wall-a', 'x+', 1], ['cliff-corner-out', 'x-', 1], ['cliff-hall-gate', 'x-', 2], ['cliff-hall-gate', 'x+', 2]];
  for (const [n, f, levels] of pieces) assert.deepEqual(key(face(n, f).map(([, y, z]) => [y, z])), key(seamFace(levels)), `${n} ${f}`);
  // the second joining face of the corner is the same profile, turned by 90 degrees
  assert.deepEqual(key(face('cliff-corner-out', 'y+').map(([x, , z]) => [-x, z])), key(seamFace(1)), 'corner y+');
});

test('assembled cliff chain closes without gap or step', () => {
  const touch = (a, b, msg) => assert.deepEqual(key(a), key(b), msg);
  // wall - wall - corner in a row, a wall turned by 90 degrees behind the corner
  touch(place(face('cliff-wall-a', 'x+'), 0, [0, 0, 0]), place(face('cliff-wall-a', 'x-'), 0, [32, 0, 0]), 'wall to wall');
  touch(place(face('cliff-wall-a', 'x+'), 0, [32, 0, 0]), place(face('cliff-corner-out', 'x-'), 0, [56, 0, 0]), 'wall to corner');
  touch(place(face('cliff-corner-out', 'y+'), 0, [56, 0, 0]), place(face('cliff-wall-a', 'x-'), 90, [56, 24, 0]), 'corner to turned wall');
  // the left end of a row uses the same corner turned by -90 degrees
  touch(place(face('cliff-wall-a', 'x-'), 0, [0, 0, 0]), place(face('cliff-corner-out', 'y+'), -90, [-24, 0, 0]), 'left corner to wall');
  touch(place(face('cliff-corner-out', 'x-'), -90, [-24, 0, 0]), place(face('cliff-wall-a', 'x+'), -90, [-24, 24, 0]), 'left corner to turned wall');
  // two stacked walls beside the two-level gate
  const stack = [...place(face('cliff-wall-a', 'x+'), 0, [-32, 0, 0]), ...place(face('cliff-wall-a', 'x+'), 0, [-32, 0, 16])];
  const back = ([, y, z]) => y === 8 && z === 16;             // inner back corner of the stack lies on the straight back edge of the gate
  touch(stack.filter(v => !back(v)), place(face('cliff-hall-gate', 'x-'), 0, [0, 0, 0]), 'stack to gate');
});

test('viaduct pieces share one end section and chain', () => {
  for (const n of ['viaduct-span', 'viaduct-pier']) for (const f of ['x-', 'x+']) assert.deepEqual(key(face(n, f).map(([, y, z]) => [y, z])), key(DECK_END), `${n} ${f}`);
  assert.deepEqual(key(place(face('viaduct-pier', 'x+'), 0, [0, 0, 0])), key(place(face('viaduct-span', 'x-'), 0, [24, 0, 0])));
  assert.deepEqual(key(place(face('viaduct-span', 'x+'), 0, [24, 0, 0])), key(place(face('viaduct-pier', 'x-'), 0, [48, 0, 0])));
});

// ---- collision proxies
const sub = (a, b) => a.map((v, i) => v - b[i]);
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a, b) => a.reduce((s, v, i) => s + v * b[i], 0);
function hullPlanes(v) {
  const out = [];
  for (let i = 0; i < v.length; i++) for (let j = i + 1; j < v.length; j++) for (let k = j + 1; k < v.length; k++) {
    let n = cross(sub(v[j], v[i]), sub(v[k], v[i]));
    const len = Math.hypot(...n);
    if (len < 1e-9) continue;
    n = n.map(q => q / len);
    const d = v.map(q => dot(n, sub(q, v[i])));
    if (d.every(q => q <= 1e-6)) out.push([n, v[i]]);
    else if (d.every(q => q >= -1e-6)) out.push([n.map(q => -q), v[i]]);
  }
  assert.ok(out.length >= 4, 'hull is flat');
  return out;
}
const solids = n => specs[n].collision.proxies.map(p => {
  assert.ok(['Box', 'Hull'].includes(p.fidelity) && p.sizeStuds.every(v => v > 0), `${n} ${p.name}`);
  if (p.fidelity === 'Box') return q => q.every((v, i) => Math.abs(v - p.centerStuds[i]) < p.sizeStuds[i] / 2 - 1e-6);
  const planes = hullPlanes(p.verticesStuds);
  return q => planes.every(([m, a]) => dot(m, sub(q, a)) < -1e-6);
});
const hit = (list, q) => list.some(f => f(q));

test('gate opening: 14 wide, 18 high, checked on the mesh and free of collision over the whole depth', () => {
  const o = specs['cliff-hall-gate'].fit.opening, col = solids('cliff-hall-gate');
  assert.deepEqual([o.width, o.height, o.springingZ, o.meshChecked], [14, 18, 11, true]);
  for (let y = -8; y <= 8; y += 0.5) for (let x = -6.9; x <= 6.91; x += 0.3) for (let z = 0.1; z < 17.8; z += 0.3) {
    if (z > 11 && Math.hypot(x, z - 11) > 6.75) continue;
    assert.ok(!hit(col, [x, y, z]), `blocked at ${[x, y, z]}`);
  }
  for (const q of [[-10, 0, 5], [10, 0, 5], [0, 0, 20], [6.6, -5, 17]]) assert.ok(hit(col, q), `no collision at ${q}`);
});

test('viaduct: closed deck at z 16, free arch', () => {
  const col = solids('viaduct-span'), {width, height} = specs['viaduct-span'].fit.archClear;
  assert.deepEqual([width, height], [26, 12.6]);
  for (let x = -15.5; x <= 15.5; x += 0.5) {
    for (let y = -6.5; y <= 6.5; y += 1) assert.ok(hit(col, [x, y, 15.9]) && !hit(col, [x, y, 16.1]), `deck at ${x} ${y}`);
    for (let z = 0.1; z < 12.4; z += 0.3) if (Math.hypot(x / 13, Math.max(0, z - 2.6) / 10) < 0.96) assert.ok(!hit(col, [x, 0, z]), `arch blocked at ${x} ${z}`);
  }
});

test('stairs: rise 16 over run 32, one smooth ramp between the cheeks', () => {
  const s = specs['stairs-carved'], f = s.fit, col = solids('stairs-carved');
  assert.deepEqual([f.W, f.rise, f.run, f.steps], [16, 16, 32, 16]);
  near(f.slopeDeg, Math.atan2(f.rise, f.run) * 180 / Math.PI, 0.01, 'slope');
  near(s.boundsStuds.max[1], 16, 0.011, 'top edge');
  assert.ok(s.collision.proxies.some(p => p.name === 'COL ramp' && p.fidelity === 'Hull'));
  for (const x of [-6, 0, 6]) for (let y = -15.75; y < 16; y += 0.25) {
    const surface = (y + 16) / 2;
    assert.ok(hit(col, [x, y, surface - 0.05]) && !hit(col, [x, y, surface + 0.05]), `ramp at ${x} ${y}`);
  }
  assert.ok(hit(col, [7, 0, 10.5]), 'cheek walls stand above the flight');
});
