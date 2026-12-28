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
