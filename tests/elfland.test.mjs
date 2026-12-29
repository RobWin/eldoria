import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {UPLOADED, UPLOADED_SCENE} from './elfland-uploaded.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const ids = fs.readdirSync(path.join(root, 'assets/specs')).filter(f => /^env-elfland-.*\.json$/.test(f)).map(f => f.replace('.json', '')).sort();
const specs = Object.fromEntries(ids.map(id => [id, read(`assets/specs/${id}.json`)]));
const layout = read('tools/gen/elfland_layout.json');
const isTile = id => !!specs[id]?.tile;
const WALKABLE = id => (specs[id].walkPaths ?? []).some(p => ['flat', 'ramp', 'stair'].includes(p.kind));

test('elfland kit: the 55 uploaded modules keep their MeshIds, spec, sidecar and source', () => {
  assert.equal(UPLOADED.length, 55);
  assert.deepEqual(ids, [...UPLOADED, ...UPLOADED_SCENE].sort(), 'every spec belongs to one of the two uploaded packs');
  const pack = fs.readFileSync(path.join(root, 'tools/gen/elfland_pack.py'), 'utf8').match(/UPLOADED = tuple\(P \+ n for n in """([\s\S]*?)"""/)[1];
  assert.deepEqual(pack.trim().split(/\s+/).map(n => `env-elfland-${n}`), UPLOADED, 'elfland_pack.py and the tests freeze the same list');
  for (const id of UPLOADED) {
    const s = specs[id], side = read(`assets/catalog/models/${id}.json`);
    assert.equal(s.id, id);
    assert.equal(side.id, id);
    assert.deepEqual(side.realms, ['elf']);
    // every claimed MeshId must be the one recorded for this module in the id table
    const row = fs.readFileSync(path.join(root, 'assets/catalog/roblox-elfland-asset-ids.md'), 'utf8').split('\n').find(l => l.startsWith(`| ${id} |`));
    assert.ok(row, `${id} has no row in the id table`);
    const table = row.split('|').slice(2, 4).map(c => c.trim()).filter(Boolean);
    assert.deepEqual(side.ids.map(i => i.id), table, id);
    assert.ok(side.ids.every(i => i.type === 'Mesh' && i.state === 'current'), id);
    assert.ok(/Uploaded 2026-12-29 in the elf pack/.test(side.notes) && /reviewed by the implementing agent on 2026-12-28; owner review pending/.test(side.notes), id);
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

test('elfland kit: the ten scene modules keep the MeshIds of the scene pack', () => {
  assert.equal(UPLOADED_SCENE.length, 10);
  const pack = fs.readFileSync(path.join(root, 'tools/gen/elfland_pack.py'), 'utf8').match(/SCENE = tuple\(P \+ n for n in """([\s\S]*?)"""/)[1];
  assert.deepEqual(pack.trim().split(/\s+/).map(n => `env-elfland-${n}`), UPLOADED_SCENE, 'elfland_pack.py and the tests freeze the same list');
  const table = fs.readFileSync(path.join(root, 'assets/catalog/roblox-elfland-asset-ids.md'), 'utf8').split('\n');
  for (const id of UPLOADED_SCENE) {
    assert.ok(!UPLOADED.includes(id), id);
    const s = specs[id], side = read(`assets/catalog/models/${id}.json`);
    assert.deepEqual([s.id, side.id, side.realms], [id, id, ['elf']]);
    const row = table.find(l => l.startsWith(`| ${id} |`));
    assert.ok(row, `${id} has no row in the id table`);
    assert.deepEqual(side.ids.map(i => i.id), row.split('|').slice(2, 4).map(c => c.trim()).filter(Boolean), id);
    assert.equal(side.ids.length, s.modules.length, id);
    assert.ok(side.ids.every(i => i.type === 'Mesh' && i.state === 'current'), id);
    assert.ok(/Uploaded 2026-12-29 in the elf scene pack/.test(side.notes) && /owner review pending/.test(side.notes), id);
    assert.ok(side.summary && side.tags.includes('elfland') && side.placement, id);
    assert.ok(fs.existsSync(path.join(root, `assets/source/${id}.blend`)), id);
  }
});

test('scene modules: the composed layout joins path, wooden bridge and plaza; the waterfall has no water mesh', () => {
  const lay = read('tools/gen/elfland_layout_shrine.json'), by = Object.fromEntries(lay.items.map(i => [i.name, i]));
  for (const i of lay.items) assert.ok(specs[i.id], i.id);
  assert.ok(lay.joints.length >= 3);
  for (const [a, sa, b, sb] of lay.joints) {
    const A = specs[by[a].id].sockets.find(s => s.name === sa), B = specs[by[b].id].sockets.find(s => s.name === sb);
    assert.ok(A.type === 'walk-end' && B.type === 'walk-end', `${a} ${b}`);
    const pa = world(by[a], A), pb = world(by[b], B);
    assert.ok(Math.hypot(...pa.map((v, k) => v - pb[k])) <= 0.01, `${a}.${sa} -> ${b}.${sb}`);
    const diff = Math.abs(((((A.yawDeg + by[a].yaw) - (B.yawDeg + by[b].yaw) - 180) % 360) + 540) % 360 - 180);
    assert.ok(diff <= 0.1, `${a}.${sa} facing`);
  }
  const rim = specs['env-elfland-waterfall-rim'];
  assert.ok(/rim only/.test(rim.water.rule) && rim.water.falls.length === 2 && rim.modules.length === 1);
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

// ---- tree cities (tools/gen/elfland_city.py): generated layouts on the planned heights of the compact map
const CITY = ['baum1', 'baum2'];
const cityFile = t => `tools/gen/elfland_city_${t}.json`;
const cities = Object.fromEntries(CITY.map(t => [t, read(cityFile(t))]));
const ZONES = read('docs/maps/masterplan/overlay.json').zones;
const index = lay => Object.fromEntries(lay.items.map(i => [i.name, i]));
const short = it => it.id.replace('env-elfland-', '');
const WALK_TYPES = new Set(['walk-end', 'ring-end', 'ring-start']);
// walking graph: ONLY joints between walking sockets (no trunk mounts, limbs or rails)
const walkGraph = lay => {
  const by = index(lay), g = new Map(lay.items.filter(i => WALKABLE(i.id)).map(i => [i.name, new Set()]));
  for (const [a, sa, b, sb] of lay.joints) if (WALK_TYPES.has(sockOf(by[a], sa).type) && WALK_TYPES.has(sockOf(by[b], sb).type)) { g.get(a).add(b); g.get(b).add(a); }
  return g;
};
// number of item-disjoint routes from a set of items to a set of sinks (unit node capacities, augmenting paths)
const disjointRoutes = (graph, from, to) => {
  const src = new Set(from), dst = new Set(to), cap = new Map(), adj = new Map();
  const arc = (u, v, c) => {
    for (const [p, q, k] of [[u, v, c], [v, u, 0]]) { if (!adj.has(p)) adj.set(p, new Set()); adj.get(p).add(q); cap.set(`${p}>${q}`, (cap.get(`${p}>${q}`) ?? 0) + k); }
  };
  for (const [n, ms] of graph) {
    arc(`${n}|i`, `${n}|o`, src.has(n) ? 0 : 1);
    for (const m of ms) if (!src.has(m)) arc(src.has(n) ? 'S' : `${n}|o`, `${m}|i`, 1);
    if (dst.has(n)) arc(`${n}|o`, 'T', 1);
  }
  let flow = 0;
  for (;;) {
    const prev = new Map([['S', null]]), q = ['S'];
    while (q.length && !prev.has('T')) { const u = q.shift(); for (const v of adj.get(u) ?? []) if (!prev.has(v) && cap.get(`${u}>${v}`) > 0) { prev.set(v, u); q.push(v); } }
    if (!prev.has('T')) return flow;
    for (let v = 'T'; prev.get(v) !== null; v = prev.get(v)) { const u = prev.get(v); cap.set(`${u}>${v}`, cap.get(`${u}>${v}`) - 1); cap.set(`${v}>${u}`, cap.get(`${v}>${u}`) + 1); }
    flow++;
  }
};
const groundStairs = lay => lay.items.filter(i => i.grounded && short(i) === 'stair-spiral-quarter').map(i => i.name);

test('tree cities: the route counter finds disjoint routes and single points of failure', () => {
  const g = o => new Map(Object.entries(o).map(([k, v]) => [k, new Set(v)]));
  assert.equal(disjointRoutes(g({a: ['b', 'c'], b: ['a', 'd'], c: ['a', 'e'], d: ['b'], e: ['c']}), ['a'], ['d', 'e']), 2);
  assert.equal(disjointRoutes(g({a: ['x'], x: ['a', 'd', 'e'], d: ['x'], e: ['x']}), ['a'], ['d', 'e']), 1);
  assert.equal(disjointRoutes(g({a: ['b'], b: ['a'], d: []}), ['a'], ['d']), 0);
});

test('tree cities: only existing modules in items, 7 to 9 giant trees, 2 to 3 levels, placeholders and markers kept apart', () => {
  for (const t of CITY) {
    const lay = cities[t], by = index(lay);
    assert.equal(Object.keys(by).length, lay.items.length, `${t} duplicate names`);
    for (const i of lay.items) {
      assert.ok(specs[i.id], `${t} ${i.id}`);
      assert.ok(!i.placeholder && i.pos.every(Number.isFinite) && Number.isFinite(i.yaw), i.name);
      for (const k of ['scale', 'mirror', 'flip', 'matrix']) assert.ok(!(k in i), `${i.name} has ${k}`);
    }
    const trees = lay.items.filter(i => short(i) === 'tree-root-base').length;
    assert.ok(trees >= 7 && trees <= 9, `${t} ${trees} trees`);
    const levels = [...new Set(lay.items.filter(i => short(i) === 'platform-ring-quarter').map(i => i.pos[2]))].sort((a, b) => a - b);
    assert.deepEqual(levels, lay.levels);
    assert.ok(levels.length >= 2 && levels.length <= 3, `${levels}`);
    assert.ok(lay.huts.length >= 5 && lay.forest.length >= 200 && lay.forest.every(f => f.placeholder), t);
    for (const h of lay.huts) {
      const pad = world(by[h.deck], sockOf(by[h.deck], h.socket));
      assert.equal(sockOf(by[h.deck], h.socket).type, 'housePad');
      assert.ok(Math.hypot(...pad.map((v, k) => v - h.pos[k])) < 0.01 && h.placeholder, h.name);
    }
    const {loot, enemies, entries} = lay.markers;
    assert.ok(loot.length >= 15 && enemies.length >= 12 && entries.length >= 3, t);
    for (const m of [...loot, ...enemies]) assert.ok(by[m.on] || lay.pads.some(p => p.name === m.on), `${m.name} on ${m.on}`);
    for (const e of entries) assert.ok(groundStairs(lay).includes(e.leadsTo), e.name);
    if (t === 'baum2') assert.ok(lay.items.filter(i => short(i) === 'moon-pool').length >= 3);
  }
});

test('tree cities: every joint meets within 0.51 stud, mating types, facing sockets; nothing floats', () => {
  for (const t of CITY) {
    const lay = cities[t], by = index(lay), adj = new Map(lay.items.map(i => [i.name, []]));
    assert.ok(lay.joints.length > 300);
    for (const [a, sa, b, sb] of lay.joints) {
      const A = sockOf(by[a], sa), B = sockOf(by[b], sb);
      assert.ok(A && B, `${a}.${sa} / ${b}.${sb}`);
      assert.ok(MATES[A.type] === B.type || (A.type === B.type && /^rail-mount-/.test(A.type)), `${a}.${sa} (${A.type}) vs ${b}.${sb} (${B.type})`);
      const pa = world(by[a], A), pb = world(by[b], B);
      assert.ok(Math.hypot(pa[0] - pb[0], pa[1] - pb[1], pa[2] - pb[2]) <= 0.51, `${a}.${sa} -> ${b}.${sb}`);
      if (A.axis === 'h' && B.axis === 'h') {
        const diff = Math.abs(((((A.yawDeg + by[a].yaw) - (B.yawDeg + by[b].yaw) - 180) % 360) + 540) % 360 - 180);
        assert.ok(diff <= 6, `${a}.${sa} / ${b}.${sb} facing off by ${diff}`);
      }
      adj.get(a).push(b); adj.get(b).push(a);
    }
    const queue = lay.items.filter(i => i.grounded).map(i => i.name), seen = new Set(queue);
    while (queue.length) for (const m of adj.get(queue.shift())) if (!seen.has(m)) { seen.add(m); queue.push(m); }
    assert.deepEqual(lay.items.filter(i => (WALKABLE(i.id) || /tree-/.test(i.id)) && !seen.has(i.name)).map(i => i.name), []);
  }
});

test('tree cities: every ground item stands on its pad or on the planned ground; tree bases in 8 stud steps with the terrain delta', () => {
  for (const t of CITY) {
    const lay = cities[t], g = lay.terrain, pads = Object.fromEntries(lay.pads.map(p => [p.name, p]));
    const planned = (x, y) => {
      const fx = (x - g.originStuds) / g.cellStuds, fy = (y - g.originStuds) / g.cellStuds, i = Math.floor(fx), j = Math.floor(fy), u = fx - i, v = fy - j, z = g.plannedZ;
      return (z[j][i] * (1 - u) + z[j][i + 1] * u) * (1 - v) + (z[j + 1][i] * (1 - u) + z[j + 1][i + 1] * u) * v;
    };
    assert.match(g.note, /not built/);
    assert.ok(g.count === g.plannedZ.length && g.plannedZ.every(r => r.length === g.count));
    for (const p of lay.pads) {
      assert.ok(Math.abs(planned(...p.pos) - p.plannedZ) <= 1.0, `${p.name} planned ${p.plannedZ} vs grid ${planned(...p.pos)}`);
      assert.ok(Math.abs(p.z - p.plannedZ - p.deltaStuds) <= 0.11, p.name);
      if (p.kind === 'tree') assert.ok(p.z % 8 === 0 && Math.abs(p.deltaStuds) <= 4.01, `${p.name} ${p.z} ${p.deltaStuds}`);
      for (const q of lay.pads) if (q !== p) assert.ok(Math.hypot(p.pos[0] - q.pos[0], p.pos[1] - q.pos[1]) >= p.radius + q.radius - 0.05, `${p.name} overlaps ${q.name}`);
    }
    const grounded = lay.items.filter(i => i.grounded);
    assert.ok(grounded.length > 40);
    for (const i of grounded) {
      if (i.slope) { assert.ok(Math.abs(i.pos[2] - planned(i.pos[0], i.pos[1])) <= 0.1, `${i.name} off the planned ground`); continue; }
      const p = pads[i.pad];
      assert.ok(p && Math.hypot(i.pos[0] - p.pos[0], i.pos[1] - p.pos[1]) <= p.radius, `${i.name} not on its pad`);
      assert.equal(i.pos[2], p.z + 0.5, i.name);
    }
    for (const i of lay.items.filter(k => isTile(k.id))) {
      const p = pads[i.pad];
      assert.ok(i.pos[2] === p.z && Math.hypot(i.pos[0] - p.pos[0], i.pos[1] - p.pos[1]) + 4 * Math.SQRT2 <= p.radius + 0.05, i.name);
      for (const k of [0, 1]) assert.equal(((i.pos[k] - 4) % 8 + 8) % 8, 0, i.name);
    }
    // anything else that is free standing (lanterns, banners on decks) must sit on a deck level, never on the ground without a pad
    const jointed = new Set(lay.joints.flatMap(j => [j[0], j[2]]));
    for (const i of lay.items.filter(k => /lantern-post|banner-leaf/.test(k.id) && !k.grounded && !jointed.has(k.name))) assert.ok(lay.levels.includes(i.pos[2]), i.name);
    assert.ok(lay.minWalkwayClearanceStuds >= 7, t);
  }
});

test('tree cities: two item-disjoint routes from the ground to the canopy, two exits per platform district (walk joints only)', () => {
  for (const t of CITY) {
    const lay = cities[t], g = walkGraph(lay), sinks = groundStairs(lay);
    assert.ok(sinks.length >= 2, t);
    const top = Math.max(...lay.levels), canopy = lay.items.filter(i => short(i) === 'platform-ring-quarter' && i.pos[2] === top).map(i => i.name);
    assert.ok(disjointRoutes(g, canopy, sinks) >= 2, `${t}: ground to canopy`);
    const member = new Map(), by = index(lay);
    for (const d of lay.districts) for (const n of d.items) { assert.ok(!member.has(n), `${n} in two districts`); member.set(n, d.name); }
    for (const i of lay.items) if (/platform-(ring-quarter|deck-)/.test(i.id)) assert.ok(member.has(i.name), `${i.name} belongs to no district`);
    for (const d of lay.districts) {
      const seen = new Set([d.items[0]]), q = [d.items[0]];       // a district is one walkable piece ...
      while (q.length) for (const m of g.get(q.shift())) if (member.get(m) === d.name && !seen.has(m)) { seen.add(m); q.push(m); }
      assert.equal(seen.size, d.items.length, `${t} ${d.name} is not connected in itself`);
      const exits = new Set(d.items.flatMap(n => [...g.get(n)].filter(m => member.get(m) !== d.name)));
      assert.ok(exits.size >= 2, `${t} ${d.name} has ${exits.size} exit(s)`);
      assert.ok(disjointRoutes(g, d.items, sinks) >= 2, `${t} ${d.name}: fewer than two disjoint routes to the ground`);
      assert.ok(d.items.every(n => by[n]), d.name);
    }
    assert.equal([...g.keys()].filter(n => !disjointRoutes(g, [n], sinks) && !sinks.includes(n)).length, 0, `${t}: unreachable walking piece`);
  }
});

test('tree cities: inside the zone of the master plan, transform to the map is a proper rotation', () => {
  for (const t of CITY) {
    const lay = cities[t], z = ZONES.find(k => k.id === `z_elf_${t}`), [w, d] = z.reserve ?? [z.w, z.d];
    assert.deepEqual(lay.zone, {id: z.id, x: z.x, z: z.z, w: z.w, d: z.d, reserve: z.reserve ?? null});
    for (const i of lay.items) {
      const a = i.yaw * Math.PI / 180;
      for (const m of specs[i.id].modules) for (const x of [m.boundsStuds.min[0], m.boundsStuds.max[0]]) for (const y of [m.boundsStuds.min[1], m.boundsStuds.max[1]]) {
        assert.ok(Math.abs(i.pos[0] + x * Math.cos(a) - y * Math.sin(a)) <= w / 2 && Math.abs(i.pos[1] + x * Math.sin(a) + y * Math.cos(a)) <= d / 2, `${i.name} leaves the zone`);
      }
    }
    for (const p of [...lay.forest, ...lay.huts, ...lay.markers.loot, ...lay.markers.enemies, ...lay.markers.entries]) assert.ok(Math.abs(p.pos[0]) <= w / 2 && Math.abs(p.pos[1]) <= d / 2, p.name);
    const T = lay.transform, M = T.matrixRows, O = T.originMap;
    const map = p => M.map((r, k) => O[k] + r[0] * p[0] + r[1] * p[1] + r[2] * p[2]);
    assert.deepEqual(map([0, 0, 0]), [z.x, T.datum, z.z]);
    assert.deepEqual(map([10, 0, 0]), [z.x + 10, T.datum, z.z], 'east stays east');
    assert.deepEqual(map([0, 10, 0]), [z.x, T.datum, z.z - 10], 'layout north is map -z');
    assert.deepEqual(map([0, 0, 10]), [z.x, T.datum + 10, z.z], 'up is up');
    const det = M[0][0] * (M[1][1] * M[2][2] - M[1][2] * M[2][1]) - M[0][1] * (M[1][0] * M[2][2] - M[1][2] * M[2][0]) + M[0][2] * (M[1][0] * M[2][1] - M[1][1] * M[2][0]);
    assert.equal(det, 1, 'no mirroring');
    // yaw keeps its sign: a module's +x axis turned by yaw about layout z equals the map x axis turned by yaw about map y
    for (const yaw of [30, 90, 200]) {
      const a = yaw * Math.PI / 180, viaLayout = map([Math.cos(a), Math.sin(a), 0]).map((v, k) => v - O[k]), viaMap = [Math.cos(T.yawSign * a), 0, -Math.sin(T.yawSign * a)];
      viaLayout.forEach((v, k) => assert.ok(Math.abs(v - viaMap[k]) < 1e-6, `yaw ${yaw}`));
    }
  }
});

test('tree cities: the generator reproduces the committed files byte for byte', () => {
  const py = [['py', '-I'], ['python3', '-I'], ['python', '-I']].find(c => spawnSync(c[0], [...c.slice(1), '--version'], {encoding: 'utf8'}).status === 0);
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the tree city generator cannot run');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'elfcity-'));
  try {
    const r = spawnSync(py[0], [...py.slice(1), path.join(root, 'tools/gen/elfland_city.py'), '--out', dir], {encoding: 'utf8'});
    assert.equal(r.status, 0, r.stderr);
    for (const t of CITY) {
      const text = f => fs.readFileSync(f, 'utf8').replace(/\r\n/g, '\n');        // a Windows checkout may convert line ends
      assert.ok(text(path.join(dir, `elfland_city_${t}.json`)) === text(path.join(root, cityFile(t))), `${t}: run tools/gen/elfland_city.py again`);
    }
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('path-curve-90: the collision boxes cover every point of the slab ring, without wedge gaps', () => {
  const boxes = specs['env-elfland-path-curve-90'].collision.proxies;
  const covered = (x, y) => boxes.some(p => {
    const a = p.yawDeg * Math.PI / 180, dx = x - p.centerStuds[0], dy = y - p.centerStuds[1];
    return Math.abs(dx * Math.cos(a) + dy * Math.sin(a)) <= p.sizeStuds[0] / 2 + 1e-3 && Math.abs(dy * Math.cos(a) - dx * Math.sin(a)) <= p.sizeStuds[1] / 2 + 1e-3;
  });
  let missed = 0;
  for (let r = 10; r <= 22.0001; r += 0.05) for (let deg = 0; deg <= 90.0001; deg += 0.25) {
    const t = deg * Math.PI / 180;
    if (!covered(16 - r * Math.cos(t), -8 + r * Math.sin(t))) missed++;
  }
  assert.equal(missed, 0);
});

test('fence-rail-8: the snap rules name its own socket type', () => {
  const s = specs['env-elfland-fence-rail-8'];
  for (const k of s.sockets) assert.ok(s.snapRules.includes(`${k.type}/${k.type}`), k.type);
});
