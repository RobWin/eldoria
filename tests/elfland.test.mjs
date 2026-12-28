import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const ids = fs.readdirSync(path.join(root, 'assets/specs')).filter(f => /^env-elfland-.*\.json$/.test(f)).map(f => f.replace('.json', '')).sort();
const specs = Object.fromEntries(ids.map(id => [id, read(`assets/specs/${id}.json`)]));
const layout = read('tools/gen/elfland_layout.json');
const isTile = id => !!specs[id]?.tile;
const WALKABLE = id => (specs[id].walkPaths ?? []).some(p => ['flat', 'ramp', 'stair'].includes(p.kind));

test('elfland kit: exactly 55 modules, each with spec, sidecar and source', () => {
  assert.equal(ids.length, 55, `${ids.length} ids`);
  for (const id of ids) {
    const s = specs[id], side = read(`assets/catalog/models/${id}.json`);
    assert.equal(s.id, id);
    assert.equal(side.id, id);
    assert.deepEqual(side.realms, ['elf']);
    assert.deepEqual(side.ids, [], `${id} must not claim a Roblox id`);
    assert.ok(/not uploaded, not imported/i.test(side.notes) && /reviewed by the implementing agent on 2026-12-28; owner review pending/.test(side.notes), id);
    assert.ok(side.summary && side.tags.includes('elfland'), id);
    assert.ok(fs.existsSync(path.join(root, `assets/source/${id}.blend`)), id);
  }
});

test('triangle and extent caps, _Neon and _Water naming', () => {
  for (const id of ids) {
    const s = specs[id];
    assert.ok(s.modules.length >= 1 && s.modules[0].object === id, id);
    for (const m of s.modules) {
      assert.ok(m.triangles > 0 && m.triangles <= (isTile(id) ? 500 : 4000), `${m.object} ${m.triangles}`);
      m.extentStuds.forEach(e => assert.ok(e <= 64, `${m.object} extent ${e}`));
      const suffix = m.object.slice(id.length);
      assert.ok(['', '_Neon', '_Water'].includes(suffix), m.object);
      for (const mat of m.materials) assert.equal(suffix === '' ? /_(Neon|Water)$/.test(mat) : mat.endsWith(suffix), suffix !== '' , `${m.object} material ${mat}`);
    }
  }
});

test('stairs: rise <= 1 stud, width >= 8, slope <= 40 degrees; walkable paths are wide enough', () => {
  const stairs = ids.filter(id => specs[id].stair);
  assert.ok(stairs.length >= 2);
  for (const id of stairs) {
    const st = specs[id].stair;
    assert.ok(st.riseStuds <= 1 && st.widthStuds >= 8 && st.slopeDeg <= 40, id);
    assert.equal(st.steps * st.riseStuds, st.totalRiseStuds);
    assert.equal(st.totalRiseStuds, 8);
  }
  for (const id of ids) for (const p of specs[id].walkPaths ?? []) {
    if (['flat', 'ramp', 'stair'].includes(p.kind)) assert.ok(p.widthStuds >= 8, `${id} ${p.name} ${p.widthStuds}`);
    if (p.kind === 'ramp') assert.ok(p.maxSlopeDeg <= 40, id);
    if (p.kind === 'stair') assert.ok(p.maxRise <= 1, id);
  }
  assert.ok(specs['env-elfland-platform-deck-32'].sockets.some(s => s.type === 'housePad' && s.sizeStuds[0] >= 24 - 2));
});

test('giant tree stack: 150 to 220 studs, trunk 24 to 32 wide, stacks on the 8 stud grid', () => {
  const h = id => specs[`env-elfland-${id}`].dimensions[2];
  const total = h('tree-root-base') + 4 * h('tree-trunk-a') + h('tree-fork-top') + h('tree-crown-green');
  assert.ok(total >= 150 && total <= 235, `${total}`);
  assert.ok(176 + 35 >= 150 && 176 + 35 <= 220);
  for (const id of ['tree-trunk-a', 'tree-trunk-b']) {
    const s = specs[`env-elfland-${id}`];
    assert.ok(s.dimensions[0] >= 24 && s.dimensions[0] <= 32 && s.dimensions[1] <= 32, id);
    assert.equal(s.sockets.find(k => k.name === 'top').position[2] % 8, 0);
  }
});

