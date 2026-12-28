import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// id: [triangle cap, sidecar category, expected size in studs (x, y, z)]
const kit = {
  'env-toy-oak-a': [1000, 'vegetation', [26, 26, 24]], 'env-toy-spruce-a': [600, 'vegetation', [15, 15, 26]],
  'env-toy-bush-a': [300, 'vegetation', [5.5, 5.5, 3.5]], 'env-toy-grass-tuft-a': [60, 'vegetation', [2.1, 0.8, 1.6]],
  'env-toy-flower-white-a': [120, 'vegetation', [1.4, 1.4, 1.3]], 'env-toy-rock-chunk-a': [150, 'rock', [5, 4, 3]],
  'env-toy-paving-flagstone': [Infinity, 'terrain', [8, 8, 0.5]], 'env-toy-ground-dirt-path': [Infinity, 'terrain', [8, 8, 0.6]],
  'env-toy-ground-grass': [Infinity, 'terrain', [8, 8, 0.5]],
};
const tiles = Object.keys(kit).filter(id => kit[id][1] === 'terrain');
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
    assert.deepEqual(side.ids, [], `${id} must not claim a Roblox id`);
    assert.ok(/not uploaded, not imported/i.test(side.notes) && /reviewed by the implementing agent on 2026-12-27; owner review pending/.test(side.notes), id);
    assert.ok(!/pivot|front -Y|authored in studs/i.test(side.notes), `${id}: no spec facts in sidecar notes`);
    assert.ok(fs.existsSync(path.join(root, `assets/source/${id}.blend`)), id);
    spec.dimensions.forEach((d, i) => assert.ok(Math.abs(d - size[i]) <= 0.12 * size[i], `${id} dim ${i}: ${d} vs ${size[i]}`));
    if (/trunk/.test(JSON.stringify(spec.collision.proxies))) assert.ok(/NOT collidable/.test(spec.collision.note), id);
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
  const comps = {SCALAR: 1, VEC3: 3, VEC4: 4}[a.type], T = {5126: Float32Array, 5123: Uint16Array, 5125: Uint32Array}[a.componentType];
  const copy = bin.buffer.slice(bin.byteOffset + off, bin.byteOffset + off + a.count * comps * T.BYTES_PER_ELEMENT);
  return {data: new T(copy), comps};
}

test('exported GLBs: one mesh, COLOR_0 on every primitive, triangle count equals the spec', () => {
  for (const id of Object.keys(kit)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    assert.equal(glb.g.meshes.length, 1, id);
    for (const p of glb.g.meshes[0].primitives) assert.ok('COLOR_0' in p.attributes, `${id} lacks COLOR_0`);
    const tris = glb.g.meshes[0].primitives.reduce((s, p) => s + glb.g.accessors[p.indices].count / 3, 0);
    assert.equal(tris, read(`assets/specs/${id}.json`).modules[0].triangles, id);
  }
});

test('ground tiles are closed: every point of the tile footprint is covered by an upward-facing top face', () => {
  for (const id of tiles) {
    const glb = loadGlb(id);
    if (!glb) continue;
    const ups = [];
    for (const p of glb.g.meshes[0].primitives) {
      const pos = accessor(glb, p.attributes.POSITION), idx = accessor(glb, p.indices).data;
      for (let t = 0; t < idx.length; t += 3) {
        const v = [0, 1, 2].map(k => [0, 1, 2].map(c => pos.data[idx[t + k] * 3 + c]));
        const e1 = v[1].map((x, c) => x - v[0][c]), e2 = v[2].map((x, c) => x - v[0][c]);
        const ny = e1[2] * e2[0] - e1[0] * e2[2];          // glTF is Y-up
        const len = Math.hypot(e1[1] * e2[2] - e1[2] * e2[1], ny, e1[0] * e2[1] - e1[1] * e2[0]);
        if (len > 1e-9 && ny / len > 0.5) ups.push(v);
      }
    }
    const inside = (x, z, v) => {
      const s = (a, b) => (x - b[0]) * (a[2] - b[2]) - (z - b[2]) * (a[0] - b[0]);
      const d = [s(v[0], v[1]), s(v[1], v[2]), s(v[2], v[0])];
      return d.every(q => q >= -1e-6) || d.every(q => q <= 1e-6);
    };
    let holes = 0, n = 0;
    for (let i = 0; i < 64; i++) for (let j = 0; j < 64; j++, n++) {
      const x = -4 + (i + 0.5) / 8, z = -4 + (j + 0.5) / 8;
      if (!ups.some(v => inside(x, z, v))) holes++;
    }
    assert.equal(holes, 0, `${id}: ${holes}/${n} footprint samples have no upward face`);
  }
});
