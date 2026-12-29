import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MAX = 3000;
const read = f => fs.readFileSync(path.join(root, f), 'utf8').replace(/\r\n/g, '\n');

function runLayout(...flags) {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd[0], [...cmd.slice(1), '--version'], {encoding: 'utf8'}).status === 0) {
      return spawnSync(cmd[0], [...cmd.slice(1), 'tools/gen/toy_orc_market_layout.py', ...flags], {encoding: 'utf8', cwd: root});
    }
  }
  assert.fail('no Python interpreter (py -I / python3 -I / python -I) on PATH: the toy orc market check cannot run');
}

const ids = runLayout('--list').stdout.split(/\s+/).filter(s => s.startsWith('env-toyorc-'));
const spec = id => JSON.parse(read(`assets/specs/${id}.json`));

test('every module has a source, a spec, a sidecar and a design entry, and its status follows the id table', () => {
  assert.equal(ids.length, 14);
  const pics = JSON.parse(read('assets/catalog/catalog-pictures.json'));
  const table = read('assets/catalog/roblox-model-ids-toyorc.md');
  const doc = read('docs/TOY-ORC-MARKET.md');
  for (const id of ids) {
    assert.ok(fs.existsSync(path.join(root, 'assets/source', `${id}.blend`)), id);
    const s = spec(id);
    assert.equal(s.realm, 'orc', id);
    assert.equal(s.generator, 'tools/gen/toy_orc_market.py', id);
    for (const m of s.modules) assert.ok(m.triangles <= MAX, `${id}: ${m.name} ${m.triangles}`);
    const side = JSON.parse(read(`assets/catalog/models/${id}.json`));
    assert.deepEqual(side.realms, ['orc'], id);
    assert.ok(side.summary && side.tags.length && side.placement, id);
    const row = table.match(new RegExp(`^\\| ${id} \\| (\\d+) \\|`, 'm'));
    assert.deepEqual(side.ids, row ? [{type: 'Model', id: row[1], state: 'current'}] : [], id);
    assert.equal(s.approval.includes('not uploaded'), !row, id);
    assert.match(s.approval, /not walk-tested; no owner approval recorded$/, id);
    const d = pics[id]?.design;
    assert.ok(d, `${id}: no design entry in catalog-pictures.json`);
    const [x0, y0, x1, y1] = d.crop;
    assert.ok(0 <= x0 && x0 < x1 && x1 <= d.sheetSize[0] && 0 <= y0 && y0 < y1 && y1 <= d.sheetSize[1], `${id}: crop outside the sheet`);
    assert.match(d.caption, /Stilvorbild/, id);
    assert.ok(doc.includes(`\`${id.replace('env-toyorc-', '')}\``), `${id} is missing in docs/TOY-ORC-MARKET.md`);
  }
});

test('the ids do not collide with the other toy orc kits', () => {
  for (const f of ['toy_orc_landscape_data.luau', 'toy_orc_buildings_data.luau', 'toy_orc_gate_data.luau']) {
    const text = read(`tools/studio/${f}`);
    for (const id of ids) assert.ok(!text.includes(`"${id}"`), `${id} is used in ${f}`);
  }
});

test('barriers have no climbable top: every barrier collider ends at 3.8 studs or below, or at 15 or above', () => {
  const r = runLayout('--barriers');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const rows = r.stdout.trim().split(/\r?\n/).map(l => l.split('\t'));
  assert.ok(rows.length >= 8);
  for (const [id, box, top] of rows) assert.ok(Number(top) <= 3.8 || Number(top) >= 15, `${id}: ${box} top ${top}`);
});

test('the composition passes: joints closed, passages free, nothing overlaps', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /market_square: \d+ modules, 6 joints, 0 open ends/);
  assert.match(r.stdout, /toy orc market plan OK: 14 modules/);
});

test('the check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const expected = {
    'door passage closed': /grille stands in the free volume/,
    'door pier too low': /pier left is between 3\.8 and 15/,
    'door lintel too low': /beam is between 3\.8 and 15/,
    'door piers deleted, mesh stays': /outside every box/,
    'door left pier deleted, mesh stays': /outside every box/,
    'door right pier deleted, mesh stays': /outside every box/,
    'door lintel deleted': /no lintel collider/,
    'wing too low': /stonework is between 3\.8 and 15/,
    'wing does not reach the join': /no collider reaches the join/,
    'step too high': /step of/,
    'banned name': /contains wall/,
    'end removed': /open stonework joins|no wing or end/,
    'wing removed beside the door': /no wing or end at right/,
    'door off the grid': /off the 8 stud half grid/,
    'steps moved off the plinth': /steps are missing/,
    'stall inside the wagon': /colliders overlap/,
    'brazier inside the wing': /colliders overlap: fire-plinth-tall.*hall-front-wing/,
    'rock in the way': /ENV-613 at \(0, 20\) stands in the way/,
  };
  const blocks = r.stdout.split(/^negative check /m).slice(1);
  assert.equal(blocks.length, Object.keys(expected).length);
  for (const block of blocks) {
    const [, label, errors] = block.match(/^\(([^)]+)\): (\d+) errors/);
    assert.ok(Number(errors) > 0, label);
    assert.ok(expected[label], `unexpected negative check ${label}`);
    assert.match(block, expected[label], `${label}: wrong message`);
  }
  assert.match(r.stdout, /positive check: 0 errors/);
  assert.match(r.stdout, /selftest OK/);
});

// exports are git-ignored (CI has no Blender): this test skips when they are absent
test('colliders match the exported meshes and every primitive has COLOR_0', t => {
  const files = ids.map(id => path.join(root, 'assets/export', `${id}.glb`)).filter(f => fs.existsSync(f));
  if (!files.length) return t.skip('no exports of the gate kit on disk');
  const r = runLayout('--check-mesh');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /mesh check OK/);
  for (const f of files) {
    const b = fs.readFileSync(f);
    const j = JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
    for (const m of j.meshes) for (const p of m.primitives) assert.ok('COLOR_0' in p.attributes, `${f}: ${m.name}`);
  }
});

test('tools/studio/toy_orc_market_data.luau is current and the specs name its colliders', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = read('tools/studio/toy_orc_market_data.luau');
  for (const id of ids) {
    const block = text.match(new RegExp(`asset = "${id}",\n[\\s\\S]*?\\t\\t\\tboxes = \\{\n([\\s\\S]*?)\\t\\t\\t\\},`))[1];
    const names = [...block.matchAll(/^\t{4}\{ name = "([^"]+)"/gm)].map(m => `COL ${m[1]}`);
    assert.deepEqual((spec(id).collision.proxies ?? []).map(p => p.name), names, id);
  }
});
