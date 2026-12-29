import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MAX = 3000;
const read = f => fs.readFileSync(path.join(root, f), 'utf8').replace(/\r\n/g, '\n');

function runLayout(flag) {
  for (const [cmd, ...args] of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd, [...args, '--version'], {encoding: 'utf8'}).status === 0) return spawnSync(cmd, [...args, 'tools/gen/toy_crown_house_layout.py', flag], {encoding: 'utf8', cwd: root});
  }
  assert.fail('no Python interpreter (py -I / python3 -I / python -I) on PATH: the toy crown house check cannot run');
}

const ids = runLayout('--list').stdout.split(/\s+/).filter(s => s.startsWith('env-toycrown-house-'));
const spec = id => JSON.parse(read(`assets/specs/${id}.json`));

test('the kit has 32 unique ids: 16 structure modules and 16 furniture pieces', () => {
  assert.equal(ids.length, 32);
  assert.equal(new Set(ids).size, 32);
  assert.equal(ids.filter(i => spec(i).subcategory === 'house-structure').length, 16);
  assert.equal(ids.filter(i => spec(i).subcategory === 'house-furniture').length, 16);
});

test('plans, doorways, leaf sweeps, container fronts, stairs and headroom hold', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /lager: \d+ placements, \d+ colliders, 2 leaves swept/);
  assert.match(r.stdout, /wohnhaus: \d+ placements/);
  assert.match(r.stdout, /schmiede: \d+ placements/);
  assert.match(r.stdout, /toy crown house plan OK: 32 ids/);
});

test('the check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const n = [...r.stdout.matchAll(/negative check \(([^)]+)\): (\d+) errors/g)];
  assert.equal(n.length, 26, `${n.length} negative checks`);
  for (const [, label, errors] of n) assert.ok(Number(errors) > 0, label);
  assert.match(r.stdout, /selftest OK/);
});

test('every id has a spec, a sidecar and a design entry within the limits', () => {
  const pics = JSON.parse(read('assets/catalog/catalog-pictures.json'));
  for (const id of ids) {
    const s = spec(id);
    assert.equal(s.realm, 'human', id);
    if (!id.endsWith('-door-leaf')) assert.ok(s.collision.proxies.length, `${id}: no collision proxies`);
    for (const m of s.modules) {
      assert.ok(m.triangles <= MAX, `${id}: ${m.name} ${m.triangles}`);
      for (const e of m.extentStuds) assert.ok(e < 64, `${id}: ${m.name} ${e}`);
    }
    assert.match(s.approval, /not uploaded/, id);
    const side = JSON.parse(read(`assets/catalog/models/${id}.json`));
    assert.deepEqual(side.realms, ['human'], id);
    assert.deepEqual(side.ids, [], `${id}: nothing uploaded yet`);
    assert.match(side.notes, /Not uploaded, not imported, not placed, not walk-tested/, id);
    assert.ok(side.summary && side.tags.length && side.placement, id);
    const d = pics[id]?.design;
    assert.ok(d, `${id}: no design entry in catalog-pictures.json`);
    const [x0, y0, x1, y1] = d.crop;
    assert.ok(0 <= x0 && x0 < x1 && x1 <= d.sheetSize[0] && 0 <= y0 && y0 < y1 && y1 <= d.sheetSize[1], `${id}: crop outside the sheet`);
  }
});

test('openable pieces follow docs/OPENABLES.md: Leaf* meshes with a hinge', () => {
  const expect = {chest: ['LeafLid'], crate: ['LeafLid'], 'barrel-rack': ['LeafLid'], cupboard: ['LeafL', 'LeafR'], drawers: ['LeafA', 'LeafB', 'LeafC'], 'door-leaf': ['Leaf']};
  for (const [k, names] of Object.entries(expect)) {
    const s = spec(`env-toycrown-house-${k}`);
    const leaves = s.modules.filter(m => m.role === 'leaf').map(m => m.name);
    assert.deepEqual(leaves, names, k);
    assert.deepEqual((s.fit.leaves || []).map(l => l.name).sort(), [...names].sort(), `${k}: fit.leaves`);
  }
  // front = -Y: lids lift their front (sign -1 about x), cupboard doors swing to the front, drawers slide to the front (-Y)
  const sign = (k, n) => spec(`env-toycrown-house-${k}`).fit.leaves.find(l => l.name === n).sign;
  for (const k of ['chest', 'crate', 'barrel-rack']) assert.equal(sign(k, 'LeafLid'), -1, k);
  assert.equal(sign('cupboard', 'LeafL'), -1);
  assert.equal(sign('cupboard', 'LeafR'), 1);
  for (const n of ['LeafA', 'LeafB', 'LeafC']) {
    assert.equal(sign('drawers', n), -1, n);
    assert.equal(spec('env-toycrown-house-drawers').fit.leaves.find(l => l.name === n).slide, 1.6, n);
  }
  for (const k of ['bookshelf', 'weapon-rack', 'forged-shelf', 'bed', 'table']) assert.ok(!spec(`env-toycrown-house-${k}`).modules.some(m => m.role === 'leaf'), k);
});

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent
test('GLBs: COLOR_0 on every primitive and at most 3000 triangles per mesh', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(root, 'assets/export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const b = fs.readFileSync(f);
    const j = JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
    for (const m of j.meshes) {
      let tris = 0;
      for (const p of m.primitives) {
        tris += j.accessors[p.indices].count / 3;
        assert.ok('COLOR_0' in p.attributes, `${id}: ${m.name} has no COLOR_0`);
        checked++;
      }
      assert.ok(tris <= MAX, `${id}: ${m.name} has ${tris} triangles`);
    }
  }
  if (!checked) return t.skip('no exports of the house kit on disk');
});

test('the floor plans in docs/TOY-CROWN-HOUSE-KIT.md equal the layout --plans output', () => {
  const trim = s => s.replace(/\r\n/g, '\n').replace(/^\n+|\n+$/g, '');
  const doc = read('docs/TOY-CROWN-HOUSE-KIT.md');
  const start = doc.indexOf('## Houses');
  const open = doc.indexOf('```\n', start) + 4;
  const close = doc.indexOf('\n```', open);
  assert.ok(start >= 0 && open > 3 && close > open, 'plans code block not found under "## Houses"');
  const r = runLayout('--plans');
  assert.equal(r.status, 0, r.stderr);
  assert.equal(trim(doc.slice(open, close)), trim(r.stdout));
});
