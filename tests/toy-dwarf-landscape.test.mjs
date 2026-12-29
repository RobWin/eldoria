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
  'cliff-wall-b': 'terrain', 'cliff-wall-c': 'terrain', 'cliff-corner-in': 'terrain', 'cliff-end-l': 'terrain', 'cliff-end-r': 'terrain', 'cliff-window': 'structure', 'cliff-rune': 'structure',
  'cliff-mine-gate': 'structure', 'viaduct-end': 'structure', 'stairs-landing': 'structure', 'tile-rock': 'terrain', 'tile-snow': 'terrain', 'rail-curve': 'structure', crane: 'structure',
  'ore-iron': 'rock', 'ore-gold': 'rock', 'ore-crystal-amber': 'rock', 'rock-snow-small': 'rock', 'rock-snow-large': 'rock',
  'statue-guardian': 'structure', brazier: 'prop', 'lamp-post': 'prop', 'pillar-base': 'structure', 'pillar-shaft': 'structure', 'pillar-capital': 'structure', 'parapet-straight': 'structure',
  'parapet-corner': 'structure', 'face-relief': 'structure', 'rockwall-a': 'terrain', 'rockwall-b': 'terrain', 'rock-door-frame': 'structure',
};
const names = Object.keys(categories);
const glowing = ['cliff-wall-a', 'cliff-corner-out', 'cliff-hall-gate', 'viaduct-span', 'viaduct-pier', 'stairs-carved', 'ore-cart', 'ore-crystal-blue',
  'cliff-corner-in', 'cliff-end-l', 'cliff-end-r', 'cliff-window', 'cliff-rune', 'cliff-mine-gate', 'viaduct-end', 'stairs-landing', 'ore-crystal-amber',
  'brazier', 'lamp-post', 'face-relief', 'rock-door-frame'];
