import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dir = path.join(root, 'assets', 'export');
const ids = ['shell', 'top', 'yard', 'door'].map(k => `env-crown-watchtower-${k}`);

function readGlb(file) {
  const b = fs.readFileSync(file);
  const jl = b.readUInt32LE(12);
  return JSON.parse(b.toString('utf8', 20, 20 + jl));
}

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent (the plan tests below never skip)
test('every non-_Neon primitive of the env-crown-watchtower GLBs has COLOR_0', t => {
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
  if (!checked) return t.skip('no env-crown-watchtower exports on disk');
  console.log(`crown-tower: ${checked} non-Neon primitives with COLOR_0`);
});

// bpy-free plan check (no GLBs, no Blender): the REAL check() of tools/gen/crown_tower_layout.py, positive and with broken variants injected.
function findPython() {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    const r = spawnSync(cmd[0], [...cmd.slice(1), '--version'], { encoding: 'utf8' });
    if (r.status === 0) return cmd;
  }
  return null;
}

function runLayout(flag) {
  const py = findPython();
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the crown tower plan check cannot run');
  return spawnSync(py[0], [...py.slice(1), 'tools/gen/crown_tower_layout.py', flag], { encoding: 'utf8', cwd: root });
}

test('crown tower plan check passes: climb column, hatch, doorway and door swing stay free', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /crown watchtower plan OK/);
});

test('crown tower plan check fails for the broken variants (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /positive check: 0 errors/);
  for (const label of ['rock in the door swing', 'deck cover closes the hatch', 'door leaf opens inward', 'lintel named wall', 'collider in the climb column', 'truss reaches the railing']) {
    assert.match(r.stdout, new RegExp(`negative check \\(${label}\\): [1-9]\\d* errors`));
  }
  assert.match(r.stdout, /selftest OK/);
});

test('tools/studio/crown_tower_data.luau is current (regenerate: py -I tools/gen/crown_tower_layout.py --write)', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = fs.readFileSync(path.join(root, 'tools/studio/crown_tower_data.luau'), 'utf8');
  assert.match(text, /Do not edit by hand/);
  assert.match(text, /hingeSign = -1/);
  assert.match(text, /name = "nocontainer_ladder"[^\n]*canCollide = false[^\n]*canQuery = false/);
  assert.match(text, /ladders = \{ \{ position = \{ 0, 18\.05, -7 \}, size = \{ 2, 34\.9, 2 \} \} \}/); // climb volume ends at 35.5, 0.5 above the deck, below the railing top (38.5)
});
