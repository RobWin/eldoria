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
  assert.doesNotMatch(src, /^\s*(import|from)\s+(?!__future__|math|sys|pathlib)\w+/m);
});

test('the kit has 36 unique env-toydwarf-home ids: 26 structure and 10 furniture, every module of the brief', () => {
  assert.equal(ids.length, 36);
  assert.equal(new Set(ids).size, 36);
  const want = ['corridor-straight-short', 'corridor-straight-long', 'corridor-corner', 'corridor-t', 'corridor-cross', 'passage-wide', 'arch-small', 'arch-large',
    'front-simple', 'front-standard', 'front-comfort', 'room-16x16', 'room-24x16', 'wall-plain', 'door-leaf', 'wall-window', 'wall-niche', 'floor-rune', 'floor-grate',
    'gallery-railing', 'stairs-flight', 'stairs-landing', 'stairs-landing-corner', 'stair-hall', 'wall-lantern', 'banner-navy',
    'bed', 'bunk-bed', 'table', 'chair', 'cupboard', 'shelf', 'chest', 'storage-rack', 'oven', 'rug'];
  for (const k of want) assert.ok(ids.includes(`env-toydwarf-home-${k}`), k);
  assert.equal(want.length, 36);
});

test('the grid matches the toy dwarf landscape kit', () => {
  const land = read('tools/gen/toy_dwarf_landscape.py');
  assert.match(land, /^LEVEL = 16\.0/m);
  const src = read(LAYOUT);
  assert.match(src, /^LEVEL, SLAB, CLEAR, GRID, WALL_T = 16\.0, 0\.5, 15\.5, 8\.0, 2\.0/m);
  assert.match(src, /STAIR = dict\(rise=16\.0, run=32\.0, w=16\.0, landing=16\.0\)/);
});

test('contracts, doorways, leaf sweeps, fall edges, stairs, headroom and reachability hold', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /quarter: \d+ placements, \d+ colliders, 20 leaves swept, \d+ container fronts free, 20 rooms reachable, 1 stair link/);
  assert.match(r.stdout, /toy dwarf home layout OK: 36 ids/);
});

test('the check reports every broken variant with its own error (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const n = [...r.stdout.matchAll(/negative check \(([^)]+)\): (\d+) errors/g)];
  assert.equal(n.length, 24, `${n.length} negative checks`);
  for (const [, label, errors] of n) assert.ok(Number(errors) > 0, label);
  assert.doesNotMatch(r.stdout, /expected an error containing/);
  assert.match(r.stdout, /selftest OK/);
});

test('the document states layout only and equals the --plans output', () => {
  const doc = read('docs/TOY-DWARF-HOME-KIT.md');
  assert.match(doc, /layout only: no meshes, specs, uploads or Studio test yet/);
  const plans = runLayout('--plans').stdout.trimEnd();
  assert.ok(plans.includes('== level 0') && plans.includes('== level 1'));
  assert.ok(doc.includes('```text\n' + plans + '\n```'), 'docs/TOY-DWARF-HOME-KIT.md plans differ from --plans: regenerate the page');
  for (const id of ids) assert.ok(doc.includes('`' + id + '`'), `${id} missing in the document`);
});
