import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Re-runs tools/gen/creatures/export_wildlife.py into a temporary folder and re-reads its GLBs and manifest.
const STUD_M = 0.28;
const SPECIES = {
  Deer: 'deer', RoeDeer: 'roedeer', Rabbit: 'rabbit', Wolf: 'wolf', Pig: 'pig', Sheep: 'sheep', Goat: 'goat', Cow: 'cow',
  Horse: 'horse', Hen: 'hen', Rooster: 'rooster', Goose: 'goose',
};
const CLIPS = { Quad: ['idle', 'walk'], Bird: ['idle', 'walk', 'peck', 'flap', 'run'] };
// quadrupeds with their own graze, rest, walk and run (tools/gen/creatures/quad_motion.py)
const OWN = { Wolf: ['graze', 'rest', 'stroll', 'run', 'pounce', 'death'], Pig: ['graze', 'rest', 'stroll', 'run'], Sheep: ['graze', 'rest', 'stroll', 'run'], Goat: ['graze', 'rest', 'stroll', 'run'], Cow: ['graze', 'rest', 'stroll', 'run'], Horse: ['graze', 'rest', 'stroll', 'run'], Deer: ['graze', 'lie', 'drink', 'lookback', 'shake'], Rabbit: ['nibble', 'loaf', 'sit', 'groom'] };
const MAX_BYTES = 20e6; // Roblox upload limit
const read = (p) => readFileSync(p, 'utf8').replaceAll('\r\n', '\n');
const blender = [process.env.BLENDER, process.env.BLENDER_EXE, 'blender']
  .filter(Boolean)
  .find((c) => spawnSync(c, ['--version'], { encoding: 'utf8' }).status === 0);

function readGlb(path) {
  const b = readFileSync(path);
  const jsonLength = b.readUInt32LE(12);
  const gltf = JSON.parse(b.toString('utf8', 20, 20 + jsonLength));
  const bin = b.subarray(28 + jsonLength);
  const rows = (index) => {
    const a = gltf.accessors[index];
    const view = gltf.bufferViews[a.bufferView];
    const n = { VEC2: 2, VEC3: 3 }[a.type];
    const [size, get] = { 5126: [4, (o) => bin.readFloatLE(o)], 5123: [2, (o) => bin.readUInt16LE(o) / 65535] }[a.componentType];
    const start = (view.byteOffset ?? 0) + (a.byteOffset ?? 0);
    const stride = view.byteStride ?? n * size;
    return Array.from({ length: a.count }, (_, i) => Array.from({ length: n }, (_, k) => get(start + i * stride + k * size)));
  };
  const image = (index) => {
    const view = gltf.bufferViews[gltf.images[index].bufferView];
    return bin.subarray(view.byteOffset ?? 0, (view.byteOffset ?? 0) + view.byteLength);
  };
  return { gltf, rows, image, bytes: b.length };
}

const vectors = (text, key) => [...text.matchAll(new RegExp(`${key} = Vector3\\.new\\(([^)]*)\\)`, 'g'))].map((m) => m[1].split(',').map(Number));
const near = (a, b, tolerance, what) => a.forEach((v, i) => assert.ok(Math.abs(v - b[i]) <= tolerance, `${what}: ${a} != ${b}`));

