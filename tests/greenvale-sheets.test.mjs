import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const texDir = path.join(root, 'assets/textures/greenvale');
const exportDir = path.join(root, 'assets/export');

function pngHeader(file) {
  const b = fs.readFileSync(file);
  assert.equal(b.subarray(1, 4).toString(), 'PNG');
  return { w: b.readUInt32BE(16), h: b.readUInt32BE(20), depth: b[24], ctype: b[25] };
}

// albedo and normal are RGB (colour type 2), roughness is grey (0); never an alpha channel (types 4/6).
for (const sheet of ['greenvale-trim', 'greenvale-interior-trim', 'greenvale-stone-trim']) {
  for (const [kind, ctype] of [['albedo', 2], ['normal', 2], ['roughness', 0]]) {
    test(`${sheet}-${kind}.png is 1024x1024 8-bit, colour type ${ctype}`, () => {
      const h = pngHeader(path.join(texDir, `${sheet}-${kind}.png`));
      assert.deepEqual(h, { w: 1024, h: 1024, depth: 8, ctype });
    });
  }
}

// Convention rules 5/8: one material per mesh object. Export GLBs are generated and git-ignored, so this only runs where they exist.
function glbJson(file) {
  const b = fs.readFileSync(file);
  return JSON.parse(b.subarray(20, 20 + b.readUInt32LE(12)).toString('utf8'));
}
// Only the trim-sheet ids (TRIM_IDS, read from gv_lib.py); other assets may still use several flat palette materials.
const lib = fs.readFileSync(path.join(root, 'tools/gen/gv_lib.py'), 'utf8');
const TRIM = lib.match(/^TRIM_IDS = \{([\s\S]*?)\}/m)[1].match(/env-[a-z0-9-]+/g);
const glbs = TRIM.map((id) => `${id}.glb`).filter((f) => fs.existsSync(path.join(exportDir, f)));
for (const f of glbs) {
  test(`${f}: every mesh uses at most one material`, () => {
    const g = glbJson(path.join(exportDir, f));
    for (const m of g.meshes ?? []) {
      const mats = new Set(m.primitives.map((p) => p.material));
      assert.ok(mats.size <= 1, `${m.name}: ${mats.size} materials`);
    }
  });
}
