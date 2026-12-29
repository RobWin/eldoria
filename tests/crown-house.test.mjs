import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const names = ['floor', 'wall-stone', 'wall-plaster', 'wall-timber', 'wall-timber-brace', 'wall-window', 'wall-door', 'wall-open', 'corner-post', 'roof-bay', 'gable-end', 'roof-corner', 'dormer', 'podest'];
const ids = names.map(k => `env-crownhouse-${k}`);
const json = (...p) => JSON.parse(fs.readFileSync(path.join(root, ...p), 'utf8'));

function readGlb(file) {
  const b = fs.readFileSync(file);
  return JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
}

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent (the tests below never skip)
test('env-crownhouse GLBs: COLOR_0 on every primitive, at most 3000 triangles per mesh, the door carries Leaf1', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(root, 'assets/export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    for (const m of j.meshes) {
      let tris = 0;
      for (const p of m.primitives) {
        tris += j.accessors[p.indices].count / 3;
        assert.ok('COLOR_0' in p.attributes, `${id}: ${m.name} has no COLOR_0`);
        checked++;
      }
      assert.ok(tris <= 3000, `${id}: ${m.name} has ${tris} triangles`);
    }
    if (id.endsWith('-wall-door')) assert.ok(j.meshes.some(m => /Leaf1$/.test(m.name)), `${id}: no Leaf1 mesh`);
  }
  if (!checked) return t.skip('no env-crownhouse exports on disk');
});

test('env-crownhouse specs: mesh budget, 8 stud grid, two pale pane tones and no amber, one door record of 9 x 12 or more', () => {
  for (const id of ids) {
    const spec = json('assets/specs', `${id}.json`);
    for (const m of spec.modules) assert.ok(m.triangles <= 3000, `${id}: ${m.name} ${m.triangles}`);
    assert.equal(spec.grid.cellStuds, 8);
    assert.equal(spec.grid.houseDepthStuds, 16);
  }
  const palette = json('assets/specs/env-crownhouse-wall-window.json').colour.palette;
  assert.ok(palette.includes('glass light') && palette.includes('glass shade') && palette.includes('oak dark'));
  const dormer = json('assets/specs/env-crownhouse-dormer.json').colour.palette;
  assert.ok(dormer.includes('glass dark') && dormer.includes('glass deep'));
  for (const tone of [...palette, ...dormer]) assert.doesNotMatch(tone, /amber/);
  const door = json('assets/specs/env-crownhouse-wall-door.json');
  assert.deepEqual(door.grid.segments, [2, 1]);
  assert.ok(door.openable.clearWidthStuds >= 9 && door.openable.clearHeightStuds >= 12);
  assert.equal(door.openable.leaves.length, 1);
  assert.deepEqual(json('assets/specs/env-crownhouse-roof-corner.json').grid.segments, [3, 3]);
  assert.match(json('assets/specs/env-crownhouse-dormer.json').collision.note, /visual only/);
});

function runLayout(flag) {
  const py = [['py', '-I'], ['python3', '-I'], ['python', '-I']].find(c => spawnSync(c[0], [...c.slice(1), '--version'], {encoding: 'utf8'}).status === 0);
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the house kit check cannot run');
  return spawnSync(py[0], [...py.slice(1), 'tools/gen/crown_house_layout.py', flag], {encoding: 'utf8', cwd: root});
}

test('house kit check passes for the modules, hut, smithy, small barn, barn and L-house', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /hut: 16 x 16, .* closed/);
  assert.match(r.stdout, /smithy: 24 x 16, .* open bay/);
  assert.match(r.stdout, /barn_small: 24 x 16, .* closed/);
  assert.match(r.stdout, /barn: 32 x 16, .* closed/);
  assert.match(r.stdout, /lhouse: 32 x 24, .* closed, L-shaped/);
});

test('house kit check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /positive check: 0 errors/);
  for (const label of ['door too low', 'door too narrow', 'two openable records', 'leaf too short', 'leaf opens inwards', 'closed leaf leaves a gap', 'wall too low',
    'collider leaves its segment', 'open bay beam named wall', 'window in one tone', 'yaw 45', 'wall segment missing', 'wall segment twice', 'corner post missing',
    'roof bay missing', 'gable missing', 'floor segment missing', 'gap in a wall', 'roof without overhang', 'no door', 'collider in the doorway', 'chest in the doorway',
    'chest in the wall', 'chest walled in', 'smithy taken as closed', 'open bay blocked',
    'L: wall missing', 'L: wall across the junction', 'L: inner corner post missing', 'L: floor segment missing', 'L: roof corner missing', 'L: roof corner turned',
    'L: plain bays cross in the corner', 'L: gable missing', 'L: roof bay missing', 'L: roof slab above the roof', 'L: hole in the roof slabs', 'L: two boxes named floor',
    'L: passage not listed', 'L: crate in the passage', 'L: two openable doors', 'L: no door', 'L: podest away from the door', 'L: podest beyond the roof edge',
    'podest too high', 'podest too narrow', 'podest named floor', 'dormer with a collider', 'L: dormer off the roof bay', 'L: chest in the front wing', 'L: wall with a gap']) {
    assert.match(r.stdout, new RegExp(`negative check \\(${label}\\): [1-9]\\d* errors`));
  }
  assert.match(r.stdout, /selftest OK/);
});

test('tools/studio/crown_house_data.luau is current (regenerate: py -I tools/gen/crown_house_layout.py --write)', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = fs.readFileSync(path.join(root, 'tools/studio/crown_house_data.luau'), 'utf8');
  for (const id of ids) assert.ok(text.includes(`"${id}"`), id);
});

test('every env-crownhouse id has a catalog sidecar tagged house', () => {
  for (const id of ids) {
    const side = json('assets/catalog/models', `${id}.json`);
    assert.equal(side.id, id);
    assert.ok(side.summary && side.tags.includes('house'), id);
  }
});
