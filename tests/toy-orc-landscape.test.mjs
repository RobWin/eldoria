import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MAX = 3000;

function findPython() {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd[0], [...cmd.slice(1), '--version'], {encoding: 'utf8'}).status === 0) return cmd;
  }
  return null;
}

function runLayout(...flags) {
  const py = findPython();
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the toy orc landscape check cannot run');
  return spawnSync(py[0], [...py.slice(1), 'tools/gen/toy_orc_landscape_layout.py', ...flags], {encoding: 'utf8', cwd: root});
}

const ids = runLayout('--list').stdout.split(/\s+/).filter(s => s.startsWith('env-toyorc-'));
const spec = id => JSON.parse(fs.readFileSync(path.join(root, 'assets/specs', `${id}.json`), 'utf8'));

// status texts follow the asset id table: no row = not uploaded; always not walk-tested, never an owner approval
function checkStatus(id, s, side) {
  const table = fs.readFileSync(path.join(root, 'assets/catalog/roblox-model-ids-toyorc.md'), 'utf8');
  const row = table.match(new RegExp(`^\\| ${id} \\| (\\d+) \\| (\\w+) \\|`, 'm'));
  assert.match(s.approval, /not walk-tested; no owner approval recorded$/, id);
  if (row) {
    assert.deepEqual(side.ids, [{type: 'Model', id: row[1], state: 'current'}], id);
    assert.ok(s.approval.includes(`uploaded (Model ${row[1]}`) && !s.approval.includes('not uploaded'), `${id}: spec approval`);
    assert.ok(s.colour.studioStatus.startsWith(`uploaded (Model ${row[1]}`), `${id}: spec studioStatus`);
    assert.ok(!/not uploaded/.test(side.notes), `${id}: sidecar notes`);
  } else {
    assert.deepEqual(side.ids, [], id);
    assert.ok(s.approval.includes('not uploaded') && s.colour.studioStatus.startsWith('not uploaded'), `${id}: no row, must say not uploaded`);
  }
  assert.ok(!/feat\/robelior-mountains|unmerged/.test(JSON.stringify([s, side])), `${id}: stale branch wording`);
}

function readGlb(file) {
  const b = fs.readFileSync(file);
  return JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
}

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent (the tests below never skip)
test('env-toyorc GLBs: COLOR_0 on every primitive and at most 3000 triangles per mesh', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(root, 'assets/export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    for (const m of j.meshes) {
      let tris = 0;
      for (const p of m.primitives) {
        tris += j.accessors[p.indices].count / 3;
        // the glow meshes carry their amber tones in the vertex colours too
        assert.ok('COLOR_0' in p.attributes, `${id}: ${m.name} has no COLOR_0`);
        checked++;
      }
      assert.ok(tris <= MAX, `${id}: ${m.name} has ${tris} triangles`);
    }
  }
  if (!checked) return t.skip('no env-toyorc exports on disk');
});

test('the kit covers the asked range and every module has a spec, a sidecar and a design entry', () => {
  assert.ok(ids.length >= 45, `${ids.length} modules`);
  const pics = JSON.parse(fs.readFileSync(path.join(root, 'assets/catalog/catalog-pictures.json'), 'utf8'));
  for (const id of ids) {
    const s = spec(id);
    assert.equal(s.realm, 'orc', id);
    for (const m of s.modules) assert.ok(m.triangles <= MAX, `${id}: ${m.name} ${m.triangles}`);
    const side = JSON.parse(fs.readFileSync(path.join(root, 'assets/catalog/models', `${id}.json`), 'utf8'));
    assert.deepEqual(side.realms, ['orc'], id);
    assert.ok(side.summary && side.tags.length && side.placement, id);
    checkStatus(id, s, side);
    const d = pics[id]?.design;
    assert.ok(d, `${id}: no design entry in catalog-pictures.json`);
    const [x0, y0, x1, y1] = d.crop;
    assert.ok(0 <= x0 && x0 < x1 && x1 <= d.sheetSize[0] && 0 <= y0 && y0 < y1 && y1 <= d.sheetSize[1], `${id}: crop outside the sheet`);
  }
});

test('barriers have no climbable top: every barrier collider ends at 3.8 studs or below, or at 15 or above', () => {
  const r = runLayout('--barriers');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const rows = r.stdout.trim().split(/\r?\n/).map(l => l.split('\t'));
  assert.ok(rows.length >= 10);
  for (const [id, box, top] of rows) assert.ok(Number(top) <= 3.8 || Number(top) >= 15, `${id}: ${box} top ${top}`);
});

test('toy orc landscape check passes for the modules, the fence runs, the closed ring and the sample scene', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /fence_run: \d+ modules, 11 joints, 0 open ends/);
  assert.match(r.stdout, /palisade_ring: 17 modules, 17 joints, 0 open ends/);
  assert.match(r.stdout, /spire: 3 modules/);
  assert.match(r.stdout, /gorge: \d+ modules, 6 joints, 0 open ends/);
  const [, a, b] = r.stdout.match(/scene: \d+ modules, \d+ joints, \d+ open ends, (\d+)\/(\d+) walkways reachable by stairs/);
  assert.equal(a, b);
  assert.ok(Number(a) > 20);
  assert.match(r.stdout, /toy orc landscape plan OK/);
});

