import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const has = f => fs.existsSync(path.join(root, f));

// Bounds of the replaced models relative to their pivot, Blender axes (x, y, z): per part centre - pivot +- size/2 from
// tools/studio/vr_kit_manifest.luau (Roblox Y-up, so y = -Roblox z).
const crags = {
  'env-toypeak-crag-brow': ['env-dwarfkit-rock-brow', [-79.616, -17.445, 0], [81.715, 52.046, 59.051]],
  'env-toypeak-crag-flank-a': ['env-dwarfkit-rock-flank-a', [-47.902, -40.261, 0], [49.668, 26.103, 129.718]],
  'env-toypeak-crag-flank-b': ['env-dwarfkit-rock-flank-b', [-41.683, -35.292, 0], [40.37, 26.143, 108.618]],
  'env-toypeak-crag-shoulder': ['env-dwarfkit-rock-shoulder', [-37.276, -15.216, 0], [36.039, 34.082, 76.2]],
  'env-toypeak-crag-talus': ['env-dwarfkit-rock-talus', [-25.194, -13.151, 0], [21.599, 12.677, 17.011]],
  'env-toypeak-crag-postern': ['env-dwarfkit-rock-postern', [-23.114, -12.484, 0], [25.298, 14.024, 62.005]],
  'env-toypeak-turret-a': ['env-dwarfkit-turret', [-10.45, -10.45, 0], [10.45, 2, 72]],
  'env-toypeak-battlement-ledge-a': ['env-dwarfkit-battlement-ledge', [-12, -4, 0], [12, 4, 13.4]],
  'env-toypeak-crown-gable-a': ['env-dwarfkit-crown-gable', [-26, -2.4, 0], [26, 6, 51.975]],
};
const peaks = {
  'env-toypeak-backdrop-a': ['env-peak-a', [-749.788, -501.688, 0], [751.375, 501.552, 617.678]],
  'env-toypeak-backdrop-b': ['env-peak-b', [-671.599, -429.631, 0], [671.177, 431.362, 486.376]],
  'env-toypeak-backdrop-c': ['env-peak-c', [-621.266, -432.486, 0], [621.363, 431.407, 690.678]],
  'env-toypeak-backdrop-d': ['env-peak-d', [-696.289, -351.283, 0], [701.355, 351.395, 289.535]],
};
// the cave has no manifest entry: bounds measured on the visible meshes of the old .blend
const cave = {'env-surprise-elf-glow-cave-mouth-b': ['env-surprise-elf-glow-cave-mouth', [-19.894, -12.71, 0], [18.413, 18.523, 23.479]]};
const all = {...crags, ...peaks, ...cave};