test('wildlife export writes palette-textured, named GLBs and the committed manifest', (t) => {
  if (!blender) return t.skip('no Blender on PATH (run through mise)');
  const dir = mkdtempSync(join(tmpdir(), 'eldoria-wildlife-'));
  try {
    const manifestPath = join(dir, 'WildlifeManifest.luau');
    writeFileSync(manifestPath, 'return { Wolf = { assetId = 12345 } }\n');
    const run = spawnSync(blender, ['--background', '--factory-startup', '--disable-autoexec', '--python-exit-code', '1',
      '--python', 'tools/gen/creatures/export_wildlife.py', '--', '--out', dir, '--manifest', manifestPath], { encoding: 'utf8' });
    assert.equal(run.status, 0, run.stdout + run.stderr);

    const manifest = read(manifestPath);
    const noIds = (s) => s.replaceAll(/assetId = \d+/g, 'assetId = 0');
    assert.equal(noIds(manifest), noIds(read('src/shared/Eldoria/WildlifeManifest.luau')), 'committed manifest is stale');
    assert.match(manifest, /Wolf = \{\n\t\tassetId = 12345,/, 'a nonzero id must survive regeneration');

    const blocks = manifest.split(/\n\t(?=\w+ = \{\n\t\tassetId)/).slice(1);
    assert.equal(blocks.length, Object.keys(SPECIES).length);
    for (const block of blocks) {
      const key = block.match(/^\w+/)[0];
      const id = `creatures-${SPECIES[key]}-v1`;
      const spec = JSON.parse(read(`assets/specs/${id}.json`));
      const names = spec.parts.map((p) => `${id}__${p.name.slice(spec.creature.length + 1)}`);
      const { gltf, rows, image, bytes } = readGlb(join(dir, `${id}.glb`));
      assert.deepEqual(gltf.nodes.map((n) => n.name).sort(), [...names].sort());
      assert.ok(bytes < MAX_BYTES, `${id}: ${bytes} bytes`);
      assert.equal(gltf.materials.length, 1);
      const pbr = gltf.materials[0].pbrMetallicRoughness;
      const maps = [pbr.baseColorTexture, gltf.materials[0].normalTexture, pbr.metallicRoughnessTexture];
      const images = maps.map((m, i) => {
        assert.ok(m, `${id}: map ${i} missing`);
        return gltf.textures[m.index].source;
      });
      assert.equal(new Set(images).size, 3, `${id}: three separate maps`);
      for (const i of images) {
        const png = image(i);
        assert.equal(gltf.images[i].mimeType, 'image/png');
        assert.equal(png.toString('latin1', 1, 4), 'PNG');
        assert.ok(png.readUInt32BE(16) <= 1024 && png.readUInt32BE(20) <= 1024, `${id}: map size`);
      }

      const partNames = [...block.matchAll(/name = "(\w+)"/g)].map((m) => m[1]);
      const centres = vectors(block, 'center');
      const pivots = vectors(block, 'pivot');
      assert.equal(partNames.length, spec.rigKind === 'Bird' ? 10 : spec.creature === 'Wolf' ? 13 : 12);
      assert.match(block, new RegExp(`rigKind = "${spec.rigKind}"`));
      const lo = [Infinity, Infinity, Infinity];
      const hi = [-Infinity, -Infinity, -Infinity];
      for (const node of gltf.nodes) {
        assert.ok(!node.translation && !node.rotation && !node.scale && !node.matrix, `${node.name} has a transform`);
        const part = spec.parts.find((p) => node.name.endsWith(`__${p.name.slice(spec.creature.length + 1)}`));
        const [primitive, ...rest] = gltf.meshes[node.mesh].primitives;
        assert.equal(rest.length, 0);
        assert.equal(gltf.accessors[primitive.indices].count / 3, part.tris, `${node.name} triangles`);
        assert.equal(primitive.material, 0);
        assert.equal(primitive.attributes.COLOR_0, undefined);
        for (const uv of rows(primitive.attributes.TEXCOORD_0)) {
          assert.ok(uv.every((v) => v >= -1e-5 && v <= 1 + 1e-5), `${node.name}: UV ${uv}`);
        }
        // glTF metres -> Roblox studs: a half turn about Y
        const studs = rows(primitive.attributes.POSITION).map(([x, y, z]) => [-x / STUD_M, y / STUD_M, -z / STUD_M]);
        const min = [0, 1, 2].map((i) => Math.min(...studs.map((v) => v[i])));
        const max = [0, 1, 2].map((i) => Math.max(...studs.map((v) => v[i])));
        near(min.map((v, i) => (v + max[i]) / 2), centres[partNames.indexOf(node.name.split('__')[1])], 0.001, node.name);
        min.forEach((v, i) => { lo[i] = Math.min(lo[i], v); hi[i] = Math.max(hi[i], max[i]); });
      }
      near(lo, spec.bboxStuds.lo, 0.001, `${key} low corner`);
      near(hi, spec.bboxStuds.hi, 0.001, `${key} high corner`);
      partNames.forEach((name, i) => {
        const joint = spec.joints.find((j) => j.childPart === `${spec.creature}_${name}`);
        near(pivots[i], joint.positionStuds, 0.0001, `${key} ${name} pivot`);
        assert.match(block, new RegExp(`name = "${name}",\\n\\t+parent = "${joint.parentPart.replace(`${spec.creature}_`, '')}",\\n\\t+motor = "${joint.name}"`));
      });
      for (const clip of [...CLIPS[spec.rigKind], ...(OWN[key] ?? [])]) assert.match(block, new RegExp(`\\t${clip} = \\{`), `${key} ${clip}`);
      for (const m of block.matchAll(/offsets = \{([^}]*)\}/g)) {
        const offsets = m[1].split(',').map((s) => s.trim()).filter(Boolean).map(Number);
        assert.equal(offsets.length, 64);
        assert.ok(offsets.every(Number.isFinite));
      }
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
