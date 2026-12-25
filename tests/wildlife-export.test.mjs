import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Re-runs tools/gen/creatures/export_wildlife.py into a temporary folder and re-reads its GLBs and manifest.
const STUD_M = 0.28;
const SPECIES = { Deer: 'deer', RoeDeer: 'roedeer', Rabbit: 'rabbit', Wolf: 'wolf' };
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
    const n = { VEC3: 3, VEC4: 4 }[a.type];
    const [size, get] = { 5126: [4, (o) => bin.readFloatLE(o)], 5123: [2, (o) => bin.readUInt16LE(o) / 65535] }[a.componentType];
    const start = (view.byteOffset ?? 0) + (a.byteOffset ?? 0);
    const stride = view.byteStride ?? n * size;
    return Array.from({ length: a.count }, (_, i) => Array.from({ length: n }, (_, k) => get(start + i * stride + k * size)));
  };
  return { gltf, rows };
}

const vectors = (text, key) => [...text.matchAll(new RegExp(`${key} = Vector3\\.new\\(([^)]*)\\)`, 'g'))].map((m) => m[1].split(',').map(Number));
const near = (a, b, tolerance, what) => a.forEach((v, i) => assert.ok(Math.abs(v - b[i]) <= tolerance, `${what}: ${a} != ${b}`));

test('wildlife export writes coloured, named GLBs and the committed manifest', (t) => {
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
      const { gltf, rows } = readGlb(join(dir, `${id}.glb`));
      assert.deepEqual(gltf.nodes.map((n) => n.name).sort(), [...names].sort());
      assert.equal(gltf.materials, undefined);

      const partNames = [...block.matchAll(/name = "(\w+)"/g)].map((m) => m[1]);
      const centres = vectors(block, 'center');
      const pivots = vectors(block, 'pivot');
      assert.equal(partNames.length, 12);
      const lo = [Infinity, Infinity, Infinity];
      const hi = [-Infinity, -Infinity, -Infinity];
      for (const node of gltf.nodes) {
        assert.ok(!node.translation && !node.rotation && !node.scale && !node.matrix, `${node.name} has a transform`);
        const part = spec.parts.find((p) => node.name.endsWith(`__${p.name.slice(spec.creature.length + 1)}`));
        const palette = spec.materials.filter((m) => part.materials.includes(m.name)).map((m) => m.srgb255);
        const [primitive, ...rest] = gltf.meshes[node.mesh].primitives;
        assert.equal(rest.length, 0);
        assert.equal(gltf.accessors[primitive.indices].count / 3, part.tris, `${node.name} triangles`);
        const colours = rows(primitive.attributes.COLOR_0);
        for (const c of colours) {
          assert.ok(palette.some((p) => p.every((v, i) => Math.abs(v - c[i] * 255) <= 1.5)), `${node.name}: colour ${c} is not a spec colour`);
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
      for (const clip of ['idle', 'walk']) assert.match(block, new RegExp(`\\t${clip} = \\{`), `${key} ${clip}`);
      for (const m of block.matchAll(/offsets = \{([^}]*)\}/g)) {
        const offsets = m[1].split(',').map((s) => s.trim()).filter(Boolean).map(Number);
        assert.equal(offsets.length, 16);
        assert.ok(offsets.every(Number.isFinite));
      }
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