// the UPLOADED table of the generator is the source of the Roblox Model ids
const generator = fs.readFileSync(path.join(root, 'tools/gen/toy_peak_replacements.py'), 'utf8');
const uploaded = Object.fromEntries([...generator.match(/^UPLOADED = \{([\s\S]*?)^\}/m)[1].matchAll(/"([^"]+)": "(\d+)"/g)].map(m => [m[1], m[2]]));

test('replacements keep the bounds of the replaced models, within their triangle and size caps', () => {
  for (const [id, [old, lo, hi]] of Object.entries(all)) {
    const spec = read(`assets/specs/${id}.json`), oldSpec = read(`assets/specs/${old}.json`);
    const backdrop = id.includes('backdrop');
    for (let i = 0; i < 3; i++) {
      const tol = backdrop ? 0.02 * (hi[i] - lo[i]) : 1.0;
      assert.ok(Math.abs(spec.boundsStuds.min[i] - lo[i]) <= tol, `${id} min ${i}: ${spec.boundsStuds.min[i]} vs ${lo[i]}`);
      assert.ok(Math.abs(spec.boundsStuds.max[i] - hi[i]) <= tol, `${id} max ${i}: ${spec.boundsStuds.max[i]} vs ${hi[i]}`);
    }
    // cross-check of the stored numbers against the old spec (the dwarf kit specs list [width, depth, height])
    const size = hi.map((v, i) => v - lo[i]);
    oldSpec.dimensions.forEach((d, i) => assert.ok(Math.abs(d - size[i]) <= (backdrop ? 0.02 * size[i] : 1.0), `${old} dim ${i}: ${d} vs ${size[i]}`));
    assert.ok(spec.modules.every(m => m.triangles > 0 && m.triangles <= 3000 && m.extentStuds.every(e => e <= 2048)), id);
    assert.ok(/^-Y in Blender/.test(spec.front), id);
  }
});

test('sources and sidecars exist, sidecar and table ids match the generator, and the replaced sidecars are marked', () => {
  assert.deepEqual(Object.keys(uploaded).sort(), Object.keys(all).sort());
  const table = fs.readFileSync(path.join(root, 'assets/catalog/toy-replacement-models.md'), 'utf8');
  const rows = Object.fromEntries([...table.matchAll(/^\| (env-[\w-]+) \| env-[\w-]+ \| (\d+) \|/gm)].map(m => [m[1], m[2]]));
  assert.deepEqual(rows, uploaded);
  for (const [id, [old]] of Object.entries(all)) {
    assert.ok(has(`assets/source/${id}.blend`), id);
    const side = read(`assets/catalog/models/${id}.json`), oldSide = read(`assets/catalog/models/${old}.json`);
    assert.deepEqual(side.ids, [{type: 'Model', id: uploaded[id], state: 'current'}], id);
    assert.ok(side.notes.includes(`Model ${uploaded[id]}`) && /owner review pending/.test(side.notes) && /walking not checked/.test(side.notes), id);
    assert.ok(read(`assets/specs/${id}.json`).textures.studioStatus.includes(`Model ${uploaded[id]}`), id);
    assert.equal(oldSide.supersededBy, id, `${old} is not marked`);
    assert.ok(has(`assets/source/${old}.blend`) && has(`assets/specs/${old}.json`), `${old} must not be deleted`);
  }
});

test('collision policy: the same Box proxies as the replaced fortress models', () => {
  for (const [id, [old]] of Object.entries(crags)) {
    const spec = read(`assets/specs/${id}.json`), before = read(`assets/specs/${old}.json`);
    assert.deepEqual(spec.collision.proxies.map(p => p.name), before.collision.proxies.map(p => p.name), id);
    assert.equal(spec.collision.export, `assets/export/${id}-collision.glb`);
    assert.ok(spec.surfaceCoverage > 0 && spec.surfaceCoverage <= 1, id);
  }
});

test('backdrop ranges: four meshes like the old ones, no collision', () => {
  for (const [id, [old]] of Object.entries(peaks)) {
    const spec = read(`assets/specs/${id}.json`);
    assert.equal(spec.modules.length, read(`assets/specs/${old}.json`).modules.length, id);
    assert.equal(spec.collision.export, null);
    assert.deepEqual(spec.collision.proxies, []);
    assert.equal(spec.collisionSpec.farLod, true);
  }
});

test('cave: same tunnel lane and snap points, surface coverage at least 0.25, lane free', () => {
  const [[id, [old]]] = Object.entries(cave);
  const spec = read(`assets/specs/${id}.json`), before = read(`assets/specs/${old}.json`);
  assert.deepEqual(spec.snapPoints, before.snapPoints);
  const lane = before.collisionSpec.passable[0], now = spec.collisionSpec.passable[0];
  assert.equal(now.name, lane.name);
  for (const k of ['centerStuds', 'sizeStuds']) now[k].forEach((v, i) => assert.ok(Math.abs(v - lane[k][i]) <= 0.01, `${k} ${i}`));
  assert.deepEqual(now.blockedBy, []);
  assert.ok(spec.collisionSpec.surfaceCoverage >= 0.25);
  assert.equal(spec.visualClearance[0].name, lane.name);
});

// ---- openings against the exported visual mesh
function triBox(tri, lo, hi) {
  const c = lo.map((v, i) => (v + hi[i]) / 2), h = lo.map((v, i) => (hi[i] - v) / 2 - 1e-3);
  const v = tri.map(q => q.map((x, i) => x - c[i]));
  for (let i = 0; i < 3; i++) if (Math.min(...v.map(q => q[i])) > h[i] || Math.max(...v.map(q => q[i])) < -h[i]) return false;
  const sub = (a, b) => a.map((x, i) => x - b[i]);
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const edges = [sub(v[1], v[0]), sub(v[2], v[1]), sub(v[0], v[2])];
  const axes = [[1, 0, 0], [0, 1, 0], [0, 0, 1]].flatMap(a => edges.map(e => cross(a, e)));
  axes.push(cross(edges[0], edges[1]));
  for (const a of axes) {
    if (Math.hypot(...a) < 1e-9) continue;
    const d = v.map(q => q[0] * a[0] + q[1] * a[1] + q[2] * a[2]);
    const r = h.reduce((s, x, i) => s + x * Math.abs(a[i]), 0);
    if (Math.min(...d) > r || Math.max(...d) < -r) return false;
  }
  return true;
}

function glb(file) {
  const b = fs.readFileSync(file), n = b.readUInt32LE(12), json = JSON.parse(b.toString('utf8', 20, 20 + n));
  return {json, bin: b.subarray(20 + n + 8)};
}

// glTF (X, Y, Z) = Blender (x, z, -y)
function glbTriangles(file) {
  const {json: g, bin} = glb(file), out = [];
  const read = i => {
    const a = g.accessors[i], view = g.bufferViews[a.bufferView];
    const [fn, size] = {5126: ['readFloatLE', 4], 5123: ['readUInt16LE', 2], 5125: ['readUInt32LE', 4]}[a.componentType];
    const width = {SCALAR: 1, VEC3: 3}[a.type], stride = view.byteStride ?? width * size;
    const start = (view.byteOffset ?? 0) + (a.byteOffset ?? 0);
    return Array.from({length: a.count}, (_, k) => Array.from({length: width}, (_, j) => bin[fn](start + k * stride + j * size)));
  };
  for (const node of g.nodes) {
    if (node.mesh === undefined) continue;
    assert.ok(!node.rotation && !node.translation && !node.scale, 'identity nodes expected');
    for (const p of g.meshes[node.mesh].primitives) {
      const pos = read(p.attributes.POSITION).map(([x, y, z]) => [x, -z, y]), idx = read(p.indices).map(q => q[0]);
      for (let i = 0; i < idx.length; i += 3) out.push([pos[idx[i]], pos[idx[i + 1]], pos[idx[i + 2]]]);
    }
  }
  return out;
}

test('openings are declared free, with a negative control, and the postern door has the stated volume', () => {
  for (const id of Object.keys(all)) {
    const spec = read(`assets/specs/${id}.json`);
    for (const o of spec.visualClearance ?? []) {
      assert.deepEqual(o.blockedBy, [], `${id} ${o.name}`);
      assert.ok(o.visualTriangles === 0 && o.negativeControl.blockTriangles > 0 && o.negativeControl.enclosedPoints > 0, `${id} ${o.name}`);
    }
  }
  const door = read('assets/specs/env-toypeak-crag-postern.json').visualClearance[0];
  assert.deepEqual([door.centerStuds, door.sizeStuds], [[0, -6.5, 6], [10, 15, 12]]);
  const block = [[0, -6, 2], [2, -6, 2], [0, -6, 4]];
  assert.ok(triBox(block, [-5, -14, 0], [5, 1, 12]), 'the box test must report a triangle inside');
});

test('exported GLBs, when present: COLOR_0, spec triangle count, free openings, collision boxes', () => {
  for (const id of Object.keys(all)) {
    const f = path.join(root, 'assets', 'export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;     // exports are git-ignored: run `assets prepare <id>` first
    const spec = read(`assets/specs/${id}.json`);
    let tris = 0;
    for (const m of glb(f).json.meshes) for (const p of m.primitives) { assert.ok('COLOR_0' in p.attributes, `${id} lacks COLOR_0`); tris += glb(f).json.accessors[p.indices].count / 3; }
    assert.equal(tris, spec.modules.reduce((s, m) => s + m.triangles, 0), id);
    for (const o of spec.visualClearance ?? []) {
      const lo = o.centerStuds.map((c, i) => c - o.sizeStuds[i] / 2), hi = o.centerStuds.map((c, i) => c + o.sizeStuds[i] / 2);
      assert.equal(glbTriangles(f).filter(t => triBox(t, lo, hi)).length, 0, `${id} ${o.name} is obstructed`);
    }
    if (spec.collision.proxies.length) {
      const col = path.join(root, 'assets', 'export', `${id}-collision.glb`);
      assert.ok(fs.existsSync(col), `${id} collision GLB`);
      assert.equal(glb(col).json.meshes.length, spec.collision.proxies.length, id);
    }
  }
});
