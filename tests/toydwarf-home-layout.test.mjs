import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => fs.readFileSync(path.join(root, f), 'utf8').replace(/\r\n/g, '\n');
const LAYOUT = 'tools/gen/toy_dwarf_home_layout.py';

function runLayout(flag) {
  for (const [cmd, ...args] of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd, [...args, '--version'], {encoding: 'utf8'}).status === 0) {
      const r = spawnSync(cmd, [...args, LAYOUT, flag], {encoding: 'utf8', cwd: root});
      return {...r, stdout: (r.stdout ?? '').replace(/\r\n/g, '\n')};
    }
  }
  assert.fail('no Python interpreter (py -I / python3 -I / python -I) on PATH: the toy dwarf home layout check cannot run');
}

const ids = runLayout('--list').stdout.split(/\s+/).filter(s => s.startsWith('env-toydwarf-home-'));

test('the layout is pure Python: no bpy, no import of project modules', () => {
  const src = read(LAYOUT);
  assert.doesNotMatch(src, /^\s*(import|from)\s+(bpy|mathutils|bmesh|toy_)/m);
  assert.doesNotMatch(src, /^\s*(import|from)\s+(?!__future__|json|math|sys|pathlib)\w+/m);
});

test('the kit has 32 unique env-toydwarf-home ids: 22 structure and 10 furniture, ceilings are tiles, no thresholds', () => {
  assert.equal(ids.length, 32);
  assert.equal(new Set(ids).size, 32);
  const want = ['walkway-16', 'ceiling-tile-16', 'ceiling-tile-8x16', 'vault-tile-16', 'wall-plain', 'wall-window', 'arcade', 'wall-niche', 'pillar', 'gallery-railing', 'gallery-railing-high',
    'balcony', 'stairs-flight', 'front-simple', 'front-wide', 'room-16x16', 'room-24x16', 'door-leaf', 'wall-lantern', 'banner-navy', 'floor-rune', 'floor-grate',
    'bed', 'bunk-bed', 'table', 'chair', 'cupboard', 'shelf', 'chest', 'storage-rack', 'oven', 'rug'];
  for (const k of want) assert.ok(ids.includes(`env-toydwarf-home-${k}`), k);
  assert.equal(want.length, 32);
  const src = read(LAYOUT);
  assert.doesNotMatch(src, /threshold|drop=/);
});

test('the bridge is the existing viaduct span read from its spec', () => {
  const spec = JSON.parse(read('assets/specs/env-toydwarf-viaduct-span.json'));
  const feet = spec.collision.proxies.filter(p => p.name.includes('foot'));
  assert.equal(feet.length, 2);
  for (const f of feet) assert.deepEqual(f.sizeStuds, [3, 15, 12.7]);
  const par = spec.collision.proxies.filter(p => p.name.startsWith('COL parapet'));
  assert.equal(Math.round((par[1].centerStuds[1] - par[1].sizeStuds[1] / 2 - (par[0].centerStuds[1] + par[0].sizeStuds[1] / 2)) * 100) / 100, 13.5);
  assert.match(read(LAYOUT), /assets.*specs.*env-toydwarf-viaduct-span\.json/s);
});

test('rails, fall death and cavern depth follow the elf measurements', () => {
  const src = read(LAYOUT);
  assert.match(src, /RAIL_H, RAIL_HIGH_H, RAIL_MIN = 4\.2, 11\.0, 3\.0/);
  assert.match(src, /^HIGH_RAIL = 11\.0/m);
  assert.match(src, /FALL_DAMAGE, FALL_DEATH = 10\.0, 64\.0/);
  assert.match(src, /floor=-96\.0/);
  assert.match(src, /ELF_JUMP, JUMP_REACH, JUMP_REACH_16, REACH_CAP, JUMP_LEAD = 9\.59, 18\.0, 24\.0, 30\.0/);
  assert.match(src, /HEADINGS = 16/);
});

test('the grid matches the toy dwarf landscape kit', () => {
  const land = read('tools/gen/toy_dwarf_landscape.py');
  assert.match(land, /^LEVEL = 16\.0/m);
  const src = read(LAYOUT);
  assert.match(src, /^LEVEL, SLAB, CLEAR, GRID, WALL_T = 16\.0, 0\.5, 15\.5, 8\.0, 2\.0/m);
  assert.match(src, /STAIR = dict\(rise=16\.0, run=32\.0, w=16\.0\)/);
});

test('contracts, doorways, leaf sweeps, flight walk, jumps, kill zone, headroom and reachability hold', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /quarter: \d+ placements, \d+ colliders, 30 leaves swept, \d+ container fronts free, 30 rooms reachable, 1 flight walked, kill zone recorded \(not active\)/);
  assert.match(r.stdout, /toy dwarf home layout OK: 32 ids/);
});

test('the check reports every broken variant with its own error (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const n = [...r.stdout.matchAll(/negative check \(([^)]+)\): (\d+) errors/g)];
  assert.equal(n.length, 45, `${n.length} negative checks`);
  for (const want of ['9 high', 'diagonal jump onto the passage roof', 'onto the level 0 strip', 'hidden floor in the chasm', 'only 64 deep', 'cavern roof missing', 'closure wall of the cavern south side missing', 'not free', 'bridge end'])
    assert.ok(n.some(([, label]) => label.includes(want)), `negative case for ${want}`);
  for (const [, label, errors] of n) assert.ok(Number(errors) > 0, label);
  assert.doesNotMatch(r.stdout, /expected an error containing/);
  assert.match(r.stdout, /selftest OK/);
});

test('the document states layout only and equals the --plans output', () => {
  const doc = read('docs/TOY-DWARF-HOME-KIT.md');
  assert.match(doc, /layout only: no meshes, specs, uploads or Studio test yet/);
  assert.match(doc, /not active in the game/);
  const plans = runLayout('--plans').stdout.trimEnd();
  assert.ok(plans.includes('== level 0') && plans.includes('== level 1'));
  assert.ok(doc.includes('```text\n' + plans + '\n```'), 'docs/TOY-DWARF-HOME-KIT.md plans differ from --plans: regenerate the page');
  for (const id of ids) assert.ok(doc.includes('`' + id + '`'), `${id} missing in the document`);
});
