import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// id: [triangle cap, sidecar category, expected size in studs (x, y, z), kind]
// kind: tile (closed 8x8 ground tile), edge (tile with a dirt/grass border), kerb (raised edging, no closed footprint), pebbles (small ground decoration), piece (everything else)
const kit = {
  'env-toy-oak-a': [1000, 'vegetation', [26, 26, 24], 'piece'], 'env-toy-oak-small-a': [1000, 'vegetation', [13.5, 12.7, 12.8], 'piece'],
  'env-toy-oak-large-a': [1400, 'vegetation', [39, 38, 37], 'piece'], 'env-toy-oak-b': [1000, 'vegetation', [21.3, 18.7, 21.9], 'piece'],
  'env-toy-autumn-oak-a': [1000, 'vegetation', [25.1, 24, 22.7], 'piece'],
  'env-toy-spruce-a': [600, 'vegetation', [15, 15, 26], 'piece'], 'env-toy-spruce-small-a': [600, 'vegetation', [8.9, 8.9, 14], 'piece'],
  'env-toy-spruce-b': [600, 'vegetation', [11.1, 12.8, 21.5], 'piece'],
  'env-toy-hedge-straight': [300, 'vegetation', [8.1, 2.8, 4.1], 'piece'], 'env-toy-hedge-corner': [300, 'vegetation', [5.6, 5.6, 3.5], 'piece'],
  'env-toy-bush-a': [300, 'vegetation', [5.5, 5.5, 3.5], 'piece'], 'env-toy-bush-flowering-a': [500, 'vegetation', [5.6, 5.6, 3.6], 'piece'],
  'env-toy-grass-tuft-a': [60, 'vegetation', [2.1, 0.8, 1.6], 'piece'],
  'env-toy-flower-white-a': [150, 'vegetation', [1.5, 1.55, 1.3], 'piece'], 'env-toy-flower-pink-a': [150, 'vegetation', [1.6, 1.6, 1.2], 'piece'],
  'env-toy-flower-blue-a': [150, 'vegetation', [1.5, 1.55, 1.3], 'piece'],
  'env-toy-rock-chunk-a': [200, 'rock', [5, 4, 3], 'piece'], 'env-toy-rock-group-a': [200, 'rock', [4.3, 2.9, 1.3], 'pebbles'],
  'env-toy-pebbles-a': [200, 'rock', [3.3, 2.9, 0.35], 'pebbles'],
  'env-toy-paving-flagstone': [400, 'terrain', [8, 8, 0.5], 'tile'], 'env-toy-ground-dirt-path': [400, 'terrain', [8, 8, 0.6], 'tile'],
  'env-toy-ground-grass': [400, 'terrain', [8, 8, 0.5], 'tile'], 'env-toy-paving-cobble': [400, 'terrain', [8, 8, 0.54], 'tile'],
  'env-toy-paving-stone-slab': [400, 'terrain', [8, 8, 0.52], 'tile'], 'env-toy-kerb-stone': [150, 'terrain', [7.9, 1.4, 1.0], 'kerb'],
  'env-toy-ground-edge-straight': [400, 'terrain', [8, 8, 0.64], 'edge'], 'env-toy-ground-edge-outer-corner': [400, 'terrain', [8, 8, 0.64], 'edge'],
  'env-toy-ground-edge-inner-corner': [400, 'terrain', [8, 8, 0.64], 'edge'],
  // race pieces (tools/gen/toy_nature_races.py): trees <= 1000, bushes <= 500, flowers and tufts <= 150
  'env-toy-elf-blossom-tree-a': [1000, 'vegetation', [14.2, 14.7, 15.5], 'piece'], 'env-toy-elf-flower-a': [150, 'vegetation', [2.2, 1.6, 1.55], 'piece'],
  'env-toy-elf-bush-a': [500, 'vegetation', [4.8, 5.0, 7.65], 'piece'], 'env-toy-dwarf-snow-spruce-a': [600, 'vegetation', [11.1, 11.1, 17.6], 'piece'],
  'env-toy-dwarf-heather-a': [150, 'vegetation', [2.4, 2.1, 1.86], 'piece'], 'env-toy-dwarf-berry-bush-a': [500, 'vegetation', [6.2, 6.45, 3.7], 'piece'],
  'env-toy-orc-crooked-tree-a': [1000, 'vegetation', [14.8, 9.75, 17.7], 'piece'], 'env-toy-orc-thorn-bush-a': [500, 'vegetation', [6.5, 6.9, 3.65], 'piece'],
  'env-toy-orc-rough-tuft-a': [150, 'vegetation', [3.0, 3.8, 2.1], 'piece'], 'env-toy-orc-flower-robust-a': [150, 'vegetation', [1.95, 1.4, 1.2], 'piece'],
};
// Roblox asset ids of the 38 first assets (uploaded 2026-12-28, all Approved); the generators copy them from tools/gen/toy_upload_records.py
const uploaded = {
  'env-toy-autumn-oak-a': '71802743126710',
  'env-toy-bush-a': '75586948956763',
  'env-toy-bush-flowering-a': '110351329945803',
  'env-toy-dwarf-berry-bush-a': '129383324317309',
  'env-toy-dwarf-heather-a': '86205324417711',
  'env-toy-dwarf-snow-spruce-a': '116196814404331',
  'env-toy-elf-blossom-tree-a': '125992314847866',
  'env-toy-elf-bush-a': '102319730213340',
  'env-toy-elf-flower-a': '82816116689539',
  'env-toy-flower-blue-a': '131211668829734',
  'env-toy-flower-pink-a': '129093372830152',
  'env-toy-flower-white-a': '80271967214604',
  'env-toy-grass-tuft-a': '92699923201286',
  'env-toy-ground-dirt-path': '140062495978484',
  'env-toy-ground-edge-inner-corner': '96582435650546',
  'env-toy-ground-edge-outer-corner': '101421955135069',
  'env-toy-ground-edge-straight': '90043659445970',
  'env-toy-ground-grass': '70380733457806',
  'env-toy-hedge-corner': '95633418342946',
  'env-toy-hedge-straight': '131645422161790',
  'env-toy-kerb-stone': '78265153962575',
  'env-toy-oak-a': '93750386902869',
  'env-toy-oak-b': '127816647784002',
  'env-toy-oak-large-a': '102541649472448',
  'env-toy-oak-small-a': '92439538092860',
  'env-toy-orc-crooked-tree-a': '86637716469699',
  'env-toy-orc-flower-robust-a': '102852877078383',
  'env-toy-orc-rough-tuft-a': '91238657362438',
  'env-toy-orc-thorn-bush-a': '105049002691466',
  'env-toy-paving-cobble': '100409584249037',
  'env-toy-paving-flagstone': '91767946541070',
  'env-toy-paving-stone-slab': '71236873467347',
  'env-toy-pebbles-a': '120218549216313',
  'env-toy-rock-chunk-a': '120789872498352',
  'env-toy-rock-group-a': '98440846072262',
  'env-toy-spruce-a': '102842833502354',
  'env-toy-spruce-b': '131813423782189',
  'env-toy-spruce-small-a': '89526317735217',
};
// race pieces: realm per asset (batch 1 has none) and the review date of their four-view sheets
const raceRealm = id => (/^env-toy-(elf|dwarf|orc)-/.exec(id) ?? [])[1];
const idsOf = (...kinds) => Object.keys(kit).filter(id => kinds.includes(kit[id][3]));
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));

