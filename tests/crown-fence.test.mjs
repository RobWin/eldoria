import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dir = path.join(root, 'assets', 'export');
const names = ['wall-low', 'wall-high', 'wall-corner', 'fence', 'fence-high', 'gate', 'gate-arched', 'fence-high-half', 'fence-corner'];
const ids = names.map(k => `env-crownfence-${k}`);

function readGlb(file) {
  const b = fs.readFileSync(file);
  return JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
}

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent (the tests below never skip)
test('env-crownfence GLBs: COLOR_0 on every primitive, at most 3000 triangles per mesh, gates carry Leaf1 (and Leaf2) meshes', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(dir, `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    const meshNames = j.meshes.map(m => m.name);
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
    if (id.endsWith('-gate')) assert.ok(meshNames.some(n => /Leaf1$/.test(n)), `${id}: no Leaf1 mesh`);
    if (id.endsWith('-gate-arched')) for (const leaf of ['Leaf1', 'Leaf2']) assert.ok(meshNames.some(n => n.endsWith(leaf)), `${id}: no ${leaf} mesh`);
  }
  if (!checked) return t.skip('no env-crownfence exports on disk');
});

test('each env-crownfence spec keeps every mesh at 3000 triangles or less and names its 8 stud segments', () => {
  for (const id of ids) {
    const spec = JSON.parse(fs.readFileSync(path.join(root, 'assets/specs', `${id}.json`), 'utf8'));
    for (const m of spec.modules) assert.ok(m.triangles <= 3000, `${id}: ${m.name} ${m.triangles}`);
    assert.equal(spec.grid.cellStuds, 8);
    assert.equal(spec.grid.cells.length, id.endsWith('-corner') ? 3 : /gate|wall-high|fence-high$/.test(id) ? 2 : 1);
    if (/gate/.test(id)) {
      assert.equal(spec.openable.record, 'exactly one');
      assert.equal(spec.openable.leaves.length, /gate-arched/.test(id) ? 2 : 1);
    }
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
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the fence kit check cannot run');
  return spawnSync(py[0], [...py.slice(1), 'tools/gen/crown_fence_layout.py', flag], {encoding: 'utf8', cwd: root});
}

test('fence kit check passes for the modules, the yard rings (stone and wood) and the mixed line', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /low pieces <= 3\.8, high pieces >= 15/);
  assert.match(r.stdout, /yard: 8 modules, 8 links, 0 open ends/);
  assert.match(r.stdout, /yardWood: 9 modules, 9 links, 0 open ends/);
  assert.match(r.stdout, /line: 5 modules, 4 links, 2 open ends/);
  assert.match(r.stdout, /crown fence plan OK: modules, yard ring \(every yaw\), wooden yard \(closed by flood fill\)/);
});

test('fence kit check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /positive check: 0 errors/);
  for (const label of ['low piece too tall', 'high piece too low', 'fence with separate rails', 'box named wall', 'collider leaves its segment', 'gate in one segment',
    'gate opening too narrow', 'double gate opening too narrow', 'lintel over the gate', 'two openable records', 'double gate with one leaf', 'leaf does not close the opening',
    'closed gate too low', 'fence with two solid boxes', 'jump cap raised to 1.5', 'a very poor jumper \\(0.5\\)', 'yaw 45', 'segments overlap', 'pivot at the first segment',
    'corner turned the wrong way', 'missing piece in the yard', 'wall short of its segment edge', 'corner collider in the empty segment', 'corner arm short of the footprint edge', 'too many open ends', 'gate turned across the line',
    'half fence with two solid boxes', 'fence corner with three solid boxes', 'wooden yard: half piece removed', 'wooden yard: gap between half pieces',
    'wooden yard: corner arms apart', 'wooden yard: gate open', 'wooden yard: stone corner']) {
    assert.match(r.stdout, new RegExp(`negative check \\(${label}\\): [1-9]\\d* errors`));
  }
  assert.match(r.stdout, /selftest OK/);
});

test('tools/studio/crown_fence_data.luau is current (regenerate: py -I tools/gen/crown_fence_layout.py --write)', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = fs.readFileSync(path.join(root, 'tools/studio/crown_fence_data.luau'), 'utf8');
  for (const id of ids) assert.ok(text.includes(`"${id}"`), id);
  assert.match(text, /Do not edit by hand/);
});

test('every env-crownfence id has a catalog sidecar tagged fence', () => {
  for (const id of ids) {
    const side = JSON.parse(fs.readFileSync(path.join(root, 'assets/catalog/models', `${id}.json`), 'utf8'));
    assert.equal(side.id, id);
    assert.ok(side.summary && side.tags.includes('fence'), id);
  }
});