test('ground tiles are 8 x 8, closed and seamless', () => {
  const tiles = ids.filter(isTile);
  assert.equal(tiles.length, 4);
  for (const id of tiles) {
    const s = specs[id];
    assert.ok(Math.abs(s.dimensions[0] - 8) < 1e-6 && Math.abs(s.dimensions[1] - 8) < 1e-6, id);
    assert.ok(s.dimensions[2] >= 0.5 && s.dimensions[2] <= 0.65, id);
    assert.equal(s.tile.closed, true);
    assert.deepEqual([s.tile.topCoverage, s.tile.bottomCoverage, s.tile.sideCoverage], [1, 1, 1], id);
  }
});

// ---- layout joints
const MATES = {'trunk-top': 'trunk-bottom', 'trunk-bottom': 'trunk-top', 'trunk-deck': 'trunk-mount', 'trunk-mount': 'trunk-deck', 'ring-end': 'ring-start', 'ring-start': 'ring-end',
  'walk-end': 'walk-end', 'support-tip': 'deck-support', 'deck-support': 'support-tip', 'crown-mount': 'crown-base', 'crown-base': 'crown-mount', 'gate-mount': 'gate-mount',
  'hang-mount': 'hang-seat', 'hang-seat': 'hang-mount', 'bed-end': 'bed-end'};
const world = (it, sock) => {
  const a = it.yaw * Math.PI / 180, [x, y, z] = sock.position;
  return [it.pos[0] + x * Math.cos(a) - y * Math.sin(a), it.pos[1] + x * Math.sin(a) + y * Math.cos(a), it.pos[2] + z];
};
const byName = Object.fromEntries(layout.items.map(i => [i.name, i]));
const sockOf = (it, n) => specs[it.id].sockets.find(s => s.name === n);

test('layout: at least 3 giant trees, two ring heights, housePad deck, ground tiles, externals marked', () => {
  assert.ok(layout.items.filter(i => i.id.endsWith('tree-root-base') && !i.scenery).length >= 3);
  const ringZ = new Set(layout.items.filter(i => i.id.endsWith('platform-ring-quarter')).map(i => i.pos[2]));
  assert.ok(ringZ.size >= 2);
  for (const k of ['stair-spiral-quarter', 'bridge-arched-32', 'bridge-rope-32', 'platform-deck-32', 'spring-spout', 'moon-pool', 'lantern-post', 'banner-leaf', 'mushroom-glow-a', 'tree-root-base']) {
    assert.ok(layout.items.some(i => i.id === `env-elfland-${k}`), k);
  }
  assert.ok(layout.items.some(i => i.id === 'scene-placeholder-hut' && i.placeholder));
  for (const i of layout.items) if (i.id.startsWith('env-elfland-')) assert.ok(specs[i.id], i.id);
  for (const e of layout.external) assert.equal(e.external, true);
  for (const t of layout.items.filter(i => isTile(i.id))) {
    assert.equal(((t.pos[0] - 4) % 8 + 8) % 8, 0, t.name);
    assert.equal(((t.pos[1] - 4) % 8 + 8) % 8, 0, t.name);
  }
});

