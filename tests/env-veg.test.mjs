import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const specDir = path.join(root, 'assets', 'specs');
const ids = fs.readdirSync(specDir).filter(f => /^env-veg-.*\.json$/.test(f) && f !== 'env-veg-scatter-guide.json').map(f => f.slice(0, -5)).sort();
const guide = JSON.parse(fs.readFileSync(path.join(specDir, 'env-veg-scatter-guide.json'), 'utf8'));
const spec = id => JSON.parse(fs.readFileSync(path.join(specDir, id + '.json'), 'utf8'));

test('vegetation kit has the expected breadth', () => {
  assert.ok(ids.length >= 120, `only ${ids.length} specs`);
  for (const g of ['trees', 'shrubs', 'flowers', 'ground']) assert.ok(Object.values(guide.assets).some(a => a.group === g), g);
});

test('guide lists exactly the spec ids', () => {
  assert.deepEqual(Object.keys(guide.assets).sort(), ids);
});

test('guide entries are complete and cluster partners resolve', () => {
  for (const [id, a] of Object.entries(guide.assets)) {
    assert.ok(a.realms.length > 0 && a.biome && a.ground, id);
    assert.equal(a.densityPer100x100.length, 2, id);
    assert.ok(a.densityPer100x100[0] <= a.densityPer100x100[1], id);
    assert.ok(a.scaleRange[0] <= a.scaleRange[1], id);
    assert.ok(a.maxSlopeDeg >= 0 && a.maxSlopeDeg <= 90, id);
    assert.ok(a.minSpacingStuds > 0, id);
    for (const c of a.clusterWith) assert.ok(fs.existsSync(path.join(specDir, c + '.json')), `${id} -> ${c}`);
  }
});

test('specs respect budgets, streaming extent and trees have LODs and collision', () => {
  for (const id of ids) {
    const s = spec(id);
    const tris = s.modules[0].triangles;
    assert.ok(tris > 0 && tris <= s.maxTriangles, `${id} ${tris}/${s.maxTriangles}`);
    assert.ok(Math.max(...s.dimensions.slice(0, 2)) < 64 || /waived/.test(s.streaming), `${id} extent`);
    if (guide.assets[id].group === 'trees') {
      assert.ok(tris <= 3800, `${id} tree LOD0 budget`);
      assert.ok(s.lods && s.lods.lod1 && s.lods.lod2, `${id} lods`);
      assert.equal(guide.assets[id].collision.startsWith('trunk-only'), !id.includes('sapling'), id);
    }
  }
});

test('trim sheets (base + ash, frost, lumen) are 1024x1024 without alpha', () => {
  for (const [sheet, k] of ['env-veg-trim', 'env-veg-ash-trim', 'env-veg-frost-trim', 'env-veg-lumen-trim'].flatMap(s => ['albedo', 'normal', 'roughness'].map(k => [s, k]))) {
    const b = fs.readFileSync(path.join(root, 'assets', 'textures', 'envveg', `${sheet}-${k}.png`));
    assert.equal(b.toString('latin1', 1, 4), 'PNG');
    assert.equal(b.readUInt32BE(16), 1024);
    assert.equal(b.readUInt32BE(20), 1024);
    assert.equal(b[24], 8);
    assert.equal(b[25], k === "roughness" ? 0 : 2, `${k}: albedo/normal RGB (2), roughness greyscale (0); never alpha`);
  }
});

test('every asset names a sheet that exists and the spec agrees', () => {
  for (const [id, a] of Object.entries(guide.assets)) {
    assert.ok(['base', 'ash', 'frost', 'lumen'].includes(a.sheet), id);
    const sp = spec(id);
    assert.ok(sp.textures.sheet.startsWith(a.sheet === 'base' ? 'env-veg-trim ' : `env-veg-${a.sheet}-trim `), `${id}: ${sp.textures.sheet}`);
  }
});

function readGlb(file) {
  const b = fs.readFileSync(file);
  const jl = b.readUInt32LE(12);
  return {j: JSON.parse(b.toString('utf8', 20, 20 + jl)), bin: b.subarray(28 + jl)};
}

function uvRange(g, accIdx) {
  const acc = g.j.accessors[accIdx];
  const bv = g.j.bufferViews[acc.bufferView];
  assert.equal(acc.componentType, 5126);
  const stride = bv.byteStride || 8;
  const off = (bv.byteOffset || 0) + (acc.byteOffset || 0);
  let lo = Infinity, hi = -Infinity;
  for (let i = 0; i < acc.count; i++) for (let k = 0; k < 2; k++) {
    const v = g.bin.readFloatLE(off + i * stride + k * 4);
    lo = Math.min(lo, v); hi = Math.max(hi, v);
  }
  return [lo, hi];
}

test('exported GLB UVs stay inside 0..1 (exports are git-ignored: skipped when absent)', t => {
  const dir = path.join(root, 'assets', 'export');
  let checked = 0;
  for (const id of ids) {
    for (const suffix of ['', '-lod1', '-lod2']) {
      const f = path.join(dir, `${id}${suffix}.glb`);
      if (!fs.existsSync(f)) continue;
      const g = readGlb(f);
      for (const m of g.j.meshes) for (const p of m.primitives) {
        const [lo, hi] = uvRange(g, p.attributes.TEXCOORD_0);
        assert.ok(lo >= -1e-4 && hi <= 1 + 1e-4, `${id}${suffix}: uv ${lo} .. ${hi}`);
        checked++;
      }
    }
  }
  if (!checked) t.skip('no exports on disk');
});

test('collision spec: trees have trunk-only hull proxies, everything else has none', () => {
  let trunks = 0;
  for (const id of Object.keys(guide.assets)) {
    const c = spec(id).collision;
    assert.ok(c && 'export' in c && typeof c.note === 'string', `${id} has a collision block`);
    const isTree = guide.assets[id].group === 'trees' && !id.includes('sapling');
    if (isTree) {
      trunks++;
      assert.ok(c.export && c.export.endsWith(`${id}-collision.glb`), `${id} trunk collision export`);
      assert.ok(c.proxies.length >= 1 && c.proxies.every((p) => p.fidelity === 'Hull' && /trunk/i.test(p.name)), `${id} trunk hull proxies only`);
      assert.ok(/canopy|crown|leaves/i.test(c.note), `${id} note says the canopy never collides`);
      assert.ok(c.proxies.every((p) => p.triangles <= 200), `${id} proxy triangle budget`);
    } else {
      assert.equal(c.export, null, `${id} must not have a collision export (foliage, flowers, ground cover, saplings, props)`);
      assert.deepEqual(c.proxies, [], `${id} no proxies`);
    }
  }
  assert.ok(trunks >= 20, 'trunk collision present for the trees');
});
