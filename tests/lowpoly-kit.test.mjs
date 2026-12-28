import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Re-runs tools/gen/characters/export_lowpoly_kit.py into a temporary folder and re-reads its GLB and manifest.
const STUD_M = 0.28;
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
  return { gltf, rows, bytes: b.length };
}

test('low-poly kit export writes the committed manifest and a GLB with sRGB vertex colours', (t) => {
  if (!blender) return t.skip('no Blender on PATH (run through mise)');
  const dir = mkdtempSync(join(tmpdir(), 'eldoria-lowpoly-kit-'));
  try {
    const manifest = join(dir, 'manifest.luau');
    const run = spawnSync(blender, ['--background', '--factory-startup', '--disable-autoexec', '--python-exit-code', '1', '--python',
      'tools/gen/characters/export_lowpoly_kit.py', '--', '--out', dir, '--manifest', manifest], { encoding: 'utf8', maxBuffer: 64e6 });
    assert.equal(run.status, 0, run.stdout.slice(-3000) + run.stderr.slice(-3000));
    const text = read(manifest);
    assert.equal(text, read('src/server/KitManifestLowpolyHumanM.luau'), 'the committed manifest is stale');

    const { gltf, rows, bytes } = readGlb(join(dir, 'kit_lowpoly_human_m.glb'));
    assert.ok(bytes <= 20e6, `${bytes} bytes`);
    const nodes = new Map(gltf.nodes.map((n) => [n.name, n]));
    const listed = [...text.matchAll(/^\t\t\[?"?([\w.-]+__\w+)"?\]? = \{\n([\s\S]*?)\n\t\t\},$/gm)];
    assert.equal(listed.length, nodes.size, 'meshes of the manifest and nodes of the GLB');
    for (const [, name, body] of listed) {
      const node = nodes.get(name);
      assert.ok(node, name);
      assert.ok(!node.rotation && !node.scale && !node.translation && !node.matrix, `${name}: not at identity`);
      const p = rows(gltf.meshes[node.mesh].primitives[0].attributes.POSITION);
      const size = body.match(/size = \{ (.*) \}/)[1].split(',').map(Number);
      for (let i = 0; i < 3; i++) {
        const wide = (Math.max(...p.map((v) => v[i])) - Math.min(...p.map((v) => v[i]))) / STUD_M;
        assert.ok(Math.abs(wide - size[i]) < 0.001, `${name}: size ${wide} != ${size[i]}`);
      }
    }
    // Known palette colours: read as sRGB they must be the hex value, within the facet variation.
    const known = { outfit__trapper__UpperTorso__fixed: '3f5a63', outfit__plate__UpperTorso__fixed: 'aeb6bd', footwear__boots__LeftFoot__fixed: '33231a', body__trousers__LeftUpperLeg__fixed: '4a4038' };
    for (const [name, hex] of Object.entries(known)) {
      const want = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
      const colours = rows(gltf.meshes[nodes.get(name).mesh].primitives[0].attributes.COLOR_0);
      const gap = Math.min(...colours.map((c) => Math.max(...want.map((v, i) => Math.abs(v - c[i])))));
      assert.ok(gap < 0.012, `${name}: ${hex} not found, nearest is ${gap} away`);
    }
    // Bare skin is close to the tint itself: MeshPart.Color multiplies it.
    const skin = rows(gltf.meshes[nodes.get('body__base__LeftFoot__skin').mesh].primitives[0].attributes.COLOR_0);
    assert.ok(skin.every((c) => c.slice(0, 3).every((v) => v > 0.9 && v <= 1)), 'skin is not a ratio to the tint');
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