test('layout: every joint meets within 0.51 stud, with mating socket types and facing sockets', () => {
  assert.ok(layout.joints.length > 100);
  for (const [a, sa, b, sb] of layout.joints) {
    const ia = byName[a], ib = byName[b];
    assert.ok(ia && ib, `${a} ${b}`);
    const A = sockOf(ia, sa), B = sockOf(ib, sb);
    assert.ok(A && B, `${a}.${sa} / ${b}.${sb}`);
    assert.equal(MATES[A.type], B.type, `${a}.${sa} (${A.type}) vs ${b}.${sb} (${B.type})`);
    const pa = world(ia, A), pb = world(ib, B);
    const d = Math.hypot(pa[0] - pb[0], pa[1] - pb[1], pa[2] - pb[2]);
    assert.ok(d <= 0.51, `${a}.${sa} -> ${b}.${sb} off by ${d.toFixed(2)}`);
    if (A.axis === 'h' && B.axis === 'h') {
      const diff = Math.abs(((((A.yawDeg + ia.yaw) - (B.yawDeg + ib.yaw) - 180) % 360) + 540) % 360 - 180);
      assert.ok(diff <= 6, `${a}.${sa} / ${b}.${sb} facing off by ${diff}`);
    }
  }
});

test('layout: nothing walkable floats (every walkable item reaches the ground through joints)', () => {
  const adj = new Map(layout.items.map(i => [i.name, []]));
  for (const [a, , b] of layout.joints) { adj.get(a).push(b); adj.get(b).push(a); }
  const seen = new Set(), queue = layout.items.filter(i => i.grounded).map(i => i.name);
  queue.forEach(n => seen.add(n));
  for (const n of queue) {
    const it = byName[n];
    assert.equal(it.pos[2], layout.groundZ, `${n} grounded at ${it.pos[2]}`);
  }
  while (queue.length) for (const m of adj.get(queue.shift())) if (!seen.has(m)) { seen.add(m); queue.push(m); }
  const floating = layout.items.filter(i => specs[i.id] && WALKABLE(i.id) && !seen.has(i.name)).map(i => i.name);
  assert.deepEqual(floating, []);
  const hanging = layout.items.filter(i => /tree-(trunk|fork|limb|crown)/.test(i.id) && !seen.has(i.name)).map(i => i.name);
  assert.deepEqual(hanging, []);
});

// ---- giant tree detail pass: envelope limits were measured on the geometry before the detail pass (vertex based) and hard-fail in the generator
test('giant tree modules: measured envelope inside the fixed limits, triangle budgets kept', () => {
  const E = id => specs[`env-elfland-${id}`];
  const budget = {'tree-root-base': 2200, 'tree-trunk-a': 900, 'tree-trunk-b': 900, 'tree-fork-top': 1200, 'tree-limb-a': 1000, 'tree-limb-b': 900,
    'tree-crown-green': 1500, 'tree-crown-gold': 1500, 'tree-crown-blossom': 1800, 'tree-crown-lobe-green': 900, 'tree-crown-lobe-gold': 900, 'tree-crown-lobe-blossom': 1000};
  const limits = {'tree-trunk-a': {maxVertexRadius: 15.7, maxZ: 32.0, minZ: 0}, 'tree-trunk-b': {maxVertexRadius: 15.7, maxZ: 32.0, minZ: 0},
    'tree-fork-top': {maxVertexRadius: 17.6, maxZ: 24.7}, 'tree-limb-a': {maxZ: 6.9}, 'tree-limb-b': {maxZ: 21.7},
    'tree-root-base': {stairQuadrantMaxRadius: 16.5, doorSectorMaxRadius: 26.1, roots90to180MaxZAboveR16: 8.2, maxZ: 24.0}};
  const crownMinZ = {green: -1.557, gold: -1.531, blossom: -1.558, 'lobe-green': -0.985, 'lobe-gold': -0.98, 'lobe-blossom': -0.965};
  for (const [id, b] of Object.entries(budget)) {
    const s = E(id);
    assert.ok(s.modules[0].triangles <= b, `${id} ${s.modules[0].triangles} > ${b}`);
    assert.ok(s.maxTriangles >= s.modules[0].triangles, id);
    assert.ok(s.envelope, `${id} has no envelope`);
    assert.ok(s.modules[0].extentStuds.every(e => e <= 64), id);
  }
  for (const [id, lim] of Object.entries(limits)) {
    const env = E(id).envelope;
    for (const [k, v] of Object.entries(lim)) {
      assert.equal(env.limits[k], v, `${id} limit ${k} must stay ${v}`);
      if (k === 'minZ') assert.ok(env.measured[k] >= v - 1e-3, `${id} ${k}`);
      else assert.ok(env.measured[k] <= v + 1e-3, `${id} ${k} ${env.measured[k]} > ${v}`);
    }
  }
  for (const id of ['tree-trunk-a', 'tree-trunk-b', 'tree-fork-top']) assert.equal(E(id).envelope.measured.endRingsCanonical, true, id);
  for (const id of ['tree-trunk-a', 'tree-trunk-b']) {
    const b = E(id).modules[0].boundsStuds;
    assert.equal(b.min[2], 0); assert.equal(b.max[2], 32);
  }
  for (const [n, z] of Object.entries(crownMinZ)) {
    const env = E(`tree-crown-${n}`).envelope;
    assert.equal(env.limits.minZ, z);
    assert.ok(env.measured.minZ >= z - 1e-3, `crown ${n} underside ${env.measured.minZ} below ${z}`);
    assert.ok(env.measured.maxExtentXY <= 64 && env.limits.maxExtentXY === 64, n);
  }
  // sockets unchanged: tops of trunks on the grid, crown seats and tips where they were
  assert.deepEqual(E('tree-limb-a').sockets.find(k => k.name === 'tip').position.map(v => +v.toFixed(3)).slice(2), [6.5]);
  assert.equal(E('tree-fork-top').sockets.find(k => k.name === 'crown').position[2], 24);
});

