import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dir = path.join(root, 'assets', 'export');
const names = ['wall', 'corner', 'gate', 'stair', 'tower-base', 'tower-mid', 'tower-crown', 'tower-roof', 'round-base', 'round-mid', 'round-crown', 'round-roof', 'keep-base', 'keep-mid', 'keep-crown', 'keep-turret', 'keep-plinth', 'keep-stair', 'keep-front-turret'];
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
    assert.equal(spec.grid.cells.length, /keep-(base|mid|crown|plinth|front-turret)/.test(id) ? 4 : /gate|stair/.test(id) ? 2 : 1);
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

test('castle wall check passes for the modules, the gate line, the closed ring, the ring with round towers and the castle with the keep', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /gate_line: 5 walkway modules, 4 links, 2 open ends, access ladder/);
  assert.match(r.stdout, /ring: 15 walkway modules, 15 links, 0 open ends, access ladder\+stair/);
  assert.match(r.stdout, /round_ring: 21 walkway modules, 21 links, 0 open ends, access round stair\+stair/);
  assert.match(r.stdout, /castle: \d+ walkway modules, \d+ links, 0 open ends, access round stair\+stair/);
  const keep = r.stdout.match(/keep: slope ([\d.]+) degrees, flight 4 wide, headroom ([\d.]+) /);
  assert.ok(keep && Number(keep[1]) <= 45 && Number(keep[2]) >= 7, r.stdout);
  const front = r.stdout.match(/raised keep: podium 6, outer stair ([\d.]+) degrees, 16 wide, landing 6 deep, ([\d.]+) in front of the open leaves, ([\d.]+) beside them/);
  assert.ok(front && Number(front[1]) <= 45 && Number(front[2]) >= 1 && Number(front[3]) >= 1, r.stdout);
  const slope = r.stdout.match(/round tower: slope ([\d.]+) degrees on the centre line/);
  assert.ok(slope && Number(slope[1]) <= 45, r.stdout);
  assert.match(r.stdout, /crown wall plan OK/);
});

test('castle wall check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /positive check: 0 errors/);
  for (const label of ['mid box named wall', 'second floor box', 'truss reaches the railing', 'truss moved', 'collider in the climb column', 'beam in the gate passage', 'portcullis hangs too low', 'yaw 45', 'cells overlap',
    'pivot at the first cell', 'tower base and roof only', 'tower without crown', 'tower segment turned', 'walkway meets a closed tower face', 'missing wall in the ring', 'too many open ends',
    'corner turned the wrong way', 'hatch in the walk lane', 'post in the walk lane', 'opening too narrow', 'slab overlaps the walls below', 'door cell occupied', 'no way up',
    'oriented boxes', 'round flight too steep', 'round flight without headroom', 'beam over the round flight', 'round flight ends too early', 'round flight with a high step',
    'round flight runs into the doorway', 'beam in the round doorway', 'round deck without lane bars', 'tilted beam in the round lane', 'round door zone blocked', 'round shell too small',
    'yawed buttress in the wall', 'shell meets a wall without the flag', 'wall flag without a wall', 'round door opens into a wall', 'round flags differ', 'round tower without crown',
    'keep flight too steep', 'keep flight without headroom', 'beam over the keep flight', 'keep flight ends too early', 'keep flight without arrival', 'keep crown without arrival', 'keep stairwell lane blocked',
    'keep stair foot blocked', 'keep doorway blocked', 'keep with solid stair supports', 'keep without an openable door', 'keep door with a fixed leaf', 'keep door opens inward', 'keep door does not close',
    'keep door with another name', 'keep hall without the stair marker', 'keep hall with a wall missing', 'keep mid with a wall box', 'keep with a ladder', 'keep storey turned', 'keep without crown', 'keep turret missing',
    'keep turret turned', 'keep turret alone', 'keep on an occupied cell', 'two keeps overlap', 'walkway meets the keep', 'keep door cell occupied', 'round tower side flagged towards the keep',
    'keep turret inside the parapet', 'raised keep without plinth', 'raised keep without stair', 'plinth under a keep that is not raised', 'stair before a keep that is not raised',
    'stair before a keep that is not raised blocks the door', 'plinth alone', 'keep stair alone', 'keep stair turned', 'keep stair one cell beside', 'raised keep with the wrong height', 'keep storey not raised',
    'keep turret not raised', 'wall raised', 'wall in front of the raised portal', 'keep stair foot occupied', 'post in the swing of the portal leaves', 'buttress in the swing of the portal leaves', 'outer stair too steep',
    'outer stair without landing', 'outer stair without ramp', 'beam over the outer stair', 'two front turrets', 'front turret turned', 'front turret a storey too low', 'front turret without a keep',
    'front turret inside the merlons', 'front turret in the way of the stair']) {
    assert.match(r.stdout, new RegExp(`negative check \\(${label}\\): [1-9]\\d* errors`));
  }
  assert.match(r.stdout, /selftest OK/);
});

test('round tower specs name the parts of every opening that the data file adds or removes', () => {
  const text = fs.readFileSync(path.join(root, 'tools/studio/crown_wall_data.luau'), 'utf8');
  for (const [name, doors] of [['round-base', true], ['round-mid', false]]) {
    const spec = JSON.parse(fs.readFileSync(path.join(root, 'assets/specs', `env-crownwall-${name}.json`), 'utf8'));
    const parts = spec.modules.map(m => m.name);
    for (const angle of [0, 90, 180]) {
      const want = [`plug-${angle}`, `plug-panes-${angle}`, ...(doors ? [`door-${angle}`] : [])];
      for (const part of want) {
        assert.ok(parts.includes(part), `${name}: mesh ${part}`);
        assert.ok(text.includes(`"${part}"`), `data: ${part}`);
      }
    }
    assert.ok(parts.includes('panes'));
    assert.deepEqual(spec.colour.glowMeshes, [], `${name}: clear panes, no glow`);
  }
});

test('the keep portal is one openable with two leaf meshes that pivot at their hinge, and the keep windows are clear panes', () => {
  const spec = JSON.parse(fs.readFileSync(path.join(root, 'assets/specs/env-crownwall-keep-base.json'), 'utf8'));
  assert.deepEqual(spec.openable.leaves.map(l => l.name), ['Leaf1', 'Leaf2']);
  assert.ok(spec.openable.id.startsWith('door'));
  for (const leaf of spec.openable.leaves) assert.ok(spec.modules.some(m => m.name === leaf.name), leaf.name);
  for (const name of ['keep-base', 'keep-mid', 'keep-stair']) {
    const s = JSON.parse(fs.readFileSync(path.join(root, `assets/specs/env-crownwall-${name}.json`), 'utf8'));
    assert.ok(s.modules.some(m => m.name === 'panes'));
    assert.deepEqual(s.glassParts, ['panes']);
    assert.deepEqual(s.colour.glowMeshes, [], `${name}: clear panes, no glow`);
  }
});

test('tools/studio/crown_wall_data.luau is current (regenerate: py -I tools/gen/crown_wall_layout.py --write)', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = fs.readFileSync(path.join(root, 'tools/studio/crown_wall_data.luau'), 'utf8');
  for (const id of [...ids, 'env-crown-watchtower-door']) assert.ok(text.includes(`"${id}"`), id);
  assert.match(text, /Do not edit by hand/);
});