test('toy nature kit: spec, sidecar and source exist, triangles within cap, size within 12 % of the brief', () => {
  for (const [id, [cap, category, size]] of Object.entries(kit)) {
    const spec = read(`assets/specs/${id}.json`), side = read(`assets/catalog/models/${id}.json`);
    assert.equal(spec.id, id);
    assert.equal(spec.category, 'environment');
    assert.ok(/^studs/.test(spec.units) && Array.isArray(spec.modules) && spec.modules.length === 1, id);
    const tris = spec.modules[0].triangles;
    assert.ok(tris > 0 && tris <= Math.min(cap, spec.maxTriangles), `${id} ${tris}`);
    assert.equal(side.category, category, id);
    assert.deepEqual(side.ids, [{type: 'Model', id: uploaded[id], state: 'current'}], `${id}: Roblox id`);
    assert.ok(/Uploaded 2026-12-28: Roblox asset \d+, moderation Approved/.test(side.notes) && side.notes.includes(uploaded[id]), `${id}: upload record in the notes`);
    assert.ok(/MeshPart\.Color = white/.test(side.notes) && /Anchored = true/.test(side.notes) && /Recommended collision/.test(side.notes), `${id}: collider recommendation in the notes`);
    const coll = /Recommended collision[^:]*: (.*?)\.(?: Walk test|$)/.exec(side.notes)[1];
    if (/^(Ground|Paving|Kerb)/i.test(id.replace('env-toy-', ''))) assert.ok(/CanCollide true/.test(coll), `${id}: floors keep CanCollide true`);
    if (/-(oak|spruce|bush|hedge|flowering|blossom|crooked)/.test(id) && !/(flower-|rock|pebbles|tuft|heather)/.test(id)) assert.ok(/mesh CanCollide false/.test(coll), `${id}: trees, bushes and hedges use collider parts`);
    if (/(flower-|pebbles|tuft|heather)/.test(id)) assert.ok(/^CanCollide false/.test(coll), `${id}: small plants are walk-through`);
    assert.ok(/uploaded/.test(spec.textures.studioStatus) && new RegExp(uploaded[id]).test(spec.textures.studioStatus) && /Approved/.test(spec.approval), `${id}: spec status text`);
    // review state is per asset data: either not reviewed yet, or reviewed by the implementing agent on the stated date
    assert.ok(new RegExp(`not reviewed yet; owner review pending|reviewed by the implementing agent on ${raceRealm(id) ? '2026-12-28' : '2026-12-27'}; owner review pending`).test(side.notes), `${id}: review state missing`);
    assert.deepEqual(side.realms, raceRealm(id) ? [raceRealm(id)] : [], `${id}: realms`);
    assert.ok(!/pivot|front -Y|authored in studs/i.test(side.notes), `${id}: no spec facts in sidecar notes`);
    assert.ok(fs.existsSync(path.join(root, `assets/source/${id}.blend`)), id);
    assert.ok(/^tools\/gen\/toy_nature(_ground|_races)?\.py$/.test(spec.generator) && fs.existsSync(path.join(root, spec.generator)), `${id}: generator path`);
    spec.dimensions.forEach((d, i) => assert.ok(Math.abs(d - size[i]) <= 0.12 * size[i] + 0.02, `${id} dim ${i}: ${d} vs ${size[i]}`));
    if (/trunk/.test(JSON.stringify(spec.collision.proxies))) assert.ok(/NOT collidable/.test(spec.collision.note), id);
    if (/spruce/.test(id)) assert.ok(!/root flare/.test(spec.collision.note), `${id}: a spruce has no root flare`);
  }
});