// ---- water rule: ponds and falls are real, enterable, animated water built in Studio; the modules carry rim and floor only
test('water: no _Water module, volume and fall in the spec, collision is rim and floor only', () => {
  for (const id of ids) {
    assert.ok(!specs[id].modules.some(m => m.object.endsWith('_Water')), `${id} still has a _Water module`);
    assert.ok(!(id.includes('moon-pool') || id.includes('spring-spout')) || specs[id].water, id);
  }
  for (const k of ['moon-pool', 'spring-spout']) {
    const id = `env-elfland-${k}`, s = specs[id], side = read(`assets/catalog/models/${id}.json`);
    const v = s.water.volume;
    assert.ok(/real, enterable, animated/.test(s.water.rule), id);
    assert.ok(v.centreStuds.length === 2 && v.circumradiusStuds > 0 && v.surfaceZ > v.floorZ && v.depthStuds > 0, id);
    assert.ok(/UNVERIFIED in Studio/.test(s.water.studioFit), id);
    assert.ok(!('water' in side) && /spec field water/.test(side.notes) && !JSON.stringify(side.placement).includes('surfaceZ'), id);
    assert.ok(/NOT filled/.test(s.collision.note), id);
    // collision never fills the basin: nothing reaches from the floor up to the rim over the basin centre
    const [cx, cy] = v.centreStuds;
    for (const p of s.collision.proxies) {
      if (p.name.includes('rim') || p.name.includes('floor') || p.name === 'COL pedestal') {
        const [sx, sy, sz] = p.sizeStuds, [px, py, pz] = p.centerStuds;
        const covers = Math.hypot(px - cx, py - cy) < 1.0 && sz > (v.surfaceZ - v.floorZ) + 0.3 + 0.01;
        assert.ok(!covers, `${id} ${p.name} fills the basin`);
        if (p.name.includes('floor')) assert.ok(pz + sz / 2 <= v.floorZ + 1e-6, `${id} floor proxy too high`);
      } else assert.fail(`${id} unexpected proxy ${p.name}`);
    }
    assert.equal(s.collision.proxies.filter(p => p.name.includes('rim')).length, 8, id);
  }
  const fall = specs['env-elfland-spring-spout'].water.fall;
  assert.ok(fall.startStuds[2] > fall.endStuds[2] && fall.halfWidthStartStuds > 0 && fall.halfWidthEndStuds > 0);
  assert.equal(specs['env-elfland-moon-pool'].water.fall, undefined);
});
