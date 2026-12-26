import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dir = path.join(root, 'assets', 'export');
const ids = ['shell', 'roof', 'props', 'door'].map(k => `env-crown-townhouse-${k}`);

function readGlb(file) {
  const b = fs.readFileSync(file);
  const jl = b.readUInt32LE(12);
  return JSON.parse(b.toString('utf8', 20, 20 + jl));
}

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent (the plan tests below never skip)
test('every non-_Neon primitive of the env-crown-* GLBs has COLOR_0', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(dir, `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    for (const m of j.meshes) for (const p of m.primitives) {
      const mat = j.materials[p.material];
      if (mat && /_Neon$/.test(mat.name)) continue;
      assert.ok('COLOR_0' in p.attributes, `${id}: ${m.name} has no COLOR_0`);
      assert.ok(!/trim sheet/i.test(mat.name), `${id}: material ${mat.name}`);
      checked++;
    }
  }
  if (!checked) return t.skip('no env-crown exports on disk');
  console.log(`crown-kit: ${checked} non-Neon primitives with COLOR_0`);
});

// bpy-free plan check (no GLBs, no Blender): the REAL check() of tools/gen/crown_kit_layout.py, positive and with the old broken
// definitions injected (porch x0 = 13.5 reaching into the main room, wing roof hull at z 10.98 reaching into the passage). Never skipped
// for a missing exports folder; the interpreter fallback is the one of tests/wildlife-motion.test.mjs and fails if no Python exists.
function findPython() {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    const r = spawnSync(cmd[0], [...cmd.slice(1), '--version'], { encoding: 'utf8' });
    if (r.status === 0) return cmd;
  }
  return null;
}

function runLayout(flag) {
  const py = findPython();
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the crown plan check cannot run');
  return spawnSync(py[0], [...py.slice(1), 'tools/gen/crown_kit_layout.py', flag], { encoding: 'utf8', cwd: root });
}

test('crown plan check passes: rooms, passage and doorway stay free of colliders and dressing', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /crown townhouse plan OK/);
});

test('crown plan check fails for the old porch x0 and the old wing roof hull (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /positive check: 0 errors/);
  assert.match(r.stdout, /negative check \(old porch x0 = 13\.5\): [1-9]\d* errors/);
  assert.match(r.stdout, /negative check \(old wing roof hull\): [1-9]\d* errors/);
  assert.match(r.stdout, /selftest OK/);
});