test('shared module is side-effect free: toy_common.py defines no top-level calls and the generators guard main', () => {
  const common = fs.readFileSync(path.join(root, 'tools/gen/toy_common.py'), 'utf8');
  assert.ok(!/^(main|run_main)\(/m.test(common), 'toy_common must not run anything on import');
  for (const g of ['toy_nature.py', 'toy_nature_ground.py', 'toy_nature_races.py']) {
    const src = fs.readFileSync(path.join(root, 'tools/gen', g), 'utf8');
    assert.ok(/^if __name__ == "__main__":\n    run_main\(/m.test(src), `${g}: main must be guarded`);
    assert.ok(!/^run_main\(/m.test(src), g);
  }
});

function loadGlb(id) {
  const f = path.join(root, 'assets', 'export', `${id}.glb`);
  if (!fs.existsSync(f)) return null;      // exports are git-ignored: run `assets prepare <id>` first
  const b = fs.readFileSync(f), n = b.readUInt32LE(12), g = JSON.parse(b.toString('utf8', 20, 20 + n));
  return {g, bin: b.subarray(20 + n + 8)};
}
function accessor({g, bin}, i) {
  const a = g.accessors[i], v = g.bufferViews[a.bufferView], off = (v.byteOffset ?? 0) + (a.byteOffset ?? 0);
  const comps = {SCALAR: 1, VEC3: 3, VEC4: 4}[a.type], T = {5121: Uint8Array, 5126: Float32Array, 5123: Uint16Array, 5125: Uint32Array}[a.componentType];
  const copy = bin.buffer.slice(bin.byteOffset + off, bin.byteOffset + off + a.count * comps * T.BYTES_PER_ELEMENT);
  const norm = a.normalized ? ({5121: 255, 5123: 65535}[a.componentType] ?? 1) : 1;
  return {data: Array.from(new T(copy), x => x / norm), comps};
}
const missing = () => Object.keys(kit).filter(id => !loadGlb(id));

test('exported GLBs: one mesh, COLOR_0 on every primitive, triangle count equals the spec', t => {
  const absent = missing();
  for (const id of Object.keys(kit)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    assert.equal(glb.g.meshes.length, 1, id);
    for (const p of glb.g.meshes[0].primitives) assert.ok('COLOR_0' in p.attributes, `${id} lacks COLOR_0`);
    const tris = glb.g.meshes[0].primitives.reduce((s, p) => s + glb.g.accessors[p.indices].count / 3, 0);
    assert.equal(tris, read(`assets/specs/${id}.json`).modules[0].triangles, id);
  }
  if (absent.length) t.skip(`exports missing (run assets prepare): ${absent.join(', ')}`);
});

// upward-facing triangles with their first-corner colour; glTF is Y-up, Blender (x, y, z) = glTF (x, -z, y)
function upTriangles(glb) {
  const ups = [];
  for (const p of glb.g.meshes[0].primitives) {
    const pos = accessor(glb, p.attributes.POSITION), idx = accessor(glb, p.indices).data, col = accessor(glb, p.attributes.COLOR_0);
    for (let t = 0; t < idx.length; t += 3) {
      const v = [0, 1, 2].map(k => [0, 1, 2].map(c => pos.data[idx[t + k] * 3 + c]));
      const e1 = v[1].map((x, c) => x - v[0][c]), e2 = v[2].map((x, c) => x - v[0][c]);
      const ny = e1[2] * e2[0] - e1[0] * e2[2];
      const len = Math.hypot(e1[1] * e2[2] - e1[2] * e2[1], ny, e1[0] * e2[1] - e1[1] * e2[0]);
      if (len > 1e-9 && ny / len > 0.5) ups.push({v, rgb: [0, 1, 2].map(c => col.data[idx[t] * col.comps + c])});
    }
  }
  return ups;
}
const inside = (x, z, v) => {
  const s = (a, b) => (x - b[0]) * (a[2] - b[2]) - (z - b[2]) * (a[0] - b[0]);
  const d = [s(v[0], v[1]), s(v[1], v[2]), s(v[2], v[0])];
  return d.every(q => q >= -1e-6) || d.every(q => q <= 1e-6);
};

test('ground tiles are closed: every point of the tile footprint is covered by an upward-facing top face', t => {
  const absent = idsOf('tile', 'edge').filter(id => !loadGlb(id));
  for (const id of idsOf('tile', 'edge')) {
    const glb = loadGlb(id);
    if (!glb) continue;
    const ups = upTriangles(glb).map(u => u.v);
    let holes = 0, n = 0;
    for (let i = 0; i < 64; i++) for (let j = 0; j < 64; j++, n++) {
      const x = -4 + (i + 0.5) / 8, z = -4 + (j + 0.5) / 8;
      if (!ups.some(v => inside(x, z, v))) holes++;
    }
    assert.equal(holes, 0, `${id}: ${holes}/${n} footprint samples have no upward face`);
  }
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

// sample the top face at Blender (bx, by) 0.25 inside each tile border: returns {c: 'D' dirt (red > green) or 'G' grass, y: height}
function borderProfile(id) {
  const glb = loadGlb(id);
  if (!glb) return null;
  const ups = upTriangles(glb);
  const at = (bx, by) => {
    const hits = ups.filter(u => inside(bx, -by, u.v));
    assert.ok(hits.length, `${id}: no top face at ${bx}, ${by}`);
    const top = hits.reduce((a, b) => (Math.max(...b.v.map(p => p[1])) > Math.max(...a.v.map(p => p[1])) ? b : a));
    return {c: top.rgb[0] > top.rgb[1] ? 'D' : 'G', y: Math.max(...top.v.map(p => p[1]))};
  };
  const cells = Array.from({length: 8}, (_, k) => -3.5 + k), edge = {};
  for (const [name, f] of Object.entries({'-X': k => [-3.75, k], '+X': k => [3.75, k], '-Y': k => [k, -3.75], '+Y': k => [k, 3.75]})) {
    const s = cells.map(k => at(...f(k)));
    edge[name] = {str: s.map(q => q.c).join(''), flat: s.every(q => Math.abs(q.y - 0.5) < 0.02)};
  }
  return edge;
}

test('edge tiles: borders match the dirt and grass tiles (colour per border cell, equal border height) and join each other', t => {
  const ids = ['env-toy-ground-dirt-path', 'env-toy-ground-grass', 'env-toy-ground-edge-straight', 'env-toy-ground-edge-outer-corner', 'env-toy-ground-edge-inner-corner'];
  const absent = ids.filter(id => !loadGlb(id));
  if (absent.length) return t.skip(`exports missing: ${absent.join(', ')}`);
  const D = 'DDDDDDDD', G = 'GGGGGGGG', H = 'DDDDGGGG';       // H: dirt for the lower half (low x or low y), grass for the upper half
  const expect = {
    'env-toy-ground-dirt-path': {'-X': D, '+X': D, '-Y': D, '+Y': D},
    'env-toy-ground-grass': {'-X': G, '+X': G, '-Y': G, '+Y': G},
    'env-toy-ground-edge-straight': {'-X': H, '+X': H, '-Y': D, '+Y': G},
    'env-toy-ground-edge-outer-corner': {'-X': H, '+X': G, '-Y': H, '+Y': G},
    'env-toy-ground-edge-inner-corner': {'-X': D, '+X': H, '-Y': D, '+Y': H},
  };
  for (const id of ids) {
    const prof = borderProfile(id);
    for (const [e, want] of Object.entries(expect[id])) {
      assert.equal(prof[e].str, want, `${id} edge ${e}`);
      assert.ok(prof[e].flat, `${id} edge ${e}: border height is not the common 0.5`);
    }
  }
  // the half-dirt side edges of all three edge tiles are the same profile, so they chain
  const s = borderProfile('env-toy-ground-edge-straight');
  assert.equal(s['-X'].str, s['+X'].str);
});

test('kerb stone: raised, flat-topped, 8 studs long on the grid; pebbles stay below half a stud (own categories)', t => {
  for (const id of idsOf('kerb')) {
    const spec = read(`assets/specs/${id}.json`);
    assert.ok(spec.dimensions[0] > 7.5 && spec.dimensions[0] <= 8.0 && spec.dimensions[2] >= 0.8, id);
    assert.equal(spec.collision.proxies[0].fidelity, 'Box', id);
  }
  assert.ok(read('assets/specs/env-toy-pebbles-a.json').dimensions[2] <= 0.5);
  assert.deepEqual(read('assets/specs/env-toy-pebbles-a.json').collision.proxies, []);
  const kerb = loadGlb('env-toy-kerb-stone');
  if (!kerb) return t.skip('kerb export missing');
  const tops = upTriangles(kerb).filter(u => Math.abs(u.v[0][1] - 1.0) < 0.05 && u.v.every(p => Math.abs(p[1] - 1.0) < 0.05));
  assert.ok(tops.length >= 3, 'kerb has a flat top per stone');
});

// glTF vertices as Blender-space triples (x, -z, y)
function vertsOf(glb) {
  const out = [];
  for (const p of glb.g.meshes[0].primitives) {
    const pos = accessor(glb, p.attributes.POSITION).data;
    for (let i = 0; i < pos.length; i += 3) out.push([pos[i], -pos[i + 2], pos[i + 1]]);
  }
  return out;
}

test('collision proxies fit the mesh: oak trunk proxies match the trunk width, the hedge corner uses two arm boxes', t => {
  for (const id of ['env-toy-oak-small-a', 'env-toy-oak-a', 'env-toy-oak-b', 'env-toy-autumn-oak-a', 'env-toy-oak-large-a', 'env-toy-elf-blossom-tree-a']) {
    const proxy = read(`assets/specs/${id}.json`).collision.proxies[0];
    assert.equal(proxy.fidelity, 'Hull', id);
    const glb = loadGlb(id);
    if (!glb) { t.skip(`${id} export missing`); continue; }
    const H = proxy.sizeStuds[2], levels = new Map();     // trunk rings: z levels with many vertices (stubs and crown blocks have few per level)
    for (const v of vertsOf(glb)) if (v[2] > 0.2 * H) { const k = v[2].toFixed(2); (levels.get(k) ?? levels.set(k, []).get(k)).push(v[0]); }
    const widths = [...levels.values()].filter(xs => xs.length >= 24).map(xs => Math.max(...xs) - Math.min(...xs)).sort((p, q) => p - q);
    assert.ok(widths.length >= 2, `${id}: no trunk rings found`);
    const w = widths[Math.floor(widths.length / 2)];
    assert.ok(Math.abs(w - proxy.sizeStuds[0]) <= 0.2 * proxy.sizeStuds[0], `${id}: trunk ${w.toFixed(1)} wide, proxy ${proxy.sizeStuds[0]}`);
  }
  const corner = read('assets/specs/env-toy-hedge-corner.json').collision;
  assert.equal(corner.proxies.length, 2);
  const area = corner.proxies.reduce((s, p) => s + p.sizeStuds[0] * p.sizeStuds[1], 0);
  assert.ok(area < 0.8 * 5.4 * 5.4, 'the corner proxies must not fill the open quadrant of the L');
  assert.ok(/not collidable/.test(corner.note));
});

test('hedge lumps are seated: every downward face above z 2.5 lies over an upper-block top', t => {
  const glb = loadGlb('env-toy-hedge-straight');
  if (!glb) return t.skip('hedge export missing');
  const tops = upTriangles(glb).filter(u => u.v.every(p => p[1] > 3.3 && p[1] < 3.7)).map(u => u.v);
  const pos = accessor(glb, glb.g.meshes[0].primitives[0].attributes.POSITION).data, idx = accessor(glb, glb.g.meshes[0].primitives[0].indices).data;
  let checked = 0;
  for (let k = 0; k < idx.length; k += 3) {
    const v = [0, 1, 2].map(i => [0, 1, 2].map(c => pos[idx[k + i] * 3 + c]));
    const e1 = v[1].map((x, c) => x - v[0][c]), e2 = v[2].map((x, c) => x - v[0][c]);
    const ny = e1[2] * e2[0] - e1[0] * e2[2];
    if (ny >= 0 || !v.every(p => p[1] > 2.5)) continue;
    checked++;
    for (const p of v) assert.ok(tops.some(tv => inside(p[0], p[2], tv)), `lump underside corner at x=${p[0].toFixed(2)} hangs over nothing`);
  }
  assert.ok(checked >= 2, 'the lump undersides were found');
});

test('grass tuft: consistent winding, every edge shared by two faces is traversed in opposite directions', t => {
  const glb = loadGlb('env-toy-grass-tuft-a');
  if (!glb) return t.skip('tuft export missing');
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION).data, idx = accessor(glb, pr.indices).data;
  const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(',');
  const edges = new Map();                       // undirected edge -> directed traversals
  for (let k = 0; k < idx.length; k += 3) for (let e = 0; e < 3; e++) {
    const a = key(idx[k + e]), b = key(idx[k + (e + 1) % 3]), u = a < b ? `${a}|${b}` : `${b}|${a}`;
    (edges.get(u) ?? edges.set(u, []).get(u)).push(a < b ? 1 : -1);
  }
  let shared = 0;
  for (const [u, dirs] of edges) if (dirs.length === 2) { shared++; assert.equal(dirs[0] + dirs[1], 0, `edge ${u} is traversed in the same direction by both faces (inverted face)`); }
  assert.ok(shared >= 40, `only ${shared} shared edges found`);
});

// consistent winding for every asset of the race batch: edges shared by exactly two faces run in opposite directions.
// threshold = lower bound of shared edges (about 60 % of the measured count): proves the solids are real, not an empty pass.
const sharedEdgeMin = {
  'env-toy-elf-blossom-tree-a': 365, 'env-toy-elf-flower-a': 95, 'env-toy-elf-bush-a': 290, 'env-toy-dwarf-snow-spruce-a': 215, 'env-toy-dwarf-heather-a': 110,
  'env-toy-dwarf-berry-bush-a': 345, 'env-toy-orc-crooked-tree-a': 375, 'env-toy-orc-thorn-bush-a': 145, 'env-toy-orc-rough-tuft-a': 105, 'env-toy-orc-flower-robust-a': 108,
};
function sharedEdges(glb) {
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION).data, idx = accessor(glb, pr.indices).data;
  const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(',');
  const edges = new Map();
  for (let k = 0; k < idx.length; k += 3) for (let e = 0; e < 3; e++) {
    const a = key(idx[k + e]), b = key(idx[k + (e + 1) % 3]), u = a < b ? `${a}|${b}` : `${b}|${a}`;
    (edges.get(u) ?? edges.set(u, []).get(u)).push(a < b ? 1 : -1);
  }
  const bad = [];
  let shared = 0;
  for (const [u, dirs] of edges) if (dirs.length === 2) { shared++; if (dirs[0] + dirs[1] !== 0) bad.push(u); }
  return {shared, bad};
}

test('race pieces: consistent winding (no inverted face) and a real number of shared edges per asset', t => {
  for (const [id, min] of Object.entries(sharedEdgeMin)) {
    assert.ok(id in kit, id);
    const glb = loadGlb(id);
    if (!glb) { t.skip(`${id} export missing`); continue; }
    const {shared, bad} = sharedEdges(glb);
    assert.equal(bad.length, 0, `${id}: ${bad.length} shared edges traversed in the same direction, e.g. ${bad[0]}`);
    assert.ok(shared >= min, `${id}: only ${shared} shared edges (expected at least ${min})`);
  }
});

test('race pieces: every race asset has exactly one realm and its realm id prefix, batch 1 has none', () => {
  const race = Object.keys(kit).filter(raceRealm);
  assert.equal(race.length, 10);
  for (const id of race) assert.deepEqual(read(`assets/catalog/models/${id}.json`).realms, [raceRealm(id)], id);
  for (const id of Object.keys(kit).filter(i => !raceRealm(i))) assert.deepEqual(read(`assets/catalog/models/${id}.json`).realms, [], id);
});

test('race pieces: size and triangle caps follow the brief (trees <= 1000, bushes <= 500, flowers and tufts <= 150), tall elf bush is taller than bush A', () => {
  const cap = id => /tree|spruce/.test(id) ? 1000 : /bush/.test(id) ? 500 : 150;
  for (const id of Object.keys(kit).filter(raceRealm)) assert.ok(read(`assets/specs/${id}.json`).modules[0].triangles <= cap(id), id);
  const tall = read('assets/specs/env-toy-elf-bush-a.json').dimensions, low = read('assets/specs/env-toy-bush-a.json').dimensions;
  assert.ok(tall[2] >= 1.8 * low[2] && tall[0] < low[0], 'the elf bush must be clearly taller and narrower than env-toy-bush-a');
});

// the leaning trunk of the crooked tree is covered by stacked Box proxies: at every height between the first and last measured trunk ring
// (z 2.6 .. 7.4, bounding box interpolated linearly between the bark-coloured rings) a proxy overhangs the visible trunk by at most 0.5 studs
test('crooked tree: stacked trunk proxies follow the lean (overhang per height <= 0.5, no gaps between proxies)', t => {
  const id = 'env-toy-orc-crooked-tree-a', proxies = read(`assets/specs/${id}.json`).collision.proxies;
  assert.ok(proxies.length >= 8 && proxies.every(p => p.fidelity === 'Box'), 'many shorter Box proxies');
  const band = p => [p.centerStuds[2] - p.sizeStuds[2] / 2, p.centerStuds[2] + p.sizeStuds[2] / 2];
  proxies.slice(1).forEach((p, i) => assert.ok(Math.abs(band(p)[0] - band(proxies[i])[1]) < 0.02, 'proxies are stacked without gap or overlap'));
  const glb = loadGlb(id);
  if (!glb) return t.skip('crooked tree export missing');
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION).data, col = accessor(glb, pr.attributes.COLOR_0);
  const rings = [2.6, 5.0, 7.4].map(z => {
    const xs = [], ys = [];
    for (let i = 0; i < pos.length / 3; i++) {
      const r = col.data[i * col.comps], g = col.data[i * col.comps + 1];
      if (r > g * 1.15 && Math.abs(pos[i * 3 + 1] - z) < 0.02) { xs.push(pos[i * 3]); ys.push(-pos[i * 3 + 2]); }
    }
    assert.ok(xs.length >= 4, `trunk ring at z ${z} found`);
    return {z, x: [Math.min(...xs), Math.max(...xs)], y: [Math.min(...ys), Math.max(...ys)]};
  });
  const at = z => {
    const k = z <= rings[1].z ? 0 : 1, a = rings[k], b = rings[k + 1], u = (z - a.z) / (b.z - a.z), m = (p, q) => p.map((v, i) => v + (q[i] - v) * u);
    return {x: m(a.x, b.x), y: m(a.y, b.y)};
  };
  let worst = 0;
  for (const p of proxies) {
    const [lo, hi] = band(p);
    for (let j = 0; j <= 10; j++) {
      const z = lo + (hi - lo) * j / 10;
      if (z < 2.6 || z > 7.4) continue;
      const s = at(z), c = p.centerStuds, h = p.sizeStuds;
      const over = Math.max(s.x[0] - (c[0] - h[0] / 2), c[0] + h[0] / 2 - s.x[1], s.y[0] - (c[1] - h[1] / 2), c[1] + h[1] / 2 - s.y[1]);
      worst = Math.max(worst, over);
      assert.ok(over <= 0.5, `${p.name} at z ${z.toFixed(2)}: overhangs the trunk by ${over.toFixed(2)}`);
      assert.ok(c[0] - h[0] / 2 <= s.x[0] + 0.1 && c[0] + h[0] / 2 >= s.x[1] - 0.1 && c[1] - h[1] / 2 <= s.y[0] + 0.1 && c[1] + h[1] / 2 >= s.y[1] - 0.1, `${p.name} at z ${z.toFixed(2)}: trunk sticks out of the proxy`);
    }
  }
  assert.ok(worst > 0.05, 'the check measured real overhang');
});

// attachment: split the mesh into parts (vertex-connected solids); every part must touch another part (bounding boxes, 0.02 tolerance)
// and the whole must be connected to the ground (a part reaching z <= 0.02): nothing floats
function parts(glb) {
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION).data, idx = accessor(glb, pr.indices).data;
  const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(','), parent = new Map();
  const find = k => { while (parent.get(k) !== k) { parent.set(k, parent.get(parent.get(k))); k = parent.get(k); } return k; };
  for (const i of idx) if (!parent.has(key(i))) parent.set(key(i), key(i));
  for (let k = 0; k < idx.length; k += 3) for (const e of [1, 2]) parent.set(find(key(idx[k])), find(key(idx[k + e])));
  const boxes = new Map();
  for (const i of new Set(idx)) {
    const r = find(key(i)), b = boxes.get(r) ?? boxes.set(r, {lo: [1e9, 1e9, 1e9], hi: [-1e9, -1e9, -1e9]}).get(r);
    for (let c = 0; c < 3; c++) { const v = pos[i * 3 + c]; b.lo[c] = Math.min(b.lo[c], v); b.hi[c] = Math.max(b.hi[c], v); }
  }
  return [...boxes.values()].map(b => ({lo: [b.lo[0], -b.hi[2], b.lo[1]], hi: [b.hi[0], -b.lo[2], b.hi[1]]}));   // Blender frame
}
test('flowers: every part (stem, leaf, petal, centre) is attached to the rest and the whole stands on the ground', t => {
  for (const id of ['env-toy-elf-flower-a', 'env-toy-orc-flower-robust-a']) {
    const glb = loadGlb(id);
    if (!glb) { t.skip(`${id} export missing`); continue; }
    const ps = parts(glb), tol = 0.02;
    assert.ok(ps.length >= 8, `${id}: ${ps.length} parts`);
    const touch = (a, b) => [0, 1, 2].every(c => a.lo[c] <= b.hi[c] + tol && b.lo[c] <= a.hi[c] + tol);
    const seen = new Set(ps.map((p, i) => i).filter(i => ps[i].lo[2] <= tol)), queue = [...seen];
    assert.ok(seen.size >= 1, `${id}: nothing reaches the ground`);
    while (queue.length) { const a = queue.pop(); ps.forEach((p, i) => { if (!seen.has(i) && touch(ps[a], p)) { seen.add(i); queue.push(i); } }); }
    assert.equal(seen.size, ps.length, `${id}: ${ps.length - seen.size} part(s) float free of stem and ground`);
    assert.ok(ps.every(p => p.lo[2] >= -0.03), `${id}: a part sinks below the ground`);
  }
});