// the 31 modules of the uploaded bundle come from the generated manifest, not from a second list
const uploaded = new Set([...fs.readFileSync(path.join(root, 'tools/studio/vr_kit_manifest_toydwarf.luau'), 'utf8').matchAll(/module = "([^"]+)"/g)].map(m => m[1].slice(P.length)));
const BUNDLE = '125069674205374';
// the second bundle has no manifest in the repo (assets/catalog/roblox-kit-bundle-ids.md); the seven modules are named here on purpose
const BUNDLE2 = '80912143831897';
const uploaded2 = new Set(['statue-guardian', 'pillar-base', 'pillar-shaft', 'pillar-capital', 'rockwall-a', 'rockwall-b', 'rock-door-frame']);
// bundle 3 has a generated manifest again
const uploaded3 = new Set([...fs.readFileSync(path.join(root, 'tools/studio/vr_kit_manifest_toydwarf3.luau'), 'utf8').matchAll(/module = "([^"]+)"/g)].map(m => m[1].slice(P.length)));
const BUNDLE3 = '93305345857058';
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

test('all 43 ids are complete: spec, sidecar and source', () => {
  const have = fs.readdirSync(path.join(root, 'assets', 'specs')).filter(f => f.startsWith(P)).map(f => f.slice(P.length, -5)).sort();
  assert.deepEqual(have, [...names].sort());
  assert.equal(names.length, 43);
  assert.equal(uploaded.size, 31);
  assert.deepEqual([...uploaded3].sort(), ['brazier', 'face-relief', 'lamp-post', 'parapet-corner', 'parapet-straight']);
  for (const u of uploaded) assert.ok(names.includes(u), u);
  assert.ok(fs.readFileSync(path.join(root, 'assets/catalog/roblox-kit-bundle-ids.md'), 'utf8').includes(`| ${BUNDLE3} |`), 'bundle 3 is in the id table');
  for (const n of names) {
    const s = specs[n], side = read(`assets/catalog/models/${P}${n}.json`);
    assert.equal(s.id, P + n);
    assert.equal(side.id, P + n);
    assert.equal(side.category, categories[n], n);
    assert.deepEqual(side.realms, ['dwarf'], n);
    assert.deepEqual(side.ids, [], `${n} must not claim a Roblox id`);
    assert.ok(side.placement?.ground && side.placement.goesWith.length, n);
    for (const other of side.placement.goesWith) assert.ok(fs.existsSync(path.join(root, `assets/catalog/models/${other}.json`)), `${n} goesWith ${other}`);
    assert.doesNotMatch(side.summary, /\bstuds?\b|\bgauge \d|\d x \d|\bz \d/, `${n}: sizes belong in the spec`);
    assert.equal([uploaded, uploaded2, uploaded3].filter(b => b.has(n)).length, 1, `${n} is in exactly one bundle`);
    if (uploaded2.has(n)) {
      assert.match(s.textures.studioStatus, /^uploaded in bundle 2, placed in a local test place only; vertex-colour use in Studio unverified$/, n);
      assert.match(s.approval, /^uploaded in bundle 2, placed by hand in a local test place only - collision only spot-checked$/, n);
      assert.match(side.notes, new RegExp(`Uploaded 2026-12-28 in bundle eldoria-kit-toydwarf2-1 \\(asset ${BUNDLE2}\\); placed by hand in a local test place only`), n);
      assert.ok(!side.notes.includes('Not uploaded'), n);
    } else if (uploaded.has(n)) {
      assert.match(s.textures.studioStatus, /^uploaded in bundle, not placed; vertex-colour use in Studio unverified$/, n);
      assert.match(s.approval, /^uploaded in bundle, not placed - not checked in Roblox Studio$/, n);
      assert.match(side.notes, new RegExp(`Uploaded in bundle ${BUNDLE} .*not placed, not verified in Studio`), n);
      assert.ok(!side.notes.includes('Not uploaded'), n);
    } else {
      assert.equal(s.textures.studioStatus, 'uploaded in bundle 3, loaded in a local scratch place only; no systematic colour check in Studio', n);
      assert.equal(s.approval, 'uploaded in bundle 3, loaded in a local scratch place only - no collision in Roblox, not walk-tested', n);
      assert.match(side.notes, new RegExp(`Uploaded 2026-12-29 in bundle eldoria-kit-toydwarf3-1 \\(asset ${BUNDLE3}\\); .*no collision in Roblox, not walk-tested`), n);
      assert.ok(!side.notes.includes('Not uploaded'), n);
    }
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
    'cliff-wall-b': [[-16, -8, 0], [16, 8, 16]], 'cliff-wall-c': [[-8, -8, 0], [8, 8, 16]], 'cliff-corner-in': [[-8, -8, 0], [8, 8, 16]], 'cliff-end-l': [[-8, -8, 0], [8, 8, 16]], 'cliff-end-r': [[-8, -8, 0], [8, 8, 16]],
    'tile-rock': [[-4, -4, 0], [4, 4, 0.5]], 'tile-snow': [[-4, -4, 0], [4, 4, 0.5]],
    'face-relief': [[-16, -8, 0], [16, 8, 32]], 'rockwall-a': [[-16, -8, 0], [16, 8, 16]], 'rockwall-b': [[-8, -8, 0], [8, 8, 16]], 'rock-door-frame': [[-8, -8, 0], [8, 8, 32]],
    'pillar-base': [[-6, -6, 0], [6, 6, 4]], 'pillar-capital': [[-6, -6, 0], [6, 6, 4]],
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
  assert.ok(cap.max[1] === 8 && cap.min[1] < -6.4 && cap.min[1] >= -8, 'cap covers the cell and overhangs the seam');
  assert.ok(cap.min[0] < -8.3 && cap.min[0] >= -9.1 && cap.max[0] > 8.3 && cap.max[0] <= 9.1, 'only the side lips reach beyond the cell, by less than 1.1 studs');
  assert.ok(cap.max[2] > 1.5 && cap.max[2] < 3.2 && cap.min[2] < 0, 'cap is about two studs thick with a hanging lip');
  const rail = specs['rail-straight'], cart = specs['ore-cart'];
  assert.ok(rail.boundsStuds.min[1] === -8 && rail.boundsStuds.max[1] === 8, 'rail fills the 16 stud cell');
  assert.equal(rail.fit.gauge, 4);
  assert.equal(cart.fit.gauge, rail.fit.gauge);
  for (const n of ['rail-curve', 'cliff-mine-gate']) assert.equal(specs[n].fit.gauge, rail.fit.gauge, n);
  for (const n of ['cliff-window', 'cliff-rune', 'cliff-mine-gate', 'stairs-landing']) {      // inside the cell, never deeper than it
    const {min, max} = specs[n].boundsStuds, half = specs[n].fit.W / 2;
    near(min[0], -half, 0.011, n); near(max[0], half, 0.011, n); near(max[1], 8, 0.011, n);
    assert.ok(min[1] >= -8.011, `${n} leaves its cell: ${min[1]}`);
  }
  assert.equal(cart.fit.standsOnRailZ, rail.fit.railTopZ);
  near(rail.boundsStuds.max[2], rail.fit.railTopZ, 1e-3, 'rail top');
});

test('snow caps chain: same end section at exactly x = -8 and +8, side lips hidden inside the next cap and cliff', () => {
  const f = specs['cliff-cap-snow'].fit, {outlineStuds: section, wallFront: [frontY, topZ]} = f.endSection;
  assert.deepEqual([frontY, topZ], [SEAM.at(-1)[0], 0]);
  for (const [id, x] of [['x-', -8], ['x+', 8]]) assert.deepEqual(key(f.endSection[id]), key(section.map(([y, z]) => [x, y, z])), `end ${id}`);
  for (const step of [16, 32]) assert.deepEqual(key(place(f.endSection['x+'], 0, [step - 16, 0, 16])), key(place(f.endSection['x-'], 0, [step, 0, 16])), 'cap to cap');
  // a lip point is hidden in a row if it lies in the section of the next cap or behind the wall front below it
  for (const [id, side] of [['x-', -1], ['x+', 1]]) {
    const lip = f.sideLips[id];
    assert.ok(lip.length > 40 && lip.some(([, , z]) => z < -1), `${id}: no hanging lip`);
    for (const [x, y, z] of lip) {
      assert.ok(x * side > 8 && x * side < 9.1, `${id}: ${x}`);
      assert.ok(inside(section, y, z) || (y > frontY && z <= topZ), `${id}: lip point ${[x, y, z]} would show inside a row`);
    }
  }
});

test('one seam profile on every cliff piece', () => {
  const pieces = [['cliff-wall-a', 'x-', 1], ['cliff-wall-a', 'x+', 1], ['cliff-corner-out', 'x-', 1], ['cliff-hall-gate', 'x-', 2], ['cliff-hall-gate', 'x+', 2],
    ['cliff-wall-b', 'x-', 1], ['cliff-wall-b', 'x+', 1], ['cliff-wall-c', 'x-', 1], ['cliff-wall-c', 'x+', 1], ['cliff-corner-in', 'x-', 1], ['cliff-end-l', 'x+', 1], ['cliff-end-r', 'x-', 1],
    ['cliff-window', 'x-', 1], ['cliff-window', 'x+', 1], ['cliff-rune', 'x-', 1], ['cliff-rune', 'x+', 1], ['cliff-mine-gate', 'x-', 2], ['cliff-mine-gate', 'x+', 2],
    ['rockwall-a', 'x-', 1], ['rockwall-a', 'x+', 1], ['rockwall-b', 'x-', 1], ['rockwall-b', 'x+', 1], ['face-relief', 'x-', 2], ['face-relief', 'x+', 2], ['rock-door-frame', 'x-', 2], ['rock-door-frame', 'x+', 2]];
  for (const [n, f, levels] of pieces) assert.deepEqual(key(face(n, f).map(([, y, z]) => [y, z])), key(seamFace(levels)), `${n} ${f}`);
  // the second joining face of the corner is the same profile, turned by 90 degrees
  assert.deepEqual(key(face('cliff-corner-out', 'y+').map(([x, , z]) => [-x, z])), key(seamFace(1)), 'corner y+');
  // the inner corner has it at the front, looking to -x
  assert.deepEqual(key(face('cliff-corner-in', 'y-').map(([x, , z]) => [x, z])), key(seamFace(1)), 'inner corner y-');
  // no piece lists a joining face that is missing above, and the ends join at one side only
  const listed = pieces.map(([n, f]) => `${n} ${f}`).concat('cliff-corner-out y+', 'cliff-corner-in y-').sort();
  assert.deepEqual(names.flatMap(n => (specs[n].fit.seamFaces ?? []).map(f => `${n} ${f}`)).sort(), listed);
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
  touch(stack.filter(v => !back(v)), place(face('cliff-mine-gate', 'x-'), 0, [0, 0, 0]), 'stack to mine gate');
});

test('assembled row with the new cliff pieces: end - wall-b - wall-c - window - rune - inner corner - turned wall-b - end', () => {
  const row = [['cliff-end-l', 16], ['cliff-wall-b', 32], ['cliff-wall-c', 16], ['cliff-window', 16], ['cliff-rune', 16], ['cliff-corner-in', 16]];
  let x = 0, last = null;
  for (const [n, w] of row) {
    const at = [x + w / 2, 0, 0];
    if (last) assert.deepEqual(key(place(face(last[0], 'x+'), 0, last[1])), key(place(face(n, 'x-'), 0, at)), `${last[0]} to ${n}`);
    last = [n, at];
    x += w;
  }
  // the second wall comes forward to the viewer: turned by -90 degrees, 24 studs in front of the corner
  const [cx] = last[1], wall = [cx, -24, 0];
  assert.deepEqual(key(place(face('cliff-corner-in', 'y-'), 0, last[1])), key(place(face('cliff-wall-b', 'x-'), -90, wall)), 'inner corner to turned wall');
  assert.deepEqual(key(place(face('cliff-wall-b', 'x+'), -90, wall)), key(place(face('cliff-end-r', 'x-'), -90, [cx, -48, 0])), 'turned wall to right end');
  // one end cannot replace the other: turned by 180 degrees its profile lies on the wrong side
  assert.notDeepEqual(key(place(face('cliff-end-r', 'x-'), 180, [0, 0, 0])), key(place(face('cliff-end-l', 'x+'), 0, [0, 0, 0])), 'rotation does not mirror the seam');
  assert.deepEqual(key(face('cliff-end-r', 'x-').map(([a, b, c]) => [-a, b, c])), key(face('cliff-end-l', 'x+')), 'ends mirror each other');
});

test('rock walls, door frame and face relief chain with the existing walls', () => {
  // level 0: wall-b - rockwall-a - rockwall-b - window - end; every neighbour pair has to touch
  const row = [['cliff-end-l', 16], ['cliff-wall-b', 32], ['rockwall-a', 32], ['rockwall-b', 16], ['cliff-window', 16], ['rockwall-a', 32], ['rockwall-a', 32], ['cliff-corner-out', 16]];
  let x = 0, last = null;
  for (const [n, w] of row) {
    const at = [x + w / 2, 0, 0];
    if (last) assert.deepEqual(key(place(face(last[0], 'x+'), 0, last[1])), key(place(face(n, 'x-'), 0, at)), `${last[0]} to ${n}`);
    last = [n, at];
    x += w;
  }
  assert.deepEqual(key(place(face('cliff-corner-out', 'y+'), 0, last[1])), key(place(face('rockwall-b', 'x-'), 90, [last[1][0], 16, 0])), 'corner to turned rock wall');
  // the two-level pieces between stacks of one-level pieces; the inner back corner of a stack lies on the straight back edge
  const back = ([, y, z]) => y === 8 && z === 16;
  const stack = (names2, id, at) => names2.flatMap((n, level) => place(face(n, id), 0, [at, 0, 16 * level])).filter(v => !back(v));
  for (const [n, half] of [['rock-door-frame', 8], ['face-relief', 16]]) for (const [a, b] of [['rockwall-a', 'cliff-wall-a'], ['cliff-wall-b', 'rockwall-a']]) {
    assert.deepEqual(key(stack([a, b], 'x+', -half - 16)), key(face(n, 'x-')), `${a} under ${b} to ${n}`);
    assert.deepEqual(key(stack([a, b], 'x-', half + 16)), key(face(n, 'x+')), `${n} to ${a} under ${b}`);
  }
  assert.deepEqual(key(place(face('rock-door-frame', 'x+'), 0, [0, 0, 0])), key(place(face('face-relief', 'x-'), 0, [24, 0, 0])), 'door frame to face relief');
});

test('rock door: 10 x 14 free over the whole depth, two levels, closed beside and above it', () => {
  const s = specs['rock-door-frame'], o = s.fit.opening, col = solids('rock-door-frame');
  assert.deepEqual([o.width, o.height, o.meshChecked, s.fit.levels, s.fit.H], [10, 14, true, 2, 32]);
  assert.equal(s.collision.proxies.length, 3, 'two posts and the rock above');
  for (let y = -8; y <= 8; y += 0.5) for (let x = -4.95; x <= 4.96; x += 0.33) for (let z = 0.1; z < 13.95; z += 0.35) assert.ok(!hit(col, [x, y, z]), `blocked at ${[x, y, z]}`);
  for (const q of [[-6.5, 0, 5], [6.5, 0, 5], [0, 0, 14.5], [0, 0, 31], [5.1, -6, 13]]) assert.ok(hit(col, q), `no collision at ${q}`);
  assert.ok(s.fit.H - o.height > 2, 'the lintel is more than the rest of one level');
});

test('face relief: depth is cut into the wall, nothing stands in front of the cliff cell', () => {
  const s = specs['face-relief'], r = s.fit.recess;
  assert.ok(s.boundsStuds.min[1] >= -8, `${s.boundsStuds.min[1]}`);
  assert.ok(r.backY - s.boundsStuds.min[1] > 6 && r.backY < 8, 'at least 6 studs of depth, closed at the back');
  assert.ok(r.halfWidth < 16 && r.z[0] > 0 && r.z[1] < 32, 'the recess stays inside the seams');
  assert.ok(hit(solids('face-relief'), [0, -4, 16]), 'nobody can stand in the face');
});

// section of the hall pillar (x, y): 8 x 8 with cut corners of 1.2
const PILLAR = [[-2.8, -4], [2.8, -4], [4, -2.8], [4, 2.8], [2.8, 4], [-2.8, 4], [-4, 2.8], [-4, -2.8]];

test('hall pillar: base, shafts and capital stack without gap to 24, 32, 48, 56, 72 and 80', () => {
  const H = n => specs[n].fit.H;
  for (const [n, faces] of [['pillar-base', ['z+']], ['pillar-shaft', ['z-', 'z+']], ['pillar-capital', ['z-']]]) {
    assert.deepEqual(specs[n].fit.stackFaces, faces, n);
    for (const f of faces) assert.deepEqual(key(face(n, f)), key(PILLAR.map(([x, y]) => [x, y, f === 'z+' ? H(n) : 0])), `${n} ${f}`);
    near(specs[n].boundsStuds.min[2], 0, 1e-3, n); near(specs[n].boundsStuds.max[2], H(n), 1e-3, `${n}: nothing stands above its joint`);
  }
  assert.deepEqual([H('pillar-base'), H('pillar-shaft'), H('pillar-capital')], [4, 8, 4]);
  for (const [shafts, total] of [[2, 24], [3, 32], [5, 48], [6, 56], [8, 72], [9, 80]]) {
    let z = 0, last = null;
    for (const n of ['pillar-base', ...Array(shafts).fill('pillar-shaft'), 'pillar-capital']) {
      if (last) assert.deepEqual(key(place(face(last[0], 'z+'), 0, [0, 0, last[1]])), key(place(face(n, 'z-'), 0, [0, 0, z])), `${last[0]} to ${n} at ${z}`);
      last = [n, z];
      z += H(n);
    }
    assert.equal(z, total);
  }
});

const PARAPET = [[-6, 0], [-6, 2.6], [-4.7, 2.6], [-4.7, 0]];

test('parapets: on the cliff edge, same section, turn round the outer corner', () => {
  const [edgeY, edgeZ] = SEAM.at(-1);
  for (const n of ['parapet-straight', 'parapet-corner']) {
    assert.deepEqual([specs[n].fit.line.outerFaceY, specs[n].fit.sitsOnLevelZ, specs[n].fit.parapetHeight], [edgeY, edgeZ, specs['viaduct-span'].fit.parapetHeight], n);
    assert.match(specs[n].fit.snowCaps, /same cell/, n);
  }
  for (const f of ['x-', 'x+']) assert.deepEqual(key(face('parapet-straight', f).map(([, y, z]) => [y, z])), key(PARAPET), f);
  assert.deepEqual(key(face('parapet-corner', 'x-').map(([, y, z]) => [y, z])), key(PARAPET));
  assert.deepEqual(key(face('parapet-corner', 'y+').map(([x, , z]) => [-x, z])), key(PARAPET));
  const same = (a, b, msg) => assert.deepEqual(key(a), key(b), msg);
  same(place(face('parapet-straight', 'x+'), 0, [0, 0, 16]), place(face('parapet-straight', 'x-'), 0, [16, 0, 16]), 'straight to straight');
  same(place(face('parapet-straight', 'x+'), 0, [16, 0, 16]), place(face('parapet-corner', 'x-'), 0, [32, 0, 16]), 'straight to corner');
  same(place(face('parapet-corner', 'y+'), 0, [32, 0, 16]), place(face('parapet-straight', 'x-'), 90, [32, 16, 16]), 'corner to turned parapet');
  same(place(face('parapet-straight', 'x-'), 0, [0, 0, 16]), place(face('parapet-corner', 'y+'), -90, [-16, 0, 16]), 'left corner');
  // collision: closed line on the edge, the terrace behind it stays free
  const straight = solids('parapet-straight'), corner = solids('parapet-corner');
  for (let x = -7.9; x <= 7.9; x += 0.4) assert.ok(hit(straight, [x, -5.35, 2.5]) && !hit(straight, [x, -4, 1]), `straight at ${x}`);
  for (let a = -7.9; a <= 5.3; a += 0.4) assert.ok(hit(corner, [a, -5.35, 2.5]) && hit(corner, [5.35, -a, 2.5]), `corner at ${a}`);
  assert.ok(!hit(corner, [0, 0, 1]));
  // a snow cap would bury the wall, that is why both never share a cell
  assert.ok(specs['cliff-cap-snow'].boundsStuds.max[2] > PARAPET[1][1]);
});

test('lamp post closes the gap of two parapets at an inner corner', () => {
  const s = specs['lamp-post'], [x, y, z] = s.fit.innerParapetCorner.at, half = s.fit.footWidth / 2;
  assert.deepEqual([x - half, y - half, z], [-8, -8, 16], 'from the end of one parapet to the end of the other');
  assert.ok(x + half >= -4.7 && y + half >= -4.7, 'as deep as the parapets are thick');
  const foot = s.collision.proxies.find(p => p.name === 'COL foot');
  assert.ok(foot.sizeStuds[0] === s.fit.footWidth && foot.sizeStuds[2] >= specs['parapet-straight'].fit.parapetHeight);
});

test('statue: three levels high on a one-cell plinth, collision covers the figure', () => {
  const s = specs['statue-guardian'], {min, max} = s.boundsStuds, col = solids('statue-guardian');
  assert.deepEqual([s.fit.H, s.fit.plinth.W, s.fit.plinth.depth, s.fit.plinth.H], [48, 16, 16, 8]);
  near(max[2], 48, 0.011, 'height'); near(max[1], 8, 0.011, 'rear edge of the plinth');
  assert.ok(min[0] > -14 && max[0] < 14 && min[1] > -8.5, 'only shoulders and hammer reach beyond the plinth');
  for (const q of [[0, 0, 4], [0, 0, 15], [0, 0, 28], [-10, 0, 28], [0, 0, 44], [9.3, -5.4, 36]]) assert.ok(hit(col, q), `no collision at ${q}`);
});

test('the kit document lists a state for every module of the old dwarf kits and every id of this kit', () => {
  const doc = fs.readFileSync(path.join(root, 'docs', 'TOY-DWARF-LANDSCAPE-KIT.md'), 'utf8');
  const old = fs.readdirSync(path.join(root, 'assets', 'catalog', 'models')).map(f => f.replace(/\.json$/, '')).filter(f => /^env-dwarf(kit|house)-/.test(f));
  assert.equal(old.length, 44);
  for (const id of old) {
    const row = doc.split(/\r?\n/).filter(l => l.startsWith(`| \`${id}\` |`));
    assert.equal(row.length, 1, id);
    const [, , state, next] = row[0].split('|').map(c => c.trim());
    assert.ok(['successor model built', 'sibling session', 'no successor yet'].includes(state), `${id}: ${state}`);
    if (state === 'successor model built') for (const m of [...next.matchAll(/`([a-z][a-z0-9-]+)`/g)].map(q => q[1])) assert.ok(names.includes(m), `${id}: unknown successor ${m}`);
  }
  const modules = doc.split('## Fit rules')[0];
  for (const n of names) assert.ok(modules.includes(`\`${n}\``), `${n} is missing in the module table`);
});

test('viaduct pieces share one end section and chain', () => {
  for (const n of ['viaduct-span', 'viaduct-pier']) for (const f of ['x-', 'x+']) assert.deepEqual(key(face(n, f).map(([, y, z]) => [y, z])), key(DECK_END), `${n} ${f}`);
  assert.deepEqual(key(place(face('viaduct-pier', 'x+'), 0, [0, 0, 0])), key(place(face('viaduct-span', 'x-'), 0, [24, 0, 0])));
  assert.deepEqual(key(place(face('viaduct-span', 'x+'), 0, [24, 0, 0])), key(place(face('viaduct-pier', 'x-'), 0, [48, 0, 0])));
});

test('viaduct end: joins the viaduct and meets the cliff top edge flush at z 16', () => {
  const end = specs['viaduct-end'], edge = end.fit.cliffEdge;
  assert.deepEqual(key(face('viaduct-end', 'x-').map(([, y, z]) => [y, z])), key(DECK_END));
  for (const n of ['viaduct-span', 'viaduct-pier']) {
    const half = specs[n].fit.L / 2;
    assert.deepEqual(key(place(face(n, 'x+'), 0, [0, 0, 0])), key(place(face('viaduct-end', 'x-'), 0, [half + 1, 0, 0])), n);
  }
  // cliff unturned at the origin on the gorge floor: the viaduct runs along +y, its last cell ends at y = -8
  const [topY, topZ] = SEAM.at(-1), world = place(edge.verticesStuds, 90, [0, -7, 0]);
  assert.deepEqual([topY, topZ], [-6, 16]);
  for (const [, y, z] of world) { near(y, topY, 1e-3, 'deck edge on the cliff edge'); near(z, topZ, 1e-3, 'deck height on cliff height'); }
  const xs = world.map(v => v[0]);
  near(Math.min(...xs), -6.75, 1e-3, 'deck width'); near(Math.max(...xs), 6.75, 1e-3, 'deck width');
  assert.deepEqual(key(place(face('viaduct-end', 'x-'), 90, [0, -7, 0])), key(place(face('viaduct-span', 'x+'), 90, [0, -24, 0])), 'span to end');
  for (const [, y] of place(face('viaduct-end', 'x-'), 90, [0, -7, 0])) near(y, -8, 1e-3, 'viaduct cell edge');
  // nothing reaches behind the cliff edge, so no face lies on the cliff top
  near(end.boundsStuds.max[0], 1, 1e-3, 'end at the cliff edge');
  assert.match(end.fit.noSnowCapBehind, /leave out cliff-cap-snow/);
  const col = solids('viaduct-end');
  for (let y = -6; y <= 6; y += 0.5) for (const x of [-0.9, 0, 0.9]) assert.ok(hit(col, [x, y, 15.9]) && !hit(col, [x, y, 16.1]), `walkway at ${x} ${y}`);
});

// rail end section (across, z): ballast bed, foot, web and head of both rails
const RAIL_END = [...[-1, 1].flatMap(s => [[3.7 * s, 0], [3.1 * s, 0.32]]),
  ...[-2, 2].flatMap(c => [-1, 1].flatMap(m => [[0.34, 0.76], [0.34, 0.86], [0.13, 0.86], [0.13, 0.96], [0.24, 0.94], [0.24, 1.1]].map(([a, z]) => [c + a * m, z])))];

test('rail pieces share one end section; straight and curve chain to a closed loop', () => {
  for (const [n, f] of [['rail-straight', 'y-'], ['rail-straight', 'y+'], ['rail-curve', 'y-']]) assert.deepEqual(key(face(n, f).map(([x, , z]) => [x, z])), key(RAIL_END), `${n} ${f}`);
  assert.deepEqual(key(face('rail-curve', 'x+').map(([, y, z]) => [y, z])), key(RAIL_END), 'rail-curve x+');
  // clockwise loop on the 16 stud grid: each entry is [piece, turn, cell, entry face, exit face]
  const loop = [['rail-straight', 0, [0, 0, 0], 'y-', 'y+'], ['rail-curve', 0, [0, 16, 0], 'y-', 'x+'], ['rail-straight', -90, [16, 16, 0], 'y-', 'y+'], ['rail-curve', -90, [32, 16, 0], 'y-', 'x+'],
    ['rail-straight', 180, [32, 0, 0], 'y-', 'y+'], ['rail-curve', 180, [32, -16, 0], 'y-', 'x+'], ['rail-straight', 90, [16, -16, 0], 'y-', 'y+'], ['rail-curve', 90, [0, -16, 0], 'y-', 'x+']];
  loop.forEach(([n, deg, at, , exit], i) => {
    const [m, deg2, at2, entry] = loop[(i + 1) % loop.length];
    assert.deepEqual(key(place(face(n, exit), deg, at)), key(place(face(m, entry), deg2, at2)), `piece ${i} ${n} to ${m}`);
  });
});

test('stairs, landing and a second flight meet flush', () => {
  const l = specs['stairs-landing'], st = specs['stairs-carved'].fit;
  assert.deepEqual([l.fit.topZ, l.fit.W, l.fit.openSides, l.fit.parapetSides], [st.rise, st.W, ['y-', 'x+'], ['x-', 'y+']]);
  near(l.boundsStuds.min[1], -8, 0.011, 'front edge');
  const col = solids('stairs-landing');
  for (let a = -5.9; a <= 5.9; a += 0.59) {
    for (const q of [[a, -7.9], [7.9, a], [a, a]]) assert.ok(hit(col, [...q, 15.9]) && !hit(col, [...q, 16.1]), `open side at ${q}`);
    assert.ok(hit(col, [-7.5, a, 17]) && hit(col, [a, 7.5, 17]), 'parapets');
  }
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
const solids = (n, without = []) => specs[n].collision.proxies.filter(p => !without.includes(p.name)).map(p => solid(p, n));
const solid = (p, n) => {
  assert.ok(['Box', 'Hull'].includes(p.fidelity) && p.sizeStuds.every(v => v > 0), `${n} ${p.name}`);
  if (p.fidelity === 'Box') return q => q.every((v, i) => Math.abs(v - p.centerStuds[i]) < p.sizeStuds[i] / 2 - 1e-6);
  const planes = hullPlanes(p.verticesStuds);
  return q => planes.every(([m, a]) => dot(m, sub(q, a)) < -1e-6);
};
const hit = (list, q) => list.some(f => f(q));

test('gate opening: 14 wide, 18 high, checked on the mesh and free of collision over the whole depth', () => {
  const o = specs['cliff-hall-gate'].fit.opening, col = solids('cliff-hall-gate', ['COL doors']);     // only the removable door proxy is left out
  assert.deepEqual([o.width, o.height, o.springingZ, o.meshChecked], [14, 18, 11, true]);
  for (let y = -8; y <= 8; y += 0.5) for (let x = -6.9; x <= 6.91; x += 0.3) for (let z = 0.1; z < 17.8; z += 0.3) {
    if (z > 11 && Math.hypot(x, z - 11) > 6.75) continue;
    assert.ok(!hit(col, [x, y, z]), `blocked at ${[x, y, z]}`);
  }
  for (const q of [[-10, 0, 5], [10, 0, 5], [0, 0, 20], [6.6, -5, 17]]) assert.ok(hit(col, q), `no collision at ${q}`);
});

test('mine gate: two levels, 12 x 11 free over the whole depth, port numbers of the mountains kit', () => {
  const f = specs['cliff-mine-gate'].fit, o = f.opening, t = f.tunnelPort, col = solids('cliff-mine-gate');
  assert.deepEqual([o.width, o.height, o.betweenPostsStuds, o.meshChecked, f.levels, f.H], [12, 11, 13.2, true, 2, 32]);
  assert.match(f.occupiesLevels, /two cliff levels/);
  assert.deepEqual([t.portWidth, t.portHeight, t.floorZInTunnelPiece, t.passageWidth, t.passageHeight, t.betweenPosts, t.gauge, t.railTopAboveFloor], [16, 16, 2, 12, 11, 13.2, 4, 0.45]);
  for (let y = -8; y <= 8; y += 0.5) for (let x = -6.55; x <= 6.56; x += 0.3) for (let z = 0.1; z < 14.3; z += 0.4) assert.ok(!hit(col, [x, y, z]), `blocked at ${[x, y, z]}`);
  for (let x = -7.9; x <= 7.9; x += 0.79) for (let z = 0.1; z < 15.9; z += 0.79) assert.ok(!hit(col, [x, 7.9, z]), `tunnel port blocked at ${x} ${z}`);
  for (const q of [[-10, 0, 5], [10, 0, 5], [0, 0, 17], [7.5, -7, 5], [0, -7, 15]]) assert.ok(hit(col, q), `no collision at ${q}`);
  // the loaded cart on the track fits through
  const cart = specs['ore-cart'];
  assert.ok(Math.max(cart.boundsStuds.max[0], -cart.boundsStuds.min[0]) < o.width / 2 && cart.boundsStuds.max[2] + specs['rail-straight'].fit.railTopZ < o.height);
});

test('gate doors: closed by default, close the arch, and the removable proxy blocks the way', () => {
  const s = specs['cliff-hall-gate'], d = s.fit.doors, full = solids('cliff-hall-gate');
  assert.equal(d.default, 'closed');
  assert.deepEqual(d.leaves.map(l => l.mesh), [`${P}cliff-hall-gate_door-l`, `${P}cliff-hall-gate_door-r`]);
  for (const l of d.leaves) assert.ok(s.modules.some(m => m.name === l.mesh && m.role === 'door leaf'), l.mesh);
  assert.deepEqual(s.collision.proxies.filter(p => p.removable).map(p => p.name), [d.collisionProxy]);
  const block = solid(s.collision.proxies.find(p => p.name === d.collisionProxy), 'doors'), stone = d.obstacles.map(o => solid(o, 'obstacle'));
  const y = (d.leaves[0].yRangeStuds[0] + d.leaves[0].yRangeStuds[1]) / 2;
  let gaps = 0, open = 0;
  for (let x = -6.95; x <= 6.951; x += 0.05) for (let z = 0.05; z < 18; z += 0.05) {
    if (z > 11 && Math.hypot(x, z - 11) > 6.95) continue;
    open++;
    assert.ok(full.some(f => f([x, -3.65, z])) && block([x, -3.65, z]), `closed gate is passable at ${x} ${z}`);
    if (!d.leaves.some(l => inside(l.outlineStuds, x, z))) { gaps++; assert.ok(z <= d.gapToFloorStuds + 1e-9 || Math.abs(x) <= d.gapToArchStuds + 1e-9, `hole in the doors at ${x} ${z}`); }
  }
  assert.ok(gaps / open < 0.012, `${gaps} of ${open} points are open`);
  // no overlap with the arch, and stone right behind the outer edge
  for (const l of d.leaves) for (const [x, z] of l.outlineStuds) {
    assert.ok(!hit(stone, [x, y, z]), `leaf corner ${x} ${z} is inside the arch`);
    if (Math.abs(x) < 0.1 || z < 0.2) continue;
    const f = z > 11 ? 0.08 / Math.hypot(x, z - 11) : 0.08 / Math.abs(x);
    assert.ok(hit(stone, [x * (1 + f), y, z > 11 ? 11 + (z - 11) * (1 + f) : z - 0.01]), `gap beside the leaf at ${x} ${z}`);
  }
});

const inside = (poly, x, z) => {
  let c = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const [xi, zi] = poly[i], [xj, zj] = poly[j];
    if (zi > z !== zj > z && x < (xj - xi) * (z - zi) / (zj - zi) + xi) c = !c;
  }
  return c;
};

test('gate doors swing freely from closed to open and then leave 14 studs', () => {
  const d = specs['cliff-hall-gate'].fit.doors, stone = d.obstacles.map(o => [o.name, solid(o, 'obstacle')]);
  const has = part => d.obstacles.some(o => o.name.includes(part));
  for (const part of ['jamb', 'arch', 'rib post', 'rib strut', 'lantern', 'passage wall', 'ceiling']) assert.ok(has(part), `no stand-in for ${part}`);
  assert.match(d.meshSwingChecked, /^0 to 90 degrees/);       // the generator does the same with the full meshes
  for (const l of d.leaves) {
    const [px, py] = l.pivotStuds, side = Math.sign(px), pts = [], [y0, y1] = l.yRangeStuds;
    for (let i = 0; i < l.outlineStuds.length; i++) {          // both faces along the whole outline, and the face itself
      const [a, b] = [l.outlineStuds[i], l.outlineStuds[(i + 1) % l.outlineStuds.length]], n = Math.ceil(Math.hypot(a[0] - b[0], a[1] - b[1]) / 0.25);
      for (let t = 0; t < n; t++) for (const y of [y0, (y0 + y1) / 2, y1]) pts.push([a[0] + (b[0] - a[0]) * t / n, y, a[1] + (b[1] - a[1]) * t / n]);
    }
    for (let x = 0.25; x < 7; x += 0.5) for (let z = 0.25; z < 18; z += 0.5) if (inside(l.outlineStuds, x * side, z)) pts.push([x * side, y0, z], [x * side, y1, z]);
    assert.equal(Math.sign(l.openDeg), -side, 'both leaves open inwards');
    for (let f = 0; f <= 1.0001; f += 1 / 30) {
      const a = l.openDeg * f * Math.PI / 180;
      for (const [x, y, z] of pts) {
        const q = [px + (x - px) * Math.cos(a) - (y - py) * Math.sin(a), py + (x - px) * Math.sin(a) + (y - py) * Math.cos(a), z];
        const h = stone.find(([, inStone]) => inStone(q));
        assert.ok(!h, `${l.mesh} at ${(l.openDeg * f).toFixed(0)} degrees touches ${h?.[0]} at ${q.map(v => v.toFixed(2))}`);
        assert.ok(q[0] * side > 0, `${l.mesh} crosses the middle at ${(l.openDeg * f).toFixed(0)} degrees`);
        if (f > 0.999) assert.ok(Math.abs(q[0]) >= d.clearWidthOpenStuds / 2, `open leaf narrows the passage: ${q}`);
      }
    }
  }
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