test('toy orc landscape check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const n = [...r.stdout.matchAll(/negative check \(([^)]+)\): (\d+) errors/g)];
  assert.ok(n.length >= 65, `${n.length} negative checks`);
  for (const [, label, errors] of n) assert.ok(Number(errors) > 0, label);
  for (const label of ['ring segment missing', 'stairs removed', 'lava tee turned', 'yaw 45 on the grid', 'outside the area', 'iron gate closed by a grille', 'iron gate lane narrowed', 'spire shaft floats', 'spire shaft missing', 'spire too low', 'altar step too high', 'mast in the drawbridge sweep', 'beam in the drawbridge sweep', 'drawbridge raised only 25 degrees', 'way round the raised drawbridge', 'drawbridge deck too short', 'drawbridge hinge axis vertical', 'railing segment missing', 'kerb beside a raised deck without a collider', 'deck left out of SURFACES', 'module without colliders but with mesh at body height', 'missing GLB with --require-glb', 'mesh in a free volume without an exemption', 'exemption without a reason']) assert.ok(n.some(m => m[1] === label), label);
  assert.match(r.stdout, /selftest OK/);
});

// exports are git-ignored: without them the script prints SKIP lines and this test skips; its negative cases run in --selftest on GLBs built in memory
test('colliders match the exported meshes at body height above the ground and above every raised surface', t => {
  const r = runLayout('--check-mesh');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  for (const id of ids) assert.match(r.stdout, new RegExp(`^(ok  |SKIP) ${id.replace('env-toyorc-', '')}: `, 'm'), `${id} has no line in the report`);
  const [, checked, all] = r.stdout.match(/mesh check: (\d+) of (\d+) ids checked/);
  assert.equal(Number(all), ids.length);
  if (Number(checked) === 0) return t.skip('no env-toyorc exports on disk');
  assert.match(r.stdout, /mesh check OK/);
});

test('the proxy list of every spec names the colliders of the layout', () => {
  const text = fs.readFileSync(path.join(root, 'tools/studio/toy_orc_landscape_data.luau'), 'utf8').replace(/\r\n/g, '\n');
  for (const id of ids) {
    const block = text.match(new RegExp(`asset = "${id}",\n[\\s\\S]*?\\t\\t\\tboxes = \\{\n([\\s\\S]*?)\\t\\t\\t\\},`))[1];
    const names = [...block.matchAll(/^\t{4}\{ name = "([^"]+)"/gm)].map(m => `COL ${m[1]}`);
    assert.deepEqual(spec(id).collision.proxies.map(p => p.name), names, id);
  }
});

test('the drawbridge deck is a separate leaf on a horizontal hinge with one collider set per state', () => {
  const text = fs.readFileSync(path.join(root, 'tools/studio/toy_orc_landscape_data.luau'), 'utf8').replace(/\r\n/g, '\n');
  const block = text.match(/\t\t\["drawbridge"\] = \{\n([\s\S]*?)\n\t\t\},/)[1];
  assert.match(block, /name = "deck", asset = "env-toyorc-drawbridge-deck", hinge = \{ 0, 4\.4, 7 \}, axis = "x", sign = 1, openAngle = 78/);
  assert.match(block, /lowered = \{ angle = 0, boxes = \{ \{ name = "deck lowered", position = \{ 0, 3\.95, -0\.5 \}/);
  assert.match(block, /raised = \{ angle = 78, boxes = \{ \{ name = "deck raised"/);
  assert.match(text, /\["drawbridge-deck"\] = \{[\s\S]*?leaf = true/);
  assert.deepEqual(spec('env-toyorc-drawbridge').leaves[0].hinge, [0, -7, 4.4]);
});

test('every old ashlands, orc surprise and burnt vegetation model has one row in the replacement table of the document', () => {
  const r = runLayout('--mapping');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const doc = fs.readFileSync(path.join(root, 'docs/TOY-ORC-LANDSCAPE.md'), 'utf8').replace(/\r\n/g, '\n');
  const table = r.stdout.replace(/\r\n/g, '\n').trim();
  assert.ok(doc.includes(table), 'table in docs/TOY-ORC-LANDSCAPE.md is stale: py -I tools/gen/toy_orc_landscape_layout.py --mapping');
  const rows = [...table.matchAll(/^\| `(env-[a-z0-9-]+)` \|/gm)].map(m => m[1]);
  assert.equal(new Set(rows).size, rows.length);
  const old = fs.readdirSync(path.join(root, 'assets/catalog/models')).map(f => f.replace(/\.json$/, '')).filter(id => {
    if (/^env-(ashlands|surprise-orc)-/.test(id) || /^env-bldg-ash/.test(id)) return true;
    if (!id.startsWith('env-veg-')) return false;
    return /charred|scorched|burnt|\bash\b|ashen|cinder|sooty|ember|fire-cap/i.test(`${id} ${spec(id).description ?? ''}`);
  });
  assert.deepEqual([...rows].sort(), old.sort());
  for (const line of table.split('\n').slice(2)) assert.match(line, /\| (drop-in|needs re-layout|no replacement yet \(.+\)|excluded \(.+\)) \|/);
});

test('tools/studio/toy_orc_landscape_data.luau is current (regenerate: py -I tools/gen/toy_orc_landscape_layout.py --write)', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = fs.readFileSync(path.join(root, 'tools/studio/toy_orc_landscape_data.luau'), 'utf8');
  for (const id of ids) assert.ok(text.includes(`"${id}"`), id);
  assert.match(text, /Do not edit by hand/);
});
