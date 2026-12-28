import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dir = path.join(root, 'assets', 'export');
const names = ['wall', 'corner', 'gate', 'stair', 'tower-base', 'tower-mid', 'tower-crown', 'tower-roof'];
const ids = names.map(k => `env-crownwall-${k}`);

function readGlb(file) {
  const b = fs.readFileSync(file);
  return JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
}

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent (the tests below never skip)
test('env-crownwall GLBs: COLOR_0 on every non-_Neon primitive and at most 3000 triangles per mesh', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(dir, `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    for (const m of j.meshes) {
      let tris = 0;
      for (const p of m.primitives) {
        tris += j.accessors[p.indices].count / 3;
        if (/_Neon$/.test(j.materials[p.material].name)) continue;
        assert.ok('COLOR_0' in p.attributes, `${id}: ${m.name} has no COLOR_0`);
        checked++;
      }
      assert.ok(tris <= 3000, `${id}: ${m.name} has ${tris} triangles`);
    }
  }
  if (!checked) return t.skip('no env-crownwall exports on disk');
});

test('each env-crownwall spec keeps every mesh at 3000 triangles or less and names its grid cells', () => {
  for (const id of ids) {
    const spec = JSON.parse(fs.readFileSync(path.join(root, 'assets/specs', `${id}.json`), 'utf8'));
    for (const m of spec.modules) assert.ok(m.triangles <= 3000, `${id}: ${m.name} ${m.triangles}`);
    assert.equal(spec.grid.cellStuds, 16);
    assert.equal(spec.grid.cells.length, /gate|stair/.test(id) ? 2 : 1);
  }
});

function findPython() {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd[0], [...cmd.slice(1), '--version'], {encoding: 'utf8'}).status === 0) return cmd;
  }
  return null;
}

function runLayout(flag) {
  const py = findPython();
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the castle wall check cannot run');
  return spawnSync(py[0], [...py.slice(1), 'tools/gen/crown_wall_layout.py', flag], {encoding: 'utf8', cwd: root});
}

test('castle wall check passes for the modules, the gate line and the closed ring', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /gate_line: 5 walkway modules, 4 links, 2 open ends, access ladder/);
  assert.match(r.stdout, /ring: 15 walkway modules, 15 links, 0 open ends, access ladder\+stair/);
  assert.match(r.stdout, /crown wall plan OK/);
});

test('castle wall check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /positive check: 0 errors/);
  for (const label of ['mid box named wall', 'second floor box', 'truss reaches the railing', 'truss moved', 'collider in the climb column', 'beam in the gate passage', 'portcullis hangs too low', 'yaw 45', 'cells overlap',
    'pivot at the first cell', 'tower base and roof only', 'tower without crown', 'tower segment turned', 'walkway meets a closed tower face', 'missing wall in the ring', 'too many open ends',
    'corner turned the wrong way', 'hatch in the walk lane', 'post in the walk lane', 'opening too narrow', 'slab overlaps the walls below', 'door cell occupied', 'no way up']) {
    assert.match(r.stdout, new RegExp(`negative check \\(${label}\\): [1-9]\\d* errors`));
  }
  assert.match(r.stdout, /selftest OK/);
});

test('tools/studio/crown_wall_data.luau is current (regenerate: py -I tools/gen/crown_wall_layout.py --write)', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = fs.readFileSync(path.join(root, 'tools/studio/crown_wall_data.luau'), 'utf8');
  for (const id of [...ids, 'env-crown-watchtower-door']) assert.ok(text.includes(`"${id}"`), id);
  assert.match(text, /Do not edit by hand/);
});
